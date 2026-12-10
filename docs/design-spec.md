# Razu 设计规范 v2.1

画稿：https://claude.ai/artifact/11Zg1SAHZJ45cFk1ndeQ4o （按页面分轮；第 7 页是用户睡觉期间 Claude 代为决定的部分）
更新：2026-12-10。第 1–6 轮为用户亲选；v2 按用户「偏 iOS 原生、但不要太原生、不要用力过猛」把视觉收敛了一档。

## 0. 总原则：原生骨架，封面点睛
- 骨架全用系统组件：UITabBarController（iOS 26 的 Liquid Glass Tab 栏 + search tab + bottomAccessory 放迷你播放器）、UINavigationController 大标题、UICollectionView list/compositional layout、UIContextMenuInteraction（长按菜单）、UISheetPresentationController、inset grouped 设置表。不要自绘 Tab 栏、导航栏、菜单。
- 跟随系统浅色/深色；深色是主要展示形态，浅色必须同样好看。
- 封面取色只在三个地方明显出现：正在播放页整页背景、首页「继续播放」卡片、耳机药丸的强调色。其他页面只在顶部有一层很淡的封面色晕（不透明度 ≤ 15%，滚动后消失），列表区域保持系统背景色。
- 自定义的、有个性的只有四处：正在播放页、迷你播放器到播放页的转场、耳机药丸、音频页的 EQ 曲线。其余以「像系统自带 App」为准。
- 动效用系统弹簧（UISpringTimingParameters，约 0.45s，dampingRatio ~0.86），不做弹跳、发光脉冲、粒子之类。
- 字体：系统字体与 Dynamic Type 文本样式（largeTitle / title2 / headline / body / subheadline / footnote），不用自定义字体；数字可用 monospacedDigit。
- 颜色：文字用 label / secondaryLabel；强调色默认系统 tint，正在播放页里改用封面取出的颜色（保证对比度 ≥ 4.5:1，取不到就退回 tint）。
- 圆角、间距沿用系统默认（列表 inset 16–20pt，卡片圆角 12–16pt continuous）。

## 1. 视觉语言：封面流光（收敛版）
- 正在播放页：封面取 2–3 个主色，做大面积、很柔的模糊色团背景，切歌时 0.6s 交叉淡入。这是全 App 最「花」的地方。
- 其他页面：系统背景 + 顶部淡色晕（见原则）。卡片用系统材质（.systemThinMaterial / Liquid Glass），不额外加描边和发光阴影。

## 2. 导航：首页 + 资料库
- 两个 Tab：首页、资料库；搜索走 iOS 26 的独立 search tab（右侧圆钮）；迷你播放器放 Tab 栏的 bottomAccessory（系统会处理滚动时最小化）。bottomAccessory / tabBarMinimizeBehavior / 独立 search tab 都是 iOS 26 才有：iOS 26 以下回退为 UITab + UISearchTab + Tab 栏上方自绘浮动条（只做这一档回退）。迷你播放器两态：展开态是 Tab 栏上方独立胶囊（封面、歌名、艺人、播放、下一首）；滚动最小化后与收起的 Tab 并排成 inline（只留封面、歌名、播放键），读 UITabAccessory 的环境 trait 切换。迷你封面是圆角方形。
- 设置：首页右上角头像按钮，以 sheet 打开。
- 首页：继续播放卡片（带封面色）、网易云每日推荐（横滑）、Apple Music 为你推荐（横滑）、最近添加。
- 资料库：大标题 + 分类胶囊（歌单 / 专辑 / 艺人 / 歌曲 / 已下载）+ 排序与视图切换（网格/列表），照 Apple Music / Spotify 习惯。

