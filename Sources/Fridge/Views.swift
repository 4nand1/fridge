import QuickLookThumbnailing
import ServiceManagement
import SwiftUI

/// A lit fridge: files stand on glass shelves and lose their colour as they age. The door is the one flourish.
struct FridgeView: View {
    static let size = CGSize(width: 340, height: 560)

    let fridge: Fridge
    /// 0 closed, 1 open.
    var door: Double = 1
    /// 0 shows every file in full colour, 1 shows its age.
    var ageing: Double = 1
    /// Off-screen rendering cannot draw scroll views and AppKit controls.
    var still = false

    var body: some View {
        ZStack {
            Inside(fridge: fridge, still: still).equatable().environment(\.ageing, ageing)
            // Always here, even when open: a view that is taken away fades out instead of swinging.
            DoorView().modifier(Swing(open: door)).allowsHitTesting(false).accessibilityHidden(true)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipped()
    }
}

/// An explicit value rather than a hidden animation, so the same view can be drawn frame by frame off screen.
struct Swing: ViewModifier, Animatable {
    var open: Double
    var animatableData: Double { get { open } set { open = newValue } }
    func body(content: Content) -> some View {
        content
            .rotation3DEffect(.degrees(-96 * open), axis: (0, 1, 0), anchor: .leading, perspective: 0.4)
            .opacity(open > 0.8 ? max(0, (1 - open) / 0.2) : 1)
    }
}

struct DoorView: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let dark = scheme == .dark
        ZStack(alignment: .topTrailing) {
            LinearGradient(colors: dark ? [Color(white: 0.30), Color(white: 0.20)] : [Color(white: 0.99), Color(white: 0.88)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Rectangle().fill(.black.opacity(dark ? 0.45 : 0.14)).frame(height: 1.5).padding(.top, 392)
            VStack(spacing: 0) {
                Capsule().frame(width: 7, height: 112).padding(.top, 256)
                Capsule().frame(width: 7, height: 56).padding(.top, 48)
            }
            .foregroundStyle(LinearGradient(colors: dark ? [Color(white: 0.55), Color(white: 0.4)] : [Color(white: 0.80), Color(white: 0.66)], startPoint: .leading, endPoint: .trailing))
            .shadow(color: .black.opacity(0.22), radius: 2, x: 1, y: 1.5)
            .padding(.trailing, 20)
        }
    }
}

/// Read only by the files on screen, so fading them does not lay out every shelf again.
private struct AgeingKey: EnvironmentKey { static let defaultValue = 1.0 }
extension EnvironmentValues { var ageing: Double { get { self[AgeingKey.self] } set { self[AgeingKey.self] = newValue } } }

/// Kept apart from the door, so a swinging door does not lay the shelves out again.
private struct Inside: View, Equatable {
    @ObservedObject var fridge: Fridge
    let still: Bool
    @Environment(\.colorScheme) private var scheme

    nonisolated static func == (a: Inside, b: Inside) -> Bool { a.still == b.still }

    private var dark: Bool { scheme == .dark }

