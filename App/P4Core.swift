import SwiftUI
import UIKit
import AVFoundation

// P4 挂账收口（对照安卓 ZonePage/HupuParser.parseCategories、ThreadDetailFloor/
// HupuApi.fetchFloorReplies、MatchDetailPage/PlayerDetailPage/HupuMatchApi+Parser、
// HupuEmoji/StickerSearch/Adoutu）：
// 1. 200+专区全量：/all-gambia pageData.categories 13大类→话题网格，收藏/搜索/缓存。
// 2. 楼中楼：m.hupu.com/api/v2/bbs-reply-detail/{tid}-{pid}，maxpid 翻页，嵌套下钻。
// 3. 球员/比赛详情：match-api 赛程（20频道）→评分树→选手详情（分布/热评/评论楼中楼）。
// 4. 表情包：官方28表情 CDN 网格插入 [name] + adoutu 公开搜索页（不碰其 API，带 Referer）。

// MARK: - JSON 小工具
enum J {
    static func dict(_ o: Any?) -> [String: Any] { o as? [String: Any] ?? [:] }
    static func arr(_ o: Any?) -> [Any] { o as? [Any] ?? [] }
    static func str(_ d: [String: Any], _ k: String) -> String {
        if let v = d[k] as? String { return v == "null" ? "" : v }
        if let v = d[k] as? NSNumber { return v.stringValue }
        return ""
    }
    static func int(_ d: [String: Any], _ k: String) -> Int {
        if let v = d[k] as? NSNumber { return v.intValue }
        return Int(str(d, k)) ?? 0
    }
    static func long(_ d: [String: Any], _ k: String) -> Int64 {
        if let v = d[k] as? NSNumber { return v.int64Value }
        return Int64(str(d, k)) ?? 0
    }
    static func dbl(_ d: [String: Any], _ k: String) -> Double {
        if let v = d[k] as? NSNumber { return v.doubleValue }
        return Double(str(d, k)) ?? 0
    }
    static func bool(_ d: [String: Any], _ k: String) -> Bool {
        if let v = d[k] as? Bool { return v }
        if let v = d[k] as? NSNumber { return v.boolValue }
        return str(d, k) == "true"
    }
    static func parse(_ s: String) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] ?? [:]
    }
    /// window.$$data={...} 平衡括号提取（对照 HupuParser.extractDollarData）
    static func dollarData(_ html: String) -> [String: Any] {
        guard let key = html.range(of: "window.$$data="),
              let brace = html.range(of: "{", range: key.upperBound..<html.endIndex) else { return [:] }
        var depth = 0, inStr = false, esc = false
        var i = brace.lowerBound
        while i < html.endIndex {
            let c = html[i]
            if esc { esc = false }
            else if c == "\\" && inStr { esc = true }
            else if c == "\"" { inStr.toggle() }
            else if !inStr && c == "{" { depth += 1 }
            else if !inStr && c == "}" {
                depth -= 1
                if depth == 0 { return parse(String(html[brace.lowerBound...i])) }
            }
            i = html.index(after: i)
        }
        return [:]
    }
}

/// 带 Referer/Cookie 的抓取（楼中楼/评分/adoutu 需要，Store.fetch 无 Referer 参数）
func fetchRaw(_ urlStr: String, referer: String, cookie: String = "", mobile: Bool = false) async -> String? {
    guard let url = URL(string: urlStr) else { return nil }
    var req = URLRequest(url: url); req.timeoutInterval = 20
    req.setValue(mobile ? "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 Chrome/124.0 Mobile Safari/537.36"
                        : "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/124.0 Safari/537.36",
                 forHTTPHeaderField: "User-Agent")
    req.setValue(referer, forHTTPHeaderField: "Referer")
    req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
    if !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
    guard let (data, resp) = try? await URLSession.shared.data(for: req),
          (resp as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true
    else { return nil }
    return String(data: data, encoding: .utf8)
}

// MARK: - 1. 专区全量
struct TopicInfo: Codable, Identifiable, Hashable {
    var topicId: String; var name: String; var url: String; var logo: String; var hot: String
    var id: String { url.isEmpty ? topicId + name : url }
    var zone: Zone { .init(id: id, name: name, path: url.hasPrefix("/") ? String(url.dropFirst()) : url) }
}
struct ZoneCategory: Codable, Identifiable {
    var cateId: String; var name: String; var logo: String; var topics: [TopicInfo]
    var id: String { cateId.isEmpty ? name : cateId }
}
enum ZoneStore {
    static func parseCategories(_ html: String) -> [ZoneCategory] {
        let pd = J.dict(J.dollarData(html)["pageData"])
        return J.arr(pd["categories"]).map { c0 in
            let c = J.dict(c0)
            let topics = J.arr(c["topics"]).map { t0 -> TopicInfo in
                let t = J.dict(t0)
                return .init(topicId: J.str(t, "topicId"), name: J.str(t, "name"),
                             url: J.str(t, "url"), logo: J.str(t, "logo"), hot: J.str(t, "countText"))
            }.filter { !$0.name.isEmpty && !$0.url.isEmpty }
            return .init(cateId: J.str(c, "cateId"), name: J.str(c, "name"),
                         logo: J.str(c, "logo"), topics: topics)
        }.filter { !$0.topics.isEmpty }
    }
    static var cached: [ZoneCategory] {
        get {
            guard let d = UserDefaults.standard.data(forKey: "zoneCategoriesCache"),
                  let v = try? JSONDecoder().decode([ZoneCategory].self, from: d) else { return [] }
            return v
        }
        set { if let d = try? JSONEncoder().encode(newValue) {
            UserDefaults.standard.set(d, forKey: "zoneCategoriesCache") } }
    }
    static var favorites: [TopicInfo] {
        get {
            guard let d = UserDefaults.standard.data(forKey: "favoriteTopics"),
                  let v = try? JSONDecoder().decode([TopicInfo].self, from: d) else { return [] }
            return v
        }
        set { if let d = try? JSONEncoder().encode(newValue) {
            UserDefaults.standard.set(d, forKey: "favoriteTopics") } }
    }
}

struct FullZonesPage: View {
    @EnvironmentObject var store: Store
    @State var cats: [ZoneCategory] = ZoneStore.cached
    @State var favs: [TopicInfo] = ZoneStore.favorites
    @State var loading = false; @State var query = ""; @State var sel = 0  // 0收藏 1全部 2+大类
    var total: Int { cats.reduce(0) { $0 + $1.topics.count } }
    var ordered: [ZoneCategory] { Prefs7.orderedCats(cats) }
    var titles: [String] { ["收藏", "全部"] + ordered.map(\.name) }
    var shown: [TopicInfo] {
        if !query.isEmpty {
            return cats.flatMap(\.topics).filter { $0.name.localizedCaseInsensitiveContains(query) }
        }
        if sel == 0 { return favs }
        if sel == 1 { return ordered.flatMap(\.topics) }
        return ordered[safe: sel - 2]?.topics ?? []
    }
    var body: some View {
        VStack(spacing: 0) {
            if !cats.isEmpty {
                Text("\(cats.count) 大类 · \(total) 专区").font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal)
                ChipRow(titles: titles, selection: $sel)
            }
            // 原生分页跟手（同首页）
            TabView(selection: $sel) {
                ForEach(titles.indices, id: \.self) { i in
                    ScrollView {
                        let items = query.isEmpty
                            ? (i == 0 ? favs : i == 1 ? ordered.flatMap(\.topics)
                               : ordered[safe: i - 2]?.topics ?? [])
                            : shown
                        if items.isEmpty && !loading {
                            ContentUnavailableView(query.isEmpty && i == 0 ? "暂无收藏专区" : "暂无专区",
                                systemImage: "square.grid.2x2",
                                description: Text(i == 0 && query.isEmpty ? "点专区右上角星标收藏" : "下拉刷新重试"))
                                .padding(.top, 60)
                        }
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())],
                                  spacing: 12) {
                            ForEach(items) { t in topicCell(t) }
                        }.padding()
                    }
                    .refreshable { await load(force: true) }
                    .tag(i)
                }
            }.tabViewStyle(.page(indexDisplayMode: .never))
            .overlay { if loading && cats.isEmpty { ProgressView() } }
        }
        .navigationTitle("专区")
        .toolbar { ToolbarItem(placement: .topBarTrailing) {
            Button { Task { await load(force: true) } } label: {
                Image(systemName: "arrow.clockwise") } } }
        .searchable(text: $query, prompt: "搜索专区（共 \(total) 个）")
        .task { if favs.isEmpty && sel == 0 { sel = 1 }; await load(force: cats.isEmpty) }
    }
    func topicCell(_ t: TopicInfo) -> some View {
        let isFav = favs.contains { $0.id == t.id }
        return NavigationLink { ZoneFeed(z: t.zone) } label: {
            VStack(spacing: 6) {
                if let u = URL(string: t.logo), !t.logo.isEmpty {
                    RetryAsyncImage(url: u).frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 10)).clipped()
                } else {
                    Image(systemName: "square.grid.2x2.fill").font(.title2).foregroundStyle(.red)
                        .frame(width: 44, height: 44)
                }
                Text(t.name).font(.subheadline).lineLimit(1).foregroundStyle(.primary)
                if !t.hot.isEmpty { Text(t.hot).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
            }.frame(maxWidth: .infinity).padding(.vertical, 10)
            .background(Color.gray.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            .overlay(alignment: .topTrailing) {
                Button { toggleFav(t) } label: {
                    Image(systemName: isFav ? "star.fill" : "star")
                        .foregroundStyle(isFav ? .yellow : .secondary).font(.caption)
                }.buttonStyle(.plain).padding(6)
            }
        }.buttonStyle(.plain)
    }
    func toggleFav(_ t: TopicInfo) {
        if favs.contains(where: { $0.id == t.id }) { favs.removeAll { $0.id == t.id } }
        else { favs.insert(t, at: 0) }
        ZoneStore.favorites = favs
        ToastCenter.shared.show(favs.contains { $0.id == t.id } ? "已收藏专区" : "已取消收藏")
    }
    func load(force: Bool) async {
        if !force && !cats.isEmpty { return }
        loading = true; defer { loading = false }
        if let h = await store.fetch("https://bbs.hupu.com/all-gambia") {
            let c = ZoneStore.parseCategories(h)
            if !c.isEmpty { cats = c; ZoneStore.cached = c; return }
        }
        if cats.isEmpty {  // 接口失败兜底：旧 16 专区
            cats = [.init(cateId: "fallback", name: "常用", logo: "",
                          topics: zones.map { .init(topicId: $0.id, name: $0.name,
                                                     url: "/" + $0.path, logo: "", hot: "") })]
            ToastCenter.shared.show("专区全量加载失败，已显示常用专区")
        }
    }
}

