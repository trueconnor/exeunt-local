import AppKit
import ApplicationServices

/// Only explicit close gestures can request a quit. Original AX window objects
/// must be destroyed: an empty AXWindows list alone can also mean minimization.
final class Watcher {
    static let shared = Watcher()
    private var monitor: Any?
    private var mouseBefore: Snapshot?
    private var keyboardBefore: Snapshot?
    private var pending: [pid_t: UUID] = [:]
    private var observations: [pid_t: Observation] = [:]
    private var workspaceTokens: [NSObjectProtocol] = []

    private final class Observation {
        let pid: pid_t
        weak var owner: Watcher?
        var observer: AXObserver?
        var windows: [AXUIElement] = []
        var destroyed: [AXUIElement] = []
        init(pid: pid_t, owner: Watcher) { self.pid = pid; self.owner = owner }
    }

    private struct Snapshot {
        let pid: pid_t
        let windows: [AXUIElement]
        let intent: CloseIntent
        var confirmedDestroyed: [AXUIElement] = []
    }

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp, .flagsChanged, .keyDown]) {
            [weak self] event in self?.handle(event)
        }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didActivateApplicationNotification] {
            workspaceTokens.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let self, let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                self.observe(app)
                self.keyboardBefore = self.snapshot(app.processIdentifier, intent: .closeShortcut)
            })
        }
        workspaceTokens.append(center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification,
                                                  object: nil, queue: .main) { [weak self] note in
            guard let self, let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            if let observation = self.observations.removeValue(forKey: app.processIdentifier), let observer = observation.observer {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            }
            self.pending[app.processIdentifier] = nil
        })
        NSWorkspace.shared.runningApplications.forEach(observe)
        keyboardBefore = snapshot(frontmostPID(), intent: .closeShortcut)
    }

    private func observe(_ app: NSRunningApplication) {
        guard app.activationPolicy == .regular, let id = app.bundleIdentifier,
              !QuitPolicy.neverQuit.contains(id) else { return }
        let pid = app.processIdentifier
        if let existing = observations[pid] { refresh(existing); return }
        let observation = Observation(pid: pid, owner: self)
        var observer: AXObserver?
        let result = AXObserverCreate(pid, { _, element, notification, context in
            guard let context else { return }
            let observation = Unmanaged<Observation>.fromOpaque(context).takeUnretainedValue()
            observation.owner?.received(notification as String, element: element, observation: observation)
        }, &observer)
        guard result == .success, let observer else { return }
        observation.observer = observer
        observations[pid] = observation
        let context = Unmanaged.passUnretained(observation).toOpaque()
        let application = AXUIElementCreateApplication(pid)
        // App-level destruction notifications work on macOS versions where
        // subscriptions placed only on individual windows are not delivered.
        for name in [kAXWindowCreatedNotification, kAXUIElementDestroyedNotification, kAXFocusedWindowChangedNotification] {
            AXObserverAddNotification(observer, application, name as CFString, context)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        refresh(observation)
    }

    private func refresh(_ observation: Observation) {
        guard let observer = observation.observer, let windows = Self.standardWindows(observation.pid) else { return }
        let context = Unmanaged.passUnretained(observation).toOpaque()
        for window in windows where !observation.windows.contains(where: { CFEqual($0, window) }) {
            observation.windows.append(window)
            for name in [kAXUIElementDestroyedNotification, kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification] {
                AXObserverAddNotification(observer, window, name as CFString, context)
            }
        }
    }

    private func received(_ notification: String, element: AXUIElement, observation: Observation) {
        if notification == kAXWindowMiniaturizedNotification {
            pending[observation.pid] = nil
            return
        }
        if notification == kAXUIElementDestroyedNotification {
            let matches = observation.windows.filter { CFEqual($0, element) }
            observation.destroyed.append(contentsOf: matches)
            // Ignore destroyed controls/tabs that were never standard windows.
            if !matches.isEmpty || observation.windows.contains(where: { Self.lifetime($0) == .destroyed }) {
                checkSoon(Snapshot(pid: observation.pid, windows: observation.windows, intent: .windowDestroyed,
                                   confirmedDestroyed: observation.destroyed))
            }
        }
        refresh(observation)
    }

    private func handle(_ event: NSEvent) {
        let command = event.modifierFlags.contains(.command)
        switch event.type {
        case .leftMouseDown:
            mouseBefore = nil
            guard let element = elementUnderMouse(), let pid = Self.pid(of: element) else { return }
            let intent = Self.mouseIntent(element)
            if intent == .minimize { pending[pid] = nil; keyboardBefore = nil }
            if intent.requestsClose { mouseBefore = snapshot(pid, intent: intent) }
        case .leftMouseUp:
            if let before = mouseBefore { checkSoon(before) }
            mouseBefore = nil
        case .flagsChanged:
            keyboardBefore = command ? snapshot(frontmostPID(), intent: .closeShortcut) : nil
        case .keyDown where command:
            let key = event.charactersIgnoringModifiers?.lowercased()
            if key == "m" {
                if let pid = frontmostPID() { pending[pid] = nil }
                keyboardBefore = nil
            } else if key == "w", let before = keyboardBefore, before.pid == frontmostPID() {
                checkSoon(before)
            }
        default: break
        }
    }

    private func snapshot(_ pid: pid_t?, intent: CloseIntent) -> Snapshot? {
        guard let pid, let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular,
              Settings.shared.enabled, let windows = Self.standardWindows(pid), !windows.isEmpty else { return nil }
        return Snapshot(pid: pid, windows: windows, intent: intent)
    }

    private func checkSoon(_ before: Snapshot) {
        let token = UUID()
        pending[before.pid] = token
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, self.pending[before.pid] == token else { return }
            self.pending[before.pid] = nil
            guard Settings.shared.enabled,
                  let app = NSRunningApplication(processIdentifier: before.pid), !app.isTerminated else { return }
            let after = Self.standardWindowCount(before.pid)
            let states = before.windows.map { window -> WindowLifetime in
                let state = Self.lifetime(window)
                if state == .minimized { return state }
                return before.confirmedDestroyed.contains(where: { CFEqual($0, window) }) ? .destroyed : state
            }
            let evidence = CloseEvidence(intent: before.intent,
                                         originalWindows: states,
                                         remainingWindowCount: after)
            NSLog("Exeunt close-check pid=%d intent=%@ remaining=%@ states=%@ confirmed=%d", before.pid,
                  String(describing: before.intent), String(describing: after), String(describing: states),
                  evidence.confirmsLastWindowClosed ? 1 : 0)
            // Cmd can remain held while closing successive windows.
            if self.keyboardBefore?.pid == before.pid {
                self.keyboardBefore = self.snapshot(before.pid, intent: .closeShortcut)
            }
            guard evidence.confirmsLastWindowClosed,
                  Settings.shared.policy.shouldQuit(bundleID: app.bundleIdentifier,
                                                    windowsBefore: before.windows.count, windowsAfter: after) else { return }
            Self.quit(app)
            if !Settings.shared.hasQuitAnApp { Settings.shared.hasQuitAnApp = true }
        }
    }

    private func frontmostPID() -> pid_t? { NSWorkspace.shared.frontmostApplication?.processIdentifier }

    private func elementUnderMouse() -> AXUIElement? {
        guard let screen = NSScreen.screens.first else { return nil }
        let point = NSEvent.mouseLocation
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x),
                                               Float(screen.frame.maxY - point.y), &element) == .success else { return nil }
        return element
    }

    private static func pid(of element: AXUIElement) -> pid_t? {
        var pid: pid_t = 0
        return AXUIElementGetPid(element, &pid) == .success ? pid : nil
    }

    private static func mouseIntent(_ hit: AXUIElement) -> CloseIntent {
        var element = hit
        // A hit may be the image inside a native traffic-light button.
        for _ in 0..<5 {
            let subrole = attribute(element, kAXSubroleAttribute) as? String
            if subrole == kAXMinimizeButtonSubrole { return .minimize }
            if subrole == kAXCloseButtonSubrole { return .closeButton }
            let role = attribute(element, kAXRoleAttribute) as? String
            if role == kAXMenuItemRole {
                let key = (attribute(element, kAXMenuItemCmdCharAttribute) as? String)?.lowercased()
                let modifiers = attribute(element, kAXMenuItemCmdModifiersAttribute) as? Int
                // Bit 3 means the menu shortcut does NOT use Command.
                if let modifiers, modifiers & 8 == 0 {
                    if key == "m" { return .minimize }
                    if key == "w" { return .closeMenuItem }
                }
                return .other
            }
            guard let parent = attribute(element, kAXParentAttribute),
                  CFGetTypeID(parent) == AXUIElementGetTypeID() else { return .other }
            element = parent as! AXUIElement
        }
        return .other
    }

    private static func standardWindows(_ pid: pid_t) -> [AXUIElement]? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &value)
        if err == .noValue { return [] }
        guard err == .success, let windows = value as? [AXUIElement] else { return nil }
        return windows.filter { attribute($0, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole }
    }

    static func standardWindowCount(_ pid: pid_t) -> Int? { standardWindows(pid)?.count }

    private static func lifetime(_ window: AXUIElement) -> WindowLifetime {
        var value: CFTypeRef?
        let minimized = AXUIElementCopyAttributeValue(window, kAXMinimizedAttribute as CFString, &value)
        if minimized == .invalidUIElement { return .destroyed }
        if minimized == .success, (value as? Bool) == true { return .minimized }
        // An unsupported AXMinimized attribute does not prove destruction.
        let role = AXUIElementCopyAttributeValue(window, kAXRoleAttribute as CFString, &value)
        if role == .invalidUIElement { return .destroyed }
        return role == .success ? .alive : .unknown
    }

    /// Use the normal Quit command, retaining the application's save prompts.
    static func quit(_ app: NSRunningApplication) {
        if let item = quitMenuItem(app.processIdentifier),
           AXUIElementPerformAction(item, kAXPressAction as CFString) == .success { return }
        app.terminate()
    }

    private static func quitMenuItem(_ pid: pid_t) -> AXUIElement? {
        guard let bar = attribute(AXUIElementCreateApplication(pid), kAXMenuBarAttribute),
              CFGetTypeID(bar) == AXUIElementGetTypeID() else { return nil }
        for menu in children(bar as! AXUIElement).dropFirst() {
            for list in children(menu) {
                for item in children(list) {
                    let key = (attribute(item, kAXMenuItemCmdCharAttribute) as? String)?.uppercased()
                    if key == "Q", attribute(item, kAXMenuItemCmdModifiersAttribute) as? Int == 0 { return item }
                }
            }
        }
        return nil
    }

    private static func children(_ element: AXUIElement) -> [AXUIElement] {
        attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }
}
