import SwiftUI
import WebKit
import AVKit

// 虎仔 iOS — GPL-3.0, derivative of Kanezikiiu/Huzai (Android). Unofficial Hupu client.
@main struct HuzaiApp: App { var body: some Scene { WindowGroup { RootView() } } }

struct ThreadItem: Identifiable, Hashable {
    var id: String; var title: String; var author: String; var replies: Int; var lights: Int
    var image: String?; var zone: String; var time: String; var euid: String
}
struct ReplyItem: Identifiable { var id: String; var author: String; var content: String; var lights: Int; var floor: Int; var avatar: String?; var subCount: Int = 0 }
struct Zone: Identifiable, Hashable { var id: String; var name: String; var path: String }
struct MsgItem: Identifiable { var id: String; var title: String; var preview: String; var time: String }

let zones: [Zone] = [
 .init(id:"bxj",name:"步行街",path:"bxj"),.init(id:"nba",name:"NBA",path:"nba"),
 .init(id:"cba",name:"CBA",path:"cba"),.init(id:"soccer",name:"国际足球",path:"soccer"),
 .init(id:"china-soccer",name:"中国足球",path:"china-soccer"),.init(id:"lol",name:"英雄联盟",path:"lol"),
 .init(id:"dota2",name:"DOTA2",path:"dota2"),.init(id:"kpl",name:"王者荣耀",path:"kpl"),
 .init(id:"valorant",name:"无畏契约",path:"valorant"),.init(id:"csgo",name:"CS2",path:"csgo"),
 .init(id:"fitness",name:"健身",path:"fitness"),.init(id:"digital",name:"数码",path:"digital"),
 .init(id:"car",name:"汽车",path:"car"),.init(id:"movie",name:"影视",path:"movie"),
 .init(id:"game",name:"游戏",path:"game"),.init(id:"anime",name:"动漫",path:"anime"),
]

@MainActor final class Store: ObservableObject {
    @Published var threads: [ThreadItem] = []
    @Published var loading = false
    @Published var cookie: String = UserDefaults.standard.string(forKey:"cookie") ?? ""
    @Published var username: String = UserDefaults.standard.string(forKey:"username") ?? ""
    var loggedIn: Bool { !cookie.isEmpty }
    func saveCookie(_ c: String) { cookie = c; UserDefaults.standard.set(c, forKey:"cookie") }
    func logout() { saveCookie(""); username=""; UserDefaults.standard.removeObject(forKey:"username") }

    func fetch(_ urlStr: String, mobile: Bool = false, post: String? = nil) async -> String? {
        guard let url = URL(string: urlStr) else { return nil }
        var req = URLRequest(url: url); req.timeoutInterval = 20
        req.setValue(mobile ? "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148 Safari/604.1"
                            : "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/124.0 Safari/537.36", forHTTPHeaderField:"User-Agent")
        if !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField:"Cookie") }
        if let post { req.httpMethod="POST"; req.httpBody=post.data(using:.utf8); req.setValue("application/json", forHTTPHeaderField:"Content-Type") }
        guard let (data,_) = try? await URLSession.shared.data(for:req) else { return nil }
        return String(data:data, encoding:.utf8)
    }
    func loadFeed(path: String) async {
        loading = true; defer { loading = false }
        let url = path.isEmpty ? "https://bbs.hupu.com/" : "https://bbs.hupu.com/\(path)"
        if let html = await fetch(url) { let t = Parser.threads(html); if !t.isEmpty { threads = t } }
    }
}

