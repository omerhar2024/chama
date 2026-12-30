// The live icon at the bottom of the screen: a drop of liquid plasma.
// Blue: it hears you, and your voice moves it. Violet and turning: thinking. Warm waves: talking. Gold with rings, and a
// small golden strip above it: it waits for your yes or no. Grey and still: muted. Red and still with a crossed-out microphone: the microphone is off.
import AppKit
import MetalKit

final class Bar: NSView, MTKViewDelegate {
    enum Mode { case listening, thinking, talking, asking }
    /// Set every time it is shown, so this is also what wakes the drawing.
    var mode = Mode.listening { didSet { (pane.isPaused, rest) = (false, 0) } }
    var text = "" { didSet { layOut() } }
    /// The question it waits with, and beside it Yes and No, both the same. The colour of the drop alone didn't say that it was your turn. At
    /// first this was a big golden card with "Waiting for your yes": it hid what you were deciding about, and often enough the answer is no.
    /// Now you see through it, and it is never higher than two lines: what doesn't fit, you hear.
    var ask: String? { didSet { if ask != oldValue { layOut(); breathe() } } }
    /// Only Yes and No: you have just heard the question.
    var brief = false { didSet { if brief != oldValue { layOut() } } }
    var muted = false
    var micOff = false { didSet { layOut() } }
    /// You clicked Yes or No. *hand*: with your own hand. A click that a program makes, this one or any other assistant on this Mac, must never
    /// be able to agree for you.
    var clicked: (_ yes: Bool, _ hand: Bool) -> Void = { _, _ in }
    /// What is at that place of the strip: Yes, No or neither. Only there the mouse belongs to it; everywhere else clicks go through.
    func answer(at p: NSPoint) -> Bool? {
        guard ask != nil, !note.isHidden, !micOff else { return nil }
        let q = answers.convert(p, from: self)
        return answers.bounds.contains(q) ? q.x < answers.bounds.midX : nil
    }
    override func mouseUp(with e: AppKit.NSEvent) {
        if let yes = answer(at: convert(e.locationInWindow, from: nil)) { clicked(yes, Self.byHand(e.cgEvent)) }
    }
    override func acceptsFirstMouse(for _: AppKit.NSEvent?) -> Bool { true }
    /// macOS writes into every event which program made it; 0: none, a mouse or a trackpad did.
    static func byHand(_ e: CGEvent?) -> Bool { e.map { $0.getIntegerValueField(.eventSourceUnixProcessID) == 0 } ?? false }
    /// 0...1: your voice, or its own while it talks.
    var level: () -> Float = { 0 }
    var size: NSSize { NSSize(width: max(Self.side, words.width + 2 * glow), height: Self.side + (note.isHidden ? 0 : words.height - 4 + glow)) }
    private var glow: CGFloat { ask == nil ? 0 : 12 }  // room for the light around the strip
    private var inset: NSSize { ask == nil ? NSSize(width: 13, height: 5.5) : NSSize(width: brief ? 5 : 13, height: 5) }

