# Huzai 非 UI 层 KMP 转换草稿（DeepSeek + 本地核对）

> 日期：2026-12-29。来源：硅基流动 DeepSeek（见下「调用记录」）+ 本地 `~/workspace/Huzai-android` 实测抽样核对。
> 目标：KMP `shared/commonMain` 共享非 UI，SwiftUI 重写 UI。本文只做草稿，不改 App 代码、未编译。

## 调用记录

- 先用 `deepseek-ai/DeepSeek-V3.2` 发完整清单+四问：helper 60 秒超时无返回（TimeoutError）。
- 改 `deepseek-ai/DeepSeek-V4.1-Flash` 发同一长 prompt：同样 60 秒超时。
- 短 ping 验证调通（2 秒返回「已接入」），随后拆成两次限长调用（分类+依赖替代 / 目录+顺序+风险），均成功：第一次 prompt 487 / completion 4185 tokens，第二次 254 / 1734 tokens。
- 结论：DeepSeek 已调通；长输出必须拆分或限长，否则撞 helper 的 60 秒超时。未用 V4-Pro。

## 本地实测清单（发给 DeepSeek 的抽样摘要，含核对后修正）

- 全仓 214 个 `.kt`、实测 67,641 行（任务简报 67,758，差为计数口径）；`@Composable` 文件 89 个。
- `data/` 实测 **38 文件 / 12,201 行**（发给 DeepSeek 时误写 37，见核对区）；测试 72 文件 / 8,318 行（`src/test`+`androidTest`）。
- 纯 Kotlin 无平台 import：`HupuModels`(594, data class 模型)、`HotSport`(111)、`HupuBlacklist`(105)、`HupuBoardRotation`(154, 首页多板块轮转)、`HupuDraft`(222)、`HupuFilter`(98)、`HupuRepository`(673, 仅 coroutines import)、`UserInfoCache`(43)。
- 仅 `org.json`：`HupuParser`(901, SSR HTML 内嵌 `window.$$data`/`__NEXT_DATA__` 平衡括号提取+映射)、`HupuBlocks`(385)、`HupuCommonParser`(165)、`HupuEmbed`(85)、`HupuPost`(554)、`HupuSync`(411, 同步编解码+纯合并)。
- `org.json`+`java.util` 并发/日期：`DqRank`(424)、`HupuMatchParser`(590)、`HupuNbaStats`(453)、`NbaRank`(256)、`HupuReplyMediaIndex`(70)、`HupuLinks`(183, URLDecoder)。
- OkHttp 网络：`HupuHttp`(75, 共享 client+AtomicLong CAS 节流)、`HupuApi`(562, 桌面 UA 抓 SSR)、`HupuCommonApi`(51)、`HupuMatchApi`(536)、`HupuNbaStatsApi`(77)、`HupuVoteApi`(160)、`Adoutu`(109)、`HupuUpdate`(146)。
- 安卓耦合：`HupuPrefs`(1509, SharedPreferences+Compose state+Handler/Rect)、`HupuAccount`(981, Context/SP/WebView CookieManager/Compose state/OkHttp/BuildConfig)、`HupuFollowStore`(181)、`HupuMsgBadge`(119)、`HupuUiSignals`(63)、`HupuCache`(111, File)、`HupuCrashLog`(434)、`HupuImage`(250, Bitmap)、`HupuRefresh`(41, Activity 刷新率)、`HupuSyncNet`(338, WifiManager/java.net Socket)。
- 根目录：`HupuApp`(35)、`MainActivity`(494)、`AppIconSwitcher`(170)。
- 依赖：okhttp 4.12、kotlinx-coroutines-android、coil 2.7（UI）、media3（UI 播放）；无 kotlinx.serialization / Room / DataStore；`data/` 内 18 个文件 import `org.json`。

## DeepSeek 原文要点（一）：三分类 + 五类依赖替代

