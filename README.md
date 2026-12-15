# Burrow 🪐

> Mac 原生系统维护工具 — 概览 · 清理中心 · 工程 · 安装包 · 软件 · 应用瘦身 · 优化 · 分析 · 状态
>
> 灵感来自开源项目 [Mole](https://github.com/tw93/mole)(鼹鼠),Burrow 是鼹鼠深挖的洞穴。
> 纯 SwiftUI 实现,仅依赖 [Sparkle](https://sparkle-project.org)(自动更新)。

## 功能导航

| 模块 | 行星 | 功能 |
|------|------|------|
| 概览 | Orbit | 启动磁盘、Mole 健康评分、最近操作。点击扫描后可查看预计清理量，并在清理中心逐项确认 |
| 应用瘦身 | Uranus | 在窗口内扫描通用应用、逐项勾选、确认替换并查看处理结果。仅适用于 Apple Silicon |
| 清理 | Earth | 扫描应用缓存、日志、开发者缓存(DerivedData / npm / pnpm / gradle / cargo / VS Code 等)、系统残留、**孤儿启动项**(指向已删程序的 LaunchAgent)、废纸篓;逐项确认后清理,默认移入废纸篓可恢复 |
| 工程 | Saturn | 递归扫描项目构建产物与依赖(`node_modules` / `.build` / `target` / `Pods` / `.gradle` / `__pycache__` 等),靠「工程标记文件」启发式判定避免误伤,命中即剪枝 |
| 安装包 | Neptune | 查找下载 / 桌面 / 缓存里遗留的 `dmg` / `pkg` / `iso` / `xip` 安装包,默认勾选超过 30 天未改动的旧包 |
| 软件 | Mars | 应用卸载:在 15+ 个 Library 目录中检测残留(Application Support、Containers、Preferences、LaunchAgents 等);启动项管理;**EDR / MDM 安全软件受保护禁止卸载** |
| 优化 | Mercury | 重建 Quick Look / Launch Services / Spotlight、刷新 DNS、释放内存、清理 .DS_Store,带执行日志,需要管理员权限的任务由系统弹窗授权 |
| 分析 | Jupiter | Squarified 树图磁盘可视化,单击钻取目录、面包屑导航、**当前目录 `/` 增量过滤**、右键 Finder 显示 / 移到废纸篓 |
| 状态 | Sun | 实时监控:CPU(host_processor_info)、内存 / 交换(vm_statistics64)、网络速率(getifaddrs)、磁盘、电池(IOKit,循环次数与健康度)、Top 进程,60 秒走势图 |

另有 **菜单栏 HUD**:常驻显示 CPU 占用,下拉面板展示迷你 bento 指标卡。**操作历史**:清理 / 工程 / 安装包 / 卸载等操作自动记录,设置窗口「历史」页查看累计释放量。

## Mole CLI 适配

Burrow 1.3.0 适配 Mole `V1.77.0`。未安装 Mole 时，原有七个原生模块仍可使用。

- 「概览」和「状态」读取 `mo status --json` 的健康快照，可手动刷新。实时曲线由原生监控提供。「分析 → 大文件排行」使用 `mo analyze --json`，支持选择目录、钻取、按大小排序和定位文件。
- 「应用瘦身」加载 Mole 1.77.0 的 `bin/slim.sh`，先校验脚本 SHA-256，再用 `--dry-run` 取得候选清单。确认后重新扫描，按完整路径、文件身份、签名团队、大小和处理清单匹配，调用 Mole 的 `slim_one_app` 处理副本。脚本不匹配时停止。原件保留在废纸篓，应用更新可能恢复 Intel 代码。
- 「清理中心」「优化」在应用内显示 `--dry-run` 输出。工程、安装包、卸载的 Mole 预览需要交互，确认后在终端运行对应的 `--dry-run` 命令。预览不会自动执行删除。原生清理默认移到废纸篓，实际可用空间取决于后续清空操作。
- 「工程」可多选并保存目录，嵌套路径只扫一次。`mo purge --paths` 单独管理 CLI 范围。「优化」可查看 Touch ID 状态，在终端交互配置 `mo touchid` 和 `mo optimize --whitelist`。Mole 白名单不影响 Burrow 原生任务。

- 「设置 → Mole CLI」按顺序查找 `/opt/homebrew/bin/mole`、`/usr/local/bin/mole`、`~/.local/bin/mole`。未安装时可在终端执行 `brew install mole`，然后点击刷新。
- 点击「更新 CLI」并确认后执行所示路径的 `mole update`，完成后重新读取版本。需要交互授权时请在终端运行 `mo update`。Burrow 自身仍通过 Sparkle 更新。
- 使用 `mole history --json --limit 20` 显示最近的命令、时间、数量和大小。旧日志归属不确定时隐藏数量和大小，缺少结束标记时单独提示。CLI 历史与 Burrow 的本地历史独立。
- 磁盘分析区分完整、部分可读和无法读取。`≥` 表示已测得的下限，无法读取的目录保留在列表中。扫描结果不完整的目录无法直接从分析页移到废纸篓。
- 工程扫描新增 Zig、Dart、tox、nox、Terragrunt、前端框架和 Android NDK 等产物规则，要求同级工程标记。安装包扫描只读取 ZIP 目录，检查前 50 条是否含 `.app`、`.pkg`、`.dmg` 或 `.xip`，跳过损坏、超时或目录列表超过 4 MiB 的 ZIP。新增规则和 ZIP 均默认不勾选。

## 安全设计

- 清理默认「移到废纸篓」,可随时恢复;仅清空废纸篓为永久删除且默认不勾选、需二次确认
- 关键系统缓存(CloudKit、FileProvider、HomeKit 等)硬编码保护,绝不列出
- 端点安全 / MDM 软件(CrowdStrike、SentinelOne、Jamf、ESET 等)受保护,禁止从「软件」模块卸载
- 工程构建产物仅匹配带工程标记(package.json / Package.swift / Cargo.toml 等)的目录,`dist` / `build` / `venv` 等宽泛名默认不勾选
- 白名单:右键任意扫描条目「加入白名单」,设置窗口可管理
- 应用名残留匹配要求精确,bundle id 匹配要求前缀/包含,避免误伤

## 构建与运行

```bash
# 调试运行
swift run

# 打包 Burrow.app(含图标、ad-hoc 签名)
./scripts/package.sh
open dist/Burrow.app
```

要求 macOS 14+、Xcode 命令行工具。

> 部分目录(如 Safari 容器)受系统隐私保护,如需完整扫描请在
> 「系统设置 → 隐私与安全性 → 完全磁盘访问权限」中授权 Burrow。

## 签名与发布

`scripts/package.sh` 自动检测钥匙串中的 **Developer ID Application** 证书:找到则以
hardened runtime + timestamp 真实签名,否则回退 ad-hoc(可用 `SIGN_IDENTITY` 环境变量指定身份)。

**CI / CD**(`.github/workflows/build.yml`):push 到 `main` 自动构建打包并上传产物;
推送 `v*` tag 自动创建 GitHub Release。要让 CI 使用真实签名与公证,配置以下 Secrets(均可选,缺省时 CI 用 ad-hoc 签名照常跑通):

```bash
# 1. 从钥匙串导出 Developer ID 证书(本机执行,会提示设置导出密码)
#    钥匙串访问.app → 我的证书 → Developer ID Application → 导出为 cert.p12
base64 -i cert.p12 | gh secret set DEVELOPER_ID_P12_BASE64
gh secret set DEVELOPER_ID_P12_PASSWORD   # 输入导出密码

# 2a. 公证方式一(推荐):App Store Connect API Key
#     App Store Connect → 用户和访问 → 集成 → 创建 API 密钥(.p8 只能下载一次)
gh secret set APPLE_API_KEY      # Key ID,10 位字母数字
gh secret set APPLE_API_ISSUER   # Issuer ID(UUID,页面顶部)
gh secret set APPLE_API_KEY_P8 < AuthKey_XXXXXXXXXX.p8

# 2b. 公证方式二(后备):Apple ID + App 专用密码(appleid.apple.com 生成)
gh secret set NOTARY_APPLE_ID NOTARY_TEAM_ID NOTARY_PASSWORD  # 逐个设置

# 3. 发版(先在 Resources/Info.plist 递增 CFBundleShortVersionString 与 CFBundleVersion)
git tag v1.0.3 && git push origin v1.0.3
```

## 自动更新(Sparkle)

App 内置 [Sparkle](https://sparkle-project.org):启动后默认每天检查一次更新,也可在
菜单栏「Burrow → 检查更新…」或「设置 → 关于」手动检查。更新包经 **EdDSA 签名**校验
(`SUPublicEDKey`),即使托管地址被劫持也无法推送恶意更新。

更新包与 appcast 都由**本仓库自身**托管(需仓库公开):CI 在打 tag 时把 `Burrow.zip`
发到本仓库 Release,用 `sign_update` 对其做 EdDSA 签名并按 App 版本生成 `appcast.xml`、
以内置 `GITHUB_TOKEN` 提交回 `main`。App 读 `https://raw.githubusercontent.com/lfkdsk/burrow/main/appcast.xml`
(见 Info.plist `SUFeedURL`)。无需任何外部 token。

### 一次性配置

```bash
# 1. 生成 EdDSA 签名密钥(私钥入钥匙串;打印公钥;导出私钥文件)
./scripts/setup_sparkle_keys.sh
#    · 把打印出的公钥填入 Resources/Info.plist 的 SUPublicEDKey(替换占位符)
#    · gh secret set SPARKLE_ED_PRIVATE_KEY < sparkle_private_key.txt && rm sparkle_private_key.txt

# 2. 仓库设为公开(先自查 git 历史无误提交的密钥/凭据)
gh repo edit lfkdsk/burrow --visibility public
```

配置完成后,发版流程即为「改版本号 → 打 tag → push」,CI 自动完成签名、公证、发布与 appcast 更新。

> 首个已填好 `SUPublicEDKey` 的版本发布后,后续版本才能被老版本检查到;`SUPublicEDKey`
> 与 `SPARKLE_ED_PRIVATE_KEY` 必须来自同一把密钥。

> 本地若遇 `swift build` 卡在「Downloading binary artifact ...Sparkle-for-Swift-Package-Manager.zip」,
> 多为网络对该二进制包的下载受阻;可先 `curl -L` 预取该 zip 或重试,CI 环境不受影响。

## 项目结构

```
Sources/Burrow/
├── BurrowApp.swift          # App 入口:主窗口 + MenuBarExtra + Settings
├── Theme.swift              # 模块/行星定义、bento 卡片样式
├── Services/
│   ├── DiskUtils.swift      # 磁盘大小计算、废纸篓、Shell(含管理员授权)、白名单
│   ├── CleanService.swift   # 清理扫描引擎(缓存/日志/开发者/系统/孤儿启动项/废纸篓)
│   ├── PurgeService.swift   # 工程构建产物扫描(工程标记启发式)
│   ├── InstallerService.swift # 遗留安装包扫描(dmg/pkg/iso/xip)
│   ├── UninstallService.swift # 应用列表、残留检测、启动项、EDR 保护
│   ├── OptimizeService.swift  # 7 项维护任务
│   ├── AnalyzeService.swift   # 文件树扫描 + squarified treemap 布局
│   ├── StatusMonitor.swift    # mach / sysctl / IOKit 系统采样
│   ├── OperationLog.swift     # 操作历史持久化
│   └── UpdaterService.swift   # Sparkle 自动更新封装(菜单/设置入口)
└── Views/                   # 各模块 SwiftUI 视图 + 行星动画
```

打包与发布脚本见 `scripts/`:`package.sh`(打包+嵌入签名 Sparkle)、
`setup_sparkle_keys.sh`(一次性生成更新签名密钥)、`render_icon.swift` / `render_planets.swift`(离线渲染视觉资产)。