    var body: some View {
        VStack(spacing: 0) {
            switch fridge.access {
            case .open:
                header.padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 8)
                section(.fresh, text("Шинэхэн", "Fresh"), text("Шинэ татсан файл энд орж ирнэ", "New downloads land here"))
                section(.soon, text("Удахгүй муудна", "Eat soon"), text("Яарах зүйл алга", "Nothing in a hurry"))
                section(.spoiled, text("Муудсан", "Gone stale"), text("Цэвэрхэн байна", "All clean"))
                section(.freezer, text("Хөлдөөгч", "Freezer"), text("Хадгалах файлаа энд чирж оруулаарай", "Drop files here to keep them"))
                action.padding(.horizontal, 16).frame(height: 56)
            case .unasked: welcome
            case .opening: Spacer()
            case .denied:
                message(text("Fridge Downloads-ыг нээж чадсангүй", "Fridge can’t open your Downloads"),
                        text("System Settings дээр Fridge-д Downloads-ыг зөвшөөрөөд, дахин нээгээрэй.", "Allow Downloads for Fridge in System Settings, then open Fridge again."),
                        text("System Settings нээх", "Open System Settings")) {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!)
                }
            case .missing:
                message(text("Downloads хавтас олдсонгүй", "No Downloads folder"),
                        text("Хавтсаа үүсгээд дахин нээгээрэй.", "Create it, then open Fridge again."), nil) {}
            }
        }
        .frame(width: FridgeView.size.width, height: FridgeView.size.height)
        .background { light }
    }

    /// The lamp at the top of the fridge.
    private var light: some View {
        ZStack {
            LinearGradient(colors: dark ? [Color(red: 0.17, green: 0.20, blue: 0.22), Color(red: 0.11, green: 0.13, blue: 0.15)]
                : [Color(red: 0.99, green: 1, blue: 1), Color(red: 0.90, green: 0.945, blue: 0.965)], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [(dark ? Color(red: 1, green: 0.95, blue: 0.82).opacity(0.17) : Color(red: 1, green: 0.96, blue: 0.82).opacity(0.75)), .clear],
                           center: UnitPoint(x: 0.5, y: -0.05), startRadius: 0, endRadius: 270)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("Downloads").font(.system(size: 15, weight: .semibold))
            Text(summary).font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit()
            Spacer()
            if still { Image(systemName: "ellipsis.circle").font(.system(size: 14)).foregroundStyle(.secondary) } else { options }
        }
    }

    private var summary: String {
        let size = fridge.size(fridge.items.reduce(0) { $0 + $1.size }), count = fridge.items.count
        return count == 0 ? text("хоосон", "empty") : text("\(count) файл, \(size)", "\(count) item\(count == 1 ? "" : "s"), \(size)")
    }

    private var options: some View {
        Menu {
            Picker(text("Хэд хоноод муудах вэ", "Files go stale after"), selection: $fridge.life) {
                ForEach(Fridge.lives, id: \.self) { Text(text("\($0) хоног", "\($0) days")).tag($0) }
            }
            Toggle(text("Mac асахад нээх", "Open at login"), isOn: Binding(
                get: { SMAppService.mainApp.status == .enabled },
                set: { on in try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister(); fridge.objectWillChange.send() }))
            Divider()
            Button(text("Fridge-ээс гарах", "Quit Fridge")) { NSApp.terminate(nil) }
        } label: { Image(systemName: "ellipsis.circle").font(.system(size: 14)) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel(text("Тохиргоо", "Options"))
    }

    private func section(_ shelf: Shelf, _ title: String, _ empty: String) -> some View {
        let items = fridge.items(on: shelf)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Text(title).font(.system(size: 11, weight: .semibold))
                if !items.isEmpty { Text("\(items.count)").font(.system(size: 11)).monospacedDigit() }
                if shelf == .freezer { Spacer(); Text(text("муудахгүй", "keeps forever")).font(.system(size: 11)) }
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 16)
            ZStack(alignment: .topLeading) {
                glass.padding(.top, ItemView.stand)
                if items.isEmpty {
                    Text(empty).font(.system(size: 12)).foregroundStyle(.secondary)
                        .padding(.horizontal, 16).frame(height: ItemView.stand, alignment: .leading)
                } else if still {
                    HStack(alignment: .top, spacing: ItemView.gap) { cells(Array(items.prefix(7)), shelf) }
                        .padding(.horizontal, 8).frame(width: FridgeView.size.width, alignment: .leading).clipped()
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: ItemView.gap) { cells(items, shelf) }.padding(.horizontal, 8)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.top, 9)
        .background { if shelf == .freezer { frost } }
        .contentShape(Rectangle())
        // Dropping a frozen file on any other shelf thaws it.
        .modifier(Drop(enabled: !still) { fridge.drop($0, frozen: shelf == .freezer) })
    }

    private var glass: some View {
        Rectangle().fill(LinearGradient(colors: dark ? [Color(red: 0.52, green: 0.66, blue: 0.72).opacity(0.75), Color(red: 0.34, green: 0.46, blue: 0.52).opacity(0.6)]
            : [Color(red: 0.80, green: 0.90, blue: 0.94), Color(red: 0.62, green: 0.77, blue: 0.84)], startPoint: .top, endPoint: .bottom))
            .frame(height: 3).shadow(color: .black.opacity(dark ? 0.4 : 0.13), radius: 2.5, y: 2.5)
    }

    private var frost: some View {
        LinearGradient(colors: dark ? [Color(red: 0.25, green: 0.38, blue: 0.45), Color(red: 0.16, green: 0.25, blue: 0.30)]
            : [Color(red: 0.93, green: 0.98, blue: 1), Color(red: 0.76, green: 0.89, blue: 0.95)], startPoint: .top, endPoint: .bottom)
            .overlay(alignment: .top) { Rectangle().fill(.white.opacity(dark ? 0.18 : 0.95)).frame(height: 1) }
    }

    private func cells(_ items: [Item], _ shelf: Shelf) -> some View {
        ForEach(items) { item in
            ItemView(fridge: fridge, item: item, shelf: shelf, still: still).transition(.opacity)
        }
    }

    private var action: some View {
        let expired = fridge.items(on: .spoiled)
        return HStack(spacing: 10) {
            if let note = fridge.note {
                Text(note).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2)
                // Not where “Throw out” was, so the second click of a double click does not undo the first.
                if fridge.canUndo { Button(text("Буцаах", "Undo")) { fridge.undo() }.controlSize(.regular) }
                Spacer(minLength: 0)
            } else if expired.isEmpty {
                Text(text("Хаях зүйл алга", "Nothing to throw out")).font(.system(size: 12)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else {
                Text(text("\(fridge.size(expired.reduce(0) { $0 + $1.size })) чөлөөлнө", "\(fridge.size(expired.reduce(0) { $0 + $1.size })) to free up"))
                    .font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit()
                Spacer(minLength: 0)
                Button(text("\(expired.count) файлыг хаях", "Throw out \(expired.count)")) { fridge.throwOutSpoiled() }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .help(text("Trash руу зөөнө. Устгахгүй.", "Moves them to the Trash. Nothing is deleted."))
            }
        }
    }

    private var welcome: some View {
        message(text("Downloads ч бас муудна", "Downloads go stale"),
                text("Файлууд хуучрах тусам өнгөө алдана. \(fridge.life) хоносныг нь нэг товчоор хаяна. Таныг дарах хүртэл юу ч хөдлөхгүй.",
                     "Files lose their colour as they age. After \(fridge.life) days, throw them out in one click. Nothing moves until you say so."),
                text("Хөргөгчөө нээх", "Open the fridge"), text("macOS хандах зөвшөөрөл асууна.", "macOS will ask for access.")) { fridge.start() }
    }

    private func message(_ title: String, _ detail: String, _ button: String?, _ footnote: String? = nil, _ act: @escaping () -> Void) -> some View {
        VStack(spacing: 8) {
            Image(nsImage: AppIcon.image).resizable().frame(width: 72, height: 72).padding(.bottom, 6)
            Text(title).font(.system(size: 17, weight: .semibold))
            Text(detail).font(.system(size: 13)).foregroundStyle(.secondary).lineSpacing(2)
            if let button { Button(button, action: act).controlSize(.large).buttonStyle(.borderedProminent).padding(.top, 10) }
            if let footnote { Text(footnote).font(.system(size: 11)).foregroundStyle(.secondary) }
        }
        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 34).frame(maxHeight: .infinity)
    }
}

