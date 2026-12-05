# Eclogae（原 Namida「在线曲库 & 悬浮歌词」）项目交接文档（Stage 0 ~ Stage 7 & UX 综合修复完成）

> **更新时间**：2026-12-05
>
> **当前分支**：`feat/ux-fixes`（基于 `feat/stage7-comments` 切出，最新代码提交 `f7f7bc1e`；`main` 仍停留在 `0299fa4c`，待真机复测确认后一并合回 `main`）
>
> **当前状态**：✅ **Stage 0 ~ Stage 6.5 收尾小修 + Stage 7（五平台原生评论区）+ 本轮 4 项 UX 综合修复全部落地并 CI 全绿出包**（Run [47490605748](https://github.com/hikjesen/Eclogae/actions/runs/47490605748)，`dart analyze` + 21/21 单元测试通过，ARM64 APK `50,521,361 bytes`）-> 下次会话先按需合并 `feat/ux-fixes` 回 `main` -> 正式推进**新大拓展：新增下载方式** -> 后续阶段（上游插件自主化、吉祥物与图标重塑等，私有化延后至这些阶段之后）。

---

## 1. 项目目标与工作区拓扑

- **项目身份（Stage 6.5 起独立演进，不再跟踪上游 Namida 更新）**：
  - **应用名**：`Eclogae`
  - **作者署名**：`Hiko & Wan`（**严禁使用 `hikjesen` 作为应用内作者名**）
  - **Android `applicationId` / `namespace` / Kotlin 包路径**：`com.wander.eclogae`
  - **Dart 包名**：`eclogae`（全库 `package:eclogae/...`）
  - **原生平台通道**：`eclogae`、`eclogae/storage`、`eclogae/lx_bridge`、`eclogae/lx_events`、`eclogae/floating_lyrics`
- **项目核心能力**：高定制化音乐播放器底座 + 「在线曲库」（多平台聚合/分源歌曲与歌单搜索、关键词联想、第三方 `.js` 自定义音源本地/URL 导入、主播放器原生在线试听含封面/双语歌词/边播边缓/波形条/单曲循环、多音质并发下载校验、内嵌标签封面与完整 `.lrc` 导出、歌单子文件夹归档与外部歌单链接直达导入）+ **Android 原生轻量悬浮歌词**（自由定制配色/描边/RGB与图片吸管取色、翻译/罗马音独立开关、4 键浮层控制、Android 12+ 锁定穿透、媒体通知栏自定义按钮与防锁死静默解锁通知）。
- **本地工作区**：
  - 主开发仓库：`d:\namida项目\namida`（当前分支 `feat/ux-fixes`，上游远端已更名为 `origin` = `https://github.com/hikjesen/Eclogae.git`；`main` 位于 `0299fa4c`，`feat/stage7-comments` 位于 `caceea23`）
  - 只读参考仓库：`d:\namida项目\lx-music-mobile`（分支 `feature/android-download-mvp`，远端 `https://github.com/hikjesen/lx-music-mobile.git`）
- **开发与验收约束**：
  - 本机无 Flutter / Dart / Java 环境（仅安装有 `git`、`gh`、`node`、`npm`、`codex`），全程依赖 **GitHub Actions 免费构建**（`dart analyze` + ARM64 Release APK），用户下载 Artifact 到真机测试反馈。
  - **严禁提交任何第三方自定义音源 `.js` 文件、第三方音源链接、Cookie、私密 Token、个人敏感凭据或 APK 二进制文件入库**。
  - **用户可见界面命名规范**：应用品牌统一为 `Eclogae`；在线模块统一使用「在线曲库」「在线曲库设置」「在线试听」「悬浮歌词」等命名（去 "LX" 化）；内部目录 `lib/lx_music/`、`lib/floating_lyrics/` 保持架构隔离。

---

## 2. 强制治理与协作规则（必读 `agent.md`）

请新会话的主控 Agent 开局先完整阅读 [`agent.md`](../agent.md) 与 [`AGENTS.md`](../AGENTS.md)，核心红线摘要如下：

1. **主控 Agent 统筹，Codex CLI 负责编码**：不要由主控 Agent 亲自写完所有代码，将编码任务拆解为边界清晰的子任务交给 Codex CLI（`gpt-6.2-sol`），主控负责架构、任务规格、Diff 审查与 CI 验收。
2. **绝对单向调用（严禁回调）**：绝对禁止 Codex 对主控 Agent（Antigravity / 反重力）进行任何形式的回调或反向触发。
3. **先核验再行动**：用户的根因猜测可能是错误的，任何修改前必须先通过源码、依赖或日志验证真实问题。
4. **严格约束 GPT 防御性编程**：下发 Codex 任务时必须显式禁止无意义判空、套娃 `try/catch`、静默吞错、冗余 fallback、过度抽象，并在回收 Diff 时逐行把关。
5. **额度耗尽必须停下来问用户**：如果 GPT / Codex 额度用尽或触发配额限制，**必须立即停止并询问用户**（换账号 / 切非官方模型 / 其他方案），**严禁擅自切换模型或通道**。
6. **禁止快速模式（Fast Mode）**：始终保持 `service_tier = "default"`；推理强度按任务复杂度在 `high` / `xhigh` / `max` 间灵活选用，**禁止使用过低档位（如 `low`）**。
7. **外部 PR Agent 约束**：仓库后续可能有其他 Agent 提交 PR，主控地位不变，外部 PR 须遵守 `agent.md` 与 `AGENTS.md`。

---

## 3. Codex CLI 已验证调用方式（Windows）

- **已验证可用二进制**：
  - 系统 `PATH` 中的 `codex.exe` 已升级至 **`v0.172.0`**（`C:\Users\HiKJeSen\AppData\Local\Programs\OpenAI\Codex\bin\codex.exe`），已实测可稳定调用 `gpt-6.2-sol` 与用户授权后的 `gpt-6.2-astra`。
- **非交互调用模板**（非 TTY 下必须通过 stdin + 末尾 `-` 传参，避免挂起等待 stdin EOF；`gpt-6.2-astra` 须先获用户明确批准方可使用，额度耗尽时必须停下询问用户换号，严禁擅自切换或回退通道）：
  ```powershell
  $codex = "C:\Users\HiKJeSen\AppData\Local\Programs\OpenAI\Codex\bin\codex.exe"
  @'
  Read AGENTS.md and agent.md first. Strictly one-way execution; do NOT run git commit or git push.
  STRICT SCOPE: <明确文件/目录白名单>
  <清晰规格 + 反防御性编程约束>
  '@ | & $codex exec --ephemeral -m gpt-6.2-sol -c model_reasoning_effort="high" -c service_tier="default" -s workspace-write -C "d:\namida项目\namida" -
  ```
- **注意事项**：
  - 推理强度仅用 `high` / `xhigh` / `max`；显式保持 `service_tier=default`（严禁开启 `fast`）。
  - Windows PowerShell 5.1 不支持 `&&`，串行命令请使用 `; if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }`。
  - 并行派发多个 Codex 任务时，务必保证每个任务的修改目录/文件集合严格互不重叠。
  - 本机 `gh` 已登录账号 `hikjesen`（具 `repo`、`workflow` 权限）；仅修改文档时请在 commit message 末尾加 `[skip ci]` 避免空耗 Android 构建。

---

## 4. 全阶段里程碑构建与真机验收记录

### 4.1 里程碑构建总表

| 阶段 | 分支 / Commit | CI Run | Artifact 大小 | 验收结论 |
| :--- | :--- | :--- | :--- | :--- |
| **Stage 0** | `feat/lx-stage0-ci` (`fd8c84bc`) | [45391810485](https://github.com/hikjesen/namida/actions/runs/45391810485) (`13m36s`) | `49,867,695 bytes` | ✅ Clean-Room 兼容包 + 共存包名 + 本地播放通过 |
| **Stage 1** | `feat/lx-stage1-bridge` (`c5b1dac2`) | [45412490417](https://github.com/hikjesen/namida/actions/runs/45412490417) (`13m24s`) | `50,634,615 bytes` | ✅ 固定签名生效 + Android 原生 QuickJS 双引擎 + 5 平台搜索/歌词/自定义源直链解析通过 |
| **Stage 2 (MVP)** | `feat/lx-stage2-download` (`e77de574`) | [45422922524](https://github.com/hikjesen/namida/actions/runs/45422922524) (`16m26s`) | `50,732,057 bytes` | ✅ 固定签名覆盖安装 + URL 导入 + 4 阶段下载/魔数校验/标签封面/完整 `.lrc`/即时入库通过 |
| **Stage 3 (美学重构)** | `feat/lx-stage3-polish` (`d3595ca5`) | [45566841964](https://github.com/hikjesen/namida/actions/runs/45566841964) (`15m+`) | ARM64 APK | ✅ 原生美学重构、底栏替换为「在线曲库」、毛玻璃音质窗、记住音质、并发 1-3、防重检测、HEAD 探测 |
| **Stage 4 (在线试听与歌单)** | `feat/lx-stage3-polish` (`a2360084`) | [45606440084](https://github.com/hikjesen/namida/actions/runs/45606440084) (`15m+`) | ARM64 APK | ✅ 搜索状态持久化、聚合全源 + 联想词、主播放器原生试听/稍后播放、五平台歌单搜索与整单下载 |
| **真机反馈打磨 R2** | `feat/lx-stage3-polish` (`d968cf9f`) | [45617854104](https://github.com/hikjesen/namida/actions/runs/45617854104) (`15m+`) | ARM64 APK | ✅ 单行搜索栏、下载管理并入「在线曲库设置」双 Tab、右上角齿轮切换、试听边播边缓与波形条通过 |
| **单曲循环根因修复 R3** | `feat/lx-stage3-polish` (`5f449d3d`) -> `main` (`v8.6.7-lx-stage4`) | [45629267767](https://github.com/hikjesen/namida/actions/runs/45629267767) (`15m28s`) | `50,772,738 bytes` | ✅ 接入原生 `LoopMode.one` / `loop-file=inf` + 安全 EOF 重载兜底，本地与在线试听单曲循环全通过 |
| **Stage 5（歌单体验与缓存修复）** | `feat/lx-stage5-fixes` (`54613a3c`) -> `main` (`v8.6.7-lx-stage5`) | [45757092704](https://github.com/hikjesen/namida/actions/runs/45757092704) (`17m35s`) | `50,781,361 bytes` | ✅ 歌单子文件夹归档、递归防重、音频后缀对齐、封面缓存清理、大歌单分页下载、外部链接直达导入通过 |
| **Stage 6（Android 原生悬浮歌词）** | `feat/lx-stage6-floating-lyrics` (`52faf3be`) | [45799484707](https://github.com/hikjesen/namida/actions/runs/45799484707) (`19m24s`) | `50,821,387 bytes` | ✅ 原生 Kotlin `TYPE_APPLICATION_OVERLAY` 悬浮窗、4 键浮层、Android 12+ 锁定穿透、媒体通知双键与解锁兜底 |
| **Stage 6 R2（横屏/省电/取色/双语拆分）** | `feat/lx-stage6-floating-lyrics` (`a0a82026`) -> `main` (`v8.6.7-lx-stage6`) | [45808913273](https://github.com/hikjesen/namida/actions/runs/45808913273) (`15m22s`) | `50,836,243 bytes` | ✅ 横屏顶部全屏边界、隐身保活减少系统通知重弹、四重省电、8–34 sp / 2–8 行、翻译/罗马音拆分、RGB 与吸管取色全通过 |
| **Stage 6.5（Eclogae 独立化重塑）** | `feat/stage6.5-eclogae-rebrand` (`7f36fd8b`) -> `main` (`v8.6.7-eclogae-stage6.5`) | [45819402466](https://github.com/hikjesen/Eclogae/actions/runs/45819402466) (`15m26s`) | `50,554,751 bytes` (`eclogae-arm64-apk`) | ✅ 独立包名 `com.wander.eclogae`、Dart 包 `eclogae`、作者 `Hiko & Wan`、30 份翻译内置、隐藏在线一起听、独立 CI 全绿并已合入 `main` |
| **Stage 7（五平台原生评论区 + 6.5 收尾）** | `feat/stage7-comments` (`767bc948`..`caceea23`) | [46634095462](https://github.com/hikjesen/Eclogae/actions/runs/46634095462) | ARM64 APK | ✅ Eclogae 存储目录、移除关于页许可入口、版本升至 `1.0.1`、五平台原生评论区/跨源匹配/紧凑顶栏/阅读位置记忆全绿 |
| **UX 综合修复（4 项修复 + 依赖锁版本）** | `feat/ux-fixes` (`a1fcac12`, `f7f7bc1e`) | [47490605748](https://github.com/hikjesen/Eclogae/actions/runs/47490605748) (`16m51s`) | `50,521,361 bytes` (`eclogae-arm64-apk`) | ✅ 统一 Material 下拉刷新引擎、歌单目录级判重与批次串行保序、搜索下拉历史与全屏收起、主设置 5 按钮合一排、21/21 单测全绿并获用户审阅通过 |

### 4.2 统一固定签名与 CI（已切换至 Eclogae 独立工作流）
- 已配置 GitHub Actions Secrets：`LX_ANDROID_KEYSTORE_B64`、`LX_ANDROID_KEY_PROPERTIES_B64`（PKCS12 Keystore，本地私钥生成后已销毁、永不入库）。
- [.github/workflows/android-eclogae-build.yml](../.github/workflows/android-eclogae-build.yml)（Workflow 名：`Build Eclogae for Android`，产物名：`eclogae-arm64-apk`，APK 名：`eclogae-v<version>-arm64-v8a.apk`）自动解码签名配置并仅初始化 `external/party_relay` 子模块。
- 后续所有 `Eclogae`（`com.wander.eclogae`）ARM64 Release APK **均可直接覆盖安装，保留本地设置与已导入音源**。

---

## 5. 已完成模块全景清单

### 5.1 闭源兼容包与播放引擎（`packages_compat/`）
- `packages_compat/basic_audio_handler`、`playlist_manager`、`youtipie`（离线空壳）、`namico_login_manager`、`namico_subscription_manager`、`flutter_sharing_intent`。
- **原生单曲循环与 EOF 重载修复**（`5f449d3d`）：`AVPlayer.setLoopOne(bool)` + `CustomMpvPlayer.setLoopOne` + `handler.dart` 自动启用原生单曲循环与干净 EOF 重载。

### 5.2 Android 原生双上下文 QuickJS 运行时与 SDK Bundle
- `android/app/src/main/kotlin/com/wander/eclogae/lx/`：
  - `LxCrypto.kt`、`LxUserApiRuntime.kt`、`LxMusicSdkRuntime.kt`、`LxQuickJsBridge.kt`（`MethodChannel("eclogae/lx_bridge")` + `EventChannel("eclogae/lx_events")`）。
  - R8 keep 规则位于 `android/app/proguard-rules.pro`（`com.whl.quickjs.**`、`com.wander.eclogae.lx.**`）。
- `tools/lx_music_sdk/` & `assets/lx/`：
  - `assets/lx/music-sdk-bundle.js`：导出 `kw`/`kg`/`tx`/`wy`/`mg` 五平台的 `musicSearch`、`tipSearch`、`songList`、`lyric`、`pic`，附 `smoke_test.mjs`。
  - `assets/lx/user-api-preload.js`：与 `lx-music-mobile` 协议逐字节一致。

### 5.3 Dart「在线曲库」业务层与原生风格 UI（全部收敛在 `lib/lx_music/`）
- **核心服务与状态**：`lx_models.dart`、`lx_http_proxy.dart`、`lx_user_api_store.dart`、`lx_bridge_service.dart`、`lx_audio_sniffer.dart`、`lx_download_resolver.dart`、`lx_download_manager.dart`、`lx_songlist_link_parser.dart`、`lx_search_controller.dart`、`lx_preview_player.dart`。
- **页面与组件**：`lx_music_page.dart`、`lx_songlist_detail_page.dart`、`lx_settings_page.dart`（双 Tab：`设置 | 下载管理`）、`lx_app_bar_icon.dart`、`widgets/*`。

### 5.4 Stage 6：Android 原生悬浮歌词系统（`lib/floating_lyrics/` & `android/.../com/wander/eclogae/floatinglyrics/`）
- **Android 原生层**：`FloatingLyricsBridge.kt`（`MethodChannel("eclogae/floating_lyrics")`）、`FloatingLyricsManager.kt`（全屏横屏边界 + 1×1 隐身保活态 + Android 12+ 锁定穿透）、`FloatingLyricsOverlayView.kt`（4 键浮层、自定义文字/描边色、2–8 行、~30fps 单次跑马灯）、`FloatingLyricsLockNotification.kt`、`FloatingLyricsActionReceiver.kt`、4 套 24dp 矢量图标。
- **Dart 业务与设置页**：`floating_lyrics_models.dart`、`floating_lyrics_store.dart`、`floating_lyrics_channel.dart`、`floating_lyrics_controller.dart`、`floating_lyrics_settings_page.dart`、`floating_lyrics_eyedropper_dialog.dart`。

### 5.5 Stage 6.5：Eclogae 独立化重塑（档位 A，已合入）
- **包与代码路径**：`pubspec.yaml` 包名改为 `eclogae`，490 个 Dart 文件共 5,800 处 `package:namida/` 迁至 `package:eclogae/`；36 个 Android Kotlin 源码与测试文件从 `com/msob7y/namida` 迁至 `com/wander/eclogae`；全部 5 条平台通道统一前缀 `eclogae`。
- **翻译与上游清理**：移除 `external/language` 与 `external/namida-assets` 子模块，将 30 份最新 `.arb` 内置至 `l10n/translations/`（`l10n.yaml` 指向 `l10n/translations`）并将可见文案中的 `Namida` 替换为 `Eclogae`；删除上游非 Android workflows 及 Issue/PR/Funding 模板；重写 `README.md`。
- **界面去上游化**：`about_page.dart` 改为 **Eclogae / Hiko & Wan** 并移除上游社交/捐赠/开发卡片与头像抓取；`version_controller.dart` 禁用上游 GitHub Release 检查；**在线一起听（Online Party）**入口从侧边栏、资料库标签设置、顶栏、设置建议、YouTube 队列与邀请链接全面隐藏；Manifest 移除 Party/Patreon/Discord 深链过滤。
- **按约定暂保留（留待后续专门阶段改造）**：内置罗马音词典下载包地址（`https://files.namida.app/romanization_v1.zip`）、现有应用图标与吉祥物（Jellyda / Namiween）、`pubspec.yaml` 中上游 Git 插件依赖以及 `external/party_relay` 子模块。

### 5.6 Stage 7 & UX 综合修复（当前位于 `feat/ux-fixes`，待合回 `main`）
- **Stage 7 五平台原生评论区**（`lib/lx_music/lx_comment_page.dart`、`lx_comment_match_store.dart`、`widgets/lx_comment_tile.dart`）：支持五平台热门/最新评论、跨源自动匹配、紧凑单行头栏、设置弹窗、回顶 FAB 与阅读位置恢复；同步完成 Eclogae 存储目录名、移除关于页许可入口及版本升至 `1.0.1+261120141`。
- **全应用统一 Material 下拉刷新引擎**（`lib/base/pull_refresh_core.dart`、`lib/base/pull_to_refresh.dart`、`test/pull_gesture_test.dart`）：
  - 抽象单一纯 Dart 状态机 `PullGesture` + `PullIndicatorController` + `PullRefreshIndicatorLayer`（基于官方 `RefreshProgressIndicator`）+ `EclogaeRefresh`。
  - 基于原始指针位移 `80dp` 触发（12dp 51° 方向锁、过拉 30dp 渐近阻尼、0.85 触觉迟滞、先算触发再收回修复“减弱动画”失效、监听 `ScrollNotification` + `ScrollMetricsNotification` 防切列表 `_isAtTop` 过期），彻底绕开全局 `BouncingScrollPhysicsModified` 导致的 ~64% 屏高长距离陷阱。
  - `PullToRefreshMixin` 保持原公开签名与 `tracks_page` 的 `refreshAnimation` 联动不变，12+ 旧页自动生效；在线曲库 3 页（`lx_music_page.dart`、`lx_songlist_detail_page.dart`、`lx_comment_page.dart`）统一替换为 `EclogaeRefresh`。
- **在线曲库目录级判重与歌单保序下载**（`lib/lx_music/lx_download_manager.dart`、`lx_models.dart`、`widgets/lx_download_actions.dart`、`lx_settings_page.dart`、`lx_songlist_detail_page.dart`、`lx_preview_player.dart`、`test/lx_download_queue_test.dart`）：
  - 一次递归扫描建立 `_existingFilesByDir`（下载判重、歌单勾选与已完成任务徽章按目标目录精确匹配）与 `_existingFilesAnyDir`（仅在线试听复用本地音频）双索引；落盘、判重、徽章统一复用 `resolveTargetDir()`。
  - 修复 `[...fresh, ...onDisk]` 导致重复项被挪到队尾的 Bug；新增设置项「歌单强制按歌单顺序下载」（`forceSonglistOrder`，默认开启），采用批次级 `batchId` 串行调度（同批次并发 1，不阻塞单曲与其他歌单，失败不阻塞后续，手动重试保留 `batchId`）。
- **在线曲库搜索下拉历史 & 全屏失焦收起**（`lib/lx_music/lx_music_page.dart`、`lx_search_controller.dart`、`lx_user_api_store.dart`、`lib/controller/navigator_controller.dart`、`test/lx_search_dropdown_test.dart`）：
  - 搜索历史上限提至 30 条；纯函数 `resolveDropdownKind` 推导下拉态（初始首页保留标签墙且不重弹下拉，搜完后空框聚焦弹出可下滑历史列表，头部带「清空」且单条支持 `×` 删除并保焦）。
  - 删除 `ModalBarrier`，采用 `TextField.onTapOutside` + `TextFieldTapRegion`（包裹输入框、清空 `×` 与下拉浮层）+ `View.of(context)` 120ms 键盘收起监听 + `NamidaNavigator.popPage()` 中 `RouteType.YOUTUBE_HOME` 返回键钩子。
- **主设置页顶部 5 快捷按钮合一排**（`lib/ui/pages/settings_page.dart`）：
  - 添加文件夹、刷新曲库、同步、睡眠定时器、声音控制收敛为单行 5 个 `Expanded` 等宽纯图标（宽屏限 520dp）；睡眠定时激活态仅做图标主题色高亮 + 7dp 圆点角标 + tooltip 展示剩余时长。
- **CI 增量保障**：`.github/workflows/android-eclogae-build.yml` 在 `Analyze Dart` 后接入 3 份新增单测（`flutter test test/pull_gesture_test.dart test/lx_download_queue_test.dart test/lx_search_dropdown_test.dart`）。

---

## 6. 关键已核验技术备忘（避免踩坑）

1. **Android ExoPlayer 单曲循环切勿在 `STATE_ENDED` 下硬 `seek(0)`**：常规单曲循环走 `AVPlayer.setLoopOne(true)`；需从 `STATE_ENDED` 重播时必须重新加载音频源。
2. **在线试听音频波形与边播边缓**：复用 `http_cache_stream` 落盘到 `AppDirs.APP_CACHE/preview_audio/` 后，下载完成回调即可触发 `WaveformController.inst.generateWaveform(...)`。
3. **Dart 3.13 泛型推断**：Record 或表达式里返回空列表时必须显式写类型（如 `const <VersionReleaseInfo>[]`、`const <LxUserApiMeta>[]`）。
4. **`MSOB7YY/rhttp` 重定向与最终 URL**：`LxHttpProxy` 配置 `RedirectSettings.none()` 并手工跟跳 3xx 后回传最终 `'url'`。
5. **Android 悬浮窗实测避坑（Stage 6 沉淀）**：
   - **Android 12+ 锁定穿透**：`FLAG_NOT_TOUCHABLE` 必须钳位 `alpha <= minOf(userAlpha, 0.8f, inputManager.maximumObscuringOpacityForTouch)`。
   - **横屏顶部自由摆放**：API 30+ 设 `params.fitInsetsTypes = 0` + `LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS` + `maximumWindowMetrics.bounds`。
   - **抑制系统悬浮权限通知频繁重弹**：用 1×1 `alpha = 0f` + `FLAG_NOT_TOUCHABLE` 的 `suppressed` 保活态替代 `removeView`/`addView`。
   - **省电四要素**：息屏广播同步停推、200ms 行号短路、单次跑马灯 ~30fps 节流、描边时关闭冗余 `setShadowLayer`。
6. **切勿在子页面嵌套 Flutter `PopScope(canPop: false)`**：`MainPage` 顶层使用旧版 `NamidaPopScope`（`WillPopScope`），同路由混用 `PopScope` 会触发 Flutter 运行时断言崩溃；返回键拦截统一挂在 `NamidaNavigator.popPage()`。
7. **上游 `media_kit_video` 版本锁定**：`pubspec.yaml` 中 `media_kit_video` 已固定至 `ref: aeb1a71eba70b673d6edac5f96cdc3c18b19ac0b`，因上游 `MSOB7YY/media-kit` 在 `b20d9f34` 迁向 AGP 9（`AndroidLibrarySourceSet`）会破坏本项目 AGP 8 构建；未来若升级 AGP 9 前勿随意取消锁定。
8. **CI 监控**：代理环境下 `gh run watch` 偶发断开，可用 `gh run view --json status,conclusion,jobs` 兜底查看。

---

## 7. 后续演进路线图与下次会话待办

### 7.1 下次会话优先处理
1. **收口合并分支（若真机验收无额外微调）**：将 `feat/ux-fixes`（已包含 Stage 6.5 收尾、Stage 7 评论区与本轮 4 项 UX 修复）合并回 `main` 并清理临时分支。
2. **启动大拓展：新增新的下载方式**：用户已明确本轮 Bug 修复完成后立即推进该功能；建议开局走 `/grill-me` 明确下载渠道/协议/交互与目录策略，再视复杂度决定是否走 `ask-claude` 架构把关后派发 Codex 施工。

### 7.2 阶段性规划
- [x] **Stage 0 ~ Stage 6.5 合并回 `main`**：已 fast-forward 合并并打 Tag `v8.6.7-eclogae-stage6.5`。
- [x] **GitHub 仓库改名为 `hikjesen/Eclogae`**。
- [x] **Stage 6.5 收尾小修（Eclogae 存储目录、去关于页许可入口、版本升至 `1.0.1`）**（在 `feat/stage7-comments` -> `feat/ux-fixes` 中）。
- [x] **Stage 7：五平台原生评论区适配**（在 `feat/stage7-comments` -> `feat/ux-fixes` 中）。
- [x] **UX 综合修复（统一 Material 下拉刷新、目录级判重与歌单保序、搜索历史下拉与全屏收起、设置页 5 按钮合一排）**（`feat/ux-fixes` CI 全绿，审阅通过）。
- [ ] **合并 `feat/ux-fixes` 回 `main`**。
- [ ] **Stage 8：新增新的下载方式**（下轮对话首要主线）。
- [ ] **Stage 9+（待细化，私有化延后至这些阶段之后）**：
  - 自主化/替换 `pubspec.yaml` 中仍指向 `MSOB7YY` 的上游 Git 插件与 `external/party_relay`、罗马音词典托管；
  - 替换应用图标、启动图标别名与吉祥物（Jellyda / Namiween）；
  - 按需增强：Android 息屏大批量下载前台保活 Service、歌单广场 / 排行榜浏览；
  - 待核心上游解耦与视觉重塑完成后，再将仓库转为私有长期维护（全过程坚持不往 Git 仓库提交 APK）。
