import Foundation

enum Shelf: CaseIterable { case fresh, soon, spoiled, freezer }

struct Item: Identifiable, Equatable, Sendable {
    let url: URL
    /// When its shelf life started.
    let born: Date
    let size: Int64
    let isFolder: Bool
    var frozen: Bool
    var id: String { url.path }
    var name: String { url.lastPathComponent }
    /// The file itself, not a copy, so the freezer recognises it and Finder moves the original.
    var dragged: NSItemProvider { NSItemProvider(object: url as NSURL) }
}

/// Everything that touches the disk. Nothing here ever deletes a file: throwing out means the Trash.
enum Pantry {
    static let tag = "Frozen"
    static let unfinished: Set<String> = ["crdownload", "download", "part", "partial", "opdownload", "aria2"]
    static let day: TimeInterval = 86_400

    /// Arriving in the folder or being edited later restarts the clock. A date in the future is a server's clock, not an edit.
    static func born(added: Date?, modified: Date?, now: Date) -> Date {
        let modified = modified.flatMap { $0 <= now ? $0 : nil }
        guard let added, added <= now else { return modified ?? now }
        return max(added, modified ?? added)
    }

    /// Whole days until it spoils. Zero or less means spoiled.
    static func daysLeft(born: Date, life: Int, now: Date) -> Int {
        Int(((born.timeIntervalSince(now) / day) + Double(life)).rounded(.up))
    }

    static func shelf(born: Date, frozen: Bool, life: Int, now: Date) -> Shelf {
        if frozen { return .freezer }
        let left = daysLeft(born: born, life: life, now: now)
        return left <= 0 ? .spoiled : left <= max(2, life / 4) ? .soon : .fresh
    }

    private static let keys: Set<URLResourceKey> = [.addedToDirectoryDateKey, .contentModificationDateKey, .isDirectoryKey,
                                                    .isHiddenKey, .totalFileAllocatedSizeKey, .tagNamesKey]

    static func item(at url: URL, now: Date) -> Item? {
        // URL caches these values, and a stale age must never decide what gets thrown out.
        var url = url
        url.removeAllCachedResourceValues()
        guard let values = try? url.resourceValues(forKeys: keys), values.isHidden != true,
              !unfinished.contains(url.pathExtension.lowercased()) else { return nil }
        // A folder someone is working in can look old from the outside, so its contents count too.
        let inside = values.isDirectory == true ? contents(of: url, now: now) : nil
        let modified = [values.contentModificationDate, inside?.newest].compactMap { $0 }.filter { $0 <= now }.max()
        return Item(url: url,
                    born: born(added: values.addedToDirectoryDate, modified: modified, now: now),
                    size: inside?.size ?? Int64(values.totalFileAllocatedSize ?? 0),
                    isFolder: values.isDirectory == true,
                    frozen: values.tagNames?.contains(tag) == true)
    }

    /// Oldest first. Throws when the folder cannot be read, which is not the same as being empty.
    static func scan(_ folder: URL, now: Date) throws -> [Item] {
        try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
            .compactMap { item(at: $0, now: now) }
            .sorted { ($0.born, $0.name) < ($1.born, $1.name) }
    }

    private static func contents(of folder: URL, now: Date) -> (size: Int64, newest: Date?) {
        var size: Int64 = 0, newest: Date?
        let wanted: [URLResourceKey] = [.totalFileAllocatedSizeKey, .contentModificationDateKey]
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: wanted)
        while let file = files?.nextObject() as? URL {
            autoreleasepool {
                guard let values = try? file.resourceValues(forKeys: Set(wanted)) else { return }
                size += Int64(values.totalFileAllocatedSize ?? 0)
                // Finder writes .DS_Store just for looking.
                guard file.lastPathComponent != ".DS_Store", let date = values.contentModificationDate, date <= now else { return }
                newest = max(newest ?? date, date)
            }
        }
        return (size, newest)
    }

    /// The mark is an ordinary Finder tag, so it follows the file and can be removed without this app.
    static func setFrozen(_ frozen: Bool, _ url: URL) throws {
        var fresh = url
        fresh.removeAllCachedResourceValues()
        var tags = try fresh.resourceValues(forKeys: [.tagNamesKey]).tagNames ?? []
        tags.removeAll { $0 == tag }
        if frozen { tags.append(tag) }
        try (fresh as NSURL).setResourceValue(tags, forKey: .tagNamesKey)
    }

    struct Tossed: Sendable { let from: URL, trash: URL, added: Date? }

    /// Moves what is spoiled right now. Anything edited or frozen since it was shown stays.
    static func tossSpoiled(_ items: [Item], life: Int, now: Date) -> (tossed: [Tossed], failed: Int) {
        toss(items.filter { shown in
            guard let current = item(at: shown.url, now: now) else { return false }
            return shelf(born: current.born, frozen: current.frozen, life: life, now: now) == .spoiled
        })
    }

    static func toss(_ items: [Item]) -> (tossed: [Tossed], failed: Int) {
        var tossed: [Tossed] = [], failed = 0
        for item in items {
            var url = item.url, trash: NSURL?
            url.removeAllCachedResourceValues()
            let added = try? url.resourceValues(forKeys: [.addedToDirectoryDateKey]).addedToDirectoryDate
            do {
                try FileManager.default.trashItem(at: item.url, resultingItemURL: &trash)
                if let trash { tossed.append(Tossed(from: item.url, trash: trash as URL, added: added)) }
            } catch { failed += 1 }
        }
        return (tossed, failed)
    }

    /// Puts files back without replacing anything that has taken their name since. Returns how many could not come back.
    static func restore(_ tossed: [Tossed]) -> Int {
        tossed.filter { entry in
            let folder = entry.from.deletingLastPathComponent()
            let base = entry.from.deletingPathExtension().lastPathComponent, suffix = entry.from.pathExtension
            var target = entry.from, n = 2
            while FileManager.default.fileExists(atPath: target.path) {
                target = folder.appendingPathComponent("\(base) \(n)" + (suffix.isEmpty ? "" : ".\(suffix)"))
                n += 1
            }
            // moveItem refuses to replace, so a race for the name fails safely.
            guard (try? FileManager.default.moveItem(at: entry.trash, to: target)) != nil else { return true }
            if let added = entry.added { setAdded(added, target) }
            return false
        }.count
    }

    /// macOS counts coming back from the Trash as arriving, which would make every file fresh again.
    static func setAdded(_ date: Date, _ url: URL) {
        var what = attrlist()
        what.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        what.commonattr = attrgroup_t(ATTR_CMN_ADDEDTIME)
        var time = timespec(tv_sec: Int(date.timeIntervalSince1970), tv_nsec: 0)
        setattrlist(url.path, &what, &time, MemoryLayout<timespec>.size, 0)
    }
}