enum Parser {
    static func nextData(_ html: String) -> Any? {
        guard let r = html.range(of:"__NEXT_DATA__"), let s = html.range(of:">", range:r.upperBound..<html.endIndex),
              let e = html.range(of:"</script>", range:s.upperBound..<html.endIndex) else { return nil }
        let json = String(html[s.upperBound..<e.lowerBound])
        return try? JSONSerialization.jsonObject(with: Data(json.utf8))
    }
    static func threads(_ html: String) -> [ThreadItem] {
        var out: [ThreadItem] = []; var seen = Set<String>()
        func str(_ d:[String:Any], _ ks:[String]) -> String { for k in ks { if let v=d[k] as? String, !v.isEmpty { return v }; if let v=d[k] as? NSNumber { return v.stringValue } }; return "" }
        func add(_ d:[String:Any]) {
            let tid = str(d,["tid","threadId","id"]); let title = strip(str(d,["title","threadTitle"]))
            guard !tid.isEmpty, title.count>3, tid.allSatisfy({$0.isNumber}), !seen.contains(tid) else { return }
            seen.insert(tid)
            // 封面（对照安卓 coverFrom）：cover/poster/videoCover/img 直字段，
            // pics/picInfos/picList 对象或字符串数组取首图，video.img 视频封面兜底。
            // 专区页 cover 恒空、聚合页 all-* 才有图（频道已迁移）；只接受 http(s) 真地址。
            var img = str(d,["cover","poster","videoCover","image","img","pic","picture","thumbnail"])
            if img.isEmpty {
                for k in ["pics","picInfos","picList"] {
                    if let arr = d[k] as? [Any], let first = arr.first {
                        if let o = first as? [String:Any] { img = str(o,["url","src","img"]) }
                        else if let u = first as? String { img = u }
                        if !img.isEmpty { break }
                    }
                }
            }
            if img.isEmpty, let v = d["video"] as? [String:Any] { img = str(v,["img","cover","poster"]) }
            if img.hasPrefix("//") { img = "https:"+img }
            if !img.hasPrefix("http") { img = "" }
            // author/topic 是嵌套对象（puname/euid、name），旧版按字符串取恒为空
            let au = d["author"] as? [String:Any] ?? [:]
            let tp = d["topic"] as? [String:Any] ?? [:]
            out.append(.init(id:tid,title:title,
                author:str(au,["puname","username","name"]).isEmpty ? str(d,["username","userName","nickname"]) : str(au,["puname","username","name"]),
                // 列表页字段（实测 2026-12-30）：replies/lights 均为数字；
                // 详情 thread 另有 recommend（安卓 threadFrom 以 recommend 为 lights 口径）
                replies:Int(str(d,["replies","replyCount"])) ?? 0,
                lights:Int(str(d,["recommend","lights","recommendCount","lightCount"])) ?? 0,
                image: img.isEmpty ? nil : img,
                zone:str(tp,["name"]).isEmpty ? str(d,["zoneName","forumName","forum_name","topicName"]) : str(tp,["name"]),
                time:str(d,["createdAtFormat","addTimeDisplay","postTime","createTime","time"]),
                euid:str(au,["euid","puid"]).isEmpty ? str(d,["euid","authorId","uid"]) : str(au,["euid","puid"])))
        }
        func walk(_ o: Any) {
            if let d = o as? [String:Any] { add(d); d.values.forEach(walk) }
            else if let a = o as? [Any] { a.forEach(walk) }
        }
        // 列表页数据在 window.$$data（首页/专区/搜索），详情页在 __NEXT_DATA__。
        // 旧版只读 __NEXT_DATA__，列表页恒落 HTML 兜底（点赞/回复写死 0）——全 0 根因。
        let dollar = J.dollarData(html)
        if !dollar.isEmpty {
            let pd = dollar["pageData"] as? [String:Any] ?? [:]
            let topic = dollar["topic"] as? [String:Any] ?? [:]
            let search = dollar["searchRes"] as? [String:Any] ?? [:]
            // 结构化优先：pageData.threads / topic.threads.list / searchRes.data
            for arr in [pd["threads"], (topic["threads"] as? [String:Any])?["list"], search["data"]] {
                if let a = arr as? [Any] { a.forEach { if let d = $0 as? [String:Any] { add(d) } } }
            }
            if out.isEmpty { walk(dollar) }
        }
        if out.isEmpty, let j = nextData(html) { walk(j) }
        if out.isEmpty { // HTML fallback: /12345678.html links
            let pat = try! NSRegularExpression(pattern:"href=\"/(\\d{6,})\\.html\"[^>]*>([^<]{4,80})<")
            let ns = html as NSString
            for m in pat.matches(in:html, range:NSRange(location:0,length:ns.length)) {
                let tid = ns.substring(with:m.range(at:1)); if seen.contains(tid){continue}; seen.insert(tid)
                out.append(.init(id:tid,title:ns.substring(with:m.range(at:2)),author:"",replies:0,lights:0,image:nil,zone:"",time:"",euid:""))
            }
        }
        return Array(out.prefix(80))
    }
    static func replies(_ html: String) -> (title:String, body:String, bodyHtml:String, replies:[ReplyItem], authorName:String, authorAvatar:String, meta:String) {
        var title="", body="", bodyHtml=""; var reps:[ReplyItem]=[]; var seen=Set<String>()
        var authorName="", authorAvatar="", meta=""
        func str(_ d:[String:Any],_ ks:[String])->String{for k in ks{if let v=d[k] as? String,!v.isEmpty{return v};if let v=d[k] as? NSNumber{return v.stringValue}};return ""}
        // 结构化优先（对照安卓 parseThreadDetail）：props.pageProps.detail.{thread,replies.list}
        // 回复点亮=allLightCount、子回复数=replyNum（count 是点亮数不是回复数，安卓实测注释），
        // 作者在 author.puname/header。旧版通用 walk 取 lights/author 字符串恒空→点赞全 0、回复多被过滤。
        if let root = nextData(html) as? [String:Any],
           let detail = ((root["props"] as? [String:Any])?["pageProps"] as? [String:Any])?["detail"] as? [String:Any] {
            let th = detail["thread"] as? [String:Any] ?? [:]
            title = str(th,["title","threadTitle"])
            bodyHtml = str(th,["content","dealContent"]); body = strip(bodyHtml)
            // 主楼作者行（原版 ThreadDetailHeader.kt MainPost：头像36圆+名13 primary）
            let au = th["author"] as? [String:Any] ?? [:]
            authorName = str(au,["puname","username","name"])
            authorAvatar = str(au,["header","avatar","url"])
            var metas:[String]=[]
            let ct = str(th,["createdAtText","createTimeText","timeText"]); if !ct.isEmpty { metas.append(ct) }
            let loc = str(th,["location","ipLocation"]); if !loc.isEmpty { metas.append("发布于\(loc)") }
            let read = str(th,["read","readCount","views"]); if !read.isEmpty { metas.append("浏览 \(read)") }
            meta = metas.joined(separator:" · ")
            let page = Int(str(detail["replies"] as? [String:Any] ?? [:],["current"])) ?? 1
            for o in (detail["replies"] as? [String:Any])?["list"] as? [Any] ?? [] {
                guard let d = o as? [String:Any] else { continue }
                let pid = str(d,["pid","replyId"]); guard !pid.isEmpty, !seen.contains(pid) else { continue }
                seen.insert(pid)
                let au = d["author"] as? [String:Any] ?? [:]
                let c = str(d,["content","dealContent","replyContent"])
                reps.append(.init(id:pid,
                    author:str(au,["puname","username","name"]).isEmpty ? str(d,["username","userName","nickname"]) : str(au,["puname","username","name"]),
                    content:c,
                    lights:Int(str(d,["allLightCount","lights","lightCount"])) ?? 0,
                    floor:(page-1)*20+reps.count+1,
                    avatar:str(au,["header"]).isEmpty ? nil : str(au,["header"]),
                    subCount:Int(str(d,["replyNum","subReplyCount"])) ?? 0))
            }
            if !title.isEmpty || !reps.isEmpty { return (title,body,bodyHtml,reps,authorName,authorAvatar,meta) }
        }
        func walk(_ o:Any){
            if let d=o as?[String:Any]{
                let c=str(d,["content","dealContent","replyContent","text"])
                let au=d["author"] as?[String:Any] ?? [:]
                let a=str(au,["puname","username","name"]).isEmpty ? str(d,["username","userName","nickname"]) : str(au,["puname","username","name"])
                let pid=str(d,["pid","replyId"])
                if c.count>1,!a.isEmpty,!pid.isEmpty,!seen.contains(pid){seen.insert(pid)
                    reps.append(.init(id:pid,author:a,content:c,lights:Int(str(d,["allLightCount","lights","lightCount"])) ?? 0,floor:reps.count+1,avatar:str(au,["header"]).isEmpty ? nil : str(au,["header"]),subCount:Int(str(d,["replyNum","subReplyCount"])) ?? 0))}
                if title.isEmpty { title=str(d,["title","threadTitle"]) }
                if c.count>bodyHtml.count, c.count>50 { body=strip(c); bodyHtml=c }
                d.values.forEach(walk)
            } else if let a=o as?[Any]{a.forEach(walk)}
        }
        if let j=nextData(html){walk(j)}
        return (title,body,bodyHtml,reps,authorName,authorAvatar,meta)
    }
    static func strip(_ s:String)->String{
        var t=s.replacingOccurrences(of:"<br[^>]*>",with:"\n",options:.regularExpression)
        t=t.replacingOccurrences(of:"<[^>]+>",with:"",options:.regularExpression)
        return t.replacingOccurrences(of:"&nbsp;",with:" ").replacingOccurrences(of:"&amp;",with:"&")
            .replacingOccurrences(of:"&lt;",with:"<").replacingOccurrences(of:"&gt;",with:">")
            .trimmingCharacters(in:.whitespacesAndNewlines)
    }
}

