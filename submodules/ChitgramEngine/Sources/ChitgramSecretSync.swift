import Foundation

/// The rules of the hidden chats' list as it travels with the account (Android `ui/secret_chat/SecretSync.kt`, kept
/// the same line for line; Android's JVM test of them is `SyncTest`).
///
/// Every chat carries the time of the last thing done to it: a positive number when it was hidden, the same time as a
/// negative number when it was taken out (seconds). Two phones' lists are merged chat by chat and the later action
/// wins. A whole list replacing another one would not do: a chat hidden on one phone would be shown again by a second
/// phone that changed its own, older list a moment later.
///
/// Text form: `id:time,id:time`, the ids being Android's dialog ids. A chat hidden before the list carried times has
/// `legacy`, older than any action. Nothing here touches the app, so the rules can be read on their own.
enum ChitgramSecretSync {
    static let legacy: Int64 = 1

    struct Merged {
        /// The merged list.
        let times: [Int64: Int64]
        /// Chats this phone has to hide now.
        let hidden: [Int64]
        /// Chats this phone has to take out of the folder now.
        let shown: [Int64]
        /// This phone knows something the other list does not: its list has to be sent.
        let ahead: Bool
    }

    /// Damaged entries are skipped and the rest is read.
    static func parse(_ text: String?) -> [Int64: Int64] {
        var result: [Int64: Int64] = [:]
        guard let text, !text.isEmpty else {
            return result
        }
        for entry in text.split(separator: ",") {
            let pieces = entry.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            if pieces.count != 2 {
                continue
            }
            let idText = String(pieces[0]).trimmingCharacters(in: .whitespacesAndNewlines)
            let atText = String(pieces[1]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let id = Int64(idText), let at = Int64(atText) else {
                continue
            }
            // Int64.min has no positive twin; nothing writes it, and it is not let in.
            if id != 0 && at != 0 && id != Int64.min && at != Int64.min {
                result[id] = at
            }
        }
        return result
    }

    static func format(_ times: [Int64: Int64]) -> String {
        var pieces: [String] = []
        for id in times.keys.sorted() {
            guard let at = times[id], at != 0 else {
                continue
            }
            pieces.append("\(id):\(at)")
        }
        return pieces.joined(separator: ",")
    }

    /// Whether `theirs` is the later action; when both happened in the same second, hiding wins on both phones.
    private static func later(_ theirs: Int64, than mine: Int64) -> Bool {
        if theirs.magnitude != mine.magnitude {
            return theirs.magnitude > mine.magnitude
        }
        return theirs > 0 && mine < 0
    }

    static func merge(mine: [Int64: Int64], theirs: [Int64: Int64]) -> Merged {
        var times = mine
        var hidden: [Int64] = []
        var shown: [Int64] = []
        for (id, at) in theirs {
            if id == 0 || at == 0 {
                continue
            }
            let have = mine[id] ?? 0
            if !self.later(at, than: have) {
                continue
            }
            times[id] = at
            if at > 0 && have <= 0 {
                hidden.append(id)
            } else if at < 0 && have > 0 {
                shown.append(id)
            }
        }
        var ahead = false
        for (id, at) in times {
            if at != 0 && self.later(at, than: theirs[id] ?? 0) {
                ahead = true
                break
            }
        }
        return Merged(times: times, hidden: hidden, shown: shown, ahead: ahead)
    }

    /// The time to write for a new action on a chat: now, and always after the chat's last one.
    static func next(previous: Int64?, now: Int64) -> Int64 {
        let last = Int64(clamping: (previous ?? 0).magnitude)
        if last == Int64.max {
            return last
        }
        return max(now, last + 1)
    }
}