private struct Drop: ViewModifier {
    let enabled: Bool
    let act: ([URL]) -> Bool
    func body(content: Content) -> some View {
        if enabled { content.dropDestination(for: URL.self) { urls, _ in act(urls) } } else { content }
    }
}

struct ItemView: View {
    let fridge: Fridge
    let item: Item
    let shelf: Shelf
    /// Height of the room above the glass.
    static let stand: CGFloat = 50
    /// Leaves the fifth file half in view, which shows that the shelf goes on.
    static let gap: CGFloat = 8
    var still = false
    @State private var hovering = false
    @State private var picture: NSImage?

    var body: some View {
        VStack(spacing: 6) {
            Image(nsImage: picture ?? Thumbnails.cached(item) ?? Thumbnails.icon(item))
                .resizable().aspectRatio(contentMode: .fit).frame(width: 46, height: 46)
                .shadow(color: .black.opacity(0.22), radius: 1, y: 0.5)
                .modifier(Faded(freshness: shelf == .freezer ? 1 : fridge.freshness(item)))
                .frame(width: 66, height: Self.stand, alignment: .bottom)
                .overlay {
                    if hovering {
                        HStack(spacing: 4) {
                            tool(shelf == .freezer ? "sun.max" : "snowflake", keep) { fridge.setFrozen(shelf != .freezer, item) }
                            tool("trash", toss) { fridge.throwOut(item) }
                        }
                    }
                }
            VStack(spacing: 0) {
                Text(item.name).foregroundStyle(.primary.opacity(0.85)).truncationMode(.middle)
                if shelf != .freezer { Text(caption).foregroundStyle(.secondary).monospacedDigit() }
            }
            .font(.system(size: 10)).lineLimit(1).frame(width: 66)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: once(reveal))
        .modifier(Drag(item: still ? nil : item))
        .contextMenu {
            Button(text("Нээх", "Open")) { NSWorkspace.shared.open(item.url) }
            Button(text("Finder дээр харах", "Show in Finder")) { reveal() }
            Divider()
            Button(keep) { fridge.setFrozen(shelf != .freezer, item) }
            Button(toss) { fridge.throwOut(item) }
        }
        .help("\(item.name)\n\(fridge.size(item.size)), \(age)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.name), \(age)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { reveal() }
        .accessibilityAction(named: keep) { fridge.setFrozen(shelf != .freezer, item) }
        .accessibilityAction(named: toss) { fridge.throwOut(item) }
        .task(id: item.born) { picture = await Thumbnails.load(item) }
    }

    private var keep: String { shelf == .freezer ? text("Хөлдөөгчөөс гаргах", "Take out of the freezer") : text("Хөлдөөгчид хадгалах", "Keep in the freezer") }
    private var toss: String { text("Trash руу зөөх", "Move to Trash") }

    private var caption: String {
        let left = fridge.daysLeft(item)
        return left > 0 ? text("\(left) хоног", "\(left) day\(left == 1 ? "" : "s") left")
            : left == 0 ? text("өнөөдөр", "today") : text("\(-left) хон. өмнө", "\(-left) day\(left == -1 ? "" : "s") ago")
    }
    private var age: String {
        let left = fridge.daysLeft(item)
        if shelf == .freezer { return text("муудахгүй", "keeps forever") }
        return left > 0 ? text("\(left) хоногийн дараа муудна", "goes stale in \(left) day\(left == 1 ? "" : "s")")
            : left == 0 ? text("өнөөдөр муудсан", "went stale today")
            : text("\(-left) хоногийн өмнө муудсан", "went stale \(-left) day\(left == -1 ? "" : "s") ago")
    }

    private func reveal() { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }

    /// The second click of a double click lands on whatever file has slid into that place, so it does nothing.
    private func once(_ act: @escaping () -> Void) -> () -> Void {
        { if let event = NSApp.currentEvent, event.type == .leftMouseUp, event.clickCount > 1 { return }; act() }
    }

    private func tool(_ symbol: String, _ help: String, _ act: @escaping () -> Void) -> some View {
        Button(action: once(act)) {
            Image(systemName: symbol).font(.system(size: 11, weight: .medium)).frame(width: 26, height: 26)
                .background(Circle().fill(.regularMaterial)).overlay(Circle().strokeBorder(.primary.opacity(0.12)))
        }
        .buttonStyle(.plain).help(help)
    }
}

/// Apart from the file itself: looking up an icon on every frame is slow.
private struct Faded: ViewModifier {
    /// 1 when new, 0 once stale. Frozen files keep their colour.
    let freshness: Double
    @Environment(\.ageing) private var ageing
    func body(content: Content) -> some View {
        let colour = 1 - ageing * (1 - freshness)
        content.grayscale(1 - colour).opacity(0.55 + 0.45 * colour)
    }
}

private struct Drag: ViewModifier {
    let item: Item?
    func body(content: Content) -> some View {
        if let item { content.onDrag { item.dragged } } else { content }
    }
}

@MainActor enum Thumbnails {
    private static let cache: NSCache<NSString, NSImage> = { let cache = NSCache<NSString, NSImage>(); cache.countLimit = 400; return cache }()
    private static func key(_ item: Item) -> NSString { "\(item.id)|\(item.born.timeIntervalSince1970)" as NSString }

