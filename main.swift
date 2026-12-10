import AVFoundation
import ServiceManagement
import Carbon.HIToolbox
import Cocoa

/// A global hotkey: Carbon key code + Carbon modifier mask + human-readable label.
struct HotKey {
    let keyCode: UInt32
    let modifiers: UInt32
    let label: String

    private static let defaultsKey = "hotKey"

    static func load() -> HotKey? {
        guard let d = UserDefaults.standard.dictionary(forKey: defaultsKey),
              let code = d["keyCode"] as? Int,
              let mods = d["modifiers"] as? Int,
              let label = d["label"] as? String else { return nil }
        return HotKey(keyCode: UInt32(code), modifiers: UInt32(mods), label: label)
    }

    func save() {
        UserDefaults.standard.set(
            ["keyCode": Int(keyCode), "modifiers": Int(modifiers), "label": label],
            forKey: HotKey.defaultsKey)
    }

    init(keyCode: UInt32, modifiers: UInt32, label: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.label = label
    }

    init(event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var carbon: UInt32 = 0
        var label = ""
        if flags.contains(.control) { carbon |= UInt32(controlKey); label += "⌃" }
        if flags.contains(.option) { carbon |= UInt32(optionKey); label += "⌥" }
        if flags.contains(.shift) { carbon |= UInt32(shiftKey); label += "⇧" }
        if flags.contains(.command) { carbon |= UInt32(cmdKey); label += "⌘" }
        label += HotKey.keyName(event)
        self.init(keyCode: UInt32(event.keyCode), modifiers: carbon, label: label)
    }

    private static let specialKeys: [Int: String] = [
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5",
        kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10",
        kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15",
        kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
        kVK_Space: "Space", kVK_Return: "Return", kVK_Tab: "Tab", kVK_Delete: "Delete",
        kVK_ForwardDelete: "Fwd Delete", kVK_Escape: "Esc", kVK_Home: "Home", kVK_End: "End",
        kVK_PageUp: "Page Up", kVK_PageDown: "Page Down",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
    ]

    private static func keyName(_ event: NSEvent) -> String {
        if let name = specialKeys[Int(event.keyCode)] { return name }
        if let chars = event.charactersIgnoringModifiers, !chars.isEmpty { return chars.uppercased() }
        return "Key \(event.keyCode)"
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, AVAudioPlayerDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var statusMenuItem: NSMenuItem!
    private var playMenuItem: NSMenuItem!
    private var soundMenu: NSMenu!
    private var pauseMenuItem: NSMenuItem!
    private var comboMenuItem: NSMenuItem!
    private var loginMenuItem: NSMenuItem!
    private var player: AVAudioPlayer?
    private var hotKeyRef: EventHotKeyRef?
    private var currentHotKey: HotKey?
    private var recordPanel: NSPanel?
    private var recordMonitor: Any?

    /// Sounds the user adds are copied here, so they keep working if the originals move.
    private let soundsDir = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Faaa/Sounds", isDirectory: true)

    /// File name inside `soundsDir`; nil means the built-in Faaa sound.
    private static let soundKey = "sound"
    private var selectedSound: String? {
        get { UserDefaults.standard.string(forKey: Self.soundKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.soundKey) }
    }

    private var soundName: String {
        selectedSound.map { ($0 as NSString).deletingPathExtension } ?? "Faaa"
    }

    private static let pausedKey = "paused"
    private var paused: Bool {
        get { UserDefaults.standard.bool(forKey: Self.pausedKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.pausedKey) }
    }

    /// Live = the combo is registered and pressing it plays the sound.
    private var isLive: Bool { hotKeyRef != nil }

    func applicationDidFinishLaunching(_ notification: Notification) {
        loadSound()
        setupStatusItem()
        installHotKeyHandler()
        currentHotKey = HotKey.load()
        if let currentHotKey {
            if !paused && !register(currentHotKey) { beginRecording() }
        } else {
            beginRecording()
        }
        refreshState()
    }

    /// Opening Faaa.app again while it runs pops its menu up at the mouse pointer —
    /// a way in even when the menu bar icon is hidden (notch, menu bar managers).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        statusItem.menu?.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        return false
    }

    // MARK: Sound

    /// Loads the selected sound; if that file was deleted or can't be read, goes back to the built-in one.
    private func loadSound() {
        if let name = selectedSound {
            if let p = makePlayer(soundsDir.appendingPathComponent(name)) {
                player = p
                return
            }
            selectedSound = nil
        }
        guard let url = Bundle.main.url(forResource: "Faaa", withExtension: "wav"),
              let p = makePlayer(url) else {
            fatal("Faaa.wav is missing from the app bundle. Rebuild with ./build.sh.")
        }
        player = p
    }

    private func makePlayer(_ url: URL) -> AVAudioPlayer? {
        guard let p = try? AVAudioPlayer(contentsOf: url) else { return nil }
        p.delegate = self
        p.prepareToPlay()
        return p
    }