// MARK: - 2. 楼中楼
struct SubReply: Identifiable {
    var id: String; var author: String; var avatar: String; var content: String
    var lights: Int; var nested: Int; var quoteUser: String; var time: String; var isOP: Bool
}
struct FloorPage: View {
    let tid: String; let parent: ReplyItem
    @EnvironmentObject var store: Store
    @State var subs: [SubReply] = []; @State var loading = true; @State var loadingMore = false
    @State var hasMore = false; @State var failed = false
    @State var comment = ""; @State var msg = ""
    var body: some View {
        List {
            Section("原楼层") {
                VStack(alignment: .leading, spacing: 6) {
                    HStack { Text(parent.author).bold(); Spacer()
                        Label("\(parent.lights)", systemImage: "hand.thumbsup").foregroundStyle(.secondary) }
                    HtmlContent(html: parent.content)
                }
            }
            Section("楼中楼（\(subs.count)）") {
                ForEach(subs) { s in subRow(s) }
                if loading { HStack { Spacer(); ProgressView(); Spacer() } }
                else if failed { Button("加载失败，点击重试") { Task { await load() } } }
                else if subs.isEmpty { Text("暂无楼中楼回复").foregroundStyle(.secondary) }
                if hasMore {
                    Button(loadingMore ? "加载中…" : "加载更多") { Task { await loadMore() } }
                        .disabled(loadingMore)
                }
            }
            if !msg.isEmpty { Text(msg).font(.caption).foregroundStyle(.secondary) }
        }
        .navigationTitle("楼中楼").navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .safeAreaInset(edge: .bottom) {
            CommentBar(text: $comment, placeholder: store.loggedIn ? "回复该楼层…" : "登录后回复",
                       enabled: store.loggedIn) { Task { await send() } }
        }
        .task { await load() }
    }
    @ViewBuilder func subRow(_ s: SubReply) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if let u = URL(string: s.avatar), !s.avatar.isEmpty {
                    RetryAsyncImage(url: u).frame(width: 28, height: 28).clipShape(Circle()).clipped()
                }
                Text(s.author).bold()
                if s.isOP { Text("楼主").font(.caption2).padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Color.red.opacity(0.15), in: Capsule()).foregroundStyle(.red) }
                Spacer()
                Label("\(s.lights)", systemImage: "hand.thumbsup").foregroundStyle(.secondary).font(.caption)
            }
            if !s.quoteUser.isEmpty {
                Text("回复 @\(s.quoteUser)").font(.caption).foregroundStyle(.secondary)
            }
            HtmlContent(html: s.content)
            HStack(spacing: 14) {
                if !s.time.isEmpty { Text(s.time).font(.caption2).foregroundStyle(.secondary) }
                if s.nested > 0 {
                    NavigationLink {
                        FloorPage(tid: tid, parent: .init(id: s.id, author: s.author,
                            content: s.content, lights: s.lights, floor: 0, avatar: nil))
                    } label: { Label("\(s.nested) 条回复", systemImage: "bubble.left.and.bubble.right")
                        .font(.caption) }
                }
            }
        }.padding(.vertical, 2)
    }
    func fetchPage(maxpid: String?) async -> (subs: [SubReply], hasMore: Bool)? {
        var url = "https://m.hupu.com/api/v2/bbs-reply-detail/\(tid)-\(parent.id)"
        if let maxpid, !maxpid.isEmpty { url += "?maxpid=\(maxpid)" }
        guard let json = await fetchRaw(url, referer: "https://m.hupu.com/bbs/\(tid).html",
                                        cookie: store.cookie) else { return nil }
        let data = J.dict(J.parse(json)["data"])
        let arr = J.arr(data["replies"])
        let out: [SubReply] = arr.map { o0 in
            let o = J.dict(o0); let user = J.dict(o["user"]); let quote = J.dict(o["quote"])
            var content = J.str(o, "content")
            if content.isEmpty { content = J.str(o, "dealContent") }
            return .init(id: J.str(o, "pid"),
                         author: [J.str(user, "username"), J.str(user, "nickname"), J.str(o, "username")]
                            .first { !$0.isEmpty } ?? "虎扑JR",
                         avatar: [J.str(user, "header"), J.str(user, "avatar"), J.str(user, "headImg")]
                            .first { !$0.isEmpty } ?? "",
                         content: content,
                         lights: max(J.int(o, "lights"), J.int(o, "allLightCount")),
                         nested: J.int(o, "replies"),
                         quoteUser: J.str(quote, "username"),
                         time: J.str(user, "createDt"),
                         isOP: J.bool(o, "lz"))
        }.filter { !$0.id.isEmpty }
        return (out, J.int(data, "nextPage") > 0)
    }
    func load() async {
        loading = true; failed = false; defer { loading = false }
        if let r = await fetchPage(maxpid: nil) { subs = r.subs; hasMore = r.hasMore }
        else { failed = true }
    }
    func loadMore() async {
        guard let last = subs.last?.id else { return }
        loadingMore = true; defer { loadingMore = false }
        if let r = await fetchPage(maxpid: last) {
            let seen = Set(subs.map(\.id))
            subs += r.subs.filter { !seen.contains($0.id) }; hasMore = r.hasMore
        }
    }
    func send() async {
        let esc = comment.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "\n", with: "\\n")
        let r = await store.fetch("https://bbs.hupu.com/pcmapi/pc/bbs/v1/reply/create",
            post: "{\"tid\":\"\(tid)\",\"pid\":\"\(parent.id)\",\"quotePid\":\"\(parent.id)\",\"content\":\"\(esc)\"}")
        msg = r == nil ? "发送失败" : "已提交（接口未实测）"
        if r != nil { comment = ""; await load() }
    }
}

// MARK: - 3. 比赛 / 球员详情（评分树）
struct MatchTeam: Identifiable { var id: String; var name: String; var logo: String; var score: String }
struct MatchItem: Identifiable {
    var id: String; var statusDesc: String; var intro: String; var name: String
    var timeText: String; var scoreCount: String; var home: MatchTeam?; var away: MatchTeam?
    var bizType: String; var bizNo: String
}
struct MatchDay: Identifiable { var id: String; var label: String; var matches: [MatchItem] }
struct ScorePlayer: Identifiable {
    var id: String; var bizType: String; var name: String; var image: String
    var scoreAvg: String; var count: Int64; var hot: String; var intro: String; var hero: String
    var teamId: String = ""  // infoJson.teamId[0]，本地分组（全部/队名/趣评）用；空=中立角色
}
struct ScoreRound: Identifiable { var id: String; var name: String; var players: [ScorePlayer] }
struct ScoreComment: Identifiable {
    var id: String; var user: String; var head: String; var userId: String; var content: String
    var score: Int; var lights: Int64; var date: String; var subCount: Int; var images: [String]
    var subs: [ScoreComment]; var subjectId: String = ""
    var hasLight: Bool = false       // 服务端点亮状态（登录态；匿名恒 false）
    var ipLocation: String = ""      // IP 属地
    var audioUrl: String = ""        // 评论语音（commentAncillaryContents AUDIO）
    var audioDuration: Int = 0       // 语音时长（秒）
    var parentId: String = ""
}
/// 服务端分组（getSubGroups）：groupId/groupName/logo/rootNodeId/childCount
struct ScoreGroup: Identifiable {
    var id: Int64; var name: String; var logo: String; var rootNodeId: Int64; var childCount: Int
}

