import AppKit
import QuartzCore

// ============================================================================
// PetIcons · 內建向量圖示（CoreGraphics 路徑，零外部素材檔，Retina 銳利）
// 造型參考開源 Lucide / Phosphor（ISC / MIT）的幾何語彙，配色採絕區零
// 新艾利都／空洞風格：深色半透明膠囊 + 螢光萊姆綠 #C6F600 描邊。
// 不使用任何官方遊戲素材，避免著作權疑慮。
// ============================================================================

enum PetGlyph: String {
    case coffee, drop, battery, heart, note, sleep, sparkle, bang, question
    case menu, passThrough, passOff, hide, close, power, bell, settings, pin
    case walk, stay, quiet, hand, sun, clock, timer, display, folder, link
    case refresh, check, warning, info, stand, stretch, smile, tuck, boot, kick

    static func emote(_ text: String) -> PetGlyph? {
        switch text {
        case "☕️", "☕": return .coffee
        case "💧": return .drop
        case "⚡️", "⚡": return .battery
        case "♥", "❤️", "❤": return .heart
        case "♪", "♫": return .note
        case "zZ", "zz", "Zzz": return .sleep
        case "✦", "✨": return .sparkle
        case "!": return .bang
        case "?": return .question
        default: return nil
        }
    }

    static func menu(_ symbol: String) -> PetGlyph? {
        switch symbol {
        case "xmark.circle", "xmark.circle.fill": return .close
        case "cursorarrow": return .passThrough
        case "timer": return .timer
        case "clock": return .clock
        case "bell": return .bell
        case "cup.and.saucer": return .coffee
        case "drop": return .drop
        case "bolt.fill": return .battery
        case "battery.50": return .battery
        case "slider.horizontal.3": return .settings
        case "sparkle", "sparkles": return .sparkle
        case "heart": return .heart
        case "pin", "mappin": return .pin
        case "power", "power.circle": return .power
        case "figure.walk", "figure.walk.motion": return .walk
        case "figure.stand": return .stand
        case "figure.arms.open": return .stretch
        case "face.smiling": return .smile
        case "moon", "moon.zzz": return .sleep
        case "sun.max": return .sun
        case "hand.wave", "hand.draw": return .hand
        case "display": return .display
        case "folder": return .folder
        case "shoeprints.fill": return .boot
        case "person": return .stay
        default: return nil
        }
    }
}

enum PetIcons {
    static let lime = NSColor(srgbRed: 0xC6 / 255.0, green: 0xF6 / 255.0, blue: 0x00 / 255.0, alpha: 1)
    static let limeSoft = NSColor(srgbRed: 0x9E / 255.0, green: 0xF0 / 255.0, blue: 0x1A / 255.0, alpha: 1)
    static let ink = NSColor(srgbRed: 0.075, green: 0.082, blue: 0.07, alpha: 0.92)
    static let inkEdge = NSColor(srgbRed: 0.30, green: 0.32, blue: 0.27, alpha: 1)

    private static var cache: [String: NSImage] = [:]

