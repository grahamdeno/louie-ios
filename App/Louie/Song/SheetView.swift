import UIKit
import LouieEngine

// The song's words and chord bars, drawn with UIKit so the page can be moved and measured to the point.
// Each row is laid out once at the size of the line being played and only drawn smaller, so nothing reflows while a song plays.

/// One part of a chord bar: the chord's name, its beats, and how far through it the song is.
private final class SegmentView: UIView {
    let label = UILabel()
    private let lip = UIView()
    private let sweep = UIView()
    private var ticks: [UIView] = []
    var share: CGFloat = 0 { didSet { if share != oldValue { place() } } }
    /// The chord to hold now: a filled bar with a bright edge.
    var lit = false { didSet { if lit != oldValue { backgroundColor = lit ? Ink.accentSoft : Ink.segment; lip.backgroundColor = lit ? Ink.accentText : Ink.segmentLip; label.textColor = lit ? Ink.text : Ink.accentText; edge() } } }

    init(name: String, beats: Int, font: UIFont) {
        super.init(frame: .zero)
        layer.cornerRadius = 8
        layer.borderWidth = 1
        clipsToBounds = true
        backgroundColor = Ink.segment
        sweep.backgroundColor = Ink.sweep
        lip.backgroundColor = Ink.segmentLip
        label.text = name
        label.font = font
        label.textColor = Ink.accentText
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.4
        addSubview(sweep)
        for _ in 1..<max(1, beats) { let t = UIView(); t.backgroundColor = Ink.tick; ticks.append(t); addSubview(t) }
        addSubview(lip)
        addSubview(label)
        edge()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (v: SegmentView, _: UITraitCollection) in v.edge() }
    }
    required init?(coder: NSCoder) { nil }

    private func edge() { layer.borderWidth = lit ? 2.5 : 1; layer.borderColor = (lit ? Ink.accentText : Ink.segmentEdge).resolvedColor(with: traitCollection).cgColor }
    private func place() { sweep.frame = CGRect(x: 0, y: 0, width: bounds.width * share, height: bounds.height) }

    override func layoutSubviews() {
        super.layoutSubviews()
        lip.frame = CGRect(x: 0, y: 0, width: 2, height: bounds.height)
        let w = label.intrinsicContentSize.width
        label.frame = CGRect(x: 10, y: 0, width: min(w, max(8, bounds.width - 14)), height: bounds.height)
        for (i, t) in ticks.enumerated() {
            let x = bounds.width * CGFloat(i + 1) / CGFloat(ticks.count + 1)
            t.frame = CGRect(x: x, y: 9, width: 1, height: max(0, bounds.height - 18))
            t.isHidden = x < label.frame.maxX + 4
        }
        place()
    }
}

final class SheetRow: UIView {
    let block: Block
    let played: Bool
    fileprivate var segments: [SegmentView] = []
    fileprivate var shares: [CGFloat] = []
    /// The first of this row's chords in the sheet's list.
    var firstChord = 0
    private let bar = UIView()
    private var words: UILabel?
    private var barHeight: CGFloat = 38
    private var tabFont: UIFont?
    private var tabLines: [String] = []
    /// Each segment's left edge, as a share of the row's width.
    private(set) var along: [Double] = []
    /// VoiceOver's double tap.
    var onActivate: (() -> Void)?
    override func accessibilityActivate() -> Bool {
        guard played, let go = onActivate else { return false }
        go()
        return true
    }

