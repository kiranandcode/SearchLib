// Stable Search: a launcher whose result list is computed by the verified
// Lean engine (SearchLib/Launcher.lean). This file only gathers items from
// Spotlight's index, draws the screen the engine returns, and opens things.
//
// Guarantees, from SearchLib/Engine.lean, for the screen drawn here:
//   Engine.no_vanishing   an item on screen that still matches stays on screen
//   step_stable           survivors keep their order, at the top
//   Engine.head_stays     the top item stays the top item while it matches
//   Engine.late_results   Spotlight results arriving late never move visible items
//   Engine.type_correct   each keystroke, cached fast path included, computes `step`
//   Launcher.new_inv      all of the above hold from the first keystroke
// Not proved: the Swift code in this file (item keys, the file list it
// passes in, which row is selected) and the text encoding in Launcher.lean
// (parseItems / renderIds). Files are capped at Spotlight's first 200 and
// only searched for queries of 2+ letters.
// The one duty left to this file: run the engine on every edit before
// handling Enter. Edits and keys arrive in order on the main thread and
// `sl_type` is synchronous, so Enter always sees the updated screen.

import AppKit
import Carbon.HIToolbox

// MARK: - Engine (the verified core)

enum Engine {
    static func ids(_ p: UnsafeMutablePointer<CChar>?) -> [Int] {
        guard let p else { return [] }
        defer { free(p) }
        return String(cString: p).split(separator: "\n").compactMap { Int($0) }
    }
    static func setIndex(_ items: [Item], k: Int) -> [Int] {
        var packed = ""
        packed.reserveCapacity(items.count * 24)
        for it in items { packed += "\(it.id)\t\(it.key)\n" }
        return ids(sl_set_index(packed, UInt32(k)))
    }
    static func type(_ q: String) -> [Int] { ids(sl_type(Catalog.key(q))) }
    static func reset() -> [Int] { ids(sl_reset()) }
}

// MARK: - Items from Spotlight's index

struct Item {
    let id: Int
    let name: String     // display name (kMDItemDisplayName)
    let key: String      // lowercased name the engine matches on
    let path: String
    let isApp: Bool
}

final class Catalog {
    private var idOf: [String: Int] = [:]
    private(set) var byId: [Int: Item] = [:]
    var apps: [Item] = []    // frecency order (Spotlight's use metadata)
    var files: [Item] = []   // late results for the current query, Spotlight order

    /// One Item per path, created once: the engine compares items by id and
    /// name, so an id must never come back with a different name.
    func item(path: String, name: String, isApp: Bool) -> Item {
        if let id = idOf[path], let it = byId[id] { return it }
        let id = idOf.count + 1
        idOf[path] = id
        var clean = name
        if isApp, clean.lowercased().hasSuffix(".app") { clean = String(clean.dropLast(4)) }
        let it = Item(id: id, name: clean, key: Catalog.key(clean), path: path, isApp: isApp)
        byId[id] = it
        return it
    }
    /// The text the engine matches on: NFC, lowercased, no tabs or newlines.
    static func key(_ s: String) -> String {
        s.precomposedStringWithCanonicalMapping.lowercased()
            .replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ")
    }
    var index: [Item] {
        let appIds = Set(apps.map(\.id))
        return apps + files.filter { !appIds.contains($0.id) }
    }
}

/// Frecency from Spotlight's own metadata: kMDItemUseCount and kMDItemLastUsedDate.
func frecency(_ r: NSMetadataItem) -> Double {
    let uses = (r.value(forAttribute: "kMDItemUseCount") as? NSNumber)?.doubleValue ?? 0
    let last = r.value(forAttribute: "kMDItemLastUsedDate") as? Date
    let days = last.map { max(0, -$0.timeIntervalSinceNow / 86400) } ?? 3650
    return (1 + uses) * exp(-days / 14)
}

/// Spotlight predicate for "the letters of q in order". It is looser than
/// `hits` (LIKE[cd] also folds diacritics), so it returns a superset; the
/// engine then keeps exactly the items `hits` accepts.
func subsequencePredicate(_ q: String) -> NSPredicate {
    let glob = "*" + q.map { c -> String in
        "*?\\".contains(c) ? "\\\(c)" : String(c)
    }.joined(separator: "*") + "*"
    return NSPredicate(format: "%K LIKE[cd] %@", NSMetadataItemDisplayNameKey, glob)
}

// MARK: - Panel

final class RowClick: NSClickGestureRecognizer {
    let id: Int
    init(id: Int, target: AnyObject, action: Selector) { self.id = id; super.init(target: target, action: action) }
    required init?(coder: NSCoder) { fatalError() }
}

