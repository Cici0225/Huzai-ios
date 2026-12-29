# Huzai iOS 校对清单（OpenRouter 免费模型 + 本地核对）

> 生成：2026-12-29。分工：豆包做 UI 对照（用户自做）、Gemini 审 UI 对照（父代理浏览器拉）、DeepSeek 做非 UI 转换草稿（并行子代理）、OpenRouter 做本校对清单。目标：KMP 共享非 UI + SwiftUI 重写 UI。本文件不改 App 代码、未编译。

## 0. 是否调通

- **已调通**。helper：`python3 ~/workspace/custom-connectors/custom.openrouter/bin/chat.py openrouter/free <prompt>`。
- 短问探活约 9 秒返回 `OK`，路由模型 `nvidia/nemotron-3.5-lightning:free`；长提示两次超时（120 秒 / 100 秒，无输出），缩到「不超过 2200 字」后约 68 秒成功，实际路由模型 **`particle-ai/particle-1:free`**，费用字段为 0（免费路由）。
- 结论：免费路由可用但生成慢、模型随机，长清单须拆小或限字；下文第 3 节为该模型原文，第 1、2、4 节为本地统计与核对补强（模型未覆盖的编号作废、进入/退出条件、负责人等在此补，不冒充模型输出）。

## 1. 本地统计（目录口径，2026-12-29 实测）

| 范围 | 文件数 | 行数 |
|---|---:|---:|
| 全部 .kt | 214 | 67758 |
| main（app/src/main） | 142 | 59384 |
| ├ ui/ | 101 | 46465 |
| │ ├ ui/pages | 56 | 34786 |
| │ ├ ui/components | 22 | 5858 |
| │ ├ ui/glass | 16 | 2569 |
| │ ├ ui/player | 4 | 2862 |
| │ └ ui/theme | 3 | 390 |
| ├ data/ | 38 | 12220 |
| └ 根目录（AppIconSwitcher 170 / HupuApp 35 / MainActivity 494） | 3 | 699 |
| test（app/src/test） | 71 | 8350 |
| androidTest | 1 | 24 |

闭合校验：142 + 71 + 1 = 214；59384 + 8350 + 24 = 67758；101 + 38 + 3 = 142；56+22+16+4+3 = 101。全部闭合。

**与父代理口径的差异（须先对齐再对账）**：父代理给出「UI 89 文件/45136 行，非 UI 125 文件/22622 行」，总数 214/67758 与本地一致，但与目录口径差 12 文件/1329 行——即父口径把 ui/ 下 12 个文件（1329 行）计入了非 UI（推测为 ui 内的纯逻辑文件），且非 UI 含全部 72 个测试文件。**校对前必须二选一并写死**：建议以目录口径为文件对账主键（路径唯一、可脚本复核），另加一列「逻辑归类：UI/非 UI」承接父口径，12 个跨界文件逐个点名，避免两边各算各的。

**OpenRouter 原文一处误判已纠正**：模型称「214≠142+71 差 1 文件/24 行须挂账」，原因是提示词未给 androidTest；本地实测差额正是 androidTest 的 1 文件/24 行（ExampleInstrumentedTest.kt），已闭合、不挂账。

### 1.1 data 目录清单（38 文件，KMP 共享候选主体）

| 文件 | 行数 |
|---|---:|
| Adoutu.kt | 109 |
| DqRank.kt | 424 |
| HotSport.kt | 111 |
| HupuAccount.kt | 981 |
| HupuApi.kt | 562 |
| HupuBlacklist.kt | 105 |
| HupuBlocks.kt | 385 |
| HupuBoardRotation.kt | 154 |
| HupuCache.kt | 111 |
| HupuCommonApi.kt | 51 |
| HupuCommonParser.kt | 165 |
| HupuCrashLog.kt | 434 |
| HupuDraft.kt | 222 |
| HupuEmbed.kt | 85 |
| HupuFilter.kt | 98 |
| HupuFollowStore.kt | 181 |
| HupuHttp.kt | 75 |
| HupuImage.kt | 250 |
| HupuLinks.kt | 183 |
| HupuMatchApi.kt | 536 |
| HupuMatchParser.kt | 590 |
| HupuModels.kt | 594 |
| HupuMsgBadge.kt | 119 |
| HupuNbaStats.kt | 453 |
| HupuNbaStatsApi.kt | 77 |
| HupuParser.kt | 901 |
| HupuPost.kt | 554 |
| HupuPrefs.kt | 1509 |
| HupuRefresh.kt | 41 |
| HupuReplyMediaIndex.kt | 70 |
| HupuRepository.kt | 673 |
| HupuSync.kt | 411 |
| HupuSyncNet.kt | 338 |
| HupuUiSignals.kt | 63 |
| HupuUpdate.kt | 146 |
| HupuVoteApi.kt | 160 |
| NbaRank.kt | 256 |
| UserInfoCache.kt | 43 |
| **合计 38 文件** | **12220** |

