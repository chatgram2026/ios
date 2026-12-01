import Foundation
import Postbox
import SwiftSignalKit

// MARK: - A chat's "Deleted messages" (Android 1.0.14 DeletedMessagesScreen)

// The messages of one chat kept with a DeletedMessageAttribute while "Deleted messages" is on (others deleted them,
// or a view-once photo ran out), newest first. Only the latest messages of the chat are looked through, which is where
// kept messages are: a chat's older history is not in storage unless it was scrolled to.

private let chitgramDeletedScanLimit = 3000

private func chitgramDeletedNamespaces(_ peerId: PeerId) -> [MessageId.Namespace] {
    if peerId.namespace == Namespaces.Peer.SecretChat {
        return [Namespaces.Message.SecretIncoming, Namespaces.Message.Local]
    }
    return [Namespaces.Message.Cloud]
}

private func chitgramKeptDeleted(transaction: Transaction, peerId: PeerId) -> [Message] {
    var result: [Message] = []
    for namespace in chitgramDeletedNamespaces(peerId) {
        transaction.scanTopMessages(peerId: peerId, namespace: namespace, limit: chitgramDeletedScanLimit, { message in
            if message.attributes.contains(where: { $0 is DeletedMessageAttribute }) {
                result.append(message)
            }
            return true
        })
    }
    return result
}

/// The kept deleted messages of the chat `peerId`, newest first.
public func chitgramDeletedMessages(account: Account, peerId: PeerId) -> Signal<[EngineMessage], NoError> {
    return account.postbox.transaction { transaction -> [EngineMessage] in
        return chitgramKeptDeleted(transaction: transaction, peerId: peerId)
            .sorted(by: { $0.timestamp > $1.timestamp })
            .map { EngineMessage($0) }
    }
}

/// Removes the chat's kept deleted messages from this phone for good (Android "Clear all"). Nothing is sent.
public func chitgramClearDeletedMessages(account: Account, peerId: PeerId) -> Signal<Void, NoError> {
    let mediaBox = account.postbox.mediaBox
    return account.postbox.transaction { transaction -> Void in
        let ids = chitgramKeptDeleted(transaction: transaction, peerId: peerId).map { $0.id }
        if !ids.isEmpty {
            _internal_deleteMessages(transaction: transaction, mediaBox: mediaBox, ids: ids)
        }
    }
}
