import Cocoa

/// The Settings window (⌘, from the menu): everything in the menu bar menu,
/// with sliders that show the exact value where the menu offers presets.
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

        return form([
            ("Colour:", colours),
            ("Thickness:", slider(\.lineWidth, range: 1...16, step: 1, unit: "pt")),
            ("Highlighter:", slider(\.highlighterWidth, range: 8...60, step: 4, unit: "pt")),
            ("Corner radius:", slider(\.cornerRadius, range: 0...60, step: 4, unit: "pt")),
            ("Spotlight:", slider(\.spotlightRadius, range: 40...600, step: 20, unit: "pt")),
        ])
    }

    // MARK: Controls

    private func form(_ rows: [(String, NSView)]) -> NSView {
        let grid = NSGridView(views: rows.map { [NSTextField(labelWithString: $0.0), $0.1] })
        grid.translatesAutoresizingMaskIntoConstraints = false
        grid.rowSpacing = 12
        grid.columnSpacing = 10
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline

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

    /// A slider with its value beside it. Steps match the keyboard's `[ ]` and
    /// `− =` steps, so the two never disagree about where a value can land.
    private func slider(_ key: ReferenceWritableKeyPath<Prefs, CGFloat>,
                        range: ClosedRange<Double>, step: Double, unit: String) -> NSView {
        let slider = NSSlider(value: range.lowerBound, minValue: range.lowerBound,
                              maxValue: range.upperBound, target: nil, action: nil)
        slider.numberOfTickMarks = Int((range.upperBound - range.lowerBound) / step) + 1
        slider.allowsTickMarkValuesOnly = true
        slider.tickMarkPosition = .below
        slider.widthAnchor.constraint(equalToConstant: 220).isActive = true

        let value = NSTextField(labelWithString: "")
        value.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        value.widthAnchor.constraint(equalToConstant: 48).isActive = true

        let handler = ActionHandler { [prefs] in prefs[keyPath: key] = CGFloat(slider.doubleValue) }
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