### 1.2 页面类文件清单（ui/pages，56 文件，SwiftUI 重写主体）

| 文件 | 行数 |
|---|---:|
| AboutPage.kt | 863 |
| CommentImageLoading.kt | 125 |
| CommonScorePage.kt | 453 |
| CustomSettingsPage.kt | 228 |
| DefaultSortPage.kt | 382 |
| DetailPage.kt | 80 |
| DisclaimerGate.kt | 195 |
| DisplaySettingsPage.kt | 955 |
| DqRankPage.kt | 830 |
| EmbedWebPage.kt | 427 |
| FilterBlockSettingsPage.kt | 549 |
| HistoryPage.kt | 527 |
| HomePage.kt | 806 |
| HotBoardsPickerPage.kt | 283 |
| LoginPage.kt | 527 |
| MatchDetailPage.kt | 962 |
| MessagePage.kt | 840 |
| NbaRankPage.kt | 722 |
| NbaStatsExtras.kt | 681 |
| NbaStatsPage.kt | 1141 |
| NewPostCommon.kt | 184 |
| NewPostPage.kt | 1369 |
| NewPostTopicPicker.kt | 652 |
| NewPostVote.kt | 408 |
| OnboardingFlow.kt | 986 |
| PlayerDetailCards.kt | 395 |
| PlayerDetailComment.kt | 579 |
| PlayerDetailPage.kt | 882 |
| PlayerDetailScore.kt | 418 |
| PlayerDetailSubCommentSheet.kt | 485 |
| PmPage.kt | 1132 |
| PmThreadViewer.kt | 161 |
| ProfilePage.kt | 463 |
| ReplyMedia.kt | 356 |
| ReplyPagePicker.kt | 327 |
| ScorePage.kt | 1959 |
| ScorePageSchedule.kt | 301 |
| ScorePageWidgets.kt | 149 |
| ScorePickerPage.kt | 433 |
| SearchPage.kt | 887 |
| StatsPage.kt | 130 |
| SyncPage.kt | 945 |
| TeamFilter.kt | 509 |
| ThreadActionBar.kt | 215 |
| ThreadDetailFloor.kt | 639 |
| ThreadDetailHeader.kt | 409 |
| ThreadDetailHost.kt | 265 |
| ThreadDetailHtml.kt | 675 |
| ThreadDetailPage.kt | 2092 |
| ThreadDetailReply.kt | 704 |
| ThreadDetailVote.kt | 457 |
| ThreadReplyFilter.kt | 39 |
| TopicPickerPage.kt | 618 |
| UserProfilePage.kt | 1599 |
| ZonePage.kt | 894 |
| ZonePickerPage.kt | 494 |
| **合计 56 文件** | **34786** |

注：pages 内并非全是整页，如 ThreadDetail* 为帖子详情拆分件、ScorePage* 为比分页拆分件、PlayerDetail* 为球员详情拆分件；对账时按「页面组」归并验收、按文件逐个处置，两层都要有。ui/components 22 + glass 16 + player 4 + theme 3 = 45 个非页面 UI 文件同样逐个处置（重写/平台专属/删除），不能只对 pages。

## 2. 本地补强规则（模型未覆盖，执行时与第 3 节合并使用）

### 2.1 编号规则（在模型 `类别-阶段-序号` 基础上补严）

- 格式：`类别-阶段-序号`，类别 ∈ {FILE, API, UI, DEVICE, REG}，阶段 ∈ {P0,P1,P2,P3}，序号两位起、只增不减，如 `FILE-P0-01`、`UI-P2-07`。
- **编号永不复用**：验收项取消/合并时原编号标记 `作废（原因+日期+替代编号）` 并保留在表中，不删除、不挪给新项；新增项取该类别-阶段当前最大序号 +1。
- 缺陷编号独立：`BUG-阶段-序号`，与验收编号互链（缺陷表填「关联验收编号」）。
- 文件对账行以原相对路径为唯一键，不用编号代替路径；编号只指验收项。

### 2.2 每阶段进入/退出与负责人（角色）

