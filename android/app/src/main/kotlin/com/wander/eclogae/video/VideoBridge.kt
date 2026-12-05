package com.wander.eclogae.video

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import com.wander.eclogae.NetworkProxyManager
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

internal class VideoBridge private constructor(private val appContext: Context) : EventChannel.StreamHandler {
  companion object {
    private val taskIdPattern = Regex("[A-Za-z0-9_][A-Za-z0-9_.-]*")
    private var instance: VideoBridge? = null
    @Synchronized fun get(context: Context): VideoBridge =
      instance ?: VideoBridge(context.applicationContext).also { instance = it }
  }

  private val main = Handler(Looper.getMainLooper())
  private val workers = Executors.newCachedThreadPool()
  private val timeouts = Executors.newSingleThreadScheduledExecutor { Thread(it, "video-timeouts").apply { isDaemon = true } }
  private val youtubeDL = YoutubeDL.getInstance()
  private val active = ConcurrentHashMap.newKeySet<String>()
  private val updating = AtomicBoolean()
  private var initialized = false
  private var cachedVersion: String? = null
  private val cookies = File(appContext.filesDir, "video/cookies.txt")
  private var messenger: BinaryMessenger? = null
  private var methodChannel: MethodChannel? = null
  private var eventChannel: EventChannel? = null
  private var eventSink: EventChannel.EventSink? = null

  fun attach(engine: FlutterEngine) {
    val next = engine.dartExecutor.binaryMessenger
    if (messenger === next) return
    methodChannel?.setMethodCallHandler(null)
    eventChannel?.setStreamHandler(null)
    eventSink = null
    messenger = next
    methodChannel = MethodChannel(next, "eclogae/video_bridge").apply { setMethodCallHandler(::handleCall) }
    eventChannel = EventChannel(next, "eclogae/video_events").apply { setStreamHandler(this@VideoBridge) }
  }

  override fun onListen(arguments: Any?, events: EventChannel.EventSink?) { eventSink = events }
  override fun onCancel(arguments: Any?) { eventSink = null }

  private class Failure(val code: String, message: String, cause: Throwable? = null) : Exception(message, cause)

  private fun handleCall(call: MethodCall, result: MethodChannel.Result) {
    workers.execute {
      try {
        val value = when (call.method) {
          "ensureReady" -> {
            ensureInitialized()
            mapOf("version" to version(), "hasCookies" to hasCookiesFile())
          }
          "probe" -> withRequest(call, call.optionalId("requestId") ?: "probe_${UUID.randomUUID()}") { request, id ->
            probe(request, id, call.argument<Boolean>("flat") == true)
          }
          "download" -> withRequest(call, call.taskId()) { request, id -> download(call, request, id) }
          "cancel" -> youtubeDL.destroyProcessById(call.taskId())
          "update" -> update(call.argument<Boolean>("nightly") == true)
          "setCookies" -> setCookies(call.argument<String>("text"))
          "hasCookies" -> hasCookiesFile()
          else -> {
            main.post { result.notImplemented() }
            return@execute
          }
        }
        main.post { result.success(value) }
      } catch (e: Exception) {
        val code = when (e) {
          is Failure -> e.code
          is YoutubeDL.CanceledException, is InterruptedException -> "CANCELED"
          else -> "YTDLP"
        }
        val message = (e.message ?: e.javaClass.simpleName).lines().filter { it.isNotBlank() }.takeLast(20).joinToString("\n")
        main.post { result.error(code, message, null) }
      }
    }
  }

  private fun MethodCall.string(key: String) = requireNotNull(argument<String>(key)) { "Missing $key" }

  private fun MethodCall.optionalId(key: String) = argument<String>(key)?.also {
    require(taskIdPattern.matches(it)) { "Invalid $key" }
  }

  // 0.18.1 passes the process ID to a shell when destroying child processes.
  private fun MethodCall.taskId() = string("taskId").also {
    require(taskIdPattern.matches(it)) { "Invalid task ID" }
  }

  @Synchronized private fun ensureInitialized() {
    if (initialized) return
    try {
      youtubeDL.init(appContext)
      initialized = true
    } catch (e: Exception) {
      throw Failure("INIT", "yt-dlp initialization failed: ${e.message}", e)
    }
  }

  @Synchronized private fun version(): String {
    cachedVersion?.let { return it }
    val version = youtubeDL.version(appContext) ?: youtubeDL.execute(YoutubeDLRequest(emptyList()).addOption("--version"), null, null).out.trim()
    check(version.isNotEmpty()) { "yt-dlp returned an empty version" }
    cachedVersion = version
    return version
  }

  private fun update(nightly: Boolean): Map<String, String> {
    synchronized(active) {
      if (active.isNotEmpty() || !updating.compareAndSet(false, true)) throw Failure("BUSY", "yt-dlp is in use")
    }
    try {
      synchronized(this) {
        ensureInitialized()
        val channel = if (nightly) YoutubeDL.UpdateChannel.NIGHTLY else YoutubeDL.UpdateChannel.STABLE
        val status = youtubeDL.updateYoutubeDL(appContext, channel)
        cachedVersion = null
        return mapOf("status" to (status?.name ?: "ALREADY_UP_TO_DATE"), "version" to version())
      }
    } finally {
      updating.set(false)
    }
  }

