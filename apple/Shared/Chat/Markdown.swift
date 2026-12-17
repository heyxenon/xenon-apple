import SwiftUI

// Renders a reply's Markdown for a Text, adding the bullets, numbers and line
// breaks that Text leaves out of blocks.
func replyText(_ markdown: String) -> AttributedString {
    let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .full)
    guard let parsed = try? AttributedString(markdown: markdown, options: options) else {
        return AttributedString(markdown)
    }
    var shown = AttributedString()
    var block: PresentationIntent?
    for run in parsed.runs {
        var piece = AttributedString(parsed[run.range])
        let intent = run.presentationIntent
        if intent != block {
            if !shown.characters.isEmpty {
                let inList = block?.listMarker != nil && intent?.listMarker != nil
                shown += AttributedString(inList ? "\n" : "\n\n")
            }
            if let marker = intent?.listMarker {
                shown += AttributedString(marker)
            }
            block = intent
        }
        if intent?.isHeading == true {
            piece[AttributeScopes.SwiftUIAttributes.FontAttribute.self] = .look(.headline)
        } else if intent?.isCodeBlock == true {
            piece[AttributeScopes.SwiftUIAttributes.FontAttribute.self] = .body.monospaced()
        }
        shown += piece
    }
    return shown
}

extension PresentationIntent {
    fileprivate var isHeading: Bool {
        components.contains { component in
            if case .header = component.kind {
                return true
            }
            return false
        }
    }

    fileprivate var isCodeBlock: Bool {
        components.contains { component in
            if case .codeBlock = component.kind {
                return true
            }
            return false
        }
    }

    // The components run from the innermost block out, so the list holding
    // the item comes after it.
    fileprivate var listMarker: String? {
        for (index, component) in components.enumerated() {
            guard case .listItem(let ordinal) = component.kind else { continue }
            let list = components[(index + 1)...].first { $0.kind == .orderedList || $0.kind == .unorderedList }
            return list?.kind == .orderedList ? "\(ordinal). " : "• "
        }
        return nil
    }
}
