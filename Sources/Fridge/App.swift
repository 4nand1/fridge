import SwiftUI

final class Stage: ObservableObject { @Published var ageing = 1.0; @Published var door = 1.0 }

struct Root: View {
    let fridge: Fridge
    @ObservedObject var stage: Stage
    var body: some View { FridgeView(fridge: fridge, door: stage.door, ageing: stage.ageing) }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let popover = NSPopover()
    private let fridge = Fridge()
    private let stage = Stage()
    private var watching: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        popover.behavior = .transient
        popover.delegate = self
        popover.contentViewController = NSHostingController(rootView: Root(fridge: fridge, stage: stage))
        popover.contentSize = FridgeView.size
        item.button?.target = self
        item.button?.action = #selector(toggle)
        watching = fridge.objectWillChange.sink { [weak self] in DispatchQueue.main.async { self?.changed() } }
        label()
        // A mouse wheel only turns one way, and the shelves run the other.
        NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            guard let turned = sideways(event), let view = event.window?.contentView?.hitTest(event.locationInWindow),
                  let shelf = view as? NSScrollView ?? view.enclosingScrollView else { return event }
            shelf.scrollWheel(with: turned)
            return nil
        }
        fridge.refresh()
        // Files age even when nothing in the folder changes.
        let timer = Timer(timeInterval: 1800, repeats: true) { [weak self] _ in Task { @MainActor in self?.fridge.refresh() } }
        timer.tolerance = 300
        RunLoop.main.add(timer, forMode: .common)
        if fridge.access == .unasked { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.open() } }
    }

    /// Filled when something has expired. No number: this is a shelf, not an inbox.
    private func label() {
        let expired = fridge.items(on: .spoiled).count
        let status = expired > 0 ? text("Fridge: \(expired) файл муудсан", "Fridge: \(expired) gone stale") : "Fridge"
        item.button?.image = NSImage(systemSymbolName: expired > 0 ? "refrigerator.fill" : "refrigerator", accessibilityDescription: status)
        item.button?.toolTip = status
    }

    @objc private func toggle() { popover.isShown ? popover.performClose(nil) : open() }

    /// Opening the app again is the way in when the menu bar has no room for the icon.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool { open(); return false }

    /// Opened from Finder or Spotlight, the app is in front with nothing to show once the popover closes. Hiding gives the focus back.
    func popoverDidClose(_ notification: Notification) {
        guard NSApp.isActive else { return }
        NSApp.hide(nil)
        DispatchQueue.main.async { NSApp.unhideWithoutActivation() }
    }

    private func open() {
        guard !popover.isShown, let anchor else { return }
        fridge.clearNote()
        fridge.refresh()
        // The welcome page has no door. It appears when the button is pressed.
        shut(fridge.access != .unasked && !calm)
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        DispatchQueue.main.async { self.changed() }
    }

    /// What the popover hangs from. macOS keeps the icon off the screen in full screen and for a moment after launch,
    /// and a popover shown from there ends up in a corner, so it hangs from the top of the screen instead.
    private var anchor: NSView? {
        if let button = item.button, let window = button.window, window.screen?.frame.contains(window.frame) == true { return button }
        guard let area = NSScreen.main?.visibleFrame else { return nil }
        perch.setFrame(NSRect(x: area.midX, y: area.maxY - 1, width: 1, height: 1), display: false)
        perch.orderFrontRegardless()
        return perch.contentView
    }

    private lazy var perch: NSPanel = {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.backgroundColor = .clear
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        return panel
    }()

    private var calm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    private func shut(_ shut: Bool) { stage.door = shut ? 0 : 1; stage.ageing = stage.door }

    private func changed() {
        label()
        guard popover.isShown, fridge.access != .unasked else { return }
        if fridge.access == .opening {
            // macOS may be asking about Downloads, and a click on its window would close a transient popover.
            popover.behavior = .applicationDefined
            shut(true)
            return
        }
        if popover.behavior != .transient {
            popover.behavior = .transient
            popover.contentViewController?.view.window?.makeKey()
        }
        // The door swings open on files in full colour, which then settle to their age.
        guard stage.door == 0 else { return }
        withAnimation(calm ? nil : .timingCurve(0.3, 0, 0.15, 1, duration: 0.5)) { stage.door = 1 }
        withAnimation(calm ? nil : .easeOut(duration: 0.5).delay(0.3)) { stage.ageing = 1 }
    }
}

