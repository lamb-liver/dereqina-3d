import AppKit
import QuartzCore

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
    var showsGlyph = true

    private static let systemHintFont = NSFont.systemFont(ofSize: 12, weight: .medium)
    private static let dialogueFont: NSFont = {
        guard let url = PetRuntime.resources?.appendingPathComponent("fonts/NaikaiFont-Regular.ttf"),
              let provider = CGDataProvider(url: url as CFURL),
              let font = CGFont(provider) else { return systemHintFont }
        return CTFontCreateWithGraphicsFont(font, 12, nil, nil)
    }()

    var usesDialogueFont = false

    static func font(dialogue: Bool) -> NSFont {
        dialogue ? dialogueFont : systemHintFont
    }

    static func width(for text: String, dialogue: Bool = false, showsGlyph: Bool = true) -> CGFloat {
        let size = (text as NSString).size(withAttributes: [.font: font(dialogue: dialogue)])
        return ceil(size.width) + (showsGlyph ? 40 : 24)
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
        if showsGlyph {
            if let f = batteryFraction {
                PetIcons.drawBatteryCell(in: iconRect, fraction: f, outline: PetIcons.lime, fill: PetIcons.lime, casing: nil)
            } else {
                PetIcons.drawGlyph(glyph, in: iconRect, color: accent)
            }
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingMiddle
        let attrs: [NSAttributedString.Key: Any] = [
            .paragraphStyle: paragraph,
            .font: Self.font(dialogue: usesDialogueFont),
            .foregroundColor: NSColor(calibratedWhite: 0.96, alpha: 1)
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        let textX: CGFloat = showsGlyph ? 32 : 12
        let textPad: CGFloat = showsGlyph ? 40 : 24
        let rect = NSRect(x: textX, y: bounds.midY - size.height / 2, width: max(0, bounds.width - textPad), height: ceil(size.height))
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
