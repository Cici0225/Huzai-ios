import SwiftUI

// P1 core chain components, mapped from Doubao UI table:
// FeedUi skeleton/chips, HuzaiToast, RetryAsyncImage, ImageViewer,
// ThreadDetailHtml blocks, SearchPage, HistoryPage, DisclaimerGate.

@MainActor final class ToastCenter: ObservableObject {
    static let shared = ToastCenter()
    @Published var text: String?
    private var task: Task<Void, Never>?
    func show(_ s: String) {
        text = s; task?.cancel()
        task = Task { try? await Task.sleep(nanoseconds: 1_800_000_000); if !Task.isCancelled { text = nil } }
    }
}
struct ToastHost: ViewModifier {
    @ObservedObject var center = ToastCenter.shared
    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let t = center.text {
                Text(t).font(.subheadline).padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule()).shadow(radius: 8)
                    .padding(.bottom, 90).transition(.scale(scale: 0.86).combined(with: .opacity))
            }
        }.animation(.spring(response: 0.35, dampingFraction: 0.7), value: center.text)
    }
}
extension View { func huzaiToast() -> some View { modifier(ToastHost()) } }

struct SavedThread: Codable, Identifiable, Hashable {
    var id: String; var title: String; var author: String; var replies: Int; var lights: Int
    var image: String?; var zone: String; var time: String; var euid: String; var savedAt: Double
    init(_ t: ThreadItem) { id=t.id; title=t.title; author=t.author; replies=t.replies; lights=t.lights
        image=t.image; zone=t.zone; time=t.time; euid=t.euid; savedAt=Date().timeIntervalSince1970 }
    var item: ThreadItem { .init(id:id,title:title,author:author,replies:replies,lights:lights,image:image,zone:zone,time:time,euid:euid) }
}
enum LocalStore {
    static func load(_ key: String) -> [SavedThread] {
        guard let d = UserDefaults.standard.data(forKey: key),
              let v = try? JSONDecoder().decode([SavedThread].self, from: d) else { return [] }
        return v
    }
    static func save(_ key: String, _ v: [SavedThread]) {
        if let d = try? JSONEncoder().encode(v) { UserDefaults.standard.set(d, forKey: key) }
    }
    static func recordHistory(_ t: ThreadItem) {
        var v = load("history").filter { $0.id != t.id }; v.insert(SavedThread(t), at: 0)
        save("history", Array(v.prefix(300)))
    }
    static func isFavorite(_ id: String) -> Bool { load("favorites").contains { $0.id == id } }
    @discardableResult static func toggleFavorite(_ t: ThreadItem) -> Bool {
        var v = load("favorites")
        if v.contains(where: { $0.id == t.id }) { v.removeAll { $0.id == t.id }; save("favorites", v); return false }
        v.insert(SavedThread(t), at: 0); save("favorites", v); return true
    }
    static var searchHistory: [String] {
        get { UserDefaults.standard.stringArray(forKey: "searchHistory") ?? [] }
        set { UserDefaults.standard.set(Array(newValue.prefix(20)), forKey: "searchHistory") }
    }
    static func addSearch(_ q: String) {
        var v = searchHistory.filter { $0 != q }; v.insert(q, at: 0); searchHistory = v
    }
}

struct RetryAsyncImage: View {
    let url: URL; var attempt = 0
    var body: some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let img): img.resizable().scaledToFill()
            case .failure: Color.gray.opacity(0.2).overlay { Image(systemName: "photo").foregroundStyle(.secondary) }
            default: Color.gray.opacity(0.15).overlay { ProgressView().controlSize(.small) }
            }
        }.id("\(url.absoluteString)-\(attempt)")
    }
}

struct ImageViewer: View {
    let urls: [URL]; @State var index: Int; @Environment(\.dismiss) var dismiss
    @State var scale: CGFloat = 1; @State var offset: CGSize = .zero
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            TabView(selection: $index) {
                ForEach(urls.indices, id: \.self) { i in
                    RetryAsyncImage(url: urls[i]).scaledToFit()
                        .scaleEffect(i == index ? scale : 1).offset(i == index ? offset : .zero)
                        .gesture(MagnifyGesture().onChanged { scale = max(1, $0.magnification) }
                            .onEnded { _ in if scale < 1.05 { withAnimation { scale = 1; offset = .zero } } })
                        .gesture(DragGesture().onChanged { if scale > 1 { offset = $0.translation } })
                        .onTapGesture(count: 2) { withAnimation { scale = scale > 1 ? 1 : 2; offset = .zero } }
                        .tag(i)
                }
            }.tabViewStyle(.page(indexDisplayMode: .never))
            HStack {
                Text("\(index + 1)/\(urls.count)").foregroundStyle(.white)
                Spacer()
                if let u = urls[safe: index] { ShareLink(item: u) { Image(systemName: "square.and.arrow.up") } }
                Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").font(.title2) }
            }.foregroundStyle(.white).padding()
        }.statusBarHidden(true)
    }
}
extension Array { subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil } }

struct SkeletonRows: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(0..<6, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 8) {
                    Text("虎扑热帖标题占位文字虎扑热帖").font(.body)
                    Text("作者 · 123 亮 · 45 回复").font(.caption)
                }.redacted(reason: .placeholder)
            }
        }.padding().frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 顶栏频道：横滑玻璃胶囊跟手动画（用户 2026-12-30 批准渲染图方案）。
/// 原生 ScrollView 横滑 + matchedGeometryEffect 指示器在频道间滑动；
/// 拖拽胶囊本身时指示器跟手偏移、松手吸附最近频道（横向滑动跟手）。
struct ChipRow: View {
    let titles: [String]; @Binding var selection: Int
    @Namespace var ns
    @State var dragX: CGFloat = 0
    @State var centers: [Int: CGFloat] = [:]
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(titles.indices, id: \.self) { i in
                        Text(titles[i])
                            .font(.subheadline.weight(selection == i ? .semibold : .regular))
                            .foregroundStyle(selection == i ? Color.red : Color.primary)
                            .padding(.horizontal, 16).padding(.vertical, 8)
                            .background {
                                if selection == i {
                                    Capsule().fill(Color.red.opacity(0.14))
                                        .glassEffect(.regular.interactive(), in: .capsule)
                                        .matchedGeometryEffect(id: "chipCapsule", in: ns)
                                        .offset(x: dragX)
                                } else {
                                    Capsule().fill(Color.gray.opacity(0.10))
                                }
                            }
                            .contentShape(Capsule())
                            .background(GeometryReader { g in
                                Color.clear.onAppear { centers[i] = g.frame(in: .named("chipRow")).midX }
                                    .onChange(of: g.frame(in: .named("chipRow")).midX) { _, v in centers[i] = v }
                            })
                            .onTapGesture {
                                withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) { selection = i }
                            }
                            .id(i)
                    }
                }.padding(.horizontal).padding(.vertical, 8)
                .coordinateSpace(name: "chipRow")
                // 拖拽胶囊跟手：仅当横向位移占优时接管，避免与横滑滚动打架太久——
                // 用 simultaneousGesture 并在松手吸附；滚动仍可进行。
                .simultaneousGesture(DragGesture(minimumDistance: 24)
                    .onChanged { v in
                        if abs(v.translation.width) > abs(v.translation.height) * 1.5 {
                            dragX = v.translation.width * 0.55
                        }
                    }
                    .onEnded { v in
                        let target = (centers[selection] ?? 0) + v.translation.width * 0.55
                        let nearest = centers.min { abs($0.value - target) < abs($1.value - target) }?.key
                        withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
                            dragX = 0
                            if let nearest, titles.indices.contains(nearest) { selection = nearest }
                        }
                    })
            }
            .onChange(of: selection) { _, v in
                withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
                    proxy.scrollTo(v, anchor: .center)
                }
            }
        }
    }
}

