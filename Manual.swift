import AppKit
import Carbon

let path = NSHomeDirectory() + "/Library/Logs/DisplayRecover/events.log"
private let clock: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    f.timeZone = .current
    return f
}()
private let logQueue = DispatchQueue(label:"local.arloor.display-recover.log")
func logLine(_ text: String) {
    let date = Date()
    logQueue.async { appendLine(text, date) }
}
private func appendLine(_ text: String, _ date: Date) {
    var info = stat()
    if stat(path, &info) == 0 && info.st_size > 1024*1024 { rename(path, path + ".1") }
    guard let file = fopen(path, "a") else { return }
    fputs("\(clock.string(from: date)) \(text)\n", file)
    fclose(file)
}

extension ModeSpec {
    init(_ mode: CGDisplayMode) {
        self.init(id: mode.ioDisplayModeID, width: mode.width, height: mode.height,
                  pixelWidth: mode.pixelWidth, pixelHeight: mode.pixelHeight,
                  hz: mode.refreshRate, flags: mode.ioFlags, usable: mode.isUsableForDesktopGUI())
    }
}

enum DisplayError: Error {
    case offline, multiple, wrongModel, asleep, inactive, missingMode, enumerationFailed, changed
}
func target() throws -> CGDirectDisplayID {
    var ids = [CGDirectDisplayID](repeating: 0, count: 2)
    var n: UInt32 = 0
    guard CGGetOnlineDisplayList(2, &ids, &n) == .success, n > 0 else { throw DisplayError.offline }
    guard n == 1 else { throw DisplayError.multiple }
    let id = ids[0]
    guard CGDisplayVendorNumber(id) == 4268, CGDisplayModelNumber(id) == 17259 else { throw DisplayError.wrongModel }
    guard CGDisplayIsAsleep(id) == 0 else { throw DisplayError.asleep }
    guard CGDisplayIsActive(id) != 0 else { throw DisplayError.inactive }
    return id
}

struct Selection {
    let display: CGDirectDisplayID
    let original: ModeSpec
    let hz60: ModeSpec, hz120: ModeSpec
    let mode60: CGDisplayMode, mode120: CGDisplayMode
}
func scan(_ report: (String) -> Void) throws -> Selection {
    let id = try target()
    guard let current = CGDisplayCopyDisplayMode(id) else { throw DisplayError.missingMode }
    let original = ModeSpec(current)
    let options = [kCGDisplayShowDuplicateLowResolutionModes:true] as CFDictionary
    guard let modes = CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode] else { throw DisplayError.enumerationFailed }
    let specs = modes.map(ModeSpec.init)
    report("current=[\(original)] count=\(modes.count) supported=\(specs.filter { $0.fixedRate != nil }.map(\.id)) rule=unique-fixed-60-120")
    let peer = try selectPeer(current:original, modes:specs)
    guard let currentMode = modes.first(where: { $0.ioDisplayModeID == original.id }),
          let peerMode = modes.first(where: { $0.ioDisplayModeID == peer.id }) else { throw DisplayError.missingMode }
    let is60 = original.fixedRate == 60
    let s = Selection(display:id, original:original,
                      hz60:is60 ? original : peer, hz120:is60 ? peer : original,
                      mode60:is60 ? currentMode : peerMode, mode120:is60 ? peerMode : currentMode)
    report("recover 60=[\(s.hz60)] then 120=[\(s.hz120)] gapMs=\(Int(recoverGap * 1000))")
    return s
}

