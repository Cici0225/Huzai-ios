import SwiftUI
import UIKit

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
    var titles: [String] { ["收藏", "全部"] + cats.map(\.name) }
    var shown: [TopicInfo] {
        if !query.isEmpty {
            return cats.flatMap(\.topics).filter { $0.name.localizedCaseInsensitiveContains(query) }
        }
        if sel == 0 { return favs }
        if sel == 1 { return cats.flatMap(\.topics) }
        return cats[safe: sel - 2]?.topics ?? []
    }
    var body: some View {
        VStack(spacing: 0) {
            if !cats.isEmpty {
                Text("\(cats.count) 大类 · \(total) 专区").font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal)
                ChipRow(titles: titles, selection: $sel)
            }
            ScrollView {
                if shown.isEmpty && !loading {
                    ContentUnavailableView(query.isEmpty && sel == 0 ? "暂无收藏专区" : "暂无专区",
                        systemImage: "square.grid.2x2",
                        description: Text(sel == 0 && query.isEmpty ? "点专区右上角星标收藏" : "下拉刷新重试"))
                        .padding(.top, 60)
                }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())],
                          spacing: 12) {
                    ForEach(shown) { t in topicCell(t) }
                }.padding()
            }
            .refreshable { await load(force: true) }
            .overlay { if loading && cats.isEmpty { ProgressView() } }
        }
        .navigationTitle("专区")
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
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 6) { EmojiBar(text: $comment)
                HStack { TextField(store.loggedIn ? "回复该楼层…" : "登录后回复", text: $comment)
                            .textFieldStyle(.roundedBorder)
                    Button("发送") { Task { await send() } }
                        .disabled(!store.loggedIn || comment.isEmpty) } }
            .padding(8).huzaiGlass(interactive: false).padding(.horizontal, 8).padding(.bottom, 4)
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
}
struct ScoreRound: Identifiable { var id: String; var name: String; var players: [ScorePlayer] }
struct ScoreComment: Identifiable {
    var id: String; var user: String; var head: String; var userId: String; var content: String
    var score: Int; var lights: Int64; var date: String; var subCount: Int; var images: [String]
    var subs: [ScoreComment]; var subjectId: String = ""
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
                    bizType: started ? "football_match" : "", bizNo: "")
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
            hero: J.arr(info["auxiliaryPic"]).first as? String ?? "")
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
    static func comment(_ c: [String: Any]) -> ScoreComment {
        let subs = J.arr(c["subCommentList"]).map { comment(J.dict($0)) }
            .filter { !$0.content.isEmpty || !$0.images.isEmpty }
        let imgs = J.arr(c["commentContentImages"]).map { J.str(J.dict($0), "commentContent") }
            .filter { !$0.isEmpty }
        return .init(id: J.str(c, "commentId"),
            user: { let u = J.str(c, "commentUserName"); return u.isEmpty ? "虎扑JR" : u }(),
            head: J.str(c, "commentUserHeadImg"), userId: J.str(c, "commentUserId"),
            content: J.str(c, "commentContent"), score: J.int(c, "score"),
            lights: J.long(c, "lightCount"), date: J.str(c, "commentDate"),
            subCount: J.int(c, "subCommentCount") + J.int(c, "descendantCount"),
            images: imgs, subs: subs,
            subjectId: { let v = J.str(J.dict(c["commentKey"]), "subjectId")
                         return v.isEmpty ? J.str(c, "subjectId") : v }())
    }
    static func comments(_ json: String) -> (list: [ScoreComment], cursor: Int64, hasMore: Bool, total: Int64) {
        let root = J.parse(json)
        if let arr = root["data"] as? [Any] {  // hottest: data 直接是数组
            return (arr.map { comment(J.dict($0)) }.filter { !$0.content.isEmpty || !$0.images.isEmpty },
                    0, false, Int64(arr.count))
        }
        let data = J.dict(root["data"])
        let list = J.arr(data["comments"]).map { comment(J.dict($0)) }
            .filter { !$0.content.isEmpty || !$0.images.isEmpty }
        return (list, J.long(J.dict(data["cursor"]), "publishTime"),
                J.bool(data, "hasMore") && !list.isEmpty, J.long(data, "commentCount"))
    }
}