enum MatchParser {
    static func team(_ o: [String: Any]) -> MatchTeam? {
        let name = J.str(o, "memberName"); guard !name.isEmpty else { return nil }
        return .init(id: J.str(o, "memberId"), name: name, logo: J.str(o, "memberLogo"),
                     score: J.str(o, "memberBaseScore"))
    }
    static func fmtTime(_ ts: Int64) -> String {
        guard ts > 0 else { return "" }
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = "MM月dd日 HH:mm"
        return f.string(from: Date(timeIntervalSince1970: Double(ts > 10_000_000_000 ? ts / 1000 : ts)))
    }
    static func schedule(_ json: String) -> [MatchDay] {
        let days = J.arr(J.dict(J.parse(json)["result"])["dayGameData"])
        return days.compactMap { d0 in
            let d = J.dict(d0)
            let ms: [MatchItem] = J.arr(d["matchData"]).compactMap { m0 in
                let m = J.dict(m0); let mid = J.str(m, "matchId")
                guard !mid.isEmpty, mid != "0" else { return nil }
                let members = J.arr(J.dict(m["againstInfo"])["memberInfos"])
                let key = J.dict(m["scoreItemKey"])
                return .init(id: mid, statusDesc: J.str(m, "matchStatusDesc"),
                    intro: J.str(m, "matchIntroduction"), name: J.str(m, "matchName"),
                    timeText: fmtTime(J.long(m, "matchStartTimeStamp")),
                    scoreCount: J.str(m, "scoreCountText"),
                    home: members.first.map { team(J.dict($0)) } ?? nil,
                    away: members.count > 1 ? team(J.dict(members[1])) : nil,
                    bizType: J.str(key, "outBizType"), bizNo: J.str(key, "outBizNo"))
            }
            guard !ms.isEmpty else { return nil }
            let label = [J.str(d, "dateBlock"), J.str(d, "dayTime")].first { !$0.isEmpty } ?? ""
            return .init(id: label + (ms.first?.id ?? ""), label: label, matches: ms)
        }
    }
    static func soccerSchedule(_ html: String) -> [MatchDay] {
        guard let root = Parser.nextData(html) as? [String: Any] else { return [] }
        let data = J.dict(J.dict(J.dict(root["props"])["pageProps"])["data"])
        return J.arr(data["games"]).compactMap { d0 in
            let d = J.dict(d0)
            let ms: [MatchItem] = J.arr(d["data"]).compactMap { m0 in
                let m = J.dict(m0); let mid = J.str(m, "currentMatchId")
                guard !mid.isEmpty, mid != "0" else { return nil }
                let st = J.str(J.dict(m["status"]), "txt")
                let started = st != "未开始" && st != "取消" && st != "延期" && !st.isEmpty
                func tm(_ k: String, _ scoreKey: String) -> MatchTeam? {
                    let o = J.dict(m[k]); let n = J.str(o, "name"); guard !n.isEmpty else { return nil }
                    return .init(id: J.str(o, "teamId"), name: n, logo: J.str(o, "logo"),
                                 score: started ? String(J.int(m, scoreKey)) : "-")
                }
                return .init(id: mid, statusDesc: st, intro: J.str(m, "title"), name: J.str(m, "title"),
                    timeText: fmtTime(J.long(m, "begin_time")), scoreCount: J.str(m, "pv"),
                    home: tm("home", "home_score"), away: tm("away", "away_score"),
                    // 未开赛也挂 football_match：可点进赛前详情，后台换钥匙
                    // （实测未开赛 queryMatchDetailScoreUrl 返回空 result，
                    // 详情页据此显示赛前态而非失败，开赛后下拉刷新即可进评分）
                    bizType: "football_match", bizNo: "")
            }
            guard !ms.isEmpty else { return nil }
            return .init(id: J.str(d, "day") + (ms.first?.id ?? ""),
                         label: [J.str(d, "date_block"), J.str(d, "day")].first { !$0.isEmpty } ?? "",
                         matches: ms)
        }
    }
    static func player(_ n: [String: Any]) -> ScorePlayer {
        let info = J.dict(n["infoJson"])
        let desc = J.arr(info["desc"]).first as? String ?? ""
        let avg = J.dbl(n, "scoreAvg")
        return .init(id: J.str(n, "bizId"),
            bizType: { let t = J.str(n, "bizType"); return t.isEmpty ? "lol_item" : t }(),
            name: J.str(n, "name"),
            image: J.arr(n["image"]).first as? String ?? "",
            scoreAvg: avg <= 0 ? "-" : String(format: "%.1f", avg),
            count: J.long(n, "scorePersonCount"),
            hot: J.str(J.dict(J.arr(n["hotCommentModels"]).first), "commentContent"),
            intro: (desc.hasPrefix("[") || desc.hasPrefix("{")) ? "" : desc,
            hero: J.arr(info["auxiliaryPic"]).first as? String ?? "",
            teamId: (J.arr(info["teamId"]).first as? String)
                ?? (J.arr(info["teamId"]).first as? NSNumber)?.stringValue ?? "")
    }
    /// 返回 (比赛名, 总评分人数, 对局[], 是否扁平)
    static func scoreTree(_ json: String) -> (name: String, count: Int64, rounds: [ScoreRound], flat: Bool)? {
        let data = J.dict(J.parse(json)["data"])
        let selfNode = J.dict(J.dict(data["self"])["node"])
        let items = J.arr(J.dict(data["pageResult"])["data"])
        guard !items.isEmpty else { return nil }
        func isLeaf(_ item: [String: Any]) -> Bool {
            let n = J.dict(item["node"]); let t = J.str(n, "bizType")
            if t.hasSuffix("_item") { return true }
            if t.hasSuffix("_second") || t.hasSuffix("_third") {
                return J.arr(item["subNodes"]).isEmpty && J.long(item, "subNodeCount") <= 0
            }
            return false
        }
        let dicts = items.map { J.dict($0) }
        if dicts.allSatisfy(isLeaf) {
            let players = dicts.map { player(J.dict($0["node"])) }
            return (J.str(selfNode, "name"), J.long(selfNode, "summedScorePersonCount"),
                    [.init(id: "flat", name: "", players: players)], true)
        }
        let rounds: [ScoreRound] = dicts.map { item in
            let n = J.dict(item["node"])
            let players = J.arr(item["subNodes"]).map { player(J.dict(J.dict($0)["node"])) }
            return .init(id: J.str(n, "bizId") + J.str(n, "name"), name: J.str(n, "name"), players: players)
        }
        return (J.str(selfNode, "name"), J.long(selfNode, "summedScorePersonCount"),
                Array(rounds.reversed()), false)
    }
    /// 评论语音（对照安卓 HupuParser.audioFromComment）：commentAncillaryContents/
    /// ancillaryContents 中 AUDIO 附件，或直接字段 audioUrl/voiceUrl/audio{url}。
    static func audio(_ c: [String: Any]) -> (String, Int) {
        for key in ["commentAncillaryContents", "ancillaryContents"] {
            for o0 in J.arr(c[key]) {
                let o = J.dict(o0)
                let type = [J.str(o, "contentType"), J.str(o, "commentContentType")]
                    .first { !$0.isEmpty }?.uppercased() ?? ""
                let url = ["content", "commentContent", "url", "audioUrl", "voiceUrl",
                           "voice", "audio", "mediaUrl"]
                    .map { J.str(o, $0) }.first { $0.hasPrefix("http") } ?? ""
                if url.isEmpty { continue }
                let looksAudio = [".mp3", ".m4a", ".aac", "audio"]
                    .contains { url.lowercased().contains($0) }
                if type != "AUDIO" && !(type.isEmpty && looksAudio) { continue }
                let dur = J.int(o, "durationInSec") > 0 ? J.int(o, "durationInSec") : J.int(o, "duration")
                return (url, dur)
            }
        }
        let direct = ["audioUrl", "voiceUrl", "voice", "audio", "mediaUrl"]
            .map { J.str(c, $0) }.first { $0.hasPrefix("http") } ?? ""
        if !direct.isEmpty {
            return (direct, J.int(c, "durationInSec") > 0 ? J.int(c, "durationInSec") : J.int(c, "duration"))
        }
        let obj = J.dict(c["audio"])
        let u = ["url", "src", "audioUrl"].map { J.str(obj, $0) }
            .first { $0.hasPrefix("http") } ?? ""
        return (u, u.isEmpty ? 0 : J.int(obj, "durationInSec"))
    }
    static func comment(_ c: [String: Any]) -> ScoreComment {
        let subs = J.arr(c["subCommentList"]).map { comment(J.dict($0)) }
            .filter { !$0.content.isEmpty || !$0.images.isEmpty || !$0.audioUrl.isEmpty }
        let imgs = J.arr(c["commentContentImages"]).map { J.str(J.dict($0), "commentContent") }
            .filter { !$0.isEmpty }
        let (audioUrl, audioDur) = audio(c)
        var content = J.str(c, "commentContent")
        if !audioUrl.isEmpty {  // 剥掉官方语音占位文案，语音条单独渲染
            content = content.replacingOccurrences(of: "[语音]", with: "")
                .replacingOccurrences(of: "升级新版本后体验", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return .init(id: J.str(c, "commentId"),
            user: { let u = J.str(c, "commentUserName"); return u.isEmpty ? "虎扑JR" : u }(),
            head: J.str(c, "commentUserHeadImg"), userId: J.str(c, "commentUserId"),
            content: content, score: J.int(c, "score"),
            lights: J.long(c, "lightCount"), date: J.str(c, "commentDate"),
            subCount: J.int(c, "subCommentCount") + J.int(c, "descendantCount"),
            images: imgs, subs: subs,
            subjectId: { let v = J.str(J.dict(c["commentKey"]), "subjectId")
                         return v.isEmpty ? J.str(c, "subjectId") : v }(),
            hasLight: J.bool(c, "hasLight"), ipLocation: J.str(c, "ipLocation"),
            audioUrl: audioUrl, audioDuration: audioDur,
            parentId: J.str(c, "parentCommentId"))
    }
    /// getSubGroups 解析（对照安卓 parseSubGroups；实测 football_match 返回两队分组+logo）
    static func subGroups(_ json: String) -> [ScoreGroup] {
        let root = J.parse(json)
        guard J.bool(root, "success") else { return [] }
        return J.arr(root["data"]).compactMap { g0 in
            let g = J.dict(g0)
            let logo = J.arr(g["groupAttributes"]).map(J.dict)
                .first { J.str($0, "attributeKey") == "logo" }
                .map { J.str($0, "attributeValue") } ?? ""
            let grp = ScoreGroup(id: J.long(g, "groupId"), name: J.str(g, "groupName"),
                                 logo: logo, rootNodeId: J.long(g, "rootNodeId"),
                                 childCount: J.int(g, "childCount"))
            return (grp.rootNodeId > 0 && !grp.name.isEmpty) ? grp : nil
        }
    }
    /// groupAndSubNodes 成员 bizId 集合（data.nodePageResult.data[].node）
    static func groupMemberIds(_ json: String) -> Set<String> {
        let root = J.parse(json)
        guard J.bool(root, "success") else { return [] }
        let arr = J.arr(J.dict(J.dict(root["data"])["nodePageResult"])["data"])
        return Set(arr.map { J.str(J.dict(J.dict($0)["node"]), "bizId") }.filter { !$0.isEmpty })
    }
    static func comments(_ json: String) -> (list: [ScoreComment], cursor: Int64, hasMore: Bool, total: Int64) {
        let root = J.parse(json)
        if let arr = root["data"] as? [Any] {  // hottest: data 直接是数组
            return (arr.map { comment(J.dict($0)) }
                        .filter { !$0.content.isEmpty || !$0.images.isEmpty || !$0.audioUrl.isEmpty },
                    0, false, Int64(arr.count))
        }
        let data = J.dict(root["data"])
        let list = J.arr(data["comments"]).map { comment(J.dict($0)) }
            .filter { !$0.content.isEmpty || !$0.images.isEmpty || !$0.audioUrl.isEmpty }
        return (list, J.long(J.dict(data["cursor"]), "publishTime"),
                J.bool(data, "hasMore") && !list.isEmpty, J.long(data, "commentCount"))
    }
}

/// 热门赛事「项目」归类（对照安卓 HotSport 关键词表，命中即止、顺序即权重）
enum HotSport {
    static let table: [(String, [String])] = [
        ("斯诺克", ["斯诺克", "台球"]), ("乒乓球", ["乒乓球", "WTT", "乒超", "国乒"]),
        ("羽毛球", ["羽毛球", "BWF", "汤姆斯", "尤伯", "苏迪曼", "汤尤杯"]),
        ("排球", ["排球", "女排", "男排", "VNL"]),
        ("网球", ["网球", "WTA", "ATP", "中网", "大师赛", "比利-简-金杯", "温网", "法网", "澳网", "美网"]),
        ("赛车/F1", ["F1", "一级方程式", "赛车", "拉力", "摩托"]),
        ("三人篮球", ["三人篮球"]), ("篮球", ["篮球", "NBA", "CBA", "WNBA", "CUBA"]),
        ("足球", ["足球", "英超", "西甲", "意甲", "德甲", "法甲", "欧冠", "亚冠", "世界杯", "中超"]),
        ("电子竞技", ["王者荣耀", "英雄联盟", "电竞", "KPL", "LPL", "LCK", "亚运会"]),
        ("武术", ["武术", "散打", "太极"]), ("综合格斗", ["UFC", "格斗", "拳击", "MMA"]),
        ("体操", ["体操", "蹦床"]), ("棒球", ["棒球", "垒球"]),
        ("曲棍球", ["曲棍球", "手球", "水球", "橄榄球"]), ("田径", ["田径", "马拉松", "竞走"]),
        ("游泳/跳水", ["游泳", "跳水"]), ("冰雪", ["滑雪", "滑冰", "冰球", "冰壶", "短道"]),
        ("射击/射箭", ["射击", "射箭", "飞碟"]), ("重竞技", ["举重", "摔跤", "柔道", "跆拳道", "击剑"])]
    static func category(_ m: MatchItem) -> String {
        let text = m.intro + " " + m.name
        return table.first { $0.1.contains { text.contains($0) } }?.0 ?? "其他"
    }
    /// 当前数据里实际出现的项目（按权重序，「其他」垫底）+ 场次
    static func counts(_ days: [MatchDay]) -> [(String, Int)] {
        var counter: [String: Int] = [:]
        for d in days { for m in d.matches { counter[category(m), default: 0] += 1 } }
        let order = table.map(\.0) + ["其他"]
        return counter.sorted {
            (order.firstIndex(of: $0.key) ?? order.count) < (order.firstIndex(of: $1.key) ?? order.count)
        }.map { ($0.key, $0.value) }
    }
}

/// 筛选持久化（对照安卓 HupuPrefs：球队筛选按频道独立键 score_team_filter_<gameId>；
/// 热门赛事项目选中集单独存，空集=不筛选。TeamFilterSheet 在 P7 不改，持久化全在 P4 侧）
enum ScoreFilterStore {
    static func teamFilter(_ gameId: String) -> Set<String> {
        guard !gameId.isEmpty else { return [] }
        return Set(UserDefaults.standard.stringArray(forKey: "score_team_filter_\(gameId)") ?? [])
    }
    static func saveTeamFilter(_ gameId: String, _ v: Set<String>) {
        guard !gameId.isEmpty else { return }
        UserDefaults.standard.set(Array(v).sorted(), forKey: "score_team_filter_\(gameId)")
    }
    static var hotProjects: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "score_hot_selected_projects") ?? []) }
        set { UserDefaults.standard.set(Array(newValue).sorted(),
                                        forKey: "score_hot_selected_projects") }
    }
}

