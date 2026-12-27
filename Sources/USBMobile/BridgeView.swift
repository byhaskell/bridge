import AppKit

/// Міст між Mac і телефоном: зведений, коли файли доступні, розведений, коли ні.
final class BridgeView: NSView {
    struct Transfer {
        var share: Double
        var toPhone: Bool
    }

    var hasPhone = false { didSet { needsDisplay = true } }
    var transfer: Transfer? { didSet { needsDisplay = true } }
    var isOpenForFiles = false { didSet { if isOpenForFiles != oldValue { moveLeaves() } } }

    private static let raisedAngle: CGFloat = 0.72
    private static let lampCount = 14

    private var angle = BridgeView.raisedAngle
    private var timer: Timer?

    override var intrinsicContentSize: NSSize { NSSize(width: 330, height: 104) }
    override var mouseDownCanMoveWindow: Bool { true }

    private func moveLeaves() {
        timer?.invalidate()
        let start = angle
        let end = isOpenForFiles ? 0 : Self.raisedAngle
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            angle = end
            needsDisplay = true
            return
        }
        let began = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            let time = min(1, Date().timeIntervalSince(began) / 0.7)
            let eased = time * time * (3 - 2 * time)
            self.angle = start + (end - start) * eased
            self.needsDisplay = true
            if time == 1 { timer.invalidate() }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let deck: CGFloat = 26
        let left: CGFloat = 66
        let right = bounds.width - 40
        let span = right - left
        let pylons = [left + span * 0.27, right - span * 0.27]
        let leaf = (pylons[1] - pylons[0]) / 2

        drawDevice("laptopcomputer", size: 44, centerX: 30, bottom: deck - 9, alpha: 1)
        drawDevice("iphone", size: 40, centerX: bounds.width - 18, bottom: deck - 9, alpha: hasPhone ? 1 : 0.25)

        /// Точка настилу на відстані `distance` від пілона, у бік `direction`; середина піднімається.
        func deckPoint(_ pylon: Int, _ distance: CGFloat, toCenter: Bool) -> NSPoint {
            let direction: CGFloat = (pylon == 0) == toCenter ? 1 : -1
            guard toCenter else { return NSPoint(x: pylons[pylon] + direction * distance, y: deck) }
            return NSPoint(
                x: pylons[pylon] + direction * distance * cos(angle), y: deck + distance * sin(angle))
        }

        let stays = NSBezierPath()
        stays.lineWidth = 1
        let road = NSBezierPath()
        road.lineWidth = 3.5
        road.lineCapStyle = .round
        for pylon in 0...1 {
            let top = NSPoint(x: pylons[pylon], y: bounds.height - 8)
            let side = pylon == 0 ? pylons[0] - left : right - pylons[1]
            for step in 1...4 {
                let share = CGFloat(step) / 4
                for (length, toCenter) in [(side, false), (leaf, true)] {
                    stays.move(to: NSPoint(x: top.x, y: top.y - CGFloat(4 - step) * 7))
                    stays.line(to: deckPoint(pylon, length * share * 0.94, toCenter: toCenter))
                }
            }
            road.move(to: deckPoint(pylon, side, toCenter: false))
            road.line(to: NSPoint(x: pylons[pylon], y: deck))
            road.line(to: deckPoint(pylon, leaf, toCenter: true))
            road.move(to: NSPoint(x: pylons[pylon], y: 6))
            road.line(to: top)
        }
        NSColor.white.withAlphaComponent(0.45).setStroke()
        stays.stroke()
        NSColor.white.setStroke()
        road.stroke()

        if let transfer { drawLamps(transfer, left: left, right: right, deck: deck) }
    }

    private func drawLamps(_ transfer: Transfer, left: CGFloat, right: CGFloat, deck: CGFloat) {
        let lit = Int((transfer.share * Double(Self.lampCount)).rounded())
        for index in 0..<Self.lampCount {
            let position = transfer.toPhone ? index : Self.lampCount - 1 - index
            let x = left + (right - left) * (CGFloat(position) + 0.5) / CGFloat(Self.lampCount)
            let isLit = index < lit
            (isLit ? Theme.lamp : NSColor.white.withAlphaComponent(0.35)).setFill()
            let radius: CGFloat = isLit ? 4 : 2.5
            NSBezierPath(ovalIn: NSRect(x: x - radius, y: deck + 9 - radius, width: radius * 2, height: radius * 2))
                .fill()
        }
    }

    private func drawDevice(_ name: String, size: CGFloat, centerX: CGFloat, bottom: CGFloat, alpha: CGFloat) {
        let color = NSColor.white.withAlphaComponent(alpha)
        let configuration = NSImage.SymbolConfiguration(pointSize: size, weight: .light)
            .applying(.init(hierarchicalColor: color))
        guard
            let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(configuration)
        else { return }
        image.draw(in: NSRect(
            x: centerX - image.size.width / 2, y: bottom, width: image.size.width, height: image.size.height))
    }
}
