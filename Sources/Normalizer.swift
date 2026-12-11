import Foundation

/// Rules for turning a clicked or selected phone number into a FreePBX dial string.
struct DialRules {
    /// Digits that select an outbound route (for example, "9").
    var outsidePrefix: String = "9"
    /// International access code that follows the outside prefix (for example, "011").
    var internationalPrefix: String = "011"
    /// Shortest and longest internal extension, dialed as-is.
    var minExtensionLength: Int = 3
    var maxExtensionLength: Int = 4
}

enum NormalizeError: Error, LocalizedError, Equatable {
    case empty
    case unrecognized(String)
    case emergency

    var errorDescription: String? {
        switch self {
        case .emergency:
            return "Click to Dial doesn't place emergency calls. Dial 911 from the handset."
        case .empty:
            return "No phone number found."
        case .unrecognized(let raw):
            return "Can't dial \"\(raw)\". Use a 10-digit US number, a +country-code number, or an extension."
        }
    }
}

enum Normalizer {
    /// Letters on a phone keypad, for numbers like 1-800-FLOWERS.
    private static let keypad: [Character: Character] = {
        var map: [Character: Character] = [:]
        let groups: [(String, Character)] = [
            ("ABC", "2"), ("DEF", "3"), ("GHI", "4"), ("JKL", "5"),
            ("MNO", "6"), ("PQRS", "7"), ("TUV", "8"), ("WXYZ", "9"),
        ]
        for (letters, digit) in groups {
            for letter in letters { map[letter] = digit }
        }
        return map
    }()

    /// Strips a tel: URL down to the number part.
    /// Drops the scheme, any "//", and parameters such as ";ext=123" or ";phone-context=".
    static func numberPart(fromTelURL text: String) -> String {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        s = s.removingPercentEncoding ?? s
        for scheme in ["tel:", "callto:", "sip:", "telprompt:"] where s.lowercased().hasPrefix(scheme) {
            s = String(s.dropFirst(scheme.count))
            break
        }
        while s.hasPrefix("/") { s.removeFirst() }
        if let semi = s.firstIndex(of: ";") { s = String(s[..<semi]) }
        if let at = s.firstIndex(of: "@") { s = String(s[..<at]) }
        if let q = s.firstIndex(of: "?") { s = String(s[..<q]) }
        return s
    }

    /// Converts free text (a selection, a tel: URL body, or typed input) into a dial string.
    static func dialString(from rawInput: String, rules: DialRules = DialRules()) throws -> String {
        let raw = numberPart(fromTelURL: rawInput)
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw NormalizeError.empty }

        // A leading "+" (possibly after an opening parenthesis or spaces) marks E.164.
        let firstMeaningful = trimmed.first(where: { $0 == "+" || $0.isNumber || $0.isLetter })
        let isE164 = firstMeaningful == "+"

        // Keep digits; map keypad letters only when the text already has digits,
        // so a selection like "Call me" doesn't turn into a number.
        var digits = ""
        let hasDigits = trimmed.contains(where: { $0.isASCII && $0.isNumber })
        guard hasDigits else { throw NormalizeError.unrecognized(trimmed) }
        for ch in trimmed {
            if ch.isASCII && ch.isNumber {
                digits.append(ch)
            } else if let upper = ch.uppercased().first, let mapped = keypad[upper] {
                digits.append(mapped)
            }
        }
        guard !digits.isEmpty else { throw NormalizeError.unrecognized(trimmed) }

        let out = rules.outsidePrefix
        let intl = rules.internationalPrefix

        if isE164 {
            // +1 NANP number -> outside prefix + 1 + 10 digits.
            if digits.hasPrefix("1") && digits.count == 11 && isNANP(String(digits.dropFirst())) {
                return out + digits
            }
            // Any other country code -> outside prefix + international prefix + digits.
            if !digits.hasPrefix("1") && (7...15).contains(digits.count) {
                return out + intl + digits
            }
            throw NormalizeError.unrecognized(trimmed)
        }

        // Never place emergency calls from a click or a stray selection.
        if ["911", "933", "112"].contains(digits) || digits == out + "911" {
            throw NormalizeError.emergency
        }

        // Internal extension.
        if (rules.minExtensionLength...rules.maxExtensionLength).contains(digits.count) {
            return digits
        }
        // Already formatted for the outbound route: 9 + 1 + 10 digits.
        if digits.count == out.count + 11, digits.hasPrefix(out + "1"),
           isNANP(String(digits.dropFirst(out.count + 1))) {
            return digits
        }
        // Already formatted for the international route: 9 + 011 + number.
        if digits.hasPrefix(out + intl), digits.count > (out + intl).count + 6 {
            return digits
        }
        // 10-digit US number.
        if digits.count == 10, isNANP(digits) {
            return out + "1" + digits
        }
        // 1 + 10-digit US number.
        if digits.count == 11, digits.hasPrefix("1"), isNANP(String(digits.dropFirst())) {
            return out + digits
        }
        // 011 + international number typed without the outside prefix.
        if digits.hasPrefix(intl), digits.count > intl.count + 6 {
            return out + digits
        }
        throw NormalizeError.unrecognized(trimmed)
    }

    /// True for a 10-digit NANP number: NXX-NXX-XXXX, where N is 2–9.
    static func isNANP(_ tenDigits: String) -> Bool {
        let d = Array(tenDigits)
        guard d.count == 10, d.allSatisfy({ $0.isASCII && $0.isNumber }) else { return false }
        let n: ClosedRange<Character> = "2"..."9"
        return n.contains(d[0]) && n.contains(d[3])
    }

    /// Pulls the first phone number out of free text, such as a selected sentence.
    /// Falls back to the whole text (trimmed) when no phone number is detected,
    /// which covers bare extensions like "100".
    static func extractCandidate(from text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("tel:") { return trimmed }
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.phoneNumber.rawValue) else {
            return trimmed
        }
        let range = NSRange(trimmed.startIndex..., in: trimmed)
        if let match = detector.firstMatch(in: trimmed, options: [], range: range),
           let number = match.phoneNumber, !number.isEmpty {
            return number
        }
        return trimmed
    }

    /// Makes text safe for an AMI header value: no CR/LF, no quotes or angle brackets.
    static func amiSafe(_ text: String, maxLength: Int = 40) -> String {
        let filtered = text.unicodeScalars.filter { scalar in
            !CharacterSet.controlCharacters.contains(scalar) && !"\"<>\\".unicodeScalars.contains(scalar)
        }
        let s = String(String.UnicodeScalarView(filtered)).trimmingCharacters(in: .whitespaces)
        return String(s.prefix(maxLength))
    }
}
