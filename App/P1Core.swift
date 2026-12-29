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

struct ChipRow: View {
    let titles: [String]; @Binding var selection: Int
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(titles.indices, id: \.self) { i in
                        Button(titles[i]) { withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { selection = i } }
                            .font(.subheadline.weight(selection == i ? .semibold : .regular))
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .background(selection == i ? Color.red.opacity(0.15) : Color.gray.opacity(0.12), in: Capsule())
                            .foregroundStyle(selection == i ? Color.red : Color.primary).id(i)
                    }
                }.padding(.horizontal).padding(.vertical, 8)
            }.onChange(of: selection) { _, v in withAnimation { proxy.scrollTo(v, anchor: .center) } }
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
