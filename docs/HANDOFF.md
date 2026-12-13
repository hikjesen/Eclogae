# Eclogae（原 Namida「在线曲库 & 悬浮歌词」）项目交接文档（Issue #3 稳定性收口待真机验收）

> **更新时间**：2026-12-13
>
> **当前分支**：`feat/issue3-hardening`（基于 `main` `a6a4e175` 推进，已同步至 `origin/feat/issue3-hardening`，**待真机安装验收后合入 `main`**）
>
> **当前状态**：✅ **Issue #3 稳定性与可复现性收口全部编码、审阅与云端 CI 全绿通过**（最终构建 Run [49121857753](https://github.com/hikjesen/Eclogae/actions/runs/49121857753)，`check` `2m32s` + `build_android_arm64` `9m50s`：`node smoke_test.mjs --offline` 5/5 fixture 通过、`dart analyze` 0 报错、纯 Dart 断言测试 `lx_track_matching_test.dart` 通过、**100/100 定向单测通过**、**7/7 `packages_compat` 独立单测通过**，ARM64 APK `eclogae-arm64-apk` = `68,835,570 bytes`）。按用户决策跳过原 P0-2（跨曲无缝播放与交叉淡化）。
>
> **下次会话起点**：真机覆盖安装 Run `49121857753` 产出的 `eclogae-arm64-apk` 验收后，将 `feat/issue3-hardening` fast-forward 合并进 `main` 并关闭或回复 Issue #3；若真机发现任何问题，直接在本分支修复。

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
   - 默认使用官方通道 **`gpt-6.3-astra`**，思考强度 **`max`**，**`service_tier="default"`**（严禁开启 `fast`）。
   - **额度耗尽绝不自动回退**：遇到 `You've hit your usage limit` 时**必须立刻停止、不要回退到 `aihub` 或其他通道/模型**，直接通知用户换号后再继续。
3. **绝对单向调用（严禁回调）**：只允许 Antigravity 单向调用 Codex，严禁任何反向调用或套娃。
4. **先核验再行动 & 双向质疑**：不盲信历史代码、上游修复或 Claude/GPT 方案，先对照本地代码和实网测试确认真因。
5. **严格约束 GPT 防御性编程**：禁止无意义判空、套娃 `try/catch`、静默吞错、冗余 fallback、落盘一次性自证报告；仅在外部边界做校验。
6. **文档纯更新加 `[skip ci]`**：仅改文档时 commit message 末尾带 `[skip ci]`，避免空耗 Android 构建。

---

## 3. Codex CLI 已验证调用方式（Windows PowerShell 5.1）

- **已验证二进制**：`C:\Users\HiKJeSen\AppData\Local\Programs\OpenAI\Codex\bin\codex.exe`（`v0.177.3`）。
- **推荐非交互调用模板**（将 UTF-8 Prompt 写入 scratch 文件再用管道喂给末尾 `-`，彻底避免 PowerShell 5.1 引号和中文编码坑）：
  ```powershell
  Set-Location 'd:\namida项目\namida'
  Get-Content -Raw -Encoding UTF8 '<scratch>\prompt.txt' | & 'C:\Users\HiKJeSen\AppData\Local\Programs\OpenAI\Codex\bin\codex.exe' exec --ephemeral -s workspace-write -m gpt-6.3-astra -c 'model_reasoning_effort="max"' -c 'service_tier="default"' -
  ```
- **PowerShell 5.1 避坑**：不支持 `&&` / `||`；`gh api ... | py -c` 在管道里会带 UTF-8 BOM，Python 侧需 `.lstrip('\ufeff')`。

---

## 4. 全阶段里程碑构建与真机验收记录