| 分类 | 文件（组） | 理由 |
|---|---|---|
| 直接进commonMain | 纯Kotlin组：HupuModels、HotSport、HupuBlacklist、HupuBoardRotation、HupuDraft、HupuFilter、HupuRepository、UserInfoCache | 仅模型/规则/coroutines；Repository通过Api/Parser接口注入，保持无Android |
| 需expect-actual或接口适配 | org.json组：HupuParser、HupuBlocks、HupuCommonParser、HupuEmbed、HupuPost、HupuSync；并发/日期组：DqRank、HupuMatchParser、HupuNbaStats、NbaRank、HupuReplyMediaIndex、HupuLinks；OkHttp组：HupuHttp、HupuApi、HupuCommonApi、HupuMatchApi、HupuNbaStatsApi、HupuVoteApi、Adoutu；存储/上下文组：HupuPrefs、HupuAccount、HupuFollowStore、HupuCache、HupuCrashLog | JSON、HTTP、KV、文件、Cookie、锁/日期需平台实现；HupuPrefs/HupuAccount拆分：存储与Cookie适配，ComposeState/WebView部分iOS重写；HupuSync纯合并保留 |
| 安卓专属丢弃或iOS另写 | ComposeState/UI组：HupuMsgBadge、HupuUiSignals；平台组：HupuImage、HupuRefresh、HupuSyncNet、HupuUpdate、HupuApp、MainActivity、AppIconSwitcher | Bitmap、Activity刷新率、Wifi/Socket、APK更新、入口/图标切换、ComposeState均绑定Android；iOS用UIImage/DisplayLink/Network/SwiftUI入口重写，仅保留可抽出的状态模型 |

| 依赖 | KMP替代与取舍 |
|---|---|
| org.json | kotlinx.serialization的JsonElement/手动提取，或expect JSON门面；Android可保org.json。取舍：SSR宽松JSON需容错，全量Serializable成本高 |
| OkHttp | Ktor Client（CIO/Darwin）或expect HttpEngine；UA、头、节流放common。取舍：OkHttp仅Android，Darwin需重测Cookie/SSR |
| SharedPreferences | multiplatform-settings或expect KeyValueStore；iOS普通配置UserDefaults，Cookie/账号入Keychain。取舍：敏感项不能只存UserDefaults |
| ComposeState | common用StateFlow/SharedFlow；iOS用SwiftUI @Observable。取舍：只共享状态模型，不共享Compose UI |
| java并发/日期 | kotlinx.atomicfu+Mutex/锁；kotlinx-datetime。取舍：ConcurrentHashMap改原子Map或加锁；SimpleDateFormat改Instant/TimeZone并校验locale |
## DeepSeek 原文要点（二）：目录结构 / P0 顺序 / 风险

**2) shared 模块目录结构草案**

```
shared/
├─ build.gradle.kts
└─ src/
   ├─ commonMain/kotlin/hupu/data/
   │  ├─ model/            # 37文件拆分: Post/User/Thread/Forum/Reply… + Resultsealed
   │  ├─ filter/           # 纯过滤管线(关键词/板块/黑白名单/排序)
   │  ├─ rotation/         # 令牌/UA/节流窗口轮转(纯函数)
   │  ├─ parser/           # Jsoup式JsonNode薄封装 + 各Parser(common层)
   │  ├─ api/              # HttpEngine(expect) + 端点定义 + 节流拦截器
   │  ├─ repo/             # Repository(coroutines, 只依赖上面)
   │  ├─ prefs/            # KeyValueStore(expect) + PrefsLogic(纯)
   │  ├─ account/          # CookieJar接口 + AccountLogic(纯),登录状态机
   │  ├─ sync/             # LanSyncProtocol(编解码/校验,纯) + LanSyncEngine(expect)
   │  ├─ cache/            # CacheKey/命中策略(纯)
   │  └─ platform/         # expect: HttpEngine, KVS, CookieStore, ImageCodec, LanTransport, Rate
   ├─ androidMain/kotlin/hupu/data/platform/
   │  ├─ OkHttpEngine.kt / SharedPrefsKVS.kt / WebViewCookieStore.kt
   │  ├─ AndroidImageCodec.kt / SocketLanTransport.kt / RefreshRate.kt / IconSwitcher.kt
   ├─ iosMain/kotlin/hupu/data/platform/
   │  ├─ DarwinEngine.kt / UserDefaultsKVS.kt / WKWebViewCookieStore.kt
   │  ├─ IOSImageCodec.kt / SocketLanTransport.kt / RateStub.kt
   └─ commonTest/kotlin/hupu/data/
      ├─ model/ filter/ rotation/ parser/ repo/ prefs/ account/ sync/ cache/
```

