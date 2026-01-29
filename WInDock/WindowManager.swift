import Foundation
import Combine
import AppKit
import ApplicationServices

struct AppWindow: Hashable {
    let windowID: Int
    let ownerPID: pid_t
    let ownerName: String
    let title: String
    let layer: Int
    let isOnScreen: Bool
    let isMinimizedGuess: Bool
}

struct AppWindowGroup {
    let appPID: pid_t
    let appName: String
    let appIcon: NSImage
    let windows: [AppWindow]
}

final class WindowManager: ObservableObject {
    enum ScopeMode { case all, frontOnly }

    @Published private(set) var windows: [AppWindow] = []
    @Published private(set) var hasAccessibilityPermission: Bool = false

    // MARK: - Public

    func refresh() {
        checkAccessibility()
        windows = listAllWindowsNoThumbnails()
    }

    func groupedWindows(filter: String, scope: ScopeMode) -> [AppWindowGroup] {
        let f = filter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let frontPID: pid_t? = {
            guard scope == .frontOnly else { return nil }
            return NSWorkspace.shared.frontmostApplication?.processIdentifier
        }()

        let filtered = windows.filter { w in
            if let frontPID, w.ownerPID != frontPID { return false }
            if f.isEmpty { return true }
            return w.title.lowercased().contains(f) || w.ownerName.lowercased().contains(f)
        }

        let byPID = Dictionary(grouping: filtered, by: { $0.ownerPID })

        return byPID.keys.sorted().compactMap { pid in
            guard let app = NSRunningApplication(processIdentifier: pid) else { return nil }
            let name = app.localizedName ?? "Unknown"
            let icon = app.icon ?? NSImage(size: NSSize(width: 16, height: 16))

            let ws = (byPID[pid] ?? []).sorted {
                // Visible first, then titled, then not-minimized-guess, then title
                if $0.isOnScreen != $1.isOnScreen { return $0.isOnScreen && !$1.isOnScreen }
                if $0.title.isEmpty != $1.title.isEmpty { return !$0.title.isEmpty && $1.title.isEmpty }
                if $0.isMinimizedGuess != $1.isMinimizedGuess { return !$0.isMinimizedGuess && $1.isMinimizedGuess }
                return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }

            return AppWindowGroup(appPID: pid, appName: name, appIcon: icon, windows: ws)
        }
    }

    func activate(window: AppWindow) {
        guard let app = NSRunningApplication(processIdentifier: window.ownerPID) else { return }

        // macOS 14+: avoid deprecated activateIgnoringOtherApps
        _ = app.activate(options: [.activateAllWindows])

        // Raise specific window (best-effort).
        raiseAXWindow(pid: window.ownerPID, matchingTitle: window.title)
    }

    // MARK: - Window Listing (no thumbnails)

    private func listAllWindowsNoThumbnails() -> [AppWindow] {
        // optionAll gets on-screen and off-screen windows
        let options: CGWindowListOption = [.optionAll]
        guard let infoList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }

        var result: [AppWindow] = []
        result.reserveCapacity(infoList.count)

        for dict in infoList {
            guard
                let pid = dict[kCGWindowOwnerPID as String] as? Int,
                let windowID = dict[kCGWindowNumber as String] as? Int
            else { continue }

            let ownerName = (dict[kCGWindowOwnerName as String] as? String) ?? ""
            if ownerName == "Window Server" { continue }

            let title = (dict[kCGWindowName as String] as? String) ?? ""
            let layer = (dict[kCGWindowLayer as String] as? Int) ?? 0
            let isOnScreen = (dict[kCGWindowIsOnscreen as String] as? Bool) ?? false

            // Skip non-standard layers (menus, desktop, overlays)
            if layer != 0 { continue }

            // Reduce noise: off-screen + no title tends to be junk/system windows
            if !isOnScreen && title.isEmpty { continue }

            // Heuristic: off-screen + titled often means minimized/hidden/other Space
            let minimizedGuess = (!isOnScreen && !title.isEmpty)

            result.append(
                AppWindow(
                    windowID: windowID,
                    ownerPID: pid_t(pid),
                    ownerName: ownerName,
                    title: title,
                    layer: layer,
                    isOnScreen: isOnScreen,
                    isMinimizedGuess: minimizedGuess
                )
            )
        }

        return result
    }

    // MARK: - Accessibility (raise/unminimize)

    func checkAccessibility() {
        let opts = [kAXTrustedCheckOptionPrompt.takeRetainedValue() as String: true] as CFDictionary
        hasAccessibilityPermission = AXIsProcessTrustedWithOptions(opts)
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func raiseAXWindow(pid: pid_t, matchingTitle: String) {
        guard hasAccessibilityPermission else { return }

        let appEl = AXUIElementCreateApplication(pid)
        var value: AnyObject?
        let err = AXUIElementCopyAttributeValue(appEl, kAXWindowsAttribute as CFString, &value)
        guard err == .success, let axWindows = value as? [AXUIElement], !axWindows.isEmpty else { return }

        // Prefer exact title match, fallback to first window.
        let target = axWindows.first(where: { (axTitle($0) ?? "") == matchingTitle }) ?? axWindows.first!
        unminimizeIfNeeded(target)
        AXUIElementPerformAction(target, kAXRaiseAction as CFString)
    }

    private func unminimizeIfNeeded(_ win: AXUIElement) {
        var v: AnyObject?
        guard AXUIElementCopyAttributeValue(win, kAXMinimizedAttribute as CFString, &v) == .success else { return }
        guard let obj = v else { return }

        // AX returns a CFBoolean for kAXMinimizedAttribute.
        // Compare directly against kCFBooleanTrue.
        let isMinimized: Bool = {
            if CFGetTypeID(obj) == CFBooleanGetTypeID() {
                return (obj as CFTypeRef) === kCFBooleanTrue
            }
            // Rare fallback if bridged as Swift Bool
            if let b = obj as? Bool { return b }
            return false
        }()

        if isMinimized {
            AXUIElementSetAttributeValue(win, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
    }


    private func axTitle(_ el: AXUIElement) -> String? {
        var v: AnyObject?
        if AXUIElementCopyAttributeValue(el, kAXTitleAttribute as CFString, &v) == .success {
            return v as? String
        }
        return nil
    }
}

