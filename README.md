# DisplayRecover

Mac mini 经 Dell U2725QE 的 KVM 从 Windows 切回来，键盘已经能用，屏幕却提示「雷电无信号」？等键盘接回 Mac，按一次 **Ctrl + Win + Shift + B**，让 macOS 重新设置视频输出。

这是一个手动触发的 macOS 后台工具。**每按一次，先切到固定 60 Hz，间隔 0.5 秒后再切到固定 120 Hz，最终停在固定 120 Hz**，保持 3840 × 2160 输出和 1920 × 1080 HiDPI。不会自动触发，不重启 GPU 驱动，也不通过 DDC/CI 控制显示器。切换过程中可能短暂闪黑。

| 按键前 | 按一次后 |
| --- | --- |
| 固定 120 Hz | 固定 60 Hz，间隔 0.5 秒后回到固定 120 Hz |
| 固定 60 Hz | 先写入 60 Hz，间隔 0.5 秒后切到固定 120 Hz |
| 可变 48–120 Hz 或未知模式 | 不切换，提示检查设置 |

距上次按下至少 **5 秒**后可再次执行恢复。两组 macOS 快捷键 `⌃⌘⇧B` 和 `⌃⌥⇧B` 均可用，兼容 Win / Alt 互换的外接键盘。首次启动允许通知后，系统横幅会显示「KVM 黑屏恢复工具」、回读确认的刷新率及再次恢复的按键。拒绝通知不影响切换。

## 适用范围

- 实测为 Mac mini M6、macOS 27.2.1、单台 Dell U2725QE（固件 M2T102），Mac 端雷电 / USB4，Windows 11 端 DP。无需安装 DDPM 才能使用本工具。
- 仅处理上述型号和缩放档。显示器必须仍被 macOS 识别为在线、激活且未休眠。显示器完全掉线、键盘没切回来或尚未登录时，本工具无法接管。
- 在「系统设置 → 显示器」选择 **固定 120 赫兹**或 **固定 60 赫兹**。程序每次读取当前模式并枚举候选，不缓存或硬编码模式 ID。`IOFlags` 的匹配规则来自这台设备的实测，不是通用 VRR 检测 API。

[排查笔记](FINDINGS.md) 解释为什么两个标称 120 Hz 的模式不同、为什么放弃自动检测，以及哪些结论尚未得到验证。

## 从源码运行

在装有 Swift 编译器与 macOS SDK 的 Mac 上构建。无需第三方依赖、管理员权限或网络服务。建议先做只读检查：

```bash
git clone https://github.com/arloor/DisplayRecover.git
cd DisplayRecover
./build-manual.sh
./build/DisplayRecover.app/Contents/MacOS/display-recover --dry-run
```

构建脚本会运行模式选择测试、生成 `.app` 并在本机 ad-hoc 签名。`--dry-run` 只枚举模式，不注册快捷键、不申请通知、不更改显示设置。`recover 60=... then 120=...` 应分别指向固定的 60 和 120 Hz 模式。有 `skip` 时先检查显示器、缩放和固定刷新率，不要直接照抄别人的模式编号。

**首次安装并登录自启**（在图形会话中执行，不要用 sudo）：

```bash
./install.sh
```

脚本在构建和只读检查通过后安装到 `~/Library/Application Support/DisplayRecover/DisplayRecover.app`，注册用户级 LaunchAgent，立即启动；以后登录时启动，异常退出后由 launchd 重启。没有窗口和 Dock 图标。脚本拒绝覆盖已有安装。仅为本地构建，不是已公证的分发包。

## 排查与卸载

```bash
launchctl print "gui/$(id -u)/local.arloor.display-recover"
tail -n 30 "$HOME/Library/Logs/DisplayRecover/events.log"
```

- 没有 `request`：检查 `register` 结果、键盘连接及修饰键映射。`skip busy/cooldown` 表示按得太快或上一次恢复尚未完成。
- `submit_60 result=0`、`submit_120 result=0`：系统分别接受了两次请求，日志里的 `elapsedMs` 可核对两段间隔。`mode_verified`：系统回读匹配最终的固定 120 Hz。**这些结果都不证明屏幕已经亮起**。若仍无信号，可尝试手动重新选择输入源或关闭再打开显示器。
- `unsupported`、`noPeer`、`ambiguous`、`reverseMismatch`：规格不符合或配对不唯一，程序拒绝写入。`stuck_at_60` 表示最终回读仍停在 60 Hz，`abort display_lost` 表示第二阶段前显示器已掉线。通知未出现时检查系统通知权限和专注模式。

停用并移除自启：

```bash
launchctl bootout "gui/$(id -u)/local.arloor.display-recover"
```

随后在访达中将 `~/Library/LaunchAgents/local.arloor.display-recover.plist` 和上面的 `DisplayRecover.app` 移到废纸篓。日志目录 `~/Library/Logs/DisplayRecover/` 可单独保留或删除。停用不会修改当前刷新率。

## 代码索引

- `Manual.swift`：全局快捷键、目标屏检查、60 → 120 Hz 两段模式提交与只读回查。
- `ModePair.swift` / `ModePairTests.swift`：固定档动态匹配、歧义拒绝及测试。
- `Notifications.swift`：原生通知与授权。仅记录工具自身事件到本机，不采集普通按键，不常驻监控 USB 或内核日志。
