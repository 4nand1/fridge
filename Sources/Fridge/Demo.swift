import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Stills and demo.gif for the README. Uses a temporary folder, never Downloads.
@MainActor func makeDemo(into out: URL) async throws {
    _ = NSApplication.shared
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("fridge-demo-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let fridge = try demoFridge(at: root)
    for item in fridge.items { _ = await Thumbnails.load(item) }

    func save(_ image: CGImage?, _ name: String) throws {
        guard let image, let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: out.appendingPathComponent(name))
    }
    func framed(_ view: some View, dark: Bool = false) -> some View {
        view.background(dark ? Color(white: 0.15) : Color(white: 0.985))
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.12)))
            .shadow(color: .black.opacity(0.16), radius: 14, y: 6)
            .padding(28).background(dark ? Color(white: 0.09) : Color(white: 0.92))
            .environment(\.colorScheme, dark ? .dark : .light)
    }
    func frame(_ ageing: Double, door: Double = 1) -> CGImage? { draw(framed(FridgeView(fridge: fridge, door: door, ageing: ageing, still: true)), scale: 1.5) }
    try save(draw(framed(FridgeView(fridge: fridge, still: true)), scale: 2), "light.png")
    try save(draw(framed(FridgeView(fridge: fridge, still: true), dark: true), scale: 2), "dark.png")
    let fresh = Fridge(folder: root, defaults: UserDefaults(suiteName: "fridge-demo-\(UUID().uuidString)")!)
    try save(draw(framed(FridgeView(fridge: fresh, still: true)), scale: 2), "welcome.png")

    var frames: [(CGImage, Double)] = []
    func add(_ image: CGImage?, _ delay: Double) { if let image { frames.append((image, delay)) } }
    add(frame(0, door: 0), 0.7)
    for i in 1 ... 12 { let t = Double(i) / 12; add(frame(0, door: t * t * (3 - 2 * t)), 0.045) }
    add(frame(0), 0.35)
    for i in 1 ... 14 { let t = Double(i) / 14; add(frame(1 - pow(1 - t, 3)), 0.05) }
    add(frame(1), 2.4)
    let expired = fridge.items(on: .spoiled)
    fridge.show(fridge.items.filter { !expired.contains($0) }, note: text("\(expired.count) файл Trash руу орлоо, \(fridge.size(expired.reduce(0) { $0 + $1.size }))",
                                                                         "Moved \(expired.count) to Trash, \(fridge.size(expired.reduce(0) { $0 + $1.size }))"))
    add(frame(1), 2.2)
    try save(draw(framed(FridgeView(fridge: fridge, still: true)), scale: 2), "after.png")

    let gif = out.appendingPathComponent("demo.gif")
    guard let target = CGImageDestinationCreateWithURL(gif as CFURL, UTType.gif.identifier as CFString, frames.count, nil) else { throw CocoaError(.fileWriteUnknown) }
    CGImageDestinationSetProperties(target, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
    for (image, delay) in frames {
        CGImageDestinationAddImage(target, image, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFUnclampedDelayTime: delay]] as CFDictionary)
    }
    guard CGImageDestinationFinalize(target) else { throw CocoaError(.fileWriteUnknown) }
}