// Carbon and readback callbacks run on the main thread. Only recover() writes.
private var busy = false
private var lastPress = -100.0
private var serial = 0
let recoverGap: TimeInterval = 0.5
private func recover(_ key: UInt32) {
    let started = ProcessInfo.processInfo.systemUptime
    serial += 1
    let prefix = "request=\(serial)"
    func report(_ message: String) {
        logLine("\(prefix) \(message) elapsedMs=\(Int((ProcessInfo.processInfo.systemUptime-started)*1000))")
    }
    report(key == 1 ? "Ctrl+Cmd+Shift+B" : "Ctrl+Option+Shift+B")
    guard !busy, started - lastPress >= 5 else { report("skip busy/cooldown"); return }
    lastPress = started
    busy = true
    do {
        let s = try scan(report)
        guard try target() == s.display, let before = CGDisplayCopyDisplayMode(s.display),
              ModeSpec(before) == s.original else { throw DisplayError.changed }
        func submit(_ tag: String, _ mode: CGDisplayMode) -> Bool {
            let status = CGDisplaySetDisplayMode(s.display, mode, nil)
            report("submit_\(tag) result=\(status.rawValue)")
            return status == .success
        }
        guard submit("60", s.mode60) else {
            busy = false
            Notices.shared.post("切换失败", "系统未接受 60 Hz 模式，请检查显示器连接。")
            return
        }
        DispatchQueue.main.asyncAfter(deadline:.now() + recoverGap) {
            guard (try? target()) == s.display else {
                report("abort display_lost")
                busy = false
                Notices.shared.post("恢复中断", "显示器不再在线或未激活，请检查连接后重试。")
                return
            }
            let mid = CGDisplayCopyDisplayMode(s.display).map(ModeSpec.init)
            report("before_120=[\(mid.map { "\($0)" } ?? "nil")]")
            guard submit("120", s.mode120) else {
                busy = false
                Notices.shared.post("切换失败", "系统未接受 120 Hz 模式，请检查显示器连接。")
                return
            }
            func verify(final: Bool) {
                let actual = (try? target()) == s.display ? CGDisplayCopyDisplayMode(s.display).map(ModeSpec.init) : nil
                if actual == s.hz120, let rate = actual?.fixedRate {
                    Notices.shared.recovered()
                    report("mode_verified \(s.hz120) rate=\(rate)")
                    busy = false
                } else if !final {
                    DispatchQueue.main.asyncAfter(deadline:.now() + 1.5) { verify(final:true) }
                } else {
                    if let m = actual {
                        report("\(m == s.hz60 ? "stuck_at_60" : "unexpected_mode") \(m)")
                    } else { report("display_lost") }
                    Notices.shared.post("未确认刷新率", "请在系统设置的显示器页面检查当前刷新率。")
                    busy = false
                }
            }
            DispatchQueue.main.asyncAfter(deadline:.now() + 0.5) { verify(final:false) }
        }
    } catch {
        report("skip \(error)"); busy = false
        Notices.shared.post("未切换", "请确认仅连接 U2725QE，并选择 1920×1080 HiDPI、固定 60 或 120 Hz。")
    }
}

private let signature: OSType = 0x44524356
private var held: UInt32?
private func handle(_ event: EventRef?) -> OSStatus {
    var key = EventHotKeyID()
    guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
          key.signature == signature, key.id == 1 || key.id == 2 else { return OSStatus(eventNotHandledErr) }
    if GetEventKind(event) == UInt32(kEventHotKeyReleased) {
        if held == key.id { held = nil }
    } else if held != key.id {
        held = key.id
        // A KVM disconnect can swallow the release. Check only while latched.
        func releaseCheck() {
            guard held == key.id else { return }
            let flags = CGEventSource.flagsState(.combinedSessionState)
            if !flags.contains([.maskControl,.maskShift]) { held = nil; return }
            DispatchQueue.main.asyncAfter(deadline:.now()+0.5) { releaseCheck() }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.5) { releaseCheck() }
        recover(key.id)
    }
    return noErr
}

@main struct DisplayRecover {
    static func main() {
        if CommandLine.arguments.count > 1 {
            guard Array(CommandLine.arguments.dropFirst()) == ["--dry-run"] else { exit(64) }
            do { _ = try scan { print($0) } } catch { print("skip \(error)"); exit(2) }
            return
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Notices.shared.start()
        var specs = [kEventHotKeyPressed,kEventHotKeyReleased].map {
            EventTypeSpec(eventClass:OSType(kEventClassKeyboard), eventKind:UInt32($0))
        }
        let handler = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in handle(event) }, 2, &specs, nil, nil)
        guard handler == noErr else { logLine("handler failed: \(handler)"); exit(1) }
        var refs = [EventHotKeyRef?](repeating:nil,count:2)
        var registered = 0
        for (i, modifier) in [cmdKey,optionKey].enumerated() {
            let result = RegisterEventHotKey(UInt32(kVK_ANSI_B), UInt32(controlKey | shiftKey | modifier), EventHotKeyID(signature:signature,id:UInt32(i+1)), GetApplicationEventTarget(), 0, &refs[i])
            logLine("register Ctrl+\(i == 0 ? "Cmd" : "Option")+Shift+B result=\(result)")
            if result == noErr { registered += 1 }
        }
        guard registered > 0 else { logQueue.sync {}; exit(1) }
        logLine("ready pid=\(getpid()) manual recover fixed 60→120 Hz gap=\(Int(recoverGap * 1000))ms")
        withExtendedLifetime(refs) { app.run() }
    }
}