包名统一 `hupu.data.*`；`androidMain`/`iosMain` 仅放 actual 与平台薄壳，业务零分支。原有37文件按模型/过滤/轮转/仓库/Parser/Api 归位，Parser 改写为只依赖 `JsonNode` 抽象。

**3) 首批迁移顺序 P0 底座（每步测试先行、可单独验证）**

- **Step0 骨架**：建 `shared` 四源集 + commonTest 跑通空用例；验证 `./gradlew commonTest` 与 iOS 测试任务均可执行。
- **Step1 模型层**：迁 `model/*`（约10文件），只留 data class/sealed + 纯计算；先写序列化往返与 equals 用例；验证72单测中模型相关全绿。砍掉 `org.json`/Parcelable 依赖。
- **Step2 过滤与轮转**：迁 `filter/*`、`rotation/*`；纯函数输入输出，补边界用例（空名单、节流窗口跨越、UA 轮转顺序）；验证不 import Android。
- **Step3 Parser 抽象改写**：新增 `commonMain/parser/JsonNode.kt`（`parseString/optString/optArray`），Android actual 包 `org.json`，iOS actual 包 `NSJSONSerialization`；先迁1个最简 Parser 验证等价，再批量迁其余；逐文件对比快照用例。
- **Step4 平台 expect 定义**：`platform/` 落 `HttpEngine/KVS/CookieStore/ImageCodec/LanTransport/Rate` 接口；Android actual 先接 OkHttp/SharedPreferences/WebView。验证：仓库层可在 commonTest 用 fake 全绿。
- **Step5 仓库层**：迁 `repo/*` 依赖 `HttpEngine`+`KVS`，注入式构造；协程 `Flow` 暴露；测试用 FakeEngine 覆盖成功/失败/节流重试/取消。
- **Step6 Api+节流**：`api/*` 端点与拦截器落地，节流/UA 轮转通过 `platform` 注入而非全局 object；验证并发用例与限流窗口。
- **Step7 Prefs/Account 纯逻辑**：`PrefsLogic`/`AccountLogic` 先迁（状态机、key 映射），实际存储走 KVS；Cookie 仅留接口。验证 Compose 依赖已剥离。
- **Step8 iOS 薄壳联调**：`iosMain` 接 Darwin/KVS/WKWebView cookie；跑通仓库级集成用例后再交 SwiftUI。

**4) 风险清单**

- **WKWebView cookie 提取**：iOS 无 `CookieManager` 全局罐，需 `WKHTTPCookieStore.getAllCookies` 异步回调，与 suspend 桥接易死锁；建议 `CookieStore` 接口异步化，Android 侧也统一 suspend，避免 common 层假设同步读取。
- **节流/UA**：原全局 object 节流是进程内单例，KMP 跨平台后多实例易失配；须把节流器作为 `ApiClient` 依赖注入，禁止 `object` 全局状态；UA 字符串按平台配置，避免桌面 UA 在 iOS 判风控。
- **Swift 互操作**：`suspend` 导出为 completion handler，`Flow` 导出为 `Kotlinx_coroutines_coreFlow` 需 Swift 端 `collect` 桥接，泛型擦除与非空/默认参数易踩坑；建议 common 暴露 `Callback`/`AsyncSequence` 适配层，或在 Swift 用 `SKIE`/手写 wrapper，别让 SwiftUI 直接消费 `Flow`。
- **org.json 改写量**：Parser 全靠 org.json，`JsonNode` 抽象若覆盖不全（如 `optJSONObject`/异常语义差异）会导致行为漂移；需快照对比测试逐文件验证，工作量大，建议抽象只覆盖实际用到的 ~10 个方法。
- **单例 object 状态**：大量 `object` 持有缓存/计数器，KMP 下生命周期与 SwiftUI 多场景不一致；迁移时改类+依赖注入，测试暴露隐藏共享状态。
- **图片与局域网同步**：Bitmap 在 iOS 无直接等价，需 `ImageCodec` 抽象（压缩/尺寸/格式）；Socket 同步依赖 Android 网络权限与主线程模型，iOS 需 NWConnection/后台限制，协议层先纯化为字节编解码可测，传输层留 actual；Activity 刷新率/图标切换在 iOS 无对应，做空实现或 SwiftUI 侧能力，不阻塞底座。
## 我的核对（对照本地文件，DeepSeek 说法是否属实）

