import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext
import ChitgramCore

// Chitgram: a chat's "Deleted messages" (Android 1.0.14 DeletedMessagesScreen, chat settings): what others deleted
// in the chat and view-once photos that ran out, kept on this phone while "Deleted messages" is on, newest first. A tap
// opens the chat; "Clear all" removes them from this phone.

private final class ChitgramDeletedMessagesArguments {
    let open: () -> Void

    init(open: @escaping () -> Void) {
        self.open = open
    }
}

private enum ChitgramDeletedMessagesEntry: ItemListNodeEntry {
    case info(String)
    case message(Int32, title: String, label: String)
    case empty(String)

    var section: ItemListSectionId {
        switch self {
        case .info:
            return 0
        case .message, .empty:
            return 1
        }
    }

    var stableId: Int32 {
        switch self {
        case .info:
            return 0
        case .empty:
            return 1
        case let .message(index, _, _):
            return 2 + index
        }
    }

    static func <(lhs: ChitgramDeletedMessagesEntry, rhs: ChitgramDeletedMessagesEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! ChitgramDeletedMessagesArguments
        switch self {
        case let .info(text), let .empty(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .message(_, title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.open()
            })
        }
    }
}

private let chitgramDeletedDateFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateFormat = "dd.MM.yyyy HH:mm"
    return formatter
}()

/// A kept message as one line: its text, or what kind of media it is.
private func chitgramDeletedPreview(_ message: EngineMessage, strings: PresentationStrings) -> String {
    let text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
    if !text.isEmpty {
        return text.count > 80 ? String(text.prefix(80)) + "\u{2026}" : text
    }
    for media in message.media {
        if media is TelegramMediaImage {
            return strings.Message_Photo
        }
        if let file = media as? TelegramMediaFile {
            if file.isSticker {
                return strings.Message_Sticker
            } else if file.isInstantVideo {
                return strings.Message_VideoMessage
            } else if file.isVideo {
                return strings.Message_Video
            } else if file.isVoice {
                return strings.Message_Audio
            } else {
                return strings.Message_File
            }
        }
    }
    return "\u{2026}"
}

/// The chat `peer`'s kept deleted messages.
public func chitgramDeletedMessagesController(context: AccountContext, peer: EnginePeer) -> ViewController {
    let reload = ValuePromise<Int>(0, ignoreRepeated: false)
    var openImpl: (() -> Void)?
    var presentImpl: ((ViewController) -> Void)?

    let arguments = ChitgramDeletedMessagesArguments(open: {
        openImpl?()
    })

    let messages: Signal<[EngineMessage], NoError> = reload.get()
    |> mapToSignal { _ -> Signal<[EngineMessage], NoError> in
        return chitgramDeletedMessages(account: context.account, peerId: peer.id)
    }

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, messages)
    |> map { presentationData, messages -> (ItemListControllerState, (ItemListNodeState, Any)) in
        ChitgramStrings.setLanguageCode(presentationData.strings.primaryComponent.languageCode)
        var entries: [ChitgramDeletedMessagesEntry] = []
        entries.append(.info(ChitgramStrings.get(869)))
        if messages.isEmpty {
            entries.append(.empty(ChitgramStrings.get(873) + "\n" + ChitgramStrings.get(874)))
        } else {
            for (index, message) in messages.prefix(500).enumerated() {
                let date = chitgramDeletedDateFormatter.string(from: Date(timeIntervalSince1970: Double(message.timestamp)))
                entries.append(.message(Int32(index), title: chitgramDeletedPreview(message, strings: presentationData.strings), label: date))
            }
        }

        var rightButton: ItemListNavigationButton?
        if !messages.isEmpty {
            rightButton = ItemListNavigationButton(content: .text(ChitgramStrings.get(871)), style: .regular, enabled: true, action: {
                let alertPresentationData = context.sharedContext.currentPresentationData.with { $0 }
                presentImpl?(textAlertController(context: context, title: ChitgramStrings.get(871), text: ChitgramStrings.get(872), actions: [
                    TextAlertAction(type: .genericAction, title: alertPresentationData.strings.Common_Cancel, action: {}),
                    TextAlertAction(type: .destructiveAction, title: ChitgramStrings.get(871), action: {
                        let _ = (chitgramClearDeletedMessages(account: context.account, peerId: peer.id)
                        |> deliverOnMainQueue).startStandalone(next: { _ in
                            reload.set(0)
                        })
                    })
                ]))
            })
        }

        let controllerState = ItemListControllerState(
            presentationData: ItemListPresentationData(presentationData),
            title: .text(ChitgramStrings.get(868)),
            leftNavigationButton: nil,
            rightNavigationButton: rightButton,
            backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back)
        )
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    openImpl = { [weak controller] in
        guard let navigationController = controller?.navigationController as? NavigationController else {
            return
        }
        context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: context, chatLocation: .peer(peer)))
    }
    presentImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    return controller
}
