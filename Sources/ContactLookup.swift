import Contacts
import Foundation

/// Finds a contact's name for a phone number, for the desk phone's caller ID display.
/// Returns nil if access is denied, no contact matches, or the lookup is slow.
enum ContactLookup {
    private static let store = CNContactStore()

    static func name(for number: String, completion: @escaping (String?) -> Void) {
        let status = CNContactStore.authorizationStatus(for: .contacts)
        switch status {
        case .notDetermined:
            store.requestAccess(for: .contacts) { granted, _ in
                if granted { lookUp(number, completion) } else { DispatchQueue.main.async { completion(nil) } }
            }
        case .denied, .restricted:
            completion(nil)
        default:
            lookUp(number, completion)
        }
    }

    private static func lookUp(_ number: String, _ completion: @escaping (String?) -> Void) {
        let once = DeliverOnce(completion)

        // Don't hold up the call: give the lookup 1.5 seconds.
        DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) { once.deliver(nil) }

        DispatchQueue.global(qos: .userInitiated).async {
            let predicate = CNContact.predicateForContacts(matching: CNPhoneNumber(stringValue: number))
            let keys = [CNContactFormatter.descriptorForRequiredKeys(for: .fullName),
                        CNContactOrganizationNameKey as CNKeyDescriptor]
            let match = try? store.unifiedContacts(matching: predicate, keysToFetch: keys).first
            guard let contact = match else { once.deliver(nil); return }
            let full = CNContactFormatter.string(from: contact, style: .fullName)
            let name = (full?.isEmpty == false) ? full : contact.organizationName
            once.deliver(name?.isEmpty == false ? name : nil)
        }
    }
}

/// Calls the completion exactly once, on the main queue, from whichever thread finishes first.
final class DeliverOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    private let completion: (String?) -> Void

    init(_ completion: @escaping (String?) -> Void) { self.completion = completion }

    func deliver(_ value: String?) {
        lock.lock()
        let first = !done
        done = true
        lock.unlock()
        guard first else { return }
        let completion = self.completion
        DispatchQueue.main.async { completion(value) }
    }
}
