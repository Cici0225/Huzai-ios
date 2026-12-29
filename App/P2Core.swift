import SwiftUI
import AVKit
import AVFoundation
import MediaPlayer

// P2 重交互（豆包对照表 P0 + Gemini 审结论）：
// 1 液态玻璃拖拽物理：DampedDragAnimation/InteractiveHighlight/LiquidSlider
//   -> DragGesture + predictedEndTranslation 速度形变 + spring + RadialGradient 高光；
//      玻璃自定义并设降级（减弱透明度/低电量 -> ultraThinMaterial），不硬套原生材质。
// 2 HTML 渲染：ThreadDetailHtml -> 解析成 block 模型 ForEach 渲染，不用整页 WKWebView。
// 3 播放器：HupuVideoPlayer/VideoPip -> AVPlayerLayer 原生宿主 + 自建手势 overlay + PiP 桥。

// MARK: - 1. 液态玻璃拖拽物理

struct GlassSurface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) var reduceTransparency
    var interactive = true
    func body(content: Content) -> some View {
        if reduceTransparency || ProcessInfo.processInfo.isLowPowerModeEnabled {
            content.background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.25), lineWidth: 0.5))
        } else if interactive {
            content.glassEffect(.regular.interactive(), in: .capsule)
        } else {
            content.glassEffect(.regular, in: .capsule)
        }
    }
}
extension View { func huzaiGlass(interactive: Bool = true) -> some View { modifier(GlassSurface(interactive: interactive)) } }

/// DampedDragAnimation 对照：press 按压缩放、velocity 速度形变（scaleX/scaleY 反向）、
/// release spring 回弹；InteractiveHighlight 对照：跟手径向高光 plusLighter。
struct DampedDrag: ViewModifier {
    @State var press: CGFloat = 0            // 0...1 按压深度
    @State var deform: CGFloat = 0           // -1...1 速度形变
    @State var highlight: CGPoint = .zero
    @State var size: CGSize = .zero
    var onTap: (() -> Void)? = nil
    func body(content: Content) -> some View {
        content
            .scaleEffect(x: (1 - 0.06 * press) * (1 + 0.10 * abs(deform)),
                         y: (1 - 0.06 * press) * (1 - 0.06 * abs(deform)))
            .overlay {
                if press > 0.01 {
                    RadialGradient(colors: [.white.opacity(0.45 * press), .clear],
                                   center: UnitPoint(x: size.width > 0 ? highlight.x / size.width : 0.5,
                                                     y: size.height > 0 ? highlight.y / size.height : 0.5),
                                   startRadius: 0, endRadius: max(size.width, size.height) * 0.7)
                        .blendMode(.plusLighter).clipShape(Capsule()).allowsHitTesting(false)
                }
            }
            .background(GeometryReader { g in Color.clear.onAppear { size = g.size }
                .onChange(of: g.size) { _, v in size = v } })
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    highlight = v.location
                    withAnimation(.spring(response: 0.18, dampingFraction: 0.8)) { press = 1 }
                    // predictedEndTranslation 与 translation 之差近似速度（VelocityTracker 对照）
                    let vel = v.predictedEndTranslation.width - v.translation.width
                    deform = max(-1, min(1, vel / 220))
                }
                .onEnded { v in
                    let wasTap = abs(v.translation.width) < 8 && abs(v.translation.height) < 8
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.55)) { press = 0; deform = 0 }
                    if wasTap { onTap?() }
                })
    }
}
extension View { func dampedDrag(onTap: (() -> Void)? = nil) -> some View { modifier(DampedDrag(onTap: onTap)) } }

/// LiquidSlider 对照：拇指按压放大 + 速度形变，点按轨道跳转，拖动跟手。
struct LiquidSlider: View {
    @Binding var value: Double
    var range: ClosedRange<Double>
    @State var dragging = false
    @State var deform: CGFloat = 0
    var body: some View {
        GeometryReader { g in
            let frac = CGFloat((value - range.lowerBound) / (range.upperBound - range.lowerBound))
            let thumbX = 14 + frac * (g.size.width - 28)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.gray.opacity(0.25)).frame(height: 6)
                Capsule().fill(Color.red).frame(width: thumbX, height: 6)
                Circle().fill(.white).shadow(radius: 3)
                    .frame(width: 28, height: 28)
                    .scaleEffect(x: (dragging ? 1.35 : 1) * (1 + 0.12 * abs(deform)),
                                 y: (dragging ? 1.35 : 1) * (1 - 0.08 * abs(deform)))
                    .offset(x: thumbX - 14)
            }
            .frame(height: 36).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    dragging = true
                    let f = max(0, min(1, (v.location.x - 14) / max(1, g.size.width - 28)))
                    value = range.lowerBound + Double(f) * (range.upperBound - range.lowerBound)
                    let vel = v.predictedEndTranslation.width - v.translation.width
                    deform = max(-1, min(1, vel / 260))
                }
                .onEnded { _ in withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) { dragging = false; deform = 0 } })
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: dragging)
        }.frame(height: 36)
    }
}