    /// 24×24 設計格座標 → 目標矩形（y 由上往下書寫，內部翻轉）。
    private struct Pen {
        let rect: NSRect
        let s: CGFloat
        init(_ rect: NSRect) {
            self.rect = rect
            self.s = min(rect.width, rect.height) / 24.0
        }
        func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
            NSPoint(x: rect.minX + (rect.width - 24 * s) / 2 + x * s, y: rect.maxY - (rect.height - 24 * s) / 2 - y * s)
        }
        func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect {
            let o = p(x, y + h)
            return NSRect(x: o.x, y: o.y, width: w * s, height: h * s)
        }
        func line(_ pts: [(CGFloat, CGFloat)], close: Bool = false) -> NSBezierPath {
            let path = NSBezierPath()
            guard let first = pts.first else { return path }
            path.move(to: p(first.0, first.1))
            for q in pts.dropFirst() { path.line(to: p(q.0, q.1)) }
            if close { path.close() }
            return path
        }
        func curve(_ start: (CGFloat, CGFloat), _ segments: [((CGFloat, CGFloat), (CGFloat, CGFloat), (CGFloat, CGFloat))], close: Bool = false) -> NSBezierPath {
            let path = NSBezierPath()
            path.move(to: p(start.0, start.1))
            for seg in segments { path.curve(to: p(seg.2.0, seg.2.1), controlPoint1: p(seg.0.0, seg.0.1), controlPoint2: p(seg.1.0, seg.1.1)) }
            if close { path.close() }
            return path
        }
        func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSBezierPath {
            NSBezierPath(ovalIn: r(x, y, w, h))
        }
        func round(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ radius: CGFloat) -> NSBezierPath {
            NSBezierPath(roundedRect: r(x, y, w, h), xRadius: radius * s, yRadius: radius * s)
        }
        func stroke(_ path: NSBezierPath, _ width: CGFloat = 1.9) {
            path.lineWidth = width * s
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.stroke()
        }
    }

    static func drawGlyph(_ glyph: PetGlyph, in rect: NSRect, color: NSColor, batteryFraction: CGFloat = 1) {
        let pen = Pen(rect)
        color.setStroke()
        color.setFill()
        switch glyph {
        case .coffee:
            pen.stroke(pen.round(4, 8.5, 13, 9.5, 2.2))
            pen.stroke(pen.curve((17, 10.5), [((21.5, 10.5), (21.5, 15.5), (17, 15.5))]))
            pen.stroke(pen.line([(7.5, 3), (7.5, 5.5)]), 1.6)
            pen.stroke(pen.line([(11, 2.5), (11, 5.5)]), 1.6)
            pen.stroke(pen.line([(3, 21), (19, 21)]), 1.8)
        case .drop:
            let drop = pen.curve((12, 2.8), [
                ((12, 2.8), (5, 10.4), (5, 14.6)),
                ((5, 18.6), (8.1, 21.4), (12, 21.4)),
                ((15.9, 21.4), (19, 18.6), (19, 14.6)),
                ((19, 10.4), (12, 2.8), (12, 2.8))
            ], close: true)
            pen.stroke(drop)
            pen.stroke(pen.curve((8.6, 14.8), [((8.6, 16.8), (9.8, 18), (11.4, 18.2))]), 1.5)
        case .battery:
            drawBatteryCell(in: rect, fraction: batteryFraction, outline: color, fill: color, casing: nil)
        case .heart:
            let heart = pen.curve((12, 20.8), [
                ((4.2, 15.6), (2.6, 11.6), (2.9, 8.8)),
                ((3.2, 5.6), (5.6, 3.6), (8.2, 3.6)),
                ((10, 3.6), (11.3, 4.6), (12, 5.8)),
                ((12.7, 4.6), (14, 3.6), (15.8, 3.6)),
                ((18.4, 3.6), (20.8, 5.6), (21.1, 8.8)),
                ((21.4, 11.6), (19.8, 15.6), (12, 20.8))
            ], close: true)
            heart.fill()
        case .note:
            pen.oval(4, 15.2, 6.2, 4.8).fill()
            pen.stroke(pen.line([(10, 17.4), (10, 4.2), (19, 6.4), (19, 9.6), (10, 7.4)]), 1.8)
        case .sleep:
            pen.stroke(pen.line([(4, 9), (10.5, 9), (4, 16), (10.5, 16)]), 1.8)
            pen.stroke(pen.line([(13.5, 4), (20, 4), (13.5, 10.5), (20, 10.5)]), 1.8)
        case .sparkle:
            let star = pen.curve((12, 2.5), [
                ((12.8, 8.4), (15.6, 11.2), (21.5, 12)),
                ((15.6, 12.8), (12.8, 15.6), (12, 21.5)),
                ((11.2, 15.6), (8.4, 12.8), (2.5, 12)),
                ((8.4, 11.2), (11.2, 8.4), (12, 2.5))
            ], close: true)
            star.fill()
        case .bang:
            pen.stroke(pen.line([(12, 4.5), (12, 14)]), 2.6)
            pen.oval(10.5, 17.4, 3, 3).fill()
        case .question:
            pen.stroke(pen.curve((8.2, 8.6), [
                ((8.2, 5.4), (10, 3.8), (12.2, 3.8)),
                ((14.6, 3.8), (16.2, 5.5), (16.2, 7.6)),
                ((16.2, 10.4), (12, 10.6), (12, 14))
            ]), 2.2)
            pen.oval(10.5, 17.6, 3, 3).fill()
        case .menu:
            for y: CGFloat in [6, 12, 18] { pen.oval(10.4, y - 1.6, 3.2, 3.2).fill() }
        case .passThrough:
            pen.stroke(pen.line([(5.5, 3.5), (5.5, 17.5), (9.2, 14.2), (11.6, 19.8), (14, 18.7), (11.6, 13.3), (16.6, 13.1)], close: true), 1.7)
            pen.stroke(pen.line([(17.5, 4), (20.5, 4), (20.5, 7)]), 1.6)
        case .passOff:
            pen.stroke(pen.line([(5.5, 3.5), (5.5, 17.5), (9.2, 14.2), (11.6, 19.8), (14, 18.7), (11.6, 13.3), (16.6, 13.1)], close: true), 1.7)
            pen.stroke(pen.line([(16.5, 3.5), (21, 8)]), 1.8)
            pen.stroke(pen.line([(21, 3.5), (16.5, 8)]), 1.8)
        case .hide:
            pen.stroke(pen.curve((2.8, 12), [((5.6, 6.8), (18.4, 6.8), (21.2, 12))]), 1.8)
            pen.stroke(pen.curve((2.8, 12), [((5.6, 17.2), (18.4, 17.2), (21.2, 12))]), 1.8)
            pen.stroke(pen.line([(4, 20), (20, 4)]), 1.8)
        case .close:
            pen.stroke(pen.line([(6.5, 6.5), (17.5, 17.5)]), 2.2)
            pen.stroke(pen.line([(17.5, 6.5), (6.5, 17.5)]), 2.2)
        case .power:
            pen.stroke(pen.curve((7.4, 6.2), [
                ((4.6, 8.2), (3.6, 11.6), (4.6, 14.6)),
                ((6, 18.6), (10.4, 20.8), (14.4, 19.4)),
                ((18.6, 17.9), (20.6, 13.4), (19.2, 9.4)),
                ((18.6, 7.9), (17.7, 6.9), (16.6, 6.2))
            ]), 1.9)
            pen.stroke(pen.line([(12, 3), (12, 11)]), 2.0)
        case .bell:
            pen.stroke(pen.curve((5, 17), [
                ((6.6, 15.4), (7, 13.6), (7, 10.5)),
                ((7, 7), (9, 4.5), (12, 4.5)),
                ((15, 4.5), (17, 7), (17, 10.5)),
                ((17, 13.6), (17.4, 15.4), (19, 17))
            ]), 1.8)
            pen.stroke(pen.line([(4, 17), (20, 17)]), 1.8)
            pen.stroke(pen.curve((10, 19.6), [((10.6, 21), (13.4, 21), (14, 19.6))]), 1.6)
        case .settings:
            for (y, knob): (CGFloat, CGFloat) in [(6.5, 9), (12, 15.5), (17.5, 7.5)] {
                pen.stroke(pen.line([(4, y), (20, y)]), 1.7)
                color.setFill()
                pen.oval(knob - 2, y - 2, 4, 4).fill()
            }
        case .pin:
            pen.stroke(pen.line([(9, 3.5), (15, 3.5)]), 1.8)
            pen.stroke(pen.line([(10, 3.5), (10, 9.5), (7, 12.5), (17, 12.5), (14, 9.5), (14, 3.5)]), 1.8)
            pen.stroke(pen.line([(12, 12.5), (12, 20.5)]), 1.8)
        case .walk:
            pen.oval(10.2, 2.6, 3.6, 3.6).fill()
            pen.stroke(pen.line([(12.4, 8), (11, 13.5)]), 2.0)
            pen.stroke(pen.line([(12.2, 9), (16, 11), (17.6, 9)]), 1.8)
            pen.stroke(pen.line([(12.2, 9), (8.4, 11.4), (6.6, 10.4)]), 1.8)
            pen.stroke(pen.line([(11, 13.5), (14.6, 16.6), (15.4, 21)]), 2.0)
            pen.stroke(pen.line([(11, 13.5), (8.6, 17.4), (6.4, 20.6)]), 2.0)
        case .stand:
            pen.oval(10.2, 2.6, 3.6, 3.6).fill()
            pen.stroke(pen.line([(12, 7.4), (12, 14)]), 2.0)
            pen.stroke(pen.line([(12, 9), (7.6, 12.4)]), 1.8)
            pen.stroke(pen.line([(12, 9), (16.4, 12.4)]), 1.8)
            pen.stroke(pen.line([(12, 14), (9.4, 21)]), 2.0)
            pen.stroke(pen.line([(12, 14), (14.6, 21)]), 2.0)
        case .stretch:
            pen.oval(10.2, 3.2, 3.6, 3.6).fill()
            pen.stroke(pen.line([(12, 8), (12, 14.5)]), 2.0)
            pen.stroke(pen.line([(12, 9.5), (5.5, 4.5)]), 1.8)
            pen.stroke(pen.line([(12, 9.5), (18.5, 4.5)]), 1.8)
            pen.stroke(pen.line([(12, 14.5), (9.4, 21)]), 2.0)
            pen.stroke(pen.line([(12, 14.5), (14.6, 21)]), 2.0)
        case .smile:
            pen.stroke(pen.oval(3.5, 3.5, 17, 17), 1.8)
            pen.oval(8, 9, 1.9, 1.9).fill()
            pen.oval(14.1, 9, 1.9, 1.9).fill()
            pen.stroke(pen.curve((8, 13.8), [((9.6, 16.6), (14.4, 16.6), (16, 13.8))]), 1.7)
        case .stay:
            pen.stroke(pen.oval(3.5, 3.5, 17, 17), 1.8)
            pen.oval(9.2, 6.6, 5.6, 5.6).fill()
            pen.stroke(pen.curve((6.8, 17.4), [((8, 13.8), (16, 13.8), (17.2, 17.4))]), 1.8)
        case .quiet:
            pen.stroke(pen.curve((19.5, 14.5), [
                ((17.6, 15.4), (15.4, 15.6), (13.4, 14.8)),
                ((9.2, 13.2), (7.4, 8.4), (9.6, 4.4)),
                ((6, 5.2), (3.8, 8.8), (4.4, 12.6)),
                ((5.2, 17.4), (9.8, 20.6), (14.4, 19.4)),
                ((16.8, 18.8), (18.6, 17), (19.5, 14.5))
            ], close: true), 1.8)
        case .hand:
            pen.stroke(pen.line([(9, 12), (9, 5.2)]), 1.8)
            pen.stroke(pen.line([(12, 11.5), (12, 3.6)]), 1.8)
            pen.stroke(pen.line([(15, 11.8), (15, 4.8)]), 1.8)
            pen.stroke(pen.curve((9, 12), [((7.4, 10.2), (5, 10.6), (5.2, 13)), ((5.4, 16.4), (7.6, 20.6), (12, 20.6)), ((16.6, 20.6), (18.4, 17.4), (18.2, 13.6)), ((18.2, 11.8), (18, 9.4), (18, 8.4))]), 1.8)
        case .sun:
            pen.stroke(pen.oval(8, 8, 8, 8), 1.8)
            for i in 0..<8 {
                let a = CGFloat(i) * .pi / 4
                pen.stroke(pen.line([(12 + cos(a) * 6.6, 12 + sin(a) * 6.6), (12 + cos(a) * 9, 12 + sin(a) * 9)]), 1.7)
            }
        case .clock, .timer:
            pen.stroke(pen.oval(4, 4.5, 16, 16), 1.8)
            pen.stroke(pen.line([(12, 8), (12, 12.5), (15, 14.2)]), 1.8)
            if glyph == .timer { pen.stroke(pen.line([(9.5, 2.4), (14.5, 2.4)]), 1.8) }
        case .display:
            pen.stroke(pen.round(3, 4.5, 18, 12.5, 2), 1.8)
            pen.stroke(pen.line([(9, 20.5), (15, 20.5)]), 1.8)
            pen.stroke(pen.line([(12, 17), (12, 20.5)]), 1.8)
        case .folder:
            pen.stroke(pen.line([(3.5, 18.5), (3.5, 6), (9, 6), (11, 8.4), (20.5, 8.4), (20.5, 18.5)], close: true), 1.8)
        case .link:
            pen.stroke(pen.curve((10, 14), [((8.4, 15.6), (6.2, 15.6), (4.8, 14.2)), ((3.4, 12.8), (3.4, 10.6), (4.8, 9.2)), ((6.4, 7.6), (8.4, 6), (10, 4.6))]), 1.8)
            pen.stroke(pen.line([(9, 15), (15, 9)]), 1.8)
            pen.stroke(pen.curve((14, 10), [((15.6, 8.4), (17.8, 8.4), (19.2, 9.8)), ((20.6, 11.2), (20.6, 13.4), (19.2, 14.8)), ((17.6, 16.4), (15.6, 18), (14, 19.4))]), 1.8)
        case .refresh:
            pen.stroke(pen.curve((19.4, 12), [((19.4, 16.2), (16.1, 19.5), (12, 19.5)), ((8.6, 19.5), (5.8, 17.4), (4.9, 14.4))]), 1.8)
            pen.stroke(pen.curve((4.6, 12), [((4.6, 7.8), (7.9, 4.5), (12, 4.5)), ((15.4, 4.5), (18.2, 6.6), (19.1, 9.6))]), 1.8)
            pen.stroke(pen.line([(19.6, 4.6), (19.4, 9.8), (14.4, 9.4)]), 1.8)
        case .check:
            pen.stroke(pen.line([(4.5, 12.5), (9.8, 17.6), (19.5, 6.8)]), 2.2)
        case .warning:
            pen.stroke(pen.line([(12, 3.5), (21.5, 20), (2.5, 20)], close: true), 1.8)
            pen.stroke(pen.line([(12, 9.5), (12, 14)]), 1.9)
            pen.oval(11, 16.2, 2, 2).fill()
        case .info:
            pen.stroke(pen.oval(3.5, 3.5, 17, 17), 1.8)
            pen.stroke(pen.line([(12, 11), (12, 16.5)]), 1.9)
            pen.oval(11, 7, 2, 2).fill()
        case .tuck:
            pen.stroke(pen.curve((5, 19), [((5, 9), (8, 4), (13, 4)), ((18, 4), (20, 9), (19, 14))]), 1.8)
            pen.stroke(pen.curve((9, 19.5), [((9, 13), (11, 9.5), (14.5, 9))]), 1.8)
        case .boot, .kick:
            pen.stroke(pen.line([(7, 3.5), (12.5, 3.5), (12.5, 13), (18.5, 15.5), (20, 18), (19.5, 20.5), (7, 20.5)], close: true), 1.8)
        }
    }

    /// 絕區零風格電池：傾斜切割的深色金屬外殼 + 分段螢光萊姆綠電量格。
    static func drawBatteryCell(in rect: NSRect, fraction: CGFloat, outline: NSColor, fill: NSColor, casing: NSColor?) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let s = min(rect.width / 26.0, rect.height / 24.0)
        ctx.saveGState()
        ctx.translateBy(x: rect.midX, y: rect.midY)
        ctx.rotate(by: 14 * .pi / 180)
        ctx.translateBy(x: -13 * s, y: -12 * s)
        // 以左下為原點的格座標（設計格 26×24）
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * s, y: (24 - y) * s) }
        let body = CGMutablePath()
        body.move(to: pt(4.2, 4.0))
        body.addLine(to: pt(19.4, 4.0))
        body.addLine(to: pt(21.6, 6.4))
        body.addLine(to: pt(21.6, 20.0))
        body.addLine(to: pt(3.0, 20.0))
        body.addLine(to: pt(2.2, 6.6))
        body.closeSubpath()
        if let casing {
            ctx.addPath(body)
            ctx.setFillColor(casing.cgColor)
            ctx.fillPath()
        }
        ctx.addPath(body)
        ctx.setStrokeColor(outline.cgColor)
        ctx.setLineWidth(1.7 * s)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        // 頂端電極
        let cap = CGRect(x: pt(9.2, 0).x, y: pt(0, 3.4).y, width: 5.2 * s, height: 1.9 * s)
        ctx.setFillColor(outline.cgColor)
        ctx.fill(cap)
        // 四段斜切電量格
        let f = max(0, min(1, fraction))
        let segments = 4
        for i in 0..<segments {
            let yTop = 6.4 + CGFloat(segments - 1 - i) * 3.25
            let seg = CGMutablePath()
            seg.move(to: pt(6.0, yTop))
            seg.addLine(to: pt(18.6, yTop))
            seg.addLine(to: pt(18.0, yTop + 2.3))
            seg.addLine(to: pt(5.4, yTop + 2.3))
            seg.closeSubpath()
            let level = max(0, min(1, f * CGFloat(segments) - CGFloat(i)))
            ctx.addPath(seg)
            if level >= 0.999 {
                ctx.setFillColor(fill.cgColor)
                ctx.fillPath()
            } else if level > 0.001 {
                ctx.saveGState()
                ctx.addPath(seg)
                ctx.clip()
                let box = seg.boundingBox
                ctx.setFillColor(fill.cgColor)
                ctx.fill(CGRect(x: box.minX, y: box.minY, width: box.width * level, height: box.height))
                ctx.restoreGState()
                ctx.addPath(seg)
                ctx.setStrokeColor(fill.withAlphaComponent(0.55).cgColor)
                ctx.setLineWidth(0.8 * s)
                ctx.strokePath()
            } else {
                ctx.setStrokeColor(fill.withAlphaComponent(0.38).cgColor)
                ctx.setLineWidth(0.8 * s)
                ctx.strokePath()
            }
        }
        ctx.restoreGState()
    }

    static func glyph(_ glyph: PetGlyph, size: CGFloat = 16, color: NSColor = .black, template: Bool = true) -> NSImage {
        let key = "g|\(glyph.rawValue)|\(size)|\(template)|\(template ? "" : color.description)"
        if let hit = cache[key] { return hit }
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            drawGlyph(glyph, in: rect, color: template ? .black : color)
            return true
        }
        image.isTemplate = template
        cache[key] = image
        return image
    }

    /// 選單項目用圖示：已知 SF Symbol 名稱改用統一向量圖；未知則退回系統符號。
    static func menuIcon(_ symbol: String) -> NSImage? {
        guard let g = PetGlyph.menu(symbol) else { return NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        return glyph(g, size: 16)
    }

    static func zzzBattery(current: Int?, max maxValue: Int = 240, size: NSSize = NSSize(width: 20, height: 18), colored: Bool = true) -> NSImage {
        let cap = Swift.max(1, maxValue)
        let fraction = current.map { CGFloat(Swift.max(0, Swift.min(cap, $0))) / CGFloat(cap) } ?? 0
        let key = "b|\(Int(fraction * 1000))|\(size.width)x\(size.height)|\(colored)|\(current == nil)"
        if let hit = cache[key] { return hit }
        let image = NSImage(size: size, flipped: false) { rect in
            if colored {
                drawBatteryCell(in: rect, fraction: fraction, outline: lime, fill: current == nil ? lime.withAlphaComponent(0.5) : lime, casing: ink)
            } else {
                drawBatteryCell(in: rect, fraction: fraction, outline: .black, fill: .black, casing: nil)
            }
            return true
        }
        image.isTemplate = !colored
        cache[key] = image
        return image
    }

    /// 狀態列圖示：簡約角色側影（雙馬尾＋連帽外套輪廓），template 自動適應深淺選單列。
    static func statusIcon(indicator: NSColor?) -> NSImage {
        let key = "s|\(indicator?.description ?? "-")"
        if let hit = cache[key] { return hit }
        let image = NSImage(size: NSSize(width: 19, height: 18), flipped: false) { rect in
            let body = NSRect(x: 0, y: 0, width: 18, height: 18)
            // 帶彩色指示點時不能用 template，改用 labelColor 隨選單列外觀變化
            let ink: NSColor = indicator == nil ? .black : .labelColor
            ink.setFill()
            ink.setStroke()
            // 頭髮：圓頂 + 兩側垂下的髮束
            let hair = NSBezierPath()
            hair.move(to: NSPoint(x: 3.0, y: 2.2))
            hair.curve(to: NSPoint(x: 9.0, y: 16.6), controlPoint1: NSPoint(x: 2.2, y: 9.5), controlPoint2: NSPoint(x: 4.6, y: 16.6))
            hair.curve(to: NSPoint(x: 15.0, y: 2.2), controlPoint1: NSPoint(x: 13.4, y: 16.6), controlPoint2: NSPoint(x: 15.8, y: 9.5))
            hair.line(to: NSPoint(x: 12.9, y: 3.4))
            hair.curve(to: NSPoint(x: 12.6, y: 10.2), controlPoint1: NSPoint(x: 13.4, y: 6.4), controlPoint2: NSPoint(x: 13.4, y: 8.8))
            hair.line(to: NSPoint(x: 5.4, y: 10.2))
            hair.curve(to: NSPoint(x: 5.1, y: 3.4), controlPoint1: NSPoint(x: 4.6, y: 8.8), controlPoint2: NSPoint(x: 4.6, y: 6.4))
            hair.close()
            hair.fill()
            // 臉
            NSBezierPath(ovalIn: NSRect(x: 5.6, y: 8.3, width: 6.8, height: 6.6)).fill()
            // 頭頂小帽簷（招牌帽）
            let brim = NSBezierPath(roundedRect: NSRect(x: 4.2, y: 14.2, width: 9.6, height: 1.7), xRadius: 0.85, yRadius: 0.85)
            brim.fill()
            NSBezierPath(roundedRect: NSRect(x: 6.4, y: 15.2, width: 5.2, height: 2.4), xRadius: 1.1, yRadius: 1.1).fill()
            // 身體／外套
            let coat = NSBezierPath()
            coat.move(to: NSPoint(x: 5.6, y: 7.6))
            coat.line(to: NSPoint(x: 12.4, y: 7.6))
            coat.line(to: NSPoint(x: 14.2, y: 0.6))
            coat.line(to: NSPoint(x: 3.8, y: 0.6))
            coat.close()
            coat.fill()
            if let indicator {
                // 先挖空一圈，讓指示點在任何背景都清楚
                NSGraphicsContext.current?.compositingOperation = .destinationOut
                NSBezierPath(ovalIn: NSRect(x: 12.6, y: 11.6, width: 6.4, height: 6.4)).fill()
                NSGraphicsContext.current?.compositingOperation = .sourceOver
                indicator.setFill()
                NSBezierPath(ovalIn: NSRect(x: 13.5, y: 12.5, width: 4.6, height: 4.6)).fill()
            }
            _ = body
            return true
        }
        image.isTemplate = indicator == nil
        cache[key] = image
        return image
    }

    /// 深色半透明膠囊徽章 + 螢光描邊 + 向量圖示（取代系統 emoji 情緒圖示）。
    static func drawBadge(glyph: PetGlyph, in rect: NSRect, accent: NSColor, alpha: CGFloat, batteryFraction: CGFloat = 1) {
        guard alpha > 0.01, let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.setAlpha(alpha)
        let radius = rect.height * 0.34
        let pill = NSBezierPath(roundedRect: rect.insetBy(dx: 0.6, dy: 0.6), xRadius: radius, yRadius: radius)
        ctx.saveGState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 3
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        shadow.shadowColor = NSColor(calibratedWhite: 0, alpha: 0.45)
        shadow.set()
        ink.setFill()
        pill.fill()
        ctx.restoreGState()
        accent.withAlphaComponent(0.95).setStroke()
        pill.lineWidth = max(1.0, rect.height * 0.055)
        pill.stroke()
        // 左上角的斜切裝飾線（新艾利都 UI 常見的切角語彙）
        let notch = NSBezierPath()
        notch.move(to: NSPoint(x: rect.minX + rect.height * 0.18, y: rect.maxY - rect.height * 0.30))
        notch.line(to: NSPoint(x: rect.minX + rect.height * 0.30, y: rect.maxY - rect.height * 0.16))
        accent.withAlphaComponent(0.8).setStroke()
        notch.lineWidth = max(1, rect.height * 0.05)
        notch.stroke()
        let inset = rect.height * 0.19
        let iconRect = rect.insetBy(dx: inset, dy: inset)
        if glyph == .battery {
            drawBatteryCell(in: iconRect.insetBy(dx: -iconRect.width * 0.06, dy: 0), fraction: batteryFraction, outline: lime, fill: lime, casing: nil)
        } else {
            drawGlyph(glyph, in: iconRect, color: accent)
        }
        ctx.restoreGState()
    }
}