    private func customSounds() -> [String] {
        // A missing folder just means no sounds have been added yet.
        let names = (try? FileManager.default.contentsOfDirectory(atPath: soundsDir.path)) ?? []
        return names.filter { !$0.hasPrefix(".") }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Rebuilt every time the Sound submenu opens, so files added/removed in Finder show up.
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === soundMenu else { return }
        menu.removeAllItems()
        let sounds = customSounds()
        if let selected = selectedSound, !sounds.contains(selected) {
            // The selected file was deleted in Finder: switch back to the built-in sound.
            selectedSound = nil
            loadSound()
            refreshState()
        }
        let builtIn = menu.addItem(withTitle: "Faaa (built-in)", action: #selector(selectSound(_:)), keyEquivalent: "")
        builtIn.state = selectedSound == nil ? .on : .off
        for name in sounds {
            let item = menu.addItem(withTitle: (name as NSString).deletingPathExtension,
                                    action: #selector(selectSound(_:)), keyEquivalent: "")
            item.representedObject = name
            item.state = name == selectedSound ? .on : .off
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Add Sound File…", action: #selector(addSoundFiles), keyEquivalent: "")
        menu.addItem(withTitle: "Show Sounds Folder", action: #selector(showSoundsFolder), keyEquivalent: "")
        for item in menu.items { item.target = self }
    }

    @objc func selectSound(_ sender: NSMenuItem) {
        player?.stop()
        selectedSound = sender.representedObject as? String
        loadSound()
        playSound()  // preview
    }

    @objc func addSoundFiles() {
        let panel = NSOpenPanel()
        panel.title = "Choose sound files"
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = true
        NSApp.activate()
        guard panel.runModal() == .OK else { return }

        var added: String?
        var failed: [String] = []
        for src in panel.urls {
            guard makePlayer(src) != nil else {
                failed.append("\(src.lastPathComponent): not a playable audio file")
                continue
            }
            do {
                try FileManager.default.createDirectory(at: soundsDir, withIntermediateDirectories: true)
                let dest = uniqueDestination(for: src)
                try FileManager.default.copyItem(at: src, to: dest)
                added = dest.lastPathComponent
            } catch {
                failed.append("\(src.lastPathComponent): \(error.localizedDescription)")
            }
        }
        if let added {
            player?.stop()
            selectedSound = added
            loadSound()
            playSound()
        }
        if !failed.isEmpty {
            let alert = NSAlert()
            alert.messageText = "Some files couldn't be added"
            alert.informativeText = failed.joined(separator: "\n")
            alert.runModal()
        }
    }

    /// "Boom.mp3" → "Boom 2.mp3" if a sound with that name already exists.
    private func uniqueDestination(for src: URL) -> URL {
        let base = src.deletingPathExtension().lastPathComponent
        let ext = src.pathExtension
        var dest = soundsDir.appendingPathComponent(src.lastPathComponent)
        var n = 2
        while FileManager.default.fileExists(atPath: dest.path) {
            dest = soundsDir.appendingPathComponent("\(base) \(n)").appendingPathExtension(ext)
            n += 1
        }
        return dest
    }

    @objc func showSoundsFolder() {
        do {
            try FileManager.default.createDirectory(at: soundsDir, withIntermediateDirectories: true)
            NSWorkspace.shared.open(soundsDir)
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't open the sounds folder"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    @objc func playSound() {
        guard let player else { return }
        // Restart from the top on every press, even mid-playback.
        player.currentTime = 0
        player.play()
        refreshState()
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.refreshState() }
    }

    // MARK: Menu bar

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "FaaaStatusItem"
        statusItem.isVisible = true
        statusItem.button?.title = "Faaa"
        statusItem.button?.imagePosition = .imageLeading

        let menu = NSMenu()
        menu.autoenablesItems = false
        statusMenuItem = menu.addItem(withTitle: "", action: nil, keyEquivalent: "")
        // Enabled with no action so the colored status dot isn't greyed out; clicking just closes the menu.
        statusMenuItem.isEnabled = true
        menu.addItem(.separator())
        playMenuItem = menu.addItem(withTitle: "", action: #selector(playSound), keyEquivalent: "")
        soundMenu = NSMenu()
        soundMenu.delegate = self
        soundMenu.autoenablesItems = false
        menu.addItem(withTitle: "Sound", action: nil, keyEquivalent: "").submenu = soundMenu
        pauseMenuItem = menu.addItem(withTitle: "", action: #selector(togglePaused), keyEquivalent: "")
        comboMenuItem = menu.addItem(withTitle: "", action: #selector(beginRecording), keyEquivalent: "")
        menu.addItem(.separator())
        loginMenuItem = menu.addItem(withTitle: "Open at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Faaa", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        for item in menu.items where item.action != #selector(NSApplication.terminate(_:)) {
            item.target = self
        }
        statusItem.menu = menu
    }

    /// Single place that syncs the menu bar icon and menu with the current state.
    private func refreshState() {
        let combo = currentHotKey?.label
        let symbol: String
        let status: String
        let dotColor: NSColor
        if isLive, let combo {
            symbol = player?.isPlaying == true ? "speaker.wave.3.fill" : "speaker.wave.2.fill"
            status = "Live — press \(combo)"
            dotColor = .systemGreen
        } else if paused, let combo {
            symbol = "speaker.slash.fill"
            status = "Paused — \(combo) does nothing"
            dotColor = .systemOrange
        } else {
            symbol = "speaker.slash.fill"
            status = "Not live — choose a combo"
            dotColor = .systemRed
        }
        statusItem.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: status)
        statusItem.button?.toolTip = "Faaa: \(status)"
        let font = NSFont.menuFont(ofSize: 0)
        let title = NSMutableAttributedString(string: "● ", attributes: [.foregroundColor: dotColor, .font: font])
        title.append(NSAttributedString(string: status, attributes: [.foregroundColor: NSColor.labelColor, .font: font]))
        statusMenuItem.attributedTitle = title

        playMenuItem.title = "Play \(soundName)"
        pauseMenuItem.title = paused ? "Resume" : "Pause"
        pauseMenuItem.isEnabled = currentHotKey != nil
        comboMenuItem.title = combo.map { "Change Combo… (now \($0))" } ?? "Choose Combo…"
        loginMenuItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    @objc func togglePaused() {
        guard let currentHotKey else { return }
        if paused {
            guard register(currentHotKey) else {
                showComboUnavailable(currentHotKey)
                beginRecording()
                return
            }
            paused = false
        } else {
            unregister()
            paused = true
        }
        refreshState()
    }

    @objc func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't change Open at Login"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
        refreshState()
    }

    // MARK: Global hotkey (Carbon — works system-wide without Accessibility permission)

    private func installHotKeyHandler() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            let me = Unmanaged<AppDelegate>.fromOpaque(userData!).takeUnretainedValue()
            MainActor.assumeIsolated { me.playSound() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
    }

    private func register(_ hk: HotKey) -> Bool {
        unregister()
        let id = EventHotKeyID(signature: OSType(0x4641_4141) /* 'FAAA' */, id: 1)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(hk.keyCode, hk.modifiers, id,
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return false }
        hotKeyRef = ref
        return true
    }

    private func unregister() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        hotKeyRef = nil
    }

    // MARK: Choosing the button

    @objc func beginRecording() {
        if let recordPanel {
            recordPanel.makeKeyAndOrderFront(nil)
            recordPanel.orderFrontRegardless()
            NSApp.activate()
            return
        }
        // Release the current hotkey so pressing it is captured here instead of playing.
        unregister()
        refreshState()

        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 120),
                            styleMask: [.titled], backing: .buffered, defer: false)
        panel.title = "Choose your Faaa combo"
        let label = NSTextField(wrappingLabelWithString:
            "Click this window, then press the key (or combo, e.g. ⌃⌥F) that should play the sound.\n\nEsc to cancel.")
        label.alignment = .center
        label.frame = NSRect(x: 20, y: 20, width: 320, height: 80)
        panel.contentView?.addSubview(label)
        panel.center()
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        // NSPanel hides when its app is inactive; macOS may refuse to activate a menu bar app.
        panel.hidesOnDeactivate = false
        recordPanel = panel

        recordMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated { self?.handleRecorded(event) }
            return nil
        }
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
        NSApp.activate()
    }

    private func handleRecorded(_ event: NSEvent) {
        let mods = event.modifierFlags.intersection([.control, .option, .shift, .command])
        if Int(event.keyCode) == kVK_Escape && mods.isEmpty {
            endRecording()
            if let currentHotKey, !paused { _ = register(currentHotKey) }
            refreshState()
            return
        }
        let hk = HotKey(event: event)
        guard register(hk) else {
            showComboUnavailable(hk)
            return
        }
        currentHotKey = hk
        hk.save()
        paused = false
        endRecording()
        refreshState()
    }

    private func showComboUnavailable(_ hk: HotKey) {
        let alert = NSAlert()
        alert.messageText = "Can't use \(hk.label)"
        alert.informativeText = "macOS or another app has reserved that combo. Try another key — function keys (F13–F19) or ⌃⌥ combos work well."
        alert.runModal()
    }

    private func endRecording() {
        if let recordMonitor { NSEvent.removeMonitor(recordMonitor) }
        recordMonitor = nil
        recordPanel?.close()
        recordPanel = nil
    }

    private func fatal(_ message: String) -> Never {
        let alert = NSAlert()
        alert.messageText = "Faaa"
        alert.informativeText = message
        alert.runModal()
        exit(1)
    }
}

MainActor.assumeIsolated {
    // A windowless menu bar app must not be reaped by macOS automatic termination.
    ProcessInfo.processInfo.disableAutomaticTermination("Listening for the Faaa button")
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