struct MatchCenterPage: View {
    @EnvironmentObject var store: Store
    @State var sel = 0
    @State var days: [MatchDay] = []; @State var loading = false
    @State var teamFilter: Set<String> = []
    @State var filterChannel = ""  // teamFilter 当前所属频道，保存时按此键落盘
    @State var hotProjects: Set<String> = ScoreFilterStore.hotProjects
    @State var showTeamFilter = false
    var currentGameId: String { games[safe: sel]?.0 ?? "" }
    var isHotChannel: Bool { currentGameId == "commonhotsports" }
    var filterCount: Int { teamFilter.count + (isHotChannel ? hotProjects.count : 0) }
    var games: [(String, String)] {
        let base = Prefs7.scoreGames
        return (Prefs7.hideCommonScore && !base.isEmpty ? [] : [("common", "虎扑评分")]) + base
    }
    var shownDays: [MatchDay] {
        // 热门赛事先按项目维度过滤（选中=只显示选中，空=不筛选），再叠加球队过滤
        var base = days
        if isHotChannel && !hotProjects.isEmpty {
            base = base.compactMap { d in
                let ms = d.matches.filter { hotProjects.contains(HotSport.category($0)) }
                return ms.isEmpty ? nil : MatchDay(id: d.id, label: d.label, matches: ms)
            }
        }
        if teamFilter.isEmpty { return base }
        return base.compactMap { d in
            let ms = d.matches.filter { m in
                [m.home?.name, m.away?.name].compactMap { $0 }.contains { teamFilter.contains($0) }
            }
            return ms.isEmpty ? nil : MatchDay(id: d.id, label: d.label, matches: ms)
        }
    }
    var allTeams: [String] {
        // 已选中但今天没比赛的球队也要能取消（对照安卓带 name 持久化的用意）
        Array(Set(days.flatMap { $0.matches.flatMap { [$0.home?.name, $0.away?.name].compactMap { $0 } } })
            .union(teamFilter)).sorted()
    }
    var body: some View {
        VStack(spacing: 0) {
            ChipRow(titles: games.map(\.1), selection: $sel)
                .onChange(of: sel) { _, v in Task { await load(v) } }
            // 原生分页跟手（同首页）：每频道一页，滑动切频道
            TabView(selection: $sel) {
              ForEach(games.indices, id: \.self) { gi in
                Group {
            if games[gi].0 == "common" {
                CommonScorePage()
            } else {
            List {
                if games[gi].0.hasPrefix("league-") || games[gi].0 == "epl" || games[gi].0 == "soccer" {
                    Section { NavigationLink { FootballDataPage() } label: {
                        Label("足球数据（积分榜/射手榜/球队榜）", systemImage: "soccerball") } }
                }
                ForEach(shownDays) { day in
                    Section(day.label) {
                        ForEach(day.matches) { m in
                            // 未开赛也可点：先进赛前详情（盖章打开），后台换钥匙，
                            // 换不到显示赛前态而非无导航（对照安卓 ScorePage.openMatch）
                            NavigationLink { MatchDetailPage(match: m) } label: { matchRow(m) }
                        }
                    }
                }
                if loading { HStack { Spacer(); ProgressView(); Spacer() } }
            }.listStyle(.plain)
            .overlay { if !loading && shownDays.isEmpty {
                ContentUnavailableView(days.isEmpty ? "暂无赛程" : "筛选后无比赛",
                                       systemImage: "sportscourt",
                                       description: Text(days.isEmpty ? "下拉刷新或换个频道"
                                                                      : "调整或清除筛选")) } }
            .refreshable { await load(sel) }
            }
                }.tag(gi)
              }
            }.tabViewStyle(.page(indexDisplayMode: .never))
        }.navigationTitle("评分")
        .toolbar {
            // 顶栏调整选项（原生 Menu）：评分频道增删排序/隐藏虎扑评分/球队过滤/数据入口
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    NavigationLink { ChannelPickerPage(
                        title: "评分频道",
                        all: Prefs7.allScoreGames.map { .init(name: $0.1, path: $0.0) },
                        key: "scoreChannelsV1", limit: 20) }
                    label: { Label("调整评分频道", systemImage: "slider.horizontal.3") }
                    Button { Prefs7.hideCommonScore.toggle(); sel = 0; Task { await load(0) } }
                    label: { Label(Prefs7.hideCommonScore ? "显示虎扑评分" : "隐藏虎扑评分",
                                   systemImage: "star.circle") }
                    Button { showTeamFilter = true }
                    label: { Label(filterCount == 0 ? "筛选" : "筛选(\(filterCount))",
                                   systemImage: "line.3.horizontal.decrease.circle") }
                    NavigationLink { FootballDataPage() }
                    label: { Label("足球数据（积分/球员/球队榜）", systemImage: "soccerball") }
                    NavigationLink { NbaStatsPage() }
                    label: { Label("NBA数据", systemImage: "sportscourt") }
                } label: { Image(systemName: "slider.horizontal.3") }
            }
        }
        .onAppear {
            // 频道调整后回页即时生效（桥接 scoreChannelsV1 → scoreGamesV1）
            if let c = Prefs7.channels("scoreChannelsV1") {
                Prefs7.setStrings("scoreGamesV1", c.map(\.path))
            }
            if sel >= games.count { sel = 0 }
        }
        .sheet(isPresented: $showTeamFilter) {
            if isHotChannel { hotFilterSheet }
            else { TeamFilterSheet(teams: allTeams, selected: $teamFilter) }
        }
        .onChange(of: teamFilter) { _, v in ScoreFilterStore.saveTeamFilter(filterChannel, v) }
        .onChange(of: hotProjects) { _, v in ScoreFilterStore.hotProjects = v }
        .task {
            // 默认落虎扑评分（对照安卓 commonOpen 默认 true；隐藏时落第一个赛事），
            // 不再强制跳 NBA
            sel = 0
            await load(sel)
            // 直播 30 秒轮询（对照安卓 MatchDetailPage.kt:201/ScorePage.kt:1276）：
            // 有进行中比赛时定时刷新赛程，无直播不打扰
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                if days.flatMap(\.matches).contains(where: { $0.statusDesc.contains("进行") || $0.statusDesc.contains("直播") }) {
                    await load(sel)
                }
            }
        }
    }
    /// 热门赛事筛选面板：项目维度 + 球队维度（对照安卓 1.246 合并面板；
    /// P7 的 TeamFilterSheet 只有球队，故热门频道在 P4 侧用自己的面板）
    var hotFilterSheet: some View {
        NavigationStack {
            List {
                Section("项目（空选=全部）") {
                    ForEach(HotSport.counts(days), id: \.0) { item in
                        Button {
                            if hotProjects.contains(item.0) { hotProjects.remove(item.0) }
                            else { hotProjects.insert(item.0) }
                        } label: {
                            HStack {
                                Text(item.0).foregroundStyle(.primary)
                                Text("\(item.1) 场").font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                if hotProjects.contains(item.0) {
                                    Image(systemName: "checkmark").foregroundStyle(.red) }
                            }
                        }
                    }
                    // 已选中但当前数据里没出现的项目也要能取消
                    ForEach(hotProjects.filter { p in
                        !HotSport.counts(days).contains { $0.0 == p } }.sorted(), id: \.self) { p in
                        Button { hotProjects.remove(p) } label: {
                            HStack { Text(p).foregroundStyle(.primary); Spacer()
                                Image(systemName: "checkmark").foregroundStyle(.red) }
                        }
                    }
                }
                Section("球队（空选=全部）") {
                    ForEach(allTeams, id: \.self) { t in
                        Button {
                            if teamFilter.contains(t) { teamFilter.remove(t) }
                            else { teamFilter.insert(t) }
                        } label: {
                            HStack { Text(t).foregroundStyle(.primary); Spacer()
                                if teamFilter.contains(t) {
                                    Image(systemName: "checkmark").foregroundStyle(.red) } }
                        }
                    }
                }
            }.navigationTitle("筛选")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("清除") { hotProjects = []; teamFilter = [] } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { showTeamFilter = false } }
            }
        }
    }
    func matchRow(_ m: MatchItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(m.intro.isEmpty ? m.name : m.intro).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Text(m.statusDesc).font(.caption)
                    .foregroundStyle(m.statusDesc.contains("进行") ? .red : .secondary)
            }
            if let h = m.home, let a = m.away {
                HStack {
                    teamCell(h); Spacer()
                    Text("\(h.score) : \(a.score)").font(.headline.monospacedDigit())
                    Spacer(); teamCell(a)
                }
            } else {
                Text(m.name.isEmpty ? m.intro : m.name).font(.body).lineLimit(2)
            }
            HStack(spacing: 12) {
                if !m.timeText.isEmpty { Text(m.timeText) }
                if !m.scoreCount.isEmpty { Text(m.scoreCount) }
            }.font(.caption2).foregroundStyle(.secondary)
            MatchTopPlayerPreview(match: m)
        }.padding(.vertical, 2)
    }
    func teamCell(_ t: MatchTeam) -> some View {
        HStack(spacing: 6) {
            if let u = URL(string: t.logo), !t.logo.isEmpty {
                RetryAsyncImage(url: u).frame(width: 26, height: 26).clipped()
            }
            Text(t.name).lineLimit(1)
        }.frame(maxWidth: 130, alignment: .leading)
    }
    // 频道赛程内存缓存（对照安卓 HupuCache.kt:14 节流去重）：60 秒内切回不重拉
    static var scheduleCache: [String: (Date, [MatchDay])] = [:]
    func load(_ v: Int) async {
        guard games.indices.contains(v) else { return }
        // 切频道读该频道自己的球队筛选（按频道分别持久化，互不影响）；
        // 先切 filterChannel 再赋值，避免 onChange 把新频道的筛选写进旧频道键
        if filterChannel != games[v].0 {
            filterChannel = games[v].0
            teamFilter = ScoreFilterStore.teamFilter(games[v].0)
            days = []  // 切频道先清旧赛程，避免上一频道数据串台显示
        }
        if games[v].0 == "common" { return }
        let gid = games[v].0
        if let c = Self.scheduleCache[gid], Date().timeIntervalSince(c.0) < 60, !c.1.isEmpty {
            days = c.1; return
        }
        loading = true; defer { loading = false }
        if gid.hasPrefix("league-") {
            // 联赛评分频道：国际足球聚合赛程按联赛名过滤，空则空态不冒充
            let name = games[v].1
            if let h = await fetchRaw("https://m.hupu.com/soccer/schedule",
                                       referer: "https://m.hupu.com/", mobile: true) {
                days = MatchParser.soccerSchedule(h).compactMap { d -> MatchDay? in
                    let ms = d.matches.filter { $0.intro.contains(name) || $0.name.contains(name) }
                    return ms.isEmpty ? nil : MatchDay(id: d.id, label: d.label, matches: ms)
                }
            }
        } else if gid == "soccer" {
            if let h = await fetchRaw("https://m.hupu.com/soccer/schedule",
                                       referer: "https://m.hupu.com/", mobile: true) {
                days = MatchParser.soccerSchedule(h)
            }
        } else if let j = await fetchRaw(
            "https://match-api.hupu.com/1/8.2.10/matchallapi/bff/standard/getScheduleListByTagForH5?businessType=common&datasource=navigation&businessId=\(gid)",
            referer: "https://bbs.hupu.com/") {
            days = MatchParser.schedule(j)
        }
        if !days.isEmpty { Self.scheduleCache[gid] = (Date(), days) }
    }
}

