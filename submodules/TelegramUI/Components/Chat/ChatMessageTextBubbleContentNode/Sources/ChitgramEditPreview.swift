import Foundation
import UIKit
import TelegramCore
import ChitgramCore

// Chitgram: an edited message shows what it used to say, right in the bubble, as on Android (`EditPreview`):
//
//     ▎oldin: Salom, ertaga soat 14:00 da uchrashamiz     (struck through, a quote)
//     Salom, ertaga soat 15:00 da uchrashamiz
//     tahrirlangan · 3 ta eski variant saqlandi
//
// The quotes and the strike-through are ordinary text entities, so the bubble measures and draws them like a real
// blockquote. Only the text the bubble lays out is decorated, never the stored message: nothing here reaches the chat
// list, a notification, Copy or a forward.

/// At most this many earlier versions are drawn; the line under the text still counts them all.
private let chitgramEditPreviewMaxVersions = 3
/// Beyond this a version is cut; the message menu still opens the complete history.
private let chitgramEditPreviewMaxCharacters = 160

/// `text` with the earlier versions from `history` (oldest first) above it and the count under it, or nil when there
/// is nothing to show. `entities` are the text's own; their ranges move with it. `footer` is the count line, the last
/// line of `text`, for `chitgramStyleEditFooter`.
func chitgramEditPreview(history: [EditedMessageHistoryEntry], text: String, entities: [MessageTextEntity]?, languageCode: String) -> (text: String, entities: [MessageTextEntity], footer: String)? {
    if text.isEmpty || history.isEmpty {
        return nil
    }
    // Novagram's "Edited messages" switch (on unless turned off).
    if let enabled = UserDefaults(suiteName: "pro_messager")?.object(forKey: "edited_history_enabled") as? Bool, !enabled {
        return nil
    }

    // A version that reads the same as the text now, or as the one before it, says nothing.
    let current = text.trimmingCharacters(in: .whitespacesAndNewlines)
    var versions: [String] = []
    for entry in history {
        let version = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if version.isEmpty || version == current || version == versions.last {
            continue
        }
        versions.append(version)
    }
    if versions.isEmpty {
        return nil
    }

    ChitgramStrings.setLanguageCode(languageCode)
    let label = ChitgramStrings.get(553)

    // Entity ranges count UTF-16 units, as NSString does.
    let result = NSMutableString()
    var resultEntities: [MessageTextEntity] = []
    // The newest versions are the ones worth seeing, but they still read in the order they happened.
    for version in versions.suffix(chitgramEditPreviewMaxVersions) {
        var shown = version
        if shown.count > chitgramEditPreviewMaxCharacters {
            shown = String(shown.prefix(chitgramEditPreviewMaxCharacters)).trimmingCharacters(in: .whitespacesAndNewlines) + "\u{2026}"
        }
        let quoteStart = result.length
        result.append(label)
        let textStart = result.length
        result.append(" " + shown)
        let quoteEnd = result.length
        resultEntities.append(MessageTextEntity(range: quoteStart ..< quoteEnd, type: .BlockQuote(isCollapsed: false)))
        resultEntities.append(MessageTextEntity(range: textStart ..< quoteEnd, type: .Strikethrough))
        result.append("\n")
    }

    // The current text keeps its own entities, moved by what now stands before it.
    let offset = result.length
    result.append(text)
    for entity in entities ?? [] {
        resultEntities.append(MessageTextEntity(range: (entity.range.lowerBound + offset) ..< (entity.range.upperBound + offset), type: entity.type))
    }

    let footer = ChitgramStrings.format(versions.count == 1 ? 554 : 555, versions.count)
    result.append("\n")
    result.append(footer)

    return (result as String, resultEntities, footer)
}

/// The count line under an edited message, dim and smaller, as on Android (EditPreview: 82% of the text size, the text
/// colour at 150 of 255). The line is found as the end of the laid-out string rather than by the entities' offsets:
/// applying entities can change the length of what stands before it (a formatted date renders to other text).
func chitgramStyleEditFooter(_ string: NSAttributedString, footer: String, baseFont: UIFont, baseColor: UIColor) -> NSAttributedString {
    let text = string.string as NSString
    let range = text.range(of: footer, options: .backwards)
    if footer.isEmpty || range.location == NSNotFound || range.location + range.length != text.length {
        return string
    }
    let result = NSMutableAttributedString(attributedString: string)
    result.addAttribute(.font, value: baseFont.withSize(floor(baseFont.pointSize * 0.82)), range: range)
    result.addAttribute(.foregroundColor, value: baseColor.withAlphaComponent(0.59), range: range)
    return result
}
