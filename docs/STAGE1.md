# Huzai 阶段1 编号清单（2026-12-29 夜）
分工：小木=KMP底座spike+整合出包；DeepSeek=非UI转换草稿；OpenRouter=校对清单；Gemini=审UI对照（父代理浏览器）；豆包=UI对照（用户自做）。

1. 盘点：安卓214kt/67758行，UI89文件45136行，非UI125文件22622行（含测试约66文件）。
2. KMP spike结论：本机Linux无JDK；官方Kotlin/Native在Linux只能产klib（无cinterop），Apple最终二进制/framework链接必须macOS主机。故本地xtool出IPA不能直接链KMP framework。
3. 解决路径：shared/骨架已落（commonMain Models.kt移植HupuModels核心DTO，iosArm64/iosSimulatorArm64静态framework配置）；.github/workflows/kmp-ios.yml用macos-14 runner链接framework。需推GitHub仓库后触发，未推。
4. 过渡整合：App/SharedLayer.swift镜像shared DTO，SwiftUI首包功能不变，版本1.1.0(3)。
5. IPA：your_files/Huzai-1.1.0.ipa，xtool release编译成功，未真机验。
6. 待汇总：DeepSeek草稿、OpenRouter清单、Gemini UI审、豆包UI对照，四路齐后做文件对账再进P1。
7. main非UI实为53文件14248行（其余72为测试）；安卓耦合：android.* 10文件、androidx 15、org.json 18、okhttp 10、java.io 7、java.util 18、coroutines 16。commonMain直迁需替换json/okhttp/io，coroutines可留。
8. DeepSeek草稿完成 docs/deepseek-nonui-draft.md：7文件直进commonMain，Parser走JsonElement容错层，Api薄HttpEngine，Prefs/Account拆纯逻辑；长输出须拆分限长。
9. OpenRouter清单完成 docs/openrouter-checklist.md：目录口径214=main142+test71+androidTest1，P0-P3每阶段5条编号验收，214文件五类处置闭合。
10. Gemini审UI对照：子代理无浏览器通道，需父代理拉；豆包UI对照用户自做。四路齐后对账进P1。