    static let side: CGFloat = 66  // with room for the glow; the drop itself is about 38 wide
    private let pane = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice()), label = NSTextField(labelWithString: ""), note = NSView(), sign = NSImageView(), answers = Answers()
    /// As wide as its words. A question gets one line, a long one two about as long as each other.
    private var asking: NSSize {
        guard ask != nil, !brief else { return .zero }
        let all = label.sizeThatFits(NSSize(width: 5000, height: 100)).width, s = label.sizeThatFits(NSSize(width: all <= Self.wide ? Self.wide : min(Self.wide, all / 2 + 30), height: 100))
        return NSSize(width: ceil(s.width), height: ceil(s.height))
    }
    private static let wide: CGFloat = 270
    private var words: NSSize {
        guard !note.isHidden else { return .zero }
        guard ask != nil else { let s = label.sizeThatFits(NSSize(width: 420, height: 300)); return NSSize(width: ceil(s.width) + 26, height: ceil(s.height) + 11) }
        return NSSize(width: asking.width + (brief ? 0 : 10) + Answers.size.width + inset.width + 5, height: max(asking.height, Answers.size.height) + 2 * inset.height)
    }
    private lazy var queue = pane.device?.makeCommandQueue()
    private lazy var paint: MTLRenderPipelineState? = {
        guard let g = pane.device, let l = try? g.makeLibrary(source: Self.shader, options: nil) else { return nil }
        let d = MTLRenderPipelineDescriptor()
        (d.vertexFunction, d.fragmentFunction) = (l.makeFunction(name: "whole"), l.makeFunction(name: "plasma"))
        d.colorAttachments[0].pixelFormat = .bgra8Unorm
        return try? g.makeRenderPipelineState(descriptor: d)
    }()
    private var mind = Mind(), unseen = 0, rest = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        (pane.delegate, pane.preferredFramesPerSecond, pane.isPaused, pane.autoResizeDrawable) = (self, 60, true, false)
        (pane.colorPixelFormat, pane.colorspace, pane.clearColor) = (.bgra8Unorm, CGColorSpace(name: CGColorSpace.sRGB), MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0))
        pane.layer?.isOpaque = false
        note.wantsLayer = true
        note.layer?.cornerRadius = 13
        (label.font, label.textColor, label.lineBreakMode, label.maximumNumberOfLines, label.alignment) = (.systemFont(ofSize: 12, weight: .medium), .white, .byWordWrapping, 4, .center)
        sign.image = NSImage(systemSymbolName: "mic.slash.fill", accessibilityDescription: "The microphone is off")?.withSymbolConfiguration(.init(pointSize: 13, weight: .semibold).applying(.init(paletteColors: [.white])))
        for v in [label, answers] { note.addSubview(v) }
        for v in [pane, sign, note] { addSubview(v) }
        layOut()
    }
    required init?(coder: NSCoder) { nil }

    private func layOut() {
        note.isHidden = text.isEmpty && ask == nil
        (label.isHidden, answers.isHidden) = (ask != nil && brief, ask == nil)
        (label.maximumNumberOfLines, label.alignment) = (ask == nil ? 4 : 2, ask == nil ? .center : .left)
        label.cell?.truncatesLastVisibleLine = ask != nil
        // In plain words. The command behind it, "(type "…")", is in the log.
        label.stringValue = ask.map { q in q.range(of: "? (").map { String(q[..<$0.lowerBound]) + "?" } ?? q } ?? text
        label.shadow = ask == nil ? nil : Self.dark  // so you can read it over anything that shows through
        let w = words, all = size, x = (all.width - Self.side) / 2
        pane.frame = NSRect(x: x, y: 0, width: Self.side, height: Self.side)
        sign.frame = pane.frame
        sign.isHidden = !micOff
        note.frame = NSRect(x: (all.width - w.width) / 2, y: Self.side - 4, width: w.width, height: w.height)
        label.frame = ask == nil ? NSRect(x: inset.width, y: inset.height, width: w.width - 2 * inset.width, height: w.height - 2 * inset.height)
            : NSRect(x: inset.width, y: (w.height - asking.height) / 2, width: asking.width, height: asking.height)
        answers.frame = NSRect(x: w.width - Answers.size.width - 5, y: (w.height - Answers.size.height) / 2, width: Answers.size.width, height: Answers.size.height)
        note.layer?.cornerRadius = ask == nil ? 13 : min(w.height / 2, 17)
        note.layer?.cornerCurve = .continuous
        note.layer?.backgroundColor = (micOff ? NSColor(red: 0.72, green: 0.07, blue: 0.1, alpha: 0.97) : NSColor(red: 0.06, green: 0.08, blue: 0.12, alpha: ask == nil ? 0.94 : 0.55)).cgColor
        note.layer?.borderColor = Self.gold.withAlphaComponent(0.85).cgColor
        note.layer?.borderWidth = ask == nil ? 0 : 1
    }
    static let gold = NSColor(red: 1, green: 0.75, blue: 0.26, alpha: 1)
    private static let dark: NSShadow = { let s = NSShadow(); (s.shadowColor, s.shadowBlurRadius, s.shadowOffset) = (NSColor(white: 0, alpha: 0.9), 3, .zero); return s }()

    /// The strip comes up with a small swing and then breathes light, so you notice it from the corner of your eye.
    private func breathe() {
        guard let l = note.layer else { return }
        l.removeAllAnimations()
        guard ask != nil else { l.shadowOpacity = 0; return }
        (l.shadowColor, l.shadowRadius, l.shadowOffset, l.shadowOpacity) = (NSColor(red: 1, green: 0.6, blue: 0.1, alpha: 1).cgColor, 6, .zero, 0.7)
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let light = CABasicAnimation(keyPath: "shadowOpacity"), up = CASpringAnimation(keyPath: "transform.scale")
        (light.fromValue, light.toValue, light.duration, light.autoreverses, light.repeatCount) = (0.25, 1.0, 1.1, true, .infinity)
        light.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        (up.fromValue, up.toValue, up.damping, up.stiffness, up.duration) = (0.86, 1, 14, 260, up.settlingDuration)
        l.add(light, forKey: "light")
        l.add(up, forKey: "up")
    }

    func mtkView(_: MTKView, drawableSizeWillChange _: CGSize) {}
    func draw(in _: MTKView) {
        // Put away: stop drawing altogether, until the next time it is shown.
        unseen = window?.isVisible == true ? 0 : unseen + 1
        if unseen > 30 { pane.isPaused = true; return }
        guard window?.occlusionState.contains(.visible) == true else { return }
        let side = Self.side * (window?.backingScaleFactor ?? 2) * 2  // finer than the screen, so every edge is smooth
        if pane.drawableSize.width != side { pane.drawableSize = CGSize(width: side, height: side) }
        step(CACurrentMediaTime(), still: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        guard let to = pane.currentRenderPassDescriptor, let b = queue?.makeCommandBuffer(), let d = pane.currentDrawable else { return }
        draw(to, Float(side), b)
        b.present(d)
        b.commit()
        // Off or muted it stands still, maybe for hours: once the colour has settled, the last picture stays and nothing is drawn.
        rest = micOff || muted ? rest + 1 : 0
        if rest > 90 { pane.isPaused = true }
    }

    func step(_ now: Double, still: Bool) {
        let look: Mind.Look = switch mode {
        case .thinking: .think
        case .talking: .speak
        case .asking: .ask
        case .listening: micOff ? .off : muted ? .mute : .quiet
        }
        mind.tick(now, micOff ? .off : look, micOff || muted ? 0 : level(), still: still || micOff || muted)
    }

    func draw(_ to: MTLRenderPassDescriptor, _ side: Float, _ b: MTLCommandBuffer) {
        guard let paint, let e = b.makeRenderCommandEncoder(descriptor: to) else { return }
        let u = mind.numbers(side)
        e.setRenderPipelineState(paint)
        e.setFragmentBytes(u, length: MemoryLayout<SIMD4<Float>>.stride * u.count, index: 0)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e.endEncoding()
    }
}