### 属实 / 可直接采纳

- 三分类大框架成立：纯 Kotlin 8 文件可进 commonMain；org.json/OkHttp/SP/Compose state/java 并发日期五类依赖的替代方向（kotlinx.serialization JsonElement、Ktor 或 expect HttpEngine、multiplatform-settings 或自写 KV 接口、StateFlow、atomicfu/Mutex + kotlinx-datetime）与本地依赖现状对得上。
- `HupuPrefs`/`HupuAccount` 必须拆「纯逻辑+存储/Cookie 适配」、Compose/WebView 部分 iOS 重写——属实，两文件确实是 SP+Compose state+网络混在一个 object 里。
- 单例 object 风险属实且比 DeepSeek 说的更重：`data/` 38 文件中 33 个含顶层 `object`（共约 40 个 object），节流/缓存/登录态全是进程单例，迁 commonMain 前要改类+注入，否则 Swift 侧多场景/测试隔离都会踩。
- WKWebView cookie 异步提取、Swift 互操作 suspend/Flow 需适配层（SKIE 或手写 wrapper）、org.json 改写需快照测试逐文件验——均为真实风险，本地 `HupuAccount` 现在靠 `CookieManager` 同步取 cookie，iOS 无等价同步罐。

### 不属实 / 需修正（DeepSeek 被我的摘要或自身推测带偏）

1. **文件数**：`data/` 是 38 文件不是 37（我发 prompt 时误写，DeepSeek 沿用）；目录草案里「37 文件拆分」按 38 理解即可，不影响结构。
2. **`HupuRepository` 不能原样直进 commonMain**：它无平台 import，但实测引用 `HupuApi` 23 处、`HupuMatchApi` 13 处、`HupuParser` 18 处，还碰 `HupuPrefs`/`HupuCache`，且用 `Dispatchers.IO`——**commonMain 没有 `Dispatchers.IO`**（DeepSeek 全文没提这点）。须先把 Api 层抽成接口注入 + dispatcher 改 expect/注入，它才是 common 的。`data/` 共 10 个文件用 `Dispatchers.IO`，都要处理。
3. **`HupuMsgBadge` 不该整文件丢弃**：DeepSeek 归入「ComposeState/UI 丢弃」，但实测它含真实数据逻辑——抓消息 SSR 解析 unread_count、`pm/getPmList` 算私信未读（`parseSsrBadge` 等）。正确切法：抓取+解析进 common（依赖 Api/Account 接口），只有 Compose state 壳丢弃、iOS 用 @Observable 接。`HupuUiSignals`（63 行 Tab 重选信号）则确实可丢，SwiftUI 侧重写。
4. **rotation 理解错了**：`HupuBoardRotation` 是首页热帖多板块轮转聚合，不是 DeepSeek 目录里写的「令牌/UA/节流窗口轮转」，更没有「UA 轮转顺序」这回事——UA 是 `HupuApi` 里桌面/移动两个常量按场景选。P0 Step2 的验证项应改成板块抽取顺序/去重交错逻辑。
5. **模型不是「约 10 文件」**：模型集中在 `HupuModels`(594) 一文件，另散落在 `DqRank`/`NbaRank`/`HupuNbaStats`/`HupuSync` 等文件头部。Step1 应写「先迁 HupuModels + 各文件内嵌模型」，工作量比 DeepSeek 估的小。
6. **`HupuPost` 是 Api+Parser 混合体**：它经 `HupuApi.getBbsJson/postBbsApiJson` 发请求（自身只 import org.json 是假象），分类上应跟 Api 组走接口注入，不能只按 JSON 组处理。
7. **JsonNode 抽象可简化**：DeepSeek 建议 expect JsonNode、iOS actual 包 NSJSONSerialization；实际上 kotlinx.serialization 的 `JsonElement` 本身就是 common 的，不需要平台 actual，只需在 common 写一层 `optString/optJSONArray` 式容错扩展对齐 org.json 语义。少一层 expect，P0 Step3 更轻。
8. **`HupuPrefs` 的安卓耦合比看起来轻**：`Rect`/`Handler`/`Looper` 只出现在贴纸气泡位置与 version 自增切主线程两处（约 1011–1082 行），主体是 SP 读写 + org.json 编解码纯逻辑。剥离成本低，1509 行大半可进 common（KV 接口 + JsonElement 改写）。
9. **`HupuUpdate` 不必全丢**：APK 下载/安装部分安卓专属，但 version.json 拉取+解析（`HupuUpdateParser`）可进 common，iOS 只做版本提示。
10. **目录包名**：DeepSeek 建议统一 `hupu.data.*`；本地现包名 `com.java.myapplication.data`。改包名会牵动安卓端全部 import，建议 shared 新包名定案时与安卓端是否同步改名一并决定，别默认。

