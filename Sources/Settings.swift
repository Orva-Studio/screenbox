import Cocoa

/// The Settings window (⌘, from the menu): everything in the menu bar menu,
/// with sliders that show the exact value where the menu offers presets, and
/// a preview that redraws as they move.
///
/// Controls write straight to `Prefs`, and `sync()` reads every control back
/// from it. Setting a control's value programmatically doesn't fire its
/// action, so syncing never writes back.
final class SettingsWindow: NSWindow {
    private let prefs = Prefs.shared
    private var syncs: [() -> Void] = []

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 300),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        title = "ScreenBox Settings"
        isReleasedWhenClosed = false // the app delegate keeps and reuses one

        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        tabs.addTabViewItem(tab("General", symbol: "gearshape", view: generalTab()))
        tabs.addTabViewItem(tab("Drawing", symbol: "pencil.tip", view: drawingTab()))
        contentViewController = tabs

        sync()
    }

    /// Brings every control in line with `Prefs`, for changes made elsewhere
    /// (the menu, or a key pressed while drawing).
    func sync() {
        syncs.forEach { $0() }
    }

    // MARK: Tabs

    private func tab(_ label: String, symbol: String, view: NSView) -> NSTabViewItem {
        let controller = NSViewController()
        controller.view = view
        // The tab controller resizes the window to this on each switch; without
        // it every tab gets the tallest one's height and its rows spread apart.
        controller.preferredContentSize = view.fittingSize
        let item = NSTabViewItem(viewController: controller)
        item.label = label
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        return item
    }

    private func generalTab() -> NSView {
        let speeds = NSPopUpButton()
        speeds.addItems(withTitles: Prefs.speedChoices.map(\.0))
        bind(speeds, read: { [prefs] in
            Prefs.speedChoices.firstIndex { $0.1 == prefs.holdDuration && $0.2 == prefs.fadeDuration } ?? -1
        }, write: { [prefs] index in
            let choice = Prefs.speedChoices[index]
            prefs.holdDuration = choice.1
            prefs.fadeDuration = choice.2
        })

        return form([
            ("Marks:", checkbox("Fade out on their own", \.autoFade)),
            ("Fade speed:", speeds),
            ("Cursor:", checkbox("Keep the normal cursor while drawing", \.keepNormalCursor)),
            ("Toolbar:", checkbox("Show the toolbar while drawing", \.showToolbar)),
        ])
    }

    private func drawingTab() -> NSView {
        let colours = NSPopUpButton()
        for entry in Prefs.palette {
            colours.addItem(withTitle: entry.name)
            colours.lastItem?.image = swatch(entry.color)
        }
        bind(colours, read: { [prefs] in prefs.colorIndex },
             write: { [prefs] in prefs.colorIndex = $0 })

        let preview = DrawingPreview()
        syncs.append { preview.needsDisplay = true }

        return form([
            ("", preview),
            ("Colour:", colours),
            ("Thickness:", slider(\.lineWidth, range: 1...16, step: 1, unit: "pt")),
            ("Highlighter:", slider(\.highlighterWidth, range: 8...60, step: 4, unit: "pt")),
            ("Corner radius:", slider(\.cornerRadius, range: 0...60, step: 4, unit: "pt")),
            ("Spotlight:", slider(\.spotlightRadius, range: 40...600, step: 20, unit: "pt")),
        ])
    }

    // MARK: Controls

    private func form(_ rows: [(String, NSView)]) -> NSView {
        let grid = NSGridView(views: rows.map {
            $0.0.isEmpty ? [$0.1, NSGridCell.emptyContentView] : [NSTextField(labelWithString: $0.0), $0.1]
        })
        grid.translatesAutoresizingMaskIntoConstraints = false
        grid.rowSpacing = 12
        grid.columnSpacing = 10
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        // A row with no label (the drawing preview) spans the whole width.
        for (index, row) in rows.enumerated() where row.0.isEmpty {
            let gridRow = grid.row(at: index)
            gridRow.mergeCells(in: NSRange(location: 0, length: 2))
            gridRow.cell(at: 0).xPlacement = .center
            gridRow.bottomPadding = 8
        }

        let view = NSView()
        view.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: view.topAnchor, constant: 24),
            grid.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -24),
            grid.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 30),
            grid.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -30),
            view.widthAnchor.constraint(greaterThanOrEqualToConstant: 460),
        ])
        return view
    }

    private func checkbox(_ title: String, _ key: ReferenceWritableKeyPath<Prefs, Bool>) -> NSButton {
        let box = NSButton(checkboxWithTitle: title, target: nil, action: nil)
        let handler = ActionHandler { [prefs] in prefs[keyPath: key] = box.state == .on }
        box.target = handler
        box.action = #selector(ActionHandler.fire)
        handlers.append(handler)
        syncs.append { [prefs] in box.state = prefs[keyPath: key] ? .on : .off }
        return box
    }

    private func bind(_ popup: NSPopUpButton, read: @escaping () -> Int, write: @escaping (Int) -> Void) {
        let handler = ActionHandler { if popup.indexOfSelectedItem >= 0 { write(popup.indexOfSelectedItem) } }
        popup.target = handler
        popup.action = #selector(ActionHandler.fire)
        handlers.append(handler)
        syncs.append { popup.selectItem(at: read()) }
    }

    /// A slider with its value beside it. Dragging steps match the keyboard's
    /// `[ ]` and `− =` steps.
    private func slider(_ key: ReferenceWritableKeyPath<Prefs, CGFloat>,
                        range: ClosedRange<Double>, step: Double, unit: String) -> NSView {
        let slider = NSSlider(value: range.lowerBound, minValue: range.lowerBound,
                              maxValue: range.upperBound, target: nil, action: nil)
        slider.numberOfTickMarks = Int((range.upperBound - range.lowerBound) / step) + 1
        // Not tick-only: the menu's presets (an 18pt highlighter, a 110pt
        // spotlight) fall between ticks, and the knob has to show them where
        // they are. Dragging rounds to the step instead.
        slider.allowsTickMarkValuesOnly = false
        slider.isContinuous = true // the preview follows the knob, not just the release
        slider.tickMarkPosition = .below
        slider.widthAnchor.constraint(equalToConstant: 220).isActive = true

        let value = NSTextField(labelWithString: "")
        value.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        value.widthAnchor.constraint(equalToConstant: 48).isActive = true

        let handler = ActionHandler { [prefs] in
            let stepped = range.lowerBound + ((slider.doubleValue - range.lowerBound) / step).rounded() * step
            prefs[keyPath: key] = CGFloat(stepped)
        }
        slider.target = handler
        slider.action = #selector(ActionHandler.fire)
        handlers.append(handler)
        syncs.append { [prefs] in
            slider.doubleValue = Double(prefs[keyPath: key])
            value.stringValue = "\(Int(prefs[keyPath: key])) \(unit)"
        }

        let row = NSStackView(views: [slider, value])
        row.spacing = 10
        return row
    }

    private func swatch(_ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            color.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3).fill()
            return true
        }
    }

    /// Controls hold their targets weakly, so the closures live here.
    private var handlers: [ActionHandler] = []
}

