import AppKit
import UserNotifications

// Notification permission never gates the recovery shortcut.
final class Notices: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notices()
    private let center = UNUserNotificationCenter.current()
    func start() {
        center.delegate = self
        center.getNotificationSettings { settings in
            logLine("notifications authorization=\(settings.authorizationStatus.rawValue) alerts=\(settings.alertSetting.rawValue)")
            guard settings.authorizationStatus == .notDetermined else { return }
            self.center.requestAuthorization(options: [.alert]) { granted, error in
                logLine("notification permission granted=\(granted) error=\(String(describing:error))")
            }
        }
    }
    func post(_ title: String, _ message: String) {
        let content = UNMutableNotificationContent()
        content.title = "KVM 黑屏恢复工具 · " + title
        content.body = message
        let request = UNNotificationRequest(identifier:"display-recover.latest",content:content,trigger:nil)
        center.add(request) { error in
            logLine("notification \(title) \(error?.localizedDescription ?? "submitted")")
        }
    }
    func switched(to rate: Int) {
        post("已切换到 \(rate) Hz", "再按 Ctrl + Win + Shift + B 切回 \(rate == 60 ? 120 : 60) Hz（间隔 5 秒）。")
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }
}
