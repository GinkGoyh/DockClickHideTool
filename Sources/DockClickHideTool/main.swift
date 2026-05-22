import AppKit
@preconcurrency import ApplicationServices
import IOKit.pwr_mgt

private struct CandidateClick {
    let location: NSPoint
    let appPID: pid_t
    let appBundleID: String
    let appName: String
    let timestamp: TimeInterval
}

private struct DockItemInfo {
    let title: String
    let subrole: String?
}

private enum AXInspector {
    static func hasAccessibilityPermission(prompt: Bool) -> Bool {
        if prompt {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            return AXIsProcessTrustedWithOptions(options)
        }
        return AXIsProcessTrusted()
    }

    static func dockItem(at point: NSPoint) -> DockItemInfo? {
        var hitElement: AXUIElement?
        let systemWide = AXUIElementCreateSystemWide()
        let axPoint = convertToAXCoordinates(point)
        let result = AXUIElementCopyElementAtPosition(
            systemWide,
            Float(axPoint.x),
            Float(axPoint.y),
            &hitElement
        )

        guard result == .success, let element = hitElement else {
            return nil
        }

        guard let dockItem = ancestorDockItem(startingAt: element) else {
            return nil
        }

        guard let title = stringAttribute(of: dockItem, name: kAXTitleAttribute as String)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !title.isEmpty else {
            return nil
        }

        return DockItemInfo(
            title: title,
            subrole: stringAttribute(of: dockItem, name: kAXSubroleAttribute as String)
        )
    }

    static func hasFocusedWindow(for app: NSRunningApplication) -> Bool {
        let appElement = AXUIElementCreateApplication(app.processIdentifier)

        guard let focusedWindow: AXUIElement = attribute(
            of: appElement,
            name: kAXFocusedWindowAttribute as String
        ) else {
            return false
        }

        if let role = stringAttribute(of: focusedWindow, name: kAXRoleAttribute as String),
           role != (kAXWindowRole as String) {
            return false
        }

        if boolAttribute(of: focusedWindow, name: kAXMinimizedAttribute as String) == true {
            return false
        }

        return true
    }

    static func minimizeVisibleWindows(for app: NSRunningApplication) -> Bool {
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        guard let windows: [AXUIElement] = attribute(of: appElement, name: kAXWindowsAttribute as String) else {
            return false
        }

        var minimizedAnyWindow = false

        for window in windows {
            guard stringAttribute(of: window, name: kAXRoleAttribute as String) == (kAXWindowRole as String) else {
                continue
            }

            if boolAttribute(of: window, name: kAXMinimizedAttribute as String) == true {
                continue
            }

            if !isAttributeSettable(on: window, name: kAXMinimizedAttribute as String) {
                continue
            }

            let result = AXUIElementSetAttributeValue(
                window,
                kAXMinimizedAttribute as CFString,
                kCFBooleanTrue
            )

            if result == .success {
                minimizedAnyWindow = true
            }
        }

        return minimizedAnyWindow
    }

    private static func ancestorDockItem(startingAt element: AXUIElement) -> AXUIElement? {
        var current: AXUIElement? = element
        var depth = 0

        while let node = current, depth < 8 {
            if stringAttribute(of: node, name: kAXRoleAttribute as String) == (kAXDockItemRole as String) {
                return node
            }

            current = attribute(of: node, name: kAXParentAttribute as String)
            depth += 1
        }

        return nil
    }

    private static func convertToAXCoordinates(_ point: NSPoint) -> CGPoint {
        let topEdge = NSScreen.screens.map { $0.frame.maxY }.max() ?? 0
        return CGPoint(x: point.x, y: topEdge - point.y)
    }

    private static func attribute<T>(of element: AXUIElement, name: String) -> T? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, name as CFString, &value)
        guard result == .success else {
            return nil
        }
        return value as? T
    }

    private static func stringAttribute(of element: AXUIElement, name: String) -> String? {
        attribute(of: element, name: name)
    }

    private static func isAttributeSettable(on element: AXUIElement, name: String) -> Bool {
        var settable = DarwinBoolean(false)
        let result = AXUIElementIsAttributeSettable(element, name as CFString, &settable)
        return result == .success && settable.boolValue
    }

    private static func boolAttribute(of element: AXUIElement, name: String) -> Bool? {
        guard let value: CFTypeRef = attribute(of: element, name: name) else {
            return nil
        }

        if let number = value as? NSNumber {
            return number.boolValue
        }

        return nil
    }
}