/// What you can say to its question, as you would say it.
final class Answers: NSView {
    static let size = NSSize(width: 84, height: 22)
    override func draw(_: NSRect) {
        for (i, word) in ["Yes", "No"].enumerated() {
            let r = NSRect(x: CGFloat(i) * 43 + 0.5, y: 0.5, width: 40, height: 21), p = NSBezierPath(roundedRect: r, xRadius: 10.5, yRadius: 10.5), f = NSFont.systemFont(ofSize: 12, weight: .bold)
            Bar.gold.withAlphaComponent(0.92).setFill()
            p.fill()
            let s = NSAttributedString(string: word, attributes: [.font: f.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 12) } ?? f, .foregroundColor: NSColor(red: 0.16, green: 0.08, blue: 0, alpha: 1)])
            s.draw(at: NSPoint(x: r.midX - s.size().width / 2, y: r.midY - s.size().height / 2))
        }
    }
}

/// What the drop needs to know: the state, blended from one to the next, and the voice, now and during the last second.
struct Mind {
    enum Look: Int, CaseIterable { case quiet, think, speak, ask, mute, off }
    /// Deep, main, bright and accent colour of each look.
    private static let colors: [[SIMD4<Float>]] = [
        [[0.02, 0.04, 0.30, 0], [0.05, 0.34, 1.00, 0], [0.45, 0.92, 1.00, 0], [1.00, 0.42, 0.14, 0]],
        [[0.10, 0.02, 0.34, 0], [0.46, 0.16, 1.00, 0], [0.86, 0.66, 1.00, 0], [0.10, 0.72, 1.00, 0]],
        [[0.15, 0.00, 0.24, 0], [1.00, 0.20, 0.30, 0], [1.00, 0.68, 0.26, 0], [0.58, 0.12, 0.95, 0]],
        [[0.50, 0.17, 0.01, 0], [1.00, 0.56, 0.06, 0], [1.00, 0.92, 0.62, 0], [1.00, 0.30, 0.04, 0]],
        [[0.05, 0.06, 0.10, 0], [0.20, 0.25, 0.36, 0], [0.55, 0.62, 0.74, 0], [0.30, 0.34, 0.44, 0]],
        [[0.26, 0.00, 0.02, 0], [0.80, 0.05, 0.09, 0], [1.00, 0.36, 0.34, 0], [0.60, 0.02, 0.10, 0]],
    ]
    private var w: [Float] = [1, 0, 0, 0, 0, 0], loud: Float = 0, flow: Float = 3, clock: Float = 0, last: Double?, log: [(at: Double, loud: Float)] = []