### DeepSeek 没提、但 P0 要补的

- `Dispatchers.IO` 替代（见上第 2 条）：expect dispatcher 或全程注入，10 个文件受影响，是底座第一步的事。
- Cookie 是显式拼 `Cookie` 头发送的（`HupuAccount.loadCookieHeaderPublic()`），不靠 OkHttp CookieJar——所以 HttpEngine 接口可以很薄（method/url/headers/body → status/body），Ktor Darwin 与 OkHttp 行为差异主要剩 TLS/重定向/超时，风险比 DeepSeek 估的低。
- 测试先行有现成资产：72 个测试文件多为纯逻辑（parser/filter/prefs/sync 等），迁 commonTest 时先挑只依赖纯逻辑的那批当回归网，再动 Parser 改写。
- 局域网同步：协议编解码在 `HupuSync`（纯），传输在 `HupuSyncNet`（Socket/Datagram+WifiManager）；iOS 侧要 NWConnection + 本地网络权限弹窗，属 P1 以后，不进 P0 底座。

## 核心结论（合并版）

1. **可直接进 commonMain**：`HupuModels`、`HotSport`、`HupuBlacklist`、`HupuBoardRotation`、`HupuDraft`、`HupuFilter`、`UserInfoCache`（7 文件）；`HupuRepository` 待 Api 接口化+dispatcher 注入后进。
2. **需适配**：Parser 组（org.json→JsonElement 容错层）、Api 组（OkHttp→薄 HttpEngine 接口，节流/UA 留 common）、`HupuPrefs`/`HupuAccount`/`HupuFollowStore`（拆纯逻辑+KV/Cookie 接口，Compose state→StateFlow）、`HupuCache`/`HupuCrashLog`（文件接口）、`HupuMsgBadge`（逻辑进 common、状态壳丢弃）、`HupuSync`（编解码进 common）。
3. **安卓专属丢弃/iOS 另写**：`HupuUiSignals`、`HupuRefresh`、`AppIconSwitcher`、`HupuApp`、`MainActivity`、`HupuImage` 的 Bitmap 部分（嗅探纯逻辑可抽）、`HupuSyncNet` 传输层、`HupuUpdate` 的 APK 部分。
4. **P0 顺序**：shared 骨架+commonTest → 模型 → 纯逻辑（过滤/轮转/黑名单/草稿）+ 现有单测迁入 → JsonElement 容错层+逐 Parser 快照验证 → HttpEngine/KV/Cookie/dispatcher 接口（安卓 actual 先行）→ Api+节流 → Repository → Prefs/Account 纯逻辑 → iOS 薄壳联调。
5. **最大风险**：org.json 语义改写漂移（18 文件）、object 单例状态（33 文件）、iOS cookie 异步提取、Swift 互操作 Flow/suspend 适配；UA/节流本身可原样共享。
