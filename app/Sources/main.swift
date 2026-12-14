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
    var id: Int
    init(id: Int, target: AnyObject, action: Selector) { self.id = id; super.init(target: target, action: action) }
    required init?(coder: NSCoder) { fatalError() }
}

final class Panel: NSPanel {
    override var canBecomeKey: Bool { true }
}

class Flipped: NSView { override var isFlipped: Bool { true } }

/// One result row, built once and refilled on every update.
final class Row: Flipped {
    let icon = NSImageView(), name = NSTextField(labelWithString: ""), sub = NSTextField(labelWithString: "")
    var click: RowClick!
    init(target: AnyObject, action: Selector) {
        super.init(frame: .zero)
        wantsLayer = true; layer?.cornerRadius = 12
        name.font = .systemFont(ofSize: 15, weight: .medium)
        sub.font = .systemFont(ofSize: 11.5); sub.lineBreakMode = .byTruncatingMiddle
        [icon, name, sub].forEach(addSubview)
        click = RowClick(id: -1, target: target, action: action); addGestureRecognizer(click)
    }
    required init?(coder: NSCoder) { fatalError() }
}

enum Skin { case spotlight, windows }

/// Where a panel's screen comes from: the verified engine, or (in the demo)
/// the usual approach of re-ranking from scratch.
protocol Brain: AnyObject {
    func setIndex(_ items: [Item], k: Int) -> [Int]
    func type(_ q: String) -> [Int]
    func reset() -> [Int]
}

final class Verified: Brain {
    func setIndex(_ items: [Item], k: Int) -> [Int] { Engine.setIndex(items, k: k) }
    func type(_ q: String) -> [Int] { Engine.type(q) }
    func reset() -> [Int] { Engine.reset() }
}

final class Launcher: NSObject, NSTextFieldDelegate {
    let k = 8
    let catalog: Catalog
    let brain: Brain
    let panel: Panel
    let glass: NSView
    let content = Flipped()
    let field = NSTextField()
    let lens = NSImageView()
    var skin: Skin = .spotlight { didSet { restyle() } }
    var screen: [Int] = []
    var selected: Int? = nil   // item id, kept across updates
    var wanted: Int? = nil     // demo: the item the user is going for
    let appQuery = NSMetadataQuery()
    var fileQuery: NSMetadataQuery? = nil
    var searchFiles = true
    var width: CGFloat = 680
    let fieldH: CGFloat = 60, rowH: CGFloat = 46
    var rows: [Row] = []
    let line = NSView()
    var icons: [Int: NSImage] = [:]
    var drawn: (ids: [Int], sel: Int?, wanted: Int?, width: CGFloat)? = nil
    var fileTimer: Timer? = nil
    var filesPending = false

