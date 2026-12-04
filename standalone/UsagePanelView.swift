import AppKit

// The dropdown's readings, laid out as one panel per provider side by side instead of one
// long column. Each panel is its own column — header, optional chart, aligned rows — so the
// two providers can be compared line by line rather than scrolled past.
//
// This is a single menu item with a custom view: a menu can only stack items vertically, so
// anything that has to sit side by side has to be one view that lays itself out.
final class UsagePanelView: NSView {
    struct Panel {
        let title: String
        let color: NSColor           // provider brand colour, for the header
        let rows: [DetailRow]
        let note: String?            // error / signed-out line, shown under the header
        let noteIsWarning: Bool
        let updated: String?         // local wall clock of the last successful collection
        let series: ChartSeries?     // per-panel chart (stacked mode); nil when shared or off
        var bars: [PaceBar] = []     // segmented pace bars, drawn above the rows
    }

    private let panels: [Panel]
    private let sharedSeries: [ChartSeries]   // overlay mode: one chart across the full width
    private let panelWidth: CGFloat
    private let chartHeight: CGFloat
    private let gap: CGFloat = 18
    private let pad: CGFloat = 14
    private let headerH: CGFloat = 17
    private let noteH: CGFloat = 15
    private let rowH: CGFloat = 17
    private let updatedH: CGFloat = 15
    private let barBlockH: CGFloat = 56   // label row + bar + bucket labels + projection

    // Column stops inside a panel: label, then a right-aligned value, then a right-aligned
    // trailing field flush with the panel's right edge.
    private var valueRight: CGFloat { panelWidth * 0.42 }