final class Panel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class Launcher: NSObject, NSTextFieldDelegate {
    let k = 8
    let catalog = Catalog()
    let panel: Panel
    let field = NSTextField()
    let rows = NSStackView()
    var screen: [Int] = []
    var selected: Int? = nil   // item id, kept across updates
    let appQuery = NSMetadataQuery()
    var fileQuery: NSMetadataQuery? = nil

    override init() {
        panel = Panel(contentRect: NSRect(x: 0, y: 0, width: 640, height: 60 + 8 * 34),
                      styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
                      backing: .buffered, defer: false)
        super.init()
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        let v = NSVisualEffectView(); v.material = .popover; v.state = .active
        panel.contentView = v
        field.font = .systemFont(ofSize: 24, weight: .light)
        field.isBordered = false; field.drawsBackground = false; field.focusRingType = .none
        field.placeholderString = "Search"
        field.delegate = self
        rows.orientation = .vertical; rows.alignment = .leading; rows.spacing = 2
        for sub in [field, rows] { sub.translatesAutoresizingMaskIntoConstraints = false; v.addSubview(sub) }
        NSLayoutConstraint.activate([
            field.topAnchor.constraint(equalTo: v.topAnchor, constant: 14),
            field.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 18),
            field.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -18),
            rows.topAnchor.constraint(equalTo: field.bottomAnchor, constant: 10),
            rows.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 12),
            rows.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -12),
        ])
        startAppQuery()
    }

    // Spotlight: every application bundle, with its use metadata.
    func startAppQuery() {
        appQuery.predicate = NSPredicate(fromMetadataQueryString: "kMDItemContentType == \"com.apple.application-bundle\"")
        appQuery.searchScopes = [NSMetadataQueryLocalComputerScope]
        NotificationCenter.default.addObserver(self, selector: #selector(appsChanged),
            name: .NSMetadataQueryDidFinishGathering, object: appQuery)
        NotificationCenter.default.addObserver(self, selector: #selector(appsChanged),
            name: .NSMetadataQueryDidUpdate, object: appQuery)
        appQuery.start()
    }

    @objc func appsChanged() {
        appQuery.disableUpdates(); defer { appQuery.enableUpdates() }
        var scored: [(Double, Item)] = []
        for case let r as NSMetadataItem in appQuery.results {
            guard let path = r.value(forAttribute: NSMetadataItemPathKey) as? String,
                  let name = r.value(forAttribute: NSMetadataItemDisplayNameKey) as? String else { continue }
            scored.append((frecency(r), catalog.item(path: path, name: name, isApp: true)))
        }
        catalog.apps = scored.sorted { $0.0 > $1.0 }.map { $0.1 }
        show(Engine.setIndex(catalog.index, k: k))       // late results: step_late_results
    }

    // Files: a live Spotlight query per typed query; its results arrive late.
    func startFileQuery(_ q: String) {
        fileQuery?.stop(); fileQuery = nil
        catalog.files = []
        guard q.count >= 2 else { return }
        let fq = NSMetadataQuery()
        fq.predicate = subsequencePredicate(q.lowercased())
        fq.searchScopes = [NSMetadataQueryUserHomeScope]
        NotificationCenter.default.addObserver(self, selector: #selector(filesChanged(_:)),
            name: .NSMetadataQueryDidUpdate, object: fq)
        NotificationCenter.default.addObserver(self, selector: #selector(filesChanged(_:)),
            name: .NSMetadataQueryDidFinishGathering, object: fq)
        // Results as they are gathered, not only once gathering finishes.
        NotificationCenter.default.addObserver(self, selector: #selector(filesChanged(_:)),
            name: .NSMetadataQueryGatheringProgress, object: fq)
        fileQuery = fq
        fq.start()
    }

    @objc func filesChanged(_ n: Notification) {
        guard let fq = n.object as? NSMetadataQuery, fq === fileQuery else { return }
        fq.disableUpdates(); defer { fq.enableUpdates() }
        var out: [Item] = []
        for case let r as NSMetadataItem in fq.results.prefix(200) {
            guard let path = r.value(forAttribute: NSMetadataItemPathKey) as? String,
                  let name = r.value(forAttribute: NSMetadataItemDisplayNameKey) as? String else { continue }
            out.append(catalog.item(path: path, name: name, isApp: false))
        }
        catalog.files = out
        show(Engine.setIndex(catalog.index, k: k))       // step_late_results
    }

    // Every edit runs the verified step synchronously (engine_correct).
    func controlTextDidChange(_ obj: Notification) {
        let q = field.stringValue
        show(Engine.type(q))
        startFileQuery(q)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        switch sel {
        case #selector(NSResponder.insertNewline(_:)): open(); return true
        case #selector(NSResponder.moveDown(_:)): move(1); return true
        case #selector(NSResponder.moveUp(_:)): move(-1); return true
        case #selector(NSResponder.cancelOperation(_:)): hide(); return true
        default: return false
        }
    }

    func move(_ d: Int) {
        guard !screen.isEmpty else { return }
        let i = screen.firstIndex(of: selected ?? -1) ?? 0
        selected = screen[max(0, min(screen.count - 1, i + d))]
        draw()
    }

    func show(_ ids: [Int]) {
        screen = ids
        if selected == nil || !ids.contains(selected!) { selected = ids.first }
        draw()
    }

    func draw() {
        rows.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for id in screen {
            guard let it = catalog.byId[id] else { continue }
            let row = NSStackView(); row.orientation = .horizontal; row.spacing = 10
            row.edgeInsets = NSEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
            let icon = NSImageView(image: NSWorkspace.shared.icon(forFile: it.path))
            icon.widthAnchor.constraint(equalToConstant: 24).isActive = true
            icon.heightAnchor.constraint(equalToConstant: 24).isActive = true
            let label = NSTextField(labelWithString: it.name)
            label.font = .systemFont(ofSize: 15)
            let kind = NSTextField(labelWithString: it.isApp ? "" : (it.path as NSString).deletingLastPathComponent
                .replacingOccurrences(of: NSHomeDirectory(), with: "~"))
            kind.font = .systemFont(ofSize: 11); kind.textColor = .secondaryLabelColor
            kind.lineBreakMode = .byTruncatingMiddle
            [icon, label, kind].forEach(row.addArrangedSubview)
            row.wantsLayer = true
            row.layer?.cornerRadius = 6
            row.layer?.backgroundColor = id == selected ? NSColor.selectedContentBackgroundColor.withAlphaComponent(0.35).cgColor : nil
            row.addGestureRecognizer(RowClick(id: id, target: self, action: #selector(clicked(_:))))
            rows.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: rows.widthAnchor).isActive = true
        }
    }

    @objc func clicked(_ g: RowClick) { selected = g.id; open() }

    func open() {
        guard let id = selected, let it = catalog.byId[id] else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: it.path))
        hide()
    }

    func toggle() { panel.isVisible ? hide() : present() }

    func present() {
        field.stringValue = ""
        selected = nil
        show(Engine.reset())                              // reset_correct: the recents
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeFirstResponder(field)
    }

    func hide() { fileQuery?.stop(); panel.orderOut(nil) }
}

