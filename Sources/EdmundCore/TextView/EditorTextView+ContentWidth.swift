import AppKit

// MARK: - Content width (centered reading column)
//
// The text column has a physical maximum width (set in cm in Settings and
// converted to points using the display's real PPI). Windows wider than the
// cap get symmetric side margins that center the column; narrower windows
// fill edge-to-edge as usual. This is CSS `max-width` semantics: the cap is
// an absolute physical size, not a fraction of the window or the screen, so
// the column doesn't widen when you make the window bigger.

extension EditorTextView {

    /// Padding applied on each side of the text column at all window sizes.
    static let contentBaseInset: CGFloat = 24

    /// Padding above the first line and below the last one, outside typewriter
    /// scroll. `Document` seeds the text view with this value.
    public static let contentBaseVerticalInset: CGFloat = 18

    /// Reserves scrolling room past the document's ends: half a viewport below
    /// the last line always (so the line being written is never pinned to the
    /// window's bottom edge), and half a viewport above the first line while
    /// typewriter scroll is on (so the opening screenful can reach center).
    ///
    /// The room is bought as document-view height — `textContainerInset` grows
    /// the frame by twice its height, and `textContainerOrigin` (overridden)
    /// decides how that space splits between the ends. It is deliberately NOT
    /// `NSScrollView.contentInsets`: AppKit restricts hit-testing to the
    /// content area, i.e. the scroll view's frame *minus* its insets, so
    /// reserving half a viewport at each end left a zero-height live area and
    /// the whole window stopped responding to clicks. Padding inside the
    /// document view keeps every point of the window inside the text view,
    /// where a click in the blank band lands on the nearest character.
    ///
    /// The find bar adds its height on top via `additionalTopInset`.
    public func updateScrollOverscroll() {
        guard let scrollView = enclosingScrollView else { return }
        let clipHeight = scrollView.contentView.bounds.height
        guard clipHeight > 0 else { return }
        // Never reserve scroll room above the first line — typewriter centering
        // still works once there is content above the caret, but the document
        // always opens flush at the top like any other editor. (The old
        // `clipHeight / 2` top pad put a blank band above the first line on
        // every document and was mistaken for a bug.)
        let top = additionalTopInset
        let bottom = clipHeight / 2
        guard abs(top - overscrollTopPad) > 0.5
                || abs(bottom - overscrollBottomPad) > 0.5 else { return }
        let base = textContainerInset.height - (overscrollTopPad + overscrollBottomPad) / 2
        let shift = top - overscrollTopPad
        overscrollTopPad = top
        overscrollBottomPad = bottom
        textContainerInset = NSSize(width: textContainerInset.width,
                                    height: base + (top + bottom) / 2)
        // The frame follows the inset only on an explicit `sizeToFit` — until
        // then the scroll range still reflects the old padding, and the first
        // centering after a toggle would clamp against it.
        sizeToFit()
        // The text just moved down by `shift` in document coordinates; follow
        // it so the reader keeps looking at the same line.
        let origin = scrollView.contentView.bounds.origin
        let y = clampedScrollY(origin.y + shift)
        guard abs(y - origin.y) > 0.5 else { return }
        scrollView.contentView.scroll(to: NSPoint(x: origin.x, y: y))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    /// `updateScrollOverscroll` on the next run-loop hop. It resizes the text
    /// view, which must not happen from inside the layout pass `setFrameSize`
    /// runs in.
    func scheduleOverscrollUpdate() {
        guard enclosingScrollView != nil, !overscrollUpdateScheduled else { return }
        overscrollUpdateScheduled = true
        RunLoop.main.perform { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.overscrollUpdateScheduled = false
                self.updateScrollOverscroll()
            }
        }
    }

    /// The symmetric horizontal inset for a given view width and max-column width.
    /// `maxContentWidth == .greatestFiniteMagnitude` → base inset only (fills the window).
    /// When the window is too narrow to fit `maxContentWidth`, the column also fills.
    public static func horizontalInset(viewWidth: CGFloat, maxContentWidth: CGFloat) -> CGFloat {
        let available = viewWidth - 2 * contentBaseInset
        guard available > maxContentWidth else { return contentBaseInset }
        return contentBaseInset + (available - maxContentWidth) / 2
    }

