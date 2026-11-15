import AppKit

// A short-lived AppKit form. JSON goes in as one argument, JSON comes out on exit.
// No web engine, external assets, polling, database or scheduling in this process.
func emit(_ value: [String: Any]) {
    if let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]) {
        FileHandle.standardOutput.write(data)
        FileHandle.standardOutput.write(Data([10]))
    }
}
func durationSeconds(_ input: String) -> Int? {
    let value = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if value.range(of: "^[0-9]+$", options: .regularExpression) != nil {
        guard let n = Int(value), n >= 1, n <= 1440 else { return nil }
        return n * 60
    }
    let expression = try! NSRegularExpression(pattern: "([0-9]+)\\s*([hms])\\s*")
    let ns = value as NSString
    let matches = expression.matches(in: value, range: NSRange(location: 0, length: ns.length))
    var end = 0, total = 0
    var used = Set<String>()
    for match in matches {
        guard match.range.location == end, let n = Int(ns.substring(with: match.range(at: 1))), n <= 86400 else { return nil }
        let unit = ns.substring(with: match.range(at: 2))
        guard used.insert(unit).inserted else { return nil }
        total += n * (unit == "h" ? 3600 : unit == "m" ? 60 : 1)
        end = NSMaxRange(match.range)
    }
    return end == ns.length && total >= 1 && total <= 86400 ? total : nil
}

