import AppKit

/// A small form for the AMI connection and dialing rules.
final class SettingsWindowController: NSWindowController {
    private let hostField = NSTextField()
    private let portField = NSTextField()
    private let userField = NSTextField()
    private let secretField = NSSecureTextField()
    private let channelField = NSTextField()
    private let contextField = NSTextField()
    private let outsideField = NSTextField()
    private let intlField = NSTextField()
    private let contactsCheck = NSButton(checkboxWithTitle: "Show contact names on the desk phone",
                                         target: nil, action: nil)
    private let statusLabel = NSTextField(labelWithString: "")

    /// Called after Save so the app can run a connection test.
    var onTest: (() -> Void)?

    convenience init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 380),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Click to Dial Settings"
        window.isReleasedWhenClosed = false
        self.init(window: window)
        buildForm()
    }

    private func row(_ label: String, _ field: NSView, _ placeholder: String = "") -> [NSView] {
        if let tf = field as? NSTextField {
            tf.placeholderString = placeholder
            tf.translatesAutoresizingMaskIntoConstraints = false
            tf.widthAnchor.constraint(equalToConstant: 260).isActive = true
        }
        let l = NSTextField(labelWithString: label)
        l.alignment = .right
        return [l, field]
    }

    private func buildForm() {
        let grid = NSGridView(views: [
            row("PBX host:", hostField, "pbx.example.com or 192.0.2.10"),
            row("AMI port:", portField, "5038"),
            row("AMI user:", userField, "clicktodial"),
            row("AMI secret:", secretField, "Stored in your Keychain"),
            row("Ring channel:", channelField, "PJSIP/100"),
            row("Dial context:", contextField, "from-internal"),
            row("Outside prefix:", outsideField, "9"),
            row("International prefix:", intlField, "011"),
            [NSGridCell.emptyContentView, contactsCheck],
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowSpacing = 8
        grid.columnSpacing = 10

        let save = NSButton(title: "Save and Test", target: self, action: #selector(saveAndTest))
        save.keyEquivalent = "\r"
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byWordWrapping
        statusLabel.maximumNumberOfLines = 3
        statusLabel.preferredMaxLayoutWidth = 400

        let stack = NSStackView(views: [grid, statusLabel, save])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        window?.contentView = content
    }

    func show() {
        let s = Settings.load()
        hostField.stringValue = s.host
        portField.stringValue = String(s.port)
        userField.stringValue = s.username
        secretField.stringValue = Keychain.secret(for: s.username) ?? ""
        channelField.stringValue = s.channel
        contextField.stringValue = s.context
        outsideField.stringValue = s.outsidePrefix
        intlField.stringValue = s.internationalPrefix
        contactsCheck.state = s.lookUpContactNames ? .on : .off
        statusLabel.stringValue = ""
        window?.center()
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    func setStatus(_ text: String) {
        statusLabel.stringValue = text
    }

    @objc private func saveAndTest() {
        let trim: (NSTextField) -> String = { $0.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let port = Int(trim(portField)), (1...65535).contains(port) else {
            setStatus("Enter a port from 1 to 65535.")
            return
        }
        let s = Settings(
            host: trim(hostField),
            port: port,
            username: trim(userField),
            channel: trim(channelField),
            context: trim(contextField),
            outsidePrefix: trim(outsideField),
            internationalPrefix: trim(intlField),
            lookUpContactNames: contactsCheck.state == .on
        )
        guard !s.host.isEmpty, !s.username.isEmpty, !s.channel.isEmpty, !s.context.isEmpty else {
            setStatus("Fill in the host, user, ring channel, and dial context.")
            return
        }
        s.save()
        let secret = secretField.stringValue
        if !secret.isEmpty {
            let status = Keychain.setSecret(secret, for: s.username)
            if status != errSecSuccess {
                setStatus("Couldn't save the secret to the Keychain (error \(status)).")
                return
            }
        }
        setStatus("Saved. Testing the connection…")
        onTest?()
    }
}
