import AppKit
import MetalKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = AppModel()
    private var window: NSWindow!
    private var activity: NSObjectProtocol?
    private var monitors: [Any] = []
    private let presetMenu = NSMenu(title: "Presets")

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()

        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1280, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.title = "SonicVisualZ"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = .black
        window.appearance = NSAppearance(named: .darkAqua)
        window.collectionBehavior = [.fullScreenPrimary]
        window.minSize = NSSize(width: 480, height: 320)
        window.acceptsMouseMovedEvents = true
        window.isReleasedWhenClosed = false
        if !window.setFrameUsingName("MainWindow") { window.center() }
        window.setFrameAutosaveName("MainWindow")
        model.window = window

        let container = NSView(frame: window.contentLayoutRect)
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.black.cgColor

        if let renderer = model.renderer {
            let metalView = MTKView(frame: container.bounds, device: renderer.device)
            metalView.colorPixelFormat = .bgra8Unorm
            metalView.framebufferOnly = true
            metalView.preferredFramesPerSecond = 60
            metalView.autoresizingMask = [.width, .height]
            metalView.delegate = renderer
            container.addSubview(metalView)
        }

        let hud = NSHostingView(rootView: HUDView(model: model))
        hud.frame = container.bounds
        hud.autoresizingMask = [.width, .height]
        container.addSubview(hud)

        window.contentView = container
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        // Always open full screen; F, Esc or a double-click returns to a window.
        DispatchQueue.main.async { [weak self] in
            guard let window = self?.window, !window.styleMask.contains(.fullScreen) else { return }
            window.toggleFullScreen(nil)
        }

        installEventMonitors()
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.idleDisplaySleepDisabled, .userInitiated], reason: "Music visualisation")
        model.start()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        model.shutdown()
    }

    // MARK: Input

    private func installEventMonitors() {
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown], handler: { [weak self] event in
            self?.model.showHUD()
            return event
        }) { monitors.append(m) }

        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard let self, !event.modifierFlags.contains(.command) else { return event }
            switch event.keyCode {
            case 123: self.model.previous(); return nil
            case 124: self.model.next(); return nil
            case 49: self.model.autoCycle.toggle(); self.model.showHUD(); return nil
            case 53:
                if self.window.styleMask.contains(.fullScreen) { self.model.toggleFullscreen(); return nil }
                return event
            default: break
            }
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "f": self.model.toggleFullscreen(); return nil
            case "d": self.model.demoMode.toggle(); self.model.showHUD(); return nil
            case let key? where key.count == 1 && ("1"..."9").contains(key):
                self.model.select(Int(key)! - 1)
                return nil
            default: return event
            }
        }) { monitors.append(m) }
    }

    // MARK: Menu

    private func buildMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About SonicVisualZ", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide SonicVisualZ", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit SonicVisualZ", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let presetItem = NSMenuItem()
        presetMenu.delegate = self
        presetItem.submenu = presetMenu
        main.addItem(presetItem)

        let viewItem = NSMenuItem()
        let viewMenu = NSMenu(title: "View")
        viewMenu.addItem(withTitle: "Toggle Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f").keyEquivalentModifierMask = [.command, .control]
        viewMenu.addItem(withTitle: "Open Presets Folder", action: #selector(openPresetFolder), keyEquivalent: "")
        viewItem.submenu = viewMenu
        main.addItem(viewItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)
        NSApp.windowsMenu = windowMenu

        NSApp.mainMenu = main
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === presetMenu else { return }
        menu.removeAllItems()
        for (index, name) in model.presetNames.enumerated() {
            let item = NSMenuItem(title: name, action: #selector(selectPreset(_:)), keyEquivalent: index < 9 ? "\(index + 1)" : "")
            item.keyEquivalentModifierMask = []
            item.tag = index
            item.state = index == model.presetIndex ? .on : .off
            item.target = self
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let next = NSMenuItem(title: "Next Preset", action: #selector(nextPreset), keyEquivalent: "")
        next.target = self
        menu.addItem(next)
        let auto = NSMenuItem(title: "Change Automatically", action: #selector(toggleAuto), keyEquivalent: "")
        auto.state = model.autoCycle ? .on : .off
        auto.target = self
        menu.addItem(auto)
        let demo = NSMenuItem(title: "Use Demo Sound", action: #selector(toggleDemo), keyEquivalent: "")
        demo.state = model.demoMode ? .on : .off
        demo.target = self
        menu.addItem(demo)
    }

    @objc private func selectPreset(_ sender: NSMenuItem) { model.select(sender.tag) }
    @objc private func nextPreset() { model.next() }
    @objc private func toggleAuto() { model.autoCycle.toggle() }
    @objc private func toggleDemo() { model.demoMode.toggle() }

    @objc private func openPresetFolder() {
        let url = Renderer.userPresetDirectory
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.open(url)
    }
}
