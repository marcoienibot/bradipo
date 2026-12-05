import AppKit
import BradipoCore

/// The countdown and its pause, resume, and restart controls, and in the minute before a break, its snooze control.
@MainActor
final class TimerMenuHeader: NSMenuItem, NSMenuDelegate {
    /// The row's submenu, which lists the pause's durations, as the app adds them, or for a while the lengths to snooze
    /// a break for before it starts. During a break, the menu's own item lists those.
    let pauseDurations = NSMenu()
    private let countdown = NSTextField(labelWithString: "")
    private let status = NSTextField(labelWithString: "")
    private let statusLine = NSMenuItem.sectionHeader(title: "")
    private let row = NSStackView(frame: NSRect(x: 0, y: 0, width: 204, height: 46))
    private let split = SplitButtonGroup()
    private let snooze = SplitButtonGroup()
    private let toggleShortcut: NSMenuItem
    private let restartShortcut: NSMenuItem
    private let snoozeShortcut: NSMenuItem
    private let snoozeForLength: Selector
    private weak var actionTarget: AnyObject?
    /// The timer as the last update found it, for the snooze lengths to list, and what their list is called.
    private var timer: BreakTimer?
    private var snoozeChoicesTitle = ""
    /// The names of the snooze actions that VoiceOver offers on the row.
    private var snoozeActionNames: [String] = []
    /// What the submenu lists, and whether it's open. The pause's durations are kept while it lists the snooze lengths.
    private var listedChoices = Choices.pauseDurations
    private var pauseItems: [NSMenuItem] = []
    private var choicesAreOpen = false

