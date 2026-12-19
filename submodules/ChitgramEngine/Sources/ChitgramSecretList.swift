import Foundation
import SwiftSignalKit
import TelegramCore
import AccountContext
import NovagramSecretVault

/// The hidden chats' list follows the account (Android 1.0.20: `SecretPassword` + `SecretSync`, carried by
/// `ChitgramCloud` as `secret_dialog_times`). Chats hidden on another phone of the account, Android or iPhone, are in
/// the Secret Vault here, and chats hidden here are in the folder there. The vault's code never leaves the phone.
///
/// Two stores, one truth. `SecretVaultManager` keeps what the app hides (its peer ids); this keeps Android's list
/// (`id:time,…`, Android's dialog ids) next to it, in the vault's own preferences so that the two are wiped together
/// and never one without the other. The list is the truth for what is synced:
///  - what is done to the vault by hand is written into the list with its time (`noteLocalChanges`, found by
///    comparing the vault with what it held at the last look, `chitgram_vault_seen`);
///  - what the list says is carried out on the vault (`reconcile`).
///
/// Ids. Android has one number for a group and a channel (minus the chat's id), iOS tells them apart, and which of
/// the two a number is can only be known for a chat this iPhone has already loaded. A hidden chat must be hidden
/// before it is loaded, so both forms go into the vault; the one that does not exist matches nothing. Telegram's
/// secret chats and anything that is not a user, a group or a channel stay on the phone, as on Android.
///
/// While the vault has no code on this iPhone nothing is put into it: the list is kept and passed on, and the app
/// behaves as before. The moment a code is set, the list's chats go into the vault. So a chat is only ever hidden
/// here behind a code the user set on this phone, and nothing can be hidden with no way to reach it.
///
/// "Could not read" is not "there is nothing": when the manager's view of the vault and the vault's store disagree
/// (it keeps what it read first for the life of the process), nothing is concluded, written or sent.
///
/// Main queue only.
enum ChitgramSecretList {
    /// Android's name for the list, in its preferences and in the settings copy.
    static let cloudKey = "secret_dialog_times"
    private static let seenKey = "chitgram_vault_seen"
    /// `SecretVaultManager`'s own key, read here only to check the manager's view against what is stored.
    private static let vaultKey = "fenix_vault_peer_ids"
    /// Telegram's ids fit in 52 bits. Android numbers its Telegram secret chats and folders from 2^61 up: not chats
    /// of ours, and numbers iOS's id cannot hold.
    private static let maxId: Int64 = 0x000f_ffff_ffff_ffff

    private static var observer: NSObjectProtocol?
    private static var onLocalChange: (() -> Void)?
    /// The account seen last: its engine mutes what the list hides.
    private static weak var lastContext: AccountContext?
    /// The accounts' own ids. Saved Messages is never hidden from another phone: its menu here has no "unhide".
    private static var ownValues = Set<Int64>()

    /// The vault's own preferences (`SecretVaultManager`).
    private static var store: UserDefaults? {
        return UserDefaults(suiteName: "pro_messager")
    }

    // MARK: Ids

    /// Android's dialog id of a chat of the vault (stored as `EnginePeer.Id.toInt64()`), nil for what is not synced.
    private static func androidId(_ value: Int64) -> Int64? {
        let peerId = EnginePeer.Id(value)
        let id = peerId.id._internalGetInt64Value()
        if id <= 0 || id > self.maxId {
            return nil
        }
        if peerId.namespace == Namespaces.Peer.CloudUser {
            return id
        } else if peerId.namespace == Namespaces.Peer.CloudGroup || peerId.namespace == Namespaces.Peer.CloudChannel {
            return -id
        } else {
            return nil
        }
    }