    init(catalog: Catalog = Catalog(), brain: Brain = Verified(), gather: Bool = true) {
        self.catalog = catalog; self.brain = brain
        panel = Panel(contentRect: NSRect(x: 0, y: 0, width: 680, height: 60),
                      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        if #available(macOS 26.0, *) {
            let g = NSGlassEffectView(); g.cornerRadius = 28; glass = g
        } else {
            let v = NSVisualEffectView(); v.material = .hudWindow; v.state = .active
            v.blendingMode = .behindWindow; v.wantsLayer = true
            v.layer?.cornerRadius = 28; v.layer?.masksToBounds = true; glass = v
        }
        super.init()
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true
        panel.level = .floating; panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.isMovableByWindowBackground = true
        panel.contentView = glass
        if #available(macOS 26.0, *), let g = glass as? NSGlassEffectView { g.contentView = content }
        else { glass.addSubview(content) }
        content.autoresizingMask = [.width, .height]
        lens.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 21, weight: .medium))
        lens.contentTintColor = .secondaryLabelColor
        field.font = .systemFont(ofSize: 26, weight: .regular)
        field.isBordered = false; field.drawsBackground = false; field.focusRingType = .none
        field.delegate = self
        content.addSubview(lens); content.addSubview(field)
        restyle()
        if gather { startAppQuery() }
    }

    func restyle() {
        let windows = skin == .windows
        field.placeholderString = windows ? "Search for apps, settings, and documents" : "Spotlight Search"
        if #available(macOS 26.0, *), let g = glass as? NSGlassEffectView {
            g.cornerRadius = windows ? 8 : 28
        }
        field.font = windows ? .systemFont(ofSize: 15) : .systemFont(ofSize: 26)
        drawn = nil
        draw()
    }

    // Spotlight: every application bundle, with its use metadata.
    func startAppQuery() {
        appQuery.predicate = NSPredicate(format: "kMDItemContentType == 'com.apple.application-bundle'")
        appQuery.searchScopes = [NSMetadataQueryLocalComputerScope]
        appQuery.valueListAttributes = []
        NotificationCenter.default.addObserver(self, selector: #selector(appsChanged),
            name: .NSMetadataQueryDidFinishGathering, object: appQuery)
        NotificationCenter.default.addObserver(self, selector: #selector(appsChanged),
            name: .NSMetadataQueryDidUpdate, object: appQuery)
        appQuery.start()
    }

    /// Apps a person launches: those in the Applications folders, not helpers
    /// buried in /System/Library or inside other bundles.
    static func userFacing(_ path: String) -> Bool {
        let roots = ["/Applications/", "/System/Applications/", NSHomeDirectory() + "/Applications/"]
        guard let root = roots.first(where: { path.hasPrefix($0) }) else { return false }
        return !path.dropFirst(root.count).dropLast(4).contains(".app/")
    }

    @objc func appsChanged() {
        appQuery.disableUpdates(); defer { appQuery.enableUpdates() }
        var scored: [(Item, Double)] = []
        for case let r as NSMetadataItem in appQuery.results {
            guard let path = r.value(forAttribute: NSMetadataItemPathKey) as? String,
                  let name = r.value(forAttribute: NSMetadataItemDisplayNameKey) as? String,
                  Launcher.userFacing(path) else { continue }
            scored.append((catalog.item(path: path, name: name, isApp: true), frecency(r)))
        }
        var seen = Set<Int>()
        catalog.apps = scored.sorted { $0.1 > $1.1 }.map(\.0).filter { seen.insert($0.id).inserted }
        show(brain.setIndex(catalog.index, k: k))         // Engine.late_results
    }

    // Files from the home folder, for the current query, as Spotlight finds them.
    func startFileQuery(_ q: String) {
        fileQuery?.stop(); fileQuery = nil
        catalog.files = []
        guard searchFiles, q.count >= 2 else { return }
        let fq = NSMetadataQuery()
        fq.predicate = subsequencePredicate(q)
        fq.searchScopes = [NSMetadataQueryUserHomeScope]
        for n in [NSNotification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate,
                  .NSMetadataQueryGatheringProgress] {
            NotificationCenter.default.addObserver(self, selector: #selector(filesChanged(_:)), name: n, object: fq)
        }
        fileQuery = fq
        fq.start()
    }

    @objc func filesChanged(_ n: Notification) {
        guard let fq = n.object as? NSMetadataQuery, fq === fileQuery, !filesPending else { return }
        filesPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            self?.filesPending = false
            if let self, fq === self.fileQuery { self.reindexFiles(fq) }
        }
    }

    func reindexFiles(_ fq: NSMetadataQuery) {
        fq.disableUpdates(); defer { fq.enableUpdates() }
        var out: [Item] = []
        for i in 0..<min(fq.resultCount, 200) {
            guard let r = fq.result(at: i) as? NSMetadataItem,
                  let path = r.value(forAttribute: NSMetadataItemPathKey) as? String,
                  let name = r.value(forAttribute: NSMetadataItemDisplayNameKey) as? String,
                  !path.hasSuffix(".app") else { continue }
            out.append(catalog.item(path: path, name: name, isApp: false))
        }
        catalog.files = out
        show(brain.setIndex(catalog.index, k: k))         // Engine.late_results
    }

    // Every edit runs the verified step synchronously (Engine.type_correct).
    func controlTextDidChange(_ obj: Notification) {
        let q = field.stringValue
        show(brain.type(q))
        fileTimer?.invalidate(); fileQuery?.stop(); fileQuery = nil
        fileTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: false) { [weak self] _ in
            self?.startFileQuery(q)
        }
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

    /// The demo's re-ranking mockup highlights the top row, as launchers do.
    var selectTopRow = false

    func show(_ ids: [Int]) {
        screen = ids
        if selectTopRow || selected == nil || !ids.contains(selected!) { selected = ids.first }
        draw()
    }

    /// The panel grows downward from a fixed top edge, like Spotlight.
    var top: CGFloat? = nil { didSet { drawn = nil } }

    func draw() {
        if skin == .windows {
            drawn = nil; rows = []
            content.subviews.filter { $0 !== field && $0 !== lens }.forEach { $0.removeFromSuperview() }
            drawWindows(); return
        }
        let state = (ids: screen, sel: selected, wanted: wanted, width: width)
        if let d = drawn, d.ids == state.ids, d.sel == state.sel, d.wanted == state.wanted, d.width == state.width { return }
        drawn = state
        if content.subviews.contains(where: { !($0 is Row) && $0 !== field && $0 !== lens && $0 !== line }) {
            content.subviews.filter { !($0 is Row) && $0 !== field && $0 !== lens && $0 !== line }.forEach { $0.removeFromSuperview() }
        }
        content.layer?.backgroundColor = nil; content.layer?.borderWidth = 0; content.layer?.cornerRadius = 0
        lens.contentTintColor = .secondaryLabelColor
        let items = screen.compactMap { catalog.byId[$0] }
        let h = items.isEmpty ? fieldH : fieldH + 14 + CGFloat(items.count) * rowH
        var f = panel.frame
        let t = top ?? f.maxY
        if f.height != h || f.width != width || f.maxY != t {
            f.size = NSSize(width: width, height: h); f.origin.y = t - h
            panel.setFrame(f, display: true)
            content.frame = NSRect(x: 0, y: 0, width: width, height: h)
            lens.frame = NSRect(x: 22, y: (fieldH - 26) / 2, width: 26, height: 26)
            field.frame = NSRect(x: 58, y: (fieldH - 34) / 2, width: width - 80, height: 34)
            line.frame = NSRect(x: 0, y: fieldH, width: width, height: 1)
        }
        if line.superview == nil {
            line.wantsLayer = true; line.layer?.backgroundColor = NSColor.separatorColor.cgColor
            content.addSubview(line)
        }
        line.isHidden = items.isEmpty
        while rows.count < items.count {
            let r = Row(target: self, action: #selector(clicked(_:)))
            rows.append(r); content.addSubview(r)
        }
        for (i, r) in rows.enumerated() {
            guard i < items.count else { r.isHidden = true; continue }
            let it = items[i], sel = it.id == selected
            r.isHidden = false
            r.frame = NSRect(x: 10, y: fieldH + 7 + CGFloat(i) * rowH, width: width - 20, height: rowH - 2)
            r.layer?.backgroundColor = sel ? NSColor.controlAccentColor.cgColor : nil
            r.layer?.borderWidth = it.id == wanted ? 3 : 0
            r.layer?.borderColor = NSColor.systemYellow.cgColor
            r.icon.image = icon(it)
            r.icon.frame = NSRect(x: 10, y: 6, width: 32, height: 32)
            r.name.stringValue = it.name
            r.name.textColor = sel ? .white : .labelColor
            r.name.frame = NSRect(x: 52, y: 4, width: width - 100, height: 20)
            r.sub.stringValue = it.isApp ? "Application" :
                (it.path as NSString).deletingLastPathComponent.replacingOccurrences(of: NSHomeDirectory(), with: "~")
            r.sub.textColor = sel ? NSColor.white.withAlphaComponent(0.8) : .secondaryLabelColor
            r.sub.frame = NSRect(x: 52, y: 24, width: width - 100, height: 16)
            r.click.id = it.id
        }
    }

    /// A Windows 11 search flyout: search box, filter tabs, results on the
    /// left, a preview of the highlighted result on the right.
    func drawWindows() {
        func rgb(_ v: CGFloat, _ a: CGFloat = 1) -> NSColor { NSColor(white: v / 255, alpha: a) }
        func box(_ r: NSRect, _ c: NSColor, _ radius: CGFloat = 0, in parent: NSView? = nil) -> NSView {
            let v = Flipped(frame: r); v.wantsLayer = true
            v.layer?.backgroundColor = c.cgColor; v.layer?.cornerRadius = radius
            (parent ?? content).addSubview(v); return v
        }
        func text(_ s: String, _ size: CGFloat, _ w: NSFont.Weight, _ c: NSColor, _ r: NSRect, in parent: NSView? = nil) {
            let l = NSTextField(labelWithString: s); l.font = .systemFont(ofSize: size, weight: w)
            l.textColor = c; l.frame = r; l.lineBreakMode = .byTruncatingTail
            (parent ?? content).addSubview(l)
        }
        let accent = NSColor(red: 0.30, green: 0.65, blue: 1.0, alpha: 1)
        let h: CGFloat = 560
        var f = panel.frame; let t = top ?? f.maxY
        f.size = NSSize(width: width, height: h); f.origin.y = t - h
        panel.setFrame(f, display: true)
        content.frame = NSRect(x: 0, y: 0, width: width, height: h)
        content.wantsLayer = true
        content.layer?.backgroundColor = rgb(32).cgColor
        content.layer?.cornerRadius = 8
        content.layer?.borderWidth = 1; content.layer?.borderColor = rgb(60).cgColor
        // search box
        let sb = box(NSRect(x: 16, y: 16, width: width - 32, height: 38), rgb(44), 6)
        sb.layer?.borderWidth = 1; sb.layer?.borderColor = rgb(58).cgColor
        _ = box(NSRect(x: 16 + 6, y: 52, width: width - 44, height: 2), accent, 1)
        content.addSubview(lens); content.addSubview(field)
        lens.frame = NSRect(x: 28, y: 25, width: 20, height: 20)
        lens.contentTintColor = rgb(200)
        field.frame = NSRect(x: 56, y: 25, width: width - 90, height: 22)
        field.font = .systemFont(ofSize: 15); field.placeholderString = "Search for apps, settings, and documents"
        // tabs
        var x: CGFloat = 22
        for (i, tab) in ["All", "Apps", "Documents", "Web", "Settings", "Folders", "Photos"].enumerated() {
            let w = (tab as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13)]).width
            text(tab, 13, i == 0 ? .semibold : .regular, i == 0 ? .white : rgb(200), NSRect(x: x, y: 68, width: w + 12, height: 18))
            if i == 0 { _ = box(NSRect(x: x + w / 2 - 8, y: 90, width: 16, height: 3), accent, 1.5) }
            x += w + 22
        }
        _ = box(NSRect(x: 0, y: 98, width: width, height: 1), rgb(52))
        let items = screen.compactMap { catalog.byId[$0] }
        guard !items.isEmpty else { return }
        // results column
        let lw = width * 0.52
        var y: CGFloat = 112
        for (i, it) in items.enumerated() {
            if i == 0 { text("Best match", 13, .semibold, .white, NSRect(x: 20, y: y, width: 200, height: 18)); y += 26 }
            if i == 1 { text(it.isApp ? "Apps" : "Documents", 13, .semibold, .white, NSRect(x: 20, y: y, width: 200, height: 18)); y += 26 }
            let big = i == 0, rh: CGFloat = big ? 60 : 38
            let sel = it.id == selected
            let r = box(NSRect(x: 10, y: y, width: lw - 16, height: rh - 2), sel ? rgb(61) : .clear, 4)
            if sel { _ = box(NSRect(x: 0, y: rh / 2 - 9, width: 3, height: 18), accent, 1.5, in: r) }
            if it.id == wanted { r.layer?.borderWidth = 3; r.layer?.borderColor = NSColor.systemYellow.cgColor }
            let isz: CGFloat = big ? 36 : 22
            let icon = NSImageView(image: FileManager.default.fileExists(atPath: it.path)
                ? NSWorkspace.shared.icon(forFile: it.path) : NSWorkspace.shared.icon(for: .pdf))
            icon.frame = NSRect(x: 12, y: (rh - isz) / 2 - 1, width: isz, height: isz); r.addSubview(icon)
            text(it.name, 14, .regular, .white, NSRect(x: 22 + isz, y: big ? 12 : 9, width: lw - 90, height: 18), in: r)
            if big { text(it.isApp ? "App" : "Document", 12, .regular, rgb(190), NSRect(x: 22 + isz, y: 31, width: 200, height: 16), in: r) }
            else { text("›", 16, .regular, rgb(190), NSRect(x: lw - 44, y: 7, width: 14, height: 20), in: r) }
            r.addGestureRecognizer(RowClick(id: it.id, target: self, action: #selector(clicked(_:))))
            y += rh
            if y > h - 50 { break }
        }
        // preview of the highlighted result
        guard let it = selected.flatMap({ catalog.byId[$0] }) else { return }
        let pv = box(NSRect(x: lw + 4, y: 112, width: width - lw - 20, height: h - 128), rgb(43), 8)
        let pw = pv.frame.width
        let icon = NSImageView(image: FileManager.default.fileExists(atPath: it.path)
            ? NSWorkspace.shared.icon(forFile: it.path) : NSWorkspace.shared.icon(for: .pdf))
        icon.frame = NSRect(x: pw / 2 - 32, y: 30, width: 64, height: 64); pv.addSubview(icon)
        let name = NSTextField(labelWithString: it.name); name.font = .systemFont(ofSize: 18, weight: .semibold)
        name.textColor = .white; name.alignment = .center; name.frame = NSRect(x: 10, y: 104, width: pw - 20, height: 24)
        name.lineBreakMode = .byTruncatingTail; pv.addSubview(name)
        let kind = NSTextField(labelWithString: it.isApp ? "App" : "Document"); kind.font = .systemFont(ofSize: 12)
        kind.textColor = rgb(190); kind.alignment = .center; kind.frame = NSRect(x: 10, y: 130, width: pw - 20, height: 16)
        pv.addSubview(kind)
        _ = box(NSRect(x: 16, y: 162, width: pw - 32, height: 1), rgb(60), in: pv)
        let acts: [(String, String)] = it.isApp
            ? [("arrow.up.forward.app", "Open"), ("shield.lefthalf.filled", "Run as administrator"),
               ("folder", "Open file location"), ("pin", "Pin to Start"), ("pin", "Pin to taskbar"), ("trash", "Uninstall")]
            : [("arrow.up.forward.app", "Open"), ("folder", "Open file location"), ("doc.on.doc", "Copy path")]
        for (i, (sym, a)) in acts.enumerated() {
            let iv = NSImageView(image: NSImage(systemSymbolName: sym, accessibilityDescription: nil)!)
            iv.contentTintColor = accent; iv.frame = NSRect(x: 22, y: 178 + CGFloat(i) * 34, width: 16, height: 16)
            pv.addSubview(iv)
            text(a, 13, .regular, .white, NSRect(x: 48, y: 177 + CGFloat(i) * 34, width: pw - 60, height: 18), in: pv)
        }
    }

    func icon(_ it: Item) -> NSImage {
        if let i = icons[it.id] { return i }
        let i = it.isApp || FileManager.default.fileExists(atPath: it.path)
            ? NSWorkspace.shared.icon(forFile: it.path) : NSWorkspace.shared.icon(for: .pdf)
        icons[it.id] = i; return i
    }

    @objc func clicked(_ g: RowClick) { selected = g.id; open() }

    var onOpen: ((Item) -> Void)? = nil

    func open() {
        guard let id = selected, let it = catalog.byId[id] else { return }
        if let onOpen { onOpen(it); return }
        NSWorkspace.shared.open(URL(fileURLWithPath: it.path))
        hide()
    }

    func toggle() { panel.isVisible ? hide() : present() }

    /// Lay out the empty-query screen ahead of time, so the hotkey only has
    /// to order the panel in.
    func prepare() {
        field.stringValue = ""
        selected = nil
        if let s = NSScreen.main?.visibleFrame {
            top = s.maxY - s.height * 0.2
            panel.setFrameOrigin(NSPoint(x: s.midX - width / 2, y: top! - fieldH))
        }
        drawn = nil
        show(brain.reset())                               // reset_correct: the recents
    }

    func present() {
        if !field.stringValue.isEmpty || NSScreen.main?.visibleFrame.midX != panel.frame.midX { prepare() }
        // a non-activating panel takes keys without activating the app: no app-switch delay
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
    }

    func hide() {
        fileTimer?.invalidate(); fileQuery?.stop(); fileQuery = nil
        panel.orderOut(nil)
        DispatchQueue.main.async { self.prepare() }
    }
}

