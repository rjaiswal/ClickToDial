import Foundation

// Runs during build.sh. Exits non-zero if any case fails, which stops the build.

var failures = 0

func expect(_ input: String, _ expected: String?, viaDetector: Bool = false) {
    let candidate = viaDetector ? Normalizer.extractCandidate(from: input) : input
    let result = try? Normalizer.dialString(from: candidate)
    if result == expected {
        print("  ok    \(input.debugDescription) -> \(result ?? "error")")
    } else {
        failures += 1
        print("  FAIL  \(input.debugDescription) -> \(result ?? "error"), expected \(expected ?? "error")")
    }
}

print("Number cleanup tests")

// US numbers -> 9 + 1 + 10 digits.
expect("(212) 555-1234", "912125551234")
expect("212.555.1234", "912125551234")
expect("1-212-555-1234", "912125551234")
expect("+1 212 555 1234", "912125551234")
expect("+1 (212) 555-1234", "912125551234")
expect("tel:+12125551234", "912125551234")
expect("tel:212-555-1234;ext=55", "912125551234")
expect("tel://2125551234", "912125551234")
expect("tel:%2B1%20212%20555%201234", "912125551234")
expect("1-800-FLOWERS", "918003569377")
expect("912125551234", "912125551234")

// International -> 9 + 011 + country code + number.
expect("+44 20 7946 0958", "9011442079460958")
expect("tel:+91-22-1234-5678", "90119122" + "12345678")
expect("011 44 20 7946 0958", "9011442079460958")
expect("9011442079460958", "9011442079460958")

// Internal extensions dial as-is.
expect("100", "100")
expect("2001", "2001")

// Rejected input.
expect("", nil)
expect("Call me", nil)
expect("555-1234", nil)          // 7 digits: no area code
expect("(012) 555-1234", nil)    // invalid area code
expect("+1 212 555 123", nil)    // too short
expect("911", nil)               // emergency: never auto-dialed
expect("tel:911", nil)
expect("933", nil)
expect("112", nil)
expect("9911", nil)

// Numbers inside a sentence (Services menu selection).
expect("Call Dana at (212) 555-1234 today", "912125551234", viaDetector: true)
expect("100", "100", viaDetector: true)

// AMI header safety.
let unsafe = "Dana \"DJ\" <x>\r\nAction: Command"
let safe = Normalizer.amiSafe(unsafe)
if safe.contains("\r") || safe.contains("\n") || safe.contains("\"") || safe.contains("<") {
    failures += 1
    print("  FAIL  amiSafe left unsafe characters: \(safe.debugDescription)")
} else {
    print("  ok    amiSafe -> \(safe.debugDescription)")
}

if failures > 0 {
    print("\(failures) test(s) failed.")
    exit(1)
}
print("All tests passed.")