## 3. 正在播放：沉浸封面
- 默认：封面铺满上半屏，底部渐隐到取色背景；下面歌名、艺人、♡，当前+下一行歌词，进度条，上一首/播放/下一首，底部一行：歌词 / 输出设备 / 队列。
- 上滑：顶部紧凑播放条，下面分段控件（UISegmentedControl 风格）：歌词 / 队列 / 音频 / 信息。歌词大字逐行，当前行高亮，其余行降低不透明度（不加模糊）。下滑回封面。
- 转场：用系统 zoom 转场（preferredTransition = .zoom，源视图为迷你播放器封面），自带跟手下拉关闭与打断；自定义部分只加「背景色铺开」和「文字控件晚约 80ms 淡入」。减弱动态效果时改为交叉淡入。
- 手势规则：封面态下拉 = 关闭播放页；分段态内容滚到顶后继续下拉 = 回封面态；分段态顶部紧凑播放条可直接下拉关闭；队列拖拽排序时禁用页面手势。
- 默认态底栏的输出设备按钮用 AVRoutePickerView。Apple Music 动态封面只在播放页静音循环，减弱动态效果时用静态封面。

## 4. 歌单与来源
- 列表默认不显示来源。
- 长按：系统上下文菜单（UIContextMenu，带预览）；行尾「⋯」用 UIButton.menu + showsMenuAsPrimaryAction 复用同一菜单。第一组用 preferredElementSize = .medium 做一排图标：下一首播放、加入队列、喜欢（同步回原平台）、下载（Apple Music 曲目 disabled 并写原因）｜ 添加到歌单 ｜ 播放来源 ▸（标题旁写当前来源）、查看专辑、查看艺人、歌曲信息 ｜ 分享、从歌单移除（destructive）。
- 「播放来源」子菜单：每个来源一项（来源名 + 格式/音质 + 时长，当前项打勾，没有的 disabled），「在其他来源里搜索…」，以及「只在此歌单使用此版本」（带 .on 打勾状态的 UIAction，不是开关）。Apple Music 版本只写「无损 / 杜比全景声」（MusicKit audioVariants），不写具体采样率。
- 彻底无法播放的歌整行用 secondaryLabel 变灰。
- 原则：基础功能照现有 App 习惯做。

## 5. 引导：先逛再连
- 无引导流程。空首页 = 欢迎卡 + 三张连接卡（网易云 / Apple Music / 本机文件），各自用 sheet 打开设置（普通 sheet 导航栏：取消 / 完成，不要步骤计数）。任一来源连上后欢迎卡收起，首页底部只留一行「连接更多来源」，其他入口在设置里。
- 网易云：服务器地址 → 实时连通测试（延迟、API 版本）→ 扫码登录（备选手机号）。填地址这一步提前说明会弹「本地网络」权限；允许 http 地址（Info.plist 配 ATS 例外 + NSLocalNetworkUsageDescription），用 http 时给一行提示。
- Apple Music：MusicKit 系统授权；「可选」区块粘贴 media-user-token（钥匙串保存）解锁逐字歌词与动态封面，附获取说明。token 过期时出横幅「逐字歌词已失效 · 更新 token」。
- 本机文件：「文件」App 导入 / 共享文件夹；FLAC / ALAC / MP3 / AAC。

## 6. 耳机时刻：顶部药丸
- App 无法使用灵动岛，所以不去贴合它：药丸是 App 自己 window 里、安全区顶部下方 8pt 弹出的系统风格胶囊（类似系统 HUD），内容：耳机图标、设备名、EQ 状态、连接方式；约 2 秒后收回。
- 只在前台且 AVAudioSession.routeChangeNotification 真正变化时显示；后台接入只静默切 EQ，回前台不补弹。AirPods / Beats 接入时延后约 1.5s 出现，避开系统自己的卡片。
- 当前曲目是 Apple Music 时 EQ 行写「EQ 不适用于 Apple Music」。拔出耳机（oldDeviceUnavailable）按系统惯例暂停。出现时发 VoiceOver announcement。
- 每个输出设备记住自己的 EQ 预设，接入时自动切换。设置里可关闭提示。

## 7. 出错与空状态（定稿）
- 横幅 = 发生了什么 + 一个动作。例：连不上网易云服务器（重试）、登录过期（重新扫码）、Apple Music 订阅不可用（查看）。
- 播放中某首放不了：迷你播放器位置提示「没有版权，3 秒后跳到下一首」+「换来源」。
- 空状态用 UIContentUnavailableConfiguration：一句说明 + 一个按钮。