// ============================================================================
// 懸停工具列與提示膠囊：讓選單、穿透、收起／關閉永遠找得到
// ============================================================================

final class PetChromePanel: NSPanel {
    convenience init(size: NSSize, hasShadow: Bool = true) {
        self.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                  backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hidesOnDeactivate = false
        self.hasShadow = hasShadow
    }

    convenience init(overlay: NSView) {
        self.init(size: overlay.frame.size)
        ignoresMouseEvents = true
        contentView = overlay
        alphaValue = 0
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class ToolbarButton: NSAccessibilityElement {
    weak var bar: PetHoverBarView?
    let index: Int

    init(bar: PetHoverBarView, index: Int, label: String) {
        self.bar = bar
        self.index = index
        super.init()
        setAccessibilityParent(bar)
        setAccessibilityRole(.button)
        setAccessibilityLabel(label)
        let width = PetHoverBarView.buttonWidth
        setAccessibilityFrameInParentSpace(NSRect(x: 4 + CGFloat(index)*width, y: 0,
                                                   width: width, height: bar.bounds.height))
    }

    override func isAccessibilityEnabled() -> Bool { bar?.canActivate == true }
    override func accessibilityPerformPress() -> Bool {
        guard let bar, bar.canActivate, let owner = bar.owner else { return false }
        owner.hoverBarActivated(index, anchor: bar)
        return true
    }
}

final class PetHoverBarView: NSView {
    weak var owner: Companion3D?
    var hoverIndex = -1 { didSet { if oldValue != hoverIndex { needsDisplay = true } } }
    static let buttonWidth: CGFloat = 34
    static let barSize = NSSize(width: Product.hoverBarWidth, height: Product.hoverBarHeight)
    private var machine = Product.HoverMachine()
    var isPressingButton: Bool { machine.pressed >= 0 }
    var tracking: Bool { Product.hoverVisible(machine) }

    func updateHover(_ sample: Product.HoverSample) -> Bool {
        Product.updateHover(&machine, sample)
    }

    func resetHover() {
        machine = Product.HoverMachine()
        hoverIndex = -1
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func index(at point: NSPoint) -> Int {
        guard bounds.contains(point), window?.ignoresMouseEvents == false else { return -1 }
        let x = point.x - 4
        guard x >= 0 else { return -1 }
        let i = Int(x / Self.buttonWidth)
        return (0..<Product.hoverButtonCount).contains(i) ? i : -1
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil))
    }
    override func mouseMoved(with event: NSEvent) { hoverIndex = index(at: convert(event.locationInWindow, from: nil)) }
    override func mouseExited(with event: NSEvent) { hoverIndex = -1 }
    override func mouseDown(with event: NSEvent) {
        hoverIndex = index(at: convert(event.locationInWindow, from: nil))
        Product.hoverPress(&machine, index: hoverIndex)
    }
    override func mouseDragged(with event: NSEvent) {
        hoverIndex = index(at: convert(event.locationInWindow, from: nil))
    }
    override func mouseUp(with event: NSEvent) {
        let i = index(at: convert(event.locationInWindow, from: nil))
        let activated = Product.hoverRelease(&machine, index: i, inside: i >= 0)
        guard activated >= 0 else { return }
        owner?.hoverBarActivated(activated, anchor: self)
    }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .toolbar }
    override func accessibilityLabel() -> String? { "德蕾琪娜工具列" }
    var canActivate: Bool {
        window?.isVisible == true && window?.ignoresMouseEvents == false && owner?.canOpenPetMenu == true
    }
    private lazy var buttons = (0..<Product.hoverButtonCount).map {
        ToolbarButton(bar: self, index: $0, label: buttonLabel($0))
    }
    override func accessibilityChildren() -> [Any]? { canActivate ? buttons : [] }
    private func buttonLabel(_ i: Int) -> String {
        switch i {
        case 0: return "選單"
        case 1: return (owner?.passThrough ?? false) ? "恢復互動" : "滑鼠穿透"
        case 2: return "立即收起"
        default: return "結束德蕾琪娜 3D"
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let pill = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), xRadius: 9, yRadius: 9)
        PetIcons.ink.setFill()
        pill.fill()
        PetIcons.lime.withAlphaComponent(0.85).setStroke()
        pill.lineWidth = 1.2
        pill.stroke()
        let passing = owner?.passThrough ?? false
        let glyphs: [PetGlyph] = [.menu, passing ? .passOff : .passThrough, .hide, .power]
        for i in 0..<Product.hoverButtonCount {
            let cell = NSRect(x: 4 + CGFloat(i) * Self.buttonWidth, y: 3, width: Self.buttonWidth, height: bounds.height - 6)
            if hoverIndex == i {
                PetIcons.lime.withAlphaComponent(0.18).setFill()
                let highlight = NSBezierPath(roundedRect: cell.insetBy(dx: 1, dy: 0), xRadius: 6, yRadius: 6)
                highlight.fill()
                if NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast {
                    NSColor.white.setStroke()
                    highlight.stroke()
                }
            }
            let icon = cell.insetBy(dx: 8, dy: 3)
            ctx.saveGState()
            if i == 3 {
                PetIcons.drawGlyph(.power, in: NSRect(x: cell.minX + 8, y: cell.midY - 8, width: 16, height: 16), color: NSColor(srgbRed: 1, green: 0.45, blue: 0.42, alpha: 1))
            } else {
                PetIcons.drawGlyph(glyphs[i], in: NSRect(x: icon.midX - 8.5, y: cell.midY - 8.5, width: 17, height: 17), color: hoverIndex == i ? PetIcons.lime : NSColor(calibratedWhite: 0.94, alpha: 1))
            }
            ctx.restoreGState()
            if i > 0 {
                NSColor(calibratedWhite: 1, alpha: 0.12).setFill()
                NSRect(x: cell.minX, y: 8, width: 1, height: bounds.height - 16).fill()
            }
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        refreshToolTips()
    }

