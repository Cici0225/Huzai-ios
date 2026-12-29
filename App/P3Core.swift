import SwiftUI
import UniformTypeIdentifiers

// P3 收口（对照安卓 pages/data 剩余项）：
// DisplaySettings/CustomSettings/DefaultSort/FilterBlockSettings -> SettingsPage+BlockListPage
// NewPostPage/NewPostVote/HupuDraft -> NewPostPage（草稿本地持久化，投票选项随帖提交尝试）
// DqRank/NbaRank/NbaStats -> RankPage（网页解析 best effort，未实测）
// PmPage/PmThreadViewer -> PmThreadPage（会话页，发送尝试）
// HupuSync -> 本地数据导出/导入 JSON（收藏/历史/屏蔽/草稿）
// 深链 huzai://thread/<tid> 打开帖子；外观/默认排序/无图模式偏好。

enum PrefsFilter {
    static var blockedAuthors: [String] {
        get { UserDefaults.standard.stringArray(forKey: "blockedAuthors") ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "blockedAuthors") }
    }
    static var blockedKeywords: [String] {
        get { UserDefaults.standard.stringArray(forKey: "blockedKeywords") ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "blockedKeywords") }
    }
    static func apply(_ items: [ThreadItem]) -> [ThreadItem] {
        let a = Set(blockedAuthors), k = blockedKeywords
        if a.isEmpty && k.isEmpty { return items }
        return items.filter { t in
            !a.contains(t.author) && !k.contains(where: { !$0.isEmpty && t.title.localizedCaseInsensitiveContains($0) })
        }
    }
}

struct SettingsPage: View {
    @AppStorage("huzaiAppearance") var appearance = 0   // 0系统 1浅色 2深色
    @AppStorage("huzaiDefaultSort") var defaultSort = 0 // 0默认 1最新 2最热
    @AppStorage("huzaiHideImages") var hideImages = false
    @AppStorage("huzaiFontSize") var fontSize = 16.0
    @State var cacheMsg = ""
    var body: some View {
        List {
            Section("显示") {
                Picker("外观", selection: $appearance) {
                    Text("跟随系统").tag(0); Text("浅色").tag(1); Text("深色").tag(2)
                }
                HStack { Text("阅读字号"); LiquidSlider(value: $fontSize, range: 12...22); Text("\(Int(fontSize))") }
                Toggle("无图模式（列表不加载封面）", isOn: $hideImages)
            }
            Section("浏览") {
                Picker("回复默认排序", selection: $defaultSort) {
                    Text("默认").tag(0); Text("最新").tag(1); Text("最热").tag(2)
                }
                NavigationLink { BlockListPage() } label: { Label("屏蔽管理", systemImage: "hand.raised.fill") }
            }
            Section("数据") {
                NavigationLink { SyncPage() } label: { Label("数据导出 / 导入", systemImage: "arrow.up.arrow.down.circle.fill") }
                Button("清除图片缓存") {
                    URLCache.shared.removeAllCachedResponses()
                    cacheMsg = "缓存已清除"; ToastCenter.shared.show(cacheMsg)
                }
                if !cacheMsg.isEmpty { Text(cacheMsg).font(.caption).foregroundStyle(.secondary) }
            }
            Section("关于") {
                LabeledContent("版本", value: "1.5.0 (7)")
                NavigationLink { AboutPage() } label: { Label("关于虎仔", systemImage: "info.circle") }
            }
        }.navigationTitle("设置")
    }
}

struct BlockListPage: View {
    @State var authors = PrefsFilter.blockedAuthors
    @State var keywords = PrefsFilter.blockedKeywords
    @State var newAuthor = ""; @State var newKeyword = ""
    var body: some View {
        List {
            Section("屏蔽作者（首页信息流隐藏）") {
                ForEach(authors, id: \.self) { a in
                    Text(a).swipeActions { Button("移除", role: .destructive) {
                        authors.removeAll { $0 == a }; PrefsFilter.blockedAuthors = authors } }
                }
                HStack { TextField("作者昵称", text: $newAuthor)
                    Button("添加") { add($newAuthor, &authors); PrefsFilter.blockedAuthors = authors } }
            }
            Section("屏蔽关键词（标题含词隐藏）") {
                ForEach(keywords, id: \.self) { k in
                    Text(k).swipeActions { Button("移除", role: .destructive) {
                        keywords.removeAll { $0 == k }; PrefsFilter.blockedKeywords = keywords } }
                }
                HStack { TextField("关键词", text: $newKeyword)
                    Button("添加") { add($newKeyword, &keywords); PrefsFilter.blockedKeywords = keywords } }
            }
        }.navigationTitle("屏蔽管理")
    }
    func add(_ field: Binding<String>, _ list: inout [String]) {
        let v = field.wrappedValue.trimmingCharacters(in: .whitespaces)
        guard !v.isEmpty, !list.contains(v) else { return }
        list.append(v); field.wrappedValue = ""
    }
}

