# Eclogae（原 Namida「在线曲库 & 悬浮歌词」）项目交接文档（Stage 0 ~ Stage 9 完成，进入真机反馈精修）

> **更新时间**：2026-12-11
>
> **当前分支**：`feat/stage8-video-audio`（HEAD `c5213282`，已推送至 `origin/feat/stage8-video-audio`；`main` 位于 `a492bcb6`，包含 Stage 0 ~ Stage 7 + UX 综合修复）
>
> **当前状态**：✅ **Stage 8（yt-dlp 视频链接音频提取）+ Stage 9（五平台专辑详情与候选搜索、歌单默认曲目号、单曲/歌单隔离下载进阶设置、悬浮歌词无变化自动隐藏与纯音乐过滤、恢复播放位置双槽位）全部落地并 CI 全绿出包**（Run [48720306838](https://github.com/hikjesen/Eclogae/actions/runs/48720306838)，`dart analyze` 0 报错 + **79/79 单元测试通过**，ARM64 APK `eclogae-arm64-apk` 已上传）。
>
> **下次会话首要任务（用户压缩上下文后直接接手）**：按 **第 7.1 节** 规划落实用户真机首测反馈的 **3 项修复**（详情页 4 按钮合一排、「仅更改文件夹名」开关统一默认关闭、修复网易云单曲搜索 & QQ 歌单搜索 `try max num` / `max retry` 报错），验收通过后合并 `feat/stage8-video-audio` 回 `main`。

---

## 1. 项目目标与工作区拓扑

- **项目身份（Stage 6.5 起独立演进，不再跟踪上游 Namida 更新）**：
  - **应用名**：`Eclogae`
  - **作者署名**：`Hiko & Wan`（**严禁使用 `hikjesen` 作为应用内作者名**）
  - **Android `applicationId` / `namespace` / Kotlin 包路径**：`com.wander.eclogae`
  - **Dart 包名**：`eclogae`（全库 `package:eclogae/...`）
  - **原生平台通道**：`eclogae`、`eclogae/storage`、`eclogae/lx_bridge`、`eclogae/lx_events`、`eclogae/floating_lyrics`、`eclogae/video_bridge`、`eclogae/video_events`
- **项目核心能力**：高定制化音乐播放器底座 + 「在线曲库」（五平台歌曲/歌单搜索与专辑详情、第三方 `.js` 音源导入、主播放器原生在线试听、单曲/歌单/专辑/视频统一队列下载与下载前进阶元数据编辑、yt-dlp 视频链接无损音频提取与 1:1 封面裁剪）+ **Android 原生轻量悬浮歌词**（自定义配色/描边/取色、翻译/罗马音拆分、无变化自动隐藏、纯音乐提示过滤、锁定穿透与解锁通知）+ **双槽位播放位置恢复**（当天保留 0 点失效 + 永久保留）。
- **本地工作区**：
  - 主开发仓库：`d:\namida项目\namida`（远端 `origin` = `https://github.com/hikjesen/Eclogae.git`）
  - 只读参考仓库：`d:\namida项目\lx-music-mobile`（构建 `assets/lx/music-sdk-bundle.js` 的上游源码；**切勿直接改该仓库**，所有补丁通过 `tools/lx_music_sdk/build.mjs` 的 `sourceEdits` 维护）
- **开发与验收约束**：
  - 本机无 Flutter / Dart / Java / Gradle 环境（本机有 `git`、`gh`、`node`、`npm`、`py`、`codex`），Dart 分析、单测与 ARM64 Release APK 依赖 GitHub Actions；`tools/lx_music_sdk` 可在本机直接 `node build.mjs` + `node smoke_test.mjs` + 联网实测。
  - **严禁提交任何第三方自定义音源 `.js` 文件、第三方音源链接、Cookie、私密 Token、个人敏感凭据或 APK 二进制文件入库**。
  - **用户可见界面命名规范**：应用品牌统一为 `Eclogae`；在线模块统一使用「在线曲库」「在线曲库设置」「在线试听」「悬浮歌词」「视频解析」等命名（去 "LX" 化）。

---

## 2. 强制治理与协作规则（必读 `agent.md` & `AGENTS.md`）

1. **主控 Agent 统筹，Codex CLI 负责编码**：Antigravity 负责架构把关、真网/源码核验、Diff 审阅与 CI 验收；编码交由 Codex CLI 串行执行（因额度紧张，**不要一下子开 4-5 个并行子代理**）。
2. **当前用户指定的 Codex 模型与额度红线**：
   - 默认使用官方通道 **`gpt-6.2-astra`**，思考强度 **`high`**，**`service_tier="default"`**（严禁开启 `fast`）。
   - **额度耗尽绝不自动回退**：遇到 `You've hit your usage limit` 时**必须立刻停止、不要回退到 `aihub` 或其他通道/模型**，直接通知用户换号后再继续。
3. **绝对单向调用（严禁回调）**：只允许 Antigravity 单向调用 Codex，严禁任何反向调用或套娃。
4. **先核验再行动 & 双向质疑**：不盲信历史代码、上游修复或 Claude/GPT 方案，先对照本地代码和实网测试确认真因。
5. **严格约束 GPT 防御性编程**：禁止无意义判空、套娃 `try/catch`、静默吞错、冗余 fallback、落盘一次性自证报告；仅在外部边界做校验。
6. **文档纯更新加 `[skip ci]`**：仅改文档时 commit message 末尾带 `[skip ci]`，避免空耗 Android 构建。

---

## 3. Codex CLI 已验证调用方式（Windows PowerShell 5.1）

- **已验证二进制**：`C:\Users\HiKJeSen\AppData\Local\Programs\OpenAI\Codex\bin\codex.exe`（`v0.172.0`）。
- **推荐非交互调用模板**（将 UTF-8 Prompt 写入 scratch 文件再用管道喂给末尾 `-`，彻底避免 PowerShell 5.1 引号和中文编码坑）：
  ```powershell
  Set-Location 'd:\namida项目\namida'
  Get-Content -Raw -Encoding UTF8 '<scratch>\prompt.txt' | & 'C:\Users\HiKJeSen\AppData\Local\Programs\OpenAI\Codex\bin\codex.exe' exec --ephemeral -s workspace-write -m gpt-6.2-astra -c 'model_reasoning_effort="high"' -c 'service_tier="default"' -
  ```
- **PowerShell 5.1 避坑**：不支持 `&&` / `||`；`gh api ... | py -c` 在管道里会带 UTF-8 BOM，Python 侧需 `.lstrip('\ufeff')`。

---

## 4. 全阶段里程碑构建与真机验收记录

| 阶段 | 分支 / Commit | CI Run | Artifact 大小 | 验收结论 |
| :--- | :--- | :--- | :--- | :--- |
| **Stage 0 ~ Stage 6.5** | `main` (`v8.6.7-eclogae-stage6.5`) | [45819402466](https://github.com/hikjesen/Eclogae/actions/runs/45819402466) | `50,554,751 bytes` | ✅ Clean-Room 兼容包、QuickJS 双引擎、在线曲库下载/试听/歌单、Android 原生悬浮歌词、Eclogae 独立化重塑 |
| **Stage 7 + UX 综合修复** | `main` (`a492bcb6`) | [47490605748](https://github.com/hikjesen/Eclogae/actions/runs/47490605748) | `50,521,361 bytes` | ✅ 五平台原生评论区、统一 Material 下拉刷新、目录级判重与批次保序、搜索历史下拉、主设置 5 按钮合一排（21/21 单测通过） |
| **Stage 8（视频链接提取音频）** | `feat/stage8-video-audio` (`817b50e7`) | [47501631776](https://github.com/hikjesen/Eclogae/actions/runs/47501631776) (`2m31s` + `15m46s`) | `69,906,494 bytes` (`66.67 MB`) | ✅ `junkfood02:youtubedl-android:0.18.1` + QuickJS + FFI FFmpeg 无损重封装与 1:1 封面裁剪、双轨统一队列（42/42 单测通过） |
| **Stage 9（专辑/进阶下载/悬浮歌词自动隐藏/双槽位）** | `feat/stage8-video-audio` (`db8c2bf7`..`c5213282`) | [48720306838](https://github.com/hikjesen/Eclogae/actions/runs/48720306838) (`3m02s` + `15m08s`) | `68,823,323 bytes` (zip) | ✅ 五平台专辑详情与候选搜索、歌单默认曲目号、下载前进阶设置、悬浮歌词无变化自动隐藏与纯音乐过滤、恢复播放位置双槽位（**79/79 单测通过**），已上真机验证并收集到 3 项待精修反馈（见第 7.1 节） |

- **固定签名与 CI**：[.github/workflows/android-eclogae-build.yml](../.github/workflows/android-eclogae-build.yml) 已拆为快速 `check` job（`dart analyze` + 8 组定向单测，约 3 分钟）和 `build_android_arm64`（`needs: check`，约 15 分钟）。所有 `com.wander.eclogae` Release APK 均可直接覆盖安装保留数据。

---

## 5. Stage 8 & Stage 9 新增模块全景清单

### 5.1 Stage 8：内置视频解析提取音频
- **Android 原生层**：
  - `android/app/build.gradle.kts`：引入 `io.github.junkfood02.youtubedl-android:library:0.18.1`（仅 `:library`，不引入 `:ffmpeg`/`:aria2c`；Python 3.12 + 16KB 对齐 `libqjs.so` + 内置 `yt-dlp 2025.11.12` 含 `yt_dlp_ejs`）；开启 `packaging.jniLibs.useLegacyPackaging = true`。
  - `android/app/proguard-rules.pro`：保留 `com.yausername.**`、`com.fasterxml.jackson.**`、`org.apache.commons.compress.**`。
  - `android/.../com/wander/eclogae/video/VideoBridge.kt`：`MethodChannel("eclogae/video_bridge")` + `EventChannel("eclogae/video_events")`，支持 `ensureReady` / `probe` / `download`（`--write-info-json --fixup never --no-mtime --no-update`）/ `cancel` / `update`（BUSY 锁）/ `setCookies` / `hasCookies`，自动透传 `NetworkProxyManager.getProxyUrlFor(...)`；在 `NamidaAppChannels.kt` 注册。
  - `FAudioTagger.kt` L465 修复为 `audioFile.tagOrCreateAndSetDefault` 以支持新重封装无标签音频一次写标。
- **Dart 业务与 UI**：
  - `lib/lx_music/video/`：`video_contracts.dart`、`video_naming.dart`、`video_bridge.dart`、`video_parser.dart`（B 站 `?p=N` 剥离高亮 + 公共 `view` API 补全多P标题/时长/封面、`b23.tv` HEAD 跟跳、YouTube `RD*` 剥离与列表展开）、`video_acquirer.dart`（FFprobe 查音轨 + `NamidaFFMPEG` 无损重封装 `.m4a/.flac/.mp3/.ogg` + 1:1 居中裁封面）、`video_parse_page.dart`。
  - 3 处入口：在线曲库顶栏设置左地球图标（`namida_converter_ext.dart`）、来源下拉「视频解析」、主搜索框粘贴视频链接自动跳转（`lx_music_page.dart`）；设置页新增 yt-dlp 版本/热更新/Nightly/Cookie 卡片（`lx_settings_page.dart`）。

### 5.2 Stage 9：4 波新增能力
1. **五平台专辑 SDK 与 Dart 专辑链路**（`db8c2bf7`、`1c410061`）：
   - `tools/lx_music_sdk/`：导出 `getAlbumDetail` RPC，复用上游 `kw/kg/mg` 的 `album.js`（并在 `build.mjs` 补空值保护），新增 `txAlbum.js`（`signRequest` 合并 `GetAlbumDetail` + `GetAlbumSongList`，复用 `txSongList.filterListDetail`）与 `wyAlbum.js`（`eapiRequest('/api/v1/album/{id}')` + 复用 `wyMusicDetail.getList` 分批拉全量音质权限）。
   - `lib/lx_music/album_candidates.dart` + `open_album_for.dart`：纯 Dart 候选归并（复用 `musicSearch` 按 `source:albumId` 去重、统计命中次数与 `containsSong` 排序）+ 分平台懒加载候选弹窗。
   - `lib/lx_music/lx_songlist_detail_page.dart`：泛化 `LxCollectionKind { songlist, album }` 与 `.album(...)` 命名构造，区分路由 `isSameRouteAs`；接入 5 处入口（`lx_track_tile.dart`、`lx_lyrics_sheet.dart`、`lx_preview_player.dart`、`general_popup_dialog.dart`、`miniplayer_base.dart`、`wide_screen_player_page.dart`）。
2. **歌单默认曲目号 + 下载前进阶设置 + 取消视频多P数字前缀**（`bf8cbf99`）：
   - `lib/lx_music/download_meta_resolver.dart`：冻结纯模型 `LxBatchKind`、`MetaSource`、`SingleMetaEdit`、`BatchMetaEdit`、`DownloadMeta`、`resolveSingle`、`resolveBatch`；单曲与批量严格隔离；`LxDownloadPayload.meta` 为下游唯一数据源，队列判重按 `identityKey`，磁盘判重按最终路径。
   - `lib/lx_music/widgets/lx_download_advanced_editor.dart`：`LxSingleMetaEditor`、`LxBatchMetaEditor`（文件夹名 + 「仅更改文件夹名」开关 + 统一艺术家 + 统一前后缀 + 重排起始曲目号 + 逐条改名与曲目号）与 `LxDownloadAdvancedDialog`。
   - 视频多P取消文件名强制 `01 - ` 前缀（`video_naming.dart` 仅用清洗后的标题，曲目号交由音频标签和顺序队列承载）；`video_acquirer.dart` 尊重 `artistLocked` 不让 `info.json` 覆盖用户手改艺术家。
3. **悬浮歌词无变化自动隐藏与纯音乐过滤**（`f2778582`）：
   - `lib/floating_lyrics/idle_hide_state.dart`、`instrumental_line_filter.dart`、`floating_lyrics_controller.dart`、`floating_lyrics_models.dart`、`floating_lyrics_settings_page.dart`（Kotlin 零改动）：拆分 `envSuppressed` 与 `idleHidden`，默认开启 60 秒（10–600 秒步进 10 秒可调），切非空行或暂停恢复播放即唤醒；在 `forUiDisplay()` 前过滤纯音乐提示行及同时间戳翻译/罗马音，不影响应用内歌词页。
4. **恢复上次播放位置双槽位**（`6bc378d3`）：
   - `lib/controller/resume_position_policy.dart`、`lib/class/track.dart`、`lib/youtube/class/youtube_id_stats.dart`、`lib/controller/indexer_controller.dart`、`lib/youtube/controller/youtube_id_stats_manager.dart`、`lib/base/audio_handler.dart`、`lib/controller/settings.player.dart`、`lib/ui/widgets/settings/playback_settings.dart`：
   - `PlayableItemStats` 新增可空 `pdt`（`lastPositionUpdatedAtMs`），读时判定本地日期过期（不物理清库刷 `_mt`）；左槽 `minTrackDurationToRestoreLastPosTodayInMinutes`（默认 `0` 总是恢复，次日 0:00 失效），右槽沿用旧键（默认 `20m` 永久保留）。

---

## 6. 关键已核验技术备忘（避免踩坑）

1. **依赖版本锁定（`pubspec.yaml`）**：
   - `media_kit_video` 锁在 `aeb1a71eba70b673d6edac5f96cdc3c18b19ac0b`（防上游 AGP 9 破坏 AGP 8 构建）。
   - `just_audio`、`just_audio_platform_interface`、`just_audio_web` 均在 `dependency_overrides` 锁在 `4b4867de93dc01b356681c7c24cfd88a5b1d4005`（因上游 2026-12-06 的 `c060deb1` 移除 `isMainPlayer` 参数导致 `player_controller.dart:1345` 报错，且 `packages_compat/basic_audio_handler` 也依赖 `just_audio`）。
2. **Android 悬浮歌词与息屏状态**：`FloatingLyricsSettings.locked` 默认为 `false`（未锁定时自由拖动、锁定时触摸穿透），因此 `idleActive` **绝不能**要求 `s.locked == true`；且 `idleActive` 不含 `_isScreenOn`（息屏/亮屏由 `onScreenOff`/`onScreenOn` 独立控制计时器启停，避免息屏触发 `_syncOverlay` 清空已隐藏状态）。
3. **纯音乐过滤必须在 `forUiDisplay()` 之前做**：`uiLyricsLines`、`highlightTimestampsMap`、`lineResolver` 三者下标强绑定，直接删 `_lines` 元素会索引错位。
4. **切勿在子页面嵌套 Flutter `PopScope(canPop: false)`**：`MainPage` 使用旧版 `NamidaPopScope`，返回键拦截统一挂 `NamidaNavigator.popPage()`。
5. **FFI FFmpeg 必须传 `noTimeout: true`**：`_FFMPEGExecuterFFI.ffmpegExecute` 默认 10s 超时，音视频重封装/封面裁剪必须传 `noTimeout: true`。
6. **`MediaInfo.getAudioStream()` 会回退第一条流**：视频重封装前必须显式过滤 `s.streamType == StreamType.audio`。
7. **ExoPlayer 单曲循环切勿在 `STATE_ENDED` 硬 `seek(0)`**；**`LxHttpProxy` 使用 `rhttp`（Rust）发送请求**（不受 Android `network_security_config.xml` 限制，但明文 HTTP 在移动网络仍更易被运营商/风控干扰）。

---

## 7. 下次会话优先待办与已查明技术规划（2026-12-11 真机首测反馈）

> **说明**：以下 3 项均来自用户刚安装 Run `48720306838` 真机实测后的直接反馈，已完成上游源码调查与本机实网复现，**尚未修改业务代码**。用户 `/compact` 压缩上下文后，先就第 2 项的 1 个小细节确认一眼，即可直接派 1–2 轮 `gpt-6.2-astra (high)` 串行修复、本机实测 SDK、推 CI 出新包。

### 7.1 三项待修清单与调查实锤

#### 待修 1：专辑 / 歌单详情页顶部 4 个操作按钮合一排（UI 精修）
- **真机现象**（用户截图 `Re*Collection` 专辑页）：`播放全部`、`下载全部`、`进阶下载` 占满第一排，第 4 个按钮 `多选` 被挤到第二排显得割裂。
- **代码位置**：[`lib/lx_music/lx_songlist_detail_page.dart`](../lib/lx_music/lx_songlist_detail_page.dart)（`_buildHeader` 约 L385-415，当前用 `Wrap` + 4 个默认内边距 `NamidaButton`）。
- **修复规划**：
  - 将顶部 4 个按钮改为**单排 `Row`**（4 个 `Expanded` 或紧凑水平 `padding` + 合理 `spacing: 6` + `FittedBox`/`maxLines: 1`，窄屏 360dp 下 4 个按钮稳稳同排显示、绝不折成两排；可参考 Stage 7 主设置页 5 按钮合一排的紧致审美，保持文字图标清晰可读）。
  - 顺手检查 `_multiSelect` 展开后的次级操作栏（`已选 N 首`、`全选`、`下载所选`、`进阶下载`、`取消`）和 `VideoParsePage` 按钮栏是否也有不美观的孤儿折行，一并收整。

#### 待修 2：进阶设置「仅更改文件夹名」开关统一默认关闭（按需开启）
- **用户指令**：「进阶设置里面的那个仅更改文件夹名开关统一改成关闭吧。按需开启。」
- **代码位置**：
  - [`lib/lx_music/download_meta_resolver.dart`](../lib/lx_music/download_meta_resolver.dart) L3：当前 `bool defaultOnlyFolderFor(LxBatchKind kind) => kind != LxBatchKind.videoParts;`（即歌单/专辑/多选默认 `true`，仅视频多P默认 `false`）。
  - [`test/download_meta_resolver_test.dart`](../test/download_meta_resolver_test.dart) L48-61：对应默认值的断言需同步更新。
- **修复规划 & 开工前需 1 句话确认的边界**：
  - 将 `defaultOnlyFolderFor(LxBatchKind kind)` 统一改为 `false`（或在 `LxBatchMetaEditor` 中所有批量场景默认关闭开关，用户需要保留原专辑名只改文件夹名时手动打开）。
  - **【动工前须向用户确认 1 句话】**：当用户**不打开进阶设置、直接点“下载全部”下载普通歌单**（`edit == null`）时：
    - **选项 A**：`defaultOnlyFolderFor` 全局统一 `false`（即普通歌单直下也会把 `album` 标签写成歌单名；专辑页直下写专辑名，视频多P直下写视频主标题）。
    - **选项 B**：**仅在打开进阶设置时**开关默认关闭（方便改歌单名顺手改专辑标签）；不点进阶设置直接点普通歌单“下载全部”时，仍保留每首歌原本的专辑名标签不被歌单名覆盖（专辑页与视频多P本身名称就是专辑名，写入无妨）。

#### 待修 3：修复网易云单曲搜索（`wy search`）& QQ 歌单搜索（`tx searchSonglist`）报「最大尝试次数」
- **已完成的上游调查 + 本机 Node 真网复现实锤（2026-12-11）**：
  1. **网易云单曲搜索（`wy search` -> 稳定报 `wy search: try max num`）**：
     - **已查明真实根因**：本地 `lx-music-mobile` 已含上游 `238b87cc`（2026-02-02，同 desktop `#2666`），把搜索从 `/api/cloudsearch/pc` 切成了 `/api/search/song/list/page`。**本机 Node 实网测试证实**：网易云目前对无登录的 `eapiRequest('/api/search/song/list/page', ...)`（无论带不带 `os=pc` Cookie/Header）**100% 返回 HTTP 200 `{"code":400,"message":"搜索结果空，请稍后重试"}`**，重试 3 次后稳定抛出 `wy search: try max num`！
     - **本机实网已验证可用的修法**：同期实测 **`eapiRequest('/api/cloudsearch/pc', { s: str, type: 1, limit, total: page == 1, offset: limit * (page - 1) })`**（走 `https://interface.music.163.com/eapi/batch`）**100% 返回 HTTP 200 + 完整 `result.songs`（自带 `privilege.maxbr` / `maxBrLevel`、`ar`、`al`、`dt`）与 `result.songCount`**！
     - **具体改造**（全部在 `tools/lx_music_sdk/build.mjs` 的 `sourceEdits` 完成，不改 `../lx-music-mobile`）：
       - 在 `sourceEdits['musicSdk/wy/musicSearch.js']` 中切回 `/api/cloudsearch/pc`，移除 `item = item.baseInfo.simpleSongData`，解析回 `result.result.songs || []` 与 `result.result.songCount || 0`（精确逆转 `238b87cc`）。
       - 在 `sourceEdits['musicSdk/wy/utils/index.js']` 中将 `http://interface.music.163.com/eapi/batch` 升级为 `https://interface.music.163.com/eapi/batch`（避免明文 HTTP）。
       - 更新 `tools/lx_music_sdk/smoke_test.mjs` 对应 fixture 与本机实网验证。
  2. **QQ 歌单搜索（`tx searchSonglist` -> 手机端报 `max retry` / `try max num`）**：
     - **已查明上游现状与根因**：上游 `lyswhut/lx-music-desktop` 和 `lyswhut/lx-music-mobile` 最新版 `tx/songList.js` 的 `search()` 均仍停留在极其古老的**明文 HTTP 接口** `http://c.y.qq.com/soso/fcgi-bin/client_music_search_songlist` + 假冒 `MSIE 9.0` 的 UA，遇到移动网络/代理 IP 易触发风控返回非 0 `code`（连试 6 次后抛 `max retry`）。
     - **本机实网已验证的现代替代方案**：直接改用 QQ 音乐现代 HTTPS 签名通道 **`signRequest`（`https://u.y.qq.com/cgi-bin/musics.fcg?sign=...`，与 `tx/musicSearch.js`、`txAlbum.js` 完全同源）**，调用 `music.search.SearchCgiService / DoSearchForQQMusicDesktop` 且传 **`search_type: 3`**（歌单搜索）：
       ```js
       comm: {
         _channelid: '0', _os_version: '6.2.9200-2', ct: '19', cv: '2151',
         guid: '1F70E520B2EAA7D25E11760783C53CA9', patch: '118',
         psrf_access_token_expiresAt: 0, psrf_qqaccess_token: '', psrf_qqopenid: '', psrf_qqunionid: '',
         tmeAppID: 'qqmusic', tmeLoginType: 0, uin: '0', wid: '7223299733393904664',
       },
       req: {
         module: 'music.search.SearchCgiService',
         method: 'DoSearchForQQMusicDesktop',
         param: { query: text, page_num: page, num_per_page: limit, search_type: 3, remoteplace: 'txt.newclient.playlist', grp: 1 },
       }
       ```
       - **实测结果（2026-12-11 本机 Node）**：返回 `code: 0, req.code: 0, sum: 311`，`req.data.body.songlist.list` 完整包含 `dissid`、`dissname`、`creator.name`、`createtime`、`imgurl`（已是 `https://`）、`introduction`、`listennum`、`song_count`（下轮实施时核对一条完整样本的所有字段名并映射为标准 `LxSonglistSearchResult` 结构即可）。
       - **注意**：同时顺手核实 `tx/songList.js` `getListDetail`（点进 QQ 歌单详情）在手机端是否也有 `try max num` 风险（上游 `60a97986` 已有 `getListDetail2` 走 `https://u.y.qq.com/cgi-bin/musicu.fcg` 回退，本项目已带该代码）。
     - **具体改造**：新增 `tools/lx_music_sdk/txSonglistSearch.js`（或在 `entry.js` 接管 `tx` 的 `searchSonglist` 走 `signRequest` + `search_type: 3`），重建 `assets/lx/music-sdk-bundle.js`，更新 `smoke_test.mjs` 并在本机 Node 实测 5 平台 `search` + `searchSonglist` + `getSonglistDetail` + `getAlbumDetail` 全绿！

### 7.2 下次会话施工建议步骤
1. 开局 1 句话向用户确认待修 2 的边界（仅进阶设置开关默认关 vs 普通歌单直下也默认写歌单名为专辑）。
2. **波次 A（SDK 修复 + 本机实测）**：派 1 次 `gpt-6.2-astra (high)` 修复 `wy/musicSearch.js`（切回 `/api/cloudsearch/pc` + HTTPS）与 `tx` `searchSonglist`（切现代 `signRequest` `search_type: 3`），重建 `assets/lx/music-sdk-bundle.js` 并更新 `smoke_test.mjs`；主控在本机 Node 跑完 5 平台真网冒烟（全绿再进下一步）。
3. **波次 B（UI + 开关默认值）**：派 1 次 `gpt-6.2-astra (high)` 完成详情页 4 按钮单排收口 + 「仅更改文件夹名」开关默认关闭 + 更新单测。
4. 推送跑 CI（`check` + ARM64 APK），真机复测通过后合回 `main` 并清理分支。

### 7.3 远期规划（合入 `main` 之后）
- 自主化/替换 `pubspec.yaml` 中仍指向 `MSOB7YY` 的上游 Git 插件（含 `just_audio`、`media_kit_video`、`external/party_relay`）与罗马音词典托管；
- 替换应用图标、启动图标别名与吉祥物（Jellyda / Namiween）；
- 按需增强：Android 息屏大批量下载前台保活 Service、歌单广场 / 排行榜浏览；
- 核心上游解耦与视觉重塑完成后，仓库转为私有长期维护（永不提交 APK 入库）。
