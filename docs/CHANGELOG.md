# Changelog

All notable changes will be documented here.
Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Versioning: [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [5.30.2] - 2026-12-31

### Fixed
- **编辑态表格仍有一处叠字（v5.30.1 残留）**：当溢出单元格以中文全角右括号 `）` 结尾（如「严禁硬编码）」）时，CoreText 会吞掉紧随其后的空格上的大 `.kern`，整列约 200pt 的留白消失，后续列左移压到前一列上，表现为「100% 全自动」叠在「HTTP 标准接口直连」上。现在把列尾留白落到隐藏管道符上，并把相邻单元格在同一管道符上的留白累加，避开 CJK 标点与空格的 kerning 规则；回归测试 `cjkClosingParenKeepsColumnsAligned` 覆盖该形状。

## [5.30.1] - 2026-12-31

### Fixed
- **编辑态表格错位、叠字**：表格列宽此前按旧可用宽度与 `.kern` 留白烘焙进 TextKit 2 布局；窗口拖窄 / 开关侧栏 / 缩放 / 恢复窗口后，行宽超过容器，TextKit 2 强制折行，后续列压在同一行文字上。现在 `updateContentInset` 按真实可用宽度检测变化并在下一 run-loop 合并重排，`updateContentWidths` 固定视口锚点后重排脏表格与图片块；拖动窗口期间 30Hz 合并，避免卡顿。
- **单元格对齐与多余空格**：对齐留白只在 `2 * cellHPad` 的 gutter 外分配；换行单元格 scratch layout 去掉源空格并校正 `charStart`；源中的多余空格用 `hiddenFont` 隐藏，不再撑出列宽。
- 阅读视图与 Quick Look 同步应用宽度重排规则。

### Added
- **表格铺满窗口**：宽窗口下表格不再缩在居中的正文列里反复换行；正文仍保持舒适的 `maxContentWidthPoints` 居中，正文居中改由段落缩进实现，text container 保持全宽。图片、公式与 overlay 仍按正文列宽排版，不跟随表格撑大。
- 外观设置新增「表格铺满窗口」开关（默认开启）；阅读模式 HTML 导出通过 `.table-wrap` 的 `--table-breakout` 负边距实现同样的破格效果。

## [5.29.1] - 2026-09-14

### Fixed
- **v5.29.0 装上后 macOS 报「Edmund.app 已损坏，无法打开」——字体被写进了签名之后才成型的包里。**

  用户装 v5.29.0 后 App 根本起不来，**所以这次没有崩溃报告可读**。我把已发布的 DMG 解开（按 APFS 目录记录逐层枚举 + `CodeSignature/CodeResources` 逐条核对），和 v5.28.1（用户实测**能装、能开**的那版）做了逐项对照。

  **「已损坏」不是下载坏了，是签名与字节不符。** `_CodeSignature/CodeResources` 是 `codesign` 运行时对整包做的**快照**。v5.28.1 的顺序是「先签名、再把资源包拷进 app 根」——那一步写在 `Contents/` 之外，签名描述的子树没被动过；v5.29.0 把同一份拷贝放进了 `Contents/Resources/`，于是**在已封存的子树里写入了新字节**，封存清单描述的文件不再与磁盘一致。Gatekeeper 在启动前校验并直接拒绝启动：连「仍要打开」都没有入口。实测里 `codesign --verify`（连非严格模式）都会报 `unsealed contents present in the bundle root`。

  **字体的摆放位置本身是对的**，v5.29.0 的 `Contents/Resources/SwiftMath_SwiftMath.bundle/Contents/Resources/mathFonts.bundle/…` 正是 `url(forResource:)` 会读的那一条路径（资源包带 `Contents/Info.plist` ⇒ 版本 2 Contents bundle ⇒ 搜索自己的 `Contents/Resources`）。所以这次**只修打包顺序与位置**，不动 SwiftMath 侧的解析。

  **修法：**

  - `scripts/build-app.sh`
    - 把资源包的拷贝**移到 `codesign` 之前**，且**只放进 `Contents/Resources`**。app 根不再是落点：`codesign` 不接受 app 根下的游离项（严格与非严格都会报 `unsealed contents present in the bundle root`），写在那里同样会让 App 起不来。
    - 校验同步收紧：断言 `.app` 的 `Contents/Resources` 与 appex 的 `Contents/Resources` 里那份 `Contents/Resources/mathFonts.bundle/latinmodern-math.otf` 确实存在，并断言 **app 根没有**任何字体包。
  - `.github/workflows/release.yml`：新增**发布门禁** —— 真实挂载产物 DMG，跑 `codesign --verify --strict`（这次必须整体通过），再断言两处载荷路径与「app 根无游离项」。**v5.29.0 会在这一步直接失败**；这个形状（能构建、能发布、装上去打不开）此前整条流水线没有任何一处能发现。
  - 回归测试：`nothingIsStagedAfterSealing`（封存后不得再写）、`nothingIsStagedAtTheAppRoot`（app 根不得有游离项）、`payloadIsMirroredIntoTheContentsBundle`（载荷必须在 `Contents/Resources` 下，因为那才是查找会读的位置）。
  - 文档与 skills 里「封存后再拷资源包属预期、`codesign --verify` 抱怨可忽略」的说法全部改掉 —— 正是这条建议造就了那个打不开的版本。

  **边界（如实说明）**：仍然是 ad-hoc 签名 + 未公证，首次打开仍需过 Gatekeeper 的「未验证开发者」那一关（右键打开 / 系统设置里「仍要打开」，README 已写）。本次修掉的是**另一件事**：「已损坏」= 系统认为包被篡改，与「未验证开发者」是两条不同路径，前者连「仍要打开」都没有入口。

## [5.29.0] - 2026-09-14

### Fixed
- **打开含 `$…$` 的 md 文件仍然闪退（EXC_BREAKPOINT / SIGTRAP）——v5.28.1 的守卫没拦住，这次是打包层把字体放错了目录。**

  v5.28.1 在调用 SwiftMath 之前加了 `MathFonts.isAvailable` 守卫，用户实测**照样闪退**，且栈与 v5.27.0 逐帧一致：

  ```
  specialized static MTFont.fontBundle.getter
    ← MTFont.__allocating_init(fontWithName:size:)
    ← MTFontManager.font(withName:size:)
    ← MTMathImage.init(latex:fontSize:textColor:labelMode:)
    ← SwiftMathRenderer.render(…)
  ```

  **崩溃报告里有一条决定性证据**：`MTMathImage.init` 位于栈的第 3 帧。若 `MathFonts.isAvailable == false`，`SwiftMathRenderer.render` 会在 `guard` 处 `return nil`，**永远到不了** `MTMathImage.init`。它到了，说明守卫**放行了**——而 `MTFont.fontBundle` 仍然 trap。

  也就是说，问题有两层，v5.28.1 两层各修错了一半：

  1. **两套查找问的不是同一个问题**。`MathFonts` 探的位置比 SwiftMath 的 `Bundle.module` 宽（可执行文件旁、工作目录、`.build/<config>`），还额外接受 `mathFonts.bundle` / `SwiftMath.bundle` 这些 `Bundle.module` 从不会生成的名字。于是存在“`MathFonts` 说有、SwiftMath 找没有”的布局 → 守卫放行 → 撞 trap。

  2. **打包层把字体放到了一个 Foundation 不会去搜的目录**——这是本次的真正根因，也是为什么换了三版修法都没好。

  **真根因（本次定死）**：`build-app.sh` 为了让资源包成为**合法 bundle**，会给它补 `Contents/Info.plist`。而 CoreFoundation 正是**用目录名来判定 bundle 的版本**——`_CFBundleGetBundleVersionForURL` 扫描目录里有哪些名字，且分支顺序是有意的：

  ```
  else {                      // 非 framework
      if (foundSupportFiles2) localVersion = 2;   // 有 Contents  → 版本 2
      else if (foundResources) localVersion = 0;  // 有 Resources → 版本 0
      …
  }
  ```

  一个资源包一旦同时有 `Contents/`，就会被判为**版本 2 的“现代 Contents bundle”**，其资源目录是 `<bundle>/Contents/Resources`，**不再是 bundle 根**。而 SwiftMath 的 `.copy("mathFonts.bundle")` 把字体放在 `<bundle>/mathFonts.bundle/…`（根目录）。于是：

  ```swift
  Bundle.module.url(forResource: "mathFonts", withExtension: "bundle")!   // → nil
  ```

  nil 被外面那层 `!` 接收 → `SIGTRAP`。**补 `Info.plist` 治好了“非法 bundle”那一个 trap，同时造出了“资源目录变了”这第二个 trap。** v5.27.0（包没拷到根）和 v5.28.1（包合法但资源目录变了）崩在同一个地方，原因不同。

  **修复**：

  - `scripts/build-app.sh`：打包资源包时，把 `.copy` 的载荷**同时镜像到 `<bundle>/Contents/Resources/` 下**。两种判定都能命中——扁平布局继续服务 `swift run` / `swift test` 和 `Bundle.module` 的生成访问器，镜像布局服务 `Bundle(path:)` 打开的 Contents bundle。校验也改成断言**真正会被搜到的那个副本**存在（此前只断言“某个 .otf 在某处”，这正是它漏掉本次 bug 的原因）。
  - `MathFonts`（`Sources/EdmundRender/Math/MathFonts.swift`）：探测规则**收窄到与 `Bundle.module` 完全一致**——同一个包名（`SwiftMath_SwiftMath.bundle`）、同样两个根（`Bundle.main.resourceURL` → `Bundle.main.bundleURL`），并**用同一个 Foundation 调用**（`Bundle(path:)` + `url(forResource:"mathFonts", withExtension:"bundle")`）去问，而不是自己沿目录树猜。删掉全部额外位置与别名。找不到 = `isAvailable == false` = 正常降级，`render` 在触碰任何 SwiftMath 类型之前就返回。
  - 测试：新增“Contents bundle 的载荷必须在 `Contents/Resources` 下才可见”的回归测试（用真实 fixture 复现 nil → trap 的形状）、“探测只认 `Bundle.module` 会认的那个包名”、“每个探测根都是 `Bundle.module` 会搜的根”；并把旧测试里“必须探得比 Bundle.module 多”的断言反过来。

  **诚实说明**：不加第二道防线。`SIGTRAP` 捕不到，跑在它之后的代码都不是安全网；“先试渲染一次”的探针要构造 `MTMathImage`，即**恰好是那个会死的调用**。唯一的保证是让打包、`MathFonts`、SwiftMath 三者指向同一个目录，本版把这三者对齐了。

  开销：渲染路径**零新增**。字体目录在首次使用时解析一次并缓存（两个候选、两次 `Bundle` 查询），此后渲染只走缓存；`Bundle.main` 的查询不触磁盘遍历。打包脚本只在构建期多一次 `cp`。

## [5.28.0] - 2026-09-14

### Fixed
- **打开含 `$…$` 的 md 文件直接闪退（EXC_BREAKPOINT / SIGTRAP）**。崩溃栈是确定性的，一路指向数学字体：

  ```
  specialized static MTFont.fontBundle.getter
    ← MTFont.__allocating_init(fontWithName:size:)
    ← MTFontManager.font(withName:size:)
    ← MTMathImage.init(latex:fontSize:textColor:labelMode:)
    ← SwiftMathRenderer.render(latex:displayMode:pointSize:color:)
    ← MathRendering.render(…)
    ← EditorTextView.mathOverlay(latex:display:fontSize:)
    ← EditorTextView.styleBlock(_:cursorPosition:hideComments:)
    ← EditorTextView.restyleBlock(_:cursorInBlock:)   ← 主线程渐进式重排
  ```

  也就是说：只要文档里出现一个行内公式，重排到那一个 block 时进程就没了——而且是在主线程的 `com.apple.main-thread` 上，没有任何可捕获的机会。

  **根因**：SwiftMath 用 Foundation 自动生成的 `Bundle.module` 访问器去取随包的 OpenType 数学字体：

  ```swift
  static var fontBundle: Bundle {
      Bundle(url: Bundle.module.url(forResource: "mathFonts", withExtension: "bundle")!)!
  }
  ```

  `Bundle.module` 生成的访问器在**找不到**编进二进制的那个资源包、或者那个包不是合法 bundle（没有 `Info.plist`，`bundleIdentifier == nil`）时，走的是一条 **assert 路径** —— `EXC_BREAKPOINT` / `SIGTRAP`，不是可捕获的错误。SwiftMath 在这条链路上每一层都是强制解包或 `fatalError`（`MTFont.fontBundle` 的双重 `!`、`BundleManager.onDemandRegistration` 的 `fatalError("…ondemand loading failed")`），所以从调用方**无法**把它变安全。而 app 侧一直以来的"保障"只是"`build-app.sh` 把 `*.bundle` 拷到 `.app` 根目录"——这对正规安装成立，对 Quick Look 扩展进程、测试进程、被移动/重打包的安装都不成立。

  **修复**：不再依赖那套访问器，把"字体够不够"变成一个**可恢复条件**：

  - 新增 `MathFonts`（`Sources/EdmundRender/Math/MathFonts.swift`）：自己解析字体目录——`Bundle.main.resourceURL` → `Bundle.main.bundleURL` → **可执行文件所在目录**（`swift run` / `swift test` 把资源包建在这里）→ `CNB_BUILD_PATH`；不使用 `Bundle.module`，没有任何强制解包，两种布局（SwiftPM `.copy` 的扁平布局、合法 bundle 的 `Contents/Resources`）都探。找不到就是 `nil`，不 trap。
  - `SwiftMathRenderer`：`isReady` 从恒 `true` 改为 `MathFonts.isAvailable`，`render` 在**碰任何 SwiftMath 类型之前**先 `guard MathFonts.isAvailable else { return nil }`。
  - `MathRendering`：新增 `UnicodeMathRenderer` 作为最后一级兜底，并把 `render` 改成按质量顺序遍历引擎（alternate → SwiftMath → Unicode，跳过未就绪的）。`UnicodeMathRenderer` 不做排版，只把 LaTeX 压成可读文本（`lpha`→`α`、`rac{a}{b}`→`(a)/(b)`、`\sqrt{x}`→`√x`），用 Asana Math（同为 OpenType MATH 字体）以系统字体绘制，并按字体自身度量给出 ascent/descent。**非空输入永不返回 `nil`** ——文档里的公式要么是排版好的、要么是可读的，不会是空洞，更不会是崩溃。
  - 打包（`build-app.sh`）：资源包在 `Contents/Resources`（app 的签名覆盖范围内，也是 appex 的 `Bundle.main.resourceURL`）和 `.app` 根目录（SwiftMath 自己访问器的历史布局）**都**放一份；Quick Look appex 也拿到 SwiftMath 字体；并且**校验 `latinmodern-math.otf` 真的在里面**——只检查"bundle 目录存在"会被语法定义包满足，这正是"看起来生效、其实一个数学字体都没发"的那类问题。
  - 新增 `MathRendering.isDegraded`，供 UI 在"公式是近似显示、不是排版"时提示一次。

### 测试
- 新增 `MathFontAvailabilityTests`：字体目录在本进程可解析、解析结果里确实有 `.otf` + 数学表 `.plist`、`isReady` 跟随可用性、`UnicodeMathRenderer` 的符号替换 / 结构命令 / 未知命令兜底 / 度量自洽（`ascent + descent == 图片高度`）、引擎回退链在"alternate 失败 + SwiftMath 失败"时仍给出图像、`isDegraded` 一致。
- 新增 `MathCrashRegressionTests`：一个只有载荷、没有 `Info.plist` 的 `mathFonts.bundle` 目录**没有 `bundleIdentifier`**（`Bundle.module` trap 的正是这个前置条件），以及 `EdmundRender` 全目录**不得出现 `Bundle.module`**——把崩溃的形态本身锁进测试，而不只是锁"我们没再调用它"。
- `QuickLookPackagingTests` 新增 `MathFontPackagingTests`：字体同时进 `Contents/Resources` 与 `.app` 根、打包脚本校验 `.otf` 并能在缺失时出警告、appex 也拿到字体、字体解析不走 `Bundle.module`。

### Changed
- 版本 `5.27.0` → `5.28.0`（`CFBundleVersion` `5270` → `5280`）。
- 数学渲染链路的注释统一改用 doxygen 风格（`///`），`render` 的返回语义、`MathFonts` 的候选顺序与降级策略都写进代码注释。

## [5.27.0] - 2026-09-12

### Fixed
- **访达按空格预览仍然失败——这次是「扩展根本没跑起来」，不是「渲染慢」（第四次修复）**。前三次都在修渲染链路（不崩、不无限加载、永远给一个完整视图），但 Finder 报的是**另一句话**：

  > 扩展"com.i7t5.edmund.quicklook"在预览此文稿期间失败。

  这句是 Quick Look 说**这个扩展本身没能提供可用预览**，不是「还在加载」。根因有四个，全都出在「扩展是什么」而不是「扩展渲染了什么」：

  - **appex 链接了整个编辑器。** 扩展 target 依赖整个 `EdmundCore` —— TextKit 2 编辑器、扩展宿主、语法高亮、WebKit Read 视图、RaTeX/WASM 数学引擎、SwiftMath 字体 —— 这些预览一个都不用。而扩展是在**按空格的那一刻**被启动的，这些全都要在 appex 进程里 import + 初始化完，第一帧才可能画出来。现在把共享渲染链路拆成两个小模块：`EdmundMarkdown`（解析 + 模型 + HTML 正文，无 AppKit）和 `EdmundRender`（主题 CSS + 数学栅格化 + 图片内联 + 整页组装），扩展只链接这两个，`EdmundCore` 反而依赖它们。数学引擎/字体/编辑器栈不再进入预览进程。
  - **视图从来没被真正布局过。** 上一版返回一个容器，靠 `autoresizingMask` 把尺寸「传」给里面隐藏的 web view —— 但 autoresizing 只在**父视图自身 frame 变化**时触发；宿主如果用 Auto Layout 约束安装这个视图，就永远不会发生。结果容器停在 0×0，web view 也是 0×0，预览没有任何尺寸可画。现在由 `viewDidLayout` / `viewWillAppear` 按宿主实际给的尺寸摆放 web view，并保底一个最小尺寸（宿主给了 0 尺寸时也还能渲染）。
  - **appex 没有 bundle 身份。** 它由 `cp` 拼出来，进程里没有 `CFBundle`，`NSApp.effectiveAppearance` 取的是未绑定进程的默认值 —— 深色模式无从解析。现在构建出的 appex 带 `Info.plist`，预览按 App 自己的规则解析明暗（ColaMD 预设优先，其次浅色/深色选择器，再否则系统），并且扩展二进制用 application-extension 标记链接，让系统真正把它当扩展看待。
  - **扩展跑起了 App 的文档机制。** appex 链接了 App target 的 `Document`，`NSDocumentController` 会用完整文档流程打开被预览的文件 —— 800×520 的窗口、工具栏、侧边栏，全都在预览进程里建出来。现在扩展完全不链接 App target，这套机制根本不存在。
  - **appex 被沙盒化了，而它用的是 WKWebView。** 扩展此前带着 `com.apple.security.app-sandbox` 签名，却只声明了 `files.user-selected.read-only`：在沙盒里 WebKit 自己的 XPC 服务（WebContent / Networking）拿不到需要的授权，页面加载根本起不来，Finder 就报「扩展在预览此文稿期间失败」。宿主 App 本来就没开沙盒（ad-hoc 签名分发），所以扩展也不再沙盒化——它只读 Quick Look 交给它的那一个文件加自身资源，JavaScript 关闭，所有素材内联，本来就不需要网络。

### Changed
- 模块拆分：`EdmundMarkdown`（解析/模型/HTML，无 AppKit）/ `EdmundRender`（主题/数学/图片内联/整页 HTML）/ `EdmundCore`（编辑器）。App 用全部三个，Quick Look 扩展只用前两个。
- Quick Look 扩展版本 `0.4.0` → `0.5.0`（`CFBundleVersion` 11）。
- WKWebView 的 `WKWebViewConfiguration` 改为**首次渲染时**构建（构造它会拉起 WebKit 的 per-process 机制，预览要按空格才启动，不该提前付费）。
- 日志：appex 进程不再需要 App 来配置日志，`Log` 在首次使用时读取与 App 相同的开关（`settings.general.diagnosticLogging`，默认开）。
- 语法定义查找的 bundle 名匹配从 `*EdmundCore.bundle` 放宽到 `*Edmund.bundle`（模块拆分后资源包改名为 `Edmund_EdmundMarkdown.bundle`）。

### 测试
- 新增 `QuickLookPreviewFlowTests`：锁定「扩展只依赖渲染链路、不依赖编辑器」「共享模块不反向依赖」「appex 入口只 import Foundation」「`preparePreviewOfFile` 不 await 任何东西」「web view 按容器真实 bounds 摆放且有最小尺寸」「不经过 `NSDocument`」「appex 标识符 / 扩展点 / principal class 三处一致」「外观翻转会重建页面」。
- `QuickLookPackagingTests` 新增：appex 在签名前拿到 `Info.plist`；扩展二进制带 application-extension 标记与 `_NSExtensionMain` 入口。

## [5.26.0] - 2026-09-12

### Fixed
- **访达按空格预览 `.md` 仍在无限加载（Quick Look 扩展，第三次修复）**。前两轮都修错了地方，这次是真正的根因：
  - **v5.24.0 的「打包层根治」从来没有生效。** `build-app.sh` 确实会为资源包补写合法的 `Contents/Info.plist`，但那行 `cp -R "$bundle" "${APPEX}/Contents/Resources/"` 写在**补 plist 之前**——appex 拿到的是**补 plist 之前的原始目录**，也就是那个「只有 `Syntaxes/`、没有 `Info.plist`」的非法 bundle。补好的 plist 被写进了 `.build` 工件里，而工件早就拷走了。所以崩溃的根因（`Bundle.module` 遇到无标识符 bundle 直接 trap）依然原封不动地随包发出。现在 `cp -R` 移到补 plist + 归位 `Contents/Resources/Syntaxes` **之后**执行，并用回归测试锁死这个**顺序**（只锁"写了 plist"不够——这次就是写了、但白写）。
  - **`preparePreviewOfFile` 不再等待任何东西。** v5.25.0 给「等 web view 加载完成」加了 8 秒超时，但 Quick Look 是**等这个方法返回才结束加载态**的：只要主线程被占住（同步全量重排、资源内联、扩展拿不到激活权限），连那个超时都跑不到，屏幕上就是 Quick Look 自己的无限加载。现在这个方法**不渲染也不等**，直接返回一个**已经完整的视图**——文档，或者一条明确的说明；「还在加载」在这条代码路径上已经不可达。
  - 预览视图改为「一个容器 + 藏在里面的 web view」：容器立刻返回，web view 由自身的加载回调再换上来（只换最新那一次预览，避免连续按空格时上一个文档的回调盖住当前文档）。
  - 传了 `isHidden`、但**尺寸没传下去**：容器的尺寸靠 autoresizing 交给 web view（自动布局下一个没有固有尺寸的 web view 会排成 0×0，什么都没渲染——这种空白任何回调都救不回来）。
  - 加载确实失败时，预览里显示原因，而不是一片空白。
- **Quick Look 扩展不再生成、也不再抢占一个 Edmund 主窗口**。扩展链接了 `EdmundCore`，而 `NSDocumentController` 打开被预览文件时走的是完整文档流程：会造出 `800×520`、带工具栏和侧边栏的真窗口，`isRestorable = true`，还会 `window.center()`。`NSDocumentController` 打开文档时会把窗口提到最前，于是扩展举着一个真窗口去抢激活——而它该填的预览面板还在等。现在扩展进程里**不居中、不进可恢复集合**（用 bundle 标识符后缀 `.quicklook` 判断，和打包用的 `com.i7t5.edmund.quicklook` 对齐）。
- **预览的明暗不再靠猜**：扩展从不拥有一个会继承外观的窗口，所以它自己按 App 的规则解析外观（ColaMD 预设优先于浅色/深色选择器，否则 `settings.appearance.mode`，认不出就跟随系统）。之前 `effectiveAppearance` 在 appex 里读到的是进程默认值，深色模式会渲染出一张白页。

### Changed
- Quick Look 扩展版本 `0.3.1` → `0.4.0`（`CFBundleVersion` 10）。

### 测试
- 新增 `QuickLookPreviewFlowTests`：锁定「`preparePreviewOfFile` 不 await 任何需要先完成的东西」「返回的是容器而不是 web view」「web view 由容器给尺寸」「加载失败要有可见原因」「扩展进程不居中外加不进入可恢复集合」「外观键与 `AppSettings` 一致」。
- 新增 `QuickLookPackagingTests.packagingCopiesAfterMakingBundlesLegal`：锁定 appex 的 `cp -R` 在补 plist **之后**执行（此测试在旧脚本上会 FAIL，已实测）。

## [5.25.0] - 2026-09-12

### Fixed
- **访达按空格预览 `.md` 一直转圈加载（Quick Look 扩展）**：v5.24.0 修掉了崩溃，但预览仍然出不来内容。根因是 Quick Look **要等 `preparePreviewOfFile` 返回才结束加载态**，而它当时 `await` 的是 web view 的「加载完成」回调，**没有超时、也没有失败路径**——只要渲染没跑完（或干脆没开始），预览就永远停在加载中，而且不留任何线索。现在：
  - 渲染等待加**超时兜底**（8s），超时/失败都会**在预览里显示明确提示**，而不是无限转圈。
  - `ReadModeWebView` 补上 `didFail` / `didFailProvisionalNavigation` 回调——原来加载失败**不会**触发任何回调，谁等谁卡死；现在失败也走完成通道并标记 `lastLoadFailed`。
  - 每一步（读文件、渲染、图片权限探测、结果）都写入 `~/.edmund/logs/edmund-<日期>.log`，扩展启动时自动接上这个日志目录——以前扩展只走 `os_log`，用户无法提供、我们也无法诊断。
- **预览里的本地图片（Quick Look 沙盒）**：预览扩展是沙盒的，只有被预览文件本身的读权限，**同目录的图片读不到**。以前会把每张图都渲染成「Image not found」占位图标——一个装满警告图标的页面看起来就像「预览坏了」。现在扩展**先探测**目录读权限，读不到时用**作者写的 alt 文本**占位（没有 alt 就用路径），预览仍然是一份能读的文档。
  - 同时新增 `ImageLoadFailure.notReadable`（「No permission to read image」），把「没权限读」和「文件不存在」区分开——这两种情况的原因和解决办法完全不同。App 内（非沙盒）行为不变，真实缺失的图片仍然照旧报错。

### Fixed（构建与测试）
- **v5.24.0 实际上从未编译通过**：`NSDocument.fileURL` 不是 main-actor 隔离的（AppKit 在读文件的线程上赋值），而 v5.24.0 的 setter 直接调用了 `windowControllers` / `refreshSidebar()` / 工具栏按钮——编译报错，两个 v5.24.0 tag 的 CI 都红、Release 也是死在 `Build app bundle`。现在改为 `Task { @MainActor }` 跳转后再刷新，并在那里用 `hasWindow` 守卫（和为 `NSDocument` 补上的 `hasWindow`，它本身没有 `isWindowLoaded`）。
- 语法定义查找**不再假定资源包名字**：SwiftPM 按包名+目标名生成 `Edmund_EdmundCore.bundle`，而 QuickLook appex 是手工组装的，历史上出现过 `EdmundCore_EdmundCore.bundle`。只找一个拼写会让另一处**静默失败**（预览就是这么丢掉语法定义的）。现在匹配任意 `*EdmundCore.bundle`，并且打包脚本给它**同时**保留扁平 `Syntaxes/` 与 `Contents/Resources/Syntaxes`（原来用 `mv`，会把 `Bundle.module` 依赖的扁平布局移走）。
- 打包日志会打印每个资源包的名字（`· resource bundle: …`），不再只有「加了 Info.plist」那一行。
- 测试：`LogTests` 的「Disabled: writes nothing」改为断言**自己那两行**没有出现（写日志是异步入队的，断言「文件不存在」会被并行测试写入的当天文件误伤）；预览资产测试只看页面 **body**，不再被样式表里同名 CSS 规则干扰。

### Changed
- `RenderOutcome.lastRunUsedFallbacks`（public）暴露「最近一次渲染是否用过可见兜底」（数学栅格化失败、图片被替换等）。Quick Look 用它决定是否在预览里给出提示；App 的编辑/阅读/导出路径不受影响。

## [5.24.0] - 2026-09-12

> 复核（第一版发布构建失败后修订）：应用 0017 时复读了新增的 `fileURL` 钩子——`fileURL` 是在**读取（打开文件）阶段**就被赋值的，那时 `makeWindowControllers` 还没建出视图树，`fileSidebar` 仍是 nil，直接刷新会踩隐式解包。现改为**用 setter 把赋值本身也挡住**（`get { super.fileURL }` + 在 `set` 里先写 `super` 再判断 `windowControllers.first?.window`），`refreshSidebar()` 同样加守卫（句柄没建出来时 `windowControllers.first?.window` 本身是 nil，没有 IB 隐式解包风险）。打开路径依旧不碰任何视图，读盘后的首次刷新由窗口创建与 `showWindows()` 负责。另把 `scripts/build-app.sh` 的 `swift build ... | tail -3` 改成构建失败时打印完整日志——第一版正是因为它只留 `exit code 1`、看不到编译错误才多绕了一圈。

### Fixed
- **访达按空格预览 `.md` 必然崩溃（QuickLook 扩展）**：Quick Look 扩展里随包分发的资源包 `Edmund_EdmundCore.bundle`（`.copy("Resources/Syntaxes")` 的产物）**只有 `Syntaxes/` 文件夹、没有 `Contents/Info.plist`**，因此不是合法 bundle。Foundation 生成的 `Bundle.module` 访问器在 macOS 上遇到无标识符的 bundle 会**直接 trap**（`fatalError` → EXC_BREAKPOINT / SIGTRAP，不是可捕获的错误）。扩展第一次进入 `SyntaxDefinitionStore.reload()` → `Bundle.module` 就命中该断言：预览显示不出来（退回通用图标）、写一份崩溃报告、quicklookd 重启一次；连续浏览一批 md 就表现为崩溃成簇（issue #8，17 次）。修复分两层：
  - **打包层（根治）**：`scripts/build-app.sh` 现在给 appex 内每个 SwiftPM 资源包补齐 `Contents/Info.plist`（合法的 `BNDL` bundle），并在包内把 `.copy` 平铺的 `Syntaxes/` 归位到 `Contents/Resources/Syntaxes`，使 `Bundle.module` 能正常解析。
  - **代码层（防御）**：`SyntaxDefinitionStore` 不再直接依赖会 trap 的 `Bundle.module`——改为先按「可执行文件旁边 / `Bundle.main` 资源目录」显式查找 `Syntaxes/*.json`，仅在显式查找落空、且 `Bundle.module` 的包确实合法（有 bundle 标识符）时才回退调用它。这样即便某个包被打包坏，也只是**退化为无语法高亮**，绝不崩溃。
- 顺带把 Quick Look 扩展的版本从 `0.2.1` 提到 `0.3.0`（`CFBundleVersion` 8）——之前它一直停留在旧版本号，正是「插件没跟着主程序更新」的表征。

### Added
- **工具栏「打开文件所在目录」按钮**：主程序工具栏新增一个固定在右侧的按钮（`folder` 图标），一键在访达中打开当前 md 文件所在目录并选中该文件（`NSWorkspace.activateFileViewerSelecting`）。未保存的文档没有磁盘位置，此时按钮自动置灰并给出提示。该按钮同样出现在「自定义工具栏…」面板里，可自由拖拽增删。

### 秒开 / 轻量化保证
- 工具栏仅多一个按钮，复用既有按钮构造路径，无常驻开销，不碰打开 / 保存路径。
- 语法定义的资源查找只在 `reload()`（初始化 / 用户改设置）时跑一次，路径候选最多 4 个目录，代价可忽略。
- 「打开所在目录」的按钮状态 / 侧边栏刷新统一挂在 `fileURL` 的 `didSet` 上，并加了 `isWindowLoaded` 守卫：**读取（打开文件）时窗口尚未创建，直接返回**，所以打开路径上一个视图都不会碰，秒开契约不受影响。

## [5.22.0] - 2026-08-14

### Fixed
- **多列表格最后几列仍重叠（真正根治）**：v5.21.0 只处理了 `distributeColumnWidths` 的 `minWidth` 下限超限问题，但实测在**宽窗口 + 居中阅读列**（编辑器把文本限制在 `maxContentWidth` 的居中列内）下，表格列宽仍按 `availableContentWidth`（容器宽度）计算，而 TextKit **实际把表格行折行的宽度**比 `availableContentWidth` 窄一个 `firstLineHeadIndent`（= `cellHPad`，表格行段落的首行缩进）——所以列宽算得偏宽，表格行仍被 TextKit 强制折行，折行后隐藏字符与按列 `x` 单独绘制的换行单元格叠在一起，**最后两列（乃至后几列）文字/边框重叠**。
- **修复**：表格列宽预算再减去 `firstLineHeadIndent`，让列宽分配反映 TextKit 的真实折行宽度，表格行不再被强制折行；超宽单元格仍走 `.tableCellWraps` 换行绘制。
- 参考了上游原作者在 `I7T5/Edmund#258`（表格单元格错位）的思路，并补上了它未覆盖的「宽窗口 + 居中阅读列」场景。

### 秒开 / 轻量化保证
- 改动只在表格渲染时多做一次减法，不引入定时器 / 监听 / 索引 / 网络 / 常驻资源，不碰打开 / 保存路径。

## [5.21.0] - 2026-08-14

### Fixed
- **多列表格最后几列重叠**：当表格列数较多、列很宽或窗口较窄时，`distributeColumnWidths` 给每列设的 `minWidth` 下限会把所有“超平均份额”的列一起抬到 `minWidth`，使**所有列的总宽超过可用行宽**。表格行本身是单个段落，TextKit 2 在容器边缘强制折行，折行后第二行从容器左缘重新排布，与按列 `x` 单独绘制的超宽单元格换行内容叠在一起 → 表现为**最后两列（乃至后几列）文字/边框重叠**。
- **修复**：`distributeColumnWidths` 计算完分布后校验总宽，若超过可用宽度，把被 `minWidth` 下限抬高的列回落到 `perOverShare`，保证**总宽始终 ≤ 可用行宽**；超宽单元格继续走 `.tableCellWraps` 换行绘制。当 `perOverShare >= minWidth`（绝大多数正常情况）行为与之前完全一致，无回归。

### 秒开 / 轻量化保证
- 改动只在表格渲染时多做一次总宽求和与比较，不引入定时器 / 监听 / 索引 / 网络 / 常驻资源，不碰打开 / 保存路径。

## [5.20.0] - 2026-08-12

### Changed / Removed
- **移除「截图 / 剪贴板粘贴图片」功能**：经过 0007–0012 六次补丁反复根治，截图粘贴在微信 / 部分系统截图上依旧不可靠，且带来「粘贴无反应」的负面体验。现彻底移除粘贴图片逻辑（约 500 行），`paste(_:)` 恢复为**纯文本粘贴**（剪贴板有非空文本就按编辑管线插入，否则回退系统默认粘贴）。**拖放图片 / 文件插入功能完全保留**（从 Finder 拖图/文件进编辑器仍自动插入 `![](…)` / `[name](path)` 引用）。

### 秒开 / 轻量化保证
- 改动只减少粘贴路径代码，不引入任何新开销；拖放图片仍走原有路径，保持秒开 / 轻量化。

## [5.19.0] - 2026-08-12


### Fixed
- **未保存文档粘贴图片仍不插入（根治）**：v5.18.0 把自动保存后的重试监听改成了「同时监听带点与不带点的通知名」，但实测发现**新版 macOS 的完成回调式保存（`save(to:ofType:for:completionHandler:)`）根本不再发出 `NSDocumentDidSaveNotification`**（本机 macOS 26 实测：保存成功、`fileURL` 已设置，但 object=doc 的通知一个都不发）——所以 pending 的图片粘贴依然永远不会被重试。修复：改为**监听文档 `fileURL` 的 KVO**——保存落地时 `fileURL` 必然变为非空且 KVO 实测可靠触发，保存完成即自动补插图片；原通知监听保留作兜底（兼容仍会发通知的旧系统）；同时在编辑器销毁时清理观察者，取消保存也不会悬挂泄漏。
- **微信截图粘贴仍无反应（补全剩余剪贴板格式）**：v5.18.0 已覆盖 PNG/TIFF/私有 UTI 等数据型剪贴板，仍「无反应」的两种场景现已补齐：
  1. **文件承诺（file promise）**：微信 / 企业微信等工具把截图以 promise 形式放上剪贴板（无数据、无字符串、无 URL），旧代码 `data(forType:)` 全部取不到 → 落到默认粘贴渲染成空白 = 「无反应」。修复：严格识别真实文件承诺（需携带 promise 记账类型，避免误判），用 `NSFilePromiseReceiver` 物化后正常保存并插入 `![](...)`；5 秒未完成会弹窗提示，不再静默。
  2. **纯文本即图片路径 / `file://` URL**：部分工具只把图片的绝对路径作为纯文本复制（无数据、无 fileURL 类型），旧代码会把路径当文字插入。修复：识别为图片文件后直接按图片保存插入。
- 顺带支持 `com.apple.pasteboard.promised-file-url` 类型的图片 URL；每次粘贴判定失败都会写入日志（`~/.edmund/logs`），便于继续定位问题。

### 秒开 / 轻量化保证
- 所有改动仍只在「粘贴那一刻」触发一次，不引入定时器 / 常驻监听（promise 物化仅在遇到真实文件承诺时发生，且仅这一次）、不碰打开 / 保存路径。

## [5.18.0] - 2026-08-12

### Fixed
- **微信截图粘贴仍无反应 / 系统截图未保存文档图片仍不插入**（根治两处遗留问题）：
  1. **微信 / 部分截图工具私有 UTI 仍识别不出图**：上一版新增 `NSImage(pasteboard:)` 兜底，但很多工具的私有 UTI 连 `NSImage(pasteboard:)` 也无法稳定解码（或其 `tiffRepresentation` 为 nil），导致 `pasteImageIfPresent` 判否 → 最终什么都不插入。修复：新增 `firstImageDataFromAnyType`——**遍历剪贴板全部类型**，直接取每个类型的原始字节并尝试解码（命中 PNG/JPEG 签名或可被 `NSImage(data:)` 解码即采用），把任意私有 UTI 下的图片字节都捞出来；同时新增 `imagePNGData`——不再假设 `NSImage` 一定有 `tiffRepresentation`，而是**直接遍历其自身 representations** 逐一转 PNG，double 兜底，任何 AppKit 能读的剪贴板图都能落盘插入。
  2. **未保存文档自动保存后图片仍不插入**：根因是自动保存重试监听用了**错误的通知名** `"NSDocumentDidSaveNotification"`（少一个点）。AppKit 的 NSDocument 保存通知实际以带点的字符串 `"NSDocument.didSaveNotification"` 发出（Swift SDK 未暴露 `NSDocument.didSaveNotification` 静态成员），导致保存完成后回调 `documentDidSave` 永不触发，pending 的图片粘贴从未重试。修复：**同时监听带点与不带点两种拼写**，无论 AppKit 版本用哪种名字都能命中；且回调是幂等的（先置空 `pendingImagePaste` 再处理），重复触发也只会插入一次。现在新建文档 → 截图 → ⌘V → 自动弹保存面板 → 保存后图片自动插入并写入 `images/`。

### 秒开 / 轻量化保证
- 所有改动仍只在“粘贴那一刻”触发一次（遍历剪贴板类型 / 转一次 PNG），不引入定时器 / 监听 / 索引 / 网络 / 常驻资源，完全不碰打开 / 保存路径。

## [5.17.0] - 2026-08-12

### Fixed
- **截图 / 微信截图粘贴仍空白**：上一版加固了 PNG 重编码失败的兜底，但用户实测微信截图 / 部分系统截图仍空白。根因是这些工具把图片注册在**私有 UTI** 上，`pasteboard.data(forType:)` 对常见的 `.png/.tiff/.public.jpeg/.public.image` 都取不到数据，导致 `pasteImageIfPresent` 判定“没有图”，最终回退到默认粘贴渲染成空白。修复：新增 `NSImage(pasteboard:)` 兜底检测与重编码（图片检测与取数都加这一最后手段），任何 AppKit 能解码的剪贴板图片都会被保存并插入 `![](...)`，不再静默空白。
- **未保存文档粘贴图片被“请先保存”挡住**：此前在未保存的新文档里粘贴图片只会弹「请先保存文档」，用户保存后仍需再粘贴一次，体验割裂。修复：现在粘贴图片时会**自动保存文档**（新文档弹标准保存面板），保存完成后**自动重试粘贴**，一步到位、图片不丢。
- **按错键的提示音**：按到未绑定任何命令的按键组合时，AppKit 会把它路由到 `noop:` 并由 `NSTextView` 播报警音（“按错键”的哔声）。修复：`doCommand(by:)` 直接吞掉 `noop:`，未绑定按键不再哔声，所有真实编辑命令不受影响。

### 秒开 / 轻量化保证
- 所有改动只在“粘贴那一刻”或“按键那一刻”触发，不引入定时器 / 监听 / 索引 / 网络 / 常驻资源，完全不碰打开 / 保存路径。

## [5.16.0] - 2026-08-12

### Fixed
- **工具栏「Customize Toolbar…」仍然不能拖拽 / 替换 / 增删按钮**：上版只给按钮设了 `minSize/maxSize`，但 macOS 的自定义视图（`view`）toolbar item 在 Customize Toolbar 面板里**还必须有 `image` 才能被拖拽**——只有 `view` 时面板里的条目是「不可拖动的占位」。修复：给每个 `NSToolbarItem`（24 个格式按钮 + 侧边栏 + 视图模式）都补设 `item.image`（与按钮一致的 SF Symbol），面板中即可正常拖拽 / 替换 / 增删。
- **截图 / 微信截图粘贴仍空白**：加固图片粘贴路径，杜绝任何静默空白——
  - 若剪贴板带图但 `NSImage` 解码失败，只要原始字节是合法 PNG/JPEG，仍会原样保存并插入 `![](...)`，不再因解码失败而丢弃；
  - PNG 重编码失败时改为直接保存原始图片字节（用正确的 jpg/png 后缀），不再静默空白；
  - 所有无法处理的图片粘贴都会弹出明确提示（请先保存 / 无法粘贴图片 / 无法保存图片），**绝不回退到会渲染成空白的默认粘贴**。

### 秒开 / 轻量化保证
- 工具栏只是给 item 多设一个 `image`（复用已创建的 SF Symbol），无常驻开销；粘贴加固仍只在粘贴那一刻触发，不碰打开 / 保存路径。
- 不引入定时器 / 监听 / 索引 / 网络 / 常驻资源。

## [5.15.0] - 2026-08-12

### Fixed
- **工具栏「Customize Toolbar…」无法拖拽 / 替换 / 增删按钮**：根因是自定义工具栏按钮（`NSButton`）没有明确尺寸，macOS 把尺寸为 0×0 的自定义视图 toolbar item 视为不可拖动，导致 Customize Toolbar 面板里能看到按钮却拖不到常驻工具栏上，常驻工具栏也无法删减/增加。修复：新增 `configureToolbarButtonSize`，给每个按钮 `sizeToFit()` + 最小尺寸（26×22），并给每个 `NSToolbarItem` 设置与按钮一致的 `minSize`/`maxSize`。现在面板和常驻工具栏的每一项都有真实尺寸，拖拽 / 替换 / 增删全部恢复可用。
- **截图粘贴仍空白**：若剪贴板确实带图但落不了盘（文档未保存 / 写盘失败），旧逻辑会回退到 `super.paste`——NSTextView 把图片当 `NSTextAttachment` 插入，markdown 编辑器渲染成空白占位。现在：新增 `pasteboardContainsImage` 多类型兜底检测（PNG/TIFF/JPEG/public.image/图片文件 URL）；一旦确实是图但无法落盘，不再回退到会变空白的默认粘贴，而是弹明确提示（未保存 →「请先保存文档」；写盘失败 →「无法保存图片」），绝不静默粘贴空白。

### Added
- **轻量版图片拖拽缩放**：编辑模式鼠标悬停在已渲染的图片上，图片右下角出现一个 16×16 的缩放手柄；按住拖动即可按比例调整图片宽度（高度等比），松开把新尺寸写回 Markdown 源（转为 `<img src="…" width="N" height="N">` 标签，阅读模式 / 导出 PDF 已支持）。双击可恢复原始尺寸（重新手动输入或删除 width/height）。

### 秒开 / 轻量化保证
- 图片缩放是事件驱动（hover 才显示手柄、按住拖才计算），平时零定时器 / 零监听 / 零常驻资源。
- 写回只在鼠标抬起那一刻发生一次，走现有 `applyFormattingEdit` 编辑管线（可撤销）。
- 工具栏尺寸只是给已创建按钮设个 frame，无常驻开销。
- 不引入任何定时器 / 监听 / 后台线程 / 网络。

## [5.14.0] - 2026-08-12

### Fixed
- **粘贴图片不再失效 / 粘贴为空**：修复系统截图（⌃⌘⇧4）和微信截图复制后 ⌘V 粘贴图片没触发或粘贴为空的 Bug。根因是剪贴板除了图片数据外，往往还附带一个 `.string`（空字符串或 promised-file 路径），旧逻辑先读文本把它误判成「纯文本粘贴」。现在**图片检测提前到最前面**——先看剪贴板有没有 PNG/TIFF 图片数据，有就粘贴图片；纯文本分支忽略空字符串；并直接读 `pasteboard.data(forType:)` 拿图片字节（不再依赖偶发拿不到图的 `NSImage(pasteboard:)`）。另加兜底：若文档还没保存到磁盘会弹提示「请先保存文档」，避免图片被静默丢弃。

### Added
- **工具栏全面可自定义**：把**几乎全部格式命令（24 个）注册进工具栏的 Customize Toolbar… 自定义库**——粗体、斜体、下划线、删除线、高亮、行内代码、代码块、行内公式、公式块、键盘键、注释、Wiki链接、链接、图片、脚注、标题、项目符号列表、编号列表、待办列表、引用块、分割线、表格、Callout、清除格式。默认工具栏仍保留原来的 6 个常用按钮，其余都在自定义库里，你拖哪个上来就显示哪个。

### 秒开 / 轻量化保证
- 只改编辑路径（粘贴、工具栏自定义库），完全不碰打开 / 保存路径。
- 自定义库只是 24 个 `FormatSpec` 结构体（几百字节、静态初始化一次），**只有真正被拖上工具栏的按钮才在 `itemForItemIdentifier` 里懒加载成 `NSButton`**，不用的永远不创建——零常驻开销。
- 不引入定时器 / 监听 / 索引 / 网络 / 常驻资源。

## [5.13.0] - 2026-08-12

### Added
- **拖放图片 / 文件直接插入引用**：把截图或文件直接拖进编辑器窗口，自动在光标处生成 Markdown 引用——拖**图片**（png/jpg/gif/svg/webp/heic…）插入 `![](相对路径)`（自动算好相对当前文档的路径）；拖 `.md` 或其它文件插入 `[文件名](路径)` 链接；拖纯文本原样插入。
- **粘贴图片自动存盘 + 插入引用**：从剪贴板粘贴一张图片（截图 / 复制的图）时，自动把它以 PNG 写入**文档同目录的 `images/`** 文件夹，并在光标处插入 `![](./images/paste-xxx.png)`。
- **工具栏常用格式按钮**：窗口工具栏新增 6 个图标按钮——**粗体、斜体、代码、标题(H1)、链接、项目符号列表**，点击即对选中文本生效（复用现有格式命令，`target: nil` 沿响应链路由到聚焦编辑器）。

### 秒开 / 轻量化保证
- 只改编辑路径（拖放 / 粘贴 / 工具栏点击），完全不碰打开 / 保存路径。
- 拖放与粘贴图片只在动作发生的**那一刻**同步处理一次；工具栏按钮是纯 UI、点击才触发对应命令。
- 不引入定时器 / 监听 / 索引 / 网络 / 常驻资源，零常驻开销。

## [5.12.0] - 2026-08-12

### Added
- **「清除格式」现在能清除块级标记**：选中标题 / 引用块 / 列表（含待办）里的任意文字，一键清除会把**整行**的块级标记也剥掉——大标题 `#`、引用 `>`、列表 `-` / `*` / `+` / `1.`、待办 `- [ ]` 等全部清成普通段落；支持嵌套/叠加（如 `> # 引言` → 一次清成纯文本）。
- **右键菜单一级入口**：编辑区右键菜单的一级菜单里新增「清除格式」项（位于「全选」分隔线之后），不用再进顶部「格式」菜单；因已注册进 `formattingActions`，阅读模式下自动置灰。

### Changed
- **外部粘贴改为纯文本**：修复从浏览器 / 其它 App 复制长文本粘贴卡十几秒的问题。根因是 `NSTextView` 默认 `paste` 会读取剪贴板最富格式（HTML/RTF/RTFD）并做昂贵的富文本转换，而 Edmund 每次编辑都会 `recomposeDirty` 重新着色、丢弃这些富属性——纯属白做功。现在 `paste` 只读取剪贴板纯文本（`.string`），走正常编辑管线一次性插入，外部粘贴秒贴不再卡。仅当剪贴板无纯文本表示（如纯图片）时才回退默认路径。

### 秒开 / 轻量化保证
- 只改清除格式与粘贴两条编辑路径，完全不碰打开 / 保存路径。
- 清除格式 O(选中行数)，纯本地字符串处理；粘贴反而更快（省掉最昂贵的富文本转换）。
- 不引入定时器 / 监听 / 常驻资源，零常驻开销。

## [5.11.0] - 2026-08-12

### Added
- **编辑模式「清除格式」命令**：在格式菜单的醒目位置（分隔线之后）新增「清除格式」。选中一段文本后点击，一键剥离其中所有内联 Markdown 格式标记，只保留纯文本。支持混合 / 相邻 / 嵌套格式（如 `***nested***` → `nested`），未成对的孤立标记（如 `a * b`、`** unmatched`）保留不动。

  | 标记 | 示例 | 结果 |
  |---|---|---|
  | 粗体 | `**bold**` / `__bold__` | `bold` |
  | 斜体 | `*italic*` / `_italic_` | `italic` |
  | 代码 | `` `code` `` | `code` |
  | 高亮 | `==highlight==` | `highlight` |
  | 删除线 | `~~strike~~` | `strike` |
  | 下划线 | `<u>underline</u>` | `underline` |
  | 键盘 | `<kbd>key</kbd>` | `key` |
  | 公式 | `$math$` | `math` |
  | Wiki 链接 | `[[page]]` | `page` |
  | 链接 | `[text](url)` | `text` |
  | 图片 | `![alt](img.png)` | `alt` |
  | 注释 | `<!-- comment -->` | `comment` |

### 秒开 / 轻量化保证
- 只在**选中文本**上做一次性处理，不碰打开文件路径；固定几组非回溯正则、最多 4 轮，O(选中长度)，与现有格式命令同量级。
- 不引入任何定时器 / 监听 / 常驻资源，菜单命令点一下即完成，零常驻开销。
- 走现有 `applyFormattingEdit` 单步撤销，与其它格式命令一致。
- 阅读模式下该命令自动置灰；打开文件秒开不受任何影响。

## [5.10.0] - 2026-08-12

### Changed
- **左侧文件侧边栏默认不开启**：移除“打开文件自动显示侧边栏”的逻辑。全新启动 / 打开文档默认就是全屏，和该功能出现前完全一致；仅当你通过工具栏按钮或视图菜单主动展开时才显示。
- **右上角工具栏新增侧边栏开关**：在“视图模式”旁新增 `sidebar.left` 按钮，点击展开 / 收起左侧文件侧边栏。按钮高亮（accent 色）= 已展开，灰色 = 收起；点开侧边栏里的文件仍走原有秒开路径，换文件后自动指向新目录。视图 ▸ 侧边栏 菜单仍可用（同一开关）。

### Added
- **大纲加背景（Liquid Glass）+ 字体放大**：大纲展开面板背后新增系统 `NSVisualEffectView`（`.sidebar` material + 圆角），轻量半透明背景，长文档行不再从下方透出与大纲文字叠加；大纲条目字号 12pt → **14pt**、行高 20 → 24，更易读。

### 轻量化保证
- 打开文件不碰秒开路径（默认侧边栏关，打开即原全屏）。
- 侧边栏列目录仅点开后异步后台做，关闭时零 IO。
- 大纲背景 `NSVisualEffectView` 由系统 GPU 硬件加速，仅展开时活动、收起即停。
- 大纲解析仍仅 hover 时扫一次 O(行数)。

## [5.9.0] - 2026-08-12

### Added
- **左侧边栏文件浏览器**：打开一个文件后，侧边栏自动显示该文件所在文件夹里所有 Edmund 能打开的格式（`.md`/`.markdown`/`.mdown`/`.mkd` + 常见纯文本），文件夹在前、文件在后、按名排序；能一层层展开子文件夹（点开才懒加载，海量目录也不卡）；点击文件走与现有完全相同的 `openDocument` 打开路径，秒开不变。通过 **视图 ▸ 侧边栏** 开关，首次打开文件自动显示，手动开关后尊重你的选择。
- **右侧悬浮大纲目录 TOC**：平时只是一条 16pt 透明热区、零绘制零资源；鼠标划过右边缘才滑出大纲。列出 `#`～`######` 标题并按层级缩进（H1 不缩、H2 缩 14pt…），H1/H2 加粗；点击标题直接滚动定位到对应内容；移开鼠标自动收起。

### 秒开 / 轻量化保证
- 打开文件不碰秒开路径（仍是原原生打开流程）；侧边栏列目录在打开完成后再异步后台做，绝不卡在打开那一刻。
- 子文件夹按需懒加载；大纲仅 hover 显示时做一次 O(行数) 标题扫描，隐藏时零开销；点击跳转复用现有滚动能力。

## [5.8.2] - 2026-08-11

### Fixed
- 编辑模式代码块复制按钮位置：根因是 `renderedRect(forBlock:)` 用代码块首行（开 fence 行 ```）的 typographicBounds 计算矩形宽度，fence 行只有三个字符、glyph 范围很窄（约 24pt），按钮右对齐到该窄矩形就落到了面板左上角。现改为按文本容器完整宽度计算，按钮固定贴在代码块**右上角**。
- 代码块插入体验：空行无选中插入时默认只有一行空内容、光标直接落在内容行，打字即第一行代码，无语言标签飘到右上角；选中多行包裹后光标也落在第一行内容。
- 引用块文字垂直居中：`opticalNudge` 从 1.5pt 提升到 3.0pt，中文衬线字体墨迹重心偏移补偿更足，文字不再视觉偏下、真正光学居中。

## [5.8] - 2026-08-11

### Fixed
- 编辑模式代码块圆角：手绘贝塞尔圆角改用标准 kappa 控制点（0.5523·r），之前把控制点放在圆弧端点上会把圆角往外顶成凸起的“钩子”，现在与阅读模式 CSS 的圆润胶囊一致。
- 表格底部间距增大：最后一行的下边距从单元格内边距 1 倍提升到 1.5 倍，闭合表格不再紧贴下方段落。
- 字体与主题联动：在设置里自定义标准字体后，即使启用优雅/新闻纸等带专属衬线字体的主题，用户选择的字体也保持生效，不再被主题默认字体覆盖、也不再出现“切主题字体被重置”的现象；主题字体仅在用户未自定义时作为默认。

## [5.7] - 2026-08-11

### Fixed
- 表格完全闭合：表头行增加顶边框线，之前表格上方没有线、盒子不封闭；每行底线内收 0.5pt 绘制，之前下行斑马纹填充会盖住非斑马行的底线（表现为"行线消失"）；斑马纹不再向下越过底线（之前填充向下多延伸了 verticalPad，看起来像阴影越界）。
- 表格网格线改用主题色（优雅主题的 #d8d3ce 暖灰），默认的 `separatorColor` 太浅在白色背景上几乎看不见，表现为"行线都消失了"。
- 引用块文字垂直居中改为按真实墨迹测量：把引用首行渲染成小位图、扫描笔画实际起止位置来设置首行行高，任意字号/字体下顶部与底部内边距都相等（之前按字形包围盒估算，中文衬线字体的字形盒与真实笔画有偏差，内边距随字号变化且方向会翻转）。

## [5.6] - 2026-08-11

### Fixed
- 编辑模式斜体真正渲染出来：根因是中文无衬线字体（宋体/苹方）没有斜体字面，`NSFontManager` 找不到斜体时就静默返回原字体，导致 `*斜体*` 和 `<i>` 在编辑模式永远显示为正体（阅读模式 WebKit 会自动合成斜体，两边不一致）。现在对没有斜体字面的字体用 12° 斜切矩阵合成斜体（CoreText 矩阵字体，TextKit 2 原生渲染），中文斜体与阅读模式一致。
- 编辑模式引用块多行之间不再出现 15pt 空隙：根因是首行的 topPad 通过向上扩展 fragment 帧实现，TextKit 绘制时会把后续每一行都往下推同样高度，行与行之间裂开一条白缝。现改为抬高首行最小行高，行与行正常紧贴、面板与红条连续闭合。
- 编辑模式行内代码 / 高亮胶囊的位置修正：`enumerateTextSegments` 返回的是容器坐标，而绘制上下文是 fragment 本地坐标，胶囊整体偏下一行高并被渲染表面裁掉，裸段落里的 `` `code` `` 和 `==mark==` 胶囊一直画不出来。现按 fragment 原点换算坐标，胶囊精确落在文字后面（并扩展渲染表面防止内边距被裁）。

## [5.5] - 2026-08-11

### Fixed
- 编辑模式下引用块文字真正垂直居中：根因是 TextKit 渲染表面未覆盖引用块顶部内边距（仅覆盖文字行以上），导致顶部内边距被裁剪掉、视觉上只剩底部内边距、文字偏下。现按完整框体范围（含上下内边距）绘制，上下内边距恢复对称、文字居中。
- 编辑模式下 `<i>/<em>/<b>/<strong>/<del>/<s>/<strike>/<code>` 行内 HTML 标签不再显示为源码，而是与对应 markdown 语法一致地渲染（斜体/加粗/删除线/行内代码胶囊），与 Read 模式的 GFM 原生渲染保持一致。

## [5.3] - 2026-08-11

### Fixed
- 编辑模式下普通段落中的 `==高亮==`、行内代码、`<kbd>` 恢复胶囊背景色：裸段落此前走了普通文本 fragment 不绘制胶囊，现已统一走装饰绘制路径
- 编辑模式下引用块文字垂直居中：修掉了单行引用块被文本末尾空行撑出多余下内边距的问题
- Read 模式 `<kbd>` 不再黑底黑字看不清：背景改为与编辑模式一致的浅色胶囊，并显式指定可读的墨色

## [5.1] - 2026-08-11

- 引用块:红色竖条加粗为 4pt 并贯穿整个引用面板(上下对齐、居中),面板上下内边距保持一致
- 表格:修复超长单元格换行后最后一行被吃掉一半的问题(补齐行高并纳入渲染边界)
- 行内代码:加大背景色内边距,角更圆润,不显得拥挤
- ==高亮标记==:改为带内边距的圆角胶囊底色(原来是紧贴文字的方底)
- 代码块:消除各代码行之间的拼接细横线,保持一整块纯背景色面板

## [0.5.4] - 2026-08-10

- 标题下划线与文字拉开距离(6pt)
- 代码块修复为整块圆角面板(不再每行一个圆角矩形),左右内边距加大到 16pt
- 行内代码改为带内边距(2px 6px)和圆角的胶囊底色,对齐 ColaMD 数值
- 引用块上下内边距加大到 15pt(ColaMD `padding: 15px 20px 15px 25px`)
- 右键菜单全中文(编辑/阅读/在编辑器中显示源码、剪切/复制/粘贴/全选/字体)
- 代码块复制按钮改为浅色底+深色字,在深色代码块上清晰可见

## [0.5.3] - 2026-08-10

- 完整复刻 ColaMD 优雅主题:代码块深色背景+圆角、行内代码底色与内边距、加粗/引用红色、标题下划线、列表点黑色、表格红粗表头线+完全闭合+对齐的斑马纹、单元格内边距加大
- 编辑模式代码块悬停复制按钮
- Read 模式复制按钮升级为 ColaMD 风格(图标+文字+已复制反馈)
- 顶部空白修复:文档首行紧贴顶部,无预留空白带

## [0.5.2] - 2026-08-10

### Fixed
- **No more blank band above the first line**: the typewriter scroll top overscroll
  is gone, so every document opens flush at the top regardless of the typewriter
  setting (previously half a viewport was reserved, which read as a bug).
- **Theme preset now actually applies**: the settings picker wrote one
  UserDefaults key while `EditorTheme.load` read another, so the chosen preset
  silently stayed on System. Unified on a single key.
- **Table edges closed**: left and right borders drawn, so every column is boxed
  like GitHub.

### Added
- **Full ColaMD theme fidelity**: bold text and inline code render in Elegant's
  accent red, blockquotes get the red bar + soft paper fill + muted text, and
  table headers carry the 2px red rule; h1/h2 get ColaMD's hairline underline.
  Applied in both the editor and Read mode.
- **Code-block copy button, ColaMD style**: the Read-mode button is now a
  labeled "复制" pill that flashes "已复制 ✓"; the editor (Edit mode) gained a
  hover copy button on fenced code blocks that copies the code without fences.
- **Chinese UI**: menu bar, Settings panes, About window, toolbar, version
  history, and key-binding conflict messages are translated to Chinese.

## [0.5.1] - 2026-08-10

### Fixed
- **Theme preset key mismatch** (see 0.5.2 — first shipped here).
- **Table edges closed** (see 0.5.2 — first shipped here).

### Added
- **Chinese UI** (see 0.5.2 — first shipped here).
- **Typewriter scroll defaults to off** so documents open without the top blank.

## [0.5.0] - 2026-08-10

### Added
- **ColaMD themes** (Settings ▸ Appearance ▸ Theme): four presets ported from ColaMD — Light, Dark, Elegant (warm paper + Chinese serif) and Newsprint (PT Serif-style paper) — each forcing its own palette in the editor and in Read mode. System keeps the old behaviour.
- **GitHub-style tables**: zebra striping on alternating data rows, bold header, and tabular numerals — in both the editor and Read mode.
- The editor scrolls half a screen past the last line, so the line you are writing is never stuck at the bottom edge of the window (with Typewriter Scroll on, its own centering space covers this).

### Fixed
- Typewriter Scroll now centers the caret on every line, including the first and last ones and in documents shorter than the window — it reserves half a viewport of space at each end while the mode is on.

## [0.4.1] - 2026-08-01

### Fixed
- Min window width was too wide (temp fix)

## [0.4.0] - 2026-08-01

Fixed table misalignment (#251). Added Settings > Extensions and Advanced Math extension. Various UI improvements. 

### Added
- Settings > General > Manage Version History...
- Settings > Extensions
- Advanced Math extension via [RaTeX](https://ratex.lites.dev)

### Changed
- Read mode styling now better aligns with edit mode (header size, line height, callout color and padding)
- Removed document change settings from Settings > General to follow AppKit conventions
- Removed redundant configs from Settings > Edit and reworded some settings

### Fixed
- Table misalignment #251
- Table text alignment in edit mode
- Auto-hide toolbar now works
- Open Recent now populates
- Edmund now actually creates backups when auto-save is off
- Finder services


## [0.3.0] - 2026-07-27

Settings stuff. 

Thanks to @CaliLuke for his first contribution (#236) and for being the first community contributor :D

### Added
- Improved performance (#236 @CaliLuke)
- **(Almost) Full Obsidian-flavored Markdown support**: YAML front matter, `[image|dimension()` (implicit), `^block`, `#tag`, collapsible callout
- **Find and replace** in Apple Notes fashion
- **Settings > Edit**: Hide toolbar, focus mode, detect indentation, show invisible characters, show line numbers, hard-wrap long lines
- **Settings > Syntax**: Toggle Markdown syntax support, add code block syntax
- **Settings > Key Bindings**
- Edit > Find, Spelling & Grammar, Transformations, Speech menus
- Finder services
- `Option+Cmd+I` to open inspector

### Changed
- Misc UI improvements: Numbered lists marker in read mode, thicker thematic break, removed bottom border from edit mode tables, removed inline code color from read mode
- Dark mode readability: Empty checkbox in edit mode, blockquote bars in read mode, table borders in edit mode
- Code block syntax highlighting is now controlled by syntax-based JSON instead of general regex
- Inline math block renders as block in read mode
- Format > Comments now wraps selection in `<!-- selection -->`

### Fixed
- Headers don't render spaces after `#...`
- Indented code block renders as monospace
- Replaced right-click "Font" menu in edit mode with our custom Format > Font menu


## [0.2.1] - 2026-07-17

### Added
- Window menu
- Code block copy button in read mode

### Changed
- Code blocks are now styled by default, similar to blockquotes / callouts
- Math blocks inline are now rendered as a block, instead of inline in `\displaystyle`
- Switching between edit and read mode now preserves viewport
- Lighter background color in dark mode to reduce contrast

### Fixed
- `$$...$$` was not rendering verbatim
- External images glitching and freezing the app
- Switching from read to edit mode waits for edit mode to fully load


## [0.2.0] - 2026-07-13

Full GFM support per the [specs](https://github.github.com/gfm/). Existing implementations better respect GFM specs where applicable. Automatic renumbering of numbered lists. Various editor UX improvements. 

### Added
- GFM elements
  - Setext headings (`Title` underlined by `===`/`---`) render in edit mode
  - Autolinks: bare `www.…`, `http(s)://…`, and email addresses become real links in both modes
  - Indented code blocks
  - HTML elements except for ones [officially disallowed](https://github.github.com/gfm/#disallowed-raw-html-extension-)
  - Reference links
  - Block quote lazy continuation
- Nested styling
  - Headings support all inline styling (not just math)
  - Nested block quote in edit mode
  - Tables support inline styling in edit mode
- Automatic renumbering for numbered list

### Changed
- A `---` line directly under a paragraph is now a setext h2 underline
- Heading delimiter always shows when user is typing on the heading line
- `==highlight==` now follows GFM-style flanking: content can't begin or end with whitespace (`== spaced ==` stays literal)
- Tables rows now have separators
- List continuation no longer adds extra `-` or `- [ ]` if user creates the corresponding list right before the corresponding delimiter. E.g., `- hi |(Enter here)- bye` no longer creates extra `-`.

### Fixed
- Security issues found by GitHub code scanning
- Block quote bar too tall
- Tables
  - Delimiter row cell count differs from the header are not tables in edit mode (GFM Example 203)
  - Backslash-escaped pipes (`\|`) are cell content
  - Content overflow wraps out of cell in edit mode
- ATX heading closing sequence (`# foo ###`) hides
- Newline inserted at a display-math block boundary leaves a stray centered line

## [0.1.4] - 2026-07-09

Various small fixes and improvement and new round of grind at the [delete caret drift](https://github.com/I7T5/Edmund/issues/156). I think it actually worked this time, but don't quote me on it. 

### Added
- `CMD+=`, `CMD+-`, and `CMD+0` to zoom in/out/reset. Also in View menu
- External images rendering in editor
- Block external images setting in Settings > Advanced 

### Changed
- Rename "Source Mode" to "Show Source in Editor" in app and button menu. Removed icon from button menu. 
- Opening an existing file closes the last opened Untitled window with no edit history
- Move Automatic updates to Settings > General
- Apply Settings > Appearance > Max content width to read mode 

### Fixed
- Images have extra bottom padding when editor is not in full screen
- Images do not resize with max content width if the user changes the setting when the app is open
- Tables overflow handled by horizontal scroll
- Callouts have an extra line at the bottom when they are the last element of a file
- Footnotes rendering in edit mode and linking between inline marker and content in read mode
- Math environments `\begin{}...\end{}` padding offset in edit mode
- Math environments `\begin{}...\end{}` rendering in read mode
- Delete caret drift, round 7 ([docs](docs/delete-drift-investigation.md)) [#156](https://github.com/I7T5/Edmund/issues/156)

---

## [0.1.3] — 2026-07-04

### Fixed
- Delete caret drift *with reproduction* ([docs](docs/investigations/delete-drift-investigation.md)) [#156](https://github.com/I7T5/Edmund/issues/156)

---

## [0.1.2] — 2026-07-03

Polishing the editor and trying to have Fable 5 fix all the big bugs while I still have it with me. 

### Changed
- Redo now jumps to where changed text was instead of caret
- Removed old code for identity mapping, etc., using [ponytail](https://github.com/DietrichGebert/ponytail)-review

### Fixed
- Updater [#158](https://github.com/I7T5/Edmund/issues/158)
- Icon display for callouts with custom titles ([docs](docs/investigations/archives/callout-title-wrap-investigation.md))
- Undo/redo viewport glitches from TextKit 2 ([docs](docs/investigations/viewport-glitch-investigation.md))
- Delete caret drift ([docs](docs/investigations/delete-drift-investigation.md)) [#156](https://github.com/I7T5/Edmund/issues/156)

---

## [0.1.1] — 2026-06-29

### Added
- Thematic Break `---`/`***` in the Format menu
- Remember window size: new document windows reopen at the size of the last one.

### Changed
- Max content width is now an absolute physical width (cm / in) with a max-width cap and a cm/in unit toggle. 
- Typewriter Mode renamed to Typewriter Scroll

### Fixed
- Typewriter Scroll no longer jumps the viewport when you click to reposition the caret — it re-centers only while typing.

---

## [0.1.0] — 2026-06-27

First public release.

- **Live WYSIWYG preview** — Typora/Obsidian style
- **GFM support** — bold, italic, strikethrough, tables, task lists, fenced code with syntax highlighting, blockquotes, alerts
- **Extended syntax** — ==highlights==, [[WikiLinks]], `[^footnotes]`, Obsidian-flavored callouts and comments
- **Math** — inline (`$…$`) and display (`$$…$$`) rendering via SwiftMath
- **Native macOS UI** — AppKit editor, SwiftUI settings panel, full Dark Mode support
- **Keyboard-first** — configurable shortcuts, no required mouse interaction
- **Auto-update** — Sparkle 2.x with EdDSA-signed appcast; checks on launch
- **Open source** — Apache 2.0