struct Draft: Codable, Identifiable {
    var id: String; var zonePath: String; var title: String; var content: String
    var voteOptions: [String]; var savedAt: Double
}
enum DraftStore {
    static func load() -> [Draft] {
        guard let d = UserDefaults.standard.data(forKey: "drafts"),
              let v = try? JSONDecoder().decode([Draft].self, from: d) else { return [] }
        return v
    }
    static func save(_ v: [Draft]) {
        if let d = try? JSONEncoder().encode(v) { UserDefaults.standard.set(d, forKey: "drafts") }
    }
    static func upsert(_ draft: Draft) {
        var v = load().filter { $0.id != draft.id }; v.insert(draft, at: 0); save(Array(v.prefix(50)))
    }
    static func remove(_ id: String) { save(load().filter { $0.id != id }) }
}

struct NewPostPage: View {
    @EnvironmentObject var store: Store
    @State var zonePath = "bxj"; @State var zoneName = "步行街"; @State var title = ""; @State var content = ""
    @State var voteText = ""; @State var msg = ""; @State var sending = false
    @State var draftId = UUID().uuidString
    var body: some View {
        Form {
            Section("专区") {
                NavigationLink { ZonePickerPage(zonePath: $zonePath, zoneName: $zoneName) } label: {
                    HStack { Text("发布到"); Spacer()
                        Text(zoneName).foregroundStyle(.secondary) }
                }
            }
            Section("标题") { TextField("标题", text: $title) }
            Section("正文") {
                TextEditor(text: $content).frame(minHeight: 160)
                Text("\(content.count) 字 · 草稿自动保存").font(.caption).foregroundStyle(.secondary)
            }
            Section("投票（可选，每行一个选项）") {
                TextEditor(text: $voteText).frame(minHeight: 64)
            }
            Section {
                Button(sending ? "发布中…" : "发布") { Task { await publish() } }
                    .disabled(sending || title.trimmingCharacters(in: .whitespaces).isEmpty)
                if !store.loggedIn { Text("未登录：可先写草稿，登录后发布").font(.caption).foregroundStyle(.secondary) }
                if !msg.isEmpty { Text(msg).font(.caption) }
            }
            Section("草稿箱") {
                ForEach(DraftStore.load()) { d in
                    Button { draftId = d.id; zonePath = d.zonePath; zoneName = zones.first { $0.path == d.zonePath }?.name ?? d.zonePath; title = d.title
                             content = d.content; voteText = d.voteOptions.joined(separator: "\n") }
                    label: { VStack(alignment: .leading) {
                        Text(d.title.isEmpty ? "（无标题）" : d.title).lineLimit(1)
                        Text(Date(timeIntervalSince1970: d.savedAt), style: .date)
                            .font(.caption).foregroundStyle(.secondary) } }
                    .swipeActions { Button("删除", role: .destructive) { DraftStore.remove(d.id) } }
                }
            }
        }.navigationTitle("发帖")
        .onChange(of: title) { _, _ in autosave() }
        .onChange(of: content) { _, _ in autosave() }
        .onChange(of: voteText) { _, _ in autosave() }
        .onChange(of: zonePath) { _, _ in autosave() }
    }
    var voteOptions: [String] {
        voteText.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
    func autosave() {
        guard !title.isEmpty || !content.isEmpty else { return }
        DraftStore.upsert(.init(id: draftId, zonePath: zonePath, title: title, content: content,
                                voteOptions: voteOptions, savedAt: Date().timeIntervalSince1970))
    }
    func publish() async {
        guard store.loggedIn else { msg = "请先登录，草稿已保存"; return }
        sending = true; defer { sending = false }
        func esc(_ s: String) -> String {
            s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
             .replacingOccurrences(of: "\n", with: "\\n")
        }
        let votes = voteOptions.map { "\"\(esc($0))\"" }.joined(separator: ",")
        let body = "{\"zone\":\"\(zonePath)\",\"title\":\"\(esc(title))\",\"content\":\"\(esc(content))\",\"voteOptions\":[\(votes)]}"
        let r = await store.fetch("https://bbs.hupu.com/pcmapi/pc/bbs/v1/thread/create", post: body)
        if r != nil { msg = "已提交（接口未实测，请到专区确认）"; DraftStore.remove(draftId); title = ""; content = ""; voteText = "" }
        else { msg = "发布失败，草稿已保留" }
    }
}

struct RankPage: View {
    @EnvironmentObject var store: Store
    @State var seg = 0; @State var items: [ThreadItem] = []; @State var loading = false
    let segs = ["懂球帝榜", "NBA榜", "NBA数据"]
    let urls = ["https://bbs.hupu.com/soccer", "https://bbs.hupu.com/nba", "https://www.hupu.com/nba"]
    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $seg) { ForEach(segs.indices, id: \.self) { Text(segs[$0]).tag($0) } }
                .pickerStyle(.segmented).padding().onChange(of: seg) { _, v in Task { await load(v) } }
            List(items) { t in NavigationLink { ThreadPage(t: t) } label: { ThreadRow(t: t) } }
                .listStyle(.plain)
                .overlay { if loading { ProgressView() }
                           else if items.isEmpty { ContentUnavailableView("暂无榜单数据", systemImage: "list.number",
                               description: Text("榜单接口未实测，下拉重试")) } }
                .refreshable { await load(seg) }
        }.navigationTitle("榜单").task { await load(0) }
    }
    func load(_ v: Int) async {
        loading = true; defer { loading = false }
        if let h = await store.fetch(urls[v]) { items = PrefsFilter.apply(Parser.threads(h)) }
    }
}