    /// The vault's forms of an Android dialog id: the user, or the group and the channel of that number.
    private static func peerValues(androidId: Int64) -> [Int64] {
        if androidId == 0 || androidId.magnitude > UInt64(self.maxId) {
            return []
        }
        let id = EnginePeer.Id.Id._internalFromInt64Value(Int64(androidId.magnitude))
        if androidId > 0 {
            return [EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: id).toInt64()]
        } else {
            return [
                EnginePeer.Id(namespace: Namespaces.Peer.CloudGroup, id: id).toInt64(),
                EnginePeer.Id(namespace: Namespaces.Peer.CloudChannel, id: id).toInt64()
            ]
        }
    }

    /// The vault's chats that have an Android id. Nil when the manager and the vault's store do not say the same:
    /// then the vault is not known, and an unknown vault must never be read as an empty one (every chat would be
    /// written down as "taken out" and shown again on all the account's phones).
    private static func vaulted(_ store: UserDefaults) -> Set<Int64>? {
        var known = Set<Int64>()
        for peerId in SecretVaultManager.shared.vaultedPeerIds() {
            let value = peerId.toInt64()
            if self.androidId(value) != nil {
                known.insert(value)
            }
        }
        var stored = Set<Int64>()
        if let numbers = store.array(forKey: self.vaultKey) as? [NSNumber] {
            for number in numbers {
                let value = number.int64Value
                if self.androidId(value) != nil {
                    stored.insert(value)
                }
            }
        }
        return known == stored ? known : nil
    }

    private static func storeSeen(_ store: UserDefaults) {
        guard let now = self.vaulted(store) else {
            return
        }
        store.set(now.map { NSNumber(value: $0) }, forKey: self.seenKey)
    }

    // MARK: This iPhone's changes

    /// Every signed-in account, as soon as its services start.
    static func noteAccount(_ context: AccountContext) {
        self.lastContext = context
        self.ownValues.insert(context.account.peerId.toInt64())
    }

    /// Starts watching the vault. `onLocalChange` is called when something done on this iPhone has to be sent.
    static func start(onLocalChange: @escaping () -> Void) {
        if self.observer != nil {
            return
        }
        self.onLocalChange = onLocalChange
        self.observer = NotificationCenter.default.addObserver(forName: .novagramSecretVaultChanged, object: nil, queue: nil, using: { _ in
            self.lookLater()
        })
        // What the vault already holds, at the first start after the update: it is sent at once.
        self.lookLater()
    }

    /// Always a turn later, never inside the vault's own change: `reconcile` changes the vault and then writes down
    /// what it holds, and that must not be read as the user's doing in between.
    private static func lookLater() {
        Queue.mainQueue().justDispatch {
            guard let store = self.store else {
                return
            }
            let changed = self.noteLocalChanges()
            // Also when nothing was done by hand: the settings screen posts the vault's notification when a code
            // is set, and from then on the list's chats hide here.
            self.reconcile(store)
            if changed {
                self.onLocalChange?()
            }
        }
    }

    /// Writes what was done to the vault since the last look into the list, each with its time. True when the list
    /// changed.
    @discardableResult
    private static func noteLocalChanges() -> Bool {
        guard let store = self.store, let now = self.vaulted(store) else {
            return false
        }
        var times = ChitgramSecretSync.parse(store.string(forKey: self.cloudKey))
        let nowSeconds = Int64(Date().timeIntervalSince1970)
        var changed = false
        var leftovers: [EnginePeer.Id] = []
        if let stored = store.array(forKey: self.seenKey) as? [NSNumber] {
            let before = Set(stored.map { $0.int64Value })
            if before == now {
                return false
            }
            var hiddenNow = Set<Int64>()
            for value in now.subtracting(before) {
                guard let id = self.androidId(value) else {
                    continue
                }
                hiddenNow.insert(id)
                let at = times[id] ?? 0
                if at <= 0 {
                    times[id] = ChitgramSecretSync.next(previous: at, now: nowSeconds)
                    changed = true
                }
            }
            for value in before.subtracting(now) {
                guard let id = self.androidId(value), !hiddenNow.contains(id) else {
                    continue
                }
                let at = times[id] ?? 0
                if at > 0 {
                    times[id] = -ChitgramSecretSync.next(previous: at, now: nowSeconds)
                    changed = true
                }
                // A group and a channel of one number are one chat to Android: the other form leaves with it.
                for other in self.peerValues(androidId: id) where other != value && now.contains(other) {
                    leftovers.append(EnginePeer.Id(other))
                }
            }
        } else {
            // The first look: chats hidden before the list carried times are older than any action (Android LEGACY).
            for value in now {
                guard let id = self.androidId(value) else {
                    continue
                }
                let at = times[id] ?? 0
                if at <= 0 {
                    times[id] = at == 0 ? ChitgramSecretSync.legacy : ChitgramSecretSync.next(previous: at, now: nowSeconds)
                    changed = true
                }
            }
        }
        if changed {
            store.set(ChitgramSecretSync.format(times), forKey: self.cloudKey)
        }
        if !leftovers.isEmpty {
            SecretVaultManager.shared.removeFromVault(leftovers)
        }
        self.storeSeen(store)
        return changed
    }

    // MARK: The cloud's list

    /// This iPhone's list as it goes into the settings copy; nil when there is none.
    static func cloudValue() -> String? {
        guard let store = self.store, let text = store.string(forKey: self.cloudKey), !text.isEmpty else {
            return nil
        }
        return text
    }

    /// Merges the list of the account's cloud copy into this iPhone's, chat by chat, the later action winning — never
    /// the newer whole list. Chats hidden on another phone go into the vault, chats taken out there leave it.
    ///
    /// True when this iPhone's list has something the cloud's lacks, so it has to be written back.
    static func merge(cloudText: String?, context: AccountContext) -> Bool {
        guard let store = self.store, self.vaulted(store) != nil else {
            // The vault could not be opened or is not known for sure: nothing is merged, and nothing of this
            // iPhone's is written over the cloud's list.
            return false
        }
        self.noteAccount(context)
        // What was done here comes first, with its own time; only then the two lists are compared.
        self.noteLocalChanges()
        let mine = ChitgramSecretSync.parse(store.string(forKey: self.cloudKey))
        let merged = ChitgramSecretSync.merge(mine: mine, theirs: ChitgramSecretSync.parse(cloudText))
        if merged.times != mine {
            store.set(ChitgramSecretSync.format(merged.times), forKey: self.cloudKey)
        }
        self.reconcile(store)
        return merged.ahead
    }

    /// Makes the vault hold what the list says. Safe to repeat: a merge cut short by a crash is finished by the next
    /// look. Chats are put in only while the vault has a code; taking out needs none.
    ///
    /// The vault mutes what it hides, so that no notification shows a hidden chat, and gives the default back when
    /// a chat leaves (ChatListController does both for a chat hidden by hand). Muting reaches only chats this
    /// account has loaded: one hidden elsewhere and not loaded here yet stays unmuted.
    private static func reconcile(_ store: UserDefaults) {
        guard let vaulted = self.vaulted(store) else {
            return
        }
        let times = ChitgramSecretSync.parse(store.string(forKey: self.cloudKey))
        let hides = SecretVaultManager.shared.isEnabled
        var add: [EnginePeer.Id] = []
        var remove: [EnginePeer.Id] = []
        for (id, at) in times {
            let values = self.peerValues(androidId: id)
            if at > 0 {
                if hides && !values.contains(where: { vaulted.contains($0) }) {
                    for value in values where !self.ownValues.contains(value) {
                        add.append(EnginePeer.Id(value))
                    }
                }
            } else {
                for value in values where vaulted.contains(value) {
                    remove.append(EnginePeer.Id(value))
                }
            }
        }
        if add.isEmpty && remove.isEmpty {
            return
        }
        if !add.isEmpty {
            SecretVaultManager.shared.addToVault(add)
        }
        if !remove.isEmpty {
            SecretVaultManager.shared.removeFromVault(remove)
        }
        self.storeSeen(store)
        if let context = self.lastContext {
            for peerId in add {
                let _ = context.engine.peers.updatePeerMuteSetting(peerId: peerId, threadId: nil, muteInterval: Int32.max).startStandalone()
            }
            for peerId in remove {
                let _ = context.engine.peers.updatePeerMuteSetting(peerId: peerId, threadId: nil, muteInterval: nil).startStandalone()
            }
        }
    }
}