    /// *still*: Reduce Motion, or nothing to hear. Then only size and light follow the voice.
    mutating func tick(_ now: Double, _ look: Look, _ level: Float, still: Bool) {
        let dt = Float(min(0.1, max(0, now - (last ?? now - 1 / 60))))
        last = now
        for i in w.indices { w[i] += ((i == look.rawValue ? 1 : 0) - w[i]) * (1 - exp(-dt / 0.16)) }
        let v = min(1, max(0, (level - 0.14) / 0.80))
        loud += (v - loud) * (1 - exp(-dt / (still ? 0.4 : v > loud ? 0.035 : 0.16)))
        if !still { (flow, clock) = (flow + dt * (0.75 + 2.1 * loud * w[0] + w[1] + 0.5 * w[2]), clock + dt) }
        log.insert((now, still ? loud * 0.8 : loud), at: 0)
        if log.count > 150 { log.removeLast() }
    }

    func numbers(_ side: Float) -> [SIMD4<Float>] {
        var u: [SIMD4<Float>] = [[flow, clock, loud, 2 / side], [w[1], w[2], w[3], w[4]]]
        for c in 0..<4 { u.append(w.indices.reduce(SIMD4<Float>()) { $0 + Self.colors[$1][c] * w[$1] }) }
        var j = 0, past: [Float] = []
        for k in 0..<32 {  // one every 40 ms
            while j < log.count - 1, log[j].at > (last ?? 0) - Double(k) * 0.04 { j += 1 }
            past.append(log.isEmpty ? 0 : log[j].loud)
        }
        return u + stride(from: 0, to: 32, by: 4).map { [past[$0], past[$0 + 1], past[$0 + 2], past[$0 + 3]] }
    }
}

