import Foundation
import Security

/// Non-secret settings, stored in UserDefaults (net.rjtechnologies.clicktodial).
struct Settings {
    var host: String
    var port: Int
    var username: String
    var channel: String
    var context: String
    var outsidePrefix: String
    var internationalPrefix: String
    var lookUpContactNames: Bool

    private enum Key {
        static let host = "amiHost"
        static let port = "amiPort"
        static let username = "amiUsername"
        static let channel = "originateChannel"
        static let context = "dialContext"
        static let outsidePrefix = "outsidePrefix"
        static let internationalPrefix = "internationalPrefix"
        static let lookUpContactNames = "lookUpContactNames"
    }

    static let defaults: [String: Any] = [
        Key.host: "",
        Key.port: 5038,
        Key.username: "clicktodial",
        Key.channel: "",
        Key.context: "from-internal",
        Key.outsidePrefix: "9",
        Key.internationalPrefix: "011",
        Key.lookUpContactNames: true,
    ]

    static func load() -> Settings {
        let d = UserDefaults.standard
        d.register(defaults: defaults)
        return Settings(
            host: d.string(forKey: Key.host) ?? "",
            port: d.integer(forKey: Key.port),
            username: d.string(forKey: Key.username) ?? "clicktodial",
            channel: d.string(forKey: Key.channel) ?? "",
            context: d.string(forKey: Key.context) ?? "from-internal",
            outsidePrefix: d.string(forKey: Key.outsidePrefix) ?? "9",
            internationalPrefix: d.string(forKey: Key.internationalPrefix) ?? "011",
            lookUpContactNames: d.bool(forKey: Key.lookUpContactNames)
        )
    }

    func save() {
        let d = UserDefaults.standard
        d.set(host, forKey: Key.host)
        d.set(port, forKey: Key.port)
        d.set(username, forKey: Key.username)
        d.set(channel, forKey: Key.channel)
        d.set(context, forKey: Key.context)
        d.set(outsidePrefix, forKey: Key.outsidePrefix)
        d.set(internationalPrefix, forKey: Key.internationalPrefix)
        d.set(lookUpContactNames, forKey: Key.lookUpContactNames)
    }

    /// True when the PBX host and ring channel are filled in.
    var isConfigured: Bool { !host.isEmpty && !channel.isEmpty }

    var dialRules: DialRules {
        var r = DialRules()
        r.outsidePrefix = outsidePrefix
        r.internationalPrefix = internationalPrefix
        return r
    }

    /// The extension number at the end of the channel, for example "100" from "PJSIP/100".
    var extensionNumber: String {
        channel.split(separator: "/").last.map(String.init) ?? channel
    }
}

/// Stores the AMI secret in the login Keychain as a generic password.
enum Keychain {
    static let service = "net.rjtechnologies.clicktodial.ami"

    static func secret(for account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func setSecret(_ secret: String, for account: String) -> OSStatus {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = Data(secret.utf8)
        add[kSecAttrLabel as String] = "Click to Dial AMI secret"
        return SecItemAdd(add as CFDictionary, nil)
    }
}
