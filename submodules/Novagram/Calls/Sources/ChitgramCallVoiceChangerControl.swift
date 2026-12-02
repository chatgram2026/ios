import Foundation
import UIKit
import Display
import ComponentFlow

/// Chitgram: the voice changer button of the 1:1 call screen (Android `VoIPFragment`: the icon under the back arrow,
/// lit while an effect is on).
///
/// The call screen owns one and places it under its back button in every layout pass (`update(host:…)`); it hides with
/// the screen's other controls. The call controller (TelegramCallsUI) sets whether an effect is on and receives taps
/// through `pressed`. This module knows nothing about calls or the voice changer.
public final class ChitgramCallVoiceChangerControl: NSObject {
    private static let size: CGFloat = 40.0
    private static let spacing: CGFloat = 10.0

    /// Called on a tap.
    public var pressed: (() -> Void)?
    /// What VoiceOver reads for the button.
    public var accessibilityTitle: String? {
        didSet {
            self.button?.accessibilityLabel = self.accessibilityTitle
        }
    }

    private var isOn = false
    private var button: HighlightableButton?
    private let iconView = UIImageView()

    override public init() {
        super.init()
    }

    /// The button's layer once it exists, for the elements that must keep clear of it.
    public var buttonLayer: CALayer? {
        return self.button?.layer
    }

    /// Whether an effect is on for calls: the button is lit then.
    public func setIsOn(_ isOn: Bool) {
        self.isOn = isOn
        self.updateLook()
    }

    /// From every layout pass of the call screen, once the back button has its frame.
    public func update(host: UIView, backButtonFrame: CGRect, isHidden: Bool, transition: ComponentTransition) {
        let button: HighlightableButton
        let isNew: Bool
        if let current = self.button {
            button = current
            isNew = false
        } else {
            button = self.makeButton()
            self.button = button
            isNew = true
        }
        if button.superview !== host {
            host.addSubview(button)
        } else {
            // Stay above the screen's own elements (the screen adds some of them lazily).
            host.bringSubviewToFront(button)
        }

        let side = ChitgramCallVoiceChangerControl.size
        let frame = CGRect(x: backButtonFrame.minX, y: backButtonFrame.maxY + ChitgramCallVoiceChangerControl.spacing, width: side, height: side)
        if isNew {
            button.frame = frame
            button.alpha = 0.0
        } else {
            transition.setFrame(view: button, frame: frame)
        }
        self.iconView.frame = CGRect(origin: CGPoint(), size: frame.size)
        button.isUserInteractionEnabled = !isHidden
        transition.setAlpha(view: button, alpha: isHidden ? 0.0 : 1.0)
    }

    private func makeButton() -> HighlightableButton {
        let button = HighlightableButton(frame: CGRect())
        button.layer.cornerRadius = ChitgramCallVoiceChangerControl.size * 0.5
        button.clipsToBounds = true
        button.isAccessibilityElement = true
        button.accessibilityTraits = .button
        button.accessibilityLabel = self.accessibilityTitle
        button.addTarget(self, action: #selector(self.buttonPressed), for: .touchUpInside)

        self.iconView.image = UIImage(systemName: "waveform", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17.0, weight: .medium))?.withRenderingMode(.alwaysTemplate)
        self.iconView.tintColor = .white
        self.iconView.contentMode = .center
        self.iconView.isUserInteractionEnabled = false
        button.addSubview(self.iconView)

        self.button = button
        self.updateLook()
        return button
    }

    private func updateLook() {
        // Lit while an effect is on, as on Android; a faint dark circle otherwise, so it reads as a button over video.
        self.button?.backgroundColor = self.isOn ? UIColor(white: 1.0, alpha: 0.32) : UIColor(white: 0.0, alpha: 0.28)
    }

    @objc private func buttonPressed() {
        self.pressed?()
    }
}
