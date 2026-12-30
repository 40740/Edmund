import AppKit
import UniformTypeIdentifiers
import EdmundCore
import EdmundRender
import EdmundMarkdown

/// NSDocument subclass that provides standard macOS document lifecycle:
/// file open/save, dirty-dot indicator, click-to-rename in the titlebar,
/// recent documents, and more — all for free.
///
/// The actual editing is delegated entirely to `EditorTextView`.
class Document: NSDocument, HeadingNavigable {

    var editor: EditorTextView!
    private var statusBar: StatusBarView!
    private var viewModeButton: NSButton?
    private static let viewModeItemID = NSToolbarItem.Identifier("viewMode")
    private var sidebarButton: NSButton?
    private var revealInFinderButton: NSButton?
    private static let sidebarItemID = NSToolbarItem.Identifier("sidebar")
    /// "Reveal in Finder" — opens the file's containing folder, selecting the
    /// file itself. Fixed (always on the bar), like the sidebar / view-mode
    /// buttons, because it's a file-level action rather than a format command.
    private static let revealInFinderItemID = NSToolbarItem.Identifier("revealInFinder")

    // Toolbar format buttons.
    // Lightweight icon-only toggles that route through the responder chain to
    // the focused editor — no resident cost on the open/秒开 path. The full set
    // below is exposed in the toolbar's "Customize Toolbar…" palette, so the
    // user can drag the format commands they use most onto the visible toolbar.
    private struct FormatSpec {
        let id: NSToolbarItem.Identifier
        let symbol: String
        let label: String
        let tooltip: String
        let action: Selector
    }

