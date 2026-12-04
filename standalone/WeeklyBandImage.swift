import Cocoa

/// Draws one provider's menu bar figures over a weekly-usage progress bar.
///
/// The bar is split into `cells` equal parts (one per day of the weekly window) and filled to
/// `fraction`. Text over the filled part is drawn with `inverted` (the caller inverts what
/// would vanish on the fill, such as a tag in the bar's own colour); text over the unfilled
/// track is drawn with `normal`. A strip `bandLineStrip` tall is left empty under the bar for
/// the "in use" line, which `InUseLineView` draws and animates on top of the image.
///
/// Returns the image and the y offset its text attachment needs so the text inside sits on
/// the same baseline as the plain text around it.
/// Height of the empty strip under the bar that the "in use" line occupies.
let bandLineStrip: CGFloat = 3

func weeklyBandImage(normal: NSAttributedString, inverted: NSAttributedString, font: NSFont,
                     fill: NSColor, inverseInk: NSColor, fraction: Double, cells: Int = 7,
                     elapsed: Double? = nil) -> (image: NSImage, baselineOffset: CGFloat) {
    let textSize = normal.size()
    let padX: CGFloat = 4
    // The bar is slim (cap height plus a margin) so strips above and below it can carry the
    // time marker and the "in use" line on the menu bar background, clear of the figures,
    // while the image stays about as tall as a full-height bar. Both strips are always
    // reserved, so bands line up and the layout never shifts when either appears.
    let barHeight = ceil(font.capHeight) + 3
    let markerStrip: CGFloat = 3.5
    let lineStrip = bandLineStrip
    let size = NSSize(width: ceil(textSize.width) + padX * 2, height: lineStrip + barHeight + markerStrip)
    // Centre the bar on the cap height, like a character; the text baseline inside the image
    // is then the line's baseline.
    let attachY = ((font.capHeight - barHeight) / 2).rounded() - lineStrip
    let baselineInImage = -attachY
    let textOrigin = NSPoint(x: padX, y: baselineInImage + font.descender)
    let frac = CGFloat(min(1, max(0, fraction)))

    let image = NSImage(size: size, flipped: false) { full in
        let rect = NSRect(x: 0, y: lineStrip, width: full.width, height: barHeight)   // the bar itself
        let radius: CGFloat = 4
        let shape = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        let fillX = (rect.width * frac).rounded()
        let filled = NSRect(x: 0, y: rect.minY, width: fillX, height: rect.height)
        // Text clips span the full image height, so tall glyphs are not cut at the bar's top.
        let filledText = NSRect(x: 0, y: 0, width: fillX, height: full.height)
        let emptyText = NSRect(x: fillX, y: 0, width: rect.width - fillX, height: full.height)

        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        // Track, then the filled part. The track is neutral (menu bar ink, not the brand
        // colour) so it stays visible over a wallpaper of the same hue as the fill.
        NSColor.labelColor.withAlphaComponent(0.18).setFill()
        rect.fill()
        // Deep, nearly opaque fill; the caller draws the text over it in `inverseInk`.
        fill.withAlphaComponent(0.92).setFill()
        filled.fill()
        // Day dividers: faint on the track, inverse-coloured on the fill.
        for k in 1..<cells {
            let x = (rect.width * CGFloat(k) / CGFloat(cells)).rounded() - 0.5
            let line = NSRect(x: x, y: rect.minY, width: 1, height: rect.height)
            (x < fillX ? inverseInk.withAlphaComponent(0.35) : NSColor.labelColor.withAlphaComponent(0.25)).setFill()
            line.fill(using: .sourceOver)
        }
        NSGraphicsContext.restoreGraphicsState()

        // Time marker: a small ▼ just above the bar, on the menu bar background, at how far
        // through the week now is; fill past it means usage is ahead of an even pace. Drawn in
        // menu bar ink (black on a light bar, white on a dark one), clear of the figures.
        if let e = elapsed {
            let mx = min(rect.width - 3.5, max(3.5, (rect.width * CGFloat(min(1, max(0, e)))).rounded()))
            let tri = NSBezierPath()
            tri.move(to: NSPoint(x: mx - 3.5, y: full.maxY))
            tri.line(to: NSPoint(x: mx + 3.5, y: full.maxY))
            tri.line(to: NSPoint(x: mx, y: rect.maxY + 0.5))   // 3 pt tall
            tri.close()
            NSColor.labelColor.setFill()
            tri.fill()
        }

        // Text: inverse over the fill, normal over the track.
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: filledText).addClip()
        inverted.draw(at: textOrigin)
        NSGraphicsContext.restoreGraphicsState()
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: emptyText).addClip()
        normal.draw(at: textOrigin)
        NSGraphicsContext.restoreGraphicsState()
        return true
    }
    return (image, attachY)
}