final class Form: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let config: [String: Any]
    var window: NSWindow!
    let kind = NSSegmentedControl(labels: ["Timer", "Alarm"], trackingMode: .selectOne, target: nil, action: nil)
    let titleInput = NSTextField(string: "")
    let reminder = NSTextView()
    let duration = NSTextField(string: "25m")
    let date = NSDatePicker()
    let time = NSDatePicker()
    let daily = NSButton(checkboxWithTitle: "Repeat every day", target: nil, action: nil)
    let errorLabel = NSTextField(wrappingLabelWithString: "")
    let heading = NSTextField(labelWithString: "")
    let submit = NSButton()
    var timerFields: NSStackView!
    var alarmFields: NSStackView!
    var contentStack: NSStackView!
    var finished = false
    init(_ config: [String: Any]) { self.config = config; super.init() }
    func label(_ value: String, size: CGFloat = 12) -> NSTextField {
        let v = NSTextField(labelWithString: value)
        v.font = .systemFont(ofSize: size, weight: .medium)
        v.textColor = .secondaryLabelColor
        return v
    }
    func column(_ views: [NSView], spacing: CGFloat = 8) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = spacing
        return stack
    }
    func field(_ labelText: String, _ control: NSView) -> NSStackView {
        let stack = column([label(labelText), control])
        control.translatesAutoresizingMaskIntoConstraints = false
        control.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        control.setAccessibilityLabel(labelText)
        return stack
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        installMenu()
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 700),
                          styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Atelier Time"
        window.titleVisibility = .hidden; window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false; window.delegate = self
        window.isMovableByWindowBackground = true
        let light = config["theme"] as? String == "light"
        window.appearance = NSAppearance(named: light ? .aqua : .darkAqua)
        window.backgroundColor = light ? NSColor(srgbRed: 0.969, green: 0.965, blue: 0.949, alpha: 1)
                                      : NSColor(srgbRed: 0.125, green: 0.133, blue: 0.129, alpha: 1)
        let root = window.contentView!
        let icon = NSImageView(image: NSImage(systemSymbolName: "clock", accessibilityDescription: "Time")!)
        icon.contentTintColor = NSColor(srgbRed: 0.77, green: 0.65, blue: 0.43, alpha: 1)
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 32, weight: .medium)
        heading.font = .systemFont(ofSize: 24, weight: .bold)
        kind.selectedSegment = config["kind"] as? String == "alarm" ? 1 : 0
        kind.target = self; kind.action = #selector(changeKind)
        titleInput.stringValue = config["title"] as? String ?? ""
        titleInput.placeholderString = "Give it a name"
        duration.stringValue = config["duration"] as? String ?? "25m"
        for input in [titleInput, duration] {
            input.font = .systemFont(ofSize: 15); input.controlSize = .large
            input.heightAnchor.constraint(equalToConstant: 32).isActive = true
        }
        reminder.string = config["message"] as? String ?? ""
        reminder.font = .systemFont(ofSize: 14); reminder.isRichText = false
        reminder.isAutomaticQuoteSubstitutionEnabled = false
        reminder.isAutomaticDashSubstitutionEnabled = false
        reminder.textContainerInset = NSSize(width: 8, height: 8)
        reminder.isVerticallyResizable = true; reminder.isHorizontallyResizable = false
        reminder.allowsUndo = true
        reminder.frame = NSRect(x: 0, y: 0, width: 416, height: 80)
        reminder.minSize = NSSize(width: 0, height: 80)
        reminder.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        reminder.autoresizingMask = [.width]
        reminder.textContainer?.containerSize = NSSize(width: 416, height: CGFloat.greatestFiniteMagnitude)
        reminder.textContainer?.widthTracksTextView = true
        let scroll = NSScrollView()
        scroll.borderType = .bezelBorder; scroll.hasVerticalScroller = true
        scroll.documentView = reminder
        scroll.heightAnchor.constraint(equalToConstant: 80).isActive = true
        timerFields = column([field("Duration", duration), label("25m · 90s · 1h 30m   |   Plain numbers mean minutes", size: 11)])
        date.datePickerStyle = .textFieldAndStepper; date.datePickerElements = [.yearMonthDay]
        time.datePickerStyle = .textFieldAndStepper; time.datePickerElements = [.hourMinute]
        date.locale = Locale(identifier: "en_US")
        date.calendar = Calendar(identifier: .gregorian)
        time.locale = Locale(identifier: "en_GB")
        date.dateValue = Date(); time.dateValue = Date().addingTimeInterval(3600)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        if let value = config["date"] as? String, let parsed = formatter.date(from: value) { date.dateValue = parsed }
        formatter.dateFormat = "HH:mm"
        if let value = config["time"] as? String, let parsed = formatter.date(from: value) { time.dateValue = parsed }
        date.setAccessibilityLabel("Date or first day, month/day/year"); time.setAccessibilityLabel("Time")
        let dateRow = NSStackView(views: [field("Date / first day (M/D/Y)", date), field("Time", time)])
        dateRow.orientation = .horizontal; dateRow.distribution = .fillEqually; dateRow.spacing = 16
        daily.state = config["daily"] as? Bool == true ? .on : .off
        alarmFields = column([dateRow, daily, label("Local time · Daily alarms start on or after this date", size: 11)])
        dateRow.widthAnchor.constraint(equalTo: alarmFields.widthAnchor).isActive = true
        errorLabel.font = .systemFont(ofSize: 12); errorLabel.textColor = .systemRed
        errorLabel.heightAnchor.constraint(greaterThanOrEqualToConstant: 34).isActive = true
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancelForm))
        cancel.bezelStyle = .rounded; cancel.keyEquivalent = "\u{1b}"
        submit.target = self; submit.action = #selector(submitForm); submit.bezelStyle = .rounded
        submit.keyEquivalent = "\r"; submit.controlSize = .large; cancel.controlSize = .large
        let buttons = NSStackView(views: [cancel, submit]); buttons.spacing = 12
        buttons.orientation = .horizontal; buttons.distribution = .fillEqually
        let stack = column([icon, heading, kind, field("Title", titleInput), field("Reminder", scroll),
                            timerFields, alarmFields, errorLabel, buttons], spacing: 14)
        contentStack = stack
        root.addSubview(stack); stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -32),
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 38),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -24)
        ])
        for view in stack.arrangedSubviews where view !== icon && view !== heading && view !== kind {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        changeKind()
        errorLabel.stringValue = config["error"] as? String ?? ""
        window.center(); window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.makeFirstResponder(titleInput)
    }
    @objc func changeKind() {
        let isAlarm = kind.selectedSegment == 1
        timerFields.isHidden = isAlarm; alarmFields.isHidden = !isAlarm
        let editing = config["editing"] as? Bool == true
        heading.stringValue = editing ? "Edit reminder" : isAlarm ? "Set an alarm" : "Start a timer"
        submit.title = editing ? "Save & Reschedule" : isAlarm ? "Set Alarm" : "Start Timer"
        errorLabel.stringValue = ""
        if let stack = contentStack {
            window.setContentSize(NSSize(width: 480, height: stack.fittingSize.height + 62))
        }
    }
    @objc func submitForm() {
        let isAlarm = kind.selectedSegment == 1
        let title = titleInput.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let message = reminder.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard title.unicodeScalars.count <= 80 && message.unicodeScalars.count <= 500 else {
            errorLabel.stringValue = "Use up to 80 characters for the title and 500 for the reminder."; return
        }
        if !isAlarm && durationSeconds(duration.stringValue) == nil {
            errorLabel.stringValue = "Enter 1 second to 24 hours, such as 25m, 90s or 1h 30m."; return
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        let dateText = formatter.string(from: date.dateValue)
        formatter.dateFormat = "HH:mm"
        let timeText = formatter.string(from: time.dateValue)
        if isAlarm && daily.state != .on {
            formatter.dateFormat = "yyyy-MM-dd HH:mm"
            guard let stamp = formatter.date(from: dateText + " " + timeText), stamp > Date(),
                  formatter.string(from: stamp) == dateText + " " + timeText else {
                errorLabel.stringValue = "Choose a future date and time. The selected time has passed or does not exist."; return
            }
        }
        finish(["status": "submit", "kind": isAlarm ? "alarm" : "timer",
                "title": title, "message": message, "duration": duration.stringValue,
                "date": dateText, "time": timeText, "daily": daily.state == .on])
    }
    func finish(_ result: [String: Any]) {
        if finished { return }; finished = true; emit(result); NSApp.terminate(nil)
    }
    @objc func cancelForm() { finish(["status": "cancel"]) }
    func windowShouldClose(_ sender: NSWindow) -> Bool { cancelForm(); return false }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func installMenu() {
        let menu = NSMenu()
        let appItem = NSMenuItem(); let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Close", action: #selector(cancelForm), keyEquivalent: "w").target = self
        appMenu.addItem(withTitle: "Quit", action: #selector(cancelForm), keyEquivalent: "q").target = self
        appItem.submenu = appMenu; menu.addItem(appItem)
        let editItem = NSMenuItem(); editItem.title = "Edit"; let edit = NSMenu(title: "Edit")
        for (title, selector, key) in [("Undo", "undo:", "z"), ("Cut", "cut:", "x"),
                                       ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: Selector(selector), keyEquivalent: key)
        }
        editItem.submenu = edit; menu.addItem(editItem); NSApp.mainMenu = menu
    }
}

if CommandLine.arguments.contains("--self-test") {
    // No NSApplication or desktop access in this mode.
    for (input, expected) in [("25", 1500), ("90s", 90), ("1h 30m", 5400), ("24h", 86400)] {
        precondition(durationSeconds(input) == expected)
    }
    for input in ["", "0", "-1", "1.5m", "1m1m", "25h", "1h+2m", "9999999999999999999999999"] {
        precondition(durationSeconds(input) == nil)
    }
    emit(["ok": true]); exit(0)
}
let data = CommandLine.arguments.count > 1 ? CommandLine.arguments[1].data(using: .utf8)! : Data("{}".utf8)
guard let config = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
    emit(["status": "error", "message": "Invalid form configuration"]); exit(1)
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = Form(config)
app.delegate = delegate
app.run()