    // The complete, data-driven catalog of format commands exposed to the
    // customizable toolbar. Only the ones the user actually drags onto the bar
    // get an NSToolbarItem instance (created lazily in `itemForItemIdentifier`),
    // so unused palette entries cost nothing at runtime / on the open path.
    private static let formatToolbarCatalog: [FormatSpec] = [
        FormatSpec(id: NSToolbarItem.Identifier("fmtBold"), symbol: "bold",
            label: "粗体", tooltip: "粗体 (⌘B)",
            action: #selector(EditorTextView.formatBold(_:))),
        FormatSpec(id: NSToolbarItem.Identifier("fmtItalic"), symbol: "italic",
            label: "斜体", tooltip: "斜体 (⌘I)",
            action: #selector(EditorTextView.formatItalic(_:))),
        FormatSpec(id: NSToolbarItem.Identifier("fmtUnderline"), symbol: "underline",
            label: "下划线", tooltip: "下划线 (⌘U)",
            action: #selector(EditorTextView.formatUnderline(_:))),
        FormatSpec(id: NSToolbarItem.Identifier("fmtStrikethrough"), symbol: "strikethrough",
            label: "删除线", tooltip: "删除线",
            action: #selector(EditorTextView.formatStrikethrough(_:))),
        FormatSpec(id: NSToolbarItem.Identifier("fmtHighlight"), symbol: "highlighter",
            label: "高亮", tooltip: "高亮",
            action: #selector(EditorTextView.formatHighlight(_:))),
        FormatSpec(id: NSToolbarItem.Identifier("fmtCode"), symbol: "chevron.left.forwardslash.chevron.right",
            label: "行内代码", tooltip: "行内代码",
            action: #selector(EditorTextView.formatCode(_:))),
        FormatSpec(id: NSToolbarItem.Identifier("fmtCodeBlock"), symbol: "curlybraces",
            label: "代码块", tooltip: "代码块",
            action: #selector(EditorTextView.formatCodeBlock(_:))),
        FormatSpec(id: NSToolbarItem.Identifier("fmtInlineMath"), symbol: "x.squareroot",
            label: "行内公式", tooltip: "行内公式",
            action: #selector(EditorTextView.formatInlineMath(_:))),
        FormatSpec(id: NSToolbarItem.Identifier("fmtMathBlock"), symbol: "function",
            label: "公式块", tooltip: "公式块",
            action: #selector(EditorTextView.formatMathBlock(_:))),
        FormatSpec(id: NSToolbarItem.Identifier("fmtKeyboard"), symbol: "keyboard",
            label: "键盘键", tooltip: "键盘键",
            action: #selector(EditorTextView.formatKeyboard(_:))),
        FormatSpec(id: NSToolbarItem.Identifier("fmtComment"), symbol: "text.bubble",
            label: "注释", tooltip: "HTML 注释",
            action: #selector(EditorTextView.formatComment(_:))),
        FormatSpec(id: NSToolbarItem.Identifier("fmtWikilink"), symbol: "link.badge.plus",
            label: "Wiki 链接", tooltip: "Wiki 链接",
            action: #selector(EditorTextView.formatWikilink(_:))),
        FormatSpec(id: NSToolbarItem.Identifier("fmtLink"), symbol: "link",
            label: "链接", tooltip: "链接 (⌘K)",
            action: #selector(EditorTextView.formatLink(_:))),
        FormatSpec(id: NSToolbarItem.Identifier("fmtImage"), symbol: "photo",
            label: "图片", tooltip: "插入图片",
            action: #selector(EditorTextView.formatImage(_:))),
        FormatSpec(id: NSToolbarItem.Identifier("fmtFootnote"), symbol: "number",
            label: "脚注", tooltip: "脚注",
            action: #selector(EditorTextView.formatFootnote(_:))),
        FormatSpec(id: NSToolbarItem.Identifier("fmtHeading"), symbol: "textformat.size",
            label: "标题", tooltip: "标题",
            action: #selector(EditorTextView.formatHeading(_:))),
        FormatSpec(id: NSToolbarItem.Identifier("fmtBulletedList"), symbol: "list.bullet",
            label: "项目符号列表", tooltip: "项目符号列表",
            action: #selector(EditorTextView.formatBulletedList(_:))),
        FormatSpec(id: NSToolbarItem.Identifier("fmtNumberedList"), symbol: "list.number",
            label: "编号列表", tooltip: "编号列表",
            action: #selector(EditorTextView.formatNumberedList(_:))),
        FormatSpec(id: NSToolbarItem.Identifier("fmtChecklist"), symbol: "checklist",
            label: "待办列表", tooltip: "待办列表",
            action: #selector(EditorTextView.formatChecklist(_:))),
        FormatSpec(id: NSToolbarItem.Identifier("fmtBlockQuote"), symbol: "text.quote",
            label: "引用块", tooltip: "引用块",
            action: #selector(EditorTextView.formatBlockQuote(_:))),
        FormatSpec(id: NSToolbarItem.Identifier("fmtThematicBreak"), symbol: "minus",
            label: "分割线", tooltip: "水平分割线",
            action: #selector(EditorTextView.formatThematicBreak(_:))),
        FormatSpec(id: NSToolbarItem.Identifier("fmtTable"), symbol: "tablecells",
            label: "表格", tooltip: "插入表格",
            action: #selector(EditorTextView.formatTable(_:))),
        FormatSpec(id: NSToolbarItem.Identifier("fmtCallout"), symbol: "lightbulb",
            label: "Callout", tooltip: "Callout 提示块",
            action: #selector(EditorTextView.formatCallout(_:))),
        FormatSpec(id: NSToolbarItem.Identifier("fmtClearFormatting"), symbol: "clear",
            label: "清除格式", tooltip: "清除选中内容的 Markdown 格式",
            action: #selector(EditorTextView.clearFormatting(_:))),
    ]

    /// The format commands shown by default on the toolbar. Users can drag any
    /// of the full `formatToolbarCatalog` in/out via “Customize Toolbar…” — the
    /// rest stay in the palette with zero runtime cost.
    private static var defaultFormatIDs: [NSToolbarItem.Identifier] {
        [NSToolbarItem.Identifier("fmtBold"), NSToolbarItem.Identifier("fmtItalic"),
         NSToolbarItem.Identifier("fmtCode"), NSToolbarItem.Identifier("fmtHeading"),
         NSToolbarItem.Identifier("fmtLink"), NSToolbarItem.Identifier("fmtBulletedList")]
    }

    /// Look up a format spec by identifier for the toolbar delegate.
    private static func formatSpec(for id: NSToolbarItem.Identifier) -> FormatSpec? {
        formatToolbarCatalog.first { $0.id == id }
    }

    /// Sidebar (left file browser) and hover-reveal outline panel (right edge).
    /// Both are lightweight, lazy, and off the editor's open path so they never
    /// cost a millisecond of the instant-open contract.
    private var fileSidebar: FileSidebar!
    private var outlinePanel: OutlinePanel!
    private static let sidebarWidth: CGFloat = 200

    /// Session-only zoom scale (View ▸ Actual Size/Zoom In/Zoom Out), applied on
    /// top of the persisted font size and content width. Not saved — each new
    /// window starts back at 100%.
    private var zoomFactor: CGFloat = 1.0
    private static let zoomStep: CGFloat = 0.1
    private static let zoomRange: ClosedRange<CGFloat> = 0.5...3.0

    /// Editor scroll view and its container, held so Read mode can swap the
    /// editor out for a `ReadModeWebView` (created lazily on first read).
    private var scrollView: NSScrollView!
    private var containerView: NSView!
    private var findController: FindController!
    private var readView: ReadModeWebView?

    /// Editor character offset captured when entering Read mode (the topmost
    /// visible line at the moment of the switch), used to scroll the editor
    /// back to roughly the same place if leaving Read mode returns no anchor
    /// (e.g. the rendered document had no top-level blocks).
    private var lastReadAnchorOffset: Int?

    /// Content loaded from disk before the editor window exists.
    /// `nonisolated(unsafe)` because `read(from:ofType:)` may be called
    /// off the main actor, but the value is only consumed on main via
    /// `adoptPendingContent`.
    nonisolated(unsafe) var pendingContent: String?

    /// Content already in the editor but not yet checked for mixed line endings —
    /// the check shows a sheet, so it waits until the window is on screen.
    private var contentPendingWarning: String?

    // MARK: - Type Registration
    //
    // Without an Info.plist (SPM executable), NSDocument's default readableTypes
    // and writableTypes are empty, which causes NSDocumentController to disable
    // Open/Save entirely. We override them here.

    override class var readableTypes: [String] {
        ["public.plain-text", "net.daringfireball.markdown"]
    }

    override class var writableTypes: [String] {
        ["net.daringfireball.markdown", "public.plain-text"]
    }

    override class var autosavesInPlace: Bool {
        AppSettings.autoSaveWithVersions
    }

    override class func isNativeType(_ name: String) -> Bool {
        return readableTypes.contains(name)
    }

    // A single writable type keeps the save panel from showing a file-format
    // popup. Everything we write is markdown, so there's nothing to choose.
    override func writableTypes(for saveOperation: NSDocument.SaveOperationType) -> [String] {
        ["net.daringfireball.markdown"]
    }

    // The `net.daringfireball.markdown` UTI prefers the ".markdown" extension;
    // force ".md" instead, which is what people actually expect.
    override func fileNameExtension(forType typeName: String,
                                    saveOperation: NSDocument.SaveOperationType) -> String? {
        "md"
    }

    // `fileNameExtension(forType:…)` alone isn't enough: for an untitled save
    // the panel still seeds its name field from the markdown UTI's preferred
    // extension (".markdown"). Force the default name to end in ".md" and let
    // the user type any other extension if they really want one.
    override func prepareSavePanel(_ savePanel: NSSavePanel) -> Bool {
        savePanel.allowedContentTypes = []
        savePanel.allowsOtherFileTypes = true
        let base = (savePanel.nameFieldStringValue as NSString).deletingPathExtension
        savePanel.nameFieldStringValue = (base.isEmpty ? "Untitled" : base) + ".md"
        return true
    }

    // MARK: - Window Setup

    /// True when this process is the Quick Look extension rather than the app.
    ///
    /// This class isn't compiled into the appex any more — the preview links only
    /// `EdmundRender`, so the extension cannot start the app's document
    /// machinery at all (see Package.swift). What remains is the *other*
    /// direction: the same `NSDocumentController.openDocument` path is used by
    /// the app, and it is worth knowing in one place whether the window it builds
    /// belongs to a user looking at it. The bundle identifier is the signal: the
    /// app is com.i7t5.edmd, the extension com.i7t5.edmund.quicklook
    /// (`Resources/QuickLookInfo.plist`).
    static let isQuickLookExtension: Bool = {
        Bundle.main.bundleIdentifier?.hasSuffix(".quicklook") == true
    }()

    override func makeWindowControllers() {
        // Default content size for first launch. Any saved size is applied as a
        // full window frame at the end of setup (below), once the toolbar is in
        // place — so the frame round-trips exactly and doesn't drift by the
        // title bar + toolbar height each time.
        //
        // Sized so the *window* lands on a canonical 800x600: the height is the
        // content area, and the title bar + unified toolbar add 80pt on top.
        // The width also leaves the reading column (12cm / 5in physical, ~605pt
        // on a 14" display) balanced margins rather than being arbitrary.
        let windowWidth: CGFloat = 800
        let windowHeight: CGFloat = 520

        let window = DocumentWindow(
            contentRect: NSRect(x: 0, y: 0, width: windowWidth, height: windowHeight),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.titleVisibility = .visible
        window.titlebarAppearsTransparent = false
        window.isMovableByWindowBackground = true
        // Restorable for the whole session, whatever "Reopen windows from last
        // session" says: state restoration is also how AppKit hands back a
        // document that was open when the app died, and unsaved work should
        // survive a crash regardless of that preference. A *clean* quit is where
        // the preference applies — AppDelegate.applicationShouldTerminate turns
        // this off before terminating when it is disabled, so nothing is archived
        // and the next launch starts fresh.
        // Never restorable from the extension process: its window is an
        // artifact of NSDocument, not something the user should get back.
        window.isRestorable = !Self.isQuickLookExtension
        window.minSize = NSSize(width: 320, height: 400)
        window.backgroundColor = NSColor.textBackgroundColor

        // Build the TextKit 2 text system chain (viewport-based layout).
        editor = EditorTextView.makeTextKit2(
            frame: NSRect(x: 0, y: 0, width: windowWidth, height: windowHeight),
            containerSize: NSSize(width: windowWidth, height: CGFloat.greatestFiniteMagnitude)
        )
        editor.minSize = NSSize(width: 0, height: 0)
        editor.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude,
                                height: CGFloat.greatestFiniteMagnitude)
        editor.isVerticallyResizable = true
        editor.isHorizontallyResizable = false
        editor.autoresizingMask = [.width]
        editor.textContainerInset = NSSize(width: 24,
                                           height: EditorTextView.contentBaseVerticalInset)
        // Centered reading column (see EditorTextView+ContentWidth). Convert the
        // persisted cm value to points using the main screen PPI at window-creation
        // time; recomputed on resize (setFrameSize) and when the window moves to a
        // different display (windowDidChangeScreen).
        let initScreen = NSScreen.main
        editor.maxContentWidthPoints = initScreen?.cmToPoints(AppSettings.maxContentWidthCm) ?? 1000
        editor.tablesBreakOutOfColumn = AppSettings.tablesBreakOutOfColumn
        editor.updateContentInset()
        editor.allowRemoteImages = !AppSettings.blockExternalImages
        editor.markdownFeatures = AppSettings.markdownFeatures
        editor.typewriterModeEnabled = AppDelegate.typewriterModeEnabled()
        AppSettings.applyEditSettings(to: editor)
        editor.document = self
        // Following an internal link while in Read mode scrolls the visible web
        // view (the editor is hidden), not the editor itself.
        editor.onReadScrollToLine = { [weak self] line in
            self?.readView?.setScrollPosition(line: line, fraction: 0)
        }

        // Toolbar holds the right-aligned view-mode toggle (and gives the
        // titlebar extra height for roomy traffic lights). Set it only after
        // `editor` exists — assigning the toolbar synchronously vends its items.
        let toolbar = NSToolbar(identifier: "MainToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = true
        toolbar.autosavesConfiguration = true   // persists layout per "MainToolbar"
        window.toolbar = toolbar
        window.toolbarStyle = .unified
        window.titlebarSeparatorStyle = .line

        // Wire the window's secondary-click interception now that the toolbar has
        // synchronously vended the view-mode button (see DocumentWindow).
        window.viewModeButton = viewModeButton
        window.makeViewModeMenu = { [weak self] in self?.viewModeMenu() ?? NSMenu() }

        let statusBarHeight: CGFloat = 22
        let contentBounds = window.contentView!.bounds

        // The text view fills the window to the right of the sidebar (the
        // sidebar is added below; `layoutEditorArea` keeps their widths in sync).
        let sidebarInset = AppSettings.sidebarVisible ? Self.sidebarWidth : 0
        scrollView = NSScrollView(frame: NSRect(x: sidebarInset, y: 0,
                                                width: max(0, contentBounds.width - sidebarInset),
                                                height: contentBounds.height))
        scrollView.autoresizingMask = [.width, .height]
        scrollView.hasVerticalScroller = true
        scrollView.scrollerStyle = .overlay
        scrollView.drawsBackground = false
        scrollView.documentView = editor
        // The overscroll past the document's ends is half the clip view's
        // height, so it can only be computed once the editor has an enclosing
        // scroll view — the content-inset call above ran before this line.
        editor.updateScrollOverscroll()

        // Floating status bar: hidden by default, fades in when the pointer
        // enters its strip. Counts on the left, line ending on the right.
        statusBar = StatusBarView(frame: NSRect(
            x: 0, y: 0, width: contentBounds.width, height: statusBarHeight
        ))
        statusBar.autoresizingMask = [.width]

        containerView = NSView(frame: contentBounds)
        containerView.autoresizesSubviews = true
        containerView.addSubview(scrollView)
        containerView.addSubview(statusBar)   // overlay, on top of the text

        // Sidebar: left-aligned file browser, lazily lists the opened file's
        // directory. Hover-reveal outline: pinned to the right edge, hidden.
        fileSidebar = FileSidebar(frame: NSRect(x: 0, y: 0,
                                                width: Self.sidebarWidth,
                                                height: contentBounds.height))
        fileSidebar.autoresizingMask = [.height]
        fileSidebar.isHidden = !AppSettings.sidebarVisible
        fileSidebar.onOpenFile = { [weak self] url in
            self?.openSidebarFile(url)
        }
        containerView.addSubview(fileSidebar, positioned: .below, relativeTo: scrollView)

        outlinePanel = OutlinePanel(frame: NSRect(x: contentBounds.width - OutlinePanel.hoverStripWidth,
                                                  y: 0,
                                                  width: OutlinePanel.hoverStripWidth,
                                                  height: contentBounds.height))
        outlinePanel.autoresizingMask = [.minXMargin, .height]  // pinned to right edge
        outlinePanel.onNavigate = { [weak self] offset in
            self?.editor?.scrollCharacterToTop(offset)
        }
        outlinePanel.onRequestOutline = { [weak self] in
            guard let self else { return }
            self.outlinePanel.update(outline: self.editor?.outlineHeadings() ?? [])
        }
        containerView.addSubview(outlinePanel, positioned: .above, relativeTo: scrollView)
        outlinePanel.setContainerWidth(contentBounds.width)

        window.contentView = containerView

        findController = FindController(editor: editor, scrollView: scrollView,
                                       container: containerView, statusBar: statusBar)

        NotificationCenter.default.addObserver(
            self, selector: #selector(editorDidChange(_:)),
            name: NSText.didChangeNotification, object: editor
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(editorSelectionDidChange(_:)),
            name: NSTextView.didChangeSelectionNotification, object: editor
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowDidResize(_:)),
            name: NSWindow.didResizeNotification, object: window
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowDidChangeScreen(_:)),
            name: NSWindow.didChangeScreenNotification, object: window
        )
        // Auto-hide is a full-screen-only affair, and applyToolbarAutoHide may
        // have hidden the toolbar outright to honour it. Put it back on the way
        // out, or a window that left full screen with auto-hide on keeps a
        // toolbar that Show/Hide Toolbar says is showing.
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowDidExitFullScreen(_:)),
            name: NSWindow.didExitFullScreenNotification, object: window
        )

        // Restore the last window's frame size (the toolbar is now installed, so
        // the frame is final). Applied as a frame, not a contentRect, so it
        // round-trips exactly with what windowDidResize saves. Then center.
        if let savedSize = AppSettings.lastWindowSize {
            window.setFrame(NSRect(origin: window.frame.origin, size: savedSize), display: false)
        }
        // Centering is for a window the user is about to use. The extension's
        // window exists only to satisfy NSDocument and must never surface.
        if !Self.isQuickLookExtension { window.center() }

        let wc = DocumentWindowController(window: window)
        addWindowController(wc)
        // Assigned by hand: NSWindowController only makes itself the window's
        // delegate on the nib-loading path, and this window is built in code, so
        // `init(window:)` leaves `delegate` nil — which silently killed the
        // full-screen toolbar auto-hide (the delegate method below was never
        // called). Safe to point at the controller: NSWindowController itself
        // implements none of NSWindowDelegate, so nothing else changes hands —
        // in particular the undo manager still comes from the window, not the
        // document.
        window.delegate = wc
        window.makeFirstResponder(editor)
        applyToolbarVisibility()
        // Before the source-mode switch below, which reads the editor's text.
        adoptPendingContent()
        // Honor the persisted source-mode preference for the editing view.
        if AppSettings.sourceMode { setViewMode(.source) }
        updateStatusBar()
    }

    @objc private func windowDidResize(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        // Save the full frame size; it's restored verbatim via setFrame on the
        // next window, so the size round-trips exactly (no title-bar/toolbar drift).
        AppSettings.lastWindowSize = window.frame.size
        // Keep the hover-outline's collapsed/expanded frame targeting the current
        // container width (its autoresizing already pins it to the right edge).
        if let containerView {
            outlinePanel?.setContainerWidth(containerView.bounds.width)
        }
    }

    /// Reapply the content-width cap in points when the window moves to a
    /// display with a different physical PPI (e.g. external monitor).
    @objc private func windowDidChangeScreen(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              let screen = window.screen else { return }
        editor?.maxContentWidthPoints = screen.cmToPoints(AppSettings.maxContentWidthCm) * zoomFactor
    }

    @objc private func windowDidExitFullScreen(_ notification: Notification) {
        applyToolbarVisibility()
    }

    // MARK: - Zoom (View ▸ Actual Size / Zoom In / Zoom Out)

    @objc func zoomIn(_ sender: Any?) { setZoom(zoomFactor + Self.zoomStep) }
    @objc func zoomOut(_ sender: Any?) { setZoom(zoomFactor - Self.zoomStep) }
    @objc func actualSize(_ sender: Any?) { setZoom(1.0) }

    /// Scales font size (standard + code) and max content width together by
    /// `factor`, off the persisted base values — never off the currently
    /// applied (possibly already-zoomed) theme, so repeated zooming doesn't
    /// compound rounding error and Actual Size always returns to the true base.
    private func setZoom(_ factor: CGFloat) {
        guard let editor else { return }
        zoomFactor = min(Self.zoomRange.upperBound, max(Self.zoomRange.lowerBound, factor))

        let base = EditorTheme.load(from: editor.themeDefaults)
        var zoomed = base
        zoomed.fontSize = base.fontSize * zoomFactor
        zoomed.monospaceFontSize = base.monospaceFontSize * zoomFactor
        editor.applyTheme(zoomed, persist: false)

        let screen = editor.window?.screen ?? NSScreen.main
        editor.maxContentWidthPoints = (screen?.cmToPoints(AppSettings.maxContentWidthCm) ?? 1000) * zoomFactor

        refreshReadView()
    }

    @objc private func editorDidChange(_ notification: Notification) {
        updateStatusBar()
        // Keep an open Read view in sync with edits (it renders a snapshot).
        refreshReadView()
        // Keep a *visible* outline current; hidden, it re-parses on next reveal.
        if let outlinePanel, !outlinePanel.isHidden {
            outlinePanel.update(outline: editor?.outlineHeadings() ?? [])
        }
    }

    @objc private func editorSelectionDidChange(_ notification: Notification) {
        updateStatusBar()
    }

    private func updateStatusBar() {
        guard let editor = editor, let statusBar = statusBar else { return }
        let text = editor.rawSource
        let nsText = text as NSString
        let wordCount = text.split { $0.isWhitespace || $0.isNewline }.count
        let charCount = text.count

        // Cursor position: 0-based character location and 1-based line number.
        let cursorOffset = editor.selectedRange().location
        let location = min(cursorOffset, nsText.length)
        let upToCursor = nsText.substring(to: location)
        let line = upToCursor.isEmpty ? 1 : upToCursor.components(separatedBy: "\n").count

        // The buffer is always LF; show the file's remembered original ending.
        statusBar.setMetrics(words: wordCount, characters: charCount,
                             location: location, line: line,
                             lineEnding: editor.originalLineEnding.displayName)
    }

    // MARK: - Reading

    override nonisolated func read(from data: Data, ofType typeName: String) throws {
        guard let contents = String(data: data, encoding: .utf8) else {
            Log.error("Read failed: \(data.count) bytes not valid UTF-8", category: .io)
            throw NSError(domain: NSOSStatusErrorDomain, code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "Could not read file as UTF-8"])
        }
        Log.info("Read \(data.count) bytes from disk", category: .io)
        pendingContent = contents
    }

    /// Moves what `read(from:)` parked in `pendingContent` into the editor.
    ///
    /// Called from `makeWindowControllers`, not only from `showWindows`: window
    /// restoration reopens a document with `display: false` and never calls
    /// `showWindows`, so hanging the load off that alone left restored — and
    /// crash-recovered — windows showing an empty buffer while the text sat
    /// unread in `pendingContent`. Saving such a window wrote that emptiness back
    /// over the file, since `data(ofType:)` serializes `editor.rawSource`.
    /// Idempotent: whichever path reaches it first does the work.
    private func adoptPendingContent() {
        guard let content = pendingContent, let editor else { return }
        editor.loadContent(content, unwrapHardWrapping: AppSettings.hardWrapLongLines)
        // Learn this document's indent from what it actually uses, overriding
        // the global style for this window only (never writes the setting).
        if AppSettings.detectIndent, let detected = EditorTextView.detectIndent(in: content) {
            editor.indentUsesTabs = detected.usesTabs
            if !detected.usesTabs { editor.indentWidth = detected.width }
        }
        pendingContent = nil
        contentPendingWarning = content
    }

    /// Called after makeWindowControllers when opening an existing file.
    override func showWindows() {
        super.showWindows()
        adoptPendingContent()
        // Deferred to here because the warning is a sheet: by the time the content
        // is adopted (in makeWindowControllers) there is no window to attach it to.
        if let content = contentPendingWarning {
            contentPendingWarning = nil
            warnIfInconsistentLineEndings(in: content)
        }
        updateStatusBar()
        // Now that `fileURL` and content are set, list this document's directory
        // in the sidebar (async — never on the open path).
        refreshSidebar()
    }

    /// Warn (once, suppressibly) when an opened file mixed line-ending styles.
    /// The buffer has already been normalized to a single style for editing.
    private func warnIfInconsistentLineEndings(in content: String) {
        guard LineEnding.isInconsistent(in: content),
              !AppSettings.suppressInconsistentLineEndingWarning,
              let window = windowControllers.first?.window else { return }

        let alert = NSAlert()
        alert.messageText = "Inconsistent Line Endings"
        alert.informativeText = "This document mixes different line endings. "
            + "It will be saved using \(editor?.originalLineEnding.displayName ?? "LF") throughout."
        alert.addButton(withTitle: "OK")
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Do not warn about inconsistent line endings"
        alert.beginSheetModal(for: window) { _ in
            if alert.suppressionButton?.state == .on {
                AppSettings.suppressInconsistentLineEndingWarning = true
            }
        }
    }

    /// Cross-file link following: scroll this document's editor to a heading
    /// once it's on screen (the content has already loaded in showWindows).
    func navigateToHeading(_ heading: String) {
        editor?.scrollToHeading(heading)
    }

    /// Writes the render pipeline's *recorded* diagnostics to the log.
    ///
    /// `EdmundRender` sits below `EdmundCore` and has no logger (see
    /// Package.swift), so `DocumentHTML` collects the assets it had to substitute
    /// and `ReadModeWebView` records why a load failed. The layer that does have a
    /// logger reports them — otherwise Read mode's degraded renders would be
    /// silent, and "the page isn't quite the document" would be unfalsifiable.
    private func reportRenderDiagnostics(for webView: ReadModeWebView?) {
        for reason in RenderOutcome.lastRunReasons {
            Log.error(reason.message, category: .render)
        }
        if let why = webView?.lastLoadFailureReason {
            Log.error("read-mode load failed: \(why)", category: .render)
        }
    }

    // MARK: - Sidebar & Outline

    /// Points the sidebar at this document's directory and refreshes the outline
    /// lazily (the outline re-parses only when its panel is revealed). Called
    /// whenever the file or its directory can change (open, save-as, toggle).
    ///
    /// The sidebar is *off by default* (opening a file no longer auto-reveals it
    /// — a fresh launch stays full-window just like before). It only lists a
    /// directory when the user has explicitly turned it on, so the open path and
    /// default launch remain untouched and instant.
    ///
    /// Whether this document has a window (and so a built view tree) yet.
    /// `NSDocument` has no such accessor — its `windowControllers` is an
    /// implicitly-unwrapped optional, and `isWindowLoaded` belongs to
    /// `NSWindowController`, not the document — so the check lives here once and
    /// both call sites use it. Nil-safe by construction: before
    /// `makeWindowControllers` runs there are no controllers to ask.
    var hasWindow: Bool { windowControllers.first?.window != nil }

    /// Re-lists this document's directory in the sidebar, if it's showing.
    private func refreshSidebar() {
        // Implicitly-unwrapped stored properties are nil until
        // `makeWindowControllers` builds the view tree, and `fileURL` can change
        // before that (see the `fileURL` override), so this has to be a no-op
        // until the window — and with it the sidebar — exists.
        guard hasWindow, let fileSidebar else { return }
        guard !fileSidebar.isHidden else { return }
        fileSidebar.showDirectory(documentDirectory)
    }

    /// Opens a file clicked in the sidebar through the same document-open path
    /// the app already uses — no new open route, so instant-open holds.
    private func openSidebarFile(_ url: URL) {
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) {
            _, _, error in
            if let error {
                Task { @MainActor in
                    NSAlert(error: error).runModal()
                }
            }
            // The newly opened document refreshes its own sidebar in showWindows.
        }
    }

    /// Toggles the sidebar (View ▸ Sidebar, or the right-edge toolbar button).
    /// Hides it or reveals it and refreshes the listing for the current file.
    /// Persisted; the scroll view is re-laid out so the editor fills the
    /// reclaimed space either way. Default is off, so toggling on is the only
    /// way the sidebar appears.
    @objc func toggleSidebar(_ sender: Any?) {
        AppSettings.sidebarVisible.toggle()
        layoutEditorArea()
        refreshSidebar()
        refreshSidebarButton()
    }

    // MARK: - Reveal in Finder

    /// Opens the folder containing this document in Finder, with the document
    /// itself selected. Unsaved (untitled) documents have no file to reveal, so
    /// the button is disabled for them rather than opening an arbitrary folder.
    @objc func revealInFinder(_ sender: Any?) {
        guard let url = fileURL else { NSSound.beep(); return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// Keeps the button enabled/disabled and its tooltip in sync with whether
    /// this document has a file on disk yet.
    private func refreshRevealInFinderButton() {
        guard let revealInFinderButton else { return }
        if let url = fileURL {
            revealInFinderButton.isEnabled = true
            revealInFinderButton.toolTip = "在访达中显示 \(url.lastPathComponent)"
        } else {
            revealInFinderButton.isEnabled = false
            revealInFinderButton.toolTip = "文档尚未保存，无法打开所在目录"
        }
    }

    /// Keeps the toolbar's sidebar toggle in sync with the persisted visibility.
    private func refreshSidebarButton() {
        guard let sidebarButton else { return }
        sidebarButton.image = NSImage(systemSymbolName: "sidebar.left",
                                      accessibilityDescription: "切换侧边栏")
        sidebarButton.toolTip = AppSettings.sidebarVisible ? "收起侧边栏" : "展开侧边栏"
        sidebarButton.contentTintColor = AppSettings.sidebarVisible
            ? .controlAccentColor : .secondaryLabelColor
    }

    /// Re-positions the sidebar and editor scroll view for the current sidebar
    /// visibility. The outline panel keeps its own right-edge geometry (collapsed
    /// strip / revealed panel), fed only the container width.
    private func layoutEditorArea() {
        guard let containerView, let scrollView, let fileSidebar, let outlinePanel else { return }
        let bounds = containerView.bounds
        let visible = AppSettings.sidebarVisible
        fileSidebar.isHidden = !visible
        fileSidebar.frame = NSRect(x: 0, y: 0,
                                   width: Self.sidebarWidth, height: bounds.height)
        scrollView.frame = NSRect(x: visible ? Self.sidebarWidth : 0, y: 0,
                                  width: max(0, bounds.width - (visible ? Self.sidebarWidth : 0)),
                                  height: bounds.height)
        outlinePanel.setContainerWidth(bounds.width)
    }

    // MARK: - Rename & Move (manual — NSDocument's built-in versions
    //         are disabled without Info.plist / .app bundle)

    /// The document's on-disk location changed (first save, Save As, or the
    /// manual rename/move below). One hook covers them all: `read(from:ofType:)`
    /// setting the URL, AppKit's own save, and the two overrides below all
    /// funnel through `fileURL` (`Hooks.fileURLDidChange` is on the NSDocument
    /// Swift overlay).
    ///
    /// Two things depend on it: the toolbar's reveal button is meaningless until
    /// there is a file, and the sidebar lists *this file's* directory, so a
    /// Save-As has to re-list it (previously only `showWindows` refreshed the
    /// sidebar, so a Save-As left it pointing at the old folder).
    ///
    /// Stated as a setter so the *assignments* can be guarded, not just the
    /// observation: `fileURL` is assigned while the document is being **read**,
    /// i.e. before `makeWindowControllers` has built the view tree (fileSidebar
    /// is still nil then), so the writes AppKit performs during a read must not
    /// reach any refresh. The guard also keeps the whole hook off the open path
    /// — reading a file touches no view; the initial refresh is done by the
    /// window setup and `showWindows()`.
    ///
    /// The refresh is a **main-actor hop**, not a direct call: `NSDocument.fileURL`
    /// is not main-actor isolated (AppKit assigns it from the thread doing the
    /// read), so `windowControllers` / `refreshSidebar()` / the toolbar button are
    /// unreachable from here — the compiler rejects it. The hop also *is* the
    /// guard: it lands after any read that is still in flight has finished
    /// building the view tree, and the methods it calls are themselves no-ops
    /// while the window isn't loaded (`hasWindow`).
    override var fileURL: URL? {
        get { super.fileURL }
        set {
            let changed = newValue != super.fileURL
            super.fileURL = newValue
            guard changed else { return }
            Task { @MainActor [weak self] in
                guard let self, self.hasWindow else { return }
                self.refreshRevealInFinderButton()
                self.refreshSidebar()
            }
        }
    }

    override func rename(_ sender: Any?) {
        guard let url = fileURL, let window = windowControllers.first?.window else { return }
        let panel = NSSavePanel()
        panel.directoryURL = url.deletingLastPathComponent()
        panel.nameFieldStringValue = url.lastPathComponent
        panel.prompt = "Rename"
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let newURL = panel.url else { return }
            do {
                try FileManager.default.moveItem(at: url, to: newURL)
                self.fileURL = newURL
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }

    override func move(_ sender: Any?) {
        guard let url = fileURL, let window = windowControllers.first?.window else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Move"
        panel.message = "Choose a new location for \"\(url.lastPathComponent)\""
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let destDir = panel.url else { return }
            let newURL = destDir.appendingPathComponent(url.lastPathComponent)
            do {
                try FileManager.default.moveItem(at: url, to: newURL)
                self.fileURL = newURL
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }

    // MARK: - View Mode (edit / reading / source)

    private func icon(for mode: EditorTextView.ViewMode) -> NSImage? {
        let name: String
        switch mode {
        // Source is a raw-text view of the same editing mode as Edit, so it
        // shares the pencil icon rather than getting a distinct glyph.
        case .edit, .source: name = "pencil"
        case .reading:       name = "book"
        }
        return NSImage(systemSymbolName: name, accessibilityDescription: label(for: mode))
    }

    private func label(for mode: EditorTextView.ViewMode) -> String {
        switch mode {
        case .edit:    return "Edit"
        case .reading: return "Read"
        case .source:  return "Source"
        }
    }

    /// Shows the active mode's icon on the button and keeps the tooltip in sync.
    private func refreshViewModeButton() {
        guard let editor else { return }
        viewModeButton?.image = icon(for: editor.viewMode)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .regular))
        viewModeButton?.toolTip = "View mode: \(label(for: editor.viewMode))"
    }

    private func setViewMode(_ mode: EditorTextView.ViewMode) {
        // Capture the Read-entry anchor BEFORE the `viewMode` setter runs: the
        // setter's full recompose defers every far-from-viewport block back to
        // base-height estimates, so a capture taken after it reads collapsed
        // geometry (~17pt/line instead of styled heights) and lands the read
        // view ~100+ lines too deep — the "viewport drifts down every toggle"
        // bug. The pre-setter geometry is exactly what's on screen.
        if mode == .reading { captureReadEntryAnchor() }
        editor.viewMode = mode
        applyViewMode(mode)
        refreshViewModeButton()
    }

    /// The Edit→Read entry position, captured by `setViewMode` while the
    /// editor's on-screen geometry is still settled, consumed by
    /// `applyViewMode(.reading)`.
    private var pendingReadEntryRestore: (line: Int, fraction: Double)?

    /// Captures the topmost visible source line (+ fraction into its block)
    /// while the scroll view is the visible view; no-op when Read mode is
    /// already showing (re-render case — the webview preserves its own scroll).
    private func captureReadEntryAnchor() {
        pendingReadEntryRestore = nil
        guard !scrollView.isHidden, let offset = editor.topmostVisibleCharacterOffset() else { return }
        let visibleLine = editor.line(forOffset: offset)
        let spans = ReadModeAnchors.topLevelBlockSpans(for: editor.rawSource)
        guard !spans.isEmpty else { return }
        let span = spans.last(where: { $0.startLine <= visibleLine }) ?? spans[0]
        // Clamped: `visibleLine` can sit on a blank line *between* blocks
        // (past `span.endLine`), which would push the raw ratio above 1. Same
        // denominator as the reverse mapping in `applyViewMode` — the two must
        // stay exact inverses in line space or every round trip drifts a line.
        let lineCount = Double(span.endLine - span.startLine + 1)
        let fraction = min(1, Double(visibleLine - span.startLine) / max(1, lineCount))
        pendingReadEntryRestore = (line: span.startLine, fraction: fraction)
        lastReadAnchorOffset = offset
    }

    /// Swaps the on-screen view for the mode: Read mode shows the rendered-HTML
    /// `ReadModeWebView`; Edit and Source stay on the editor's scroll view.
    private func applyViewMode(_ mode: EditorTextView.ViewMode) {
        guard let containerView else { return }
        if mode == .reading {
            // Entry anchor: captured by `setViewMode` before the `viewMode`
            // setter's recompose could collapse far geometry to estimates; nil
            // when Read mode was already showing (re-render case — the
            // webview's own scroll-preserving reload carries the position).
            let pendingRestore = pendingReadEntryRestore
            pendingReadEntryRestore = nil

            let read = readView ?? {
                let v = ReadModeWebView()
                v.frame = scrollView.frame
                v.autoresizingMask = [.width, .height]
                // Below the floating status bar so counts stay visible.
                containerView.addSubview(v, positioned: .below, relativeTo: statusBar)
                // Route internal navigation through the editor's link resolver
                // (which resolves against this document's directory and opens via
                // NSDocumentController) instead of navigating the webview.
                v.onOpenWikiLink = { [weak self] in self?.editor.followWikiLink($0) }
                v.onOpenInternalLink = { [weak self] in self?.editor.followLinkDestination($0) }
                // The ONLY place the Edit→Read view swap happens: the editor
                // stays on screen (and interactive) until the rendered
                // document is actually ready, so there's never a blank gap.
                // Set once, at creation — every later render (re-entry, live
                // re-render) reuses this same webview and callback.
                v.onLoadFinished = { [weak self, weak v] in
                    guard let self, self.editor.viewMode == .reading, let read = self.readView else { return }
                    self.reportRenderDiagnostics(for: v)
                    read.isHidden = false
                    self.scrollView.isHidden = true
                    self.editor.window?.makeFirstResponder(read)
                }
                readView = v
                return v
            }()

            if let pendingRestore {
                read.setPendingScrollRestore(line: pendingRestore.line, fraction: pendingRestore.fraction)
            }
            // Cache hit inside the webview (HTML unchanged) fires
            // `onLoadFinished` synchronously here → instant swap, no reload.
            read.render(markdown: editor.rawSource,
                        theme: editor.theme,
                        callouts: mergedCallouts,
                        baseURL: documentDirectory,
                        options: renderOptions)
            reportRenderDiagnostics(for: read)
        } else {
            if let read = readView, !read.isHidden {
                // While the webview is still alive, capture where the user
                // actually scrolled to in Read mode and map it back onto the
                // editor's source lines. The view swap waits for this
                // completion: swapping immediately showed the editor at its
                // stale position for a few frames before the scroll landed —
                // a visible up-then-down hop. Positioning while hidden and
                // swapping after keeps the hop off-screen; the JS round trip
                // is a few ms, and the completion fires exactly once even on
                // error, so the swap can't be dropped.
                read.readScrollPosition { [weak self] pos in
                    // Still in edit/source when this lands? A rapid toggle
                    // back into Read mode means the editor is hidden again —
                    // don't scroll it (or swap).
                    guard let self, self.editor.viewMode != .reading else { return }
                    var targetOffset: Int?
                    if let pos {
                        let spans = ReadModeAnchors.topLevelBlockSpans(for: self.editor.rawSource)
                        let span = spans.first(where: { $0.startLine == pos.line })
                            ?? spans.last(where: { $0.startLine <= pos.line })
                        if let span {
                            // Exact inverse of the entry mapping above (same
                            // `lineCount` denominator): an untouched round trip
                            // returns to the same source line instead of
                            // drifting. Clamped — fraction ≈ 1 would otherwise
                            // land on the line after the block.
                            let lineCount = Double(span.endLine - span.startLine + 1)
                            let targetLine = min(span.endLine,
                                span.startLine + Int((pos.fraction * lineCount).rounded()))
                            targetOffset = self.editor.offset(forLine: targetLine)
                        }
                    }
                    if let offset = targetOffset ?? self.lastReadAnchorOffset {
                        self.editor.scrollCharacterToTop(offset)
                    }
                    self.swapToEditor()
                }
            } else {
                swapToEditor()
            }
        }
    }

    /// Reveals the editor's scroll view (hiding any read view) and repairs
    /// TextKit 2 state: nothing else forces viewport layout/redraw when a
    /// hidden scroll view is unhidden — a click used to supply the missing
    /// event, leaving the editor blank until one arrived.
    private func swapToEditor() {
        // The inspector inspects the read view; leaving it up over the editor
        // would show a document that is no longer on screen.
        readView?.hideWebInspector(nil)
        readView?.isHidden = true
        scrollView.isHidden = false
        editor.window?.makeFirstResponder(editor)
        editor.textLayoutManager?.textViewportLayoutController.layoutViewport()
        editor.needsDisplay = true
    }

    /// Re-renders an open Read view from the editor's current source + theme.
    /// No-op unless Read mode is the active, visible view — so settings/edit
    /// broadcasts stay cheap when the user is in Edit or Source mode.
    func refreshReadView() {
        guard let read = readView, !read.isHidden, editor?.viewMode == .reading else { return }
        read.render(markdown: editor.rawSource,
                    theme: editor.theme,
                    callouts: mergedCallouts,
                    baseURL: documentDirectory,
                    options: renderOptions)
    }

    /// The opened file's directory, used to resolve relative image paths for
    /// inlining (nil for an unsaved document).
    private var documentDirectory: URL? {
        fileURL?.deletingLastPathComponent()
    }

    /// Built-in callout styles merged with the editor's user overrides, so Read
    /// mode and the PDF match exactly what the editor draws.
    private var mergedCallouts: [String: CalloutStyle] {
        var m = Callout.defaultStyles
        for (k, v) in editor.calloutStyleOverrides { m[k] = v }
        return m
    }

    /// Read-mode/export render options derived from user settings. Reuses the
    /// editor's own `maxContentWidthPoints` (already the cm setting converted via
    /// the window's screen PPI) so Read mode's column matches Edit mode's.
    private var renderOptions: ReadRenderOptions {
        ReadRenderOptions(preserveBlankLines: AppSettings.renderBlankLinesAsBreaks,
                         allowRemoteImages: !AppSettings.blockExternalImages,
                         maxContentWidthPoints: Double(editor.maxContentWidthPoints),
                         tablesBreakOutOfColumn: editor.tablesBreakOutOfColumn,
                         features: AppSettings.markdownFeatures,
                         strictLineBreaks: AppSettings.strictLineBreaks)
    }

    // MARK: - Export / Print

    @objc func exportToPDF(_ sender: Any?) {
        let name = (displayName as NSString).deletingPathExtension
        MarkdownPrinter.exportPDF(markdown: editor.rawSource,
                                  theme: editor.theme,
                                  callouts: mergedCallouts,
                                  baseURL: documentDirectory,
                                  options: renderOptions,
                                  suggestedName: name.isEmpty ? "Untitled" : name,
                                  window: windowControllers.first?.window)
    }

    @objc override func printDocument(_ sender: Any?) {
        MarkdownPrinter.print(markdown: editor.rawSource,
                              theme: editor.theme,
                              callouts: mergedCallouts,
                              baseURL: documentDirectory,
                              options: renderOptions,
                              window: windowControllers.first?.window)
    }

    /// The editing-side view: Source when source mode is on, otherwise Edit.
    /// Read is the other half of the toggle.
    private var editingMode: EditorTextView.ViewMode {
        AppSettings.sourceMode ? .source : .edit
    }

    @objc private func selectEditMode(_ sender: Any?)    { setViewMode(editingMode) }
    @objc private func selectReadingMode(_ sender: Any?) { setViewMode(.reading) }

    /// The "Show source in editor" checkbox (button menu and View menu).
    /// Persists the setting and, if we're in the editing view, swaps it to
    /// the new editing mode right away.
    @objc func toggleSourceMode(_ sender: Any?) {
        AppSettings.sourceMode.toggle()
        applySourceMode()
    }

    /// Swaps the editing view to whatever the source-mode setting now says.
    /// Called after `toggleSourceMode` flips it.
    func applySourceMode() {
        if editor.viewMode != .reading { setViewMode(editingMode) }
    }

    /// The View menu's Show/Hide Toolbar item. Goes through the setting rather
    /// than AppKit's own `toggleToolbarShown(_:)` so the menu and the
    /// Settings ▸ Edit ▸ Display checkbox can't drift apart.
    @objc func toggleToolbarShown(_ sender: Any?) {
        AppSettings.showToolbar.toggle()
        AppSettings.applyEditSettingsToOpenDocuments()
    }

    /// Shows or hides this window's toolbar per the setting.
    func applyToolbarVisibility() {
        let window = windowControllers.first?.window
        window?.toolbar?.isVisible = AppSettings.showToolbar
    }

    /// View ▸ Auto-Hide Toolbar: in full screen, slide the toolbar away with the
    /// menu bar until the pointer reaches the top of the screen.
    @objc func toggleAutoHideToolbar(_ sender: Any?) {
        AppSettings.autoHideToolbar.toggle()
        for case let document as Document in NSDocumentController.shared.documents {
            document.applyToolbarAutoHide()
        }
    }

    /// Applies the setting to a window that is *already* full screen.
    ///
    /// The presentation-option route does not work here, which is worth knowing
    /// before anyone tries it again: full screen is window-managed, so the
    /// window's own options — fixed when it entered, from the delegate method
    /// below — outrank the app's. Measured live while full screen with
    /// auto-hide on: `currentSystemPresentationOptions` reads
    /// `fullScreen|autoHideToolbar` (3072), and assigning `NSApp
    /// .presentationOptions` a set without `.autoHideToolbar` leaves it at
    /// 3072 — the flag is simply re-imposed.
    ///
    /// So show or hide the toolbar outright instead. That is the visible half
    /// of the setting; the reveal-on-pointer behaviour itself is whatever the
    /// window picked up on entry, and follows on the next one.
    func applyToolbarAutoHide() {
        guard let window = windowControllers.first?.window,
              window.styleMask.contains(.fullScreen) else { return }
        window.toolbar?.isVisible = AppSettings.showToolbar && !AppSettings.autoHideToolbar
    }

    /// Keeps the View-menu "Show Source in Editor" checkmark and the
    /// Show/Hide Toolbar title in sync with the settings.
    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggleSourceMode(_:)) {
            item.state = AppSettings.sourceMode ? .on : .off
        }
        if item.action == #selector(toggleToolbarShown(_:)) {
            item.title = AppSettings.showToolbar ? "隐藏工具栏" : "显示工具栏"
        }
        if item.action == #selector(toggleAutoHideToolbar(_:)) {
            item.state = AppSettings.autoHideToolbar ? .on : .off
            // Nothing to auto-hide with the toolbar switched off entirely.
            return AppSettings.showToolbar
        }
        if item.action == #selector(toggleSidebar(_:)) {
            item.state = AppSettings.sidebarVisible ? .on : .off
        }
        return super.validateMenuItem(item)
    }

    /// Toggle the editing view ↔ Read (the View-menu ⌘E item and the toolbar
    /// button). With source mode on the editing view is Source, so this flips
    /// Source ↔ Read; otherwise Edit ↔ Read.
    @objc func toggleViewMode(_ sender: Any?) {
        setViewMode(editor.viewMode == .reading ? editingMode : .reading)
    }

    /// "Inspect Reader" (⌥⌘I) — a semi-toggle, so one shortcut always gets you
    /// to "reading with the inspector open": from Edit (or from Read with the
    /// inspector closed) it lands in Read mode with the inspector up; pressed
    /// again in that state it closes the inspector and leaves you in Read mode.
    @objc func toggleReaderInspector(_ sender: Any?) {
        if editor.viewMode == .reading, readView?.isWebInspectorVisible == true {
            readView?.hideWebInspector(nil)
            return
        }
        if editor.viewMode != .reading { setViewMode(.reading) }
        // The read view is created (and its HTML rendered) by `setViewMode`, so
        // by here `readView` exists even on the first entry into Read mode.
        readView?.showWebInspector(nil)
    }

    /// One mode menu item: icon + title, checked when `on`.
    private func menuItem(_ title: String, _ image: NSImage?,
                          _ action: Selector, on: Bool) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.image = image
        item.state = on ? .on : .off
        return item
    }

    /// The right-click menu: Edit / Read selection, a divider, then the
    /// "Show source in editor" checkbox. Built fresh each time so state stays current.
    fileprivate func viewModeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false   // actions always fire on selection
        let inEditing = editor?.viewMode != .reading
        menu.addItem(menuItem("编辑", icon(for: .edit),
                              #selector(selectEditMode(_:)), on: inEditing))
        menu.addItem(menuItem("阅读", icon(for: .reading),
                              #selector(selectReadingMode(_:)), on: !inEditing))
        menu.addItem(.separator())
        menu.addItem(menuItem("在编辑器中显示源码", nil,
                              #selector(toggleSourceMode(_:)), on: AppSettings.sourceMode))
        return menu
    }

    // MARK: - Writing

    override func data(ofType typeName: String) throws -> Data {
        // The buffer is always LF; restore the file's original line ending on
        // write so opening, then saving, doesn't silently rewrite every line.
        //
        // A hard-wrapped file is held joined for editing, so it has to be
        // re-wrapped on the way out. Only files that arrived wrapped are
        // wrapped — `wasHardWrapped` says the join on open actually did
        // something — so saving never imposes a reflow on a document that
        // wasn't written that way. The buffer itself is untouched: no caret
        // move, no undo entry, no dirty flag.
        var normalized = editor?.rawSource ?? ""
        if let editor, editor.wasHardWrapped, AppSettings.hardWrapLongLines {
            normalized = HardWrap.wrap(normalized, features: editor.markdownFeatures,
                                       column: editor.hardWrapColumn)
        }
        let ending = editor?.originalLineEnding ?? .lf
        let text = ending == .lf
            ? normalized
            : normalized.replacingOccurrences(of: "\n", with: ending.string)
        guard let data = text.data(using: .utf8) else {
            Log.error("Save failed: could not encode \(text.count) chars as UTF-8", category: .io)
            throw NSError(domain: NSOSStatusErrorDomain, code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "Could not encode text as UTF-8"])
        }
        Log.info("Saving \(data.count) bytes (\(ending.displayName))", category: .io)
        return data
    }
}

// MARK: - Toolbar (view-mode toggle)

extension Document: NSToolbarDelegate {
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        Self.defaultFormatIDs
            + [.flexibleSpace, Self.revealInFinderItemID, Self.sidebarItemID, Self.viewModeItemID]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        // The customizable palette exposes every format command plus the layout
        // spacers and the app's fixed buttons. Users drag what they use onto the
        // visible bar; palette-only entries are never instantiated, so this costs
        // nothing on the open/秒开 path.
        [.flexibleSpace, .space, Self.revealInFinderItemID, Self.sidebarItemID, Self.viewModeItemID]
            + Self.formatToolbarCatalog.map { $0.id }
    }

    /// Builds an icon-only toolbar button that fires `action` through the
    /// responder chain (nil target), so it always targets the focused editor.
    /// Each button is sized (`sizeToFit` + explicit min size) and its item
    /// given matching `minSize`/`maxSize` — without a real size macOS treats
    /// a custom-view toolbar item as 0×0, which is why buttons couldn't be
    /// dragged in the “Customize Toolbar…” palette nor removed/added on the
    /// bar.
    private func makeFormatToolbarItem(id: NSToolbarItem.Identifier, symbol: String,
                                       label: String, tooltip: String,
                                       action: Selector) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: id)
        item.label = label
        item.paletteLabel = label
        item.toolTip = tooltip
        item.visibilityPriority = .high
        // Set `image` in addition to `view`. A custom-view NSToolbarItem is
        // draggable in the “Customize Toolbar…” palette only when it also
        // carries an `image`; with `view` alone macOS renders the palette
        // entry as a non-draggable placeholder, which is why items could be
        // seen in the panel but never dragged onto / off the bar.
        let symbolImage = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        item.image = symbolImage
        let button = NSButton(image: symbolImage ?? NSImage(),
                              target: nil, action: action)
        button.bezelStyle = .texturedRounded
        button.imagePosition = .imageOnly
        configureToolbarButtonSize(button)
        item.view = button
        item.minSize = button.frame.size
        item.maxSize = button.frame.size
        return item
    }

    /// Gives a toolbar `NSButton` a concrete frame so the owning toolbar item
    /// is draggable in the Customize Toolbar panel. Without this, macOS treats
    /// the custom view as 0×0 and the item can't be moved/removed/added.
    private func configureToolbarButtonSize(_ button: NSButton) {
        button.sizeToFit()
        var frame = button.frame
        // Ensure a sensible minimum hit target so drag/rearrange works even
        // for very slim icon-only buttons.
        frame.size.width = max(frame.size.width, 26)
        frame.size.height = max(frame.size.height, 22)
        button.frame = frame
    }

    func toolbar(_ toolbar: NSToolbar,
                 itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        // Format commands come from the data-driven catalog — one spec per
        // palette entry, instantiated only when dragged onto the bar.
        if let spec = Self.formatSpec(for: itemIdentifier) {
            return makeFormatToolbarItem(id: spec.id, symbol: spec.symbol,
                label: spec.label, tooltip: spec.tooltip, action: spec.action)
        }
        if itemIdentifier == Self.revealInFinderItemID {
            let item = NSToolbarItem(itemIdentifier: itemIdentifier)
            item.label = "所在目录"
            item.paletteLabel = "打开文件所在目录"
            item.toolTip = "在访达中显示当前文件所在的目录"
            item.visibilityPriority = .high
            // `image` as well as `view`: without it the Customize Toolbar palette
            // renders the entry as a non-draggable placeholder.
            let revealImage = NSImage(systemSymbolName: "folder",
                                      accessibilityDescription: "打开文件所在目录")
            item.image = revealImage

            let button = NSButton(image: revealImage ?? NSImage(),
                                  target: self, action: #selector(revealInFinder(_:)))
            button.bezelStyle = .texturedRounded
            button.imagePosition = .imageOnly
            configureToolbarButtonSize(button)
            revealInFinderButton = button
            item.view = button
            item.minSize = button.frame.size
            item.maxSize = button.frame.size
            refreshRevealInFinderButton()
            return item
        }
        if itemIdentifier == Self.sidebarItemID {
            let item = NSToolbarItem(itemIdentifier: itemIdentifier)
            item.label = "侧边栏"
            item.paletteLabel = "侧边栏"
            item.toolTip = "展开/收起侧边栏"
            item.visibilityPriority = .high
            // Also set `image` so the item is draggable in the Customize panel.
            let sidebarImage = NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: "侧边栏")
            item.image = sidebarImage

            let button = NSButton(image: sidebarImage ?? NSImage(),
                                  target: self, action: #selector(toggleSidebar(_:)))
            button.bezelStyle = .texturedRounded
            button.imagePosition = .imageOnly
            configureToolbarButtonSize(button)
            sidebarButton = button
            item.view = button
            item.minSize = button.frame.size
            item.maxSize = button.frame.size
            refreshSidebarButton()
            return item
        }
        guard itemIdentifier == Self.viewModeItemID else { return nil }
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        item.label = "视图模式"
        item.visibilityPriority = .high
        // Also set `image` so the item is draggable in the Customize panel.
        if let mode = editor?.viewMode { item.image = icon(for: mode) }

        // Left-click toggles the editing view ↔ Read. The right-click mode menu
        // is handled upstream in DocumentWindow.sendEvent — every view-level
        // approach (the view's `menu`, rightMouseDown, a gesture recognizer)
        // loses the secondary click to the toolbar's "Customize Toolbar…" menu.
        let button = NSButton(image: NSImage(), target: self,
                              action: #selector(toggleViewMode(_:)))
        button.bezelStyle = .texturedRounded
        button.imagePosition = .imageOnly
        configureToolbarButtonSize(button)
        viewModeButton = button
        item.view = button
        item.minSize = button.frame.size
        item.maxSize = button.frame.size
        refreshViewModeButton()
        return item
    }
}

/// Document window that intercepts a secondary (right / control) click on the
/// view-mode toolbar button and shows the mode menu itself. `sendEvent` is the
/// single funnel all window events pass through *before* the toolbar/titlebar
/// can turn the click into its own "Customize Toolbar…" context menu, so this is
/// the one place the interception reliably wins.
final class DocumentWindow: NSWindow {
    weak var viewModeButton: NSView?
    var makeViewModeMenu: (() -> NSMenu)?

    override func sendEvent(_ event: NSEvent) {
        if isSecondaryClick(event), let button = viewModeButton,
           button.bounds.contains(button.convert(event.locationInWindow, from: nil)),
           let menu = makeViewModeMenu?() {
            menu.popUp(positioning: nil,
                       at: NSPoint(x: 0, y: button.bounds.maxY + 4), in: button)
            return
        }
        super.sendEvent(event)
    }

    private func isSecondaryClick(_ event: NSEvent) -> Bool {
        switch event.type {
        case .rightMouseDown: return true
        case .leftMouseDown:  return event.modifierFlags.contains(.control)
        default:              return false
        }
    }
}

// MARK: - Document Window Controller

/// The document window's controller. Exists only to answer the full-screen
/// presentation query — `.autoHideToolbar` can only be requested from the
/// window's delegate, which `makeWindowControllers` wires to this object by
/// hand (see the note there).
final class DocumentWindowController: NSWindowController, NSWindowDelegate {
    func window(_ window: NSWindow,
                willUseFullScreenPresentationOptions proposedOptions: NSApplication.PresentationOptions)
    -> NSApplication.PresentationOptions {
        guard AppSettings.autoHideToolbar else { return proposedOptions }
        return proposedOptions.union([.autoHideToolbar])
    }
}