struct RootView: View {
    @StateObject var store = Store()
    @State var tab = Prefs7.startTab
    @AppStorage("onboardingDoneV1") var onboardingDone = false
    @AppStorage("colorThemeV1") var colorTheme = "blue"
    @State var updateInfo: UpdateInfo?
    init() {
        // 老用户静默迁移：已有本地数据/登录态则跳过引导
        let d = UserDefaults.standard
        if !d.bool(forKey: "onboardingDoneV1"),
           d.data(forKey: "history") != nil || d.data(forKey: "favorites") != nil
            || !(d.string(forKey: "cookie") ?? "").isEmpty {
            d.set(true, forKey: "onboardingDoneV1")
        }
    }
    @AppStorage("huzaiDisclaimerAgreed") var agreed = false
    @AppStorage("huzaiAppearance") var appearance = 0
    @State var deepThread: ThreadItem?
    var body: some View {
        // 原生 Tab 底栏：搜索为系统 search tab（最右），滚动时底栏原生收缩
        // （tabBarMinimizeBehavior .onScrollDown，iOS 26 原生部件，避免自拼点击错位）。
        TabView(selection:$tab){
            Tab("首页",systemImage:"house.fill",value:0){ NavigationStack{ HomePage() } }
            Tab("专区",systemImage:"square.grid.2x2.fill",value:1){ NavigationStack{ ZonesPage() } }
            Tab("评分",systemImage:"star.fill",value:2){ NavigationStack{ ScorePage() } }
            Tab("我的",systemImage:"person.fill",value:3){ NavigationStack{ MinePage() } }
                .badge(MsgBadge.total)
            Tab(value:4,role:.search){ NavigationStack{ SearchPage() } }
        }.environmentObject(store).tint(Themes.current.color).huzaiToast()
        .tabViewStyle(.sidebarAdaptable)
        .tabBarMinimizeBehavior(.onScrollDown)
        .preferredColorScheme(appearance == 1 ? .light : appearance == 2 ? .dark : nil)
        .fullScreenCover(isPresented: .constant(!agreed)) { DisclaimerGate(agreed: $agreed) }
        .fullScreenCover(isPresented: .constant(agreed && !onboardingDone)) {
            OnboardingPage(done: $onboardingDone) }
        .task {
            CrashLog.install()
            if onboardingDone == false && agreed && UserDefaults.standard.bool(forKey: "huzaiDisclaimerAgreed") {
                // 老用户静默迁移：已同意免责声明的存量用户不重复引导（首装同意后由引导完成标记）
            }
            updateInfo = await UpdateChecker.check()
            await MsgBadge.refresh(cookie: store.cookie)
        }
        .alert("发现新版", isPresented: Binding(get: { updateInfo != nil },
                                                 set: { if !$0 { updateInfo = nil } })) {
            Button("忽略此版本") {
                if let u = updateInfo {
                    UserDefaults.standard.set(u.code, forKey: "ignoredUpdateCodeV1") }
                updateInfo = nil
            }
            Button("知道了") { updateInfo = nil }
        } message: {
            Text(updateInfo.map { "v\($0.name)\n\($0.changelog)" } ?? "")
        }
        .sheet(item: $deepThread) { t in NavigationStack { ThreadPage(t: t) }.environmentObject(store) }
        .onOpenURL { url in
            // huzai://thread/<tid> 或 https://bbs.hupu.com/<tid>.html
            let digits = url.pathComponents.filter { $0.allSatisfy(\.isNumber) && $0.count >= 6 }
            let html = url.lastPathComponent.replacingOccurrences(of: ".html", with: "")
            let tid = digits.first ?? (html.allSatisfy(\.isNumber) && html.count >= 6 ? html : nil)
            if let tid { deepThread = .init(id: tid, title: "帖子 \(tid)", author: "", replies: 0, lights: 0, image: nil, zone: "", time: "", euid: "") }
        }
    }
}

