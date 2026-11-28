import AppKit
import ApplicationServices
import os

/// Remembers which app and window had the cursor when recording started, so the text
/// lands there even if another window is in front when recording stops.
@MainActor
enum PasteDestination {
    private static let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "PasteDestination")
    private static let maxAge: TimeInterval = 15 * 60
    private static let activationTimeout: TimeInterval = 1.0
    private static let settleDelay: TimeInterval = 0.15

    private static var application: NSRunningApplication?
    private static var window: AXUIElement?
    private static var rememberedAt: TimeInterval = 0

    /// Where to go back to after the paste.
    struct ReturnPoint {
        let application: NSRunningApplication?
        let window: AXUIElement?
    }

    /// Call when recording starts.
    static func remember(_ app: NSRunningApplication) {
        application = app
        window = focusedWindow(of: app.processIdentifier)
        rememberedAt = ProcessInfo.processInfo.systemUptime
    }

    /// Call just before pasting. Brings the remembered app and window to the front if they are not
    /// already there. The destination is used once, so later pastes (history, paste-last) are untouched.
    static func bringToFront() async -> ReturnPoint? {
        guard let target = application else { return nil }
        let targetWindow = window
        let age = ProcessInfo.processInfo.systemUptime - rememberedAt
        application = nil
        window = nil
        guard !target.isTerminated, age < maxAge else { return nil }

        let current = NSWorkspace.shared.frontmostApplication
        if current?.processIdentifier == target.processIdentifier {
            // Same app: only the window may have changed.
            guard let targetWindow, let currentWindow = focusedWindow(of: target.processIdentifier),
                !CFEqual(targetWindow, currentWindow)
            else { return nil }
            AXUIElementPerformAction(targetWindow, kAXRaiseAction as CFString)
            await wait(settleDelay)
            logger.notice("Paste destination: raised the recording window in \(target.bundleIdentifier ?? "unknown", privacy: .public)")
            return ReturnPoint(application: nil, window: currentWindow)
        }

        target.activate(options: [.activateIgnoringOtherApps])
        if let targetWindow { AXUIElementPerformAction(targetWindow, kAXRaiseAction as CFString) }
        var isFront = await waitUntilFrontmost(target, timeout: activationTimeout / 2)
        if !isFront {
            // A background app is not always allowed to activate another one; ask through Accessibility instead.
            let element = AXUIElementCreateApplication(target.processIdentifier)
            AXUIElementSetAttributeValue(element, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
            isFront = await waitUntilFrontmost(target, timeout: activationTimeout / 2)
        }
        guard isFront else {
            logger.error("Paste destination: could not bring \(target.bundleIdentifier ?? "unknown", privacy: .public) to the front; pasting where the cursor is now")
            return nil
        }
        await wait(settleDelay)
        logger.notice(
            "Paste destination: switched from \(current?.bundleIdentifier ?? "unknown", privacy: .public) to \(target.bundleIdentifier ?? "unknown", privacy: .public)"
        )
        return ReturnPoint(application: current, window: nil)
    }

    /// Call after pasting: go back to the app or window the user was looking at.
    static func goBack(to point: ReturnPoint?) async {
        guard let point else { return }
        await wait(settleDelay)  // let the destination handle the paste first
        if let window = point.window {
            AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        }
        if let app = point.application, !app.isTerminated {
            app.activate(options: [.activateIgnoringOtherApps])
            if !(await waitUntilFrontmost(app, timeout: activationTimeout / 2)) {
                let element = AXUIElementCreateApplication(app.processIdentifier)
                AXUIElementSetAttributeValue(element, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
            }
        }
    }

    private static func focusedWindow(of processID: pid_t) -> AXUIElement? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(processID)
        AXUIElementSetMessagingTimeout(app, 0.1)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &value) == .success,
            let value, CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        return (value as! AXUIElement)
    }

    private static func waitUntilFrontmost(_ app: NSRunningApplication, timeout: TimeInterval) async -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        while ProcessInfo.processInfo.systemUptime < deadline {
            if NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier { return true }
            await wait(0.03)
        }
        return NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier
    }

    private static func wait(_ seconds: TimeInterval) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }
}
