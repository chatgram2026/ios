import Foundation
import UIKit
import Display
import SwiftSignalKit
import Postbox
import TelegramCore
import TelegramUIPreferences
import ChitgramCore

// Chitgram: the bottom bar as set in Settings ▸ Chitgram ▸ Sozlamalar ▸ Tab bar (Android `ChatgramTabs`).
extension TelegramRootController {
    /// The tabs in the user's order, without the hidden ones. A tab this does not know (News) stays right after
    /// Chats.
    func chitgramArrangeTabs(_ controllers: [ViewController], contacts: ViewController?, calls: ViewController?, chats: ViewController?, settings: ViewController?) -> [ViewController] {
        var byTab: [Int: ViewController] = [:]
        var others: [ViewController] = []
        for controller in controllers {
            if let contacts, controller === contacts {
                byTab[ChitgramTabs.contacts] = controller
            } else if let calls, controller === calls {
                byTab[ChitgramTabs.calls] = controller
            } else if let chats, controller === chats {
                byTab[ChitgramTabs.chats] = controller
            } else if let settings, controller === settings {
                byTab[ChitgramTabs.settings] = controller
            } else {
                others.append(controller)
            }
        }
        var result: [ViewController] = []
        for tab in ChitgramTabs.order() {
            guard let controller = byTab[tab], ChitgramTabs.isVisible(tab) else {
                continue
            }
            result.append(controller)
            if tab == ChitgramTabs.chats {
                result.append(contentsOf: others)
            }
        }
        return result.count >= ChitgramTabs.minVisible ? result : controllers
    }

    /// Where the app opens: the start tab when it is on the bar.
    func chitgramStartIndex(_ controllers: [ViewController], contacts: ViewController?, calls: ViewController?, chats: ViewController?, settings: ViewController?) -> Int? {
        let target: ViewController?
        switch ChitgramTabs.startTab() {
        case ChitgramTabs.contacts:
            target = contacts
        case ChitgramTabs.calls:
            target = calls
        case ChitgramTabs.settings:
            target = settings
        default:
            target = chats
        }
        guard let target else {
            return nil
        }
        return controllers.firstIndex(where: { $0 === target })
    }

    /// Moves from Chats to the start tab once Chats is ready, which is when the launch puts the app on screen. A tab
    /// is loaded and laid out only once it is on screen, so the launch cannot wait for any other tab.
    func chitgramOpenStartTab(tabBarController: TabBarController, chats: ViewController, target: ViewController) {
        let _ = (chats.ready.get()
        |> filter { $0 }
        |> take(1)
        |> deliverOnMainQueue).startStandalone(next: { [weak tabBarController, weak chats, weak target] _ in
            Queue.mainQueue().after(0.1, {
                guard let tabBarController, let chats, let target else {
                    return
                }
                // Left alone if the user has already picked a tab.
                guard let chatsIndex = tabBarController.controllers.firstIndex(where: { $0 === chats }), tabBarController.selectedIndex == chatsIndex, let index = tabBarController.controllers.firstIndex(where: { $0 === target }) else {
                    return
                }
                tabBarController.selectedIndex = index
            })
        })
    }

    /// Earlier builds hid the Calls tab with Chitgram's own list. Telegram's "Show Calls Tab" switch decides it now,
    /// as on Android, so a mark left by those builds is carried over to that switch once.
    func chitgramMoveLegacyHiddenCalls(accountManager: AccountManager<TelegramAccountManagerTypes>) {
        if ChitgramTabs.takeLegacyHiddenCalls() {
            let _ = updateCallListSettingsInteractively(accountManager: accountManager, {
                $0.withUpdatedShowTab(false)
            }).startStandalone()
        }
    }

    /// Rebuilds the bar when the Tab bar settings change, with the inputs it was last built from.
    func chitgramObserveTabs(showCallsTab: Bool, showNewsTab: Bool) {
        self.chitgramShowCallsTab = showCallsTab
        self.chitgramShowNewsTab = showNewsTab
        if self.chitgramTabsObserver == nil {
            self.chitgramTabsObserver = NotificationCenter.default.addObserver(forName: ChitgramTabs.didChangeNotification, object: nil, queue: .main, using: { [weak self] _ in
                guard let self else {
                    return
                }
                self.updateRootControllers(showCallsTab: self.chitgramShowCallsTab, showNewsTab: self.chitgramShowNewsTab)
            })
        }
    }
}