struct MatchDetailPage: View {
    let match: MatchItem
    @EnvironmentObject var store: Store
    @State var title = ""; @State var total: Int64 = 0
    @State var rounds: [ScoreRound] = []; @State var flat = false
    @State var roundSel = 0; @State var loading = true; @State var failed = false
    @State var preMatch = false  // 未开赛赛前态（换不到评分钥匙，非加载失败）
    @State var groups: [ScoreGroup] = []
    @State var groupMembers: [Int64: Set<String>] = [:]
    @State var groupSel = "all"
    var roundPlayers: [ScorePlayer] { rounds[safe: roundSel]?.players ?? [] }
    /// 分组条（对照安卓 buildTreeGroupTabs）：服务端分组优先（成员与本局有交集、
    /// 按名去重），无服务端分组时用赛程卡两队 teamId 本地过滤 + 趣评（中立角色）。
    var groupTabs: [(String, String)] {
        let ids = Set(roundPlayers.map(\.id))
        var seen = Set<String>()
        let server = groups.filter { g in
            guard let mem = groupMembers[g.id], !mem.isEmpty,
                  mem.contains(where: { ids.contains($0) }),
                  !seen.contains(g.name) else { return false }
            seen.insert(g.name); return true
        }
        if !server.isEmpty {
            return [("all", "全部")] + server.map { ("g-\($0.id)", $0.name) }
        }
        let teams = [match.home, match.away].compactMap { $0 }
            .filter { t in !t.id.isEmpty && roundPlayers.contains { $0.teamId == t.id } }
        let hasNeutral = roundPlayers.contains { $0.teamId.isEmpty }
        guard !teams.isEmpty && (teams.count >= 2 || hasNeutral) else { return [] }
        return [("all", "全部")] + teams.map { ($0.id, $0.name) }
            + (hasNeutral ? [("fun", "趣评")] : [])
    }
    var effectiveGroup: String {
        groupTabs.contains { $0.0 == groupSel } ? groupSel : "all"
    }
    var players: [ScorePlayer] {
        let base: [ScorePlayer]
        switch effectiveGroup {
        case "all": base = roundPlayers
        case "fun": base = roundPlayers.filter { $0.teamId.isEmpty }
        default:
            if effectiveGroup.hasPrefix("g-"),
               let gid = Int64(effectiveGroup.dropFirst(2)),
               let mem = groupMembers[gid], !mem.isEmpty {
                base = roundPlayers.filter { mem.contains($0.id) }
            } else {
                base = roundPlayers.filter { $0.teamId == effectiveGroup }
            }
        }
        return base.sorted { (Double($0.scoreAvg) ?? 0) > (Double($1.scoreAvg) ?? 0) }
    }
    var isNotStarted: Bool {
        match.statusDesc.contains("未开始") || match.statusDesc.contains("取消")
            || match.statusDesc.contains("延期")
    }
    var body: some View {
        List {
            Section { scoreboard }
            if preMatch {
                Section("赛前详情") {
                    Label(isNotStarted ? "比赛尚未开始，评分将在开赛后开放"
                                       : "评分暂未开放",
                          systemImage: "clock")
                    if !match.timeText.isEmpty {
                        LabeledContent("开赛时间", value: match.timeText) }
                    Button("刷新（开赛后点此进评分）") { Task { await load() } }
                }
            }
            if !flat && rounds.count > 1 {
                Section { ChipRow(titles: rounds.map { $0.name.isEmpty ? "对局" : $0.name },
                                  selection: $roundSel) }
            }
            if groupTabs.count > 1 {
                Section {
                    ChipRow(titles: groupTabs.map(\.1),
                            selection: Binding(
                                get: { groupTabs.firstIndex { $0.0 == effectiveGroup } ?? 0 },
                                set: { groupSel = groupTabs[$0].0 }))
                }
            }
            // 重大事件：球员 intro 含进球/黄牌/红牌/助攻（虎扑客户端口径）
            let events = roundPlayers.filter { p in
                ["进球","黄牌","红牌","助攻","点球","乌龙"].contains { k in p.intro.contains(k) } }
            if !events.isEmpty {
                Section("重大事件") {
                    ForEach(events) { p in
                        HStack {
                            Text(p.name)
                            Spacer()
                            Text(p.intro).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if match.bizType == "football_match" {
                Section("比赛技术统计") {
                    // 单场控球/射门等技术统计虎扑与懂球帝均无公开接口（安卓原版亦无），
                    // 以懂球帝本联赛榜单（射手/助攻/射门/控球等）+ 本场球员评分替代，不编造。
                    // 入口按比赛介绍识别当前联赛，不再跳默认英超；识别不出才进全部赛事页选。
                    if let cid = DqData.compId(forMatchText: match.intro + " " + match.name + " " + title),
                       let cname = DqData.competitions.first(where: { $0.0 == cid })?.1 {
                        NavigationLink {
                            FootballDataPage(initialCompId: cid, embedded: true)
                        } label: {
                            Label("\(cname)数据（积分榜/射手榜/球队榜）", systemImage: "soccerball") }
                    } else {
                        NavigationLink { FootballDataPage() } label: {
                            Label("足球数据（选择赛事看积分榜/射手榜/球队榜）",
                                  systemImage: "soccerball") }
                    }
                    if !roundPlayers.isEmpty {
                        let top = roundPlayers.sorted {
                            (Double($0.scoreAvg) ?? 0) > (Double($1.scoreAvg) ?? 0)
                        }.prefix(3).map { "\($0.name) \($0.scoreAvg)" }.joined(separator: " · ")
                        LabeledContent("本场评分前三", value: top)
                    }
                }
            }
            if !preMatch {
                Section(flat ? "球员评分" : "本局球员评分") {
                    ForEach(players) { p in
                        NavigationLink { PlayerDetailPage(player: p) } label: { playerRow(p) }
                    }
                    if loading { HStack { Spacer(); ProgressView(); Spacer() } }
                    else if failed { Button("评分树加载失败，点击重试") { Task { await load() } } }
                    else if players.isEmpty {
                        Text(roundPlayers.isEmpty ? "暂无球员评分" : "该分组暂无评分")
                            .foregroundStyle(.secondary) }
                }
            }
        }.navigationTitle("比赛详情").navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .toolbar { if match.bizType == "basketball_match" {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink { NbaStatsPage() } label: { Label("数据统计", systemImage: "chart.bar") }
            } } }
        .task { await load() }
    }
    /// 记分板（对照安卓 ScoreboardBanner）：状态胶囊 + 两队队标/队名 + 比分或 VS + 时间，
    /// 胜方队名加粗。数据全来自赛程卡，不需新接口。
    var scoreboard: some View {
        VStack(spacing: 10) {
            Text(title.isEmpty ? (match.intro.isEmpty ? match.name : match.intro) : title)
                .font(.headline).multilineTextAlignment(.center)
            HStack(spacing: 6) {
                Circle().fill(match.statusDesc.contains("进行") ? Color.red : Color.secondary)
                    .frame(width: 7, height: 7)
                Text(match.statusDesc.isEmpty ? "—" : match.statusDesc)
                    .font(.caption).foregroundStyle(.secondary)
                if total > 0 {
                    Text("· \(total) 人评分").font(.caption).foregroundStyle(.secondary) }
            }
            // 比赛表述：赛事/轮次（intro），标题已含则不重复
            if !match.intro.isEmpty, !title.contains(match.intro) {
                Text(match.intro).font(.subheadline).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            if let h = match.home, let a = match.away {
                let hs = Int(h.score), aws = Int(a.score)
                HStack(alignment: .top) {
                    teamSide(h, won: hs != nil && aws != nil && hs! > aws!)
                    VStack(spacing: 2) {
                        if let hs, let aws {
                            Text("\(hs) - \(aws)").font(.title.bold().monospacedDigit())
                        } else {
                            Text("VS").font(.title3.bold()).foregroundStyle(.secondary)
                        }
                        if !match.timeText.isEmpty {
                            Text(match.timeText).font(.caption2).foregroundStyle(.secondary) }
                    }.frame(width: 110)
                    teamSide(a, won: hs != nil && aws != nil && aws! > hs!)
                }
            } else if !match.timeText.isEmpty {
                Text(match.timeText).font(.caption).foregroundStyle(.secondary)
            }
        }.frame(maxWidth: .infinity).padding(.vertical, 4)
    }
    func teamSide(_ t: MatchTeam, won: Bool) -> some View {
        VStack(spacing: 6) {
            if let u = URL(string: t.logo), !t.logo.isEmpty {
                RetryAsyncImage(url: u).frame(width: 44, height: 44).clipped()
            } else {
                Image(systemName: "shield").font(.title).foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
            }
            Text(t.name).font(.subheadline).fontWeight(won ? .bold : .regular)
                .lineLimit(1).multilineTextAlignment(.center)
        }.frame(maxWidth: .infinity)
    }
    func playerRow(_ p: ScorePlayer) -> some View {
        HStack(spacing: 10) {
            if let u = URL(string: p.image), !p.image.isEmpty {
                RetryAsyncImage(url: u).frame(width: 44, height: 44)
                    .clipShape(Circle()).clipped()
            } else {
                Image(systemName: "person.crop.circle.fill").font(.largeTitle).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(p.name).bold().lineLimit(1)
                    if let u = URL(string: p.hero), !p.hero.isEmpty {
                        RetryAsyncImage(url: u).frame(width: 18, height: 18).clipped()
                    }
                }
                if !p.intro.isEmpty { Text(p.intro).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                if !p.hot.isEmpty { Text(p.hot).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(p.scoreAvg).font(.title3.bold()).foregroundStyle(.red)
                Text("\(p.count)人").font(.caption2).foregroundStyle(.secondary)
            }
        }.padding(.vertical, 2)
    }
    func treePage(bizType: String, bizNo: String, page: Int) async -> [String: Any]? {
        guard let j = await fetchRaw(
            "https://games.mobileapi.hupu.com/1/8.0.99/bplcommentapi/bpl/score_tree/getCurAndSubNodeByBizKey?outBizType=\(bizType)&outBizNo=\(bizNo)&relation=CHILD&page=\(page)&pageSize=50",
            referer: "https://bbs.hupu.com/") else { return nil }
        return J.parse(j)
    }
    func load() async {
        loading = true; failed = false; defer { loading = false }
        // 盖章式打开：页面先出（记分板/赛前信息），后台换钥匙再拉评分树
        var bizNo = match.bizNo
        if bizNo.isEmpty && match.bizType == "football_match" {
            if let r = await fetchRaw(
                "https://football-api.hupu.com/3/8.0.73/match/queryMatchDetailScoreUrl?matchId=\(match.id)",
                referer: "https://m.hupu.com/soccer/schedule"),
               let m = r.range(of: "outBizNo=") {
                bizNo = String(r[m.upperBound...].prefix { $0.isNumber })
            }
        }
        guard !match.bizType.isEmpty, !bizNo.isEmpty else {
            // 未开赛换不到钥匙是赛前态，不是失败；已开赛换不到才算失败可重试
            preMatch = isNotStarted || match.bizType.isEmpty
            failed = !preMatch
            return
        }
        preMatch = false
        // 评分树分页聚合（pageSize=50，totalCount 超额翻页，最多 10 页）
        var page = 1, merged: [String: Any]? = nil
        while page <= 10 {
            guard let root = await treePage(bizType: match.bizType, bizNo: bizNo, page: page)
            else { break }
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
        guard var merged else { failed = true; return }
        // 第二层 subNodes 补拉（对照安卓 fetchScoreTree）：对局 subNodeCount 大于
        // 实给 subNodes 时以该对局为 root 子请求 CHILD 补全（替补/教练/BP 聚合项）
        var data = J.dict(merged["data"]); var pr = J.dict(data["pageResult"])
        var items = J.arr(pr["data"]).map(J.dict)
        for i in items.indices {
            let node = J.dict(items[i]["node"])
            let subs = J.arr(items[i]["subNodes"])
            let subCount = J.long(items[i], "subNodeCount")
            guard subCount > Int64(subs.count),
                  !J.str(node, "bizType").isEmpty, !J.str(node, "bizId").isEmpty,
                  let full = await treePage(bizType: J.str(node, "bizType"),
                                            bizNo: J.str(node, "bizId"), page: 1)
            else { continue }
            let fullItems = J.arr(J.dict(J.dict(full["data"])["pageResult"])["data"])
            if fullItems.count > subs.count { items[i]["subNodes"] = fullItems }
        }
        pr["data"] = items; data["pageResult"] = pr; merged["data"] = data
        guard let jsonData = try? JSONSerialization.data(withJSONObject: merged),
              let tree = MatchParser.scoreTree(String(data: jsonData, encoding: .utf8) ?? "")
        else { failed = true; return }
        title = tree.name; total = tree.count; rounds = tree.rounds; flat = tree.flat
        roundSel = 0; groupSel = "all"
        await loadGroups(bizNo: bizNo)
    }
    /// 服务端分组 + 成员（getSubGroups/groupAndSubNodes，对照安卓 ScorePage 预取）
    func loadGroups(bizNo: String) async {
        guard let j = await fetchRaw(
            "https://games.mobileapi.hupu.com/1/8.0.99/bplcommentapi/bpl/score_tree/getSubGroups?outBizType=\(match.bizType)&outBizNo=\(bizNo)",
            referer: "https://m.hupu.com/score/detail.html") else { return }
        let gs = MatchParser.subGroups(j)
        groups = gs
        var members: [Int64: Set<String>] = [:]
        for g in gs {
            if let gj = await fetchRaw(
                "https://games.mobileapi.hupu.com/1/8.0.99/bplcommentapi/bff/bpl/score_tree/groupAndSubNodes?nodeId=\(g.rootNodeId)&queryType=default&page=1&pageSize=50",
                referer: "https://m.hupu.com/score/detail.html") {
                members[g.id] = MatchParser.groupMemberIds(gj)
            }
        }
        groupMembers = members
    }
}

/// 评论语音气泡：点按播放/暂停（AVPlayer 单实例，离开即停）
struct VoiceBubble: View {
    let url: String; var duration: Int = 0
    @State var player: AVPlayer? = nil
    @State var playing = false
    var body: some View {
        Button {
            if playing { player?.pause(); playing = false; return }
            if player == nil, let u = URL(string: url) {
                try? AVAudioSession.sharedInstance().setCategory(.playback)
                try? AVAudioSession.sharedInstance().setActive(true)
                player = AVPlayer(url: u)
                NotificationCenter.default.addObserver(
                    forName: AVPlayerItem.didPlayToEndTimeNotification,
                    object: player?.currentItem, queue: .main) { _ in
                    Task { @MainActor in playing = false }
                }
            }
            player?.play(); playing = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: playing ? "pause.circle.fill" : "play.circle.fill")
                Image(systemName: "waveform")
                if duration > 0 { Text("\(duration)\"").font(.caption) }
            }.padding(.horizontal, 10).padding(.vertical, 6)
            .background(Color.gray.opacity(0.12), in: Capsule())
        }.buttonStyle(.plain)
        .onDisappear { player?.pause(); playing = false }
    }
}

struct PlayerDetailPage: View {
    let player: ScorePlayer
    @EnvironmentObject var store: Store
    @State var name = ""; @State var image = ""; @State var avg = ""; @State var count: Int64 = 0
    @State var intro = ""; @State var dist: [(String, Int64)] = []; @State var hottest: [String] = []
    @State var comments: [ScoreComment] = []; @State var cursor: Int64 = 0
    @State var hasMore = false; @State var commentTotal: Int64 = 0
    @State var seg = Prefs7.scoreSort == "brightest" ? 1 : 0  // 0最新/最早 1最亮
    @State var loading = true; @State var loadingMore = false
    @State var expanded: Set<String> = []; @State var subCache: [String: [ScoreComment]] = [:]
    @State var subCursor: [String: Int64] = [:]; @State var subHasMore: [String: Bool] = [:]
    @State var subLoadingMore: Set<String> = []
    // 点亮：本地乐观覆盖优先，否则读服务端 hasLight（对照安卓 lightState ?: c.hasLight）
    @State var litOverride: [String: Bool] = [:]
    @State var myScore = 0; @State var voteEpoch = 0; @State var commentTick = 0
    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    if let u = URL(string: image.isEmpty ? player.image : image),
                       !(image.isEmpty ? player.image : image).isEmpty {
                        RetryAsyncImage(url: u).frame(width: 72, height: 72)
                            .clipShape(Circle()).clipped()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(name.isEmpty ? player.name : name).font(.title3.bold())
                        HStack(spacing: 8) {
                            Text(avg.isEmpty ? player.scoreAvg : avg)
                                .font(.title.bold()).foregroundStyle(.red)
                            Text("\(count > 0 ? count : player.count) 人评分")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if !intro.isEmpty { Text(intro).font(.caption).foregroundStyle(.secondary) }
                    }
                }
                if !dist.isEmpty {
                    let maxV = max(dist.map(\.1).max() ?? 1, 1)
                    ForEach(dist, id: \.0) { d in
                        HStack(spacing: 8) {
                            Text("\(d.0)分").font(.caption).frame(width: 36, alignment: .trailing)
                            GeometryReader { g in
                                Capsule().fill(Color.red.opacity(0.7))
                                    .frame(width: max(4, g.size.width * CGFloat(d.1) / CGFloat(maxV)))
                            }.frame(height: 10)
                            Text("\(d.1)").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section {
                // 我的评分以服务端 userScore 为准回显（loadSelf 写入本地记录后
                // 用 voteEpoch 重建打分控件，使其读到最新值）
                ScoreVoteView(bizType: player.bizType, bizNo: player.id) { commentTick += 1 }.id(voteEpoch)
            }
            if !hottest.isEmpty {
                Section("热评") { ForEach(hottest, id: \.self) { EmojiText(text: $0) } }
            }
            PlayerCommentSection(player: player).id(commentTick)
        }.navigationTitle("球员详情").navigationBarTitleDisplayMode(.inline)
        .task { await loadSelf() }
    }
    func commentRow(_ c: ScoreComment, depth: Int) -> AnyView {
        AnyView(VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if let u = URL(string: c.head), !c.head.isEmpty {
                    RetryAsyncImage(url: u).frame(width: 28, height: 28).clipShape(Circle()).clipped()
                }
                Text(c.user).bold().font(.subheadline)
                if c.score > 0 { Text("\(c.score)分").font(.caption).foregroundStyle(.red) }
                Spacer()
                Button { Task { await toggleLight(c) } } label: {
                    let lit = litOverride[c.id] ?? c.hasLight
                    // lightCount 已含服务端点亮，增减按与 hasLight 的差值算
                    let delta = (lit ? 1 : 0) - (c.hasLight ? 1 : 0)
                    Label("\(c.lights + Int64(delta))",
                          systemImage: lit ? "hand.thumbsup.fill" : "hand.thumbsup")
                        .font(.caption)
                        .foregroundStyle(lit ? .red : .secondary)
                }.buttonStyle(.plain)
            }
            if !c.content.isEmpty { EmojiText(text: Parser.strip(c.content)) }
            if !c.audioUrl.isEmpty { VoiceBubble(url: c.audioUrl, duration: c.audioDuration) }
            ForEach(c.images, id: \.self) { img in
                if let u = URL(string: img) {
                    RetryAsyncImage(url: u).frame(height: 160).clipShape(RoundedRectangle(cornerRadius: 8)).clipped()
                }
            }
            HStack(spacing: 14) {
                if !c.date.isEmpty { Text(c.date).font(.caption2).foregroundStyle(.secondary) }
                if !c.ipLocation.isEmpty {
                    Text(c.ipLocation).font(.caption2).foregroundStyle(.secondary) }
                if depth == 0 && c.subCount > 0 {
                    Button(expanded.contains(c.id) ? "收起回复" : "\(c.subCount) 条回复") {
                        Task { await toggleSubs(c) } }.font(.caption)
                }
            }
            if depth == 0 && expanded.contains(c.id) {
                ForEach(subCache[c.id] ?? c.subs) { s in
                    commentRow(s, depth: 1).padding(.leading, 18)
                        .overlay(alignment: .leading) {
                            Rectangle().fill(Color.gray.opacity(0.25)).frame(width: 2) }
                }
                if subHasMore[c.id] == true {
                    Button(subLoadingMore.contains(c.id) ? "加载中…" : "加载更多回复") {
                        Task { await loadMoreSubs(c) }
                    }.font(.caption).disabled(subLoadingMore.contains(c.id))
                        .padding(.leading, 18)
                }
            } else if depth == 0 && !c.subs.isEmpty {
                ForEach(c.subs.prefix(2)) { s in
                    HStack(alignment: .top, spacing: 4) {
                        Text("\(s.user)：").bold().font(.caption)
                        EmojiText(text: Parser.strip(s.content)).font(.caption)
                    }.padding(.leading, 18)
                }
            }
        }.padding(.vertical, 2))
    }
    func toggleLight(_ c: ScoreComment) async {
        guard store.loggedIn else { ToastCenter.shared.show("请先在「我的」页登录"); return }
        guard !c.subjectId.isEmpty else { ToastCenter.shared.show("该评论无点亮标识"); return }
        let cur = litOverride[c.id] ?? c.hasLight
        let on = !cur
        litOverride[c.id] = on  // 乐观更新，失败回滚
        if let e = await GamesWrite.commentLight(subjectId: c.subjectId, commentId: c.id,
                                                 on: on, cookie: store.cookie) {
            litOverride[c.id] = cur
            ToastCenter.shared.show(e)
        }
    }
    func toggleSubs(_ c: ScoreComment) async {
        if expanded.contains(c.id) { expanded.remove(c.id); return }
        expanded.insert(c.id)
        if subCache[c.id] != nil { return }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        if let j = await fetchRaw(
            "https://games.mobileapi.hupu.com/1/8.0.99/bplcommentapi/bpl/comment/list/primarySingleRow/subCommentList?publishTime=\(now)&outBizType=\(player.bizType)&outBizNo=\(player.id)&queryType=latest&parentCommentId=\(c.id)&pageSize=20&clientCode=&cid=",
            referer: "https://m.hupu.com/", cookie: store.cookie) {
            let r = MatchParser.comments(j)
            subCache[c.id] = r.list.isEmpty ? c.subs : r.list
            subCursor[c.id] = r.cursor; subHasMore[c.id] = r.hasMore
        } else { subCache[c.id] = c.subs }
    }
    /// 楼中楼翻页（primarySingleRow/getMore，publishTime=上一页 cursor，对照安卓 fetchSubCommentsMore）
    func loadMoreSubs(_ c: ScoreComment) async {
        guard let cur = subCursor[c.id], cur > 0 else { subHasMore[c.id] = false; return }
        subLoadingMore.insert(c.id); defer { subLoadingMore.remove(c.id) }
        guard let j = await fetchRaw(
            "https://games.mobileapi.hupu.com/1/8.0.99/bplcommentapi/bpl/comment/list/primarySingleRow/getMore?publishTime=\(cur)&outBizType=\(player.bizType)&outBizNo=\(player.id)&queryType=latest&parentCommentId=\(c.id)&pageSize=20&clientCode=&cid=",
            referer: "https://m.hupu.com/", cookie: store.cookie) else { return }
        let r = MatchParser.comments(j)
        let seen = Set((subCache[c.id] ?? []).map(\.id))
        subCache[c.id] = (subCache[c.id] ?? []) + r.list.filter { !seen.contains($0.id) }
        subCursor[c.id] = r.cursor; subHasMore[c.id] = r.hasMore
    }
    func loadSelf() async {
        guard let j = await fetchRaw(
            "https://games.mobileapi.hupu.com/1/8.0.99/bplcommentapi/bpl/score_tree/getSelfByBizKey?outBizType=\(player.bizType)&outBizNo=\(player.id)",
            referer: "https://m.hupu.com/", cookie: store.cookie) else { return }
        let det = J.dict(J.dict(J.parse(j)["data"])["detail"])
        name = J.str(det, "name"); image = J.arr(det["image"]).first as? String ?? ""
        let a = J.dbl(det, "scoreAvg"); avg = a <= 0 ? "-" : String(format: "%.1f", a)
        count = J.long(det, "scorePersonCount")
        intro = J.arr(J.dict(det["infoJson"])["desc"]).first as? String ?? ""
        if intro.hasPrefix("[") || intro.hasPrefix("{") { intro = "" }
        let d = J.dict(det["scoreDistribution"])
        dist = d.keys.sorted { (Double($0) ?? 0) > (Double($1) ?? 0) }
            .map { ($0, J.long(d, $0)) }
        hottest = J.arr(det["hottestComments"]).compactMap { $0 as? String }.filter { !$0.isEmpty }
        // 我的评分读服务端 userScore（登录态 detail.userScore，0=未打分，对照安卓 1.64）；
        // 登录时以服务端为准覆盖本地记录，未登录不碰本地
        if store.loggedIn {
            myScore = J.int(det, "userScore")
            MyScoreStore.set(player.bizType + "/" + player.id, myScore)
            voteEpoch += 1
        }
    }
    func loadComments(reset: Bool) async {
        if reset { loading = true; cursor = 0 } else { loadingMore = true }
        defer { loading = false; loadingMore = false }
        let url: String
        if seg == 1 {
            url = "https://games.mobileapi.hupu.com/1/8.0.99/bplcommentapi/bpl/comment/list/primarySingleRow/hottest?outBizType=\(player.bizType)&outBizNo=\(player.id)&clientCode=&cid="
        } else {
            let pt = cursor > 0 ? cursor : Int64(Date().timeIntervalSince1970 * 1000)
            url = "https://games.mobileapi.hupu.com/1/8.0.99/bplcommentapi/bpl/comment/list/primarySingleRow?outBizType=\(player.bizType)&outBizNo=\(player.id)&order=desc&queryType=latest&publishTime=\(pt)&page=1&pageSize=20&clientCode=&cid="
        }
        guard let j = await fetchRaw(url, referer: "https://m.hupu.com/",
                                     cookie: store.cookie) else { return }
        let r = MatchParser.comments(j)
        if reset { comments = r.list } else {
            let seen = Set(comments.map(\.id)); comments += r.list.filter { !seen.contains($0.id) }
        }
        cursor = r.cursor; hasMore = r.hasMore; commentTotal = r.total
    }
}

// MARK: - 4. 表情包（官方 28 表情 + adoutu 搜索）
enum HupuEmoji {
    static let cdn = "https://w1.hoopchina.com.cn/editor/emoji/"
    /// 官方 28 表情（对照安卓 HupuEmoji.HUPU_EMOJI）
    static let all: [(name: String, file: String)] = [
        ("tui", "tui"), ("你再骂", "nizaima"), ("再见", "zaijian"), ("加油", "jiayou"),
        ("叹气", "tanqi"), ("吃瓜", "chigua"), ("大哭", "daku"), ("大笑", "daxiao"),
        ("奸笑", "jianxiao"), ("姚明笑", "yaomingxiao"), ("害羞", "haixiu"), ("强", "qiang"),
        ("得意", "deyi"), ("微笑", "weixiao"), ("惊讶", "jingya"), ("愣住", "lengzhu"),
        ("抓狂", "zhuakuang"), ("抠鼻", "koubi"), ("捂脸", "wulian"), ("擦汗", "cahan"),
        ("狗头", "goutou"), ("生气", "shengqi"), ("白眼", "baiyan"), ("破防", "pofang"),
        ("祈祷", "qidao"), ("裂开", "liekai"), ("问号脸", "wenhaolian"), ("鼓掌", "guzhang"),
    ]
    static func url(_ name: String) -> URL? {
        all.first { $0.name == name }.flatMap { URL(string: cdn + $0.file + ".png") }
    }
}

/// 文本中 [表情] token 内联渲染为官方表情图（流式换行）
struct EmojiText: View {
    let text: String
    var body: some View {
        let segs = segments
        if segs.allSatisfy({ $0.1 == nil }) { Text(text) }
        else {
            FlowLayout(spacing: 2) {
                ForEach(segs.indices, id: \.self) { i in
                    if let u = segs[i].1 {
                        RetryAsyncImage(url: u).frame(width: 22, height: 22).clipped()
                    } else { Text(segs[i].0) }
                }
            }
        }
    }
    var segments: [(String, URL?)] {
        var out: [(String, URL?)] = []
        var rest = Substring(text)
        while let open = rest.firstIndex(of: "["),
              let close = rest[open...].firstIndex(of: "]") {
            let name = String(rest[rest.index(after: open)..<close])
            guard name.count <= 8, let u = HupuEmoji.url(name) else {
                out.append((String(rest[...open]), nil)); rest = rest[rest.index(after: open)...]; continue
            }
            if open > rest.startIndex { out.append((String(rest[..<open]), nil)) }
            out.append(("[\(name)]", u)); rest = rest[rest.index(after: close)...]
        }
        if !rest.isEmpty { out.append((String(rest), nil)) }
        return out.isEmpty ? [(text, nil)] : out
    }
}
struct FlowLayout: Layout {
    var spacing: CGFloat = 4
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? 320
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > maxW && x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing; rowH = max(rowH, s.height)
        }
        return CGSize(width: maxW, height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > bounds.maxX && x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing; rowH = max(rowH, s.height)
        }
    }
}

/// 带 Referer 的图片（adoutu 防盗链：无 Referer 403）
struct RefererImage: View {
    let url: URL; @State var img: UIImage?
    var body: some View {
        Group {
            if let img { Image(uiImage: img).resizable().scaledToFill() }
            else { Color.gray.opacity(0.15).overlay { ProgressView().controlSize(.small) } }
        }.task(id: url) {
            var req = URLRequest(url: url)
            req.setValue("https://www.adoutu.com/", forHTTPHeaderField: "Referer")
            req.setValue("Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Chrome/124.0 Mobile Safari/537.36",
                         forHTTPHeaderField: "User-Agent")
            if let (d, _) = try? await URLSession.shared.data(for: req) { img = UIImage(data: d) }
        }
    }
}

struct StickerItem: Identifiable { var id: String; var url: String; var title: String }
enum StickerStore {
    static var recent: [String] {
        get { UserDefaults.standard.stringArray(forKey: "stickerRecent") ?? [] }
        set { UserDefaults.standard.set(Array(newValue.prefix(40)), forKey: "stickerRecent") }
    }
    static func pushRecent(_ url: String) { recent = [url] + recent.filter { $0 != url } }
    /// adoutu 公开搜索页解析（对照 Adoutu.parseSearch；不碰其 /api/）
    static func parseSearch(_ html: String) -> [StickerItem] {
        if html.contains("没有找到与") { return [] }
        var out: [StickerItem] = []; var seen = Set<String>()
        let pat = try! NSRegularExpression(
            pattern: "<a\\b[^>]*href=\"/picture/(\\d+)\"[^>]*>(.*?)</a>",
            options: [.dotMatchesLineSeparators])
        let imgPat = try! NSRegularExpression(pattern: "src=\"(https://img\\.adoutu\\.com/[^\"]+)\"")
        let altPat = try! NSRegularExpression(pattern: "alt=\"([^\"]*)\"")
        let ns = html as NSString
        for m in pat.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let id = ns.substring(with: m.range(at: 1)); let inner = ns.substring(with: m.range(at: 2))
            let ins = inner as NSString
            guard let im = imgPat.firstMatch(in: inner, range: NSRange(location: 0, length: ins.length))
            else { continue }
            let url = ins.substring(with: im.range(at: 1))
                .replacingOccurrences(of: "&amp;", with: "&")
            guard url.hasPrefix("https://img.adoutu.com/picture/"), !seen.contains(id),
                  !out.contains(where: { $0.url == url }) else { continue }
            seen.insert(id)
            let title = altPat.firstMatch(in: inner, range: NSRange(location: 0, length: ins.length))
                .map { ins.substring(with: $0.range(at: 1)) } ?? ""
            out.append(.init(id: id, url: url, title: title))
        }
        return out
    }
}