    func refreshToolTips() {
        removeAllToolTips()
        for i in 0..<Product.hoverButtonCount {
            let cell = NSRect(x: 4 + CGFloat(i) * Self.buttonWidth, y: 0, width: Self.buttonWidth, height: bounds.height)
            let tip: String
            switch i {
            case 0: tip = "選單（也可在她身上按右鍵）"
            case 1: tip = Safety.menuTitle(buttonLabel(i), chord: owner?.passHotkey ?? HotkeyChord())
            case 2: tip = Safety.menuTitle(buttonLabel(i), chord: owner?.hideHotkey ?? HotkeyChord())
            default: tip = buttonLabel(i)
            }
            addToolTip(cell, owner: tip as NSString, userData: nil)
        }
    }
}

final class PetHintView: NSView {
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func accessibilityValue() -> Any? { text }

    var glyph: PetGlyph = .info
    var text = "" { didSet { needsDisplay = true } }
    var accent: NSColor = PetIcons.lime
    var batteryFraction: CGFloat? = nil

    static func width(for text: String) -> CGFloat {
        let size = (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .medium)])
        return ceil(size.width) + 40
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        let pill = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), xRadius: bounds.height * 0.32, yRadius: bounds.height * 0.32)
        PetIcons.ink.setFill()
        pill.fill()
        accent.withAlphaComponent(0.9).setStroke()
        pill.lineWidth = 1.2
        pill.stroke()
        let iconRect = NSRect(x: 9, y: bounds.midY - 9, width: 18, height: 18)
        if let f = batteryFraction {
            PetIcons.drawBatteryCell(in: iconRect, fraction: f, outline: PetIcons.lime, fill: PetIcons.lime, casing: nil)
        } else {
            PetIcons.drawGlyph(glyph, in: iconRect, color: accent)
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingMiddle
        let attrs: [NSAttributedString.Key: Any] = [
            .paragraphStyle: paragraph,
            .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor(calibratedWhite: 0.96, alpha: 1)
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        let rect = NSRect(x: 32, y: bounds.midY - size.height / 2, width: max(0, bounds.width - 40), height: ceil(size.height))
        (text as NSString).draw(in: rect, withAttributes: attrs)
    }
}