// MARK: - Hotkey: Command-Space (Spotlight's own shortcut is turned off)

var launcher: Launcher!

func registerHotKey() {
    var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
        DispatchQueue.main.async { launcher.toggle() }
        return noErr
    }, 1, &spec, nil, nil)
    var ref: EventHotKeyRef?
    RegisterEventHotKey(UInt32(kVK_Space), UInt32(cmdKey),
                        EventHotKeyID(signature: OSType(0x53534348), id: 1),
                        GetApplicationEventTarget(), 0, &ref)
}

// MARK: - Benchmark mode: `SearchLib --bench`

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

// MARK: - Snapshot mode: `SearchLib --snapshot DIR q1 q2 ...`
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

// MARK: - Demo mode: `SearchLib --demo OUT.mov`
// Two panels side by side get the same keystrokes. The left one re-ranks
// from scratch on every keystroke and every update, as launchers usually do
// (a mockup, not Apple's or Microsoft's code). The right one is SearchLib.
// The app films the screen while it plays and prints when each scene starts.

final class Rerank: Brain {
    var index: [Item] = [], query = "", k = 8
    func matches(_ q: String, _ key: String) -> Bool {
        var it = key.makeIterator()
        return q.allSatisfy { c in while let d = it.next() { if d == c { return true } }; return false }
    }
    func rank(_ q: String) -> [Int] {
        let q = Catalog.key(q)
        if q.isEmpty { return index.prefix(k).map(\.id) }
        let m = index.filter { matches(q, $0.key) }
        // newly found documents first ("top hits"), then prefix, word start, rest; A to Z
        func group(_ x: Item) -> Int {
            !x.isApp ? 0 : x.key.hasPrefix(q) ? 1 : x.key.contains(" " + q) ? 2 : 3
        }
        return m.sorted { (group($0), $0.key) < (group($1), $1.key) }.prefix(k).map(\.id)
    }
    func setIndex(_ items: [Item], k: Int) -> [Int] { index = items; self.k = k; return rank(query) }
    func type(_ q: String) -> [Int] { query = q; return rank(q) }
    func reset() -> [Int] { query = ""; return rank("") }
}

