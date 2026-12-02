import Foundation
import UIKit
import Display
import TelegramPresentationData
import ChitgramCore
import ChitgramVoice

/// Chitgram's voice changer list (Android `VoiceChangerSheet`): a sheet rising from the bottom, one row per effect in
/// Graph's order with its emoji and a tick on the chosen one. "Record speed" asks for one of four speeds; Modulation,
/// Echo and Noise ask for their settings, which their rows show. Voice messages and calls keep a choice each; calls have
/// no speed row. Opened from the button above the view-once button while a voice message is recorded, and from the
/// Chitgram settings.
///
/// `present` shows a sheet (the list, then a question where the effect has settings); `closed` runs once when the pick
/// is over, however it ended.
public func chitgramPresentVoiceChangerSheet(presentationData: PresentationData, forCall: Bool, present: @escaping (ViewController) -> Void, closed: (() -> Void)? = nil) {
    ChitgramStrings.setLanguageCode(presentationData.strings.primaryComponent.languageCode)
    ChitgramVoiceChangerSheetFlow(presentationData: presentationData, forCall: forCall, present: present, closed: closed).showList()
}

/// One pick: the list and its follow-up questions. Kept alive by the sheets' own closures.
private final class ChitgramVoiceChangerSheetFlow {
    private let presentationData: PresentationData
    private let forCall: Bool
    private let present: (ViewController) -> Void
    private var closed: (() -> Void)?
    /// A follow-up question is about to open, so the sheet closing now is not the end of the pick.
    private var continues = false

    init(presentationData: PresentationData, forCall: Bool, present: @escaping (ViewController) -> Void, closed: (() -> Void)?) {
        self.presentationData = presentationData
        self.forCall = forCall
        self.present = present
        self.closed = closed
    }

    private var choice: ChitgramVoiceChoice {
        return ChitgramVoiceChanger.of(forCall: self.forCall)
    }

    /// A sheet of this pick closed: the end, unless a question follows.
    private func sheetClosed() {
        if self.continues {
            self.continues = false
            return
        }
        let closed = self.closed
        self.closed = nil
        closed?()
    }

    func showList() {
        let selected = self.choice.preset.id
        let params = self.choice.params
        let actionSheet = ActionSheetController(presentationData: self.presentationData)
        var items: [ActionSheetItem] = [ActionSheetTextItem(title: ChitgramStrings.get(810), font: .large, parseMarkdown: false)]
        for row in ChitgramVoicePreset.rows {
            if self.forCall && row.id == ChitgramVoicePreset.speedRow {
                continue
            }
            let id = row.id
            var label = ""
            let checked: Bool
            if id == ChitgramVoicePreset.speedRow {
                checked = ChitgramVoicePreset.isSpeed(selected)
                if checked {
                    label = ChitgramStrings.get(ChitgramVoicePreset.byId(selected).titleId)
                }
            } else {
                checked = id == selected
                label = ChitgramVoicePreset.settingsText(id, params: params) ?? ""
            }
            items.append(ActionSheetCheckboxItem(title: row.emoji + "  " + ChitgramStrings.get(row.titleId), label: label, value: checked, action: { [weak actionSheet] _ in
                self.picked(id)
                actionSheet?.dismissAnimated()
            }))
        }
        actionSheet.setItemGroups([
            ActionSheetItemGroup(items: items),
            ActionSheetItemGroup(items: [
                ActionSheetButtonItem(title: self.presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                })
            ])
        ])
        actionSheet.dismissed = { _ in
            self.sheetClosed()
        }
        self.present(actionSheet)
    }

    private func picked(_ id: Int) {
        let choice = self.choice
        let steps = Array(ChitgramVoiceParams.stepMin ... ChitgramVoiceParams.stepMax)
        if id == ChitgramVoicePreset.speedRow {
            let values = ChitgramVoicePreset.speeds.map { (ChitgramStrings.get($0.titleId), $0.id) }
            self.ask(title: ChitgramStrings.get(822), hint: nil, values: values, picked: { speed in
                choice.presetId = speed
            })
        } else if id == ChitgramVoicePreset.modulation {
            let values = Array(ChitgramVoiceParams.toneMin ... ChitgramVoiceParams.toneMax).map { (ChitgramVoicePreset.toneText($0), $0) }
            self.ask(title: ChitgramStrings.get(825), hint: ChitgramStrings.get(837), values: values, picked: { tone in
                var params = choice.params
                params.tone = tone
                choice.params = params
                choice.presetId = id
            })
        } else if id == ChitgramVoicePreset.echo {
            let volumes = steps.map { (ChitgramVoicePreset.percentText($0), $0) }
            self.ask(title: ChitgramStrings.get(821), hint: ChitgramStrings.get(836), values: volumes, picked: { volume in
                let delays = steps.map { (ChitgramVoicePreset.secondsText($0), $0) }
                self.ask(title: ChitgramStrings.get(821), hint: ChitgramStrings.get(835), values: delays, picked: { delay in
                    var params = choice.params
                    params.echoVolume = volume
                    params.echoDelay = delay
                    choice.params = params
                    choice.presetId = id
                })
            })
        } else if id == ChitgramVoicePreset.noise {
            let volumes = steps.map { (ChitgramVoicePreset.percentText($0), $0) }
            self.ask(title: ChitgramStrings.get(826), hint: ChitgramStrings.get(836), values: volumes, picked: { volume in
                var params = choice.params
                params.noiseVolume = volume
                choice.params = params
                choice.presetId = id
            })
        } else {
            choice.presetId = id
        }
    }

    /// One question from a list of values, shown once the sheet before it has gone; `picked` gets the value chosen.
    private func ask(title: String, hint: String?, values: [(String, Int)], picked: @escaping (Int) -> Void) {
        self.continues = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: {
            let actionSheet = ActionSheetController(presentationData: self.presentationData)
            var items: [ActionSheetItem] = [ActionSheetTextItem(title: title, font: .large, parseMarkdown: false)]
            if let hint {
                items.append(ActionSheetTextItem(title: hint, parseMarkdown: false))
            }
            for (label, value) in values {
                items.append(ActionSheetButtonItem(title: label, color: .accent, action: { [weak actionSheet] in
                    picked(value)
                    actionSheet?.dismissAnimated()
                }))
            }
            actionSheet.setItemGroups([
                ActionSheetItemGroup(items: items),
                ActionSheetItemGroup(items: [
                    ActionSheetButtonItem(title: self.presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak actionSheet] in
                        actionSheet?.dismissAnimated()
                    })
                ])
            ])
            actionSheet.dismissed = { _ in
                self.sheetClosed()
            }
            self.present(actionSheet)
        })
    }
}