struct StickerSheet: View {
    @Binding var text: String
    @Environment(\.dismiss) var dismiss
    @State var tab = 0  // 0官方 1搜索 2最近
    @State var keyword = ""; @State var results: [StickerItem] = []
    @State var page = 1; @State var searching = false; @State var searched = false
    @State var recent: [String] = StickerStore.recent
    let cols = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $tab) {
                    Text("官方表情").tag(0); Text("表情包搜索").tag(1); Text("最近使用").tag(2)
                }.pickerStyle(.segmented).padding()
                ScrollView {
                    if tab == 0 { officialGrid }
                    else if tab == 1 { searchPane }
                    else { recentGrid }
                }
            }
            .navigationTitle("表情").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("完成") { dismiss() } }
        }.presentationDetents([.medium, .large])
    }
    var officialGrid: some View {
        LazyVGrid(columns: cols, spacing: 14) {
            ForEach(HupuEmoji.all, id: \.name) { e in
                Button { text += "[\(e.name)]"; dismiss() } label: {
                    VStack(spacing: 4) {
                        if let u = HupuEmoji.url(e.name) {
                            RetryAsyncImage(url: u).frame(width: 48, height: 48).clipped()
                        }
                        Text(e.name).font(.caption2).foregroundStyle(.secondary)
                    }
                }.buttonStyle(.plain)
            }
        }.padding()
    }
    var searchPane: some View {
        VStack(spacing: 12) {
            HStack {
                TextField("搜表情包，如：狗头", text: $keyword).textFieldStyle(.roundedBorder)
                    .onSubmit { Task { await search(reset: true) } }
                Button(searching ? "搜索中…" : "搜索") { Task { await search(reset: true) } }
                    .disabled(searching || keyword.trimmingCharacters(in: .whitespaces).isEmpty)
            }.padding(.horizontal)
            if searched && results.isEmpty && !searching {
                ContentUnavailableView("没有找到相关表情包", systemImage: "magnifyingglass")
            }
            LazyVGrid(columns: cols, spacing: 10) {
                ForEach(results) { s in stickerCell(s.url) }
            }.padding(.horizontal)
            if results.count >= 40 {
                Button("加载下一页") { Task { await search(reset: false) } }.disabled(searching)
            }
            Text("表情包来自 adoutu 公开搜索页，点击插入图片").font(.caption2).foregroundStyle(.secondary)
        }.padding(.vertical)
    }
    var recentGrid: some View {
        Group {
            if recent.isEmpty {
                ContentUnavailableView("暂无最近使用", systemImage: "clock").padding(.top, 40)
            } else {
                LazyVGrid(columns: cols, spacing: 10) {
                    ForEach(recent, id: \.self) { u in stickerCell(u) }
                }.padding()
                Button("清空最近使用", role: .destructive) {
                    recent = []; StickerStore.recent = [] }
            }
        }
    }
    func stickerCell(_ urlStr: String) -> some View {
        Button {
            text += "<img src=\"\(urlStr)\">"
            StickerStore.pushRecent(urlStr); recent = StickerStore.recent; dismiss()
        } label: {
            if let u = URL(string: urlStr) {
                RefererImage(url: u).frame(width: 72, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 8)).clipped()
            }
        }.buttonStyle(.plain)
    }
    func search(reset: Bool) async {
        let kw = keyword.trimmingCharacters(in: .whitespaces); guard !kw.isEmpty else { return }
        searching = true; defer { searching = false }
        page = reset ? 1 : page + 1
        let enc = kw.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? kw
        let url = "https://www.adoutu.com/search?type=1&keyword=\(enc)&page=\(page)"
        guard let html = await fetchRaw(url, referer: "https://www.adoutu.com/", mobile: true)
        else { ToastCenter.shared.show("表情搜索失败"); return }
        let found = StickerStore.parseSearch(html)
        if reset { results = found } else {
            let seen = Set(results.map(\.id)); results += found.filter { !seen.contains($0.id) }
        }
        searched = true
    }
}

