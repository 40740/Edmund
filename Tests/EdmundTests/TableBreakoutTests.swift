import Testing
import Foundation
import AppKit
@testable import EdmundCore

// Tables break out of the centered reading column so a wide window shows a
// wide table, while prose keeps the comfortable `maxContentWidthPoints` cap.
// Prose centering is applied through paragraph indents (head = +margin,
// tail = -margin) rather than the text container inset, so the container stays
// full-width for tables.

@Suite("Table full-width breakout")
@MainActor
struct TableBreakoutTests {

    private let doc = """
    Prose paragraph that should stay inside the centered reading column even \
    when the table below spans the whole window.

    | 通道类型 | 覆盖资源 | 调用方式 | 自动化程度 | 适用场景 |
    | --- | --- | --- | --- | --- |
    | **通道 A：本地 API 网关** | `magpie` (`http://127.0.0.1:3425/v1`)、后续其他 API | HTTP 标准接口直连（密钥统一存 `.env.local`，严禁硬编码） | **100% 全自动** | 批量结构化处理、中间拆解、轻量质检、手机端无人值守直跑 |

    after
    """

    private func makeEditor(width: CGFloat, cap: CGFloat = 340,
                            breakout: Bool = true) -> EditorTextView {
        let editor = EditorTextView.makeTextKit2(
            frame: NSRect(x: 0, y: 0, width: width, height: 700),
            containerSize: NSSize(width: width, height: CGFloat.greatestFiniteMagnitude))
        let suite = "EdmundTests.tableBreakout.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        editor.themeDefaults = defaults
        editor.theme = .load(from: defaults)

        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 700),
                           styleMask: [.titled], backing: .buffered, defer: false)
        let scroll = NSScrollView(frame: win.contentLayoutRect)
        scroll.documentView = editor
        win.contentView = scroll
        win.makeFirstResponder(editor)
        editor.isVerticallyResizable = true
        editor.isHorizontallyResizable = false
        editor.autoresizingMask = [.width]
        editor.textContainerInset = NSSize(width: 24,
                                           height: EditorTextView.contentBaseVerticalInset)
        editor.maxContentWidthPoints = cap
        editor.tablesBreakOutOfColumn = breakout
        editor.updateContentInset()
        editor.loadContent(doc)
        editor.recompose(cursorInRaw: (doc as NSString).length)
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        editor.layoutSubtreeIfNeeded()
        editor.textLayoutManager?.ensureLayout(for: editor.textLayoutManager!.documentRange)
        return editor
    }

    /// First paragraph style matching a predicate in the editor's text storage.
    private func firstParagraphStyle(_ editor: EditorTextView,
                                     where predicate: (NSParagraphStyle) -> Bool) -> NSParagraphStyle? {
        guard let ts = editor.textStorage else { return nil }
        var found: NSParagraphStyle?
        ts.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: ts.length),
                              options: []) { value, _, stop in
            guard let ps = value as? NSParagraphStyle, predicate(ps) else { return }
            found = ps
            stop.pointee = true
        }
        return found
    }

    private func tableRowWidth(_ editor: EditorTextView) -> CGFloat? {
        guard let ts = editor.textStorage else { return nil }
        var width: CGFloat?
        ts.enumerateAttribute(.blockDecoration, in: NSRange(location: 0, length: ts.length),
                              options: []) { value, _, stop in
            guard let deco = value as? BlockDecoration,
                  case .tableRow(_, let w, _, _, _, _, _, _, _, _) = deco.kind else { return }
            width = w
            stop.pointee = true
        }
        return width
    }

    @Test("Prose stays centered while the table spans the full window")
    func proseCenteredTableFullWidth() {
        let editor = makeEditor(width: 1400, cap: 340)
        let margin = editor.proseColumnMargin
        #expect(margin > 400)
        #expect(editor.textContainerInset.width == 24)

        // Prose paragraphs carry the centered indent.
        let prose = firstParagraphStyle(editor) { $0.headIndent > 100 }
        #expect(prose != nil)
        #expect(prose?.tailIndent == -margin)
        #expect(prose?.firstLineHeadIndent == margin)

        // Table rows stay flush with the container (only their cell padding).
        let row = firstParagraphStyle(editor) { $0.headIndent < 40 && $0.headIndent > 0 }
        #expect(row != nil)
        #expect(row?.firstLineHeadIndent == row?.headIndent)
        #expect((tableRowWidth(editor) ?? 0) > 1000)
    }

    @Test("Turning breakout off returns the table to the centered column")
    func breakoutOffUsesCenteredContainer() {
        let editor = makeEditor(width: 1400, cap: 340, breakout: false)
        #expect(editor.proseColumnMargin == 0)
        #expect(editor.textContainerInset.width > 400)
        #expect((tableRowWidth(editor) ?? 0) < 340)
    }

    @Test("A window narrower than the cap has no prose margin")
    func narrowWindowHasNoMargin() {
        let editor = makeEditor(width: 600, cap: 340)
        #expect(editor.proseColumnMargin == 0)
        #expect(editor.textContainerInset.width == 24)
    }

    @Test("A CJK closing bracket in an overflowing cell does not swallow the column kern")
    func cjkClosingParenKeepsColumnsAligned() {
        let editor = makeEditor(width: 1100, cap: 340)
        guard let tlm = editor.textLayoutManager, let ts = editor.textStorage else {
            #expect(Bool(false))
            return
        }
        let ns = ts.string as NSString
        let rowWidth = tableRowWidth(editor) ?? 0
        var checked = false
        tlm.enumerateTextLayoutFragments(from: tlm.documentRange.location,
                                         options: [.ensuresLayout]) { frag in
            let off = tlm.offset(from: tlm.documentRange.location,
                                 to: frag.rangeInElement.location)
            let len = tlm.offset(from: frag.rangeInElement.location,
                                 to: frag.rangeInElement.endLocation)
            let text = ns.substring(with: NSRange(location: off, length: len))
            guard text.contains("严禁硬编码"), text.contains("100% 全自动") else { return true }
            // The cell's trailing pad lands on the hidden pipe, not on the
            // space after `）`: CoreText drops a large `.kern` on a space
            // following CJK closing punctuation, collapsing one whole column
            // and sliding `100% 全自动` onto the previous cell.
            #expect(frag.textLineFragments.count == 1)
            let advance = frag.textLineFragments.first?.typographicBounds.width ?? 0
            #expect(abs(advance - rowWidth) < 2)
            checked = true
            return false
        }
        #expect(checked)
    }

    @Test("Toggling breakout live restyles prose and table")
    func liveToggleRestyle() {
        let editor = makeEditor(width: 1400, cap: 340, breakout: true)
        #expect((tableRowWidth(editor) ?? 0) > 1000)
        editor.tablesBreakOutOfColumn = false
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        editor.layoutSubtreeIfNeeded()
        #expect((tableRowWidth(editor) ?? 0) < 340)
        #expect(firstParagraphStyle(editor) { $0.headIndent > 100 } == nil)

        editor.tablesBreakOutOfColumn = true
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        editor.layoutSubtreeIfNeeded()
        #expect((tableRowWidth(editor) ?? 0) > 1000)
        #expect(firstParagraphStyle(editor) { $0.headIndent > 100 } != nil)
    }
}