// MARK: - Hotkey: Option-Space

var launcher: Launcher!

func registerHotKey() {
    var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
        DispatchQueue.main.async { launcher.toggle() }
        return noErr
    }, 1, &spec, nil, nil)
    var ref: EventHotKeyRef?
    RegisterEventHotKey(UInt32(kVK_Space), UInt32(optionKey),
                        EventHotKeyID(signature: OSType(0x53534348), id: 1),
                        GetApplicationEventTarget(), 0, &ref)
}

// MARK: - Benchmark mode: `StableSearch --bench`

func bench() {
    let cat = Catalog()
    let q = NSMetadataQuery()
    q.predicate = NSPredicate(fromMetadataQueryString: "kMDItemContentType == \"com.apple.application-bundle\"")
    q.searchScopes = [NSMetadataQueryLocalComputerScope]
    let t0 = Date()
    var done = false
    let obs = NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: q, queue: .main) { _ in done = true }
    q.start()
    while !done { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    NotificationCenter.default.removeObserver(obs)
    q.stop()
    let gather = Date().timeIntervalSince(t0)
    var items: [(Double, Item)] = []
    for case let r as NSMetadataItem in q.results {
        guard let p = r.value(forAttribute: NSMetadataItemPathKey) as? String,
              let n = r.value(forAttribute: NSMetadataItemDisplayNameKey) as? String else { continue }
        items.append((frecency(r), cat.item(path: p, name: n, isApp: true)))
    }
    let index = items.sorted { $0.0 > $1.0 }.map { $0.1 }
    _ = Engine.setIndex(index, k: 8)
    print("Spotlight app index: \(index.count) apps, gathered in \(Int(gather * 1000)) ms")
    let words = ["safari", "system settings", "calculator", "spotify", "terminal", "xcode", "notes", "activity monitor"]
    func micros(_ f: () -> Void) -> Double {
        let s = DispatchTime.now().uptimeNanoseconds; f()
        return Double(DispatchTime.now().uptimeNanoseconds - s) / 1000
    }
    var first: [Double] = [], refine: [Double] = [], edit: [Double] = [], late: [Double] = []
    for _ in 0..<50 {
        for w in words {
            _ = Engine.reset()
            var typed = ""
            for (i, c) in w.enumerated() {
                typed.append(c)
                let t = typed
                let us = micros { _ = Engine.type(t) }
                if i == 0 { first.append(us) } else { refine.append(us) }
            }
            // a non-refining edit: replace the query (re-filters the whole index)
            edit.append(micros { _ = Engine.type(String(w.reversed().prefix(3))) })
        }
    }
    // late results: the index grows by 200 file items (the app's cap)
    let files = (0..<200).map { cat.item(path: "/bench/file\($0)", name: "notes calc \($0).txt", isApp: false) }
    for _ in 0..<50 {
        _ = Engine.reset(); _ = Engine.type("ca")
        late.append(micros { _ = Engine.setIndex(index + files, k: 8) })
        _ = Engine.setIndex(index, k: 8)
    }
    func report(_ name: String, _ xs: [Double]) {
        let v = xs.sorted()
        func p(_ q: Double) -> Double { v[min(v.count - 1, Int(Double(v.count) * q))] }
        print(String(format: "  %@ (n=%d): median %.1f us, p99 %.1f us, max %.1f us", name, v.count, p(0.5), p(0.99), v.last ?? 0))
    }
    print("engine, \(index.count) apps:")
    report("first keystroke after opening", first)
    report("refining keystroke (cached path)", refine)
    report("non-refining edit (full re-filter)", edit)
    report("late results, +200 files (setIndex)", late)
    print("Spotlight file query, home folder (same scope as the app):")
    for w in ["calc", "saf", "sys"] {
        let s = DispatchTime.now().uptimeNanoseconds
        let fq = NSMetadataQuery()
        fq.predicate = subsequencePredicate(w)
        fq.searchScopes = [NSMetadataQueryUserHomeScope]
        var fin = false
        var firstAt: Double? = nil
        let o1 = NotificationCenter.default.addObserver(forName: .NSMetadataQueryGatheringProgress, object: fq, queue: .main) { _ in
            if firstAt == nil, fq.resultCount > 0 { firstAt = Double(DispatchTime.now().uptimeNanoseconds - s) / 1e6 }
        }
        let o2 = NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: fq, queue: .main) { _ in fin = true }
        fq.start()
        while !fin { RunLoop.main.run(until: Date().addingTimeInterval(0.001)) }
        NotificationCenter.default.removeObserver(o1); NotificationCenter.default.removeObserver(o2)
        let total = Double(DispatchTime.now().uptimeNanoseconds - s) / 1e6
        fq.stop()
        print(String(format: "  \"%@\": first results %@, all %d results gathered %.0f ms", w,
                     firstAt.map { String(format: "%.0f ms", $0) } ?? "with the final batch", fq.resultCount, total))
    }
}