/// The same turn of a mouse wheel, across instead of down. Nil for trackpads, which report phases and scroll both ways already.
func sideways(_ event: NSEvent) -> NSEvent? {
    guard event.phase.isEmpty, event.momentumPhase.isEmpty, event.scrollingDeltaX == 0, let turned = event.cgEvent?.copy() else { return nil }
    for (down, across) in [(CGEventField.scrollWheelEventDeltaAxis1, CGEventField.scrollWheelEventDeltaAxis2),
                           (.scrollWheelEventPointDeltaAxis1, .scrollWheelEventPointDeltaAxis2),
                           (.scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis2)] {
        let turn = turned.getDoubleValueField(down)
        turned.setDoubleValueField(down, value: 0)
        turned.setDoubleValueField(across, value: turn)
    }
    return NSEvent(cgEvent: turned)
}

@MainActor func runApp() {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}

// MARK: Pictures for the README, drawn off screen from invented files.

@MainActor func demoFridge(at root: URL) throws -> Fridge {
    let day = Pantry.day, now = Date()
    // (name, age in days, kind)
    let files: [(String, Double, String)] = [
        ("ticket.pdf", 0.2, "pdf"), ("holiday.jpg", 1, "sea"), ("recipe.pdf", 4, "pdf"), ("garden.jpg", 9, "cat"), ("map.pdf", 14, "pdf"),
        ("menu.pdf", 24, "pdf"), ("sunset.jpg", 26, "sun"), ("slides.key", 28, "text"),
        ("installer.dmg", 41, "text"), ("IMG_0042.jpg", 48, "cat"), ("invoice.pdf", 63, "pdf"), ("beach.jpg", 90, "sun"), ("archive.zip", 120, "text"),
        ("passport.pdf", 200, "pdf"), ("wedding.jpg", 300, "sea")]
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    var items: [Item] = []
    for (name, age, kind) in files {
        let url = root.appendingPathComponent(name)
        switch kind {
        case "pdf":
            var page = CGRect(x: 0, y: 0, width: 210, height: 297)
            let pdf = CGContext(url as CFURL, mediaBox: &page, nil)!
            pdf.beginPDFPage(nil)
            pdf.setFillColor(NSColor.systemIndigo.cgColor)
            pdf.fill(CGRect(x: 24, y: 240, width: 110, height: 22))
            pdf.setFillColor(NSColor.systemGray.cgColor)
            for line in 0 ..< 9 { pdf.fill(CGRect(x: 24, y: 208 - line * 21, width: line % 3 == 2 ? 100 : 162, height: 8)) }
            pdf.endPDFPage()
            pdf.closePDF()
        case "text": try Data(String(repeating: "milk, eggs, bread, butter, coffee, apples, rice\n", count: 40).utf8).write(to: url)
        default:
            // Three plain landscapes.
            let (sky, low, ground): (NSColor, NSColor, NSColor) = kind == "sea" ? (.systemTeal, .systemCyan, .systemBlue)
                : kind == "sun" ? (.systemPurple, .systemOrange, .systemBrown) : (.systemMint, .systemYellow, .systemGreen)
            let image = NSImage(size: NSSize(width: 176, height: 132), flipped: false) { rect in
                NSGradient(starting: low, ending: sky)!.draw(in: rect, angle: 90)
                NSColor.white.withAlphaComponent(0.9).setFill()
                NSBezierPath(ovalIn: NSRect(x: 112, y: 72, width: 30, height: 30)).fill()
                ground.setFill()
                let hill = NSBezierPath()
                hill.move(to: .zero)
                hill.line(to: NSPoint(x: 0, y: 40))
                hill.curve(to: NSPoint(x: 176, y: 30), controlPoint1: NSPoint(x: 60, y: 86), controlPoint2: NSPoint(x: 110, y: 8))
                hill.line(to: NSPoint(x: 176, y: 0))
                hill.fill()
                return true
            }
            try NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .jpeg, properties: [:])!.write(to: url)
        }
        let size = Int64(name.hasSuffix("dmg") ? 412_000_000 : name.hasSuffix("zip") ? 96_000_000 : 2_300_000)
        items.append(Item(url: url, born: now.addingTimeInterval(-age * day), size: size, isFolder: false, frozen: age >= 200))
    }
    let fridge = Fridge(folder: root, defaults: UserDefaults(suiteName: "fridge-demo-\(UUID().uuidString)")!)
    fridge.show(items.sorted { $0.born < $1.born })
    return fridge
}

/// Draws exactly what SwiftUI would, without a window.
@MainActor func draw(_ view: some View, scale: CGFloat) -> CGImage? {
    let renderer = ImageRenderer(content: view)
    renderer.scale = scale
    return renderer.cgImage
}