// MARK: - 2. HTML block 渲染（ThreadDetailHtml 对照）

enum HtmlBlock: Identifiable {
    case paragraph(AttributedString)
    case image(URL, aspect: CGFloat?)
    case video(URL)
    case quote([HtmlBlock])
    case listItem(AttributedString)
    var id: String {
        switch self {
        case .paragraph(let a): return "p" + String(a.characters.prefix(40))
        case .image(let u, _): return "i" + u.absoluteString
        case .video(let u): return "v" + u.absoluteString
        case .quote(let b): return "q" + (b.first?.id ?? "")
        case .listItem(let a): return "l" + String(a.characters.prefix(40))
        }
    }
}

enum HtmlParser {
    static func blocks(_ html: String) -> [HtmlBlock] {
        var s = html
        s = s.replacingOccurrences(of: "(?is)<script.*?</script>|<style.*?</style>", with: "", options: .regularExpression)
        // 视频：<video src> / <source src> / 裸 mp4 链接统一成标记
        s = regexReplace(s, "(?is)<video[^>]*?(?:src=\"([^\"]+)\")?[^>]*>(?:.*?<source[^>]*src=\"([^\"]+)\"[^>]*>)?(?:.*?</video>)?",
                         "\u{1}VIDEO:$1$2\u{2}")
        s = regexReplace(s, "(?is)<img[^>]*src=\"([^\"]+)\"[^>]*>", "\u{1}IMG:$1\u{2}")
        s = regexReplace(s, "(?is)<blockquote[^>]*>", "\u{1}QUOTE\u{2}")
        s = regexReplace(s, "(?is)</blockquote>", "\u{1}/QUOTE\u{2}")
        s = regexReplace(s, "(?is)<li[^>]*>", "\u{1}LI\u{2}")
        s = regexReplace(s, "(?is)</(p|div|li|h\\d|tr)>|<br[^>]*>", "\u{1}BR\u{2}")
        var out: [HtmlBlock] = []
        var quoteBuf: [HtmlBlock]? = nil
        func emit(_ b: HtmlBlock) { if quoteBuf != nil { quoteBuf!.append(b) } else { out.append(b) } }
        for part in s.components(separatedBy: "\u{1}") {
            if part.hasPrefix("IMG:") {
                let rest = String(part.dropFirst(4))
                let urlStr = rest.components(separatedBy: "\u{2}").first ?? ""
                if let u = normURL(urlStr) { emit(.image(u, aspect: nil)) }
                emitText(rest.components(separatedBy: "\u{2}").dropFirst().joined(separator: ""), emit)
            } else if part.hasPrefix("VIDEO:") {
                let rest = String(part.dropFirst(6))
                let urlStr = rest.components(separatedBy: "\u{2}").first ?? ""
                if let u = normURL(urlStr) { emit(.video(u)) }
                emitText(rest.components(separatedBy: "\u{2}").dropFirst().joined(separator: ""), emit)
            } else if part.hasPrefix("QUOTE\u{2}") {
                quoteBuf = []
                emitText(String(part.dropFirst(6)), { b in quoteBuf?.append(b) })
            } else if part.hasPrefix("/QUOTE\u{2}") {
                if let q = quoteBuf, !q.isEmpty { out.append(.quote(q)) }
                quoteBuf = nil
                emitText(String(part.dropFirst(7)), emit)
            } else if part.hasPrefix("LI\u{2}") {
                let rest = String(part.dropFirst(3))
                let seg = rest.components(separatedBy: "\u{1}").first ?? rest
                if let a = attributed(seg), !a.characters.isEmpty { emit(.listItem(a)) }
            } else {
                emitText(part.replacingOccurrences(of: "BR\u{2}", with: "\n"), emit)
            }
        }
        if let q = quoteBuf, !q.isEmpty { out.append(.quote(q)) }
        return out
    }
    static func emitText(_ raw: String, _ emit: (HtmlBlock) -> Void) {
        for chunk in raw.components(separatedBy: "\n") {
            if let a = attributed(chunk), !String(a.characters).trimmingCharacters(in: .whitespaces).isEmpty {
                emit(.paragraph(a))
            }
        }
    }
    /// 行内富文本：b/strong 粗体、a 链接、表情 img 已在 block 层抽走，余标签剥离，实体解码。
    static func attributed(_ raw: String) -> AttributedString? {
        var s = raw
        var links: [(String, String)] = []
        let linkPat = try! NSRegularExpression(pattern: "(?is)<a[^>]*href=\"([^\"]+)\"[^>]*>(.*?)</a>")
        let ns = s as NSString
        for m in linkPat.matches(in: s, range: NSRange(location: 0, length: ns.length)).reversed() {
            let href = ns.substring(with: m.range(at: 1)); let text = stripTags(ns.substring(with: m.range(at: 2)))
            links.append((text, href))
            s = (s as NSString).replacingCharacters(in: m.range, with: text)
        }
        var boldRanges: [Range<String.Index>] = []
        // 粗体标记先换哨兵再定位
        s = regexReplace(s, "(?is)<(b|strong)[^>]*>", "\u{3}")
        s = regexReplace(s, "(?is)</(b|strong)>", "\u{4}")
        s = decodeEntities(stripTags(s)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        var plain = ""
        var bold = false; var boldSpans: [(Int, Int)] = []; var start = 0
        for ch in s {
            if ch == "\u{3}" { bold = true; start = plain.count }
            else if ch == "\u{4}" { if bold { boldSpans.append((start, plain.count)) }; bold = false }
            else { plain.append(ch) }
        }
        _ = boldRanges
        var attr = AttributedString(plain)
        for (a, b) in boldSpans where b > a {
            let lo = attr.index(attr.startIndex, offsetByCharacters: a)
            let hi = attr.index(attr.startIndex, offsetByCharacters: b)
            attr[lo..<hi].font = .body.bold()
        }
        for (text, href) in links {
            if let r = attr.range(of: text), let u = normURL(href) {
                attr[r].link = u; attr[r].foregroundColor = .red
            }
        }
        return attr
    }
    static func normURL(_ s: String) -> URL? {
        var t = decodeEntities(s).trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("//") { t = "https:" + t }
        return URL(string: t)
    }
    static func stripTags(_ s: String) -> String {
        s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
    }
    static func decodeEntities(_ s: String) -> String {
        var t = s
        for (a, b) in [("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"),
                       ("&quot;", "\""), ("&#39;", "'"), ("&hellip;", "…")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        return t
    }
    static func regexReplace(_ s: String, _ pat: String, _ tpl: String) -> String {
        s.replacingOccurrences(of: pat, with: tpl, options: .regularExpression)
    }
}

struct HtmlContent: View {
    let html: String
    var fontSize: Double = 16
    @State var viewer: URL? = nil
    var blocks: [HtmlBlock] { HtmlParser.blocks(html) }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(blocks) { b in blockView(b) }
        }
        .fullScreenCover(item: $viewer) { u in ImageViewer(urls: [u], index: 0) }
    }
    func blockView(_ b: HtmlBlock) -> AnyView {
        switch b {
        case .paragraph(let a):
            return AnyView(Text(a).font(.system(size: fontSize)).textSelection(.enabled))
        case .listItem(let a):
            return AnyView(HStack(alignment: .top, spacing: 6) { Text("•"); Text(a).font(.system(size: fontSize)) })
        case .image(let u, _):
            return AnyView(RetryAsyncImage(url: u).frame(maxWidth: .infinity).frame(height: 240)
                .clipShape(RoundedRectangle(cornerRadius: 10)).clipped()
                .onTapGesture { viewer = u })
        case .video(let u):
            return AnyView(HuzaiVideoPlayer(url: u))
        case .quote(let inner):
            return AnyView(HStack(alignment: .top, spacing: 8) {
                RoundedRectangle(cornerRadius: 2).fill(Color.red.opacity(0.6)).frame(width: 3)
                VStack(alignment: .leading, spacing: 8) { ForEach(inner) { blockView($0) } }
            }.padding(8).background(Color.gray.opacity(0.08), in: RoundedRectangle(cornerRadius: 8)))
        }
    }
}
extension URL: @retroactive Identifiable { public var id: String { absoluteString } }