| 阶段 | 分支 / Commit | CI Run | Artifact 大小 | 验收结论 |
| :--- | :--- | :--- | :--- | :--- |
| **Stage 0 ~ Stage 6.5** | `main` (`v8.6.7-eclogae-stage6.5`) | [45819402466](https://github.com/hikjesen/Eclogae/actions/runs/45819402466) | `50,554,751 bytes` | ✅ Clean-Room 兼容包、QuickJS 双引擎、在线曲库下载/试听/歌单、Android 原生悬浮歌词、Eclogae 独立化重塑 |
| **Stage 7 + UX 综合修复** | `main` (`a492bcb6`) | [47490605748](https://github.com/hikjesen/Eclogae/actions/runs/47490605748) | `50,521,361 bytes` | ✅ 五平台原生评论区、统一 Material 下拉刷新、目录级判重与批次保序、搜索历史下拉、主设置 5 按钮合一排（21/21 单测通过） |
| **Stage 8（视频链接提取音频）** | `main` (`817b50e7`) | [47501631776](https://github.com/hikjesen/Eclogae/actions/runs/47501631776) (`2m31s` + `15m46s`) | `69,906,494 bytes` (`66.67 MB`) | ✅ `junkfood02:youtubedl-android:0.18.1` + QuickJS + FFI FFmpeg 无损重封装与 1:1 封面裁剪、双轨统一队列（42/42 单测通过） |
| **Stage 9（专辑/进阶下载/悬浮歌词自动隐藏/双槽位）** | `main` (`db8c2bf7`..`c5213282`) | [48720306838](https://github.com/hikjesen/Eclogae/actions/runs/48720306838) (`3m02s` + `15m08s`) | `68,823,323 bytes` (zip) | ✅ 五平台专辑详情与候选搜索、歌单默认曲目号、下载前进阶设置、悬浮歌词无变化自动隐藏与纯音乐过滤、恢复播放位置双槽位（79/79 单测通过） |
| **Stage 9 真机反馈精修 & SDK 搜索修复** | `main` (`100dc540`..`a8ac9012`) | [48731594400](https://github.com/hikjesen/Eclogae/actions/runs/48731594400) (`2m59s` + `15m02s`) | `68,826,537 bytes` (zip) | ✅ 网易云单曲搜索切回 HTTPS `/api/cloudsearch/pc` + 空歌单搜索判空修复、QQ 歌单搜索迁至现代 HTTPS `signRequest` (`search_type: 3`)、详情页 4 按钮与多选栏单排收口、进阶设置「仅更改文件夹名」默认关闭（普通歌单直下仍保留原专辑标签）；**80/80 单测通过**，真机验收通过并合入 `main` |
| **Issue #3 稳定性与可复现性收口** | `feat/issue3-hardening` (`aa49b5ba`..`27c665da`) | [49121857753](https://github.com/hikjesen/Eclogae/actions/runs/49121857753) (`2m32s` + `9m50s`) | `68,835,570 bytes` (zip) | ⏳ CI 全绿待真机验收：锁定子模块与全部 46 个 Git 依赖 SHA（含 `packages_compat` 与传递 overrides）、QQ 专辑 > 500 首分页修复 + 停滞保护、写标/入库失败分阶段断点重试、试听跨目录去歧义 + 换源版本词过滤 + 解除模型循环依赖、在线曲库/评论匹配/悬浮歌词白名单备份恢复；**SDK 5/5 离线 + 纯 Dart 断言 + 100/100 定向单测 + 7/7 compat 单测全过** |

- **固定签名与 CI**：[.github/workflows/android-eclogae-build.yml](../.github/workflows/android-eclogae-build.yml) 已拆为快速 `check` job（Node 22 离线 SDK 测试 + `dart analyze` + 纯 Dart 断言测试 + 11 组 Flutter 定向单测 + 2 组 `packages_compat` 独立单测，约 2.5 分钟）和 `build_android_arm64`（`needs: check`，约 10 分钟）。所有 `com.wander.eclogae` Release APK 均可直接覆盖安装保留数据。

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

### 5.2 Stage 9 & 真机反馈精修清单
1. **五平台专辑 SDK 与 Dart 专辑链路**（`db8c2bf7`、`1c410061`）：
   - `tools/lx_music_sdk/`：导出 `getAlbumDetail` RPC，复用上游 `kw/kg/mg` 的 `album.js`（并在 `build.mjs` 补空值保护），新增 `txAlbum.js`（`signRequest` 合并 `GetAlbumDetail` + `GetAlbumSongList`，复用 `txSongList.filterListDetail`）与 `wyAlbum.js`（`eapiRequest('/api/v1/album/{id}')` + 复用 `wyMusicDetail.getList` 分批拉全量音质权限）。
   - `lib/lx_music/album_candidates.dart` + `open_album_for.dart`：纯 Dart 候选归并（复用 `musicSearch` 按 `source:albumId` 去重、统计命中次数与 `containsSong` 排序）+ 分平台懒加载候选弹窗。
   - `lib/lx_music/lx_songlist_detail_page.dart`：泛化 `LxCollectionKind { songlist, album }` 与 `.album(...)` 命名构造，区分路由 `isSameRouteAs`；顶部 4 个操作按钮与多选栏均收整为单排紧凑胶囊（`LxMultiSelectBar` 同步复用于 `lx_music_page.dart`）；接入 5+ 处入口（`lx_track_tile.dart`、`lx_lyrics_sheet.dart`、`lx_preview_player.dart`、`general_popup_dialog.dart`、`miniplayer_base.dart`、`wide_screen_player_page.dart`）。
2. **歌单默认曲目号 + 下载前进阶设置 + 取消视频多P数字前缀**（`bf8cbf99`、`be24f448`）：
   - `lib/lx_music/download_meta_resolver.dart`：冻结纯模型 `LxBatchKind`、`MetaSource`、`SingleMetaEdit`、`BatchMetaEdit`、`DownloadMeta`、`resolveSingle`、`resolveBatch`；单曲与批量严格隔离；`LxDownloadPayload.meta` 为下游唯一数据源，队列判重按 `identityKey`，磁盘判重按最终路径。
   - `lib/lx_music/widgets/lx_download_advanced_editor.dart`：`LxSingleMetaEditor`、`LxBatchMetaEditor`（文件夹名 + 「仅更改文件夹名」开关统一默认关闭按需开启 + 统一艺术家 + 统一前后缀 + 重排起始曲目号 + 逐条改名与曲目号）与 `LxDownloadAdvancedDialog`（批量入口默认初始化 `BatchMetaEdit(onlyFolder: false)` 确保与界面一致）；不打开进阶设置直接点「下载全部」时，普通歌单保留原专辑名，专辑页与视频多P直下写入专辑名/视频标题。
   - 视频多P取消文件名强制 `01 - ` 前缀（`video_naming.dart` 仅用清洗后的标题，曲目号交由音频标签和顺序队列承载）；`video_acquirer.dart` 尊重 `artistLocked` 不让 `info.json` 覆盖用户手改艺术家。
3. **悬浮歌词无变化自动隐藏与纯音乐过滤**（`f2778582`）：
   - `lib/floating_lyrics/idle_hide_state.dart`、`instrumental_line_filter.dart`、`floating_lyrics_controller.dart`、`floating_lyrics_models.dart`、`floating_lyrics_settings_page.dart`（Kotlin 零改动）：拆分 `envSuppressed` 与 `idleHidden`，默认开启 60 秒（10–600 秒步进 10 秒可调），切非空行或暂停恢复播放即唤醒；在 `forUiDisplay()` 前过滤纯音乐提示行及同时间戳翻译/罗马音，不影响应用内歌词页。
4. **恢复上次播放位置双槽位**（`6bc378d3`）：
   - `lib/controller/resume_position_policy.dart`、`lib/class/track.dart`、`lib/youtube/class/youtube_id_stats.dart`、`lib/controller/indexer_controller.dart`、`lib/youtube/controller/youtube_id_stats_manager.dart`、`lib/base/audio_handler.dart`、`lib/controller/settings.player.dart`、`lib/ui/widgets/settings/playback_settings.dart`：
   - `PlayableItemStats` 新增可空 `pdt`（`lastPositionUpdatedAtMs`），读时判定本地日期过期（不物理清库刷 `_mt`）；左槽 `minTrackDurationToRestoreLastPosTodayInMinutes`（默认 `0` 总是恢复，次日 0:00 失效），右槽沿用旧键（默认 `20m` 永久保留）。
5. **SDK 五平台搜索稳定性修复**（`100dc540`、`a8ac9012`）：
   - `tools/lx_music_sdk/build.mjs`：网易云 EAPI 升级 `https://interface.music.163.com/eapi/batch`；单曲搜索切回 `/api/cloudsearch/pc` 修复无登录 `/api/search/song/list/page` 稳定返回 `code 400` 的 `try max num` 报错；网易云歌单搜索补齐 `body.result?.playlists || []` 判空修复 0 结果崩溃。
   - `tools/lx_music_sdk/txSonglistSearch.js` + `entry.js`：QQ 歌单搜索从老旧明文 `c.y.qq.com/soso/fcgi-bin/client_music_search_songlist` 迁至现代 HTTPS 签名接口 `signRequest` + `DoSearchForQQMusicDesktop`（`search_type: 3`），彻底消除移动端风控 `max retry`。

### 5.3 Issue #3 稳定性与可复现性收口（`feat/issue3-hardening`）
1. **构建基线完全锁定**（`aa49b5ba`、`054af728`）：
   - `external/party_relay` 子模块显式锚定至 `f89c858220b9c03fa8f7412f521ec0d885c2cc53`，移除 CI 两处 `git submodule update --remote`（实测 `check` 与 `build_android_arm64` 均检出同一 SHA）。
   - 根 `pubspec.yaml` 全部 46 个 Git 依赖（含 `dart_lrc` 锚定到上次绿灯构建的 `3d6ce9f1`）及 3 个 `packages_compat/*/pubspec.yaml` 全部锁定 40 位精确 `ref`，并补齐 4 处传递 Git 依赖 `dependency_overrides`（`dart_extensions`、`nampack`、`ffmpeg_kit_extended_flutter`、`super_clipboard`）。
2. **QQ 音乐专辑 > 500 首分页修复 + 详情页停滞保护 + CI 离线回归**（`122024c5`）：
   - `tools/lx_music_sdk/txAlbum.js` 接收 `page` 按 `(page - 1) * 500` 计算 `begin` 并回传当前页码，重打包 `assets/lx/music-sdk-bundle.js`；`smoke_test.mjs` 支持 `--offline` 并补齐 499/500/501/1001 离线翻页回归，接入 CI `check` job（`actions/setup-node@v7`）及 `packages_compat/{basic_audio_handler,playlist_manager}` 独立单测。
   - 新增 `lib/lx_music/lx_collection_paging.dart` + `test/lx_collection_paging_test.dart`：详情页全量拉取遇到页码未推进或重复空页且仍有剩余时判为不完整并中止下载提示用户，同时不误杀含正常去重/过滤曲目的常规尾页。
3. **下载写标/入库失败区分与按步骤断点重试**（`848d3f9d`）：
   - `LxDownloadStage` 拆分 `tagging('写入标签')` 与 `indexing('曲库入库')`（均不可取消）；`LxDownloadManager` 激活已有 `_CommittedAudio` + `reuseAudio` 链路，写标返回错误或 `Indexer` 返回 `null` 时抛出明确错误保留已落盘音频、歌词与封面，重试按失败阶段仅补写标或仅补入库（不重新下载、不生成第二份文件）。
   - `LxDownloadTaskCard` 升级五步进度条，失败时展示 `音频已保存：<相对路径>` 及分阶段按钮文案（`重试写入标签` / `重试曲库入库`）；新增 `test/lx_download_postprocess_test.dart`。
4. **纯函数解耦 + 试听本地匹配去歧义 + 自动换源版本过滤**（`4182d53c`、`27c665da`）：
   - 新增零 Flutter 依赖的纯 Dart 模块 `lib/lx_music/lx_track_matching.dart`（文件命名、路径清洗、版本词提取、换源评分、本地文件去歧义），拆出 `lx_download_task.dart` 与 `widgets/lx_preview_actions.dart`，并将 `Track -> LxCommentTarget` 迁至 `lx_comment_page.dart`，彻底消除模型、播放器与下载管理器间的循环依赖；新增纯 Dart 断言单测 `test/lx_track_matching_test.dart`（CI 以 `dart --enable-asserts` 强制守卫零 Flutter 依赖）。
   - `LxDownloadManager` 保留跨目录同名候选列表并结合 `Indexer.inst.allTracksMappedByPath` 专辑与时长核对，有歧义时回退在线试听；`LxDownloadResolver` 自动换源强制版本词一致并增加同专辑加分。
5. **白名单设置备份与恢复**（`cf89f4f0`）：
   - 新增 `lib/lx_music/eclogae_preferences_backup.dart`，在 `BackupController` 导出/合并/覆盖恢复 `SETTINGS` 时以独立顶层条目 `eclogae_preferences_backup.json` 按白名单迁移在线曲库设置、评论手动匹配（含二级曲目字段白名单过滤与 200 条 LRU 合并上限）与悬浮歌词设置，严格排除 `.js` 音源脚本、`manifest.json`、临时文件、Cookie/凭据与设备权限/锁定态（恢复强制 `videoUseCookies: false`、`enabled: false`、`locked: false` 并校验目标机 `downloadDir` 存在性），同步刷新内存已加载单例；新增 `test/eclogae_preferences_backup_test.dart`。
6. **主动跳过项**：按用户当前听歌习惯跳过 Issue #3 原 P0-2（跨曲无缝播放与双播放器交叉淡化），后续若有需要再单独立项。

---

## 6. 关键已核验技术备忘（避免踩坑）

1. **依赖版本锁定（`pubspec.yaml` & `packages_compat/*/pubspec.yaml`）**：
   - 全部 46 个 Git 依赖（含 `media_kit_video` `aeb1a71e`、`just_audio` 三件套 `4b4867de`、`dart_lrc` `3d6ce9f1` 等）和 3 个兼容包均已锁死 40 位精确 SHA；若未来新增或升级任意 Git 依赖，凡存在 monorepo 内部或传递互引（`dart_extensions`、`nampack`、`ffmpeg_kit_extended_flutter`、`super_clipboard`、`just_audio*` 等）必须同步更新 `dependency_overrides`，否则 `flutter pub get` 会报 description 冲突。
2. **Android 悬浮歌词与息屏状态**：`FloatingLyricsSettings.locked` 默认为 `false`（未锁定时自由拖动、锁定时触摸穿透），因此 `idleActive` **绝不能**要求 `s.locked == true`；且 `idleActive` 不含 `_isScreenOn`（息屏/亮屏由 `onScreenOff`/`onScreenOn` 独立控制计时器启停，避免息屏触发 `_syncOverlay` 清空已隐藏状态）。
3. **纯音乐过滤必须在 `forUiDisplay()` 之前做**：`uiLyricsLines`、`highlightTimestampsMap`、`lineResolver` 三者下标强绑定，直接删 `_lines` 元素会索引错位。
4. **切勿在子页面嵌套 Flutter `PopScope(canPop: false)`**：`MainPage` 使用旧版 `NamidaPopScope`，返回键拦截统一挂 `NamidaNavigator.popPage()`。
5. **FFI FFmpeg 必须传 `noTimeout: true`**：`_FFMPEGExecuterFFI.ffmpegExecute` 默认 10s 超时，音视频重封装/封面裁剪必须传 `noTimeout: true`。
6. **`MediaInfo.getAudioStream()` 会回退第一条流**：视频重封装前必须显式过滤 `s.streamType == StreamType.audio`。
7. **ExoPlayer 单曲循环切勿在 `STATE_ENDED` 硬 `seek(0)`**；**`LxHttpProxy` 使用 `rhttp`（Rust）发送请求**（不受 Android `network_security_config.xml` 限制，但明文 HTTP 在移动网络仍更易被运营商/风控干扰）。

---

## 7. 后续演进方向（可选远期规划）

- **上游彻底解耦**：自主化/替换 `pubspec.yaml` 中仍指向 `MSOB7YY` 的上游 Git 插件（含 `just_audio`、`media_kit_video`、`external/party_relay`）与罗马音词典托管；
- **品牌视觉收口**：替换应用图标、启动图标别名与吉祥物（Jellyda / Namiween）；
- **按需功能扩展**：Android 息屏大批量下载前台保活 Service、歌单广场 / 排行榜浏览；
- **私有化归档**：核心上游解耦与视觉重塑完成后，仓库转为私有长期维护（永不提交 APK 入库）。
