import Testing
import Foundation
import AppKit
@testable import EdmundCore

// A table's column widths are clamped to the usable line width when the
// block is styled, and every cell is kern-padded out to its column. If the
// line then gets narrower (window pulled in, sidebar toggled, zoom, the
// window's frame restored after the first style) without the table being
// restyled, its rows no longer fit the container and TextKit 2 force-wraps
// them — the trailing columns drop onto a second line inside the same row and
// draw over the row's text. `updateContentWidths` restyles tables (and image
// blocks) whenever the usable width actually changes.

@Suite("Table restyle on width change")
@MainActor
struct TableWidthRestyleTests {

    private let source = """
    | 姓名 | 角色 | 说明 | 状态 |
    | --- | --- | --- | --- |
    | 我 | 内容创作者 | 负责 AI 视频流水线与条漫制作，每天产出多条短视频 | 进行中 |
    | 老婆 | 家庭财务 | 管理家庭开支与预算规划 | 已完成 |
    """

    /// Editor in a window/scroll view at `width` with the table styled while
    /// the caret is parked after it (so the table renders, not raw source).
    private func makeEditor(width: CGFloat, doc: String) -> EditorTextView {
        let editor = EditorTextView.makeTextKit2(
            frame: NSRect(x: 0, y: 0, width: width, height: 600),
            containerSize: NSSize(width: width, height: CGFloat.greatestFiniteMagnitude))
        let suite = "EdmundTests.tableWidth.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        editor.themeDefaults = defaults
        editor.theme = .load(from: defaults)

        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 600),
                           styleMask: [.titled], backing: .buffered, defer: false)
        let scroll = NSScrollView(frame: win.contentLayoutRect)
        scroll.documentView = editor
        win.contentView = scroll
        win.makeFirstResponder(editor)
        editor.isVerticallyResizable = true
        editor.isHorizontallyResizable = false
        editor.autoresizingMask = [.width]
        editor.maxContentWidthPoints = 1000
        editor.updateContentInset()
        editor.loadContent(doc)
        editor.recompose(cursorInRaw: (doc as NSString).length)
        settle(editor)
        return editor
    }

    private func settle(_ editor: EditorTextView) {
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        editor.layoutSubtreeIfNeeded()
        if let tlm = editor.textLayoutManager {
            tlm.ensureLayout(for: tlm.documentRange)
        }
    }

    /// Line count of every table-row fragment (a row that fits is one line).
    private func tableRowLineCounts(_ editor: EditorTextView) -> [Int] {
        guard let tlm = editor.textLayoutManager, let storage = editor.textStorage else { return [] }
        var counts: [Int] = []
        tlm.enumerateTextLayoutFragments(from: tlm.documentRange.location,
                                         options: [.ensuresLayout]) { frag in
            let start = tlm.offset(from: tlm.documentRange.location,
                                   to: frag.rangeInElement.location)
            let length = tlm.offset(from: frag.rangeInElement.location,
                                    to: frag.rangeInElement.endLocation)
            guard start >= 0, length >= 0, start + length <= storage.length else { return true }
            let text = (storage.string as NSString)
                .substring(with: NSRange(location: start, length: length))
            if text.hasPrefix("|") { counts.append(frag.textLineFragments.count) }
            return true
        }
        return counts
    }

    @Test("Shrinking the window restyles the table so no row force-wraps")
    func shrinkRestylesTable() {
        let editor = makeEditor(width: 1100, doc: source + "\n\nafter\n")
        #expect(editor.availableContentWidth > 600)
        // Sanity: at the wide width every row fits on one line.
        #expect(tableRowLineCounts(editor).allSatisfy { $0 == 1 })

        // Pull the window in: the editor's frame follows, which runs
        // updateContentInset -> scheduleContentWidthUpdate.
        editor.setFrameSize(NSSize(width: 560, height: 600))
        settle(editor)

        let counts = tableRowLineCounts(editor)
        #expect(counts.count == 4) // header, separator, 2 data rows
        #expect(counts.allSatisfy { $0 == 1 },
                "a narrower line must restyle the table, not force-wrap its rows: \(counts)")
    }

    @Test("A width change restyles tables without collapsing the selection")
    func widthChangeKeepsSelection() {
        let doc = source + "\n\nafter\n"
        let editor = makeEditor(width: 1100, doc: doc)
        let selection = NSRange(location: 0, length: 3)
        editor.setSelectedRange(selection)

        editor.setFrameSize(NSSize(width: 560, height: 600))
        settle(editor)

        #expect(editor.selectedRange() == selection)
    }

    @Test("A vertical-only resize does not restyle the table")
    func verticalResizeLeavesTableAlone() {
        let editor = makeEditor(width: 900, doc: source + "\n\nafter\n")
        guard let storage = editor.textStorage else { return }
        // Every restyle builds a fresh paragraph style for the row; the same
        // instance after the resize means the table was left untouched.
        let before = storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        editor.setFrameSize(NSSize(width: 900, height: 700))
        settle(editor)
        #expect(tableRowLineCounts(editor).allSatisfy { $0 == 1 })
        let after = storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        #expect(before === after)
    }
}
