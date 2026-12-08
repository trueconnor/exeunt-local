# Exeunt Local Fix

个人维护的 Exeunt 修复版：关闭最后一个窗口时退出 App，最小化时保留窗口与 App。
基于 [Gentatsu/exeunt v1.1.1](https://github.com/Gentatsu/exeunt/tree/v1.1.1)，沿用 MIT 许可证。
这是个人修改版，与原作者官方发布渠道独立。源码及分发 ZIP 均附带原始 LICENSE 和来源 NOTICE；公开再分发时请继续保留。

当前运行代码版本：**1.1.1-local.2**。支持 macOS 13+ 的构建目标；实际窗口测试在 macOS 26.6.2、Apple Silicon 上完成。

## 在新的 Mac 上安装

1. 登录自己的 GitHub 账号，打开本仓库的 [Releases](https://github.com/trueconnor/exeunt-local/releases/latest)。
2. Apple Silicon（M 系列）Mac 优先下载 `Exeunt-1.1.1-local.2-arm64-verified.zip`。这是原机器上实际测试过的安装包。
3. Intel Mac 下载 `Exeunt-1.1.1-local.2-universal.zip`；通用包包含 arm64 和 x86_64，编译和签名检查通过，但 Intel 真机行为尚未实测。
4. 解压，将 `Exeunt.app` 拖入「应用程序」。如果已有 Exeunt，先从它的菜单栏退出，再用 Finder 替换并保留旧版备份。
5. 首次打开时，本地临时签名可能触发 macOS 安全提示。确认来源是自己的本仓库后，在「系统设置 → 隐私与安全性」中按系统提供的方式允许打开。不要关闭 SIP 或全局 Gatekeeper。
6. 在「隐私与安全性 → 辅助功能」中添加 `/Applications/Exeunt.app` 并打开开关。这一步需要你在新 Mac 上亲自授权，无法随仓库迁移。
7. 在 Exeunt 中勾选「最后一个窗口关闭时退出 App」「退出所有 App，列表中的除外」和「登录时打开 Exeunt」。Finder 和 Exeunt 自身永远不会被自动退出。
8. 如果刚授权后没有生效，从 Exeunt 菜单退出并重新打开一次。用空白文档检查黄色按钮/⌘M 保留窗口，红色按钮/⌘W 关闭最后窗口后退出。

不需要 LuLu。仓库不包含旧电脑的应用偏好、辅助功能授权或防火墙规则。后台常驻工具可按需要加入退出例外。

安装包使用 **ad-hoc 本地签名，没有原作者 Developer ID 签名和 Apple 公证**。相同源码重新编译后签名可能改变；系统可能要求移除旧辅助功能条目，再重新添加。详见 [部署与恢复](docs/DEPLOYMENT.md)。

## 从完整源码构建

只需 Apple Command Line Tools，不需要付费 Apple 开发者账号或原作者证书。首次安装工具可运行：

```sh
xcode-select --install
```

安装好工具、下载或克隆本仓库后，在仓库根目录运行：

```sh
python3 tools/run-regression-tests.py
python3 tools/build.py                     # 构建当前 Mac 架构
python3 tools/build.py --arch universal    # 或构建 Apple Silicon + Intel 通用包
```

产物位于 `build/Exeunt.app`、`build/Exeunt-*.zip`，校验信息在 `build/build-manifest.json`。
构建过程不联网、不下载依赖；本仓库包含 Swift 代码、图标和语言资源。

首次安装到尚无 Exeunt 的位置，可以运行：

```sh
tools/install.sh --dry-run
tools/install.sh
```

脚本不自动终止 App、不覆盖已有安装、不代替系统授权。已有安装请用 Finder 替换。如果终端被 macOS 的应用管理保护拒绝，也直接使用 Finder。

也可用完整 Xcode 打开 `Exeunt.xcodeproj`；工程已改为本地临时签名。命令行构建是本次验证过的主路径。完整 Xcode 可使用 `swift test` 运行标准 XCTest；只有 Command Line Tools 时使用上面的独立回归运行器。

## 修复机制

原版主要比较操作前后窗口数。修复版识别关闭/最小化操作，并跟踪原窗口的真实生命周期；仅在原窗口都已销毁、没有其他标准窗口且符合退出名单时请求正常退出。

- 黄色按钮、⌘M 和窗口最小化通知取消待执行的退出检查。
- 关闭按钮、菜单、⌘W，以及已跟踪窗口的销毁通知，可以触发延迟复核。
- 窗口状态分为存活、最小化、销毁和未知；未知不会直接当作关闭。
- 每个 App 独立维护检查标识，防止旧的延时检查在状态变化后继续执行。
- 保留正常 Quit 与保存提示，不强杀进程。

详见 [算法说明](docs/ALGORITHM.md) 和 [验证范围](docs/VALIDATION.md)。

## 文件布局

- `Exeunt/`：完整 Swift 运行代码与资源。
- `ExeuntTests/`：退出策略和关闭证据回归测试。
- `tools/build.py`：无第三方依赖的构建、资源生成、签名和打包。
- `tools/install.sh`：安装检查与首次安装辅助脚本。
- `tools/run-regression-tests.py`：Command Line Tools 环境的回归运行器。
- `Exeunt.xcodeproj/`、`Package.swift`：Xcode 工程和纯策略测试包。
- `docs/`：部署、算法、验证与原版参考资料。
- `UPSTREAM.json`、`LICENSE`：来源与许可证。

GitHub Actions 提供手动触发的构建检查，不自动发布或自动升级当前安装。
