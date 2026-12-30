# 安装 AI Remote

**目前仅支持搭载 Apple M 系列芯片的 Mac，系统需为 macOS 14.2 或更高版本。Windows 版即将发布，敬请期待。** 开发机实际验证了 macOS Sonoma 14.2 与 G9N9N 固件 26.7。更高版本的蓝牙按键行为有待验证。Intel Mac、iPhone 和 iPad 均不支持。

## 交给 AI 助手

把下面这段话发给能够访问本机终端的 AI 助手。

> 请安装 https://github.com/yhwphp/AI-Remote 的 Mac 版。阅读该仓库的 INSTALL.md，在本机检查系统和芯片，校验发布包后打开安装器。需要微信语音，保留系统及会议软件的音频设置。授权和重启交给我。

助手请按以下步骤操作。

1. 在目标机器运行 `uname -s`、`sysctl -n hw.optional.arm64` 和 `sw_vers -productVersion`。依次要求 Darwin、1 和至少 14.2。不满足时停止并说明原因。如果助手无法操作目标 Mac，请提供下方手动下载链接。
2. 从 [这个项目的主分支](https://github.com/yhwphp/AI-Remote/tree/main) 获取同一提交中的 `install.sh` 和 `SHA256SUMS`，先检查脚本和下载来源。使用新目录，避免覆盖用户文件。不要直接把远程脚本交给 shell。
3. 告知用户应用为本地签名测试版，安装包未签名，未经 Apple 公证。默认运行 `bash install.sh`。只使用本机普通话时运行 `bash install.sh --local`。仅下载并校验时加 `--download-only`。脚本仅使用 Mac 系统工具。若 GitHub 直接下载中断，脚本会从同一版本的 GitHub API 分段重试，仍以仓库内的校验清单为准。校验失败时停止。
4. 脚本会在「下载」中新建目录并校验应用包。若需新装虚拟麦克风，还会从厂商下载 BlackHole 2ch 0.7.1，校验 SHA-256 和厂商签名，在访达选中它。系统安装器打开后由用户完成确认。应用安装结束后，如本次有下载驱动，请再打开同目录的驱动包由用户安装。不要自动重启、代输密码、改动默认音频设备或关闭安全设置。系统拒绝安装时停止。
5. 检查「应用程序」里的 AI Remote 版本。先在「连接与测试」试手势，不向真实对话发送消息。仅打开安装器时不能宣称安装完成。

## 自己安装

1. [下载 AI Remote v0.1.12](https://github.com/yhwphp/AI-Remote/releases/download/v0.1.12/AI-Remote-0.1.12-macOS-arm64.pkg)。在下载目录执行 `shasum -a 256 AI-Remote-0.1.12-macOS-arm64.pkg`，对照[校验清单](SHA256SUMS)。如果结果不同，停止安装。
2. 退出旧版，双击 PKG。应用是本地签名的测试版，安装包没有签名，也没有 Apple 公证。系统可能阻止安装。请遵守系统及组织安全策略，可改为审查源码并[本地构建](README.md#在开发机重建)。
3. 使用微信输入法语音时，另需微信输入法和 [BlackHole 2ch](https://github.com/ExistentialAudio/BlackHole)。已安装者不用重复安装。首次安装驱动后请保存工作并自行安排重启。使用本机普通话可跳过此步。
4. 同时长按遥控器的返回键和主页键至指示灯闪烁，在系统蓝牙中连接 Chromecast Remote。打开 AI Remote，允许蓝牙、输入监控及辅助功能。按语音模式授予识别权限。仅在微信输入法内将麦克风选为 BlackHole 2ch，按住说话设为 Fn，不改 Mac 默认输入输出。

单击可能发送已聚焦的草稿。请先在测试页验证，再到「应用管理」核对允许操作的客户端。默认手势模式读取实时蓝牙日志，可能包含其他蓝牙设备事件，应用不保存或上传日志。若不希望读取，请选择「标准按键」或暂停连接。[查看连接和按键故障说明](README.md#连接与测试)。
