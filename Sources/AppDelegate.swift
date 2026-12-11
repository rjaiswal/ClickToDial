import AppKit

/// Thread-safe list for errors reported from system completion handlers.
final class FailureList: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String] = []
    func add(_ item: String) { lock.lock(); items.append(item); lock.unlock() }
    var all: [String] { lock.lock(); defer { lock.unlock() }; return items }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var settingsWindow: SettingsWindowController?
    private var lastDialAt = Date.distantPast
    private var lastDialString = ""

    // MARK: - Launch

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        setIdleIcon()
        statusItem.menu = buildMenu()

        // Services menu: "Dial with Click to Dial" for selected text in any app.
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()

        let settings = Settings.load()
        if !settings.isConfigured || Keychain.secret(for: settings.username) == nil {
            openSettings()
        }
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "Dial a Number…", action: #selector(promptAndDial), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Test Connection", action: #selector(testConnection), keyEquivalent: "")
        menu.addItem(withTitle: "Make Default for Phone Links", action: #selector(makeDefaultHandler), keyEquivalent: "")
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Click to Dial", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        for item in menu.items where item.action != #selector(NSApplication.terminate(_:)) {
            item.target = self
        }
        return menu
    }

    // MARK: - Entry points

    /// tel:, callto:, and sip: links (browsers, Mail, Calendar, Contacts when this app is the default).
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            dial(rawInput: url.absoluteString, contactName: nil)
        }
    }

    /// Services menu handler. Matches NSMessage "dialSelection" in Info.plist.
    @objc func dialSelection(_ pboard: NSPasteboard, userData: String?,
                             error: AutoreleasingUnsafeMutablePointer<NSString>) {
        guard let text = pboard.string(forType: .string), !text.isEmpty else {
            error.pointee = "No text was selected." as NSString
            return
        }
        dial(rawInput: Normalizer.extractCandidate(from: text), contactName: nil)
    }

    @objc private func promptAndDial() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Dial a number"
        alert.informativeText = "Your office phone rings first. Pick up, and the PBX dials the number."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = "(212) 555-1234, +44 20 7946 0958, or 201"
        if let clip = NSPasteboard.general.string(forType: .string),
           (try? Normalizer.dialString(from: Normalizer.extractCandidate(from: clip))) != nil {
            field.stringValue = Normalizer.extractCandidate(from: clip)
        }
        alert.accessoryView = field
        alert.addButton(withTitle: "Dial")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        if alert.runModal() == .alertFirstButtonReturn {
            dial(rawInput: field.stringValue, contactName: nil)
        }
    }

    // MARK: - Dialing

    private func dial(rawInput: String, contactName: String?) {
        let settings = Settings.load()
        let dialString: String
        do {
            dialString = try Normalizer.dialString(from: rawInput, rules: settings.dialRules)
        } catch {
            showError(error.localizedDescription)
            return
        }

        // Ignore a duplicate request for the same number within 3 seconds
        // (some apps send a link twice).
        if dialString == lastDialString && Date().timeIntervalSince(lastDialAt) < 3 { return }
        lastDialString = dialString
        lastDialAt = Date()

        guard settings.isConfigured else {
            showError(AMIError.notConfigured.localizedDescription)
            openSettings()
            return
        }
        guard let secret = Keychain.secret(for: settings.username) else {
            showError(AMIError.missingSecret.localizedDescription)
            openSettings()
            return
        }

        let place: (String?) -> Void = { [weak self] name in
            self?.originate(settings: settings, secret: secret, dialString: dialString, name: name)
        }
        if let contactName {
            place(contactName)
        } else if settings.lookUpContactNames {
            ContactLookup.name(for: Normalizer.numberPart(fromTelURL: rawInput), completion: place)
        } else {
            place(nil)
        }
    }

    private func originate(settings: Settings, secret: String, dialString: String, name: String?) {
        do {
            let client = try AMIClient(host: settings.host, port: settings.port)
            setBusyIcon()
            client.originate(channel: settings.channel, context: settings.context, exten: dialString,
                             callerIDName: name ?? "Dialing", extensionNumber: settings.extensionNumber,
                             username: settings.username, secret: secret) { [weak self] result in
                guard let self else { return }
                switch result {
                case .success:
                    self.flashTitle("Ringing \(settings.extensionNumber)…")
                case .failure(let error):
                    self.setIdleIcon()
                    self.showError(error.localizedDescription + Self.authHint(error))
                }
            }
        } catch {
            showError(error.localizedDescription)
        }
    }

    // MARK: - Menu actions

    @objc private func testConnection() {
        let settings = Settings.load()
        guard settings.isConfigured else {
            report(AMIError.notConfigured.localizedDescription, isError: true)
            return
        }
        guard let secret = Keychain.secret(for: settings.username) else {
            report(AMIError.missingSecret.localizedDescription, isError: true)
            return
        }
        do {
            let client = try AMIClient(host: settings.host, port: settings.port)
            client.testLogin(username: settings.username, secret: secret) { [weak self] result in
                switch result {
                case .success:
                    self?.report("Connected to \(settings.host) as \(settings.username).", isError: false)
                case .failure(let error):
                    self?.report(error.localizedDescription + Self.authHint(error), isError: true)
                }
            }
        } catch {
            report(error.localizedDescription, isError: true)
        }
    }

    @objc private func makeDefaultHandler() {
        let appURL = Bundle.main.bundleURL
        let group = DispatchGroup()
        let failures = FailureList()
        for scheme in ["tel", "callto"] {
            group.enter()
            NSWorkspace.shared.setDefaultApplication(at: appURL, toOpenURLsWithScheme: scheme) { error in
                if let error { failures.add("\(scheme): \(error.localizedDescription)") }
                group.leave()
            }
        }
        group.notify(queue: .main) { [weak self] in
            let failures = failures.all
            if failures.isEmpty {
                self?.report("Click to Dial now opens tel: and callto: links.", isError: false)
            } else {
                self?.report("Couldn't set the default handler. " + failures.joined(separator: " "), isError: true)
            }
        }
    }

    @objc private func openSettings() {
        if settingsWindow == nil {
            let controller = SettingsWindowController()
            controller.onTest = { [weak self] in self?.testConnection() }
            settingsWindow = controller
        }
        settingsWindow?.show()
    }

    // MARK: - Feedback

    private static func authHint(_ error: Error) -> String {
        if case AMIError.rejected(let message) = error, message.lowercased().contains("authentication") {
            return " Check the AMI user and secret, and that this Mac's IP is in the user's Permit list."
        }
        return ""
    }

    /// Shows a result in the Settings window if it's open; otherwise in an alert.
    private func report(_ text: String, isError: Bool) {
        if let window = settingsWindow?.window, window.isVisible {
            settingsWindow?.setStatus(text)
        } else if isError {
            showError(text)
        } else {
            showInfo(text)
        }
    }

    private func showError(_ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Click to Dial"
        alert.informativeText = text
        alert.runModal()
    }

    private func showInfo(_ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Click to Dial"
        alert.informativeText = text
        alert.runModal()
    }

    private func setIdleIcon() {
        statusItem.button?.title = ""
        statusItem.button?.image = NSImage(systemSymbolName: "phone", accessibilityDescription: "Click to Dial")
    }

    private func setBusyIcon() {
        statusItem.button?.image = NSImage(systemSymbolName: "phone.arrow.up.right",
                                           accessibilityDescription: "Click to Dial: calling")
    }

    private func flashTitle(_ text: String) {
        setBusyIcon()
        statusItem.button?.imagePosition = .imageLeading
        statusItem.button?.title = " " + text
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.setIdleIcon() }
    }
}