// MARK: - Snapshot mode: `StableSearch --snapshot DIR q1 q2 ...`
// Opens the panel, types each query in turn (as keystrokes would) and writes
// DIR/0.png, DIR/1.png, ... : the screen before typing, then after each query.
// Add --apps-only to leave files out (for pictures you will share).

func snapshot(_ dir: String, _ queries: [String]) {
    func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    func shoot(_ i: Int) {
        let v = launcher.panel.contentView!
        v.layoutSubtreeIfNeeded()
        let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        v.cacheDisplay(in: v.bounds, to: rep)
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/\(i).png"))
    }
    wait(1.5)                       // the app query gathers
    launcher.present(); wait(0.3); shoot(0)
    for (i, q) in queries.enumerated() {
        launcher.field.stringValue = q
        if CommandLine.arguments.contains("--apps-only") { launcher.show(Engine.type(q)) }
        else { launcher.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification)) }
        wait(0.8); shoot(i + 1)
    }
}

// MARK: - Main

sl_init()
if CommandLine.arguments.contains("--bench") {
    bench()
    exit(0)
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
launcher = Launcher()
if let i = CommandLine.arguments.firstIndex(of: "--snapshot") {
    let rest = Array(CommandLine.arguments[(i + 1)...]).filter { $0 != "--apps-only" }
    snapshot(rest[0], Array(rest.dropFirst()))
    exit(0)
}
// An Edit menu, so Cmd-V, Cmd-A, Cmd-C and Cmd-Z reach the search field.
let mainMenu = NSMenu(), editItem = NSMenuItem()
let edit = NSMenu(title: "Edit")
for (t, sel, key) in [("Undo", Selector(("undo:")), "z"), ("Cut", #selector(NSText.cut(_:)), "x"),
                      ("Copy", #selector(NSText.copy(_:)), "c"), ("Paste", #selector(NSText.paste(_:)), "v"),
                      ("Select All", #selector(NSText.selectAll(_:)), "a")] {
    edit.addItem(withTitle: t, action: sel, keyEquivalent: key)
}
editItem.submenu = edit; mainMenu.addItem(editItem); app.mainMenu = mainMenu
registerHotKey()
app.run()
