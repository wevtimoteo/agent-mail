import AppKit
import UserNotifications

// Keep account information local. Only the opaque thread key enters a notification.
final class Delegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    let center = UNUserNotificationCenter.current()

    func applicationDidFinishLaunching(_ notification: Notification) {
        center.delegate = self
        DispatchQueue.global().async {
            while let key = readLine() {
                let done = DispatchSemaphore(value: 0)
                self.center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
                    guard granted else {
                        print("denied")
                        done.signal()
                        return
                    }
                    let content = UNMutableNotificationContent()
                    content.title = "Agent Mail"
                    content.body = "A decision needs your attention."
                    content.sound = .default
                    let request = UNNotificationRequest(identifier: key, content: content, trigger: nil)
                    self.center.add(request) { error in
                        print(error == nil ? "ok" : "error")
                        done.signal()
                    }
                }
                done.wait()
                fflush(stdout)
            }
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completion: @escaping (UNNotificationPresentationOptions) -> Void) {
        completion([.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completion: @escaping () -> Void) {
        defer { completion() }
        let key = response.notification.request.identifier
        let args = CommandLine.arguments
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              args.count == 4, key.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil else { return }
        let script = [args[1], "inbox", "--source", args[2], "--account", args[3], "--open", key]
            .map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }
            .joined(separator: " ")
        do {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false,
                                                   attributes: [.posixPermissions: 0o700])
            let file = dir.appendingPathComponent("Agent Mail.command")
            let contents = "#!/bin/zsh -l\n/bin/unlink \"$0\"\nexec " + script + "\n"
            try contents.write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
            DispatchQueue.main.async { NSWorkspace.shared.open(file) }
        } catch {
            NSLog("Unable to open Agent Mail")
        }
    }
}

let delegate = Delegate()
let app = NSApplication.shared
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