    init(block: Block, chords: [SheetChord], beats: Int, size: CGFloat) {
        self.block = block
        played = isPlayedRow(block)
        super.init(frame: .zero)
        layer.anchorPoint = .zero
        isAccessibilityElement = false
        let text = rowText(block)
        func label(_ font: UIFont, _ color: UIColor) {
            let l = UILabel()
            l.numberOfLines = 0
            l.font = font
            l.textColor = color
            l.text = text
            addSubview(l)
            words = l
        }
        switch block {
        case .blank: break
        case .section:
            label(Face.heading.ui(13, .footnote, max: 30), Ink.muted)
            words?.attributedText = NSAttributedString(string: text.uppercased(), attributes: [.kern: 1.1])
        case .tab(let lines):
            tabLines = lines
            tabFont = Face.mono.ui(24 * size, .body, max: 34)
            label(tabFont ?? .systemFont(ofSize: 14), Ink.text)
        case .lyric: label(played ? Face.bold.ui(28 * size, .body, max: 80) : Face.medium.ui(14, .subheadline, max: 32), played ? Ink.text : Ink.muted)
        case .pair: if !text.isEmpty { label(Face.bold.ui(28 * size, .body, max: 80), Ink.text) }
        case .chords: break
        }
        if !chords.isEmpty {
            let f = Face.mono.ui(21, .title3, max: 34)
            barHeight = max(44, f.lineHeight + 14)
            addSubview(bar)
            let bars = Double(max(2, chords.count))
            for c in chords {
                let v = SegmentView(name: c.name, beats: Int((c.share * bars * Double(beats)).rounded()), font: f)
                segments.append(v)
                shares.append(CGFloat(c.share))
                bar.addSubview(v)
            }
        } else if case .chords(let items) = block {
            // a line of notes to read, such as "(hold)"
            label(Face.medium.ui(14, .subheadline, max: 32), Ink.muted)
            words?.text = items.joined(separator: "  ")
        }
        if played {
            isAccessibilityElement = true
            accessibilityTraits = .staticText
            let names = chords.map { $0.name }.joined(separator: ", ")
            if case .tab = block { accessibilityLabel = "Tab" } else if case .chords = block { accessibilityLabel = "Chords: \(names)" } else {
                accessibilityLabel = names.isEmpty ? text : "\(text). Chords: \(names)"
            }
        } else if case .section = block {
            isAccessibilityElement = true
            accessibilityLabel = text
            accessibilityTraits = .header
        } else if !text.isEmpty {
            isAccessibilityElement = true
            accessibilityLabel = text
        }
    }
    required init?(coder: NSCoder) { nil }

