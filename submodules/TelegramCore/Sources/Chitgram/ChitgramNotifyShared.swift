import Foundation
import Postbox

// MARK: - Silence non-contacts (Android ChatSounds "Kontaktda yo'qlarni jim qilish")

// The switch lives in ChitgramPreferences (`silence_non_contacts`) and the main app keeps every account's contact ids
// beside it (`chitgram_contacts_<account record id>`), both in the app group's defaults, so the notification extension
// can tell a contact from a stranger without opening the account's storage. Until the main app has written an
// account's contacts once, nothing is silenced for it.

private let chitgramSilenceKey = "silence_non_contacts"

/// The defaults key of an account's contact ids.
public func chitgramContactsDefaultsKey(accountRecordId: Int64) -> String {
    return "chitgram_contacts_\(accountRecordId)"
}

/// The app group's defaults as each process names them: the app is `com.chitgram.app`, an extension
/// `com.chitgram.app.<Extension>`, and the group is named after the app in both (as NovagramShowDeletedMessages reads).
private func chitgramSharedDefaults() -> [UserDefaults] {
    guard let bundleId = Bundle.main.bundleIdentifier, !bundleId.isEmpty else {
        return []
    }
    var names = ["group.\(bundleId)"]
    if let lastDotRange = bundleId.range(of: ".", options: [.backwards]) {
        names.append("group.\(String(bundleId[..<lastDotRange.lowerBound]))")
    }
    return names.compactMap { UserDefaults(suiteName: $0) }
}

/// Whether a notification from the private chat `peerId` must arrive without sound: the switch is on and the person
/// is not among the account's contacts. Any process, any thread.
public func chitgramShouldSilenceNonContact(accountRecordId: Int64, peerId: PeerId) -> Bool {
    if peerId.namespace != Namespaces.Peer.CloudUser {
        return false
    }
    let suites = chitgramSharedDefaults()
    if !suites.contains(where: { $0.bool(forKey: chitgramSilenceKey) }) {
        return false
    }
    let key = chitgramContactsDefaultsKey(accountRecordId: accountRecordId)
    let id = peerId.toInt64()
    var known = false
    for suite in suites {
        if let ids = suite.array(forKey: key) as? [NSNumber] {
            known = true
            if ids.contains(where: { $0.int64Value == id }) {
                return false
            }
        }
    }
    return known
}