/// 评论表情栏：官方表情横滑 + 表情包入口（替代 P3 文字表情降级版）
/// 发评论栏：限宽防表情横滑撑出屏幕、发送按钮固定不被挤、圆角玻璃面。
/// 配合详情页 .toolbar(.hidden, for:.tabBar) 不再与底栏重叠。
struct CommentBar: View {
    @Binding var text: String
    let placeholder: String
    let enabled: Bool
    let onSend: () -> Void
    var body: some View {
        VStack(spacing: 6) {
            EmojiBar(text: $text).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                TextField(placeholder, text: $text).textFieldStyle(.roundedBorder)
                    .layoutPriority(1)
                Button("发送") { onSend() }
                    .disabled(!enabled || text.isEmpty)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.25), lineWidth: 0.5))
        .padding(.horizontal, 8).padding(.bottom, 4)
        .frame(maxWidth: .infinity)
    }
}

struct EmojiBar: View {
    @Binding var text: String
    @State var showSheet = false
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button { showSheet = true } label: {
                        Label("表情包", systemImage: "face.smiling").font(.caption)
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .background(Color.red.opacity(0.12), in: Capsule())
                    }
                    ForEach(HupuEmoji.all.prefix(14), id: \.name) { e in
                        Button { text += "[\(e.name)]" } label: {
                            if let u = HupuEmoji.url(e.name) {
                                RetryAsyncImage(url: u).frame(width: 30, height: 30).clipped()
                            }
                        }.buttonStyle(.plain)
                    }
                }.padding(.horizontal, 8)
            }
            if text.contains("[") { EmojiText(text: text).font(.caption).padding(.horizontal, 8) }
        }.frame(maxWidth: .infinity, alignment: .leading)
        .sheet(isPresented: $showSheet) { StickerSheet(text: $text) }
    }
}