    /// `snoozeForLength` snoozes for the length that the chosen item holds as its tag, in seconds.
    init(target: AnyObject, togglePause: Selector, restart: Selector, snooze snoozeAction: Selector,
         snoozeForLength: Selector) {
        toggleShortcut = NSMenuItem(title: "", action: togglePause, keyEquivalent: "p")
        restartShortcut = NSMenuItem(title: "", action: restart, keyEquivalent: "r")
        snoozeShortcut = NSMenuItem(title: "", action: snoozeAction, keyEquivalent: "s")
        self.snoozeForLength = snoozeForLength
        actionTarget = target
        let menuTitle = String(bradipo: "Pause duration")
        super.init(title: menuTitle, action: nil, keyEquivalent: "")
        submenu = pauseDurations
        pauseDurations.delegate = self
        countdown.font = .monospacedDigitSystemFont(ofSize: 26, weight: .semibold)
        countdown.textColor = .labelColor

        let reset = TimerMenuButton()
        reset.bezelStyle = .circular
        for (button, shortcut) in [(split.button, toggleShortcut), (reset, restartShortcut),
                                   (snooze.button, snoozeShortcut)] {
            button.title = ""
            button.imagePosition = .imageOnly
            button.target = target
            button.action = shortcut.action
            // While tracking a popup, AppKit matches shortcuts on its menu items. The buttons show them in tooltips.
            shortcut.target = target
            shortcut.isHidden = true
            shortcut.allowsKeyEquivalentWhenHidden = true
        }
        setSymbol("arrow.counterclockwise", title: String(bradipo: "Restart Timer"), shortcut: restartShortcut, on: reset)

        split.chevron.toolTip = menuTitle
        split.chevron.setAccessibilityLabel(menuTitle)
        split.chevron.target = self
        split.chevron.action = #selector(openDurations)
        snooze.chevron.target = self
        snooze.chevron.action = #selector(openSnoozeLengths)
        snooze.isHidden = true

        // A custom menu view can inherit the Mac's direction when only bradipo uses a right-to-left language.
        row.userInterfaceLayoutDirection = NSApp.userInterfaceLayoutDirection
        split.userInterfaceLayoutDirection = row.userInterfaceLayoutDirection
        snooze.userInterfaceLayoutDirection = row.userInterfaceLayoutDirection
        row.autoresizingMask = [.width]
        row.edgeInsets = NSEdgeInsets(top: 4, left: 14, bottom: 2, right: 12)
        row.spacing = 8
        row.setViews([countdown], in: .leading)
        // The views of the trailing side keep to the trailing edge, so the snooze control comes in on the leading
        // side of the others without moving them.
        row.setViews([snooze, split, reset], in: .trailing)
        view = row

        // A section header's small, dim text is hard to read for information such as the end of a pause. The menu's
        // text size keeps it readable, and the secondary color of the items' subtitles shows it isn't an action.
        let statusRow = NSStackView()
        statusRow.userInterfaceLayoutDirection = row.userInterfaceLayoutDirection
        statusRow.autoresizingMask = [.width]
        statusRow.edgeInsets = NSEdgeInsets(top: 0, left: 14, bottom: 4, right: 14)
        status.textColor = .secondaryLabelColor
        statusRow.setViews([status], in: .leading)
        statusLine.view = statusRow
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func add(to menu: NSMenu) {
        menu.addItem(self)
        menu.addItem(toggleShortcut)
        menu.addItem(restartShortcut)
        menu.addItem(snoozeShortcut)
        menu.addItem(statusLine)
    }

    // A native submenu opens automatically on hovering anywhere in its item's frame. During pointer
    // tracking let the buttons handle the row instead. AppKit queries the item again for a key,
    // so the submenu also opens with Right (Left in RTL) after the pointer has highlighted the header.
    override var submenu: NSMenu? {
        get {
            if Thread.isMainThread, MainActor.assumeIsolated({ [split] in split.suppressesSubmenu }) { return nil }
            return super.submenu
        }
        set { super.submenu = newValue }
    }

    func willHighlight(_ highlighted: Bool) {
        split.showsMenuFocus = highlighted && NSApp.currentEvent?.type == .keyDown
        if !highlighted { split.presentingChoices = false }
    }

    func menuWillOpen(_ menu: NSMenu) {
        choicesAreOpen = true
    }

    func menuDidClose(_ menu: NSMenu) {
        choicesAreOpen = false
        // The keyboard opens the submenu without asking for its items again, so it lists the pause's durations as it
        // closes. The snooze control's chevron lists the snooze lengths as it opens it.
        list(.pauseDurations)
        // A submenu opened by mouse can return keyboard focus to the header when the user presses Left.
        split.presentingChoices = false
        let event = NSApp.currentEvent?.type
        if self.menu?.highlightedItem === self, event == .keyDown || event == .keyUp {
            split.showsMenuFocus = true
        }
    }

    @objc private func openDurations() {
        guard view?.window != nil else { return }
        _ = show(.pauseDurations)
    }

    @objc private func openSnoozeLengths() {
        guard view?.window != nil else { return }
        _ = show(.snoozeLengths)
    }

    /// Opens the submenu with `wanted` in it, or lists them in it if it's open, as a chevron does while the other
    /// chevron's choices are open. A custom view's item can have one submenu, and only a submenu opens in the menu's
    /// tracking.
    private func show(_ wanted: Choices) -> Bool {
        guard isEnabled else { return false }
        // The snooze lengths are listed afresh each time they open, and not with each update, which comes every second
        // while they're open: an item made again under the pointer could lose its highlight.
        list(wanted, afresh: !choicesAreOpen)
        if choicesAreOpen { return true }
        split.presentingChoices = true
        // AppKit selects the first choice in the same tracking session. It returns false for this
        // custom-view item even when it opens the submenu.
        _ = super.accessibilityPerformPress()
        return true
    }

    private func list(_ wanted: Choices, afresh: Bool = false) {
        guard wanted != listedChoices || afresh && wanted == .snoozeLengths else { return }
        if listedChoices == .pauseDurations { pauseItems = pauseDurations.items }
        pauseDurations.removeAllItems()
        switch wanted {
        case .pauseDurations:
            pauseItems.forEach(pauseDurations.addItem)
        case .snoozeLengths:
            pauseDurations.addItem(.sectionHeader(title: snoozeChoicesTitle))
            if let timer, let actionTarget {
                pauseDurations.addSnoozeLengths(of: timer, action: snoozeForLength, target: actionTarget)
            }
        }
        listedChoices = wanted
    }

    /// VoiceOver's press of the row and its Show Menu open the pause's durations.
    override func accessibilityPerformShowMenu() -> Bool {
        guard Thread.isMainThread else { return false }
        // Only ever used on the main thread, as just checked.
        nonisolated(unsafe) let item = self
        return MainActor.assumeIsolated { item.show(.pauseDurations) }
    }

    override func accessibilityPerformPress() -> Bool {
        accessibilityPerformShowMenu()
    }

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if selector == #selector(accessibilityPerformShowMenu) || selector == #selector(accessibilityPerformPress) {
            return isEnabled
        }
        return super.isAccessibilitySelectorAllowed(selector)
    }

    func update(timer: BreakTimer, text: StatusText) {
        countdown.stringValue = timer.formattedRemainingTime
        // The first break action names the upcoming break. Keep the extra row for breaks, snoozes and holds.
        let hideStatus = timer.phase == .working && timer.pauseReason == nil && !timer.isSnoozed
        if !hideStatus, status.stringValue != text.statusLine {
            status.stringValue = text.statusLine
            statusLine.title = text.statusLine
            // A long translated status can be wider than every command in the menu.
            statusLine.view?.setFrameSize(NSSize(width: ceil(status.intrinsicContentSize.width) + 28,
                                                 height: ceil(status.intrinsicContentSize.height) + 4))
        }
        if statusLine.isHidden != hideStatus { statusLine.isHidden = hideStatus }
        countdown.setAccessibilityLabel(text.accessibilityLabel)
        setAccessibilityHelp(text.accessibilityLabel)
        let paused = timer.isManuallyPaused
        let action = String(bradipo: paused ? "Resume Reminders" : "Pause Reminders")
        if toggleShortcut.title != action {
            setSymbol(paused ? "play.fill" : "pause.fill", title: action, shortcut: toggleShortcut, on: split.button)
        }
        let canPause = timer.phase == .working
        if isEnabled != canPause {
            isEnabled = canPause
            split.showsMenuFocus = false
        }
        split.button.isEnabled = canPause
        split.chevron.isEnabled = canPause
        toggleShortcut.isEnabled = canPause
        updateSnooze(timer: timer, text: text)
    }

    /// In the minute before a break, the row offers to snooze it, as the menu's snooze items do during a break. The
    /// button snoozes for the snooze length set, as `BreakTimer.canSnooze` allows, and the chevron lists the
    /// `BreakTimer.snoozeChoices`, which can be longer lengths alone.
    private func updateSnooze(timer: BreakTimer, text: StatusText) {
        self.timer = timer
        let offered = timer.phase == .working && (timer.canSnooze || timer.hasSnoozeChoice)
        if snooze.isHidden == offered { snooze.isHidden = !offered }
        snooze.button.isEnabled = timer.canSnooze
        snoozeShortcut.isEnabled = offered && timer.canSnooze
        let detail = timer.canSnooze ? text.snoozeActionSubtitle : nil
        if snoozeShortcut.title != text.snoozeActionTitle || snooze.button.accessibilityHelp() != detail {
            setSymbol("zzz", title: text.snoozeActionTitle, detail: detail, shortcut: snoozeShortcut, on: snooze.button)
        }
        if snoozeChoicesTitle != text.snoozeChoicesTitle {
            snoozeChoicesTitle = text.snoozeChoicesTitle
            snooze.chevron.toolTip = snoozeChoicesTitle
            snooze.chevron.setAccessibilityLabel(snoozeChoicesTitle)
        }
        // VoiceOver reaches the row as one menu item, which opens the pause's durations, and not the buttons in it. So
        // the item offers the snooze button and its chevron among its actions too.
        var actions: [NSAccessibilityCustomAction] = []
        if offered, timer.canSnooze {
            actions.append(NSAccessibilityCustomAction(name: text.snoozeActionTitle) { [weak self] in
                self?.snooze.button.performClick(nil)
                return true
            })
        }
        if offered {
            actions.append(NSAccessibilityCustomAction(name: snoozeChoicesTitle) { [weak self] in
                self?.openSnoozeLengths()
                return true
            })
        }
        if snoozeActionNames != actions.map(\.name) {
            snoozeActionNames = actions.map(\.name)
            setAccessibilityCustomActions(actions.isEmpty ? nil : actions)
        }
        // The row keeps room for the snooze control while it's hidden, so the menu doesn't widen as it comes in.
        let width = ceil(row.fittingSize.width) + (snooze.isHidden ? SplitButtonGroup.width + row.spacing : 0)
        if row.frame.width < width { row.setFrameSize(NSSize(width: width, height: row.frame.height)) }
    }

    /// `detail` goes under the title in the tooltip, as a menu item's subtitle does, and VoiceOver reads it as help.
    private func setSymbol(_ symbol: String, title: String, detail: String? = nil, shortcut: NSMenuItem,
                           on button: NSButton) {
        shortcut.title = title
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        let toolTip = "\(title) (⌘\(shortcut.keyEquivalent.uppercased()))"
        button.toolTip = detail.map { "\(toolTip)\n\($0)" } ?? toolTip
        button.setAccessibilityLabel(title)
        button.setAccessibilityHelp(detail)
    }
}