final class Backdrop: NSView {
    override func draw(_ r: NSRect) {
        let g = NSGradient(colors: [NSColor(red: 0.16, green: 0.20, blue: 0.45, alpha: 1),
                                    NSColor(red: 0.45, green: 0.22, blue: 0.55, alpha: 1),
                                    NSColor(red: 0.95, green: 0.55, blue: 0.45, alpha: 1)])!
        g.draw(in: bounds, angle: -35)
        for (x, y, rad, c) in [(0.2, 0.3, 0.35, NSColor.systemTeal), (0.8, 0.75, 0.3, NSColor.systemPink),
                               (0.55, 0.15, 0.25, NSColor.systemOrange)] {
            let ctr = NSPoint(x: bounds.width * x, y: bounds.height * y), rr = bounds.width * rad
            NSGradient(starting: c.withAlphaComponent(0.55), ending: c.withAlphaComponent(0))!
                .draw(fromCenter: ctr, radius: 0, toCenter: ctr, radius: rr, options: [])
        }
    }
}

func label(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight = .semibold) -> NSTextField {
    let l = NSTextField(labelWithString: s)
    l.font = .systemFont(ofSize: size, weight: weight); l.textColor = .white
    l.alignment = .center
    l.shadow = { let sh = NSShadow(); sh.shadowBlurRadius = 8; sh.shadowColor = .black.withAlphaComponent(0.35); return sh }()
    return l
}

