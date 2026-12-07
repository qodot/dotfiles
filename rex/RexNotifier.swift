import Cocoa
import UserNotifications

struct Payload: Decodable {
  let title: String
  let subtitle: String
  let body: String
  let session_id: String?
  let window_id: String?
  let rex_bin: String?
}

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
  private var didHandleNotificationClick = false

  func applicationDidFinishLaunching(_ notification: Notification) {
    let center = UNUserNotificationCenter.current()
    center.delegate = self

    let args = CommandLine.arguments
    if let idx = args.firstIndex(of: "--notify"), idx + 1 < args.count {
      let path = args[idx + 1]
      sendFromFile(path: path, center: center)
      return
    }

    DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
      if !self.didHandleNotificationClick {
        NSApp.terminate(nil)
      }
    }
  }

  private func sendFromFile(path: String, center: UNUserNotificationCenter) {
    defer { try? FileManager.default.removeItem(atPath: path) }

    guard let data = FileManager.default.contents(atPath: path),
          let payload = try? JSONDecoder().decode(Payload.self, from: data) else {
      fputs("RexNotifier: invalid payload\n", stderr)
      NSApp.terminate(nil)
      return
    }

    center.requestAuthorization(options: [.alert, .sound]) { granted, authErr in
      if let authErr = authErr {
        fputs("RexNotifier authErr: \(authErr)\n", stderr)
      }
      if !granted {
        fputs("RexNotifier granted=false\n", stderr)
        DispatchQueue.main.async { NSApp.terminate(nil) }
        return
      }

      let content = UNMutableNotificationContent()
      content.title = payload.title
      content.subtitle = payload.subtitle
      content.body = payload.body
      content.sound = .default

      var userInfo: [AnyHashable: Any] = [:]
      if let sid = payload.session_id { userInfo["session_id"] = sid }
      if let wid = payload.window_id { userInfo["window_id"] = wid }
      if let bin = payload.rex_bin { userInfo["rex_bin"] = bin }
      content.userInfo = userInfo

      let req = UNNotificationRequest(
        identifier: UUID().uuidString,
        content: content,
        trigger: nil
      )
      center.add(req) { addErr in
        if let addErr = addErr {
          fputs("RexNotifier addErr: \(addErr)\n", stderr)
        } else {
          fputs("RexNotifier delivered ok\n", stderr)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
          NSApp.terminate(nil)
        }
      }
    }
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .sound])
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    didHandleNotificationClick = true
    let info = response.notification.request.content.userInfo
    let sessionId = info["session_id"] as? String
    let windowId = info["window_id"] as? String
    let rexBin = (info["rex_bin"] as? String) ?? defaultRexBin()

    focusRexTab(rexBin: rexBin, sessionId: sessionId, windowId: windowId)
    completionHandler()
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
      NSApp.terminate(nil)
    }
  }

  private func defaultRexBin() -> String {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    return home + "/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex"
  }

  private func runProcess(_ launchPath: String, _ arguments: [String]) -> Data? {
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: launchPath)
    proc.arguments = arguments
    let pipe = Pipe()
    proc.standardOutput = pipe
    proc.standardError = Pipe()
    do {
      try proc.run()
      proc.waitUntilExit()
      return pipe.fileHandleForReading.readDataToEndOfFile()
    } catch {
      return nil
    }
  }

  private func focusRexTab(rexBin: String, sessionId: String?, windowId: String?) {
    _ = runProcess("/usr/bin/open", ["-a", "Rex"])

    guard let sid = sessionId, !sid.isEmpty,
          FileManager.default.isExecutableFile(atPath: rexBin) else {
      return
    }

    guard let listData = runProcess(rexBin, ["client", "ls", "--json"]),
          let root = try? JSONSerialization.jsonObject(with: listData) as? [String: Any],
          let clients = root["clients"] as? [[String: Any]] else {
      return
    }

    var macClientId: String? = nil
    for c in clients {
      if let info = c["info"] as? [String: Any],
         (info["kind"] as? String) == "app",
         (info["platform"] as? String) == "macos",
         let cid = c["client_id"] as? String {
        macClientId = cid
        break
      }
    }

    guard let clientId = macClientId else { return }

    var selectArgs: [String: Any] = ["session_id": sid]
    if let wid = windowId, !wid.isEmpty {
      selectArgs["window_id"] = wid
    }
    let performReq: [String: Any] = [
      "client_id": clientId,
      "action": "session.select",
      "args": selectArgs,
      "origin": "api",
    ]
    guard let reqData = try? JSONSerialization.data(withJSONObject: performReq),
          let reqStr = String(data: reqData, encoding: .utf8) else {
      return
    }

    _ = runProcess(rexBin, ["api", "call", "client.perform", reqStr])
  }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