struct ThreadRow: View {
    let t: ThreadItem
    @AppStorage("huzaiHideImages") var hideImages = false
    var body: some View {
        HStack(alignment:.top,spacing:10){
            VStack(alignment:.leading,spacing:6){
                Text(t.title).font(.body).lineLimit(3)
                HStack(spacing:12){
                    if !t.author.isEmpty{Text(t.author).foregroundStyle(.secondary)}
                    if !t.zone.isEmpty{Text(t.zone).foregroundStyle(.red)}
                    Label("\(t.lights)",systemImage:"hand.thumbsup").foregroundStyle(.secondary)
                    Label("\(t.replies)",systemImage:"bubble.right").foregroundStyle(.secondary)
                }.font(.caption)
            }
            Spacer()
            if !hideImages, let img=t.image, let u=URL(string:img){
                RetryAsyncImage(url:u)
                    .frame(width:84,height:64).clipShape(RoundedRectangle(cornerRadius:8)).clipped()
            }
        }.padding(.vertical,4)
    }
}

struct HomePage: View {
    @EnvironmentObject var store: Store
    @State var seg = 0
    @State var cache: [Int:[ThreadItem]] = [:]
    @State var loadingSeg: Set<Int> = []
    var channels: [ChannelItem] {
        (Prefs7.hideHot && !Prefs7.homeChannels.isEmpty ? [] : [ChannelItem(name: "热帖", path: "")])
        + Prefs7.homeChannels
    }
    var segs: [String] { channels.map(\.name) }
    var body: some View {
        VStack(spacing:0){
            ChipRow(titles:segs,selection:$seg)
            // 原生分页 TabView：横滑跟手、回弹、相邻页预渲染（二级频道切换）
            TabView(selection:$seg){
                ForEach(channels.indices, id:\.self){ i in
                    List(PrefsFilter.apply(cache[i] ?? [])){ t in
                        NavigationLink{ ThreadPage(t:t) } label:{ ThreadRow(t:t) }
                    }.listStyle(.plain)
                    .overlay{ if loadingSeg.contains(i) && (cache[i] ?? []).isEmpty { SkeletonRows() }
                              else if (cache[i] ?? []).isEmpty && !loadingSeg.contains(i) {
                                  ContentUnavailableView("暂无帖子",systemImage:"tray",description:Text("下拉刷新")) } }
                    .refreshable{ await loadSeg(i, force:true) }
                    .tag(i)
                }
            }.tabViewStyle(.page(indexDisplayMode:.never))
            .onChange(of:seg){_,v in Task{await loadSeg(v)}}
        }
        .navigationTitle("虎仔")
        .toolbar{ToolbarItem(placement:.topBarTrailing){
            NavigationLink{ CustomSettingsPage() }label:{Image(systemName:"slider.horizontal.3")}}}
        .task{ await loadSeg(seg) }
    }
    func loadSeg(_ v: Int, force: Bool = false) async {
        guard channels.indices.contains(v) else { return }
        if !force, let c = cache[v], !c.isEmpty { store.threads = c; return }
        loadingSeg.insert(v); defer { loadingSeg.remove(v) }
        if channels[v].path.hasPrefix("league:") {
            let name = channels[v].name
            var merged: [ThreadItem] = []; var seen = Set<String>()
            let teamZones: [String:[String]] = [
                "英超":["mancity","arsenal","liverpool","manutd","chelsea","tottenham"],
                "西甲":["realmadrid","barcelona","atletico"],
                "德甲":["bayern","dortmund"], "意甲":["inter","milan","juventus"],
                "法甲":["psg"], "欧冠":["mancity","realmadrid","barcelona","bayern","psg"]]
            for p in ["all-soccer", "all-gambia"] + (teamZones[name] ?? []) {
                if let h = await store.fetch("https://bbs.hupu.com/\(p)") {
                    for t in Parser.threads(h) where !seen.contains(t.id)
                        && (t.title.contains(name) || t.zone.contains(name)
                            || (teamZones[name] ?? []).contains(p)) {
                        seen.insert(t.id); merged.append(t)
                    }
                }
            }
            cache[v] = merged; store.threads = merged
            return
        }
        if channels[v].path.isEmpty {
            var merged: [ThreadItem] = []; var seen = Set<String>()
            for b in Prefs7.hotBoards.shuffled() {
                let url = b.path.isEmpty ? "https://bbs.hupu.com/" : "https://bbs.hupu.com/\(b.path)"
                if let h = await store.fetch(url) {
                    for t in Parser.threads(h) where !seen.contains(t.id) {
                        seen.insert(t.id); merged.append(t)
                    }
                }
                if merged.count >= 80 { break }
            }
            if !merged.isEmpty { cache[v] = Array(merged.shuffled().prefix(80)); store.threads = cache[v]! }
        } else {
            await store.loadFeed(path: channels[v].path)
            cache[v] = store.threads
        }
    }
}

struct ZonesPage: View { var body: some View { FullZonesPage() } }
struct ZoneFeed: View {
    let z: Zone; @EnvironmentObject var store: Store; @State var items:[ThreadItem]=[]; @State var loading=false
    @State var sortTitle = Prefs7.zoneSort
    var shown: [ThreadItem] {
        switch sortTitle {
        case "最新发布": return items.sorted { $0.id > $1.id }
        case "24小时榜": return items.sorted { $0.lights > $1.lights }
        default: return items
        }
    }
    var body: some View {
        VStack(spacing:0){
            Picker("排序",selection:$sortTitle){
                Text("最新回复").tag("最新回复");Text("最新发布").tag("最新发布");Text("24小时榜").tag("24小时榜")
            }.pickerStyle(.segmented).padding(.horizontal).padding(.vertical,6)
        List(shown){ t in NavigationLink{ThreadPage(t:t)}label:{ThreadRow(t:t)} }.listStyle(.plain)
        }
            .overlay{ if loading{ProgressView()} }
            .navigationTitle(z.name).refreshable{ await load() }.task{ await load() }
    }
    func load() async { loading=true; if let h=await store.fetch("https://bbs.hupu.com/\(z.path)"){items=Parser.threads(h)}; loading=false }
}

