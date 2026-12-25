# Fork 维护与上游同步

这份文档记录 `dnw3/tinycast` 的源码维护约定：保留 Capture / Translation，持续吸收
`abue-ammar/tinycast` 的 feature 和 fix。功能细节沿用各自文档，后续同步时更新这里的基线与验证记录。

## 仓库与分支

以下是 2026-10-12 核对的配置。remote 名称属于本地 checkout；换机器或新 clone 后先运行
`git remote -v` 和 `git branch -vv`，按实际 URL 确认，不能只凭 `origin` 这个名字判断角色。

| 角色 | 仓库 / ref | 用途 |
| --- | --- | --- |
| 原仓库 | [abue-ammar/tinycast](https://github.com/abue-ammar/tinycast)，本地 `upstream` | 从 `upstream/main` 获取上游源码 |
| 我们的 fork | [dnw3/tinycast](https://github.com/dnw3/tinycast)，本地 `origin` | 推送维护结果 |
| 集成分支 | fork 的 `main`（默认分支） | 上游加 Capture / Translation；构建安装从这里出，只用 merge 吸收上游 |
| 上游镜像 | fork 的 `upstream-main` | 上游 `main` 的纯拷贝，由同步 workflow 快进，不放我们的提交 |
| 功能分支 | `dnw/<功能名>` | 从 `main` 切出，做完合回 `main` |

下文命令按这套 remote 名称书写；其他 checkout 的名称不同时，按 URL 替换。
2026-10-12 起集成分支由 `dnw/capture-workspace` 改为 `main`；之前的记录和证据里出现的
`dnw/capture-workspace` 指同一条历史。不要点 GitHub 页面的 Sync fork：它作用于默认分支，
`main` 与上游分叉后它提供的 Discard commits 会丢掉我们的提交。

## 翻译分支统一维护

集成分支是 Capture 与 Translation 的统一维护入口。
`dnw/translation-panel` 保留为早期实现的历史参考，不再单独维护同一套翻译功能。

2026-10-10 对比 `17580527` 与集成分支 `e37f3d9f`：独立翻译窗口、自动语言方向、
Apple / AI 引擎、选中文字回填及原有翻译测试均已整合；集成分支进一步增加截图 OCR 接入、
截图预览、选段翻译和多段批量翻译。旧分支的 `b6ce5314` 仅隔离已被新版上游删除的
`codex-turn-test` / `installed-ai-test`，无需恢复这项测试启动配置。

这次整合以集成分支的现有源码为准，使用保留当前树的 merge 记录旧翻译分支已被吸收，
避免重新引入旧上游实现。两个远程分支均保留，fork `main` 不变。
这条 merge 记录也是集成分支改用 merge 同步上游的原因，见下文。

本地 Release 安装从 `main` 构建，使用同一个自签名身份，替换前保留旧应用备份。
应用内更新指向 fork 自己的 Releases，见"给熟人分发"。

本次本机验证：101 个 harness 全部通过（174 秒），Debug / Release 构建通过，
无 Swift 编译警告，仅有 AppIntents 元数据提取提示；lint 检查通过并保留既有警告，
Model import 纯度及严格签名检查通过。未重新执行截图、翻译质量或录制的原生验收，
此前交付状态中的未关闭项仍然有效。

## 我们保留的改动

| 范围 | 内容与维护入口 |
| --- | --- |
| Capture | 截图、长截图、编辑、贴图、OCR、录制、导出与历史；源码在 `Tinycast/Features/Capture/`，约束见 [Capture](features/capture.md)。动过的上游文件：`HotKeyCenter`（Tinycast 自己的菜单打开时，AppKit 会把热键和主队列都压到菜单关闭后；现在跟踪期间照常分发热键并随即收起菜单，截图经 `holdTrackingMenus` 先在主 actor 之外拍下带菜单的画面再收起）与 `HotKeyManager`（转出 `holdTrackingMenus`） |
| Translation | 独立翻译窗口、Apple / AI 引擎、划词及截图文本、受校验的回填；源码在 `Tinycast/Features/Translation/`，约束见 [Translation](features/translation.md) |
| 共享接入 | `AppCore` 所有权、命令与热键、设置、剪贴板、`Platform/TextRecognition/` 和 `TextInjector`；同步时适配上游的新 API，保留双方行为。紧凑栏可选的截图、翻译、选择代理节点、磁盘清理与 AI 对话窗口在 `CommandID.forkCompactBarOptions`，上游的 `compactBarOptions` 只在末尾接上它；`compact-bar-test` 的数量断言随之加上 fork 的个数。上游的链接（deeplinks）要求每个设置页有 slug、每个命令声明外部触发是否先问：fork 的设置页在 `SettingsTab.slug` 里按 case 名补上，fork 的命令在 `DeepLinkConsentPolicy` 里单列两个 case——读屏幕、删文件、改代理或动网络的要先问，只打开 Tinycast 界面的不问 |
| 更新与签名 | `ReleaseFeed.repository` 指向 fork（见"给熟人分发"）；`RootPaletteView` 的「更新日志」菜单项打开 fork 的 Releases，因为上游 #1817 起应用不再显示更新说明；`UpdateReadiness` 多一个 `.cleaning`（清理中不安装更新）；`Scripts/verify-signature.sh` 多一个 `SELF_SIGNED=<身份>` 模式，把上游"带时间戳的 Developer ID"检查换成"由该身份签名"，`release-fork.sh` 以 `Tinycast Self-Signed` 调用它 |
| Disk Cleanup | 磁盘清理（部分改编自 Purge，MIT，见 `NOTICE.md`）；源码在 `Tinycast/Features/Cleanup/`，约束见 [Disk Cleanup](features/cleanup.md)。动过的上游文件：`AppCore`、`PaletteMode`、`PaletteScreen`、`RootPaletteView`、`UninstallScreen`、`UpdateReadiness`、`CommandID`、`CommandCatalog`、`LauncherCoordinator`、`SettingsTab`、`SettingsAnchor`、`SettingsSearchCatalog`、`SettingsDetailView`、`SettingsFileKey`、`SettingsFileSchema`、`AppSettingsKey`、`SettingsBackupCoverage`、`MenuBarItem`（低空间时的「释放空间」行）、`ToolRunner`（新增环境变量、工作目录、关闭 stdin 与取消终止）、`DialogController`（确认框的「取消」默认值改为本地化，由 `AppCore.confirm` 提供）。设置页的完全磁盘访问权限行是有意从 File Search 复制的 |
| Clipboard | 参照 Maccy 的改进与富文本后续方案见 [剪贴板 Plan](plans/clipboard-plan.md)。动过的上游文件：`ClipboardStore`（`content_hash` 与 `rich_path` 列、FTS 前缀索引迁移、图片与 RTF 的过期检查）、`ClipboardManager`（忽略类型、JPEG/HEIC、RTF 捕获、暂停记录）、`Paster`（RTF 写回、纯文本粘贴只写 `.string`）、`ASCIIKeyboardLayout`（⌘V 跟随布局）、`ClipboardCoordinator`、`ClipboardScreen`、`PaletteWindowController`（从 Tinycast 自己的窗口唤出后收起时，把键盘焦点和正在编辑的输入框连同光标还给原来的窗口：否则 AppKit 交给主窗口而跳过其上的编辑面板，SwiftUI 输入框在启动器持有焦点时也会丢掉编辑状态，剪贴板粘贴因此落空）、`ClipboardView`（命中高亮）、`ClipboardSettingsView`（占用空间、确认框）、`CommandID`、`CommandCatalog`、`LauncherCoordinator`，以及 `RootPaletteView`（剪贴板与文件搜索筛选器标题改为本地化显示；隐藏时返回主搜索不再给搜索框设焦点，否则 SwiftUI 会抢走其他窗口里正在编辑的输入框）；`GeneralSettingsView`、`MCPSettingsSection`、`AIProvidersPanel` 的系统确认框改为 `core.confirm` |
| WebP | 用户批准的官方 libwebp 依赖及短生命周期 helper；版本、校验和、更新规则见 [Vendor/README.md](../Vendor/README.md) |
| Proxy | 内置代理（mihomo，GPL-3.0，见 `NOTICE.md`；版本锁定在 `Vendor/mihomo/core.env`）；源码在 `Tinycast/Features/Proxy/`，设计见 [Spec](plans/proxy-spec.md)、进度见 [Plan](plans/proxy-plan.md)。动过的上游文件：`AppCore`（持有与观察代理、`handleReopen` 聚焦代理窗口）、`AppWindowController`（窗口带 `.moveToActiveSpace`：从全屏应用里打开或唤起时跟到当前空间，否则激活后新建的窗口会落到别的桌面且不切换过去）、`CommandID`、`CommandCatalog`、`LauncherCoordinator`、`LauncherScreen` 与 `LauncherList`（状态卡）、`PaletteMode`、`RootPaletteView`（选择节点、选择策略、添加规则三个子屏）、`SettingsTab`、`SettingsAnchor`、`SettingsSearchCatalog`、`SettingsDetailView`、`KeychainSecretStore`（`proxy-subscriptions` scope）、`Tinycast.xcodeproj` 与 `Package.swift`（打包内核、`CaptureWebPHelper`、`TextRecognitionHelper` 与 `TinycastProxyHelper` 目标）、`Tests/TinycastTests/Features/Proxy/`、`Scripts/verify-signature.sh`（助手与内核的签名身份和硬化运行时）、`Localizable.xcstrings`、`NOTICE.md`，以及文档 `development.md`（含 `gen-proxy-rules.js`）、`testing.md`、`signing.md`、`ui.md`（代理窗口一节）。功能文档是 [proxy.md](features/proxy.md)。代理窗口复用设置的 `SettingsWindowChrome`、`SettingsEditorPresenter`、`SettingsNavigationState` 与编辑面板组件，上游改它们的接口时代理窗口会编译失败。`Scripts/release-fork.sh` 打包前先运行 `fetch-mihomo.sh`，核对 `core.env` 锁定的版本，并运行 `verify-signature.sh`。`ReleaseArchitecture` 在上游 #2111 删除后迁入 `Tinycast/Features/Proxy/Model/` 由代理独占维护；复用但未修改的有 `AppVersion`、`ToolRunner`、`Platform/Compression/Zlib`（保留 fork 需要的 `gzip` / `crc32`）、`ProcessExit`、`AppPaths`、`FuzzyMatch`、`LeadCardColumn`：上游改了它们的接口，同步时代理会编译失败 |

Capture 仍有原生验收未关闭。以[交付状态](plans/capture-delivery-status.md)和
[验收清单](plans/capture-acceptance.md)为准；源码、构建、单元回归通过，分别记录，不扩写成完整交付结论。

## 后续如何跟进上游

上游入口：[main 提交](https://github.com/abue-ammar/tinycast/commits/main/)、
[Pull requests](https://github.com/abue-ammar/tinycast/pulls)、
[Releases](https://github.com/abue-ammar/tinycast/releases)。合入 `main` 的修复可能尚未发布到 Release。

可以直接把下面这些请求交给 Codex 或 Claude Code；仓库内的 [AGENTS.md](../AGENTS.md) 和本文件提供上下文。

| 请求示例 | 执行范围 |
| --- | --- |
| “看看上游最近有哪些值得同步的改动，先给我摘要。” | 拉取并比较当前基线、上游提交及相关 PR，说明影响，保留 `main` 内容 |
| “同步上游最新 main，保留 Capture/Translation，测试后推送。” | merge 上游、处理冲突与本地化、验证并推送到 fork 的 `main` |
| “处理一下同步 PR。” | 读同步 PR 和 CI 结果，解决冲突或补本地化后推送 `main` |
| “把上游这个 PR/commit 的 fix 同步过来。”附链接 | 核对改动及依赖，选择必要提交，验证后推送 |

优先关注与我们接入点重叠的变更：AppCore 生命周期、命令/热键、AI provider、设置及备份、
剪贴板/OCR、TextInjector、窗口焦点、权限、helper 打包、签名和更新源。上游新增功能也应保留其自身约束。

## 自动同步

两个 fork 专用 workflow 负责发现上游更新和跑检查，合并仍由人决定：

| Workflow | 触发 | 做什么 |
| --- | --- | --- |
| [`upstream-sync.yml`](../.github/workflows/upstream-sync.yml) | 每天北京时间约 09:17，或 Actions 页手动 | 把上游 `main` 快进到 `upstream-main`；`main` 落后时开或更新 PR `upstream-main → main`，正文列出上游提交和预演出的冲突文件 |
| [`ci.yml`](../.github/workflows/ci.yml) | 指向 `main` 的 PR、`main` 的推送、手动 | `macos-26` 上检查 Model 纯度、更新源、lint 与本地化、Debug / Release 构建、全量 Swift Testing |

同步 PR 的三种结果：

- **无冲突、CI 绿**：用 **Create a merge commit** 合并。不能 squash 或 rebase，也不能删除 `upstream-main`
  （仓库设置的 *Automatically delete head branches* 保持关闭）。
- **无冲突、CI 红**：多数是上游新增文案缺中文，或上游改动碰到我们的接入点。在本地 `main` 上补齐后推送，CI 重跑。
- **有冲突**：按下一节在本地 merge `origin/upstream-main` 并推送 `main`。PR 的提交进入 `main` 后会自动标为已合并。

CI 只覆盖自动检查。合并后按需从 `main` 重新构建安装，原生验收仍手动进行。

上游自 #2141 起移除 XcodeGen 并使用 Xcode 原生文件夹（`Tinycast.xcodeproj/project.pbxproj`）和 SwiftPM 本地包（`Package.swift`、`swift-tools-version: 6.4`），要求 Xcode 27 / Swift 6.4；若 GitHub `macos-26` runner 仍使用旧版 Xcode 导致 CI 失败，不要在 CI 里强改版本绕过，需先与维护者确认 runner 环境或兼容策略。
`ci.yml` 通过 Tinycast scheme 运行 Swift Testing，并保留失败时的测试日志和 `.xcresult`。
Vision 小字 OCR、离屏字形和视频编码依赖主机，分析失败时对照本机结果。

上游的 `release.yml`、`triage.yml`、`coauthors.yml`、`website.yml`、`gitlab-mirror.yml`、`macos-fallback.yml` 在 fork 里已停用
（`gh workflow disable`，不改文件，避免与上游冲突）。上游以后新增 workflow 时，同步后在 Actions 页确认并停用。

`upstream-sync.yml` 需要仓库 secret `UPSTREAM_SYNC_TOKEN`：默认 `GITHUB_TOKEN` 推不了上游对
`.github/workflows/` 的修改，它开的 PR 也不会触发 CI。在 GitHub → Settings → Developer settings →
Fine-grained tokens 创建令牌，仓库只选 `dnw3/tinycast`，权限 Contents、Pull requests、Workflows 设为
Read and write，然后存入仓库 Settings → Secrets and variables → Actions。令牌过期后同步任务会失败，届时更换。
公开仓库 60 天没有提交时 GitHub 会停用定时任务，需在 Actions 页重新启用。

同步 PR 用仓库所有者的令牌创建，GitHub 不会为此通知所有者本人，所以提醒走飞书自定义机器人
（[`Scripts/notify-lark.sh`](../Scripts/notify-lark.sh)）：新开同步 PR 或上游有新提交、同步 PR 的 CI
跑完、同步 workflow 失败时各发一条；上游没动不重复发。在飞书群的群机器人里添加自定义机器人并开启签名校验，
把 webhook 地址和密钥存为仓库 secret `LARK_WEBHOOK_URL`、`LARK_WEBHOOK_SECRET`。未配置时跳过通知，
飞书拒收只记警告，都不影响同步与 CI。配置或更换后，在 Actions 页手动运行 Upstream sync 并勾选
*Also send a test message* 验证。

## 处理同步 PR

收到飞书"新的同步 PR"或"同步 PR 的 CI 结果"后，或被要求"处理一下同步 PR"时，按顺序：

1. 读 PR：`gh pr list -R dnw3/tinycast --head upstream-main`，再 `gh pr view <号> -R dnw3/tinycast`。
   正文列出上游提交和预演出的冲突文件。
2. 看 CI：`gh pr checks <号> -R dnw3/tinycast`；排队较久时等它结束，不在 CI 未完成时合并。
3. 按情况处理：
   - **无冲突、CI 绿**：按 [测试文档](testing.md#the-test-suite) 复验相关 Swift Testing suite，
     再执行 `gh pr merge <号> -R dnw3/tinycast --merge`。保留 `upstream-main` 分支。
   - **无冲突、CI 红**：读失败步骤的日志（`gh run view <run> -R dnw3/tinycast --log-failed`）。
     本地化缺中文、旧编译器不兼容等在本地 `main` 上合并 `origin/upstream-main` 后修复，按"同步全部更新"验证并推送。
   - **有冲突**：按下一节"同步全部更新"在本地 merge、解决并推送 `main`；PR 会自动标为已合并。
4. 上游改动涉及接入点（AppCore、命令/热键、设置、剪贴板、TextInjector、权限等）时，把影响告诉用户；
   合并后需要用新版本时按"本机安装"重新构建安装；要让熟人也拿到，经用户同意后按"给熟人分发"发版。
5. 更新文末"最近一次源码同步"：日期、上游 SHA、改动摘要、验证结果。只合并了无关改动（如 CI 配置）可略过。

## 同步全部更新

同步 PR 有冲突、或需要手动同步时使用。`main` 用 merge 吸收上游，不再 rebase。分支里有记录旧翻译分支
已被吸收的 merge；线性 rebase 会把旧分支提交重新放回，而本地化等大范围提交每次 rebase 都要重解同样的冲突。
merge 只解决新增冲突，也不改写已发布的历史。

命令均从仓库根目录运行。先检查未提交改动并提交或单独备份，再切到 `main`；不要把未确认的工作混入合并。
合并对象用 `origin/upstream-main`，与同步 PR 一致；它落后于上游时先在 Actions 页手动跑一次同步。

```sh
git status --short --branch
git remote -v
git fetch origin --prune
git switch main
git merge --ff-only origin/main
git log --oneline HEAD..origin/upstream-main
git branch "dnw/backup-main-$(date +%Y%m%d-%H%M%S)" HEAD
git merge --no-ff --no-commit origin/upstream-main
```

`--ff-only` 失败说明本地 `main` 有未推送的提交，先整理清楚再合并。遇到冲突，按职责合并：保留上游演进，
给本地功能适配新接口；逐项检查命令、设置与备份、权限描述、AppCore 初始化/关闭、OCR 和打包，
不能整文件选一边覆盖另一边。上游删除了我们只做过本地化的文件时，接受删除，再把文案本地化
移到上游的替代实现里。`Tinycast.xcodeproj/project.pbxproj` 冲突取上游原生文件夹工程（`objectVersion = 77`）后，补回 fork 目标与构建阶段（`TextRecognitionHelper`、`CaptureWebP` / `CaptureWebPHelper`、`TinycastProxyHelper`、`RecognitionFixture` / `ProxyCoreFixture`、`Embed mihomo` / `Embed TUN helper` 与 `com.tinycast.app*` 标识），并保持 `Package.swift` 与之同步；
其他生成文件也通过各自生成器更新。`Vendor/libwebp/` 保持官方源码，按其 README 更新。
需要放弃本次合并时用 `git merge --abort`。

本地化以上游机制为准（[standards.md](standards.md#localization)）：上游自 #1620 起维护 8 种语言，
共有文案的译文一律用上游的；`Localizable.xcstrings` 冲突时取上游目录，再并回 fork 独有的条目。
fork 只做过本地化写法改动的文件直接取上游版本。合并后运行 `./Scripts/sync-strings.sh`，
删除它报告的 `stale` 条目，并为 fork 新增或改动的文案补齐 8 种语言，`./Scripts/lint.sh` 才会通过。
Capture 等 fork 功能里运行时才拼出键的显示名不会被提取，在目录里保留为 `manual` 条目。

## 只同步一个 feature 或 fix

先确认 PR 的状态、实际改动和依赖；已合并 PR 使用上游实际落地的 commit。
检查当前分支是否已经包含等价修复，再按依赖顺序 `git cherry-pick -x <commit-sha>`，让提交保留来源。
merge commit 需先检查父提交与差异，不能直接猜 `-m` 的值。未合并 PR 的代码需明确记录其未合并状态。

同样先备份、解决冲突、验证并推送。以后合并上游时复核这些提交是否已被上游覆盖，避免重复补丁。

## 验证与推送

同步源码后按 [testing.md](testing.md#definition-of-done) 完成全量 harness、lint、Model import
纯度检查和 Debug 构建，保证没有新增警告。涉及 Capture helper、导出、工程或打包时补 Release 构建。
开发过程中先跑受影响的 harness；收尾再跑全量。警告需区分上游既有项与本轮新增项。

构建检查使用独立 DerivedData，例如 `build/UpstreamCheck`，避免覆盖正在运行的 Dev bundle：

```sh
xcodebuild -project Tinycast.xcodeproj -scheme Tinycast -configuration Debug \
  -derivedDataPath build/UpstreamCheck CODE_SIGNING_ALLOWED=NO SWIFT_EMIT_LOC_STRINGS=YES build
```

该命令只验证编译。影响截图输出、翻译回填、焦点、权限或资源释放的改动，再验证对应的原生路径；
历史证据保留原日期和源码范围，未执行或未关闭的验收项继续标明。将验证结果及本次上游 SHA 写回文档后提交。

merge 同步与普通提交都是快进推送：

```sh
git push origin main
```

推送被拒绝说明远端有新提交，先 fetch 并整合，不能改用强推覆盖。推送后用
`git ls-remote origin refs/heads/main` 与 `git rev-parse HEAD` 核对，再检查工作区状态，并确认 CI 结果。
确认无误后删除本地备份分支。

日常源码同步的推送目标是 fork 的 `main`。合入 fork `main`、提交上游 PR 和发布应用分别按对应任务执行；
向上游贡献时遵循 [CONTRIBUTING.md](../CONTRIBUTING.md) 的 issue / `approved` 约定。

## 本机安装

本机使用的是 `/Applications/Tinycast.app`（`com.tinycast.app`），由 `main` 构建的签名 Release，
与 Dev 版并存。签名身份必须是钥匙串里的 `Tinycast Self-Signed`，否则辅助功能、屏幕录制等授权会失效。

```sh
git switch main && git pull --ff-only
# 不注入版本号会构建成 Tinycast.xcodeproj 默认的 0.1.0，应用内更新随即提示用 Releases 覆盖本地构建。
# 取 fork 最新 Release 的版本：本地标签混有上游合进来的 v0.12.x，git describe 会取到它。
VERSION=$(gh release view -R dnw3/tinycast --json tagName -q .tagName | sed 's/^v//')
xcodebuild -project Tinycast.xcodeproj -scheme Tinycast -configuration Release \
  -derivedDataPath build/InstallRelease \
  MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$(git rev-list --count HEAD)" build
APP=build/InstallRelease/Build/Products/Release/Tinycast.app
codesign --verify --deep --strict "$APP"
# 两条输出的 designated requirement 必须一致，否则停下检查签名证书。
codesign -d -r- "$APP"; codesign -d -r- /Applications/Tinycast.app
ditto /Applications/Tinycast.app "build/install-backups/Tinycast-before-$(date +%Y%m%d-%H%M%S).app"
osascript -e 'tell application id "com.tinycast.app" to quit'; sleep 2
rm -rf /Applications/Tinycast.app && ditto "$APP" /Applications/Tinycast.app
codesign --verify --deep --strict /Applications/Tinycast.app && open /Applications/Tinycast.app
```

`build/` 不进 git。确认新版正常后删除 `build/install-backups/` 里的旧应用备份，它们每份约 20 MB。

## 新机器或新会话

**新会话**：`AGENTS.md` 指向本文件，直接说"处理一下同步 PR""同步上游""重新安装"即可；
不依赖任何会话记忆。GitHub 上的 workflow、secret（`UPSTREAM_SYNC_TOKEN`、`LARK_WEBHOOK_URL`、
`LARK_WEBHOOK_SECRET`）和飞书机器人都在线上，重装系统不受影响。

**新机器或重装系统**：

1. 工具：Xcode（27+ / Swift 6.4）、`brew install swiftlint`、Node、`gh`（`gh auth login`）。
2. 代码与 remote：
   ```sh
   git clone git@github.com:dnw3/tinycast.git && cd tinycast
   git remote add upstream https://github.com/abue-ammar/tinycast.git
   git config remote.upstream.tagOpt --no-tags
   git fetch upstream
   ```
3. 签名证书：从备份导入 `Tinycast Self-Signed`（SHA-1 `CCC45372…D170`，有效期至 2036-10）：
   ```sh
   security import Tinycast-Self-Signed.p12 -k ~/Library/Keychains/login.keychain-db \
     -P '<备份密码>' -T /usr/bin/codesign
   security find-identity -p codesigning | grep "Tinycast Self-Signed"
   ```
   **不要重新生成**：新证书的签名与已安装应用不同，所有系统授权都要重新给，熟人也收不到应用内更新。
   2026-10-12 已导出 `.p12` 并演练过导入，由用户保管在密码管理器。重新备份时在"钥匙串访问 → 我的证书"里
   右键这一项单独导出；不要用 signing.md 的 `security export -t identities`，它会导出钥匙串里的全部身份，
   包括公司设备证书。
4. 验证：运行 [Swift Testing 全量测试](testing.md#the-test-suite) 和 `./Scripts/lint.sh`，然后按"本机安装"构建安装。

## 给熟人分发

面向少数熟人，不申请 Apple Developer ID、不做公证。机制只有三点：

- **更新源是 fork**：`ReleaseFeed.repository` 为 `dnw3/tinycast`，应用只看本仓库的 Releases。
  指回上游会让熟人的副本被"更新"成不含 Capture / Translation 的上游版，CI 的
  *Updates come from the fork* 步骤会拦下这种改动；同步上游时若此处冲突，保留 `dnw3/tinycast`。
- **签名是信任根**：更新器（上游 #1808）只接受两种包：附带上游发布密钥 Ed25519 签名（`.sig`）且有
  Developer ID 签名的，或满足运行中副本自身签名要求（designated requirement）的。fork 的发布只有自签名、
  不附 `.sig`，走后一条，要求是 `identifier "com.tinycast.app"` 加叶证书哈希，所以每个版本都必须由本机
  钥匙串里的 `Tinycast Self-Signed` 签名。合并 #1808 之前的副本用旧更新器，同样比对叶证书，能直接升上来。
  验证过的更新先暂存，退出 Tinycast 时才替换。证书丢失后，所有熟人都要手动重装新签名的版本并重新授权，
  按"新机器或新会话"备份 `.p12`。
- **通道是 `com.tinycast.app` 正式版**：版本号独立编号、只用 `X.Y.Z`，从 1.0.0 起，每次发版递增；
  一般每合并一轮上游加次版本号，仅修复加修订号。不能和上游安装并存，安装说明会提示先卸载上游版。

发版在本机运行，证书不离开本机：

```sh
git switch main && git pull --ff-only
./Scripts/release-fork.sh 1.2.0             # 构建、校验、打包，生成 build/dist/ 下的 zip 和说明
./Scripts/release-fork.sh 1.2.0 --publish   # 检查无误后发布 GitHub Release v1.2.0
```

脚本要求 `main` 干净且与 `origin/main` 一致，版本号大于上一个 Release；构建只含 arm64，并核对版本、
bundle ID、各可执行文件架构和签名叶证书，并以 `SELF_SIGNED` 模式运行 `verify-signature.sh`。说明以
`<!-- tinycast:install -->` 分隔：上半部分是更新内容，只显示在 GitHub 的 Release 页面（应用自上游 #1817 起
只在启动器里显示更新提示条，「更新日志」菜单打开 fork 的 Releases）；下半部分是首次安装步骤（卸载上游版、解压拖入、系统设置里"仍要打开"）和源码链接，
满足 AGPL 提供源码的要求。脚本写的更新内容只是提交标题，`--publish` 时还会重新生成；发布后用
`gh release edit vX.Y.Z -R dnw3/tinycast --notes-file <文件>` 换成写给熟人的中文说明，安装部分保留
脚本生成的原文（v1.5.1 起都这样发）。发布是公开操作，执行 `--publish` 前须经用户确认。

熟人首次安装需要手动放行一次；之后应用自己下载的更新不带隔离标记，不会再被 Gatekeeper 拦下，
签名不变，已授权限保留。发布后可按"本机安装"或直接用应用内更新升级本机。

`upstream` remote 设置了 `tagOpt = --no-tags`（`git config remote.upstream.tagOpt --no-tags`），
避免上游将来的 `vX.Y.Z` 标签与 fork 的发布标签在本地冲突。

## 源码同步与应用更新

README 的 Homebrew 与下载链接仍是上游的官方构建，不含 fork 功能；fork 的构建只经 fork Releases 分发。

本地使用 `main` 时，按 [development.md](development.md) 配置签名后运行
`./Scripts/build-and-run.sh`，构建并启动该 checkout 的 `Tinycast Dev.app`（`com.tinycast.app.dev`）。
Dev 不通过应用内更新器更新，继续使用本分支的新代码需要重新构建。

面向更多人的正式分发还需要 Developer ID 签名与公证、独立的应用名和 bundle ID，目前不做；现有机制见 [updates](features/updates.md) 与 [release](release.md)。

## 最近一次源码同步

| 项目 | 2026-12-25 记录 |
| --- | --- |
| 上游基线 | `d86200bc`（上一轮 `fc3eb71a`，53 个提交） |
| 同步方式 | [PR #14](https://github.com/dnw3/tinycast/pull/14) 本地 `--no-ff` 合并 `origin/upstream-main`，推送 `main`；合并后停用上游新增的 `gitlab-mirror.yml` 和 `macos-fallback.yml` |
| 上游改动 | 工程迁移为原生 Xcode 文件夹与本地 SwiftPM 包（`CalculatorEngine`、`SyntaxHighlighting`），移除 XcodeGen 与 `project.yml`，要求 Xcode 27 / Swift 6.4（#2141）；用原生扩展宿主替代 JS 扩展运行时（#2143、#2144、#2148、#2160、#2162、#2163）；新增启动器自定义组件、紧凑模式组件行和航班追踪组件（#2128、#2132、#2164、#2165）；测试按功能重排并新增隔离 UI 测试（#2145）；权限文案适配 macOS 26–27.3 及 `AccessibilityText` typed throws（#2114–#2120）；`ClipboardStore` 异步导入与数据防丢失保护（#2177）；API 连接编辑器模型浏览与 Gemini 发现/并行工具调用修复（#2127、#2156）；移除内置 `.tooltip` 改用原生 `.help`；移除 QuickActions 中的 Apple Translate；新增 Reminders 权限与麦克风静音 HUD（#2171）；官网文档与发布流程简化（#2111、#2112） |
| Fork 适配 | 保留 `com.tinycast.app*` 标识、`dnw3/tinycast` 更新源、`UpdateReadiness.Blocker.cleaning`、`CommandID.forkCompactBarOptions` 及 Capture / Translation / Disk Cleanup / Proxy / AI Agent / Clipboard 去重与 RTF。将 `Tinycast.xcodeproj/project.pbxproj` 迁移到原生文件夹结构并接回 `TextRecognitionHelper`、`CaptureWebP` / `CaptureWebPHelper`、`TinycastProxyHelper`、测试夹具与 `Embed mihomo` / `Embed TUN helper`；`ReleaseArchitecture.swift` 迁入 `Proxy/Model/`；`Zlib.swift` 保留 fork 所需的 `gzip` / `crc32`；`ChatMessage.swift` 保留 `[ChatToolUse].isLive`；`AIProvidersPanel.swift` 补齐图标枚举新 case；`KeychainSecretStore` 调用改传 `.uuidString`；`TranslationTarget.swift` 适配 `try? AccessibilityText.focusedElement`；全部 fork UI `.tooltip(...)` 迁移为原生 `.help(...)`（非激活面板开启 `allowsToolTipsWhenApplicationIsInactive`）；`AIChatSidebarPeekEdge.swift` 改用 `Theme.Colors.contextCardShadow`；`Localizable.xcstrings` 三方合并并同步清理 343 个失效键（4,526 → 4,183，0 缺失）；`ForkClipboardTests` / `ForkPasteboardTests` 适配异步 `importEntries`，`AIChatTests+Agent` 改挂 `AISuite.AIChatTests`，`QuickActionTests` 移除已删除的 `BuiltInQuickAction.translate` 断言；更新 `ci.yml`（移除 `xcodegen` 检查、扩展 Model 纯度扫描）与 `docs/architecture.md` |
| 自动检查 | Xcode 27.2 Debug / Release 构建均 0 错误、0 Swift 警告（`Contents/Helpers/` 下 6 项均齐备）；`./Scripts/lint.sh` 通过（`✓ lint-clean`），`ReleaseFeed` 与 CI Model 纯度检查通过；`TinycastTests` 全量 3,417 项中 3,400 项通过、13 项跳过、4 项失败（18,368 次参数化运行通过，8 次失败，0 运行时警告），全部 4 项失败均为未改动的 `FormInputTests`（本机离屏字形 `inkBounds()` 返回空值/NaN，属已知环境问题，独立复验一致） |

### 2026-12-09 同步记录

| 项目 | 2026-12-09 记录 |
| --- | --- |
| 上游基线 | `fc3eb71a`（上一轮 `d24fbaf0`） |
| 同步方式 | [PR #13](https://github.com/dnw3/tinycast/pull/13) 的 5 个上游提交本地无冲突合并，并补充 CI（Xcode 26.6 / Swift 6.3）编译崩溃修复后推送 `main` |
| 上游改动 | 紧凑模式下按一次 Escape 即清空搜索并收起到紧凑栏（#2048）；剪贴板「清空历史」/「删除全部条目」文案明确提示保留已置顶条目（8 种语言，#2075）；官网与 iCloud Sync 文档改版 |
| Fork 适配 | 无代码冲突；为兼容 CI 的 Xcode 26.6 / Swift 6.3，将 `OnboardingSetupPages` 与 `CalendarSettingsView` 中传给 `Binding(get:set:)` 的方法引用改为闭包包装，绕过 `@isolated(any)` reabstraction thunk 的 IRGen 崩溃 |
| 自动检查 | Xcode 27.2 Debug / Release 构建均 0 Swift 警告，lint、本地化、Model 纯度和 XcodeGen 一致性通过；`TinycastTests` 全量通过（2,948 项通过、1 项可选跳过、0 失败，共 18,853 次参数化运行） |

### 2026-12-05 同步记录

| 项目 | 2026-12-05 记录 |
| --- | --- |
| 上游基线 | `d24fbaf0`（上一轮 `ed7c2917`） |
| 同步方式 | [PR #12](https://github.com/dnw3/tinycast/pull/12) 的 15 个上游提交在本地合并，处理 44 个冲突文件 |
| 上游改动 | 首次引导改版，辅助功能授权改为可选，文件搜索与剪贴板历史支持 Quick Look，计算器支持裸写摄氏与华氏，快速链接、片段与自定义命令保存时显示 HUD |
| Fork 适配 | 保留剪贴板内容去重和富文本附件、统一的 OCR helper、菜单跟踪期间的截图热键以及划词翻译的剪贴板借用逻辑。应用标识与更新源沿用 fork 配置 |
| 测试迁移 | 本地和 CI 改用 Tinycast scheme 中的 Swift Testing。截图、翻译、磁盘清理、代理和剪贴板的回归纳入 `TinycastTests`，保留 OCR 异常退出和代理控制协议的子进程夹具 |
| 自动检查 | Xcode 27.2 Debug 构建无 Swift 警告，lint、本地化、Model 纯度和 XcodeGen 一致性通过。全量运行覆盖 2,948 项测试，修正 WebP 进程夹具和文件扩展名归属的两项失败后，相关 4 套件的 70 项测试复验全绿 |

### 2026-11-26 同步记录

| 项目 | 2026-11-26 记录 |
| --- | --- |
| 上游基线 | `ed7c2917`（上一轮 `58168bf7`） |
| 同步方式 | [PR #11](https://github.com/dnw3/tinycast/pull/11) 的 51 个上游提交在本地合并，处理 36 个冲突文件 |
| 上游改动 | Settings 独立进程，iCloud Sync 和剪贴板同步，AI 套餐用量菜单栏，文件路径搜索，计算器扩展，窗口房间快捷键，Notes 字数，以及主进程仅注册已启用功能的热键 |
| Fork 适配 | 保留 `com.tinycast.app` 和 `com.tinycast.app.dev` 的数据目录、系统授权与更新通道。自签名包使用原有签名，iCloud Sync 需要单独配置 CloudKit 权限及描述文件。截图、磁盘清理和代理的运行操作交给主进程，代理的连接及高级设置移入代理窗口。剪贴板保留内容去重和本机 RTF，远端删除时清理本机附属文件 |
| 自动检查 | Xcode 27.2 Debug / Release 构建，147 个 harness，lint、本地化、Model 纯度和生成工程检查 |
| 原生验收 | 独立标识符的临时副本成功启动 Settings 子进程。窗口检查超时，未完成代理设置交互及系统权限验收 |

### 2026-11-09 同步记录

| 项目 | 2026-11-09 记录 |
| --- | --- |
| 上游基线 | `58168bf7`（上一轮 2026-11-06 `c6da716a`） |
| 同步方式 | 同步 PR #10（17 个上游提交）有 17 个冲突文件，本地 merge `origin/upstream-main` 后推送 `main` |
| 吸收的上游改动 | AI：对话预设 Chat Presets，只在空对话的输入栏里选，对话保存预设的副本（#1796）；OpenAI、Anthropic、Gemini API 的推理强度选择（#1830）。外观：恢复 `panelScrim`、玻璃放到 scrim 之后，⌘K 菜单改由 SwiftUI 自己裁剪（#1839）；面板圆角交给 Liquid Glass、恢复窗口后重开紧凑模式（#1835、#1844；#1845 已被上游回滚）。设置、AI Chat 与命令输出菜单可在全屏 Space 里显示（#1828）；Notes 浮窗可按标题栏拖动（#1829）；计算器的单位分数、取整、利息、日期跨度与免连接词的货币对（#1823、#1831）；汇率改由 tinycast.dev 提供（#1842）；词典的双语条目排版（#1843）；扩展：spawn 的 stdio 文件描述符、恢复设置 storeValue 的 Form 字段（#1822、#1841）；安装改走 homebrew/cask（#1836）；README 改版 |
| 主要适配 | 外观：上一轮随 #1748 去掉 scrim 的 `HUDCapsule`（消息提示与 Agent 等待提示共用）和翻译面板，随 #1839 恢复 `panelScrim`；Capture 的卡片、浮动面板与提示同样恢复 `panelScrim`（撤回 `abe83c16` 跟随 #1748 的做法），工具条照旧是不带底衬的可交互玻璃，与启动器的浮动控件一致，不透明的 Capture 窗口照旧用系统背景；`captureScrim` 只用于视频两端的裁剪遮罩和帧上的标签。激活策略：#1828 把切到 `.regular` 从 `windowDidOpen` 挪到新增的 `windowWillOpen()`；Capture 的编辑器、录制、历史预览窗口和保存面板直接调用 `ActivationPolicy`，补上 `windowWillOpen()`，否则打开时停在 accessory。AI：`ChatSession` 同时带 Agent 的文件夹与线程和预设 stamp，`ChatHistoryStore` 各写各的表（`conversation_agents`、`conversation_presets`）；输入栏依次为预设菜单、文件夹菜单、模式菜单。文档：AGENTS.md 的对话框规则同时写上游的 Settings 例外和 fork 的 Agent 内联审批；README 取上游新版，fork 说明段并入 Capture 与 Translation 的介绍。本地化按键三方合并，两边都新增的 "Count" 取上游译文（中文「计数」，fork 的磁盘清理也用它） |
| 自动检查 | 143 个 harness 中 140 个通过：`form-input-test`、`cleanup-walk-test` 为本机已知失败；`file-search-test` 的 “undeclared waits on bytes” 失败与本轮无关（测试与源码未改）：本机有应用声明了 `com.facebook.jsx-source`，`.jsx` 不再是未声明类型。Debug 构建通过，Swift 警告 0；lint、本地化与 Model 纯度检查通过 |
| 原生验收 | 未在本机界面上验证：空对话里预设菜单与 Agent 文件夹、模式菜单同排时输入栏是否放得下，恢复 scrim 后的 HUD、翻译面板与 Capture 卡片和提示的外观，Capture 窗口打开时的 Dock 图标与全屏 Space 行为；上一轮遗留项照旧 |
| 证据 | 合并提交说明 |
| 发布 | 同日发布 [v1.7.0](https://github.com/dnw3/tinycast/releases/tag/v1.7.0)（`bcb7efba`，arm64 zip 33 MB，CI 通过）：本轮上游的对话预设、推理强度、恢复底色、全屏 Space 与计算器改动，以及 Capture 卡片和提示恢复底色；脚本生成的说明发布后换成手写中文版；下载的发布包与本地打包一致，签名 designated requirement 与 1.6.0 相同；本机已换装同一构建 |
| 后续 | 同日发布 [v1.1.0](https://github.com/dnw3/tinycast/releases/tag/v1.1.0)（`68813796`，arm64 zip 11 MB，CI 通过）：主程序与 4 个 helper（含 `FileIndexHelper`）均由 `Tinycast Self-Signed` 签名并启用 hardened runtime；本机经应用内更新升级到 1.1.0，签名叶证书不变、无隔离标记。2026-10-18 发布 [v1.2.0](https://github.com/dnw3/tinycast/releases/tag/v1.2.0)（`2e519584`，arm64 zip 11 MB）：新增 Disk Cleanup，统一截图与翻译界面；仓库 Actions 被停用，此版未经 CI，以本机全量 harness、lint 与 Debug / Release 构建为准；发版前 `Tinycast Self-Signed` 的代码签名信任曾丢失，已重新设为受信任。同日发布 [v1.2.1](https://github.com/dnw3/tinycast/releases/tag/v1.2.1)（`f268b752`，arm64 zip 11 MB，CI 通过）：清理 / 截图 / 翻译的体验打磨、参照 Maccy 的剪贴板改进与富文本、「语言」设置行；Actions 已重新启用。2026-10-20 发布 [v1.3.0](https://github.com/dnw3/tinycast/releases/tag/v1.3.0)（`655f90a3`，arm64 zip 11 MB，未同步上游）：AI Chat 的 Agent 模式（Claude Code / Codex，内联审批、等待提醒、步骤详情），长截图重写滚动拼接并支持 Tinycast 自身窗口，截图结果编辑器改版；本机全量 harness 122/124（`form-input-test`、`cleanup-walk-test` 为已知失败）、lint 与 Release 构建通过。2026-10-30 发布 [v1.5.1](https://github.com/dnw3/tinycast/releases/tag/v1.5.1)（`96721067`，arm64 zip 34 MB，CI 通过），本机换装同一构建、签名 designated requirement 不变；同日发布 [v1.5.2](https://github.com/dnw3/tinycast/releases/tag/v1.5.2)（`e0d83f01`，arm64 zip 34 MB，CI 通过）：紧凑模式快捷操作新增截图、翻译、选择代理节点、磁盘清理与 AI 聊天，本机已换装。v1.5.1 发版后按 [migrations.md](migrations.md) 删除已随 v1.5.1 发出的 `CompactFavoritesMigration`；上游以后改动或删除它时接受删除。2026-11-02 发布 [v1.5.3](https://github.com/dnw3/tinycast/releases/tag/v1.5.3)（`abe83c16`，arm64 zip 34 MB，CI 通过）：本轮上游的原生 glass、紧凑模式阴影与自定义命令提示末行，以及 Capture 表面统一；脚本生成的说明发布后换成手写中文版；本机已换装同一构建，签名 designated requirement 不变、无隔离标记。同日发布 [v1.5.4](https://github.com/dnw3/tinycast/releases/tag/v1.5.4)（`bf6bbd3e`，arm64 zip 34 MB）：截图画布原先只加载可见的前四个分块，长截图按宽度缩放时大半落在低清预览上，改为按显示精度加载全部可见分块；结果窗口的截图 / 长截图切换改用图标。CI 首次只因上游的 `file-search-session-test` 计时断言失败，重跑通过；本机已换装同一构建。2026-11-02 同步上游 `cc96c2dc`（PR #8），发布 [v1.5.5](https://github.com/dnw3/tinycast/releases/tag/v1.5.5)（`01f7074a`，arm64 zip 34 MB，CI 通过）：只含本轮上游改动，fork 自有功能无变化；本机已换装同一构建。2026-11-06 同步上游 `c6da716a`（PR #9），同日发布 [v1.6.0](https://github.com/dnw3/tinycast/releases/tag/v1.6.0)（`9bd76f2e`，arm64 zip 34 MB，CI 通过）：本轮上游的新更新器、深层链接与 AI、剪贴板、窗口、计算器改动；发布包按 1.5.5 的签名要求和新更新器的严格校验实测通过；本机已换装同一构建 |

下次同步时更新本节的日期、上游 SHA、改动摘要、验证范围与证据链接；旧证据文件保留，便于回溯。