private final class ActionHandler: NSObject {
    private let action: () -> Void
    init(_ action: @escaping () -> Void) { self.action = action }
    @objc func fire() { action() }
}

/// Live samples of the Drawing settings, redrawn as the sliders move: a box,
/// a highlighter stroke over some text, and the spotlight. Box and
/// highlighter are drawn at real size with `Mark`, so they look exactly as
/// they will on screen.
private final class DrawingPreview: NSView {
    private let prefs = Prefs.shared
    /// A whole screen won't fit, so the spotlight sample is a quarter-size one.
    private let spotlightScale: CGFloat = 0.25

    override var intrinsicContentSize: NSSize { NSSize(width: 420, height: 130) }

    override func draw(_ dirtyRect: NSRect) {
        let gap: CGFloat = 10
        let width = (bounds.width - gap * 2) / 3
        let panels = (0..<3).map {
            NSRect(x: CGFloat($0) * (width + gap), y: 0, width: width, height: bounds.height)
        }
        drawBox(in: panels[0])
        drawHighlighter(in: panels[1])
        drawSpotlight(in: panels[2])
    }

    /// A light "page" for each sample, since marks are made over other apps
    /// rather than over this window's own background.
    private func page(_ rect: NSRect) -> NSBezierPath {
        let path = NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8)
        NSColor(white: 0.97, alpha: 1).setFill()
        path.fill()
        NSColor(white: 0, alpha: 0.12).setStroke()
        path.lineWidth = 1
        path.stroke()
        return path
    }

    private func textLines(in rect: NSRect, widths: [CGFloat]) -> [NSRect] {
        let top = rect.maxY - 26
        return widths.enumerated().map { index, fraction in
            NSRect(x: rect.minX + 16, y: top - CGFloat(index) * 22,
                   width: (rect.width - 32) * fraction, height: 8)
        }
    }

    private func fill(_ lines: [NSRect]) {
        NSColor(white: 0.78, alpha: 1).setFill()
        lines.forEach { NSBezierPath(roundedRect: $0, xRadius: 4, yRadius: 4).fill() }
    }

    private func drawBox(in rect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        page(rect).addClip()
        let box = rect.insetBy(dx: 22, dy: 26)
        var mark = Mark(tool: .rectangle, color: prefs.color, lineWidth: prefs.lineWidth,
                        highlighterWidth: prefs.highlighterWidth, cornerRadius: prefs.cornerRadius)
        mark.start = NSPoint(x: box.minX, y: box.minY)
        mark.end = NSPoint(x: box.maxX, y: box.maxY)
        mark.draw(opacity: 1)
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawHighlighter(in rect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        page(rect).addClip()
        let lines = textLines(in: rect, widths: [0.9, 0.7, 0.85, 0.5])
        fill(lines)
        let line = lines[1]
        var mark = Mark(tool: .highlighter, color: prefs.color, lineWidth: prefs.lineWidth,
                        highlighterWidth: prefs.highlighterWidth, cornerRadius: prefs.cornerRadius)
        mark.points = [NSPoint(x: line.minX, y: line.midY), NSPoint(x: line.minX + (rect.width - 32) * 0.8, y: line.midY)]
        mark.start = mark.points[0]
        mark.end = mark.points[1]
        mark.draw(opacity: 1)
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawSpotlight(in rect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        page(rect).addClip()
        fill(textLines(in: rect, widths: [0.9, 0.7, 0.85, 0.5]))

        // Same shape as the overlay's spotlight: flat dim beyond a soft edge.
        let dim = NSColor.black.withAlphaComponent(0.55)
        let centre = NSPoint(x: rect.midX, y: rect.midY)
        let inner = prefs.spotlightRadius * spotlightScale
        let outer = inner * 1.25
        let beyond = NSBezierPath(rect: rect)
        beyond.append(NSBezierPath(ovalIn: NSRect(x: centre.x - outer, y: centre.y - outer,
                                                  width: outer * 2, height: outer * 2)))
        beyond.windingRule = .evenOdd
        dim.setFill()
        beyond.fill()
        NSGradient(colors: [.clear, dim])?
            .draw(fromCenter: centre, radius: inner, toCenter: centre, radius: outer, options: [])
        NSGraphicsContext.restoreGraphicsState()
    }
}