struct ThreadPage: View {
    let t: ThreadItem; @EnvironmentObject var store: Store
    @State var title=""; @State var bodyText=""; @State var bodyHtml=""; @State var reps:[ReplyItem]=[]; @State var loading=true
    @State var comment=""; @State var sort=0; @State var onlyOP=false; @State var msg=""; @State var fav=false; @State var showImage=false
    @State var page=1; @State var totalPages=1; @State var jumpText=""; @State var myEuid=""
    @State var confirmDelete=false; @Environment(\.dismiss) var dismiss
    @State var floorReply: ReplyItem?  // 楼中楼半屏 sheet（原版逐层下钻）
    @State var authorName=""; @State var authorAvatar=""; @State var metaLine=""
    // 底部常驻操作栏（对照安卓 ThreadActionBar）：写评论/评论数/推荐数/收藏/分享。
    // 计数先用列表页带来的 replies/lights，详情加载后以 detail 数据校正（见 loadPage）。
    @State var showCommentBar=false; @State var recommended=false
    @State var replyTotal: Int; @State var baseLights: Int
    init(t: ThreadItem) {
        self.t = t
        _replyTotal = State(initialValue: t.replies)
        _baseLights = State(initialValue: t.lights)
    }
    var shown:[ReplyItem]{ var r=reps.filter{ !Prefs7.isBlacklisted(name:$0.author) }
        let kw=Prefs7.commentKeywords
        if !kw.isEmpty { r=r.filter{ rep in !kw.contains{ Parser.strip(rep.content).localizedCaseInsensitiveContains($0) } } }
        if onlyOP{r=r.filter{$0.author==t.author}}; if sort==1{r=r.reversed()}; if sort==2{r=r.sorted{$0.lights>$1.lights}}; return r }
    var isMine: Bool { !myEuid.isEmpty && myEuid == t.euid }
    var body: some View {
        ScrollViewReader { proxy in
        List{
            Section{
                // 原版 MainPost：作者行（头像36圆+名13 primary蓝）→标题17粗→正文→元信息
                let an = authorName.isEmpty ? t.author : authorName
                if !an.isEmpty{
                    NavigationLink{UserPage(euid:t.euid,name:an)}label:{
                        HStack(spacing:8){
                            if let u=URL(string:authorAvatar), !authorAvatar.isEmpty{
                                RetryAsyncImage(url:u).frame(width:36,height:36)
                                    .clipShape(Circle()).clipped()
                            }
                            Text(an).font(.system(size:13,weight:.medium))
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                }
                Text(title.isEmpty ? t.title : title)
                    .font(.system(size:17,weight:.bold)).lineSpacing(4)
                if let img=t.image, let u=URL(string:img){ RetryAsyncImage(url:u).frame(height:220).clipShape(RoundedRectangle(cornerRadius:10)).clipped()
                    .onTapGesture{showImage=true}.fullScreenCover(isPresented:$showImage){ImageViewer(urls:[u],index:0)} }
                if !bodyHtml.isEmpty{HtmlContent(html:bodyHtml); AttachmentRow(html:bodyHtml)}
                else if !bodyText.isEmpty{Text(bodyText)}
                if let vid = VoteApi.voteId(from: bodyHtml) { VoteView(voteId: vid) }
                if !metaLine.isEmpty{ Text(metaLine).font(.system(size:12)).foregroundStyle(.secondary) }
                // 推荐/收藏/分享已收进底部常驻操作栏（安卓同款：主楼底部按钮滚到评论区后不可达）
                if !msg.isEmpty{Text(msg).font(.caption).foregroundStyle(.secondary)}
                if isMine {
                    HStack{
                        NavigationLink{EditThreadPage(tid:t.id)}label:{Label("编辑",systemImage:"pencil")}
                        Button("删除",role:.destructive){confirmDelete=true}
                    }.buttonStyle(.bordered)
                }
            }
            Section{
                // 原版：排序点击循环、只看楼主分段控件（ThreadDetailPage.kt:335-339）
                HStack{
                    Button{ sort = (sort + 1) % 3 } label:{
                        Label(["默认","最新","最热"][sort], systemImage:"arrow.up.arrow.down") }
                    Spacer()
                    Picker("",selection:$onlyOP){Text("全部").tag(false);Text("只看楼主").tag(true)}
                        .pickerStyle(.segmented).frame(width:180)
                }.id("huzaiComments")
                HStack{
                    Text("第 \(page)/\(totalPages) 页").font(.caption)
                    Button("上一页"){Task{await loadPage(page-1)}}.disabled(page<=1)
                    Button("下一页"){Task{await loadPage(page+1)}}.disabled(page>=totalPages)
                    TextField("跳页",text:$jumpText).keyboardType(.numberPad).frame(width:60)
                    Button("跳转"){ if let n=Int(jumpText){Task{await loadPage(min(max(1,n),totalPages))}} }
                }.font(.caption)
            }
            ForEach(shown){ r in
                VStack(alignment:.leading,spacing:6){
                    HStack{Text(r.author).bold();Spacer();Text("\(r.floor)楼").foregroundStyle(.secondary)
                        Button{Task{msg=await light(r)}}label:{Label("\(r.lights)",systemImage:"hand.thumbsup")}}
                    HtmlContent(html:r.content)
                    Button{ floorReply = r } label:{
                        Label(r.subCount>0 ? "楼中楼 \(r.subCount)" : "楼中楼",systemImage:"bubble.left.and.bubble.right").font(.caption) }
                }.padding(.vertical,2)
            }
            if loading{ProgressView()}
        }
        .navigationTitle("帖子详情").navigationBarTitleDisplayMode(.inline)
        // 详情页隐藏 tab bar，底部只留操作栏/评论栏，二者同占 safeAreaInset 互斥替换、不重叠
        .toolbar(.hidden, for: .tabBar)
        .safeAreaInset(edge:.bottom){
            if showCommentBar {
                VStack(spacing:2){
                    HStack{ Spacer()
                        Button{ withAnimation(.spring(response:0.35,dampingFraction:0.85)){showCommentBar=false} }
                        label:{ Label("收起",systemImage:"chevron.down").font(.caption) }
                    }.padding(.horizontal,16)
                    CommentBar(text:$comment, placeholder: store.loggedIn ? "发评论…" : "登录后发评论",
                               enabled: store.loggedIn) { Task{await send()} }
                }.transition(.move(edge:.bottom).combined(with:.opacity))
            } else {
                ThreadActionBar(replyCount: replyTotal,
                                recommendCount: baseLights + (recommended ? 1 : 0),
                                isRecommended: recommended, isCollected: fav,
                                shareURL: URL(string:"https://bbs.hupu.com/\(t.id).html")!,
                                shareTitle: title.isEmpty ? t.title : title,
                                onWrite: {
                                    if store.loggedIn {
                                        withAnimation(.spring(response:0.35,dampingFraction:0.85)){showCommentBar=true}
                                    } else { ToastCenter.shared.show("请先在「我的」页登录") }
                                },
                                onJumpComments: {
                                    withAnimation { proxy.scrollTo("huzaiComments", anchor:.top) }
                                },
                                onRecommend: { Task{await toggleRecommend()} },
                                onCollect: { toggleCollect() })
                .transition(.move(edge:.bottom).combined(with:.opacity))
            }
        }
        .task{ sort=UserDefaults.standard.integer(forKey:"huzaiDefaultSort"); LocalStore.recordHistory(t); fav=LocalStore.isFavorite(t.id); await load()
            let o=await Api.spaceGet("getReddot",cookie:store.cookie); myEuid=J.str(J.dict(o["data"]),"euid") }
        .sheet(item:$floorReply){ r in
            NavigationStack{ FloorPage(tid:t.id,parent:r) }
                .presentationDetents([.medium,.large])
        }
        .confirmationDialog("删除这篇帖子？",isPresented:$confirmDelete){
            Button("删除",role:.destructive){Task{await deleteThread()}}
        }
        }
    }
    func load() async { await loadPage(1) }
    func loadPage(_ n:Int) async {
        loading=true; defer{loading=false}
        let url = n<=1 ? "https://bbs.hupu.com/\(t.id).html" : "https://bbs.hupu.com/\(t.id)-\(n).html"
        if let h=await store.fetch(url){
            let r=Parser.replies(h);title=r.title;bodyText=r.body;bodyHtml=r.bodyHtml;reps=r.replies;page=n
            authorName=r.authorName;authorAvatar=r.authorAvatar;metaLine=r.meta
            if let root=Parser.nextData(h) as? [String:Any],
               let detail=((root["props"] as? [String:Any])?["pageProps"] as? [String:Any])?["detail"] as? [String:Any] {
                let rp=J.dict(detail["replies"])
                let total=max(J.int(rp,"total"),J.int(rp,"totalCount"))
                if total>0 { totalPages=max(1,(total+19)/20); replyTotal=total }
                // 操作栏推荐数以详情 thread.recommend 为准（安卓 threadFrom 同口径）；
                // 已乐观 +1 时不回退，避免校正把本地推荐态冲掉
                let th=J.dict(detail["thread"])
                let rec=max(J.int(th,"recommend"),J.int(th,"lights"))
                if rec>0 && !recommended { baseLights=rec }
            }
        }
    }
    func deleteThread() async {
        let o=await Api.bbsPost("delete/threads/\(t.id)",[:],cookie:store.cookie)
        if let e=Api.err(o){msg=e}else{msg="已删除";dismiss()}
    }
    // 操作栏推荐：乐观切换（计数 +1/回退、填充图标+主题色），失败回滚（对照安卓 onRecommend）。
    // 现有接口只有 recommend 提交、无取消推荐端点实测，取消仅本地回退（未验证，见报告）。
    func toggleRecommend() async {
        guard store.loggedIn else { ToastCenter.shared.show("请先在「我的」页登录"); return }
        let on = !recommended; recommended = on
        let r = await act("recommend"); msg = r
        if r == "操作失败" || r == "请先登录" { recommended = !on; ToastCenter.shared.show("操作失败") }
        else { ToastCenter.shared.show(on ? "已推荐" : "已取消推荐") }
    }
    // 操作栏收藏：沿用现有 LocalStore 本地收藏 + 服务端 favorite/add；
    // 取消收藏只删本地、不再调 add（旧主楼按钮取消时也会调 add，会把服务端重新收藏）。
    func toggleCollect() {
        fav = LocalStore.toggleFavorite(t)
        ToastCenter.shared.show(fav ? "已收藏（本地）" : "已取消收藏")
        if fav { Task { msg = await act("favorite") } }
    }
    func act(_ kind:String) async -> String {
        guard store.loggedIn else { return "请先登录" }
        let url = kind=="recommend" ? "https://bbs.hupu.com/pcmapi/pc/bbs/v1/thread/recommend" : "https://bbs.hupu.com/pcmapi/pc/space/v1/favorite/add"
        let r = await store.fetch(url, post:"{\"tid\":\"\(t.id)\"}")
        return r==nil ? "操作失败" : "已提交"
    }
    func light(_ r:ReplyItem) async -> String {
        guard store.loggedIn else { return "请先登录" }
        let x = await store.fetch("https://bbs.hupu.com/pcmapi/pc/bbs/v1/reply/light", post:"{\"tid\":\"\(t.id)\",\"pid\":\"\(r.id)\"}")
        return x==nil ? "点亮失败" : "已点亮"
    }
    func send() async {
        let x = await store.fetch("https://bbs.hupu.com/pcmapi/pc/bbs/v1/reply/create", post:"{\"tid\":\"\(t.id)\",\"content\":\"\(comment)\"}")
        msg = x==nil ? "发送失败" : "已发送"
        if x != nil { comment=""; showCommentBar=false; await load() }
    }
}

/// 帖子详情常驻操作栏（对照安卓 ThreadActionBar.kt + screenshots/thread.jpg）：
///   ✏️ 写评论（占满剩余宽）   💬 评论数   👍 推荐数   ☆ 收藏/已收藏   ⤴ 分享
/// 高 54、圆角胶囊毛玻璃；右侧四项各 46 宽，图标 21 + 9pt 小字（计数或文案），
/// 收藏不显示计数（虎扑不返回收藏数）；推荐/收藏选中态填充图标 + 主题色。
/// 写评论点击由调用方展开 CommentBar（本栏与评论栏互斥替换）；评论数点击跳评论区。
struct ThreadActionBar: View {
    let replyCount: Int; let recommendCount: Int
    let isRecommended: Bool; let isCollected: Bool
    let shareURL: URL; let shareTitle: String
    let onWrite: () -> Void; let onJumpComments: () -> Void
    let onRecommend: () -> Void; let onCollect: () -> Void
    var body: some View {
        HStack(spacing: 2) {
            Button(action: onWrite) {
                HStack(spacing: 8) {
                    Image(systemName: "pencil").font(.system(size: 15))
                    Text("写评论").font(.system(size: 15))
                    Spacer(minLength: 0)
                }.padding(.horizontal, 14).frame(height: 40)
                .background(Color.white.opacity(0.35), in: Capsule())
                .contentShape(Capsule())
            }.buttonStyle(.plain)
            item(icon: "bubble.right", caption: huzaiFormatCount(Int64(replyCount)),
                 active: false, action: onJumpComments)
            item(icon: isRecommended ? "hand.thumbsup.fill" : "hand.thumbsup",
                 caption: huzaiFormatCount(Int64(recommendCount)),
                 active: isRecommended, action: onRecommend)
            item(icon: isCollected ? "star.fill" : "star",
                 caption: isCollected ? "已收藏" : "收藏",
                 active: isCollected, action: onCollect)
            ShareLink(item: shareURL, subject: Text(shareTitle), message: Text(shareTitle)) {
                itemLabel(icon: "square.and.arrow.up", caption: "分享", active: false)
            }.buttonStyle(.plain)
        }
        .padding(.horizontal, 6).frame(height: 54)
        .huzaiGlass(interactive: false)
        .padding(.horizontal, 8).padding(.bottom, 4)
    }
    func item(icon: String, caption: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { itemLabel(icon: icon, caption: caption, active: active) }
            .buttonStyle(.plain)
    }
    func itemLabel(icon: String, caption: String, active: Bool) -> some View {
        VStack(spacing: 1) {
            Image(systemName: icon).font(.system(size: 19))
                .frame(width: 25, height: 25)
            Text(caption).font(.system(size: 9)).lineLimit(1)
        }
        .foregroundStyle(active ? Themes.current.color : Color.primary.opacity(0.82))
        .frame(width: 46, height: 46).contentShape(Rectangle())
    }
}

struct ScorePage: View { var body: some View { MatchCenterPage() } }

struct MinePage: View {
    @EnvironmentObject var store: Store; @State var showLogin=false; @AppStorage("huzaiFontSize") var fontSize=16.0
    var body: some View {
        List{
            Section{
                if store.loggedIn{
                    Label(store.username.isEmpty ? "已登录" : store.username,systemImage:"person.crop.circle.fill")
                    Button("退出登录",role:.destructive){store.logout()}
                } else { Button("登录虎扑"){showLogin=true} }
            }
            Section("功能"){
                NavigationLink{SearchPage()}label:{Label("搜索",systemImage:"magnifyingglass")}
                NavigationLink{SavedListPage(title:"浏览记录",key:"history")}label:{Label("浏览记录",systemImage:"clock.fill")}
                NavigationLink{SavedListPage(title:"我的收藏",key:"favorites")}label:{Label("我的收藏",systemImage:"star.fill")}
                NavigationLink{MessageCenterPage()}label:{Label("消息中心",systemImage:"envelope.fill")}
                NavigationLink{UserPage(euid:"",name:"我")}label:{Label("我的主页",systemImage:"person.text.rectangle")}
                NavigationLink{NewPostFullPage()}label:{Label("发帖",systemImage:"square.and.pencil")}
                NavigationLink{FootballDataPage()}label:{Label("足球数据",systemImage:"soccerball")}
                NavigationLink{NbaStatsPage()}label:{Label("NBA数据",systemImage:"sportscourt.fill")}
                NavigationLink{CommonScorePage()}label:{Label("虎扑评分",systemImage:"star.circle.fill")}
                NavigationLink{RankPage()}label:{Label("榜单",systemImage:"list.number")}
                NavigationLink{SettingsPage()}label:{Label("设置",systemImage:"gearshape.fill")}
            }
            Section("个性化"){
                HStack{Text("阅读字号");LiquidSlider(value:$fontSize,range:12...22);Text("\(Int(fontSize))")}
                NavigationLink{AboutPage()}label:{Label("关于",systemImage:"info.circle")}
            }
        }.navigationTitle("我的").sheet(isPresented:$showLogin){LoginPage()}
    }
}
struct AboutPage: View { var body: some View {
    List{
        Section{
            Text("虎仔").font(.title2.bold())
            Text("虎扑网页版第三方客户端 · v1.18.0 (20)").foregroundStyle(.secondary)
            HStack{ UpdateCheckRow() }
        }
        Section{
            Link(destination:URL(string:"https://github.com/Kanezikiiu/Huzai")!){
                Label("开发人员 / 开源仓库",systemImage:"chevron.left.forwardslash.chevron.right")}
            NavigationLink{AboutSubPage(title:"用户隐私与协议",paragraphs:AboutTexts.privacy)}label:{
                Label("用户隐私与协议",systemImage:"hand.raised")}
            NavigationLink{AboutSubPage(title:"开源许可",paragraphs:AboutTexts.license)}label:{
                Label("开源许可",systemImage:"doc.text")}
            NavigationLink{AboutSubPage(title:"免责声明",paragraphs:AboutTexts.disclaimer)}label:{
                Label("免责声明",systemImage:"exclamationmark.shield")}
            Link(destination:URL(string:"https://t.me/Huzaiiiii")!){
                Label("Telegram t.me/Huzaiiiii",systemImage:"paperplane")}
            NavigationLink{CrashLogPage()}label:{Label("崩溃日志",systemImage:"ladybug")}
        }
    }.navigationTitle("关于") } }

struct MessagesPage: View { var body: some View { MessageCenterPage() } }
struct MessagesPageOld: View {
    @EnvironmentObject var store: Store; @State var items:[MsgItem]=[]; @State var loading=true
    var body: some View {
        List(items){m in NavigationLink{PmThreadPage(title:m.title)}label:{VStack(alignment:.leading){Text(m.title).bold();Text(m.preview).foregroundStyle(.secondary).lineLimit(2)}}}
        .overlay{if loading{ProgressView()}else if items.isEmpty{ContentUnavailableView(store.loggedIn ? "暂无私信" : "请先登录",systemImage:"envelope")}}
        .navigationTitle("私信").task{await load()}
    }
    func load() async{loading=true
        if store.loggedIn, let r=await store.fetch("https://bbs.hupu.com/pcmapi/pc/space/v1/pm/getPmList",post:"{\"page\":1}"){
            items=[.init(id:"1",title:"消息中心",preview:String(r.prefix(200)),time:"")]
        };loading=false}
}

struct UserPage: View {
    let euid:String; let name:String
    var body: some View { UserProfileFullPage(euidIn:euid,nameIn:name) }
}
struct UserPageOld: View {
    let euid:String; let name:String; @EnvironmentObject var store: Store
    @State var items:[ThreadItem]=[]; @State var loading=true; @State var followed=false; @State var msg=""
    var body: some View {
        List{
            Section{ HStack{Image(systemName:"person.crop.circle.fill").font(.largeTitle);VStack(alignment:.leading){Text(name).font(.headline);Text(euid.isEmpty ? "" : "ID \(euid)").foregroundStyle(.secondary)}
                Spacer(); Button(followed ? "已关注" : "关注"){Task{await follow()}}.buttonStyle(.borderedProminent) }
                if !msg.isEmpty{Text(msg).font(.caption)} }
            Section("发帖"){ ForEach(items){t in NavigationLink{ThreadPage(t:t)}label:{ThreadRow(t:t)}} }
            if loading{ProgressView()}
        }.navigationTitle("用户主页").task{await load()}
    }
    func load() async{loading=true;let url=euid.isEmpty ? "https://my.hupu.com/" : "https://m.hupu.com/user/\(euid)"
        if let h=await store.fetch(url,mobile:true){items=Parser.threads(h)};loading=false}
    func follow() async{guard store.loggedIn else{msg="请先登录";return}
        let r=await store.fetch("https://bbs.hupu.com/pcmapi/pc/space/v1/user/follow",post:"{\"euid\":\"\(euid)\"}")
        followed = r != nil; msg = followed ? "已关注" : "操作失败"}
}

struct LoginPage: View {
    @EnvironmentObject var store: Store; @Environment(\.dismiss) var dismiss
    var body: some View {
        NavigationStack{
            WebView(url:URL(string:"https://passport.hupu.com/pc/login")!){ cookie in
                if cookie.contains("u=") || cookie.count>40 { store.saveCookie(cookie) }
            }
            .navigationTitle("登录虎扑").toolbar{Button("完成"){dismiss()}}
        }
    }
}
struct WebView: UIViewRepresentable {
    let url: URL; let onCookie:(String)->Void
    func makeUIView(context:Context)->WKWebView{
        let w=WKWebView(); w.navigationDelegate=context.coordinator; w.load(URLRequest(url:url)); return w
    }
    func updateUIView(_ v:WKWebView,context:Context){}
    func makeCoordinator()->Coord{Coord(onCookie:onCookie)}
    final class Coord:NSObject,WKNavigationDelegate{
        let onCookie:(String)->Void; init(onCookie:@escaping(String)->Void){self.onCookie=onCookie}
        func webView(_ w:WKWebView,didFinish n:WKNavigation!){
            w.configuration.websiteDataStore.httpCookieStore.getAllCookies{ cs in
                let s=cs.filter{$0.domain.contains("hupu")}.map{"\($0.name)=\($0.value)"}.joined(separator:"; ")
                if !s.isEmpty{DispatchQueue.main.async{self.onCookie(s)}}
            }
        }
    }
}