final class Demo {
    let catalog = Catalog()
    let left: Launcher, right: Launcher
    let back: NSWindow
    let title = label("", 34), subtitle = label("", 18, .regular)
    let leftTag = label("", 17), rightTag = label("SearchLib", 17)
    let keys = label("", 30, .medium)
    let leftVerdict = label("", 17), rightVerdict = label("", 17)
    var steps: [(Double, () -> Void)] = []
    let start = Date()
    var recorder: Process? = nil
    let out: String

    init(out: String) {
        self.out = out
        left = Launcher(catalog: catalog, brain: Rerank(), gather: false)
        left.selectTopRow = true
        right = Launcher(catalog: catalog, brain: Verified(), gather: true)
        let scr = NSScreen.main!.frame
        back = NSWindow(contentRect: scr, styleMask: .borderless, backing: .buffered, defer: false)
        back.level = .screenSaver
        let v = Backdrop(frame: NSRect(origin: .zero, size: scr.size))
        back.contentView = v
        for l in [title, subtitle, leftTag, rightTag, keys, leftVerdict, rightVerdict] { v.addSubview(l) }
        keys.frame = NSRect(x: 0, y: 50, width: scr.width, height: 40)
        for p in [left, right] {
            p.searchFiles = false
            p.panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
            p.onOpen = { [weak self] it in self?.opened(p, it) }
        }
        layout(windows: false)
    }