// MARK: - 3. 播放器手势 + PiP（HupuVideoPlayer/VideoPip 对照）

final class PlayerLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}
struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer
    var onLayer: (AVPlayerLayer) -> Void
    func makeUIView(context: Context) -> PlayerLayerView {
        let v = PlayerLayerView(); v.backgroundColor = .black
        v.playerLayer.player = player; v.playerLayer.videoGravity = .resizeAspect
        DispatchQueue.main.async { onLayer(v.playerLayer) }
        return v
    }
    func updateUIView(_ v: PlayerLayerView, context: Context) { v.playerLayer.player = player }
}

@MainActor final class PlayerModel: ObservableObject {
    let url: URL
    let player: AVPlayer
    @Published var playing = false
    @Published var current: Double = 0
    @Published var duration: Double = 0
    @Published var rate: Float = 1
    @Published var showControls = true
    @Published var hud: String? = nil
    @Published var seekFlash: String? = nil
    private var timeObs: Any?
    private var hideTask: Task<Void, Never>?
    var pip: AVPictureInPictureController?
    private var posKey: String { "huzaiPos:" + url.absoluteString }

    init(url: URL) {
        self.url = url
        player = AVPlayer(url: url)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        let saved = UserDefaults.standard.double(forKey: posKey)
        if saved > 3 { player.seek(to: CMTime(seconds: saved, preferredTimescale: 600)) }
        timeObs = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
                                                 queue: .main) { [weak self] t in
            guard let self else { return }
            Task { @MainActor in
                self.current = t.seconds.isFinite ? t.seconds : 0
                if let d = self.player.currentItem?.duration.seconds, d.isFinite { self.duration = d }
                self.playing = self.player.rate > 0
            }
        }
    }
    deinit { if let timeObs { player.removeTimeObserver(timeObs) } }
    func toggle() {
        if player.rate > 0 { player.pause() } else { player.play(); player.rate = rate }
        pokeControls()
    }
    func seek(by delta: Double) {
        let target = max(0, min(duration > 0 ? duration : .greatestFiniteMagnitude, current + delta))
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        seekFlash = delta > 0 ? "快进 15 秒" : "快退 15 秒"
        Task { try? await Task.sleep(nanoseconds: 700_000_000); seekFlash = nil }
        pokeControls()
    }
    func seek(to seconds: Double) {
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        current = seconds
    }
    func setRate(_ r: Float) { rate = r; if player.rate > 0 { player.rate = r }; pokeControls() }
    func longPressRate(_ on: Bool) {
        if on { if player.rate > 0 { player.rate = 2 }; hud = "2.0x" }
        else { if player.rate > 0 { player.rate = rate }; hud = nil }
    }
    func adjustBrightness(_ delta: CGFloat) {
        UIScreen.main.brightness = max(0, min(1, UIScreen.main.brightness + delta))
        hud = "亮度 \(Int(UIScreen.main.brightness * 100))%"
    }
    func adjustVolume(_ delta: Float) {
        // 系统音量无公开写 API（豆包表注 MPVolumeView 桥）；此处调 player 音量并 HUD 显示。
        player.volume = max(0, min(1, player.volume + delta))
        hud = "音量 \(Int(player.volume * 100))%"
    }
    func pokeControls() {
        showControls = true; hideTask?.cancel()
        hideTask = Task { try? await Task.sleep(nanoseconds: 3_000_000_000)
            if !Task.isCancelled && playing { showControls = false } }
    }
    func attachPiP(layer: AVPlayerLayer) {
        guard pip == nil, AVPictureInPictureController.isPictureInPictureSupported() else { return }
        pip = AVPictureInPictureController(playerLayer: layer)
        pip?.canStartPictureInPictureAutomaticallyFromInline = true
    }
    func startPiP() {
        if pip?.isPictureInPictureActive == true { pip?.stopPictureInPicture() }
        else { pip?.startPictureInPicture() }
    }
    func savePosition() { UserDefaults.standard.set(current, forKey: posKey) }
    static func fmt(_ s: Double) -> String {
        guard s.isFinite, s >= 0 else { return "00:00" }
        let t = Int(s); return String(format: "%02d:%02d", t / 60, t % 60)
    }
}

