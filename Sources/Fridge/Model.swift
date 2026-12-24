import SwiftUI

let mongolian = Locale.preferredLanguages.first?.hasPrefix("mn") == true
func text(_ mn: String, _ en: String) -> String { mongolian ? mn : en }

@MainActor final class Fridge: ObservableObject {
    enum Access { case unasked, opening, open, denied, missing }
    static let lives = [7, 14, 30, 90]

    @Published private(set) var items: [Item] = [] { didSet { arrange() } }
    /// Sorted once per change, not once per frame.
    private(set) var shelves: [Shelf: [Item]] = [:]
    @Published private(set) var access: Access
    @Published private(set) var note: String?
    @Published private(set) var canUndo = false
    @Published private(set) var now: Date { didSet { arrange() } }
    @Published var life: Int { didSet { defaults.set(life, forKey: "life"); arrange() } }

    let folder: URL
    private let defaults: UserDefaults
    private let clock: () -> Date
    private var lastToss: [Pantry.Tossed] = []
    private var watcher: DispatchSourceFileSystemObject?
    private var scanning = false, again = false, busy = false

    init(folder: URL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0],
         defaults: UserDefaults = .standard, clock: @escaping () -> Date = Date.init) {
        self.folder = folder
        self.defaults = defaults
        self.clock = clock
        now = clock()
        let saved = defaults.integer(forKey: "life")
        life = Fridge.lives.contains(saved) ? saved : 30
        access = defaults.bool(forKey: "started") ? .opening : .unasked
    }

    func shelf(_ item: Item) -> Shelf { Pantry.shelf(born: item.born, frozen: item.frozen, life: life, now: now) }
    func daysLeft(_ item: Item) -> Int { Pantry.daysLeft(born: item.born, life: life, now: now) }
    /// 1 on arrival, 0 on the day it expires.
    func freshness(_ item: Item) -> Double { min(1, max(0, 1 - now.timeIntervalSince(item.born) / (Double(life) * Pantry.day))) }
    func items(on shelf: Shelf) -> [Item] { shelves[shelf] ?? [] }

    private func arrange() {
        shelves = Dictionary(grouping: items, by: shelf)
        shelves[.fresh]?.reverse()
    }

    /// The first read of Downloads makes macOS ask, so it waits until the user has seen why.
    func start() {
        defaults.set(true, forKey: "started")
        access = .opening
        refresh()
    }

    func refresh() {
        guard access != .unasked else { return }
        if scanning { again = true; return }
        scanning = true
        let folder = folder, now = clock()
        Task {
            let result = await Task.detached(priority: .userInitiated) { Result { try Pantry.scan(folder, now: now) } }.value
            scanning = false
            self.now = now
            switch result {
            case .success(let found):
                if items != found { items = found }
                access = .open
                watch()
            case .failure(let error):
                items = []
                access = (error as? CocoaError)?.code == .fileReadNoSuchFile ? .missing : .denied
            }
            if again { again = false; refresh() }
        }
    }

    private func watch() {
        guard watcher == nil else { return }
        let descriptor = Darwin.open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .delete, .rename], queue: .main)
        var pending: DispatchWorkItem?
        source.setEventHandler { [weak self, weak source] in
            // The folder itself was replaced: let go, and the next refresh watches the new one.
            if source?.data.isDisjoint(with: [.delete, .rename]) == false { source?.cancel(); self?.watcher = nil }
            pending?.cancel()
            let work = DispatchWorkItem { self?.refresh() }
            pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        watcher = source
    }

    /// Demo only: a fixed set of files that never came from the disk scan.
    func show(_ demo: [Item], note: String? = nil) { items = demo; access = .open; self.note = note; canUndo = note != nil }

    func throwOutSpoiled() {
        let spoiled = items(on: .spoiled), life = life, now = clock()
        // The second click of a double click.
        guard !spoiled.isEmpty else { return }
        perform({ Pantry.tossSpoiled(spoiled, life: life, now: now) }, then: finish)
    }

    func throwOut(_ item: Item) { perform({ Pantry.toss([item]) }, then: finish) }

    /// Disk work off the main thread, one job at a time.
    private func perform<T: Sendable>(_ work: @escaping @Sendable () -> T, then: @escaping (T) -> Void) {
        guard !busy else { return }
        busy = true
        Task {
            let result = await Task.detached(priority: .userInitiated, operation: work).value
            busy = false
            withAnimation(.easeIn(duration: 0.25)) { then(result) }
        }
    }

    func clearNote() { note = nil }

    private func finish(_ result: (tossed: [Pantry.Tossed], failed: Int)) {
        let gone = Set(result.tossed.map(\.from.path))
        let freed = items.filter { gone.contains($0.id) }.reduce(0) { $0 + $1.size }
        items.removeAll { gone.contains($0.id) }
        if !result.tossed.isEmpty { lastToss = result.tossed }
        canUndo = !lastToss.isEmpty
        let count = result.tossed.count
        note = result.failed > 0
            ? text("\(result.failed) файлыг зөөж чадсангүй", "Couldn’t move \(result.failed) to the Trash")
            : count == 0 ? text("Зөөх файл үлдээгүй байна", "Nothing left to move")
            : text("\(count) файл Trash руу орлоо, \(size(freed))", "Moved \(count) to Trash, \(size(freed))")
        refresh()
    }

    func undo() {
        let tossed = lastToss
        perform({ Pantry.restore(tossed) }) { [self] failed in
            lastToss = []
            canUndo = false
            note = failed == 0 ? text("Файлуудыг буцаалаа", "Files are back in Downloads")
                : text("\(failed) файл буцсангүй. Trash-аас харна уу.", "Couldn’t restore \(failed). Check the Trash.")
            refresh()
        }
    }

    func setFrozen(_ frozen: Bool, _ item: Item) {
        do {
            try Pantry.setFrozen(frozen, item.url)
            if let index = items.firstIndex(where: { $0.id == item.id }) { items[index].frozen = frozen }
            note = nil
        } catch {
            note = text("Хадгалж чадсангүй: \(item.name)", "Couldn’t keep \(item.name)")
        }
        refresh()
    }

    /// Freezes or thaws files that were dragged here. False when none of them live in the fridge.
    func drop(_ urls: [URL], frozen: Bool) -> Bool {
        let paths = Set(urls.map { $0.resolvingSymlinksInPath().path })
        let dropped = items.filter { paths.contains($0.url.resolvingSymlinksInPath().path) && $0.frozen != frozen }
        for item in dropped { setFrozen(frozen, item) }
        return !dropped.isEmpty
    }

    func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
}
