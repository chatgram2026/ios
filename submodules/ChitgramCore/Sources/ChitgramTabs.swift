import Foundation

/// The bottom tab bar's order, visibility and start tab (Android `utils/ChatgramTabs`, keys `tabs_order`,
/// `tabs_hidden`, `tabs_customized`, `tabs_start`). Android's ids are kept; iOS has no separate Profile tab, so
/// Settings stands for both.
///
/// Only Contacts is hidden from here. Chats and Settings are always on the bar (Settings is the one way to this
/// screen on iOS; Android also has its drawer and a Profile tab, and the list it shares may well hide Settings).
/// Calls follows Telegram's own "Show Calls Tab" switch, as on Android (`UserConfig.showCallsTab`), so that switch
/// and the Tab bar screen always agree.
public enum ChitgramTabs {
    public static let chats = 0
    public static let contacts = 1
    public static let settings = 2
    public static let calls = 3

    /// Android: at least two tabs stay on. Here Chats and Settings always are.
    public static let minVisible = 2

    /// Posted when the bar should be rebuilt; the tab bar listens to this only, not to every preference.
    public static let didChangeNotification = Notification.Name("ChitgramTabsDidChange")

    /// Android's order, Chats first. Settings stands for both Android's Settings and Profile, so it stays last.
    private static let defaultOrder = [chats, contacts, calls, settings]

    /// The button beside the tabs (Android `EXTRA_*`, the same numbers).
    public static let extraNone = 0
    public static let extraSearch = 1
    public static let extraNewMessage = 2
    public static let extraSaved = 3

    /// Which tabs show their name (Android `LABELS_*`, the same numbers).
    public static let labelsAll = 0
    public static let labelsSelected = 1
    public static let labelsNone = 2

    /// The selected tab (Android `STYLE_*`, the same numbers): on a background, or in colour only.
    public static let styleBackground = 0
    public static let styleColor = 1

    /// Posted when the button beside the tabs is pressed; the root controller acts on it.
    public static let extraButtonPressedNotification = Notification.Name("ChitgramTabsExtraButtonPressed")

    private static var defaults: UserDefaults {
        return ChitgramPreferences.shared.userDefaults
    }

    private static func notifyChanged(_ keys: [String]) {
        // Stamped for the settings copy in Saved Messages, which Android shares (ChitgramCloud).
        for key in keys {
            ChitgramPreferences.shared.noteChanged(rawKey: key)
        }
        NotificationCenter.default.post(name: self.didChangeNotification, object: nil)
        ChitgramPreferences.shared.notifyChanged()
    }

    private static func parse(_ text: String?) -> [Int] {
        return (text ?? "").split(separator: ",").compactMap { Int($0) }
    }

    public static var isCustomized: Bool {
        return self.defaults.bool(forKey: "tabs_customized")
    }

    /// Every iOS tab, in the user's order.
    public static func order() -> [Int] {
        guard self.isCustomized else {
            return self.defaultOrder
        }
        var result = self.parse(self.defaults.string(forKey: "tabs_order")).filter { self.defaultOrder.contains($0) }
        for tab in self.defaultOrder where !result.contains(tab) {
            result.append(tab)
        }
        return result
    }

    public static func setOrder(_ order: [Int]) {
        self.defaults.set(order.map { "\($0)" }.joined(separator: ","), forKey: "tabs_order")
        self.defaults.set(true, forKey: "tabs_customized")
        self.notifyChanged(["tabs_order", "tabs_customized"])
    }

    public static func hidden() -> Set<Int> {
        return Set(self.parse(self.defaults.string(forKey: "tabs_hidden")))
    }

    /// Chats and Settings cannot be hidden.
    public static func isLocked(_ tab: Int) -> Bool {
        return tab == self.chats || tab == self.settings
    }

    /// Whether the list here lets the tab on the bar. Chats and Settings always; Calls too, since Telegram's own
    /// switch decides it (the bar is built without the Calls tab when that switch is off).
    public static func isVisible(_ tab: Int) -> Bool {
        if self.isLocked(tab) || tab == self.calls {
            return true
        }
        return !self.hidden().contains(tab)
    }

    /// False when the tab cannot be hidden (Chats, Settings). Calls is switched with Telegram's own setting, by the
    /// Tab bar screen; here it changes nothing.
    @discardableResult
    public static func setVisible(_ tab: Int, _ visible: Bool) -> Bool {
        if self.isLocked(tab) {
            return visible
        }
        if tab == self.calls {
            return true
        }
        // The other ids in the list (Android's Settings and Profile, from the shared copy) are kept as they are.
        var hidden = self.hidden()
        if visible {
            hidden.remove(tab)
        } else {
            hidden.insert(tab)
        }
        self.defaults.set(hidden.sorted().map { "\($0)" }.joined(separator: ","), forKey: "tabs_hidden")
        self.defaults.set(true, forKey: "tabs_customized")
        self.notifyChanged(["tabs_hidden", "tabs_customized"])
        return true
    }

    /// Earlier builds hid Calls with `tabs_hidden`. True once, when that mark was there: it is taken out, and the
    /// caller turns Telegram's "Show Calls Tab" off instead, so the tab stays hidden for those who hid it.
    public static func takeLegacyHiddenCalls() -> Bool {
        var hidden = self.hidden()
        if hidden.remove(self.calls) == nil {
            return false
        }
        self.defaults.set(hidden.sorted().map { "\($0)" }.joined(separator: ","), forKey: "tabs_hidden")
        // Stamped, so that the shared copy in Saved Messages does not bring the old mark back.
        ChitgramPreferences.shared.noteChanged(rawKey: "tabs_hidden")
        return true
    }

    /// The tab the app opens on; Chats by default.
    public static func startTab() -> Int {
        var value = self.defaults.object(forKey: "tabs_start") as? Int ?? self.chats
        // Android's Profile tab (4), from the shared copy: Settings stands for it here.
        if value == 4 {
            value = self.settings
        }
        return self.isVisible(value) ? value : self.chats
    }

    public static func setStartTab(_ tab: Int) {
        self.defaults.set(tab, forKey: "tabs_start")
        self.notifyChanged(["tabs_start"])
    }

    public static func extraButton() -> Int {
        return self.defaults.integer(forKey: "tabs_extra")
    }

    public static func setExtraButton(_ value: Int) {
        self.defaults.set(value, forKey: "tabs_extra")
        self.notifyChanged([])
    }

    public static func labelsMode() -> Int {
        return self.defaults.integer(forKey: "tabs_labels")
    }

    public static func setLabelsMode(_ value: Int) {
        self.defaults.set(value, forKey: "tabs_labels")
        self.notifyChanged(["tabs_labels"])
    }

    public static func selectedStyle() -> Int {
        return self.defaults.integer(forKey: "tabs_style")
    }

    public static func setSelectedStyle(_ value: Int) {
        self.defaults.set(value, forKey: "tabs_style")
        self.notifyChanged(["tabs_style"])
    }

    public static func reset() {
        for key in ["tabs_order", "tabs_hidden", "tabs_customized", "tabs_start", "tabs_extra", "tabs_labels", "tabs_style"] {
            self.defaults.removeObject(forKey: key)
        }
        self.notifyChanged(["tabs_order", "tabs_hidden", "tabs_customized", "tabs_start", "tabs_labels", "tabs_style"])
    }
}