## 8. 第 7 页：Claude 代为决定的页面
- 音频页（播放页上滑的「音频」分段）：信号链一行（来源格式 → EQ → 输出设备与采样率）；均衡器开关、「跟随设备」说明、预设（AutoEQ / 原声 / 人声 / 低频+ / 自定义）、10 段曲线（可拖动节点）、前级增益、AutoEQ 目标曲线。Apple Music 曲目由系统播放、无法套用 EQ：此时整块变灰并写明原因。
- AutoEQ 选耳机：sheet，搜索框 + 型号列表（附测量来源），显示当前输出设备；AutoEQ 数据离线内置。
- 搜索：iOS 26 search tab，搜索框在底部 Tab 栏区域。空查询态：最近搜索（可清除）+ 网易云热搜。有输入后：范围胶囊（全部 / 资料库 / 网易云 / Apple Music）、最佳匹配大卡片、结果列表。同一首歌多来源合并为一行（规则：标题与艺人归一化后相同、时长差 ≤ 2s，标题含 Live / Remix / 伴奏 等版本词的不合并），按「来源优先级」挑版本，长按看全部版本。
- 设置（inset grouped）：音乐来源（三个来源状态、来源优先级）｜播放与音质（流媒体音质、蜂窝音质、无版权自动换来源、缓存）｜耳机与均衡器（设备 EQ 记忆、插入耳机提示）｜外观（封面取色强度、歌词字号）｜定时关闭、音量均衡（ReplayGain）、无缝播放｜关于。

## 9. 队列（审阅后补）
- 播放页「队列」分段，结构照 Apple Music：顶部一排随机 / 重复 / 自动播放开关；「正在播放自《歌单名》」；「接下来」分两段：手动加入的（可清空）和歌单剩余的；拖拽排序、左滑移除。混合来源时每行用 footnote 写实际会用的来源。

## 10. 歌词细节（审阅后补）
- 无歌词：分段里显示 UIContentUnavailable 风格「暂无歌词」，默认态那两行留空。只有静态歌词：整篇滚动不高亮。
- 分段态右上角 ⋯：翻译 / 音译切换、歌词时间偏移微调。点某行跳到对应时间；手动滚动后停 3s 回到当前行。
- 「信息」分段：专辑、发行年、来源、格式、文件路径（本地）。

## 11. 下载与离线（审阅后补）
- 已下载：行尾 SF Symbol arrow.down.circle.fill（secondaryLabel 色）；下载中显示环形进度。断网时不能播放的行与「无法播放」同样变灰。

## 12. 系统集成（审阅后补）
- Apple Music 曲目由 ApplicationMusicPlayer 播放，其余由自家 AVPlayer / AVAudioEngine 播放；同一队列交替时由 App 统一维护 MPNowPlayingInfoCenter 和 MPRemoteCommandCenter（播放、暂停、上一首/下一首、拖进度、喜欢），锁屏与控制中心显示一致的封面、标题、进度。跨来源切换允许约 0.3s 空隙，不做交叉淡入。来电等中断：暂停，结束后恢复。

## 13. 无障碍
- 全部文字用 Dynamic Type；AX 字号下播放页改为小封面、文字优先。
- 降低透明度：色团背景退为纯色；增强对比度：封面强调色回退到系统 tint。
- EQ 节点 accessibilityAdjustable，读「125 赫兹，正 2 分贝」。
- 「3 秒后跳到下一首」在 VoiceOver 开启时不自动跳。出错提示在播放页打开时显示在标题下方。

## 14. 范围
- 仅 iPhone、仅竖屏；第一版不做 iPad、CarPlay（CarPlay 音频 entitlement 个人签名拿不到）。可选后续：App Intents「播放每日推荐」、继续播放小组件。

## 15. 防止太素
- 首页保留：「继续播放」卡封面色、横滑货架大封面（≥140pt，圆角 12 continuous）。资料库分类胶囊用 UIButton.Configuration capsule 样式；排序与视图切换收进导航栏右侧 UIMenu。标题用系统 largeTitle 默认字重。