| 阶段 | 进入条件 | 退出条件（全满足才进下一阶段） | 主责 / 复核 |
|---|---|---|---|
| P0 底座 | 本文件口径对齐（目录口径+逻辑归类列） | 214 文件处置表全填、计数闭合；KMP 模块边界与 expect/actual 清单定稿；接口样本金标框架可回放；真机矩阵定版 | DeepSeek 草稿+小木核对 / OpenRouter 清单复核 |
| P1 核心链路 | P0 退出 | data 38 共享迁移完成且单测迁移通过；核心页面（首页/帖子详情/比分等，P0 时点名）SwiftUI 数据绑定+加载/空/错态；金标回放差异 0 或有书面豁免 | DeepSeek+豆包 UI 对照 / Gemini 审 UI |
| P2 重交互 | P1 退出 | pages 56 重交互项（手势/动画/视频/图片/富文本/发帖投票/私信等）逐项实现或降级有记录；写操作幂等/重试/取消验证；性能内存达阈值 | 豆包 UI 对照 / Gemini 审+真机 |
| P3 收口 | P2 退出 | 214 文件+67758 行总对账闭合；金标全量回放通过；真机矩阵签收；无未挂账的 P0/P1 缺陷；遗留项有 owner+期限 | 小木汇总 / 琦琦真机验收 |

不通过处理（通用）：验收项不通过 → 登记 BUG 并关联编号，阶段不退出；确需带病进入下一阶段的，须书面豁免（原因、影响范围、补验期限、批准人），豁免项在 P3 前必须清零或转为已知问题清单交用户确认。

### 2.3 防错漏三件套（执行细节）

1. **文件对账**：214 行总表，每行处置五选一——`KMP共享 / SwiftUI重写 / 平台专属保留 / 删除 / 测试迁移`（测试 72 文件单列迁移处置：迁 commonTest / 迁 Swift 测试 / 删除并说明）。闭合公式：五类计数和 = 214；main 142 = ui 101 + data 38 + 根 3；每阶段末用脚本重数文件/行数与基线 diff，新增文件必须先入表再写代码。
2. **接口样本**：每条链路至少备正常/空/异常/分页末页/未登录或登录过期五类脱敏样本，含请求要点、响应原文、解析后金标结构、样本 ID 与抓取日期；解析器改动后先跑金标回放再上真机；样本过期（接口变更）时更新样本并保留旧版差异记录。
3. **真机清单**：固定矩阵（设备型号/iOS 版本/屏幕尺寸）× 场景（登录态与游客、弱网/断网恢复、深浅色、字体放大、键盘遮挡、图片长图与动图、视频横竖屏与画中画、返回手势与底栏、深链/分享回跳、时区与跨日）逐格打勾并留截图/录屏/日志证据；模拟器通过不算真机通过。

交叉复核：产出者与复核者不得为同一 AI/同一人（豆包 UI 对照由 Gemini 审、DeepSeek 非 UI 草稿由小木/OpenRouter 清单核、OpenRouter 清单由本地统计纠错——本文件第 1 节即一例）；关键项（文件处置、接口字段映射、登录与写操作）100% 复核，非关键项抽样并记录抽样率。

## 3. OpenRouter 免费模型原文（particle-ai/particle-1:free，未改字）

## 校对清单（KMP共享非UI + SwiftUI重写UI）

> 基线：214 kt / 67758行；main 142 / 59384行（ui 101 / 46465行，含pages 56；data 38 / 12220行）；test 71 / 8350行。  
> 计数先挂账：214≠142+71=213，差1文件；67758≠59384+8350=67734，差24行，须在P0解释、P3闭合。  
> 编号规则：`FILE/API/UI/DEVICE/REG-阶段-序号`。接口不写具体名，仅用“接口样本ID/金标样本”。

### P0 底座
| 编号 | 验收项 | 证据 | 通过标准 |
|---|---|---|---|
| FILE-P0-01 | 214文件全量盘点与处置分类 | 文件清单、分类表、行数快照 | 每文件唯一处置；分类计数=214；main142/test71与原始一致，差1文件挂账 |
| REG-P0-01 | 行数基线对账 | 目录/行数快照、差异说明 | 67758、59384、8350、ui101/46465含pages56、data38/12220可复核；差24行有原因与责任人 |
| API-P0-01 | 接口样本金标框架 | 脱敏请求/响应、状态码、空值/时区样本 | 关键读写链路均有样本ID，可回放；不依赖具体接口名 |
| FILE-P0-02 | KMP模块边界 | 模块依赖图、import扫描 | 共享非UI不依赖Android UI/SDK；SwiftUI仅依赖共享层 |
| DEVICE-P0-01 | 真机矩阵清单 | 设备型号/OS/屏幕/网络/语言/时区 | 覆盖最小与主流系统、弱网、深浅色；设备可执行、可记录 |