struct MatchCenterPage: View {
    @EnvironmentObject var store: Store
    @State var sel = 2  // 默认 NBA（与安卓热度序一致，首屏有数据）
    @State var days: [MatchDay] = []; @State var loading = false
    let games: [(String, String)] = [
        ("commonhotsports", "热门赛事"), ("lol", "英雄联盟"), ("nba", "NBA"), ("epl", "英超"),
        ("kog", "王者荣耀"), ("cba", "CBA"), ("soccer", "国际足球"), ("cs2", "CS2"),
        ("val", "无畏契约"), ("lpl", "LPL"), ("pubg", "绝地求生"), ("pubgmobile", "和平精英"),
        ("lck", "LCK"), ("worldcup", "世界杯"), ("tennis", "网球"), ("tabletennis", "乒乓球"),
        ("badminton", "羽毛球"), ("olympics", "奥运会"), ("wnba", "WNBA"), ("cuba", "CUBA"),
    ]
    var body: some View {
        VStack(spacing: 0) {
            ChipRow(titles: games.map(\.1), selection: $sel)
                .onChange(of: sel) { _, v in Task { await load(v) } }
            List {
                ForEach(days) { day in
                    Section(day.label) {
                        ForEach(day.matches) { m in
                            if m.bizType.isEmpty { matchRow(m) }
                            else { NavigationLink { MatchDetailPage(match: m) } label: { matchRow(m) } }
                        }
                    }
                }
                if loading { HStack { Spacer(); ProgressView(); Spacer() } }
            }.listStyle(.plain)
            .overlay { if !loading && days.isEmpty {
                ContentUnavailableView("暂无赛程", systemImage: "sportscourt",
                                       description: Text("下拉刷新或换个频道")) } }
            .refreshable { await load(sel) }
        }.navigationTitle("评分").task { await load(sel) }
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
    func load(_ v: Int) async {
        loading = true; defer { loading = false }
        let gid = games[v].0
        if gid == "soccer" {
            if let h = await fetchRaw("https://m.hupu.com/soccer/schedule",
                                       referer: "https://m.hupu.com/", mobile: true) {
                days = MatchParser.soccerSchedule(h)
            }
        } else if let j = await fetchRaw(
            "https://match-api.hupu.com/1/8.2.10/matchallapi/bff/standard/getScheduleListByTagForH5?businessType=common&datasource=navigation&businessId=\(gid)",
            referer: "https://bbs.hupu.com/") {
            days = MatchParser.schedule(j)
        }
    }
}

struct MatchDetailPage: View {
    let match: MatchItem
    @EnvironmentObject var store: Store
    @State var title = ""; @State var total: Int64 = 0
    @State var rounds: [ScoreRound] = []; @State var flat = false
    @State var roundSel = 0; @State var loading = true; @State var failed = false
    var players: [ScorePlayer] {
        (rounds[safe: roundSel]?.players ?? []).sorted {
            (Double($0.scoreAvg) ?? 0) > (Double($1.scoreAvg) ?? 0) }
    }
    var body: some View {
        List {
            Section {
                Text(title.isEmpty ? (match.intro.isEmpty ? match.name : match.intro) : title)
                    .font(.headline)
                if let h = match.home, let a = match.away {
                    Text("\(h.name) \(h.score) : \(a.score) \(a.name)").font(.subheadline)
                }
                HStack(spacing: 12) {
                    if !match.statusDesc.isEmpty { Text(match.statusDesc) }
                    if total > 0 { Text("\(total) 人评分") }
                    if !match.scoreCount.isEmpty { Text(match.scoreCount) }
                }.font(.caption).foregroundStyle(.secondary)
            }
            if !flat && rounds.count > 1 {
                Section { ChipRow(titles: rounds.map { $0.name.isEmpty ? "对局" : $0.name },
                                  selection: $roundSel) }
            }
            Section(flat ? "球员评分" : "本局球员评分") {
                ForEach(players) { p in
                    NavigationLink { PlayerDetailPage(player: p) } label: { playerRow(p) }
                }
                if loading { HStack { Spacer(); ProgressView(); Spacer() } }
                else if failed { Button("评分树加载失败，点击重试") { Task { await load() } } }
                else if players.isEmpty { Text("暂无球员评分").foregroundStyle(.secondary) }
            }
        }.navigationTitle("比赛详情").navigationBarTitleDisplayMode(.inline)
        .task { await load() }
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
    func load() async {
        loading = true; failed = false; defer { loading = false }
        var bizNo = match.bizNo
        if bizNo.isEmpty && match.bizType == "football_match" {
            if let r = await fetchRaw(
                "https://football-api.hupu.com/3/8.0.73/match/queryMatchDetailScoreUrl?matchId=\(match.id)",
                referer: "https://m.hupu.com/soccer/schedule"),
               let m = r.range(of: "outBizNo=") {
                bizNo = String(r[m.upperBound...].prefix { $0.isNumber })
            }
        }
        guard !bizNo.isEmpty else { failed = true; return }
        // 评分树分页聚合（pageSize=50，totalCount 超额翻页，最多 10 页）
        var page = 1, merged: [String: Any]? = nil
        while page <= 10 {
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
        guard let merged,
              let data = try? JSONSerialization.data(withJSONObject: merged),
              let tree = MatchParser.scoreTree(String(data: data, encoding: .utf8) ?? "")
        else { failed = true; return }
        title = tree.name; total = tree.count; rounds = tree.rounds; flat = tree.flat
        roundSel = 0
    }
}

struct PlayerDetailPage: View {
    let player: ScorePlayer
    @EnvironmentObject var store: Store
    @State var name = ""; @State var image = ""; @State var avg = ""; @State var count: Int64 = 0
    @State var intro = ""; @State var dist: [(String, Int64)] = []; @State var hottest: [String] = []
    @State var comments: [ScoreComment] = []; @State var cursor: Int64 = 0
    @State var hasMore = false; @State var commentTotal: Int64 = 0
    @State var seg = 0  // 0最新 1最热
    @State var loading = true; @State var loadingMore = false
    @State var expanded: Set<String> = []; @State var subCache: [String: [ScoreComment]] = [:]
    @State var litIds: Set<String> = []; @State var lightMsg = ""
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
            Section { ScoreVoteView(bizType: player.bizType, bizNo: player.id) }
            if !hottest.isEmpty {
                Section("热评") { ForEach(hottest, id: \.self) { EmojiText(text: $0) } }
            }
            Section {
                Picker("", selection: $seg) { Text("最新").tag(0); Text("最热").tag(1) }
                    .pickerStyle(.segmented)
                    .onChange(of: seg) { _, _ in Task { await loadComments(reset: true) } }
            }
            Section("评论（\(commentTotal)）") {
                ForEach(comments) { c in commentRow(c, depth: 0) }
                if loading { HStack { Spacer(); ProgressView(); Spacer() } }
                else if comments.isEmpty { Text("暂无评论").foregroundStyle(.secondary) }
                if hasMore && seg == 0 {
                    Button(loadingMore ? "加载中…" : "加载更多") {
                        Task { await loadComments(reset: false) } }.disabled(loadingMore)
                }
            }
        }.navigationTitle("球员详情").navigationBarTitleDisplayMode(.inline)
        .task { await loadSelf(); await loadComments(reset: true) }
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
                    Label("\(c.lights + (litIds.contains(c.id) ? 1 : 0))",
                          systemImage: litIds.contains(c.id) ? "hand.thumbsup.fill" : "hand.thumbsup")
                        .font(.caption)
                        .foregroundStyle(litIds.contains(c.id) ? .red : .secondary)
                }.buttonStyle(.plain)
            }
            if !c.content.isEmpty { EmojiText(text: Parser.strip(c.content)) }
            ForEach(c.images, id: \.self) { img in
                if let u = URL(string: img) {
                    RetryAsyncImage(url: u).frame(height: 160).clipShape(RoundedRectangle(cornerRadius: 8)).clipped()
                }
            }
            HStack(spacing: 14) {
                if !c.date.isEmpty { Text(c.date).font(.caption2).foregroundStyle(.secondary) }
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
        let on = !litIds.contains(c.id)
        if on { litIds.insert(c.id) } else { litIds.remove(c.id) }  // 乐观更新，失败回滚
        if let e = await GamesWrite.commentLight(subjectId: c.subjectId, commentId: c.id,
                                                 on: on, cookie: store.cookie) {
            if on { litIds.remove(c.id) } else { litIds.insert(c.id) }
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
            referer: "https://m.hupu.com/") {
            let r = MatchParser.comments(j)
            subCache[c.id] = r.list.isEmpty ? c.subs : r.list
        } else { subCache[c.id] = c.subs }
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
        guard let j = await fetchRaw(url, referer: "https://m.hupu.com/") else { return }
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
        }.sheet(isPresented: $showSheet) { StickerSheet(text: $text) }
    }
}
