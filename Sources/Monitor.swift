// Reads the active window: app, window title and, for browsers, the current tab.
import AppKit
import ApplicationServices

final class Monitor {
    /// Set when a permission is missing, so the menu can say so.
    private(set) var warning: String?

    func requestAccessibility() {
        let key = "AXTrustedCheckOptionPrompt" as CFString
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// nil when this app itself is in front: nothing to judge.
    func currentScreen() -> Screen? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        let id = app.bundleIdentifier ?? ""
        var screen = Screen(app: app.localizedName ?? id, bundleID: id, title: "", url: "")
        warning = AXIsProcessTrusted() ? nil : "Grant Accessibility to read window titles"
        screen.title = windowTitle(pid: app.processIdentifier)

        let script: String?
        switch id {
        case "com.apple.Safari", "com.apple.SafariTechnologyPreview":
            script = "tell application id \"\(id)\" to return {URL of current tab of front window, name of current tab of front window}"
        case "com.google.Chrome", "com.microsoft.edgemac", "com.brave.Browser":
            script = "tell application id \"\(id)\" to return {URL of active tab of front window, title of active tab of front window}"
        default:
            script = nil
        }
        if let script { readTab(script, appName: screen.app, into: &screen) }
        return screen
    }

    private func windowTitle(pid: pid_t) -> String {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 1)
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let window else { return "" }
        var title: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window as! AXUIElement, kAXTitleAttribute as CFString, &title) == .success
        else { return "" }
        return title as? String ?? ""
    }

    private func readTab(_ source: String, appName: String, into screen: inout Screen) {
        var error: NSDictionary?
        let result = NSAppleScript(source: "with timeout of 2 seconds\n\(source)\nend timeout")?
            .executeAndReturnError(&error)
        if let error {
            if (error[NSAppleScript.errorNumber] as? Int) == -1743 {
                warning = "Allow Automation of \(appName) to read tabs"
            }
            return
        }
        guard let result, result.numberOfItems == 2 else { return }
        screen.url = result.atIndex(1)?.stringValue ?? ""
        screen.title = result.atIndex(2)?.stringValue ?? screen.title
    }
}
