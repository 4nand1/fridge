import AppKit

@MainActor func selftest() async -> Never {
    var failed = 0
    func check(_ ok: Bool, _ name: String) { print(ok ? "PASS" : "FAIL", name); if !ok { failed += 1 } }
    let now = Date(), day = Pantry.day
    func shelf(_ age: Double, frozen: Bool = false, life: Int = 30) -> Shelf {
        Pantry.shelf(born: now.addingTimeInterval(-age * day), frozen: frozen, life: life, now: now)
    }
    check(shelf(0) == .fresh && shelf(22.9) == .fresh, "fresh until the last quarter")
    check(shelf(23.1) == .soon && shelf(29.9) == .soon, "last quarter is eat soon")
    check(shelf(30) == .spoiled && shelf(400) == .spoiled, "spoiled from day 30")
    check(shelf(400, frozen: true) == .freezer, "frozen never spoils")
    check(shelf(8, life: 7) == .spoiled && shelf(8, life: 90) == .fresh, "shelf life setting")
    let old = now.addingTimeInterval(-50 * day), recent = now.addingTimeInterval(-day), future = now.addingTimeInterval(day)
    check(Pantry.born(added: recent, modified: old, now: now) == recent, "old file that just arrived is fresh")
    check(Pantry.born(added: old, modified: recent, now: now) == recent, "edited file is fresh again")
    check(Pantry.born(added: old, modified: future, now: now) == old, "future modification date ignored")
    check(Pantry.born(added: nil, modified: old, now: now) == old, "no added date falls back to modified")
    check(Pantry.born(added: nil, modified: nil, now: now) == now, "no dates at all is fresh, never spoiled")

    // The disk stamps the arrival date itself, so tests move the clock instead of the files.
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent("fridge-\(UUID().uuidString)")
    defer { try? files.removeItem(at: root) }
    func put(_ name: String, _ body: String = "x") { files.createFile(atPath: root.appendingPathComponent(name).path, contents: Data(body.utf8)) }
    do {
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        for name in ["a.pdf", "b.txt", "movie.mp4.crdownload", ".hidden", "Тайлан 2026.pdf"] { put(name) }
        try files.createDirectory(at: root.appendingPathComponent("x.zip.download"), withIntermediateDirectories: true)
        try files.createDirectory(at: root.appendingPathComponent("project/src"), withIntermediateDirectories: true)
        put("project/src/main.c", String(repeating: "x", count: 50_000))
        let later = Date().addingTimeInterval(40 * day)
        var found = try Pantry.scan(root, now: later)
        check(Set(found.map(\.name)) == ["a.pdf", "b.txt", "Тайлан 2026.pdf", "project"], "hidden and unfinished files skipped")
        check(found.allSatisfy { Pantry.shelf(born: $0.born, frozen: $0.frozen, life: 30, now: later) == .spoiled }, "all spoiled 40 days on")
        check((found.first { $0.name == "project" }?.size ?? 0) >= 50_000, "folder weighs its contents")

        let b = root.appendingPathComponent("b.txt")
        try (b as NSURL).setResourceValue(["Work"], forKey: .tagNamesKey)
        try Pantry.setFrozen(true, b)
        let moved = root.appendingPathComponent("renamed.txt")
        try files.moveItem(at: b, to: moved)
        check(Pantry.item(at: moved, now: later)?.frozen == true, "frozen survives a rename")
        // `found` still says b is spoiled, and the project was edited after it was shown.
        try files.moveItem(at: moved, to: b)
        try files.setAttributes([.modificationDate: later.addingTimeInterval(-day)], ofItemAtPath: root.appendingPathComponent("project/src/main.c").path)
        let result = Pantry.tossSpoiled(found, life: 30, now: later)
        check(Set(result.tossed.map(\.from.lastPathComponent)) == ["a.pdf", "Тайлан 2026.pdf"], "only what is still spoiled is thrown out")
        check(files.fileExists(atPath: b.path) && files.fileExists(atPath: root.appendingPathComponent("project").path),
              "frozen file and folder in use stay")
        check(result.tossed.allSatisfy { files.fileExists(atPath: $0.trash.path) }, "thrown out files are in the Trash")
        put("a.pdf", "new")
        check(Pantry.restore(result.tossed) == 0, "undo")
        check((try? String(contentsOf: root.appendingPathComponent("a.pdf"), encoding: .utf8)) == "new"
              && (try? String(contentsOf: root.appendingPathComponent("a 2.pdf"), encoding: .utf8)) == "x", "undo never replaces a file")
        // Undo gives back the age too, not just the file.
        let aged = root.appendingPathComponent("aged.txt")
        put("aged.txt")
        try files.setAttributes([.modificationDate: old], ofItemAtPath: aged.path)
        Pantry.setAdded(old, aged)
        let before = Pantry.item(at: aged, now: now)
        check(before.map { abs($0.born.timeIntervalSince(old)) < 1 } == true, "the arrival date can be put back")
        let gone = Pantry.tossSpoiled([before].compactMap { $0 }, life: 30, now: now).tossed
        check(gone.count == 1 && Pantry.restore(gone) == 0 && Pantry.item(at: aged, now: now)?.born == before?.born, "undo brings stale files back stale")
        try files.removeItem(at: aged)
        try Pantry.setFrozen(false, b)
        let tags = try b.resourceValues(forKeys: [.tagNamesKey]).tagNames
        check(tags == ["Work"], "thaw keeps other Finder tags \(tags ?? [])")
        try files.removeItem(at: b)
        found = try Pantry.scan(root, now: later)
        check(!found.contains { $0.name == "b.txt" }, "rescan notices a removed file")
        check(Pantry.toss([Item(url: b, born: old, size: 0, isFolder: false, frozen: false)]).failed == 1, "missing file is reported, not ignored")

        let locked = root.appendingPathComponent("locked")
        try files.createDirectory(at: locked, withIntermediateDirectories: false, attributes: [.posixPermissions: 0])
        var threw = false
        do { _ = try Pantry.scan(locked, now: now) } catch { threw = (error as? CocoaError)?.code == .fileReadNoPermission }
        check(threw, "denied is not the same as empty")
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked.path)

        #if !DEBUG
        for i in 0 ..< 2000 { put("bulk-\(i).dat") }
        // The best of three: a busy Mac says nothing about the code.
        var count = 0, took = 99.0
        for _ in 0 ..< 3 {
            let begin = Date()
            count = try Pantry.scan(root, now: now).count
            took = min(took, Date().timeIntervalSince(begin))
        }
        check(count > 2000 && took < 1, "2000 files scanned in \(Int(took * 1000)) ms")
        #endif
    } catch { check(false, "folder tests: \(error)") }
    try? files.removeItem(at: root)
    await checkLiveView(check)
    print(failed == 0 ? "OK" : "\(failed) failed")
    exit(failed == 0 ? 0 : 1)
}

let arguments = CommandLine.arguments
if arguments.contains("--selftest") {
    let work = Task { @MainActor in await selftest() }
    withExtendedLifetime(work) { RunLoop.main.run() }
}
if let flag = arguments.firstIndex(of: "--icon"), arguments.count > flag + 1 {
    let folder = URL(fileURLWithPath: arguments[flag + 1])
    for points in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let side = points * scale
            let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            AppIcon.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
            try! bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent("icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
        }
    }
    exit(0)
}
if let flag = arguments.firstIndex(of: "--demo"), arguments.count > flag + 1 {
    let out = URL(fileURLWithPath: arguments[flag + 1])
    let work = Task { @MainActor in
        do { try await makeDemo(into: out) } catch { print("FAIL", error); exit(1) }
        exit(0)
    }
    withExtendedLifetime(work) { RunLoop.main.run() }
}
MainActor.assumeIsolated { runApp() }