struct EmoteParticle {
    let text: String
    let color: NSColor
    var age: Double = 0
    var duration: Double = 1.35
    let startXFrac: CGFloat
    let startYFrac: CGFloat
    let driftX: CGFloat
}

final class PetCloseButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// Native menu view. The slider never activates the application or opens a panel.
final class WidthControl: NSView {
    let slider = NSSlider(value:144,minValue:108,maxValue:216,target:nil,action:nil)
    let label = NSTextField(labelWithString:"")
    var changed: ((Int)->Void)?
    init(width:Int, deferred:Bool, current:Int) {
        super.init(frame:NSRect(x:0,y:0,width:254,height:62))
        let title = NSTextField(labelWithString:deferred ? "目前 \(current) pt" : "自由縮放")
        title.font = NSFont.systemFont(ofSize:12,weight:.medium)
        title.frame = NSRect(x:17,y:35,width:123,height:18)
        label.font = NSFont.monospacedDigitSystemFont(ofSize:12,weight:.medium)
        label.alignment = .right
        label.frame = NSRect(x:132,y:35,width:105,height:18)
        slider.frame = NSRect(x:14,y:7,width:226,height:24)
        slider.setAccessibilityLabel("角色寬度，單位為點")
        slider.setAccessibilityHelp(deferred ? "停穩後套用，亦可從下方選單逐點調整。" : "可從下方選單逐點調整。")
        slider.isContinuous = true
        slider.target = self
        slider.action = #selector(slide(_:))
        addSubview(title); addSubview(label); addSubview(slider)
        displayWidth(width)
    }
    required init?(coder:NSCoder) { fatalError("Programmatic control") }
    private func displayWidth(_ value:Int) {
        slider.integerValue = value
        slider.setAccessibilityValueDescription("\(value) 點")
        label.stringValue = "\(value) pt · \(Int((Double(value)*100/144).rounded()))%"
    }
    @objc func slide(_ sender:NSSlider) {
        let value = Int(sender.doubleValue.rounded())
        displayWidth(value)
        changed?(value)
    }
}