struct SearchPage: View {
    @EnvironmentObject var store: Store
    @State var query = ""; @State var items: [ThreadItem] = []; @State var loading = false
    @State var history: [String] = LocalStore.searchHistory
    var body: some View {
        List {
            if items.isEmpty && !loading {
                if !history.isEmpty {
                    Section("搜索历史") {
                        ForEach(history, id: \.self) { h in
                            Button(h) { query = h; Task { await search() } }
                                .swipeActions { Button("删除", role: .destructive) {
                                    history.removeAll { $0 == h }; LocalStore.searchHistory = history } }
                        }
                        Button("清空历史", role: .destructive) { history = []; LocalStore.searchHistory = [] }
                    }
                }
            }
            ForEach(items) { t in NavigationLink { ThreadPage(t: t) } label: { ThreadRow(t: t) } }
            if loading { HStack { Spacer(); ProgressView(); Spacer() } }
        }.listStyle(.plain).navigationTitle("搜索")
        .searchable(text: $query, prompt: "搜索帖子")
        .onSubmit(of: .search) { Task { await search() } }
        .overlay { if items.isEmpty && history.isEmpty && !loading {
            ContentUnavailableView("搜索虎扑", systemImage: "magnifyingglass", description: Text("输入关键词后回车")) } }
    }
    func search() async {
        let q = query.trimmingCharacters(in: .whitespaces); guard !q.isEmpty else { return }
        LocalStore.addSearch(q); history = LocalStore.searchHistory
        loading = true; defer { loading = false }
        let enc = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? q
        for url in ["https://bbs.hupu.com/search?q=\(enc)", "https://m.hupu.com/search?q=\(enc)"] {
            if let h = await store.fetch(url, mobile: url.contains("m.hupu")) {
                let t = Parser.threads(h); if !t.isEmpty { items = t; return }
            }
        }
        items = []; ToastCenter.shared.show("未搜到结果")
    }
}

struct SavedListPage: View {
    let title: String; let key: String
    @State var items: [SavedThread] = []; @State var query = ""
    var shown: [SavedThread] { query.isEmpty ? items : items.filter { $0.title.localizedCaseInsensitiveContains(query) } }
    var body: some View {
        List {
            ForEach(shown) { s in
                NavigationLink { ThreadPage(t: s.item) } label: { ThreadRow(t: s.item) }
                    .swipeActions { Button("删除", role: .destructive) {
                        items.removeAll { $0.id == s.id }; LocalStore.save(key, items) } }
            }
        }.listStyle(.plain).navigationTitle(title).searchable(text: $query, prompt: "查找")
        .toolbar { if !items.isEmpty { Button("清空", role: .destructive) { items = []; LocalStore.save(key, []) } } }
        .overlay { if items.isEmpty { ContentUnavailableView("暂无\(title)", systemImage: "tray") } }
        .onAppear { items = LocalStore.load(key) }
    }
}

struct DisclaimerGate: View {
    @Binding var agreed: Bool; @State var reachedBottom = false
    var body: some View {
        VStack(spacing: 16) {
            Text("使用须知").font(.title2.bold()).padding(.top, 24)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("虎仔 iOS 是非官方虎扑客户端，基于开源项目 Kanezikiiu/Huzai（GPL-3.0）移植。")
                    Text("帖子、评论、图片与视频等内容版权归虎扑及其用户所有，本应用仅作浏览工具，禁止商业用途。")
                    Text("登录通过虎扑官方页面完成，账号凭据不经过本应用服务器；请自行保管账号，遵守虎扑社区规则。")
                    Text("接口与网页结构可能变化，部分功能可能暂时不可用。继续使用即表示你理解并同意以上说明。")
                    Color.clear.frame(height: 1).onAppear { reachedBottom = true }
                }.padding(.horizontal)
            }
            Button("同意并继续") { agreed = true }
                .buttonStyle(.borderedProminent).disabled(!reachedBottom).padding(.bottom, 24)
            if !reachedBottom { Text("请滚动到底部").font(.caption).foregroundStyle(.secondary) }
        }.interactiveDismissDisabled(true)
    }
}

/// 人数格式化（对照安卓 formatCount）：117494 → 11.7万
func huzaiFormatCount(_ n: Int64) -> String {
    n >= 10000 ? String(format: "%.1f万", Double(n) / 10000) : "\(n)"
}