    func layout(windows: Bool) {
        let scr = NSScreen.main!.frame
        let lw: CGFloat = windows ? 760 : 620, rw: CGFloat = 620, gap: CGFloat = windows ? 40 : 70
        let x0 = scr.midX - (lw + gap + rw) / 2, lx = x0, rx = x0 + lw + gap
        let top = scr.height - 150
        leftTag.frame = NSRect(x: lx, y: top + 14, width: lw, height: 24)
        rightTag.frame = NSRect(x: rx, y: top + 14, width: rw, height: 24)
        leftVerdict.frame = NSRect(x: lx, y: 110, width: lw, height: 24)
        rightVerdict.frame = NSRect(x: rx, y: 110, width: rw, height: 24)
        for (p, x, w) in [(left, lx, lw), (right, rx, rw)] {
            p.width = w; p.top = top
            p.panel.setFrameOrigin(NSPoint(x: x, y: top - p.fieldH))
        }
    }

    func opened(_ p: Launcher, _ it: Item) {
        let ok = it.id == p.wanted
        let v = p === left ? leftVerdict : rightVerdict
        v.stringValue = ok ? "Opened \(it.name)  ✓" : "Opened \(it.name)  ✗  wanted \(p.wanted.flatMap { catalog.byId[$0]?.name } ?? "")"
        v.textColor = ok ? NSColor(red: 0.6, green: 1, blue: 0.65, alpha: 1) : NSColor(red: 1, green: 0.6, blue: 0.6, alpha: 1)
    }

