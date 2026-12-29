import SwiftUI

// P5 挂账：评分打分/取消、评分评论点亮/取消（对照安卓 HupuAccount games 写端点）、
// 发帖专区全量选择（256 专区，复用 ZoneStore 缓存/全量抓取）。
// 写端点要点（安卓实测注释）：score/save 走 /1/8.2.99（写死 8.0.99 被判版本过旧），
// comment light/cancelLight 走 /9/8.0.99，subjectId 必须用评论 commentKey.subjectId；
// 成功 code==1/200，401/LOGIN=未登录。评分评论发布被虎扑限官方客户端，不接（安卓同）。

enum GamesWrite {
    static func post(prefix: Int, version: String, path: String,
                     body: [String: Any], cookie: String) async -> [String: Any]? {
        guard let url = URL(string: "https://games.mobileapi.hupu.com/\(prefix)/\(version)/bplcommentapi\(path)"),
              let data = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        var req = URLRequest(url: url); req.timeoutInterval = 20; req.httpMethod = "POST"
        req.httpBody = data
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/124.0 Safari/537.36",
                     forHTTPHeaderField: "User-Agent")
        req.setValue(UUID().uuidString, forHTTPHeaderField: "reqId")
        req.setValue("https://m.hupu.com/score/detail.html", forHTTPHeaderField: "Referer")
        req.setValue("https://m.hupu.com", forHTTPHeaderField: "Origin")
        if !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        guard let (d, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true
        else { return nil }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }
    /// 返回 nil=成功，否则错误文案（对照安卓 gamesErrOf）
    static func err(_ o: [String: Any]?) -> String? {
        guard let o else { return "网络异常，请稍后再试" }
        let code = J.int(o, "code")
        if code == 1 || code == 200 { return nil }
        if J.str(o, "type") == "LOGIN" || code == 401 { return "请先在「我的」页登录" }
        let m = [J.str(o, "msg"), J.str(o, "message")].first { !$0.isEmpty }
        return m ?? "操作失败（code=\(code)）"
    }
    static func isVersionTooOld(_ o: [String: Any]?) -> Bool {
        guard let o else { return false }
        let t = J.str(o, "msg") + J.str(o, "message")
        return t.contains("版本过旧") || t.contains("升级到最新版本")
    }
    /// 版本过旧自愈（对照安卓 gamesWriteHealing/versionLadder，简化为内存阶梯不持久化）
    static func healing(prefix: Int, base: String, path: String,
                        body: [String: Any], cookie: String) async -> [String: Any]? {
        var o = await post(prefix: prefix, version: base, path: path, body: body, cookie: cookie)
        guard isVersionTooOld(o) else { return o }
        let p = base.split(separator: ".").map(String.init)
        guard p.count == 3, let major = Int(p[0]), let minor = Int(p[1]) else { return o }
        var ladder = (1...6).map { "\(major).\(minor + $0).\(p[2])" }
        ladder += ["\(major + 1).\(minor).\(p[2])", "\(major + 2).\(minor).\(p[2])"]
        for v in ladder {
            let r = await post(prefix: prefix, version: v, path: path, body: body, cookie: cookie)
            if r != nil && !isVersionTooOld(r) { return r }
            o = r
        }
        return o
    }
    static func scoreSave(bizType: String, bizNo: String, score: Int, cookie: String) async -> String? {
        err(await healing(prefix: 1, base: "8.2.99", path: "/bpl/score/save",
                          body: ["outBizKey": ["outBizType": bizType, "outBizNo": bizNo],
                                 "score": score, "source": ""], cookie: cookie))
    }
    static func scoreDelete(bizType: String, bizNo: String, cookie: String) async -> String? {
        err(await healing(prefix: 1, base: "8.0.99", path: "/bpl/user/record/comment/delete",
                          body: ["outBizType": bizType, "outBizNo": bizNo, "type": "score"],
                          cookie: cookie))
    }
    static func commentLight(subjectId: String, commentId: String, on: Bool,
                             cookie: String) async -> String? {
        err(await healing(prefix: 9, base: "8.0.99",
                          path: on ? "/bpl/comment/light" : "/bpl/comment/cancelLight",
                          body: ["commentKey": ["subjectId": subjectId, "commentId": commentId]],
                          cookie: cookie))
    }
}

/// 我的评分本地记录（服务端无匿名查询，本地为真源，登出不清——与安卓收藏态同口径简化）
enum MyScoreStore {
    static func get(_ key: String) -> Int {
        (UserDefaults.standard.dictionary(forKey: "myScores")?[key] as? NSNumber)?.intValue ?? 0
    }
    static func set(_ key: String, _ score: Int) {
        var d = UserDefaults.standard.dictionary(forKey: "myScores") ?? [:]
        if score > 0 { d[key] = score } else { d.removeValue(forKey: key) }
        UserDefaults.standard.set(d, forKey: "myScores")
    }
}

