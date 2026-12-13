# 从「雷电无信号」到一次手动模式切换

**最有用的判断：键鼠能用，不等于视频已恢复；系统报告模式正常，也不等于面板已经亮起。** 以下是 2026-12-13 在一套实际设备上观察到的结果，不是厂商对根因的确认。

## 环境与故障

```text
Mac mini M6 ── Thunderbolt / USB4 40 Gbps ──┐
                                           Dell U2725QE ── USB 键鼠
Windows 11 ─── DisplayPort + USB 上行 ──────┘
```

Mac 运行 macOS 27.2.1，显示器固件 M2T102，DDPM 2.3.0.2005。通过 DDPM 切换内置 KVM 后，Mac 端有时提示雷电无信号，甚至进入显示器待机。重新选择输入源有时能恢复；关闭再打开显示器也能恢复。Windows 端也有类似用户观察，但这里没有 Windows 驱动层的诊断证据。

一次只在 Windows 停留约 16 秒就复现了黑屏。Mac 当时的系统空闲睡眠已关闭，显示休眠为 20 分钟，因此不能用空闲定时器解释这次故障。

## 为什么不自动触发

| 实测场景 | Mac 侧观察 | 画面 |
| --- | --- | --- |
| 切回，随后重启显示器 | HPD IRQ、三项 DSC 错误、`linkStable=YES`，关闭前未观察到重新训练 | 黑屏 |
| 另一次切回 | USB Hub 接回，约 36 秒内未观察到 HPD 或 DSC 报错 | 黑屏，显示器进入待机 |
| 再次切换输入源 | USB Hub 接回，没有上述错误记录 | 正常 |
| 可变刷新率下连续三次切回 | 三次均有 HPD IRQ 和三项 DSC 错误，工具未执行切换 | 均正常 |

三项记录是 `DSC RC BUFFER UNDERRUN`、`DSC RC BUFFER OVERFLOW` 和 `DSC CHUNK LENGTH ERROR`。这些日志不能单独判定黑屏：有记录也能正常显示，无记录也可能无信号。实时 `log stream` 还曾漏掉事后 `log show` 能读到的记录。不能把一次日志缺失解释为硬件一定没有异常。

HPD 是热插拔检测信号。一次故障中只有中断（`irqhpd=YES, lvlchg=NO`），Mac 仍报告链路稳定；关开显示器后才观察到 HPD 电平从低到高、DP 链路训练成功（约 76 ms）和 DSC 编码重新配置。这提示同步恢复值得调查，但不能据此把责任归给 macOS、线材或 Dell 固件中的某一方。

USB Hub 的重连更容易观察，但正常切回、开关显示器、插拔线缆也会触发。自动切换会给正常用户造成不必要的闪黑。因此最终保留手动快捷键，**不使用后台故障检测器**。

## 两个 120 Hz 模式并不等价

同一块屏幕、同一组分辨率下的实测样本（编号仅在当次枚举中有意义）：

| CoreGraphics ID | `refreshRate` | `IOFlags` | 驱动 VRR 状态 | 本版选择 |
| --- | ---: | --- | --- | --- |
| 136 | 120 | `0x02000007` | `NO`，固定 120 Hz | 是 |
| 137 | 120 | `0x02000003` | `YES`，Adaptive Sync 48–120 Hz | 否 |
| 139 | 60 | `0x02000003` | `NO`，固定 60 Hz | 是 |

136 与 137 的底层 `timingID=76`、`colorID=115`、像素时钟和 DSC 参数相同，公开标志只差 `kDisplayModeDefaultFlag`（0x4）。最初误以为两者完全相同。对照系统设置和驱动的 `VRR=YES/NO`、`AdaptiveSync Range` 才发现策略不同。**DefaultFlag 不是 VRR 开关**，137 和 139 就拥有相同的 flags。标称刷新率也不是面板实时扫描频率。

本工具只匹配实测过的频率、flags、设备和分辨率组合，并要求正反方向唯一。系统或固件变化后应重新核对；仅靠这些公开字段无法保证所有系统上都排除了 VRR。切到 60 Hz 也不代表禁用 DSC：本机两个固定档均记录为 `DSC=YES VRR=NO`。

## 各种方案究竟验证到了哪一步

1. **原样写回当前模式**：直接设置和配置事务都返回成功，但正常亮屏时未观察到模式变化回调或 DSC 重新配置。不能据此证明黑屏时一定无效。
2. **120 → 60 → 120 自动往返**：能重新配置视频输出，但两次写入可能多闪一次，而且自动触发无法可靠识别黑屏。
3. **固定 120 ↔ 可变 48–120**：实测有一次真实黑屏在手动切换后恢复。随后三次切回正常，样本不足以证明 VRR 更稳定。该方案改变刷新率策略，已弃用。
4. **当前固定 120 ↔ 固定 60**：按一次只提交一个模式，不自动回切。实体键盘双向验证通过，约 1.2 秒完成系统回读，内核确认两档均为 `VRR=NO`，两次通知均可见。这个时间不是面板亮起耗时；上述真实黑屏成功样本属于第 3 项，不能算作当前版本成功率。

Windows 的 `Ctrl + Win + Shift + B` 是交互灵感，不代表 macOS 端重启显卡驱动。本机 ROG 的 Win 和 Alt 被交换过，只有模拟逻辑键的测试曾漏掉这个问题，因此同时支持 Command 和 Option 两种组合。

## 如何复核

先在正常亮屏时用实体键盘按两次，间隔至少 5 秒。对照工具的 `request`、`submit`、`mode_verified` 与以下只读查询。日志格式随系统变化，查不到不代表没有发生。

```bash
/usr/bin/log show --last 5m --style compact --predicate 'process == "kernel" AND (eventMessage CONTAINS " VRR=" OR eventMessage CONTAINS "AdaptiveSync Range" OR eventMessage CONTAINS "handleDSCStatusChanged" OR eventMessage CONTAINS "HPD event:" OR eventMessage CONTAINS "trainLinkGated Link training")'
```

真实故障时，记录切回前刷新率、Windows 停留时长、切回后是否直接显示、键盘是否接回、按键后 5 秒是否恢复、是否仍需重启显示器。把「正常切回」和「黑屏后按键恢复」分开统计。分享排查结果前移除序列号、设备唯一标识和本机个人路径。
