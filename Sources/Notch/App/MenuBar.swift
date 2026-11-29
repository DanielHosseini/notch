import AppKit

extension App {
    func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        updateIcon()
        cancellable = store.objectWillChange.sink { [weak self] in DispatchQueue.main.async { self?.updateIcon() } }
    }

    func updateIcon() {
        let face = store.mood
        let badge = face != .alert && store.unseen // a finished turn waits for you, even while others work
        guard face != iconState?.0 || badge != iconState?.1 else { return }
        iconState = (face, badge)
        statusItem.button?.image = MenuIcon.image(face, badge: badge)
    }

    func item(_ title: String, _ action: Selector, on: Bool? = nil, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        if let on { i.state = on ? .on : .off }
        return i
    }

    @objc func toggleVisible() {
        store.visible.toggle()
        UserDefaults.standard.set(store.visible, forKey: "visible")
        if store.visible { panel.orderFrontRegardless() } else {
            store.approvals.forEach { store.pass($0) } // hand pending prompts back to the terminal
            panel.orderOut(nil)
        }
    }

    @objc func toggleSounds() { UserDefaults.standard.set(!store.sounds, forKey: "sounds") }

    // Login = the LaunchAgent plist exists. Removing it doesn't stop this run.
    @objc func toggleLogin() {
        if FileManager.default.fileExists(atPath: agentPlist) {
            try? FileManager.default.removeItem(atPath: agentPlist)
        } else {
            let plist: [String: Any] = [
                "Label": "dev.notch", "ProgramArguments": [Bundle.main.executablePath!],
                "RunAtLoad": true, "KeepAlive": ["SuccessfulExit": false], "ProcessType": "Interactive",
            ]
            (plist as NSDictionary).write(toFile: agentPlist, atomically: true)
        }
    }

    @objc func clearFinished() { store.clearFinished() }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func openSession(_ sender: NSMenuItem) {
        if let s = store.sessions[sender.representedObject as? String ?? ""] { store.open(s) }
    }
}

extension App: NSMenuDelegate {
    // Rebuilt each time it opens, so it always shows live state.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let summary = NSMenuItem(title: "\(store.working) working, \(store.waiting) waiting", action: nil, keyEquivalent: "")
        summary.isEnabled = false
        menu.addItem(summary)
        for s in store.sorted.prefix(8) {
            let i = item(revealed(String((s.project + (s.waitingText.map { ": \($0)" } ?? "")).prefix(80))), #selector(openSession(_:)))
            i.representedObject = s.id
            i.image = NSImage(systemSymbolName: s.phase == .waiting ? "circle.fill" : s.phase == .done ? "checkmark" : "circle.dotted",
                              accessibilityDescription: nil)
            menu.addItem(i)
        }
        if store.finished > 0 {
            menu.addItem(item("Clear \(store.finished) Finished", #selector(clearFinished), key: "k"))
        }
        menu.addItem(.separator())
        menu.addItem(item("Show Notch", #selector(toggleVisible), on: store.visible, key: "n"))
        menu.addItem(item("Sounds", #selector(toggleSounds), on: store.sounds))
        menu.addItem(item("Open at Login", #selector(toggleLogin), on: FileManager.default.fileExists(atPath: agentPlist)))
        menu.addItem(.separator())
        menu.addItem(item("Quit Notch", #selector(quit), key: "q"))
    }
}