struct ScoreVoteView: View {
    let bizType: String; let bizNo: String
    @EnvironmentObject var store: Store
    @State var my = 0; @State var busy = false; @State var msg = ""
    var key: String { bizType + "/" + bizNo }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(my > 0 ? "我的评分 \(my) 分" : "为他打分").font(.subheadline.bold())
                Spacer()
                if my > 0 {
                    Button("取消评分", role: .destructive) { Task { await cancel() } }
                        .font(.caption).disabled(busy)
                }
            }
            HStack(spacing: 6) {
                ForEach(1...10, id: \.self) { s in
                    Button { Task { await vote(s) } } label: {
                        Text("\(s)").font(.subheadline.bold())
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(s == my ? Color.red : Color.gray.opacity(0.15),
                                        in: RoundedRectangle(cornerRadius: 8))
                            .foregroundStyle(s == my ? .white : .primary)
                    }.buttonStyle(.plain).disabled(busy)
                }
            }
            if !store.loggedIn {
                Text("登录后可打分").font(.caption).foregroundStyle(.secondary)
            } else if !msg.isEmpty {
                Text(msg).font(.caption).foregroundStyle(.secondary)
            }
        }.task { my = MyScoreStore.get(key) }
    }
    func vote(_ s: Int) async {
        guard store.loggedIn else { msg = "请先在「我的」页登录"; return }
        busy = true; defer { busy = false }
        if let e = await GamesWrite.scoreSave(bizType: bizType, bizNo: bizNo, score: s,
                                              cookie: store.cookie) {
            msg = e
        } else {
            my = s; MyScoreStore.set(key, s); msg = "已打 \(s) 分"
            ToastCenter.shared.show("已打 \(s) 分")
        }
    }
    func cancel() async {
        guard store.loggedIn else { msg = "请先在「我的」页登录"; return }
        busy = true; defer { busy = false }
        if let e = await GamesWrite.scoreDelete(bizType: bizType, bizNo: bizNo,
                                                cookie: store.cookie) {
            msg = e
        } else {
            my = 0; MyScoreStore.set(key, 0); msg = "已取消评分"
        }
    }
}

/// 发帖专区全量选择：收藏优先 + 13 大类分组 + 搜索（数据复用 ZoneStore）
struct ZonePickerPage: View {
    @Binding var zonePath: String
    @Binding var zoneName: String
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State var cats: [ZoneCategory] = ZoneStore.cached
    @State var query = ""; @State var loading = false
    var total: Int { cats.reduce(0) { $0 + $1.topics.count } }
    var body: some View {
        List {
            if !ZoneStore.favorites.isEmpty && query.isEmpty {
                Section("收藏专区") { ForEach(ZoneStore.favorites) { row($0) } }
            }
            ForEach(cats) { c in
                let shown = query.isEmpty ? c.topics
                    : c.topics.filter { $0.name.localizedCaseInsensitiveContains(query) }
                if !shown.isEmpty {
                    Section(c.name) { ForEach(shown) { row($0) } }
                }
            }
            if cats.isEmpty && !loading {
                Section("常用专区") {
                    ForEach(zones) { z in
                        Button { pick(path: z.path, name: z.name) } label: {
                            HStack { Text(z.name).foregroundStyle(.primary); Spacer()
                                if zonePath == z.path {
                                    Image(systemName: "checkmark").foregroundStyle(.red) } }
                        }
                    }
                }
            }
        }
        .navigationTitle("选择专区（共 \(total) 个）").navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "搜索专区")
        .overlay { if loading && cats.isEmpty { ProgressView() } }
        .task { await load() }
    }
    func row(_ t: TopicInfo) -> some View {
        Button { pick(path: t.zone.path, name: t.name) } label: {
            HStack(spacing: 10) {
                if let u = URL(string: t.logo), !t.logo.isEmpty {
                    RetryAsyncImage(url: u).frame(width: 28, height: 28)
                        .clipShape(RoundedRectangle(cornerRadius: 6)).clipped()
                }
                Text(t.name).foregroundStyle(.primary)
                Spacer()
                if zonePath == t.zone.path {
                    Image(systemName: "checkmark").foregroundStyle(.red)
                }
            }
        }
    }
    func pick(path: String, name: String) { zonePath = path; zoneName = name; dismiss() }
    func load() async {
        if !cats.isEmpty { return }
        loading = true; defer { loading = false }
        if let h = await store.fetch("https://bbs.hupu.com/all-gambia") {
            let c = ZoneStore.parseCategories(h)
            if !c.isEmpty { cats = c; ZoneStore.cached = c }
        }
    }
}
