import Cocoa
import QuartzCore

/// The "in use" line under a weekly band: a neon line with a soft gap flowing through it,
/// left to right, without pause.
///
/// The motion is a Core Animation animation, so it runs in the render server: once it is set
/// up the app draws nothing per frame, and the menu bar stays smooth when the Mac is busy.
/// Redrawing the whole status item title 60 times a second for this cost a quarter of a core.
///
/// The view sits over the band's reserved bottom strip (`bandLineStrip` tall) and is flipped:
/// a faint glow at the top, against the band, then the line with a near-white core.
final class InUseLineView: NSView {
    private let host = CALayer()
    private let glow = CALayer()
    private let line = CALayer()
    private let core = CALayer()
    private let mask = CAGradientLayer()
    private var laidOutWidth: CGFloat = -1
    private var color: NSColor = .white
    private let period: CFTimeInterval
    private static let animationKey = "flow"

    init(period: CFTimeInterval) {
        self.period = period
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.addSublayer(host)
        for l in [glow, line, core] { host.addSublayer(l) }
        host.mask = mask
        mask.startPoint = CGPoint(x: 0, y: 0.5)
        mask.endPoint = CGPoint(x: 1, y: 0.5)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    // Decoration only: clicks go to the status item button underneath.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func configure(color: NSColor) {
        guard color != self.color else { return }
        self.color = color
        applyColors()
    }

    private func applyColors() {
        // Resolve dynamic colours under this view's appearance.
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let c = color.cgColor
            let coreColor = (color.blended(withFraction: 0.4, of: .white) ?? .white).cgColor
            glow.backgroundColor = c; glow.opacity = 0.4
            line.backgroundColor = c
            core.backgroundColor = coreColor
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height
        guard w > 0, w != laidOutWidth else { return }
        laidOutWidth = w
        CATransaction.begin(); CATransaction.setDisableActions(true)
        host.frame = bounds
        glow.frame = CGRect(x: 0, y: 0, width: w, height: max(0, h - 2))
        line.frame = CGRect(x: 0, y: h - 2, width: w, height: 2)
        core.frame = CGRect(x: 0, y: h - 1.5, width: w, height: 1)
        // The mask is opaque except for the gap, laid out so that sliding it by `w + gap`
        // carries the gap from just left of the line to just right of it: the line sits
        // over mask [w + gap, 2w + gap] at the start and over [0, w] at the end.
        let gap = max(28, w * 0.32)
        let mw = 2 * w + gap
        mask.frame = CGRect(x: 0, y: 0, width: mw, height: h)
        let o = UIColorStop.opaque, d = UIColorStop.dim, c = UIColorStop.clear
        mask.colors = [o, o, d, c, d, o, o]
        mask.locations = [0, w / mw, (w + 0.3 * gap) / mw, (w + 0.5 * gap) / mw,
                          (w + 0.7 * gap) / mw, (w + gap) / mw, 1].map { NSNumber(value: Double($0)) }
        let a = CABasicAnimation(keyPath: "transform.translation.x")
        a.fromValue = -(w + gap)
        a.toValue = 0
        a.duration = period
        a.repeatCount = .infinity
        a.isRemovedOnCompletion = false
        mask.removeAnimation(forKey: InUseLineView.animationKey)
        mask.add(a, forKey: InUseLineView.animationKey)
        CATransaction.commit()
    }

    /// Change the flow speed without making the gap jump: freeze the current phase into
    /// `timeOffset`, then restart the layer's clock from now at the new rate.
    func setSpeed(_ speed: Double) {
        let s = Float(max(0.05, speed))
        guard abs(mask.speed - s) > 0.01 else { return }
        let now = CACurrentMediaTime()
        let t = mask.convertTime(now, from: nil)
        mask.timeOffset = t
        mask.beginTime = now
        mask.speed = s
    }
}

/// Mask alphas for the gap: the line shows fully, at 35% beside the gap, and not at all in it.
private enum UIColorStop {
    static let opaque = CGColor(gray: 0, alpha: 1)
    static let dim = CGColor(gray: 0, alpha: 0.35)
    static let clear = CGColor(gray: 0, alpha: 0)
}