    static func cached(_ item: Item) -> NSImage? { cache.object(forKey: key(item)) }
    static func icon(_ item: Item) -> NSImage { NSWorkspace.shared.icon(forFile: item.url.path) }

    static func remember(_ image: NSImage, for item: Item) { cache.setObject(image, forKey: key(item)) }

    static func load(_ item: Item) async -> NSImage? {
        if let hit = cached(item) { return hit }
        if item.isFolder { return nil }
        let request = QLThumbnailGenerator.Request(fileAt: item.url, size: CGSize(width: 46, height: 46), scale: 2, representationTypes: .thumbnail)
        guard let found = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) else { return nil }
        cache.setObject(found.nsImage, forKey: key(item))
        return found.nsImage
    }
}

/// Drawn here, because Apple does not allow SF Symbols in app icons. `--icon` writes the same drawing for the bundle.
enum AppIcon {
    static let image = NSImage(size: NSSize(width: 512, height: 512), flipped: false) { rect in draw(in: rect); return true }

    static func draw(in rect: NSRect) {
        let s = rect.width
        func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
            NSBezierPath(roundedRect: NSRect(x: x * s, y: y * s, width: w * s, height: h * s), xRadius: r * s, yRadius: r * s)
        }
        func grey(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: 1) }
        NSGradient(starting: grey(0.20, 0.33, 0.39), ending: grey(0.36, 0.52, 0.58))!.draw(in: box(0.1, 0.1, 0.8, 0.8, 0.18), angle: 90)
        let shell = NSGradient(starting: grey(0.86, 0.90, 0.91), ending: grey(0.98, 0.99, 0.99))!
        shell.draw(in: box(0.335, 0.22, 0.33, 0.33, 0.045), angle: 90)
        shell.draw(in: box(0.335, 0.57, 0.33, 0.21, 0.045), angle: 90)
        grey(0.36, 0.52, 0.58).setFill()
        box(0.38, 0.405, 0.026, 0.10, 0.013).fill()
        box(0.38, 0.61, 0.026, 0.07, 0.013).fill()
    }
}