struct PmThreadPage: View {
    let title: String
    @EnvironmentObject var store: Store
    @State var text = ""; @State var sent: [String] = []; @State var msg = ""
    var body: some View {
        VStack(spacing: 0) {
            List {
                if sent.isEmpty { Text("暂无本地会话记录").foregroundStyle(.secondary) }
                ForEach(sent.indices, id: \.self) { i in
                    HStack { Spacer(); Text(sent[i]).padding(10)
                        .background(Color.red.opacity(0.15), in: RoundedRectangle(cornerRadius: 12)) }
                }
                if !msg.isEmpty { Text(msg).font(.caption).foregroundStyle(.secondary) }
            }.listStyle(.plain)
            HStack {
                TextField(store.loggedIn ? "发私信…" : "登录后发私信", text: $text).textFieldStyle(.roundedBorder)
                Button("发送") { Task { await send() } }.disabled(!store.loggedIn || text.isEmpty)
            }.padding(8).huzaiGlass(interactive: false).padding(.horizontal, 8).padding(.bottom, 4)
        }.navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
    func send() async {
        let body = "{\"content\":\"\(text.replacingOccurrences(of: "\"", with: "\\\""))\"}"
        let r = await store.fetch("https://bbs.hupu.com/pcmapi/pc/space/v1/pm/send", post: body)
        if r != nil { sent.append(text); text = ""; msg = "已提交（接口未实测）" }
        else { msg = "发送失败" }
    }
}

struct SyncPayload: Codable {
    var favorites: [SavedThread]; var history: [SavedThread]
    var blockedAuthors: [String]; var blockedKeywords: [String]; var drafts: [Draft]
}
struct SyncPage: View {
    @State var exportURL: URL?; @State var importing = false; @State var msg = ""
    var body: some View {
        List {
            Section {
                Button("导出本地数据 JSON") { export() }
                if let u = exportURL { ShareLink(item: u) { Label("分享导出文件", systemImage: "square.and.arrow.up") } }
                Button("导入本地数据 JSON") { importing = true }
                if !msg.isEmpty { Text(msg).font(.caption) }
            } footer: { Text("含收藏、浏览记录、屏蔽名单、草稿；不含登录 Cookie。导入将覆盖同类本地数据。") }
        }.navigationTitle("数据同步")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            guard case .success(let url) = result,
                  url.startAccessingSecurityScopedResource() else { msg = "导入取消或无权限"; return }
            defer { url.stopAccessingSecurityScopedResource() }
            guard let data = try? Data(contentsOf: url),
                  let p = try? JSONDecoder().decode(SyncPayload.self, from: data) else { msg = "文件格式不对"; return }
            LocalStore.save("favorites", p.favorites); LocalStore.save("history", p.history)
            PrefsFilter.blockedAuthors = p.blockedAuthors; PrefsFilter.blockedKeywords = p.blockedKeywords
            DraftStore.save(p.drafts); msg = "导入完成"
        }
    }
    func export() {
        let p = SyncPayload(favorites: LocalStore.load("favorites"), history: LocalStore.load("history"),
                            blockedAuthors: PrefsFilter.blockedAuthors,
                            blockedKeywords: PrefsFilter.blockedKeywords, drafts: DraftStore.load())
        guard let data = try? JSONEncoder().encode(p) else { msg = "导出失败"; return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("huzai-sync.json")
        do { try data.write(to: url); exportURL = url; msg = "已生成导出文件" }
        catch { msg = "导出失败：\(error.localizedDescription)" }
    }
}
