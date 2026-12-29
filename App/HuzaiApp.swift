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
            var img = str(d,["cover","image","img","pic","picture","thumbnail"])
            if img.hasPrefix("//") { img = "https:"+img }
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
    static func replies(_ html: String) -> (title:String, body:String, bodyHtml:String, replies:[ReplyItem]) {
        var title="", body="", bodyHtml=""; var reps:[ReplyItem]=[]; var seen=Set<String>()
        func str(_ d:[String:Any],_ ks:[String])->String{for k in ks{if let v=d[k] as? String,!v.isEmpty{return v};if let v=d[k] as? NSNumber{return v.stringValue}};return ""}
        // 结构化优先（对照安卓 parseThreadDetail）：props.pageProps.detail.{thread,replies.list}
        // 回复点亮=allLightCount、子回复数=replyNum（count 是点亮数不是回复数，安卓实测注释），
        // 作者在 author.puname/header。旧版通用 walk 取 lights/author 字符串恒空→点赞全 0、回复多被过滤。
        if let root = nextData(html) as? [String:Any],
           let detail = ((root["props"] as? [String:Any])?["pageProps"] as? [String:Any])?["detail"] as? [String:Any] {
            let th = detail["thread"] as? [String:Any] ?? [:]
            title = str(th,["title","threadTitle"])
            bodyHtml = str(th,["content","dealContent"]); body = strip(bodyHtml)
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
            if !title.isEmpty || !reps.isEmpty { return (title,body,bodyHtml,reps) }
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
        return (title,body,bodyHtml,reps)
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
    @State var tab = 0
    @AppStorage("huzaiDisclaimerAgreed") var agreed = false
    @AppStorage("huzaiAppearance") var appearance = 0
    @State var deepThread: ThreadItem?
    var body: some View {
        TabView(selection:$tab){
            NavigationStack{ HomePage() }.tabItem{Label("首页",systemImage:"house.fill")}.tag(0)
            NavigationStack{ ZonesPage() }.tabItem{Label("专区",systemImage:"square.grid.2x2.fill")}.tag(1)
            NavigationStack{ ScorePage() }.tabItem{Label("评分",systemImage:"star.fill")}.tag(2)
            NavigationStack{ MinePage() }.tabItem{Label("我的",systemImage:"person.fill")}.tag(3)
        }.environmentObject(store).tint(.red).huzaiToast()
        .preferredColorScheme(appearance == 1 ? .light : appearance == 2 ? .dark : nil)
        .fullScreenCover(isPresented: .constant(!agreed)) { DisclaimerGate(agreed: $agreed) }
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
    let segs = ["热帖","推荐","步行街","NBA","国际足球"]
    let paths = ["","all-gambia","bxj","nba","soccer"]
    var body: some View {
        VStack(spacing:0){
            ChipRow(titles:segs,selection:$seg)
                .onChange(of:seg){_,v in Task{await store.loadFeed(path:paths[v])}}
            List(PrefsFilter.apply(store.threads)){ t in
                NavigationLink{ ThreadPage(t:t) } label:{ ThreadRow(t:t) }
            }.listStyle(.plain)
            .overlay{ if store.loading && store.threads.isEmpty { SkeletonRows() } else if store.loading { ProgressView() } else if store.threads.isEmpty { ContentUnavailableView("暂无帖子",systemImage:"tray",description:Text("下拉刷新")) } }
            .refreshable{ await store.loadFeed(path:paths[seg]) }
        }
        .navigationTitle("虎仔").toolbar{ToolbarItem(placement:.topBarTrailing){NavigationLink{SearchPage()}label:{Image(systemName:"magnifyingglass")}}} .task{ if store.threads.isEmpty { await store.loadFeed(path:"") } }
    }
}

struct ZonesPage: View { var body: some View { FullZonesPage() } }
struct ZoneFeed: View {
    let z: Zone; @EnvironmentObject var store: Store; @State var items:[ThreadItem]=[]; @State var loading=false
    var body: some View {
        List(items){ t in NavigationLink{ThreadPage(t:t)}label:{ThreadRow(t:t)} }.listStyle(.plain)
            .overlay{ if loading{ProgressView()} }
            .navigationTitle(z.name).refreshable{ await load() }.task{ await load() }
    }
    func load() async { loading=true; if let h=await store.fetch("https://bbs.hupu.com/\(z.path)"){items=Parser.threads(h)}; loading=false }
}

struct ThreadPage: View {
    let t: ThreadItem; @EnvironmentObject var store: Store
    @State var title=""; @State var bodyText=""; @State var bodyHtml=""; @State var reps:[ReplyItem]=[]; @State var loading=true
    @State var comment=""; @State var sort=0; @State var onlyOP=false; @State var msg=""; @State var fav=false; @State var showImage=false
    var shown:[ReplyItem]{ var r=reps; if onlyOP{r=r.filter{$0.author==t.author}}; if sort==1{r=r.reversed()}; if sort==2{r=r.sorted{$0.lights>$1.lights}}; return r }
    var body: some View {
        List{
            Section{
                Text(title.isEmpty ? t.title : title).font(.headline)
                if !t.author.isEmpty{ NavigationLink{UserPage(euid:t.euid,name:t.author)}label:{Label(t.author,systemImage:"person.circle")} }
                if let img=t.image, let u=URL(string:img){ RetryAsyncImage(url:u).frame(height:220).clipShape(RoundedRectangle(cornerRadius:10)).clipped()
                    .onTapGesture{showImage=true}.fullScreenCover(isPresented:$showImage){ImageViewer(urls:[u],index:0)} }
                if !bodyHtml.isEmpty{HtmlContent(html:bodyHtml)} else if !bodyText.isEmpty{Text(bodyText)}
                HStack{
                    Button("推荐"){Task{msg=await act("recommend")}}
                    Button(fav ? "已收藏" : "收藏"){ fav=LocalStore.toggleFavorite(t); ToastCenter.shared.show(fav ? "已收藏（本地）" : "已取消收藏"); Task{msg=await act("favorite")}}
                    ShareLink(item:URL(string:"https://bbs.hupu.com/\(t.id).html")!){Label("分享",systemImage:"square.and.arrow.up")}
                }.buttonStyle(.bordered)
                if !msg.isEmpty{Text(msg).font(.caption).foregroundStyle(.secondary)}
            }
            Section{
                Picker("排序",selection:$sort){Text("默认").tag(0);Text("最新").tag(1);Text("最热").tag(2)}.pickerStyle(.segmented)
                Toggle("只看楼主",isOn:$onlyOP)
            }
            ForEach(shown){ r in
                VStack(alignment:.leading,spacing:6){
                    HStack{Text(r.author).bold();Spacer();Text("\(r.floor)楼").foregroundStyle(.secondary)
                        Button{Task{msg=await light(r)}}label:{Label("\(r.lights)",systemImage:"hand.thumbsup")}}
                    HtmlContent(html:r.content)
                    NavigationLink{ FloorPage(tid:t.id,parent:r) } label:{
                        Label(r.subCount>0 ? "楼中楼 \(r.subCount)" : "楼中楼",systemImage:"bubble.left.and.bubble.right").font(.caption) }
                }.padding(.vertical,2)
            }
            if loading{ProgressView()}
        }.navigationTitle("帖子详情").navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge:.bottom){
            VStack(spacing:6){ EmojiBar(text:$comment)
            HStack{ TextField(store.loggedIn ? "发评论…" : "登录后发评论",text:$comment).textFieldStyle(.roundedBorder)
                Button("发送"){Task{await send()}}.disabled(!store.loggedIn || comment.isEmpty) } }
            .padding(8).huzaiGlass(interactive:false).padding(.horizontal,8).padding(.bottom,4)
        }
        .task{ sort=UserDefaults.standard.integer(forKey:"huzaiDefaultSort"); LocalStore.recordHistory(t); fav=LocalStore.isFavorite(t.id); await load() }
    }
    func load() async { loading=true; if let h=await store.fetch("https://bbs.hupu.com/\(t.id).html"){let r=Parser.replies(h);title=r.title;bodyText=r.body;bodyHtml=r.bodyHtml;reps=r.replies}; loading=false }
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
        msg = x==nil ? "发送失败" : "已发送"; if x != nil { comment=""; await load() }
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
                NavigationLink{MessagesPage()}label:{Label("私信",systemImage:"envelope.fill")}
                NavigationLink{UserPage(euid:"",name:"我")}label:{Label("我的主页",systemImage:"person.text.rectangle")}
                NavigationLink{NewPostPage()}label:{Label("发帖",systemImage:"square.and.pencil")}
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
    List{ Text("虎仔 iOS 非官方虎扑客户端"); Text("基于 Kanezikiiu/Huzai，GPL-3.0 开源"); Text("数据来自虎扑公开网页与接口，版权归虎扑及其用户"); Text("禁止商业用途") }
    .navigationTitle("关于") } }

struct MessagesPage: View {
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