struct HuzaiVideoPlayer: View {
    let url: URL
    @StateObject var model: PlayerModel
    @State var fullscreen = false
    @State var scrubbing: Double? = nil
    init(url: URL) { self.url = url; _model = StateObject(wrappedValue: PlayerModel(url: url)) }
    var body: some View {
        stage.frame(height: 220).clipShape(RoundedRectangle(cornerRadius: 10))
            .fullScreenCover(isPresented: $fullscreen) {
                stage.ignoresSafeArea().statusBarHidden(true)
                    .overlay(alignment: .topLeading) {
                        Button { fullscreen = false } label: {
                            Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(.white)
                        }.padding()
                    }
            }
            .onDisappear { model.savePosition() }
    }
    var stage: some View {
        ZStack {
            PlayerSurface(player: model.player) { model.attachPiP(layer: $0) }
            Color.clear.contentShape(Rectangle())
                .onTapGesture { model.showControls ? model.pokeControls() : model.pokeControls() }
                .onTapGesture(count: 2) { /* 双击由左右热区处理 */ }
            HStack(spacing: 0) {
                Color.clear.contentShape(Rectangle()).onTapGesture(count: 2) { model.seek(by: -15) }
                Color.clear.contentShape(Rectangle()).onTapGesture(count: 2) { model.seek(by: 15) }
            }
            .gesture(LongPressGesture(minimumDuration: 0.45)
                .onEnded { _ in model.longPressRate(true) }
                .sequenced(before: DragGesture(minimumDistance: 0)
                    .onEnded { _ in model.longPressRate(false) }))
            .simultaneousGesture(DragGesture(minimumDistance: 24)
                .onChanged { v in
                    if abs(v.translation.height) > abs(v.translation.width) {
                        // 左半屏亮度 / 右半屏音量（HudOverlay 对照）
                        let step = -v.translation.height / 4000
                        if v.startLocation.x < 180 { model.adjustBrightness(step) }
                        else { model.adjustVolume(Float(step)) }
                    }
                }
                .onEnded { v in
                    model.hud = nil
                    if abs(v.translation.width) > abs(v.translation.height), model.duration > 0 {
                        model.seek(to: max(0, min(model.duration,
                            model.current + Double(v.translation.width) / 300 * model.duration)))
                    }
                })
            if let f = model.seekFlash {
                Text(f).font(.headline).padding(10).background(.black.opacity(0.55), in: Capsule())
                    .foregroundStyle(.white).transition(.opacity)
            }
            if let h = model.hud {
                Text(h).font(.subheadline).padding(8).background(.black.opacity(0.55), in: Capsule())
                    .foregroundStyle(.white)
            }
            if model.showControls { controls.transition(.opacity) }
        }
        .background(Color.black)
        .animation(.easeInOut(duration: 0.25), value: model.showControls)
        .animation(.easeInOut(duration: 0.2), value: model.seekFlash)
    }
    var controls: some View {
        VStack {
            Spacer()
            VStack(spacing: 6) {
                HStack(spacing: 14) {
                    Button { model.toggle() } label: {
                        Image(systemName: model.playing ? "pause.fill" : "play.fill").font(.title3)
                    }
                    Text("\(PlayerModel.fmt(scrubbing ?? model.current)) / \(PlayerModel.fmt(model.duration))")
                        .font(.caption.monospacedDigit())
                    Spacer()
                    Menu {
                        ForEach([Float(0.5), 1, 1.25, 1.5, 2], id: \.self) { r in
                            Button("\(r)x") { model.setRate(r) }
                        }
                    } label: { Text("\(model.rate)x").font(.subheadline) }
                    Button { model.startPiP() } label: { Image(systemName: "pip.enter") }
                    Button { fullscreen = true } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                }
                Slider(value: Binding(get: { scrubbing ?? model.current },
                                      set: { scrubbing = $0 }),
                       in: 0...max(1, model.duration)) { editing in
                    if !editing, let s = scrubbing { model.seek(to: s); scrubbing = nil; model.pokeControls() }
                }.tint(.red)
            }
            .foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 8)
            .background(LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .top, endPoint: .bottom))
        }
    }
}