private enum Choices {
    case pauseDurations, snoozeLengths
}

/// A button and a chevron that opens its choices, in one rounded control: pausing and its durations, and snoozing and
/// its lengths. The pause control's also decides whether the row's submenu opens for the pointer.
private final class SplitButtonGroup: NSStackView {
    static let width: CGFloat = 51
    let button = TimerMenuButton()
    let chevron = TimerMenuButton()

    init() {
        super.init(frame: .zero)
        for button in [button, chevron] {
            button.title = ""
            button.imagePosition = .imageOnly
            button.isBordered = false
        }
        chevron.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)
        chevron.symbolConfiguration = .init(pointSize: 10, weight: .semibold)
        chevron.setAccessibilityRole(.menuButton)
        let divider = NSBox()
        divider.boxType = .separator
        divider.setAccessibilityElement(false)
        spacing = 0
        setViews([button, divider, chevron], in: .leading)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.width),
            heightAnchor.constraint(equalToConstant: 24),
            button.widthAnchor.constraint(equalToConstant: 28),
            chevron.widthAnchor.constraint(equalToConstant: 22),
            button.heightAnchor.constraint(equalTo: heightAnchor),
            chevron.heightAnchor.constraint(equalTo: heightAnchor),
            divider.widthAnchor.constraint(equalToConstant: 1),
            divider.heightAnchor.constraint(equalToConstant: 14),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    var presentingChoices = false
    var suppressesSubmenu: Bool {
        guard !presentingChoices, window != nil else { return false }
        switch NSApp.currentEvent?.type {
        case .mouseMoved, .mouseEntered, .leftMouseDown, .leftMouseDragged, .rightMouseDown, .rightMouseDragged:
            return true
        default: return false
        }
    }

    var showsMenuFocus = false {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: bounds.height / 2,
                                yRadius: bounds.height / 2)
        NSColor.quaternaryLabelColor.setFill()
        path.fill()
        if showsMenuFocus {
            NSColor.keyboardFocusIndicatorColor.setStroke()
            path.lineWidth = 2
            path.stroke()
        }
        super.draw(dirtyRect)
    }
}

/// A press begun on the status item reaches a button by dragging, without sending it a mouse-down.
private final class TimerMenuButton: NSButton {
    override func mouseUp(with event: NSEvent) {
        guard isEnabled, bounds.contains(convert(event.locationInWindow, from: nil)) else {
            super.mouseUp(with: event)
            return
        }
        // NSButton tracks an ordinary click inside mouseDown. On a drag from the status item, let AppKit
        // finish the release and clear the row highlight before the chevron opens its submenu.
        perform(#selector(performClick(_:)), with: nil, afterDelay: 0, inModes: [.eventTracking, .default])
    }
}