### P1 核心链路
| 编号 | 验收项 | 证据 | 通过标准 |
|---|---|---|---|
| API-P1-01 | 核心链路契约对齐 | 金标样本、字段映射表 | 请求/响应、错误码、分页、鉴权、缓存字段一致 |
| FILE-P1-01 | 非UI共享迁移 | 迁移映射、单测报告 | data38/12220及关联非UI文件均有处置；共享层无UI依赖，单测通过 |
| UI-P1-01 | 核心页面SwiftUI骨架 | 页面清单、截图/录屏 | pages56中核心页面完成数据绑定，加载/空/错态覆盖 |
| REG-P1-01 | 核心链路回归 | 回归记录、金标回放报告 | 核心浏览、详情、交互链路通过；回放差异为0或有豁免 |
| DEVICE-P1-01 | 真机核心链路 | 真机日志、录屏 | 矩阵设备无崩溃/阻塞；弱网、时区、权限正常 |

### P2 重交互
| 编号 | 验收项 | 证据 | 通过标准 |
|---|---|---|---|
| UI-P2-01 | 重交互页面清单 | pages56重交互标记表 | 复杂手势/动画/滚动/图片加载均有实现或降级方案 |
| API-P2-01 | 写操作幂等与错误 | 金标样本、重试/取消记录 | 重复提交、超时、取消状态明确，不产生重复写 |
| DEVICE-P2-01 | 性能与内存 | 真机性能日志、内存曲线 | 启动、滚动、帧率、内存达阈值；无泄漏 |
| REG-P2-01 | 交叉复核 | 双人复核记录 | 关键项100%复核；接口映射、异常分支、UI边界抽检通过 |
| FILE-P2-01 | 旧UI处置映射 | ui101/46465文件映射 | ui文件均标记重写/复用/删除；pages56全部有SwiftUI对应或豁免 |

### P3 收口
| 编号 | 验收项 | 证据 | 通过标准 |
|---|---|---|---|
| FILE-P3-01 | 文件与行数闭合 | 总对账表 | 214文件处置计数闭合；67758行闭合；差1文件/24行有结论 |
| API-P3-01 | 金标全量回放 | 回放报告 | 全部金标通过；字段、错误码、空值一致 |
| UI-P3-01 | 页面验收 | 页面验收表、截图 | pages56全部验收；无P0/P1缺陷 |
| DEVICE-P3-01 | 真机清单签收 | 签收表、遗留问题单 | 矩阵设备通过；遗留问题有owner/期限 |
| REG-P3-01 | 发布前回归与复核 | 回归报告、复核签字 | 核心链路、重交互、弱网/时区/权限通过；缺陷清零或挂账 |

### 防错漏机制
- **214文件计数闭合**：按“共享迁移/Android保留/SwiftUI重写/删除/暂缓”五类计数，总和=214；行数按文件汇总=67758；差1文件、24行单列挂账。
- **接口样本金标**：每个样本含样本ID、脱敏请求、响应、状态码、空值/时区/分页/错误码；回放结果留痕，不写具体接口名。
- **真机清单**：设备型号、OS、屏幕、网络、语言、时区、测试项、结果、证据、责任人。
- **交叉复核**：共享层与UI边界、接口字段映射、异常分支、页面清单双人复核；关键项100%，非关键抽样并记录。

### 总对账表字段
文件ID｜原路径｜模块｜类型｜行数｜处置｜目标路径｜责任｜状态｜证据｜备注。  
缺陷表字段：缺陷ID｜阶段｜模块｜页面/文件｜样本ID｜设备｜严重级｜现象｜复现步骤｜期望｜证据｜责任｜状态｜期限。

### KMP易漏点
Android依赖泄漏（Context/Handler/Log/SharedPreferences/Bundle/Parcelable/资源R）；JVM与Android API差异；协程调度与主线程；序列化默认值/null；日期时区、Locale、数字格式；文件路径与缓存；图片加载与UI解耦；StateFlow/Lifecycle；expect/actual；Swift导出命名、泛型、密封类；线程安全；权限、WebView/JS桥、深链、埋点、崩溃映射；测试资源与JUnit；R8/ProGuard与二进制依赖。

## 4. 核心结论

1. OpenRouter 免费路由已调通但慢且模型随机，只适合限字、拆小的校对/清单类任务；长文须分段调用。
2. 本地基线已闭合：214 文件/67758 行 = main 142/59384（ui 101/46465 + data 38/12220 + 根 3/699）+ test 71/8350 + androidTest 1/24；与父口径 UI 89/非 UI 125 差 12 文件/1329 行，P0 第一件事是把这 12 个跨界文件点名并写死口径。
3. 清单骨架可用：P0 底座→P1 核心链路→P2 重交互→P3 收口，每阶段 5 条带编号验收项，防错漏靠文件处置计数闭合+接口样本金标+真机矩阵+交叉复核；执行时合并第 2 节的编号不复用、进入/退出条件与负责人。