extension Bar {
    static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    #define U constant float4 *u
    #define T u[0].x   // flowing time: faster with your voice
    #define P u[0].y   // even time
    #define L u[0].z   // loudness
    #define px u[0].w
    #define W u[1]     // thinking, talking, asking, muted
    #define C(i) u[2 + i].xyz
    static float ss(float a, float b, float x) { float t = saturate((x - a) / (b - a)); return t * t * (3 - 2 * t); }
    static float hist(U, float x) { x = clamp(x, 0.0, 30.0); int i = int(x); return mix(u[6 + i / 4][i % 4], u[6 + (i + 1) / 4][(i + 1) % 4], fract(x)); }
    static float2x2 rot(float a) { float c = cos(a), s = sin(a); return float2x2(float2(c, s), float2(-s, c)); }
    static float3 h33(float3 p) { p = fract(p * float3(.1031, .1030, .0973)); p += dot(p, p.yxz + 33.33); return fract((p.xxy + p.yxx) * p.zyx) * 2 - 1; }
    static float n3(float3 p) {
        float3 i = floor(p), f = fract(p), k = f * f * f * (f * (f * 6 - 15) + 10), o = float3(1, 0, 0);
        return mix(mix(mix(dot(h33(i), f), dot(h33(i + o), f - o), k.x), mix(dot(h33(i + o.yxy), f - o.yxy), dot(h33(i + o.xxy), f - o.xxy), k.x), k.y),
                   mix(mix(dot(h33(i + o.yyx), f - o.yyx), dot(h33(i + o.xyx), f - o.xyx), k.x), mix(dot(h33(i + o.yxx), f - o.yxx), dot(h33(i + 1), f - 1), k.x), k.y), k.z);
    }
    // The drop, as distance to its surface.
    static float body(U, float3 p) {
        float talk = L * (1 - W.y - W.z), r = length(p.xy), all = length(p), near = ss(.92, .56, all), d = all - (.52 + .014 * sin(P * 1.5) + .05 * L - .05 * W.x);
        d -= (.10 + .16 * talk * near) * (1 - .75 * W.y - .6 * W.x) * n3(p * 1.55 + float3(0, T * .5, T * .35));
        if (talk > .01) d -= talk * near * (.085 * sin(p.x * 4.3 + T * 1.7 + 1.2 * sin(p.y * 2 + T)) + .085 * sin(p.y * 4.7 - T * 1.9 + 1.1 * sin(p.x * 2.3 - T * .8)) + .04 * sin((p.x + p.y + p.z) * 7 - T * 3.2));
        if (W.y > .01) d -= W.y * (.008 + .035 * hist(u, abs(p.x) * 32)) * sin(p.x * 8 - P * 5.2 + p.y * 3) - W.y * .05 * L;
        if (W.x > .01) d -= W.x * .075 * cos(3 * (atan2(p.y, p.x) - T * 1.15) + r * 5) * ss(.08, .45, r);
        if (W.z > .01) d = mix(d, all - (.44 + .03 * sin(P * 3.2)) - .05 * n3(p * 1.8 + T * .35), W.z);
        return d;
    }
    // Folds of silk: each one rises softly and ends in a bright, sharp crest.
    static float3 silk(U, float3 q, float e) {
        float r = length(q.xy);
        float3 k = q; k.xy = rot(.55 + 1.9 * (.6 - r) * (1 - W.x) * (1 - W.y) + .35 * sin(T * .13)) * k.xy; k *= float3(.62, 1.45, .9);
        float3 w = float3(n3(k * 1.2 + float3(T * .30, 0, 2)), n3(k * 1.2 + float3(5.2, T * .25, 1)), n3(k * 1.2 + float3(1.7, 9.2, T * .22)));
        float v = n3(k * 1.15 + w * 1.2 + float3(T * .12, 0, T * .17)), v2 = n3(k * 1.5 - w * 1.3 + float3(3.1, T * .17, 7));
        float f = k.y * (1.75 + .5 * L + W.z) + v * 1.75 + w.x * .9 - T * .24;
        f = mix(f, atan2(q.y, q.x) * 3 / 6.2831853 + 1.9 * log(r + .16) - T * .62 + v * .35, W.x);
        f = mix(f, q.y * 3.3 + (.07 + .44 * hist(u, abs(q.x) * 32)) * sin(q.x * 7.6 - P * 5.2 + q.y * 1.6) * (1 - .8 * abs(q.x)) + v * .42 + w.x * .22 - P * .34, W.y);
        float s = fract(f), drop = ss(1, .90 - e, s), rise = pow(s, 2.2) * drop, crest = pow(s, 9.0) * drop, fine = pow(s, 34.0) * ss(1, .975 - e, s);
        float power = mix(1 + .9 * L + .45 * W.z, .85 + 1.1 * L, W.y);
        float3 main = mix(C(1), mix(mix(C(2) * float3(1, .72, .5), C(1), ss(-.48, -.08, q.y)), C(3), ss(0, .46, q.y)), W.y), top = mix(C(2), C(3), ss(.06, .34, v2) * .85 * (1 - W.y));
        return C(0) * (.34 + .5 * s) + main * rise * 1.35 * power + top * crest * .95 * power + mix(float3(1), top, .25) * fine * 1.15 * power;
    }
    struct Spot { float4 at [[position]]; float2 uv; };
    vertex Spot whole(uint i [[vertex_id]]) { float2 a = float2(i == 1 ? 3 : -1, i == 2 ? 3 : -1); return { float4(a, 0, 1), a }; }
    fragment float4 plasma(Spot in [[stage_in]], U [[buffer(0)]]) {
        float2 uv = in.uv; float3 p = float3(uv, -1), c = 0; float m = 9; bool hit = false;
        for (int i = 0; i < 48; i++) { float d = body(u, p); m = min(m, d); if (d < .003) { hit = true; break; } p.z += d * .55; if (p.z > .9) break; }
        float g = max(m, 0.0);
        c += C(1) * (exp(-g * 15) * (.24 + .34 * L) + exp(-g * 5) * (.06 + .13 * L));
        if (W.z > .01) for (int i = 0; i < 2; i++) { float q = fract(P * .38 + i * .5), x = (length(uv) - .44 - .40 * q) / (.007 + px * .7); c += C(1) * W.z * 1.2 * exp(-x * x) * (1 - q) * (1 - q) * ss(0, .1, q); }
        float a = max3(c.r, c.g, c.b) * .8, cover = hit ? 1 : ss(px * 1.6, 0, m);
        if (cover > 0) {
            float2 e = float2(.02, -.02);
            float3 n = normalize(e.xyy * body(u, p + e.xyy) + e.yyx * body(u, p + e.yyx) + e.yxy * body(u, p + e.yxy) + e.xxx * body(u, p + e.xxx));
            float f = saturate(1 + n.z), w = px * 3;
            float3 s = silk(u, p, w) * .95 + silk(u, p * (.80 + .12 * W.y) + float3(.13, -.09, .34) * (1 - W.y) * (1 - .7 * W.x), w) * .42 * (1 - f);  // a second current, deeper down
            s *= .80 + .35 * max(dot(n, normalize(float3(-.4, .7, -.6))), 0.0);
            s = s * (1 - .55 * f * f) + C(1) * pow(f, 2.4) * .85 + C(2) * pow(f, 6.0) * .25;
            s += mix(C(2), float3(1), .5) * exp(-dot(uv, uv) * (34 - 18 * L)) * (.08 + .34 * L + .35 * W.x) * (1 - W.y);
            c = mix(c, s * (1 - .5 * W.w), cover); a = mix(a, 1.0, cover);
        }
        c = 1 - exp(-c * 1.25);
        float grain = (fract(sin(dot(in.at.xy, float2(12.9898, 78.233))) * 43758.5453) - .5) / 255;
        a = saturate(max(a, max3(c.r, c.g, c.b)));
        return float4(c + grain * step(.004, a), a) * ss(1, .8, length(uv)) * (1 - .55 * W.w);
    }
    """
}