    /// Recomputes the horizontal text inset from the current bounds + max-column cap,
    /// preserving the vertical inset. Usually no recompose — only the inset
    /// changes and TextKit 2 reflows wrapped text on its own. The exceptions
    /// are blocks whose geometry is baked into styled attributes at render
    /// time: tables (column widths are clamped to the line width and each cell
    /// is kern-padded to its column) and image overlays (scaled to fit the
    /// column). Those are restyled when the *usable line width* changes — see
    /// `scheduleContentWidthUpdate`.
    public func updateContentInset() {
        let target = tablesBreakOutOfColumn
            ? Self.contentBaseInset
            : Self.horizontalInset(viewWidth: bounds.width,
                                   maxContentWidth: maxContentWidthPoints)
        let widthChanged = abs(textContainerInset.width - target) > 0.5
        if widthChanged {
            textContainerInset = NSSize(width: target, height: textContainerInset.height)
        }
        // Tracks the clip height, so it has to be rechecked on every resize —
        // but scheduled, for the same reason as the ruler below: this runs
        // inside `setFrameSize`, and the overscroll pass resizes the view.
        scheduleOverscrollUpdate()
        // This margin is where the line numbers live, so resizing it can push
        // them out to the window-edge gutter or bring them back beside the text.
        // Checked even when the inset held steady: the document's digit count
        // grows on its own, and this is the cheapest place that sees both.
        // Scheduled rather than applied — this runs inside `setFrameSize`, and
        // re-tiling the scroll view from inside its own layout is a crash.
        scheduleLineNumberPlacementUpdate()
        // The inset can hold steady while the usable line width still changes
        // (a window narrower than the column cap always uses the base inset).
        // Tables bake their column widths in at style time, so check the real
        // width, not the inset.
        scheduleContentWidthUpdate(coalesced: inLiveResize)
    }

    /// Restyles width-dependent blocks outside `setFrameSize`. A live drag
    /// coalesces on a common-mode timer (capped at ~30 Hz so layout and drawing
    /// get time between restyles); a one-off change (zoom, column-width
    /// setting, a programmatic frame set) takes the next run-loop hop, which
    /// still lands before the frame draws.
    func scheduleContentWidthUpdate(coalesced: Bool = true) {
        guard !contentWidthUpdateScheduled else { return }
        contentWidthUpdateScheduled = true
        let fire: @Sendable () -> Void = { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.contentWidthUpdateScheduled = false
                self.updateContentWidths()
            }
        }
        guard coalesced else { RunLoop.main.perform(fire); return }
        RunLoop.main.add(Timer(timeInterval: 1.0 / 30, repeats: false) { _ in fire() },
                         forMode: .common)
    }

    /// Restyles tables and images when the usable line width actually changed.
    ///
    /// A table is styled for the line width it had at the time: column widths
    /// are clamped to `availableContentWidth` (`distributeColumnWidths`) and
    /// every cell is kern-padded out to its column. A row styled for a wider
    /// line and then laid out narrower (window pulled in, sidebar toggled,
    /// zoom, the window's frame restored after the first style) no longer fits
    /// the container, so TextKit 2 force-wraps the paragraph: the trailing
    /// columns drop onto a second line inside the same row and draw over the
    /// row's text — the "table overlaps / text stacks" garbling. Restyling on
    /// a real width change keeps every row inside its line.
    func updateContentWidths() {
        let width = availableContentWidth
        guard width > 0 else { return }
        let margin = proseColumnMargin
        let proseMarginChanged = abs(margin - lastStyledProseMargin) > 0.5
        if let previous = lastStyledContentWidth, abs(width - previous) <= 0.5,
           !proseMarginChanged { return }
        // Marked text can leave storage ahead of the block model. Keep the
        // width pending until composition commits, without touching attributes.
        guard !isUpdating, !hasMarkedText(),
              (textStorage as? EditorTextStorage)?.pendingEdit == nil else {
            scheduleContentWidthUpdate()
            return
        }
        lastStyledContentWidth = width
        lastStyledProseMargin = margin
        // Prose margins live in baked paragraph styles, so a margin change
        // restyles every block; otherwise only width-dependent blocks need it.
        let dirty = proseMarginChanged
            ? IndexSet(blocks.indices)
            : IndexSet(blocks.indices.filter {
                blocks[$0].kind == .table || blocks[$0].content.contains("![")
            })
        guard !dirty.isEmpty else { return }
        preservingViewportAnchor {
            // `settingSelection: false`: a resize must not collapse the user's
            // selection to a caret — the attributes change, not the selection.
            recomposeDirty(dirty, cursorInRaw: currentCursorInRaw())
        }
    }

    /// Recompute the centered inset as the view width changes (window resize).
    public override func setFrameSize(_ newSize: NSSize) {
        // A document shorter than the window still has to cover it: the area
        // below a short text view belongs to the clip view, which swallows
        // clicks instead of putting the caret on the nearest character.
        var size = newSize
        if let clipHeight = enclosingScrollView?.contentView.bounds.height {
            size.height = max(size.height, clipHeight)
        }
        super.setFrameSize(size)
        updateContentInset()
    }

}