    func at(_ dt: Double, _ f: @escaping () -> Void) { steps.append((dt, f)) }

    func scene(_ name: String, _ t: String, _ sub: String, skin: Skin = .spotlight) {
        at(0.1) { [self] in
            print(String(format: "SCENE %.2f %@", Date().timeIntervalSince(start), name)); fflush(stdout)
            keys.stringValue = ""
            leftVerdict.stringValue = ""; rightVerdict.stringValue = ""
            left.skin = skin
            layout(windows: skin == .windows)
            leftTag.stringValue = skin == .windows ? "Windows Search" : "Spotlight"
            for p in [left, right] {
                p.wanted = nil; p.field.stringValue = ""; p.selected = nil
                _ = p.brain.setIndex(catalog.apps, k: p.k); p.show(p.brain.reset())
            }
        }
        at(1.6) {}
    }

    func type(_ q: String, shown: String, _ pause: Double = 0.45) {
        at(pause) { [self] in
            keys.stringValue = shown
            for p in [left, right] { p.field.stringValue = q; p.show(p.brain.type(q)) }
        }
    }

    func late(_ names: [String], _ pause: Double = 0.9) {
        at(pause) { [self] in
            catalog.files = names.map { catalog.item(path: "/SearchLib Demo/\($0)", name: $0, isApp: false) }
            for p in [left, right] { p.show(p.brain.setIndex(catalog.index, k: p.k)) }
        }
    }