    init(panels: [Panel], sharedSeries: [ChartSeries] = [], panelWidth: CGFloat = 244,
         chartHeight: CGFloat = 86, onChartClick: (() -> Void)? = nil) {
        self.panels = panels
        self.sharedSeries = sharedSeries
        self.panelWidth = panelWidth
        self.chartHeight = chartHeight
        let cols = CGFloat(max(1, panels.count))
        let width = pad * 2 + panelWidth * cols + gap * (cols - 1)
        let maxRows = panels.map { $0.rows.count }.max() ?? 0
        let maxBars = panels.map { $0.bars.count }.max() ?? 0
        let hasNote = panels.contains { $0.note != nil }
        let hasUpdated = panels.contains { $0.updated != nil }
        var height = pad + headerH
        if hasNote { height += noteH }
        if !sharedSeries.isEmpty || panels.contains(where: { $0.series != nil }) { height += chartHeight + 6 }
        height += CGFloat(maxBars) * barBlockH
        height += CGFloat(maxRows) * rowH
        if hasUpdated { height += updatedH }
        height += pad - 4
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: height))

        // Charts are real subviews: they draw themselves and own the click that enlarges them.
        let chartY = bounds.maxY - pad - headerH - (hasNote ? noteH : 0) - chartHeight
        if !sharedSeries.isEmpty {
            addSubview(SparkChartView(series: sharedSeries,
                                      frame: NSRect(x: pad, y: chartY, width: width - pad * 2, height: chartHeight),
                                      onClick: onChartClick))
        } else {
            for (i, p) in panels.enumerated() {
                guard let s = p.series else { continue }
                addSubview(SparkChartView(series: [s],
                                          frame: NSRect(x: originX(i), y: chartY, width: panelWidth, height: chartHeight),
                                          onClick: onChartClick))
            }
        }
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    private func originX(_ i: Int) -> CGFloat { pad + (panelWidth + gap) * CGFloat(i) }

    override func draw(_ dirtyRect: NSRect) {
        let headerFont = NSFont.systemFont(ofSize: 11, weight: .semibold)
        let rowFont = NSFont.menuFont(ofSize: 12)
        let smallFont = NSFont.menuFont(ofSize: 10.5)
        let hasNote = panels.contains { $0.note != nil }
        let hasChart = !sharedSeries.isEmpty || panels.contains { $0.series != nil }
        let maxBars = panels.map { $0.bars.count }.max() ?? 0

        for (i, p) in panels.enumerated() {
            let x = originX(i)
            var y = bounds.maxY - pad - headerH

            // Header: the provider's name in its own colour, the one label that says which
            // column you are reading.
            (p.title.uppercased() as NSString).draw(
                at: NSPoint(x: x, y: y + 2),
                withAttributes: [.font: headerFont, .foregroundColor: p.color,
                                 .kern: 0.6])
            y -= hasNote ? noteH : 0
            if let note = p.note {
                (note as NSString).draw(
                    in: NSRect(x: x, y: y + 1, width: panelWidth, height: noteH),
                    withAttributes: [.font: smallFont,
                                     .foregroundColor: p.noteIsWarning ? NSColor.systemRed : NSColor.secondaryLabelColor])
            }
            if hasChart { y -= chartHeight + 6 }   // the chart itself is a subview

            // Pace bars occupy the same number of slots in every column, so the rows below
            // stay aligned across providers even when one has a single window.
            let barsTop = y
            for (k, bar) in p.bars.enumerated() {
                drawBar(bar, color: p.color, x: x, top: barsTop - CGFloat(k) * barBlockH,
                        rowFont: rowFont, smallFont: smallFont)
            }
            y = barsTop - CGFloat(maxBars) * barBlockH

            for row in p.rows {
                y -= rowH
                (row.label as NSString).draw(
                    at: NSPoint(x: x, y: y + 1),
                    withAttributes: [.font: rowFont, .foregroundColor: NSColor.secondaryLabelColor])
                draw(row.value, font: rowFont, color: .labelColor,
                     rightEdge: x + valueRight, y: y + 1)
                guard !row.trailing.isEmpty else { continue }
                draw(row.trailing, font: smallFont, color: .secondaryLabelColor,
                     rightEdge: x + panelWidth, y: y + 2)
            }
            if let up = p.updated {
                y -= updatedH
                ("updated \(up)" as NSString).draw(
                    at: NSPoint(x: x, y: y + 1),
                    withAttributes: [.font: smallFont, .foregroundColor: NSColor.tertiaryLabelColor])
            }
        }

        // A hairline between the columns, so the eye keeps the two apart without a box. It
        // stops short of a shared chart: one plot spans both columns there, and a line through
        // the middle of it would read as a chart border.
        guard panels.count > 1 else { return }
        var top = bounds.maxY - pad + 2
        if !sharedSeries.isEmpty {
            top = bounds.maxY - pad - headerH - (hasNote ? noteH : 0) - chartHeight - 4
        }
        for i in 1 ..< panels.count {
            let lx = originX(i) - gap / 2
            let sep = NSBezierPath()
            sep.move(to: NSPoint(x: lx, y: bounds.minY + pad - 6))
            sep.line(to: NSPoint(x: lx, y: top))
            sep.lineWidth = 1
            NSColor.separatorColor.setStroke()
            sep.stroke()
        }
    }

    // One pace bar: a label row, the segmented bar with its even-pace marker, the bucket
    // labels under the segments wide enough to carry one, and the projection line.
    private func drawBar(_ b: PaceBar, color: NSColor, x: CGFloat, top: CGFloat,
                         rowFont: NSFont, smallFont: NSFont) {
        let tinyFont = NSFont.menuFont(ofSize: 8.5)
        var y = top - rowH
        (b.label as NSString).draw(at: NSPoint(x: x, y: y + 1),
                                   withAttributes: [.font: rowFont, .foregroundColor: NSColor.secondaryLabelColor])
        draw("\(b.pct)%", font: rowFont, color: .labelColor, rightEdge: x + valueRight, y: y + 1)
        // Trailing: the pace ratio in a colour that says how worried to be, then time left.
        var right = x + panelWidth
        if !b.trailing.isEmpty {
            right = draw(b.trailing, font: smallFont, color: .secondaryLabelColor, rightEdge: right, y: y + 2)
        }
        if let r = b.paceRatio {
            let c: NSColor = r > 1.3 ? .systemRed : (r > 1.0 ? .systemOrange : .systemGreen)
            let txt = String(format: "%.1f× pace", r) + (b.trailing.isEmpty ? "" : " · ")
            _ = draw(txt, font: NSFont.menuFont(ofSize: 10.5), color: c, rightEdge: right, y: y + 2)
        }

        // The bar.
        let barH: CGFloat = 9
        y -= 4 + barH
        let track = NSRect(x: x, y: y, width: panelWidth, height: barH)
        let trackPath = NSBezierPath(roundedRect: track, xRadius: 3, yRadius: 3)
        NSColor.quaternaryLabelColor.setFill(); trackPath.fill()
        NSGraphicsContext.saveGraphicsState()
        trackPath.addClip()
        func w(_ pts: Double) -> CGFloat { track.width * CGFloat(pts / 100) }
        var cx = track.minX
        if b.baseline > 0 {
            let bw = w(b.baseline)
            NSColor.secondaryLabelColor.withAlphaComponent(0.35).setFill()
            NSRect(x: cx, y: track.minY, width: bw, height: barH).fill()
            cx += bw
        }
        for (i, v) in b.segments.enumerated() where v > 0 {
            let sw = w(v)
            let alpha: CGFloat = (i == b.currentIndex) ? 1.0 : (i % 2 == 0 ? 0.50 : 0.75)
            color.withAlphaComponent(alpha).setFill()
            // A hairline gap between segments keeps adjacent hours apart.
            NSRect(x: cx, y: track.minY, width: max(sw - 1, 0.5), height: barH).fill()
            cx += sw
        }
        NSGraphicsContext.restoreGraphicsState()
        // Even-pace marker: where the fill would sit if the budget were spent evenly.
        if let e = b.elapsed {
            let mx = track.minX + track.width * CGFloat(e)
            let m = NSBezierPath()
            m.move(to: NSPoint(x: mx, y: track.minY - 3)); m.line(to: NSPoint(x: mx, y: track.maxY + 3))
            m.lineWidth = 1.5
            NSColor.labelColor.setStroke(); m.stroke()
        }

        // Time ruler: the bar's width is the whole window, so tick k of N marks where even
        // pace would put the fill after k hours (or days). Always drawn, whatever the usage.
        y -= 11
        let tiny: [NSAttributedString.Key: Any] = [.font: tinyFont, .foregroundColor: NSColor.tertiaryLabelColor]
        let n = b.bucketLabels.count
        for (i, label) in b.bucketLabels.enumerated() {
            let tx = track.minX + track.width * CGFloat(i + 1) / CGFloat(max(n, 1))
            if i < n - 1 {
                let t = NSBezierPath()
                t.move(to: NSPoint(x: tx, y: track.minY - 2)); t.line(to: NSPoint(x: tx, y: track.minY + 2))
                t.lineWidth = 1
                NSColor.tertiaryLabelColor.setStroke(); t.stroke()
            }
            let ns = label as NSString
            let lw = ns.size(withAttributes: tiny).width
            ns.draw(at: NSPoint(x: min(tx - lw / 2, track.maxX - lw), y: y), withAttributes: tiny)
        }

        if let proj = b.projection {
            y -= 13
            (proj as NSString).draw(at: NSPoint(x: x, y: y),
                                    withAttributes: [.font: NSFont.menuFont(ofSize: 10), .foregroundColor: NSColor.secondaryLabelColor])
        }
    }

    // Draw a right-aligned run ending at `rightEdge`; returns where it starts.
    @discardableResult
    private func draw(_ s: String, font: NSFont, color: NSColor, rightEdge: CGFloat, y: CGFloat) -> CGFloat {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let w = (s as NSString).size(withAttributes: attrs).width
        (s as NSString).draw(at: NSPoint(x: rightEdge - w, y: y), withAttributes: attrs)
        return rightEdge - w
    }
}