  private fun <T> withRequest(call: MethodCall, id: String, run: (YoutubeDLRequest, String) -> T): T {
    val url = call.string("url")
    require(!url.startsWith('-')) { "Expected a URL" }
    val cookieCopy = if (call.argument<Boolean>("useCookies") == true) File(appContext.cacheDir, "ytdlp_cookies/$id.txt") else null
    synchronized(active) {
      if (updating.get() || !active.add(id)) throw Failure("BUSY", "yt-dlp is updating or the process ID is in use")
    }
    try {
      ensureInitialized()
      val request = YoutubeDLRequest(url)
        .addOption("--ignore-config").addOption("--no-update").addOption("--encoding", "utf-8")
        .addOption("--socket-timeout", 20).addOption("--cache-dir", File(appContext.filesDir, "ytdlp-cache").absolutePath)
      NetworkProxyManager.getProxyUrlFor(appContext, url)?.let { request.addOption("--proxy", it) }
      if (cookieCopy != null) synchronized(cookies) {
        if (hasCookiesFile()) {
          cookieCopy.parentFile!!.mkdirs()
          cookies.copyTo(cookieCopy, overwrite = true)
          request.addOption("--cookies", cookieCopy.absolutePath)
        }
      }
      return run(request, id)
    } finally {
      try {
        cookieCopy?.let { Files.deleteIfExists(it.toPath()) }
      } finally {
        active.remove(id)
      }
    }
  }

  private fun probe(request: YoutubeDLRequest, id: String, flat: Boolean): String {
    request.addOption("-J")
    if (flat) request.addOption("--flat-playlist").addOption("--yes-playlist") else request.addOption("--no-playlist")
    val timedOut = AtomicBoolean()
    val timeout = timeouts.schedule({
      timedOut.set(true)
      youtubeDL.destroyProcessById(id)
      Unit
    }, if (flat) 180L else 90L, TimeUnit.SECONDS)
    try {
      return youtubeDL.execute(request, id, null).out
    } finally {
      timeout.cancel(false)
      if (timedOut.get()) throw Failure("TIMEOUT", "yt-dlp probe timed out")
    }
  }

  private fun download(call: MethodCall, request: YoutubeDLRequest, id: String): Map<String, String?> {
    val dir = File(call.string("workDir"))
    dir.mkdirs()
    request.addOption("--no-playlist").addOption("-f", call.string("format"))
      .addOption("-o", File(dir, "a.%(ext)s").absolutePath).addOption("--write-info-json")
      .addOption("--fixup", "never").addOption("--no-mtime").addOption("--retries", 5)
      .addOption("--fragment-retries", 10).addOption("-N", 4)
    var lastProgress: Long? = null
    val response = youtubeDL.execute(request, id, false) { progress, eta, line ->
      val now = SystemClock.elapsedRealtime()
      val previous = lastProgress
      if (previous == null || now - previous >= 250 || progress >= 100f) {
        lastProgress = now
        main.post {
          eventSink?.success(mapOf("taskId" to id, "percent" to progress.toDouble(), "etaSec" to eta, "line" to line))
        }
      }
    }
    val files = dir.listFiles().orEmpty().filter { it.isFile }
    val excluded = listOf(".part", ".ytdl", ".info.json", ".tmp")
    val media = files.filterNot { file -> excluded.any { file.name.endsWith(it) } }.maxByOrNull { it.length() }
      ?: throw Failure("YTDLP", "${response.err}\nNo downloaded media file in $dir")
    val info = files.find { it.name == "a.info.json" } ?: files.find { it.name.endsWith(".info.json") }
    return mapOf("path" to media.absolutePath, "infoJsonPath" to info?.absolutePath)
  }

  private fun hasCookiesFile() = cookies.isFile && cookies.length() > 0

  private fun setCookies(text: String?): Boolean = synchronized(cookies) {
    if (text.isNullOrBlank()) {
      Files.deleteIfExists(cookies.toPath())
    } else {
      val normalized = text.removePrefix("\uFEFF").replace("\r\n", "\n").replace("\r", "\n").trimStart()
      val content = if (normalized.startsWith("# Netscape") || normalized.startsWith("# HTTP Cookie File")) normalized
        else "# Netscape HTTP Cookie File\n$normalized"
      val dir = Files.createDirectories(cookies.toPath().parent)
      val temp = Files.createTempFile(dir, "cookies", ".tmp")
      try {
        temp.toFile().writeText(content)
        Files.move(temp, cookies.toPath(), StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING)
      } finally {
        Files.deleteIfExists(temp)
      }
    }
    hasCookiesFile()
  }
}