/// The real popover content, scroll views and controls included, laid out and drawn without ever reaching the screen.
@MainActor func checkLiveView(_ check: (Bool, String) -> Void) async {
    _ = NSApplication.shared
    let day = Pantry.day, now = Date()
    let suite = "io.github.4nand1.fridge.check"
    UserDefaults.standard.removePersistentDomain(forName: suite)
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("fridge-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let fridge = Fridge(folder: root, defaults: UserDefaults(suiteName: suite)!)
    let host = NSHostingView(rootView: FridgeView(fridge: fridge))
    let window = NSWindow(contentRect: NSRect(origin: .zero, size: FridgeView.size), styleMask: .borderless, backing: .buffered, defer: true)
    window.contentView = host
    check(host.fittingSize == FridgeView.size, "popover keeps its size")
    let many = (0 ..< 2000).map { Item(url: root.appendingPathComponent("file-\($0).jpg"), born: now.addingTimeInterval(-Double($0 % 60) * day), size: 1, isFolder: false, frozen: $0 % 50 == 0) }
    var begin = Date()
    fridge.show(many)
    host.layoutSubtreeIfNeeded()
    if let image = host.bitmapImageRepForCachingDisplay(in: host.bounds) { host.cacheDisplay(in: host.bounds, to: image) }
    let first = Date().timeIntervalSince(begin)
    begin = Date()
    for step in 1 ... 10 {
        host.rootView = FridgeView(fridge: fridge, ageing: Double(step) / 10)
        host.layoutSubtreeIfNeeded()
    }
    let frame = Date().timeIntervalSince(begin) / 10
    #if !DEBUG
    check(first < 0.5, "2000 files drawn in \(Int(first * 1000)) ms")
    check(frame < 0.016, "ageing frame takes \(String(format: "%.1f", frame * 1000)) ms")
    #endif

    // The door has to turn on the real layers, not just in the pictures drawn frame by frame for the README.
    let stage = Stage()
    stage.door = 0
    let live = NSWindow(contentRect: window.frame, styleMask: .borderless, backing: .buffered, defer: false)
    live.isReleasedWhenClosed = false
    live.alphaValue = 0
    live.ignoresMouseEvents = true
    live.contentView = NSHostingView(rootView: Root(fridge: Fridge(folder: root, defaults: UserDefaults(suiteName: suite)!), stage: stage))
    live.orderFrontRegardless()
    try? await Task.sleep(for: .milliseconds(200))
    withAnimation(.linear(duration: 0.5)) { stage.door = 1 }
    var angles: Set<Int> = []
    func turned(_ layer: CALayer) {
        if !CATransform3DIsAffine(layer.transform) { angles.insert(Int(acos(max(-1, min(1, layer.transform.m11))) * 180 / .pi)) }
        layer.sublayers?.forEach(turned)
    }
    for _ in 0 ..< 20 { if let layer = live.contentView?.layer { turned(layer) }; try? await Task.sleep(for: .milliseconds(25)) }
    live.orderOut(nil)
    check(angles.filter { $0 > 2 && $0 < 88 }.count >= 5, "the door swings through \(angles.count) angles")

    let wheel = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: -3, wheel2: 0, wheel3: 0).flatMap(NSEvent.init(cgEvent:))
    let across = wheel.flatMap(sideways)
    check((wheel?.scrollingDeltaY ?? 0) < 0 && across?.scrollingDeltaX == wheel?.scrollingDeltaY && across?.scrollingDeltaY == 0, "a mouse wheel moves along the shelf")

    // An expired picture has to come out grey, a new one in colour.
    let red = NSImage(size: NSSize(width: 46, height: 46), flipped: false) { NSColor.red.setFill(); $0.fill(); return true }
    func strongestColour(age: Double) -> CGFloat {
        let item = Item(url: root.appendingPathComponent("red-\(age).png"), born: now.addingTimeInterval(-age * day), size: 1, isFolder: false, frozen: false)
        Thumbnails.remember(red, for: item)
        fridge.show([item])
        guard let picture = draw(ItemView(fridge: fridge, item: item, shelf: fridge.shelf(item), still: true), scale: 1) else { return -1 }
        let bitmap = NSBitmapImageRep(cgImage: picture)
        return bitmap.colorAt(x: 33, y: 24)?.usingColorSpace(.sRGB)?.saturationComponent ?? -1
    }
    let new = strongestColour(age: 0), old = strongestColour(age: 60)
    check(new > 0.9 && old >= 0 && old < 0.02, "new files are in colour, expired ones grey (\(new), \(old))")

    // The whole journey through the model, with a clock that jumps 40 days.
    var skip = 0.0
    let model = Fridge(folder: root, defaults: UserDefaults(suiteName: suite)!, clock: { Date().addingTimeInterval(skip) })
    func settle(_ done: () -> Bool) async -> Bool {
        for _ in 0 ..< 100 { if done() { return true }; try? await Task.sleep(for: .milliseconds(50)) }
        return false
    }
    let file = root.appendingPathComponent("journey.txt")
    try? Data("x".utf8).write(to: file)
    model.refresh()
    check(model.items.isEmpty && model.access == .unasked, "nothing is read before the user agrees")
    model.start()
    check(await settle { model.items(on: .fresh).count == 1 }, "opens and shows the new file")
    try? Data("x".utf8).write(to: root.appendingPathComponent("arrives.txt"))
    check(await settle { model.items.count == 2 }, "a new download appears by itself")
    skip = 40 * day
    model.refresh()
    check(await settle { model.items(on: .spoiled).count == 2 }, "both spoil after 40 days")
    let dragged: URL? = await withCheckedContinuation { done in
        guard let item = model.items.first(where: { $0.name == "arrives.txt" }) else { return done.resume(returning: nil) }
        _ = item.dragged.loadObject(ofClass: URL.self) { url, _ in done.resume(returning: url) }
    }
    check(dragged.map { model.drop([$0], frozen: true) } == true && model.items(on: .freezer).count == 1, "dragging to the freezer freezes")
    check(!model.drop([URL(fileURLWithPath: "/etc/hosts")], frozen: true), "a file from elsewhere is refused")
    check(dragged.map { model.drop([$0], frozen: false) } == true && model.items(on: .spoiled).count == 2, "dragging it out thaws")
    model.throwOutSpoiled()
    check(await settle { model.items.isEmpty && model.canUndo } && !FileManager.default.fileExists(atPath: file.path), "thrown out")
    let said = model.note
    model.throwOutSpoiled()
    try? await Task.sleep(for: .milliseconds(200))
    check(said != nil && model.note == said && model.canUndo, "a double click throws out once and says so")
    model.undo()
    check(await settle { model.items.count == 2 && !model.canUndo } && FileManager.default.fileExists(atPath: file.path), "undo brings them back")
    UserDefaults.standard.removePersistentDomain(forName: suite)
}