    /// Lays the row out for a width and answers its height.
    func lay(_ width: CGFloat) -> CGFloat {
        var y: CGFloat = 0
        if case .blank = block { bounds = CGRect(x: 0, y: 0, width: width, height: 2); return 2 }
        if !segments.isEmpty {
            let gap: CGFloat = 6
            let least: CGFloat = 26
            let room = max(CGFloat(segments.count) * least, width - gap * CGFloat(segments.count - 1))
            // every chord keeps at least a sliver; the rest is shared by how long each lasts
            let free = max(0, room - least * CGFloat(segments.count))
            let widths = shares.map { least + free * $0 }
            var x: CGFloat = 0
            along = []
            for (s, w) in zip(segments, widths) {
                s.frame = CGRect(x: x, y: 0, width: w, height: barHeight)
                along.append(Double(x / max(1, width)))
                x += w + gap
            }
            bar.frame = CGRect(x: 0, y: 0, width: width, height: barHeight)
            y = barHeight
        }
        if let l = words {
            if case .tab = block { l.attributedText = tabText(width) }
            if y > 0 { y += 8 }
            let h = ceil(l.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
            l.frame = CGRect(x: 0, y: y, width: width, height: h)
            y += h
        }
        bounds = CGRect(x: 0, y: 0, width: width, height: y)
        return y
    }

    /// A tab wider than the page is cut into pieces, all six strings together, so its columns stay lined up.
    private func tabText(_ width: CGFloat) -> NSAttributedString {
        guard var f = tabFont else { return NSAttributedString() }
        let one = ("0" as NSString).size(withAttributes: [.font: f]).width
        var fit = max(12, Int(width / max(1, one)))
        let long = tabLines.map { $0.count }.max() ?? 0
        if long > fit, Double(long) <= Double(fit) * 1.25 {
            // a little too wide: smaller letters read better than a last piece of a few columns
            f = f.withSize(f.pointSize * width / (one * CGFloat(long)) * 0.995)
            fit = long
        }
        var out: [String] = []
        var at = 0
        while at < long {
            if at > 0 { out.append("") }
            out += tabLines.map { String($0.dropFirst(at).prefix(fit)) }
            at += fit
        }
        let p = NSMutableParagraphStyle()
        p.lineBreakMode = .byClipping
        return NSAttributedString(string: out.joined(separator: "\n"), attributes: [.font: f, .foregroundColor: Ink.text, .paragraphStyle: p])
    }

    var litChords: Int { segments.filter { $0.lit }.count }
    func color(_ c: UIColor) { if played { words?.textColor = c } }

    func paint(chord: Int?, share: CGFloat, playing: Bool) {
        for (i, s) in segments.enumerated() {
            let here = chord.map { firstChord + i == $0 } ?? false
            s.share = playing && here ? share : 0
            s.lit = playing && here
            s.alpha = playing && chord.map { firstChord + i < $0 } == true ? 0.45 : 1
        }
    }
}

/// The scrolling page: the song's head on top, then its rows.
final class SheetView: UIScrollView {
    private(set) var rows: [SheetRow] = []
    private(set) var chords: [SheetChord] = []
    private var head: UIView?
    private let side = UIView()
    private var laidWidth: CGFloat = 0
    private var laidHeight: CGFloat = 0
    private var sheetTop: CGFloat = 0
    private var natural: CGFloat = 0
    private var rowY: [CGFloat] = []
    private(set) var page = PageLayout(screen: 0, sheetTop: 0, rows: [], chords: [])
    /// Where the song was paused: the page as it rests, and as it was while playing.
    private var paused: (rest: CGFloat, playing: CGFloat)?
    /// The line being sung and the line whose bar holds the chord, as last drawn.
    private(set) var lastPainted: (row: Int, chordRow: Int)?
    /// Room under the sheet: the bar's height, and more while a song plays.
    var barHeight: CGFloat = 120 { didSet { if barHeight != oldValue { setNeedsLayout() } } }
    private(set) var playing = false
    var onMeasure: () -> Void = {}
    var onActivate: (Int) -> Void = { _ in }
    private let margin: CGFloat = 20

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentInsetAdjustmentBehavior = .never
        alwaysBounceVertical = true
        showsVerticalScrollIndicator = false
        backgroundColor = Ink.base
        side.backgroundColor = Ink.accentText
        side.layer.cornerRadius = 1.5
        side.isHidden = true
        side.isAccessibilityElement = false
        addSubview(side)
    }
    required init?(coder: NSCoder) { nil }

    func set(head view: UIView) {
        head?.removeFromSuperview()
        head = view
        view.backgroundColor = .clear
        addSubview(view)
        laidWidth = 0
        setNeedsLayout()
    }

    func set(blocks: [Block], beats: Int, size: CGFloat) {
        rows.forEach { $0.removeFromSuperview() }
        chords = chordsOnSheet(blocks)
        var first = 0
        rows = blocks.enumerated().map { i, b in
            let mine = chords.filter { $0.row == i }
            let r = SheetRow(block: b, chords: mine, beats: beats, size: size)
            r.firstChord = first
            r.onActivate = { [weak self] in self?.onActivate(i) }
            first += mine.count
            addSubview(r)
            return r
        }
        laidWidth = 0
        paused = nil
        lastPainted = nil
        setNeedsLayout()
    }