/// 评分页赛程卡「最高分球员预览」（对照安卓 ScorePageWidgets.PlayerScoreCard
/// + screenshots/score_schedule.jpg 灰底圆角卡：头像/名字/人数评分/大分/「神评」）。
/// 安卓数据是赛程接口内嵌 scoreItemInfo；iOS 的 MatchItem（P4）无该字段，
/// 按任务口径改为拉该场评分树（getCurAndSubNodeByBizKey，参数 match.bizType/bizNo，
/// 足球 bizNo 为空时先 queryMatchDetailScoreUrl 解析，同 P4 MatchDetailPage.load），
/// 跨全部对局取 scoreAvg 最高者（同分取评分人数多者）。无评分/未开赛（bizType 空）
/// 不渲染、不发请求。结果静态缓存，列表滚动复用不重拉。
/// P4 侧接入（matchRow 的 VStack 末尾一行）：
///     MatchTopPlayerPreview(match: m)
struct MatchTopPlayerPreview: View {
    let match: MatchItem
    @State var player: ScorePlayer?
    @MainActor static var cache: [String: ScorePlayer] = [:]
    @MainActor static var done: Set<String> = []
    var cacheKey: String { "\(match.bizType)|\(match.bizNo)|\(match.id)" }
    var body: some View {
        Group {
            if let p = player { card(p) }
        }
        .task(id: cacheKey) { await load() }
    }
    func card(_ p: ScorePlayer) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                if let u = URL(string: p.image), !p.image.isEmpty {
                    RetryAsyncImage(url: u).frame(width: 36, height: 36)
                        .clipShape(Circle()).clipped()
                } else {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.system(size: 36)).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    Text(p.count > 0 ? "\(huzaiFormatCount(p.count))人评分" : match.scoreCount)
                        .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(p.scoreAvg).font(.system(size: 24, weight: .bold))
                    .foregroundStyle(Self.scoreColor(p.scoreAvg))
            }
            if !p.hot.isEmpty {
                Text("「\(p.hot)」").font(.system(size: 13)).foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }
    /// 分数配色（对照安卓 scoreColor）：>=7 绿 / 5–6.9 橙 / <5 红
    static func scoreColor(_ s: String) -> Color {
        guard let v = Double(s) else { return .primary }
        if v >= 7 { return Color(red: 0x30 / 255, green: 0xA4 / 255, blue: 0x6C / 255) }
        if v >= 5 { return Color(red: 0xF5 / 255, green: 0xA5 / 255, blue: 0x24 / 255) }
        return Color(red: 0xE5 / 255, green: 0x48 / 255, blue: 0x4D / 255)
    }
    @MainActor func load() async {
        if let hit = Self.cache[cacheKey] { player = hit; return }
        if Self.done.contains(cacheKey) { return }
        guard !match.bizType.isEmpty else { return }
        var bizNo = match.bizNo
        if bizNo.isEmpty && match.bizType == "football_match" {
            if let r = await fetchRaw(
                "https://football-api.hupu.com/3/8.0.73/match/queryMatchDetailScoreUrl?matchId=\(match.id)",
                referer: "https://m.hupu.com/soccer/schedule"),
               let m = r.range(of: "outBizNo=") {
                bizNo = String(r[m.upperBound...].prefix { $0.isNumber })
            }
        }
        guard !bizNo.isEmpty else { Self.done.insert(cacheKey); return }
        // 评分树分页聚合（pageSize=50；预览卡限 3 页防列表内请求爆炸，
        // 扁平大名单第 4 页后若有更高分会漏，见报告未验证项）
        var page = 1, merged: [String: Any]? = nil
        while page <= 3 {
            guard let j = await fetchRaw(
                "https://games.mobileapi.hupu.com/1/8.0.99/bplcommentapi/bpl/score_tree/getCurAndSubNodeByBizKey?outBizType=\(match.bizType)&outBizNo=\(bizNo)&relation=CHILD&page=\(page)&pageSize=50",
                referer: "https://bbs.hupu.com/") else { break }
            let root = J.parse(j)
            let pr = J.dict(J.dict(root["data"])["pageResult"])
            let items = J.arr(pr["data"]); let totalCount = J.long(pr, "totalCount")
            if merged == nil { merged = root }
            else {
                var m = merged!
                var data = J.dict(m["data"]); var mpr = J.dict(data["pageResult"])
                mpr["data"] = J.arr(mpr["data"]) + items; data["pageResult"] = mpr; m["data"] = data
                merged = m
            }
            let have = J.arr(J.dict(J.dict(merged!["data"])["pageResult"])["data"]).count
            if items.isEmpty || Int64(have) >= totalCount { break }
            page += 1
        }
        Self.done.insert(cacheKey)
        guard let merged,
              let data = try? JSONSerialization.data(withJSONObject: merged),
              let tree = MatchParser.scoreTree(String(data: data, encoding: .utf8) ?? "")
        else { return }
        let top = tree.rounds.flatMap(\.players)
            .filter { Double($0.scoreAvg) != nil }
            .max { a, b in
                let (sa, sb) = (Double(a.scoreAvg) ?? 0, Double(b.scoreAvg) ?? 0)
                return sa != sb ? sa < sb : a.count < b.count
            }
        if let top { Self.cache[cacheKey] = top; player = top }
    }
}