private final class DockClickMonitor {
    private var leftMouseDownMonitor: Any?
    private var leftMouseUpMonitor: Any?
    private var candidate: CandidateClick?
    private(set) var isEnabled = true

    func start() {
        stop()

        leftMouseDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
            self?.captureCandidate(from: event)
        }

        leftMouseUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] event in
            self?.handleMouseUp(event)
        }
    }

    func stop() {
        if let leftMouseDownMonitor {
            NSEvent.removeMonitor(leftMouseDownMonitor)
            self.leftMouseDownMonitor = nil
        }

        if let leftMouseUpMonitor {
            NSEvent.removeMonitor(leftMouseUpMonitor)
            self.leftMouseUpMonitor = nil
        }

        candidate = nil
    }

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
    }

    private func captureCandidate(from event: NSEvent) {
        candidate = nil

        guard isEnabled else {
            return
        }

        guard AXInspector.hasAccessibilityPermission(prompt: false) else {
            return
        }

        guard event.clickCount == 1 else {
            return
        }

        let disallowedModifiers: NSEvent.ModifierFlags = [.command, .control, .option, .shift, .function]
        guard event.modifierFlags.intersection(disallowedModifiers).isEmpty else {
            return
        }

        guard let frontmostApp = NSWorkspace.shared.frontmostApplication,
              let bundleID = frontmostApp.bundleIdentifier,
              let appName = frontmostApp.localizedName,
              frontmostApp.activationPolicy == .regular else {
            return
        }

        guard AXInspector.hasFocusedWindow(for: frontmostApp) else {
            return
        }

        guard let dockItem = AXInspector.dockItem(at: event.locationInWindow),
              matchesFrontmostApp(dockItem: dockItem, appName: appName) else {
            return
        }

        candidate = CandidateClick(
            location: event.locationInWindow,
            appPID: frontmostApp.processIdentifier,
            appBundleID: bundleID,
            appName: appName,
            timestamp: event.timestamp
        )
    }

    private func handleMouseUp(_ event: NSEvent) {
        guard let candidate else {
            return
        }

        self.candidate = nil

        let maxDistance: CGFloat = 6
        let movedDistance = hypot(
            event.locationInWindow.x - candidate.location.x,
            event.locationInWindow.y - candidate.location.y
        )

        guard movedDistance <= maxDistance else {
            return
        }

        guard abs(event.timestamp - candidate.timestamp) < 1 else {
            return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            self?.hideAppIfStillEligible(candidate)
        }
    }

    private func hideAppIfStillEligible(_ candidate: CandidateClick) {
        guard isEnabled else {
            return
        }

        guard let currentFrontmost = NSWorkspace.shared.frontmostApplication,
              currentFrontmost.processIdentifier == candidate.appPID,
              currentFrontmost.bundleIdentifier == candidate.appBundleID else {
            return
        }

        guard AXInspector.hasFocusedWindow(for: currentFrontmost) else {
            return
        }

        _ = AXInspector.minimizeVisibleWindows(for: currentFrontmost)
    }

    private func matchesFrontmostApp(dockItem: DockItemInfo, appName: String) -> Bool {
        let normalizedItemTitle = normalize(dockItem.title)
        let normalizedAppName = normalize(appName)

        guard normalizedItemTitle == normalizedAppName else {
            return false
        }

        let disallowedSubroles = [
            kAXURLDockItemSubrole as String,
            kAXDocumentDockItemSubrole as String
        ]

        if let subrole = dockItem.subrole, disallowedSubroles.contains(subrole) {
            return false
        }

        return true
    }

    private func normalize(_ text: String) -> String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let monitor = DockClickMonitor()
    private var statusItem: NSStatusItem?
    private var statusLabelItem: NSMenuItem?
    private var toggleItem: NSMenuItem?
    private var preventSleepItem: NSMenuItem?
    private var launchAtLoginItem: NSMenuItem?
    private var controlWindow: NSWindow?
    private var windowStatusLabel: NSTextField?
    private var windowHintLabel: NSTextField?
    private var windowPathLabel: NSTextField?
    private var preventSleepAssertionID = IOPMAssertionID(0)
    private let preventSleepDefaultsKey = "preventDisplaySleepEnabled"

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.setupStatusItem()
            self.setupControlWindowIfNeeded()
            _ = AXInspector.hasAccessibilityPermission(prompt: false)
            self.monitor.start()
            self.restorePreventSleepPreference()
            self.refreshUI()
            self.showControlWindow()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        disablePreventSleep()
        monitor.stop()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        refreshUI()
    }

    func menuWillOpen(_ menu: NSMenu) {
        refreshUI()
    }

    @objc
    private func toggleEnabled() {
        monitor.setEnabled(!monitor.isEnabled)
        refreshUI()
    }

    @objc
    private func togglePreventSleep() {
        let shouldEnable = preventSleepAssertionID == 0

        do {
            if shouldEnable {
                try enablePreventSleep()
            } else {
                disablePreventSleep()
            }

            UserDefaults.standard.set(shouldEnable, forKey: preventSleepDefaultsKey)
            refreshUI()
        } catch {
            showErrorAlert(
                title: shouldEnable ? "无法开启不息屏" : "无法关闭不息屏",
                message: error.localizedDescription
            )
        }
    }

    @objc
    private func toggleLaunchAtLogin() {
        let shouldEnable = !isLaunchAtLoginEnabled()

        do {
            try setLaunchAtLoginEnabled(shouldEnable)
            refreshUI()
        } catch {
            showErrorAlert(
                title: shouldEnable ? "无法开启开机自启动" : "无法关闭开机自启动",
                message: error.localizedDescription
            )
        }
    }

    @objc
    private func openAccessibilitySettings() {
        _ = AXInspector.hasAccessibilityPermission(prompt: true)
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }

        NSWorkspace.shared.open(url)
    }

    @objc
    private func showControlWindowFromMenu() {
        showControlWindow()
    }

    @objc
    private func quit() {
        NSApp.terminate(nil)
    }

    private func restorePreventSleepPreference() {
        guard UserDefaults.standard.bool(forKey: preventSleepDefaultsKey) else {
            return
        }

        do {
            try enablePreventSleep()
        } catch {
            UserDefaults.standard.set(false, forKey: preventSleepDefaultsKey)
        }
    }

    private func enablePreventSleep() throws {
        guard preventSleepAssertionID == 0 else {
            return
        }

        var assertionID = IOPMAssertionID(0)
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "DockClickHideTool 不息屏" as CFString,
            &assertionID
        )

        guard result == kIOReturnSuccess else {
            throw NSError(
                domain: "DockClickHideTool",
                code: Int(result),
                userInfo: [NSLocalizedDescriptionKey: "创建不息屏断言失败，错误码：\(result)。"]
            )
        }

        preventSleepAssertionID = assertionID
    }

    private func disablePreventSleep() {
        guard preventSleepAssertionID != 0 else {
            return
        }

        IOPMAssertionRelease(preventSleepAssertionID)
        preventSleepAssertionID = 0
    }

    private func launchAgentPlistURL() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/local.mactools.DockClickHideTool.fresh.plist")
    }

    private func isLaunchAtLoginEnabled() -> Bool {
        FileManager.default.fileExists(atPath: launchAgentPlistURL().path)
    }

    private func setLaunchAtLoginEnabled(_ enabled: Bool) throws {
        let plistURL = launchAgentPlistURL()
        let fileManager = FileManager.default

        if enabled {
            guard let executablePath = Bundle.main.executableURL?.path else {
                throw NSError(
                    domain: "DockClickHideTool",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "未找到应用可执行文件路径。"]
                )
            }

            try fileManager.createDirectory(
                at: plistURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )

            let plist: [String: Any] = [
                "Label": "local.mactools.DockClickHideTool.fresh",
                "ProgramArguments": [executablePath],
                "RunAtLoad": true,
                "ProcessType": "Interactive"
            ]

            let data = try PropertyListSerialization.data(
                fromPropertyList: plist,
                format: .xml,
                options: 0
            )
            try data.write(to: plistURL, options: .atomic)
        } else if fileManager.fileExists(atPath: plistURL.path) {
            try fileManager.removeItem(at: plistURL)
        }
    }

    private func showErrorAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "好")
        alert.runModal()
    }

    private func makeStatusBarImage() -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold, scale: .medium)
        let symbolNames = [
            "rectangle.stack.badge.minus",
            "rectangle.stack",
            "rectangle.on.rectangle"
        ]

        for symbolName in symbolNames {
            if let image = NSImage(
                systemSymbolName: symbolName,
                accessibilityDescription: "Dock 单击收起工具"
            )?.withSymbolConfiguration(configuration) {
                image.isTemplate = true
                image.size = NSSize(width: 17, height: 17)
                return image
            }
        }

        return nil
    }

    private func configureStatusButton(_ button: NSStatusBarButton) {
        button.toolTip = "Dock 单击收起工具"
        button.title = ""
        button.imageScaling = .scaleProportionallyDown

        if let image = makeStatusBarImage() {
            button.image = image
            button.imagePosition = .imageOnly
        } else {
            button.image = nil
            button.imagePosition = .noImage
            button.title = "◫"
            button.font = .systemFont(ofSize: 16, weight: .semibold)
        }
    }

    private func setupStatusItem() {
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.isVisible = true
        self.statusItem = statusItem

        if let button = statusItem.button {
            configureStatusButton(button)
        }

        let menu = NSMenu()
        menu.delegate = self

        let statusLabelItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        statusLabelItem.isEnabled = false
        self.statusLabelItem = statusLabelItem
        menu.addItem(statusLabelItem)
        menu.addItem(.separator())

        let toggleItem = NSMenuItem(
            title: "",
            action: #selector(toggleEnabled),
            keyEquivalent: ""
        )
        toggleItem.target = self
        self.toggleItem = toggleItem
        menu.addItem(toggleItem)

        let preventSleepItem = NSMenuItem(
            title: "",
            action: #selector(togglePreventSleep),
            keyEquivalent: ""
        )
        preventSleepItem.target = self
        self.preventSleepItem = preventSleepItem
        menu.addItem(preventSleepItem)

        let launchAtLoginItem = NSMenuItem(
            title: "",
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        launchAtLoginItem.target = self
        self.launchAtLoginItem = launchAtLoginItem
        menu.addItem(launchAtLoginItem)

        let showWindowItem = NSMenuItem(
            title: "显示控制窗口",
            action: #selector(showControlWindowFromMenu),
            keyEquivalent: ""
        )
        showWindowItem.target = self
        menu.addItem(showWindowItem)

        let permissionItem = NSMenuItem(
            title: "打开“辅助功能”设置",
            action: #selector(openAccessibilitySettings),
            keyEquivalent: ""
        )
        permissionItem.target = self
        menu.addItem(permissionItem)

        let quitItem = NSMenuItem(title: "退出", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self, weak statusItem] in
            guard let self, let statusItem else {
                return
            }

            statusItem.isVisible = true
            statusItem.length = NSStatusItem.squareLength
            if let button = statusItem.button {
                self.configureStatusButton(button)
            }
        }
    }

    private func setupControlWindowIfNeeded() {
        guard controlWindow == nil else {
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 280),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Dock 单击收起工具"
        window.center()
        window.isReleasedWhenClosed = false

        let contentView = NSView(frame: window.contentView!.bounds)
        contentView.autoresizingMask = [.width, .height]
        window.contentView = contentView

        let titleLabel = NSTextField(labelWithString: "工具已启动")
        titleLabel.font = .boldSystemFont(ofSize: 22)
        titleLabel.frame = NSRect(x: 24, y: 224, width: 440, height: 28)
        contentView.addSubview(titleLabel)

        let statusLabel = NSTextField(labelWithString: "")
        statusLabel.font = .systemFont(ofSize: 14)
        statusLabel.frame = NSRect(x: 24, y: 188, width: 460, height: 22)
        contentView.addSubview(statusLabel)
        self.windowStatusLabel = statusLabel

        let hintLabel = NSTextField(wrappingLabelWithString: "")
        hintLabel.font = .systemFont(ofSize: 13)
        hintLabel.frame = NSRect(x: 24, y: 116, width: 470, height: 54)
        contentView.addSubview(hintLabel)
        self.windowHintLabel = hintLabel

        let pathLabel = NSTextField(wrappingLabelWithString: "")
        pathLabel.font = .systemFont(ofSize: 12)
        pathLabel.frame = NSRect(x: 24, y: 60, width: 470, height: 42)
        contentView.addSubview(pathLabel)
        self.windowPathLabel = pathLabel

        let permissionButton = NSButton(title: "辅助功能", target: self, action: #selector(openAccessibilitySettings))
        permissionButton.frame = NSRect(x: 24, y: 18, width: 92, height: 32)
        contentView.addSubview(permissionButton)

        let preventSleepButton = NSButton(title: "不息屏", target: self, action: #selector(togglePreventSleep))
        preventSleepButton.frame = NSRect(x: 126, y: 18, width: 82, height: 32)
        preventSleepButton.identifier = NSUserInterfaceItemIdentifier("preventSleepButton")
        contentView.addSubview(preventSleepButton)

        let launchAtLoginButton = NSButton(title: "开机自启动", target: self, action: #selector(toggleLaunchAtLogin))
        launchAtLoginButton.frame = NSRect(x: 218, y: 18, width: 106, height: 32)
        launchAtLoginButton.identifier = NSUserInterfaceItemIdentifier("launchAtLoginButton")
        contentView.addSubview(launchAtLoginButton)

        let toggleButton = NSButton(title: "暂停收起", target: self, action: #selector(toggleEnabled))
        toggleButton.frame = NSRect(x: 334, y: 18, width: 82, height: 32)
        toggleButton.identifier = NSUserInterfaceItemIdentifier("toggleButton")
        contentView.addSubview(toggleButton)

        let quitButton = NSButton(title: "退出", target: self, action: #selector(quit))
        quitButton.frame = NSRect(x: 426, y: 18, width: 68, height: 32)
        contentView.addSubview(quitButton)

        self.controlWindow = window
    }

    private func showControlWindow() {
        setupControlWindowIfNeeded()
        refreshUI()
        controlWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func refreshUI() {
        let hasPermission = AXInspector.hasAccessibilityPermission(prompt: false)
        let enabledText = monitor.isEnabled ? "已启用" : "已暂停"
        let bundlePath = Bundle.main.bundleURL.path
        let isStableInstallPath = bundlePath.hasPrefix(NSHomeDirectory() + "/Applications/") || bundlePath.hasPrefix("/Applications/")
        let launchAtLoginEnabled = isLaunchAtLoginEnabled()

        if hasPermission {
            statusLabelItem?.title = "状态：\(enabledText)"
        } else {
            statusLabelItem?.title = "状态：需要“辅助功能”权限"
        }

        toggleItem?.title = monitor.isEnabled ? "暂停收起" : "恢复收起"
        toggleItem?.isEnabled = hasPermission
        preventSleepItem?.title = preventSleepAssertionID == 0 ? "开启不息屏" : "关闭不息屏"
        launchAtLoginItem?.title = launchAtLoginEnabled ? "关闭开机自启动" : "开启开机自启动"

        windowStatusLabel?.stringValue = hasPermission ? "当前状态：\(enabledText)" : "当前状态：缺少“辅助功能”权限"
        windowHintLabel?.stringValue = hasPermission
            ? "当某个应用已经在前台显示时，单击它自己的 Dock 图标会最小化该应用窗口。不息屏会阻止显示器因空闲而关闭。"
            : (isStableInstallPath
                ? "请先授予“辅助功能”权限，否则无法识别 Dock 点击和最小化窗口。授权后返回本工具窗口会刷新；如果仍未生效，请完全退出工具再重新打开一次。"
                : "当前运行的不是 Applications 里的固定安装版，权限很可能绑定不到当前副本。请改为运行安装到 Applications 的版本。")
        windowPathLabel?.stringValue = "当前运行路径：\(bundlePath)"

        if let contentView = controlWindow?.contentView,
           let toggleButton = contentView.subviews.compactMap({ $0 as? NSButton }).first(where: {
               $0.identifier == NSUserInterfaceItemIdentifier("toggleButton")
           }) {
            toggleButton.title = monitor.isEnabled ? "暂停收起" : "恢复收起"
            toggleButton.isEnabled = hasPermission
        }

        if let contentView = controlWindow?.contentView,
           let preventSleepButton = contentView.subviews.compactMap({ $0 as? NSButton }).first(where: {
               $0.identifier == NSUserInterfaceItemIdentifier("preventSleepButton")
           }) {
            preventSleepButton.title = preventSleepAssertionID == 0 ? "不息屏" : "关闭息屏"
        }

        if let contentView = controlWindow?.contentView,
           let launchAtLoginButton = contentView.subviews.compactMap({ $0 as? NSButton }).first(where: {
               $0.identifier == NSUserInterfaceItemIdentifier("launchAtLoginButton")
           }) {
            launchAtLoginButton.title = launchAtLoginEnabled ? "关闭自启动" : "开机自启动"
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
