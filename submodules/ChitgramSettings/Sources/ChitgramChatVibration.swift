import Foundation
import UIKit
import AudioToolbox
import ChitgramCore

/// Android's "Vibration in chats" (ChatSounds): how a message arriving in the open chat vibrates. The values follow
/// Android's (0 off, 1 light tap, 2 wave, 3 keyboard tap, 4 long) and its texts 884...888.
public enum ChitgramChatVibration {
    public static let modeCount = 5

    /// The name of a choice.
    public static func title(_ mode: Int) -> String {
        return ChitgramStrings.get(884 + max(0, min(4, mode)))
    }

    /// The chosen mode's name, for the settings row.
    public static func currentTitle() -> String {
        return self.title(ChitgramPreferences.shared.int(.chatVibrate))
    }

    /// Vibrates for a message arriving in the open chat, as chosen. Main thread.
    public static func vibrateInChat() {
        self.vibrate(mode: ChitgramPreferences.shared.int(.chatVibrate))
    }

    /// Vibrates once as `mode` does (also the preview when a choice is picked). Main thread.
    public static func vibrate(mode: Int) {
        switch mode {
        case 1:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case 2:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        case 3:
            UISelectionFeedbackGenerator().selectionChanged()
        case 4:
            AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
        default:
            break
        }
    }
}