    func want(_ pick: @escaping (Launcher) -> Int?) {
        at(0.05) { [self] in for p in [left, right] { p.wanted = pick(p); p.draw() } }
    }

    func enter(_ pause: Double = 0.25) {
        at(pause) { [self] in keys.stringValue += "  ⏎"; for p in [left, right] { p.open() } }
    }

    func build() {
        let recents = Array(catalog.apps.prefix(8))
        let probe = Rerank(); _ = probe.setIndex(catalog.apps, k: 8)
        // An item on the recents screen whose first letter pushes it off a re-ranked screen.
        let target = recents.dropFirst().first { !probe.type(String($0.key.prefix(1))).contains($0.id) }
            ?? recents[min(2, recents.count - 1)]
        let letter = String(target.key.prefix(1))

        scene("vanish", "You see the app you want. You type its first letter.",
              "\(target.name) is on screen before you type")
        want { _ in target.id }
        at(1.5) {}
        type(letter, shown: letter)
        at(3.0) {}

        let safari = catalog.apps.first { $0.key == "safari" }
        let q = safari != nil ? "sa" : String(recents[0].key.prefix(2))
        scene("late", "You type, see the top hit, press Enter.", "")
        type(String(q.prefix(1)), shown: String(q.prefix(1)))
        type(q, shown: "\(q.prefix(1)) \(q.dropFirst().prefix(1))")
        want { p in p.screen.first }
        at(1.2) {}
        late(["\(q.capitalized)ndbox notes.md", "\(q.capitalized)les forecast.numbers", "\(q.capitalized)lary 2026.pdf"])
        enter(0.35)
        at(3.0) {}

        // The top recent, and a letter in it that is not its first.
        let head = recents[0]
        let inner = head.key.dropFirst().first { c in
            c.isLetter && probe.type(String(c)).first != head.id
        }.map(String.init) ?? String(head.key.prefix(1))
        scene("pinned", "", "")
        want { _ in head.id }
        at(1.2) {}
        type(inner, shown: inner)
        enter(1.0)
        at(3.0) {}

        scene("windows-vanish", "", "", skin: .windows)
        want { _ in target.id }
        at(1.2) {}
        type(letter, shown: letter)
        at(3.0) {}

        scene("windows-late", "", "", skin: .windows)
        type(String(q.prefix(1)), shown: String(q.prefix(1)))
        type(q, shown: "\(q.prefix(1)) \(q.dropFirst().prefix(1))")
        want { p in p.screen.first }
        at(1.2) {}
        late(["\(q.capitalized)ndbox notes.md", "\(q.capitalized)les forecast.numbers", "\(q.capitalized)lary 2026.pdf"])
        enter(0.35)
        at(3.0) {}
        at(0.1) { [self] in print(String(format: "END %.2f", Date().timeIntervalSince(start))); fflush(stdout) }
    }

    func run() {
        NSCursor.hide()
        CGWarpMouseCursorPosition(CGPoint(x: NSScreen.main!.frame.width - 2, y: 2))   // cropped out
        back.orderFrontRegardless()
        left.panel.orderFrontRegardless(); right.panel.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(2.0))     // apps gather
        build()
        let rec = Process()
        rec.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        rec.arguments = ["-v", "-x", "-k", out]
        try? rec.run(); recorder = rec
        RunLoop.main.run(until: Date().addingTimeInterval(1.0))
        print(String(format: "REC %.2f", Date().timeIntervalSince(start))); fflush(stdout)
        for (dt, f) in steps { RunLoop.main.run(until: Date().addingTimeInterval(dt)); f() }
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        rec.interrupt(); rec.waitUntilExit()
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
if let i = CommandLine.arguments.firstIndex(of: "--demo") {
    Demo(out: CommandLine.arguments[i + 1]).run()
    exit(0)
}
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