    /// The song's head changed its height.
    func headChanged() { laidWidth = 0; setNeedsLayout() }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.width != laidWidth || bounds.height != laidHeight else { sizeContent(); return }
        laidWidth = bounds.width
        laidHeight = bounds.height
        let width = bounds.width - margin * 2
        let h = head.map { ceil($0.sizeThatFits(CGSize(width: bounds.width, height: .greatestFiniteMagnitude)).height) } ?? 0
        head?.frame = CGRect(x: 0, y: 0, width: bounds.width, height: h)
        rowY = []
        sheetTop = h
        var y: CGFloat = 0
        var places: [PageLayout.Row] = []
        for (i, r) in rows.enumerated() {
            var name: String?
            if case .section(let t) = r.block { name = t; if i > 0 { y += 18 } }
            let height = r.lay(width)
            rowY.append(y)
            places.append(PageLayout.Row(y: Double(y), height: Double(height), played: r.played, section: name))
            y += height + (name != nil ? 6 : r.played ? 22 : 8)
        }
        if h + y != natural { paused = nil }
        natural = h + y
        placeRows()
        page = PageLayout(screen: Double(bounds.height), sheetTop: Double(sheetTop), rows: places,
                          chords: chordPlaces(rows: places, chords: chords, along: rows.flatMap { $0.along }))
        lastPainted = nil
        sizeContent()
        onMeasure()
    }

    /// While a song plays there is room for its last line to reach the reading line.
    private func sizeContent() {
        var bottom = barHeight + 24
        if playing, let end = page.endScroll { bottom = max(bottom, CGFloat(end) + 60 + bounds.height - natural) }
        let size = CGSize(width: bounds.width, height: natural + bottom)
        if contentSize != size { contentSize = size }
        page.limit = Double(max(0, size.height - bounds.height))
    }

    /// The song ended, so there is no place to come back to.
    func forgetPause() { paused = nil }

    /// Play would carry on from a pause: the player hasn't scrolled away from it.
    var carriesOn: Bool { paused.map { abs(contentOffset.y - $0.rest) < 24 } ?? false }

    /// The scroll that Play would start from.
    var playingOffset: Double { Double(max(0, carriesOn ? paused?.playing ?? contentOffset.y : contentOffset.y)) }

    /// `place` is where the song stopped, when that isn't where the page is now.
    func setPlaying(_ on: Bool, at place: CGFloat? = nil) {
        playing = on
        lastPainted = nil
        let y = place ?? contentOffset.y // before the page changes its length
        sizeContent()
        var to = max(0, y)
        if !on {
            // the end of a song plays further up the page than the page rests
            to = min(to, restingLimit)
            paused = (to, y)
            rest(nil)
        } else {
            if carriesOn, let p = paused { to = p.playing }
            paused = nil
        }
        if to != contentOffset.y { contentOffset.y = to }
    }

    private func placeRows() {
        for (r, y) in zip(rows, rowY) { r.center = CGPoint(x: margin, y: sheetTop + y) }
    }

    /// The furthest the page scrolls when nothing plays.
    var restingLimit: CGFloat { max(0, natural + barHeight + 24 - bounds.height) }

    private func scale(_ r: SheetRow, _ s: CGFloat) { r.transform = r.played ? CGAffineTransform(scaleX: s, y: s) : .identity }

    /// Not playing: every line reads the same. `picked` is the line playing would start from.
    func rest(_ picked: Int?) {
        for (i, r) in rows.enumerated() {
            scale(r, 25.0 / 28)
            r.alpha = 1
            r.color(Ink.text)
            r.paint(chord: nil, share: 0, playing: false)
            r.accessibilityHint = r.played ? "Double tap to play from this line" : nil
            if r.played { r.accessibilityTraits = i == picked ? [.staticText, .selected] : .staticText }
            if i == picked { mark(r, 25.0 / 28) }
        }
        if picked == nil { side.isHidden = true }
    }

    private func mark(_ r: SheetRow, _ s: CGFloat) {
        side.isHidden = false
        side.frame = CGRect(x: 8, y: r.center.y + 2, width: 3, height: max(8, r.bounds.height * s - 4))
    }

    /// Playing: the line being played is full size, the next a little smaller, and the rest fade with distance.
    /// The engine keeps to the line where a chord began. Here the line being sung is marked, even when it carries on with the same chord.
    /// With a recording whose lines are timed, `second` and each chord's own time say which chord sounds.
    func paint(_ p: SongPlace, second: Double? = nil, times: [Double?] = []) {
        guard rows.indices.contains(p.row), page.rows.count == rows.count else { return }
        // the page rests on whole points, so a line may stop just short of the reading line
        let now = page.screen * readAt - page.sheetTop + Double(contentOffset.y) + 0.5
        let sung = page.rows.lastIndex { $0.played && $0.y <= now } ?? page.rows.firstIndex { $0.played } ?? p.row
        // before the first chord nothing is lit, unless that chord is on this line
        var chord = page.chords.lastIndex { $0.at <= now } ?? (page.chords.first?.row == sung ? 0 : nil)
        var part: Double?
        // when the recording and the page are on different lines, such as while a finger moves the page, the page wins
        if let s = second, times.count == page.chords.count, let byPage = chord, let i = times.lastIndex(where: { ($0 ?? .infinity) <= s }), page.chords[i].row == page.chords[byPage].row {
            chord = i
            if i + 1 < times.count, let a = times[i], let b = times[i + 1], b > a { part = min(1, (s - a) / (b - a)) }
        }
        // a line without chords of its own is played on the chord before it, so that chord stays lit where it is
        let chordRow = chord.map { page.chords[$0].row } ?? sung
        let after = rows.indices.filter { $0 > sung && rows[$0].played }
        let next = after.first
        if lastPainted?.row != sung || lastPainted?.chordRow != chordRow {
            for (i, r) in rows.enumerated() where r.played {
                scale(r, i == sung ? 1 : i == next ? 25.0 / 28 : 22.0 / 28)
                r.color(i == sung ? Ink.text : Ink.lyricNext)
                if i != chordRow { r.paint(chord: nil, share: 0, playing: true) }
            }
            mark(rows[sung], 1)
            lastPainted = (sung, chordRow)
        }
        if chord == nil { rows[sung].paint(chord: nil, share: 0, playing: true) }
        if let c = chord, rows.indices.contains(chordRow) {
            let from = page.chords[c].at
            let to = c + 1 < page.chords.count ? page.chords[c + 1].at : from + 48
            rows[chordRow].paint(chord: c, share: CGFloat(part ?? max(0, min(1, (now - from) / max(1, to - from)))), playing: true)
        }
        fade(now: sung, full: after.dropFirst().first ?? next ?? sung, lit: chordRow)
    }

    private func fade(now: Int, full: Int, lit: Int) {
        let y0 = contentOffset.y
        let top = rows[now].center.y - y0
        let fullTop = rows[full].center.y - y0
        let screen = bounds.height
        let roof = min(top - 1, max(40, top * 0.25))
        for (i, r) in rows.enumerated() {
            let y = r.center.y - y0
            if y > screen + 40 || y < -400 { continue }
            var o: CGFloat = 1
            if y < top - 1, r.played { o = max(0, min(1, (y - roof) / max(1, top - roof))) * 0.85 } else if y > fullTop + 1, r.played { o = max(0.12, 1 - (y - fullTop) / max(80, screen - fullTop)) }
            if i == lit { o = max(o, 0.7) }
            if r.alpha != o { r.alpha = o }
        }
    }

    /// The line nearest a height on the page, and how far down that line it is, to find the same words after they change size.
    func spot(at y: CGFloat) -> (row: Int, share: CGFloat)? {
        guard let i = rows.indices.last(where: { rows[$0].center.y <= y }) else { return nil }
        return (i, (y - rows[i].center.y) / max(1, rows[i].bounds.height))
    }
    func height(of s: (row: Int, share: CGFloat)) -> CGFloat? {
        rows.indices.contains(s.row) ? rows[s.row].center.y + s.share * rows[s.row].bounds.height : nil
    }

    /// The played row under a touch.
    func row(at p: CGPoint) -> Int? { rows.firstIndex { $0.played && $0.frame.insetBy(dx: -20, dy: -8).contains(p) } }
}
