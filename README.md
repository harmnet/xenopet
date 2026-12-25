# 焰光桌宠 · XenoPet（macOS）

照 [Clack Clack](https://github.com/Chingyim/Clack-Clack) 的「键鼠同步」思路，做的《异度神剑 2》原生 macOS 桌宠。现在有 **焰、光、尼亚、虎、白虎、花** 六位角色。

![焰](截图-焰.png)

![光](截图-光.png)

![新角色](截图-新角色.png)

## 怎么打开

1. 打开 `/Applications/焰光桌宠.app`（或直接 `open /Applications/焰光桌宠.app`）。
2. 第一次启动，桌宠顶部会出现黑色的提示「最后一步：打开输入监控」：
   - 点「去设置」→ 系统设置 → 隐私与安全性 → 输入监控 → 打开「焰光桌宠」；
   - 回到桌宠，点「已开启，重试」——它会自动重启应用，让新的授权生效。也可以退出重开。
3. 菜单栏会出现「焰光」两个字：显示 / 隐藏、切换、摸摸头、说句话、输入监控设置、退出。
4. 桌宠上**右键**也有同一套菜单。

> 不需要辅助功能、屏幕录制权限；不保存按键内容。默认不联网；只有手动开摄像头（右键 → 摄像头：开）后，才把 640px 小图发给云端模型（~/.dsh/.credentials.yaml 的 OPEN_DESIGN_API_KEY），画面不落盘。
> 0.2.0 起签名换成了稳定的 designated requirement（不再只绑 cdhash），目标是以后重编不再掉输入监控授权；这次从旧版升级仍需在「输入监控」里再开一次开关。

## 能做些什么

| 你做的 | 她做的 |
|---|---|
| 敲键盘 | 键名气泡浮起、键盘对应键亮起、身体弹一下；连续打约 32 个键会夸你一句 |
| 点她 | 点头部是摸头；点身体随机对应角色的小动作（害羞、闪亮、跺脚等）+ 随机原声台词 |
| 按住拖 | 移动位置，松手记住；可以跨显示器 |
| 鼠标在周围移动 | **虹膜 / 瞳孔跟着光标转（上下左右）**，身体也轻微转向光标 |
| **右键 → 大小滑杆**（70%–150%）或 **Ctrl / ⌘ / ⌥ + 滚轮** | 手工调整桌宠大小；窗口跟着缩，会记住；底部中心锚定 |
| **右键 → 逗逗她 / 走两步** | 随机演一段：走路、跑、看书、做饭、吃蛋糕、生气跺脚、害羞、得意… |
| 右键 → 顶部角色网格 | 六位角色：焰 / 光 / 尼亚 / 虎 / 白虎 / 花；也可以「下一位」循环切换 |
| 右键 / 菜单栏 | 切换角色、摸摸头、逗逗她、说句话、**语音：中文 / 日文**、声音开关、自动换班开关、输入监控设置、退出 |
| 30 分钟（默认开） | 核心水晶变身：焰 ⇄ 光，播台词「换人了。接下来由光来进攻。」 |
| 3 分钟没动静 | 睡觉（zzz 动画）；键鼠一动会伸懒腰醒来 |
| 声音 | **默认日文原声**（与游戏音色一致）；可关；也可在右键菜单切到中文 TTS |

![换刃](截图-换刃.png)

![键名气泡](截图-键名气泡.png)

![右键菜单](截图-右键菜单.png)

![缩放与视线](截图-缩放与视线.png)

## 0.2.0 新东西

- **手工缩放**：右键菜单里的滑杆 70%–150%，或者 Ctrl / ⌘ / ⌥ + 滚轮；缩小/放大时以底边中心为锚，窗口会真的变小（不是只缩放画面），大小会被记住。
- **眼睛追鼠标**：根据每一帧的虹膜位置叠一层羽化椭圆遮罩，光标往哪边，两个虹膜就一起往哪边偏（最多约 ±4.6px）；同时保留整个身体的轻微倾斜。
- **手／腿／身子的动作**：新增 12 组左右的新动作 —— 焰专属 `idleSpark/idleShock/idleShy/idleComfort/cook/eatCake/idleQuestion`，光专属 `idleConfident/idleTsundere/idleCoverEars/eatDessert/angryStomp/idleSeason`，两人都有 `walk / run / book / music`。随机小动作和「逗逗她」会从对应角色的专属动作池里抽；「走两步」专放 walk/run。
- 菜单栏多了「逗逗她」；右键菜单多了大小滑杆、逗逗她、走两步。

## 0.5.0 更细的动作 + 情绪识别

`deepseek-v4.1-flash-1214` 返回的 JSON 扩成：

- `activities`：最多 2 个动作（按主次排序），26 个候选：typing 打字、reading 阅读、phone 看手机、drinking 喝水、eating 吃东西、video 看视频、gaming 打游戏、thinking 思考、stretching 伸懒腰、yawning 打哈欠、rubbing_eyes 揉眼睛、touching_face 摸脸/扶额、leaning_back 往后靠、looking_away 看向别处、talking 说话、listening 在听、laughing 笑、smiling 微笑、frowning 皱眉、sneezing 打喷嚏、covering_mouth 捂嘴、resting_chin 托腮、head_down 低头、head_prone 趴着、wearing_headphones 戴耳机、none。
- `emotion`：18 种（neutral 平静、calm 放松、happy 开心、excited 兴奋、content 满足、amused 被逗乐、focused 专注、tired 疲惫、sleepy 困倦、stressed 压力大、frustrated 烦躁、sad 难过、bored 无聊、surprised 惊讶、anxious 焦虑、confused 困惑、annoyed 恼火、thoughtful 若有所思）+ `emotion_confidence` + `emotion_intensity`。
- toast 显示「👀 打字、思考 · 专注 · 摘要」；`state` 仍然保留做兜底。
- 语音：疲/tired/sleepy/stressed/frustrated/sad/anxious → rest；happy/excited/content/amused → praise；bored/confused/surprised/annoyed → idle；focused/neutral/calm 等不打扰；仍受 3 分钟冷却 + 情绪置信度门槛。

## 0.4.2–0.4.8 摄像头稳定化 + 动作分类

- 云端返回 JSON 新增 **`activity`**：`typing | drinking | eating | phone | reading | thinking | staring | none`，toast 里会显示「👀 打字中 · …」。
- 修了 `max_tokens` 800 被推理吃光导致「云端没有返回内容」：改成 1500。
- 修了 featureprint 距离为 NaN 时 `JSONSerialization` 崩掉的问题（加 isValidJSONObject / isFinite 保护）。
- 多摄像头：`cameras:` 日志会列出设备；右键菜单新增 **「切换摄像头」**（MacBook Pro 的相机 / USB Camera 1080P）。0.4.8 起按 `uniqueID` 记选择（系统枚举顺序会变，不能按索引记）。
- 重装后若摄像头变关：`defaults write com.qkzz.xenopet cameraEnabled -bool true` 再重启，或右键点开。
- 调试日志：`vision called ... frames=N`、`vision: no face`，无人脸时存一份 `/tmp/xenopet_vision_last.jpg` 方便看镜头。

## 0.4.1 修正尼亚（Nia）

- **语音**：之前把语音库 13（觉醒焰 / 覚醒ホムラ）错当成了尼亚。查了 `CHR_Dr` 的 Voice 字段，尼亚应是 **02** 号语音库 → 重录/重选了 31 条尼亚台词（`assets/voices/02xxxxxx.wav`），重新分组（greet/morning/click/praise/switch/idle/rest/wake），并重做了中文 TTS。
- **外观**：旧图是银发蓝眼+白金铠甲礼服，不是游戏里的尼亚。按游戏设定重画：**灰白短发、琥珀金瞳、脸颊三条白色纹、黄丝带、黄色猫耳连体衣、白金色胸甲/护臂、棕色腰带和三把匕首、红白高筒靴**。四张表情（neutral/cheer/shy/shock）全部替换，并重做眼神遮罩。
- 验证：快照里 `audio: assets/voices/02640102.wav`、`jp: これからもよろしくね` → 语音库确实是 02。

## 0.4.0 摄像头 + 云端视觉（deepseek-v4.1-flash-1214）

- **右键 → 摄像头：开** → 第一次 macOS 会弹「允许访问摄像头」；允许后开始每 60 秒看一眼。
- **右键 → 这是主人（录入）** → 正脸对镜头，保存主人脸图（`~/Library/Application Support/焰光桌宠/owner.jpg`）并生成本地 faceprint；之后用距离（< 0.55）判断是不是主人。
- **右键 → 现在看看我** → 立即抓一帧分析。
- 流程：摄像头 640×480 → 本地 Vision 检测人脸 → 没有脸就本地判 `away`（不调云端）→ 有脸就把 640px JPEG 发给 **deepseek-v4.1-flash-1214**（DSH open-design 的 key，`~/.dsh/.credentials.yaml` 的 `OPEN_DESIGN_API_KEY`，经 `127.0.0.1:8899` 中转）→ 返回 JSON：`present/state/confidence/summary/suggestion`。
- 桌宠反应：`tired` / `stressed` → 休息台词（`rest`）；`happy` → 夸夸（`praise`）；`distracted` → `idle`；`focus` / `away` 不出声。状态变化或超过 3 分钟才会再说话；手动「看看我」总会给一句。
- 菜单栏也有「摄像头：开 / 关」。摄像头开着时，右键菜单「摄像头：开」会变成「关」。
- 隐私：画面只在内存处理，不存文件；只在有人脸时发一张 640px JPEG 给云端；关闭摄像头即停止。
- 本地部分：AVFoundation 取流、Vision `VNDetectFaceRectanglesRequest` 找脸、`VNGenerateImageFeaturePrintRequest` 比主人脸。

## 0.3.3 默认语音改回日文原声

- 游戏官方只有日配 / 英配，**没有中文配音**；0.3.1 的中文是微软 Edge TTS 合成声线，不是原声优的音色。
- 0.3.3 起默认改回**日文原声**（焰 / 光 = 下地紫野 等游戏原音，中文只作字幕）。
- 想听中文 TTS：右键菜单「语音：日文」点一下变「语音：中文」；选过一次会记住。
- 想做「中文 + 原音色」只能走声音克隆（用游戏原声作参考音），属于 AI 合成、不是官方，需要另试。

## 0.3.2 新角色表情互动（回应「互动性不好」）

之前尼亚／虎／白虎／花只有一张立绘 + 整张图的弹跳，现在补上：

- **每位 4 张表情帧**：平静（idle 用新 neutral）、开心挥手（cheer）、害羞（shy）、惊讶（shock），共 16 张新立绘（由 AI 生成的 2×2 表情表切出来）。
- **点她不再是整张图弹一下**：随机切到挥手／害羞／惊讶表情 + 对应台词；「逗逗她」、连续打字夸你、说句话也都会换成这些表情。
- **待机有呼吸**：新角色 idle 时整个身体做 3.4 秒周期的轻微起伏（`idleBreathe`）。
- 这些表情帧也做了虹膜跟随鼠标的遮罩（闭眼的「白虎·开心」和「花·害羞」除外）。
- 见 [截图-新角色表情.png](截图-新角色表情.png)。

## 0.3.1 中文语音

- 游戏原数据里只有日配（`/stream/voice/jp` 共 14,121 条），**没有官方中文配音**；所以中文语音是合成出来的，不是官方声优。
- 用微软 Edge 神经语音（edge-tts）把 135 条台词全部合成成中文 mp3（`assets/voices_zh/`），按角色分配不同声线：
  - 焰：晓晓（温柔）；光：晓伊（活泼）；尼亚：晓伊调高；虎：云夏（童声）；白虎：云扬（稳重）；花：晓晓调高。
- **默认就是中文语音**，气泡只显示中文，不再显示日文原文。
- 想听回日文原声：右键菜单点「语音：中文」→ 变成「语音：日文」；再点一次切回中文。
- 135 条中文 TTS 全部由 `voice-lines.json` 的 `cn` 字段生成；`file` 是原日配 WAV，`file_zh` 是中文 mp3。

## 0.3.0 新东西

- **四位新角色**：尼亚（Nia）、虎（Tora）、白虎（Dromarch）、花（Poppi α）。右键菜单顶部现在是 3×2 的角色网格，点一下就换人；原本的「下一位」和 30 分钟自动换班也会按 焰 → 光 → 尼亚 → 虎 → 白虎 → 花 的顺序轮换。
- 新角色都有各自的配色主题、原声台词和 **眼睛跟鼠标**：
  - 尼亚：白猫耳银发、蓝眼睛；「雷克斯，有我们在呢。」
  - 虎：橘色诺彭、蓝背带裤、护目镜；「交给我吧！」（日语「トラにお任せだもん！」）
  - 白虎：白色巨虎、蓝眼睛、银金铠甲；「请尽情使用我的力量吧。」
  - 花：紫发机械少女、白帽红蝴蝶结、红披风；「花可是有百万分的彭力呢！」
- 新角色最初是 **一张 AI 生成的 Q 版立绘 + 程序化动作**；0.3.2 起每位有 4 张表情帧（平静／开心挥手／害羞／惊讶）+ 呼吸，焰／光仍是原来的 20/19 组逐帧原画动作。
- 新角色语音来自同一份游戏数据的日配语音库：尼亚 13 号、白虎 14 号、花 15 号、虎 03 号，共新增约 80 条台词（含中文意译）。

## 目前实际实现

- Swift + AppKit 透明无边框浮窗：430×600（可 70%–150% 缩放），始终置顶，跨桌面、全屏 Space 可见，`LSUIElement` 无 Dock 图标，不抢焦点。
- WKWebView 前端：342 张 WebP 帧；焰 20 组 / 光 19 组原画动作（含 焰↔光 变身）；尼亚／虎／白虎／花各 4 张 500×500 表情帧（neutral/cheer/shy/shock）+ 呼吸 + 少量程序化动作。
- CGEventTap（listen-only）全局键盘监听；TIMER 轮询鼠标位置驱动虹膜遮罩 + 身体朝向。
- 键名气泡、键盘高亮、中文字幕 + 日文原文、按钮菜单、菜单栏 NSStatusItem。
- 状态持久化（localStorage：角色 / 静音 / 自动换班 / 大小；UserDefaults：窗口位置 / 缩放）。
- 135 条日配原声 WAV + 135 条中文 TTS mp3（默认中文）；30 分钟自动换班；3 分钟自动睡觉；24–50 秒随机小动作。
- 手势：拖动、点击（按部位区分动作）、右键；Ctrl/⌘/⌥ + 滚轮缩放。

### 还没做

- 新四位是 4 张表情帧 + 呼吸，不是焰/光那样的十几组逐帧原画；
- 独立设置窗口、点击穿透、全屏应用时自动隐藏、开机自启；
- Clack Clack 的 Party Time（随系统音频打碟）和 Game Time（手柄）；
- 仅 Apple Silicon / macOS 14+（只在本机 arm64 上编译过）。

## 从源码重编

```bash
cd ~/Desktop/焰光桌宠/app
./build.sh                                  # swiftc 编译 + 组装 .app + ad-hoc 签名
open build/焰光桌宠.app
```

只需要 Xcode 的命令行工具（`swiftc`、`iconutil`），没有第三方依赖。

源码结构：

```
app/
  Sources/main.swift        Swift 宿主：透明窗口、WKWebView、CGEventTap、菜单栏、拖拽、快照、摄像头流程
  Sources/CameraVision.swift  AVFoundation 取流、Vision 人脸/featureprint、OpenDesign 云端视觉调用
  web/
    index.html  style.css  app.js      UI + 动画状态机 + 气泡/键盘/菜单
    data.js                            motion + voice line + gaze 数据（由 JSON 合成）
    motion.json                        帧动画时间表（焰 20 组 / 光 19 组 + 新角色 4 表情）
    gaze.json                          每帧两个虹膜的中心 + 半径（自动检测 + 手校）
    voice-lines.json                   135 条台词：中文 + 日文原文 + 分组 + file / file_zh
    assets/sprites/{pyra,mythra,nia,tora,dromarch,poppi}/  342 张 WebP 帧
    assets/voices/                     135 个日配原声 WAV（48 kHz 单声道）
    assets/voices_zh/                  135 个中文 TTS mp3（edge-tts，默认播放）
  Info.plist  AppIcon.icns  AppIcon.png
  build.sh
  build/焰光桌宠.app                  已构建的成品
```

## 素材来源 / 版权

- **角色动画帧**：来自 GitHub 粉丝项目 [iamlivehaha/DesktopPet_XenoBlade2](https://github.com/iamlivehaha/DesktopPet_XenoBlade2) 的 `assets/pyra`、`assets/mythra`（2300 KB 的 500×500 PNG，已转 WebP）。它的 `package.json` 写着 `license: UNLICENSED`；**仅供本机个人使用，不得公开分发或商用**。
- **新增四位角色立绘**：2026-12-25 用 gpt-image-2 按角色设定生成的 1024×1024 Q 版立绘，rembg 去背后缩成 500×500。同样仅供本机个人使用。
- **原声**：来自你本机的《异度神剑 2》RomFS（`~/xb2-build/work/extract/v917504/RomFS.img`）的 `/stream/voice/jp/11`（焰）、`12`（光）、`02`（尼亚，0.4.1 修正；之前误用了 13 = 覚醒ホムラ）、`14`（白虎）、`15`（花 Poppi α）、`03`（虎）。全部 278 条原角色转录在 `原声/台词转录.json`；本应用现选了 145 条（尼亚 31、光 27、焰 26、花 22、白虎 21、虎 18）。角色 / 语音版权归 Nintendo / Monolith Soft。
- **设计灵感**：[Chingyim/Clack-Clack](https://github.com/Chingyim/Clack-Clack)（键鼠同步、换班、键名气泡、隐私模式等）。
- **音频解码**：.nop (Nintendo Opus) 可按 [Nintendo-File-Formats 的文档](https://github.com/kinnay/Nintendo-File-Formats/blob/master/src/games/xc2/audio.md) 解析，再交给 libopus。
- 这个项目是本机自用的非官方同人作品；原声和角色素材不要上传、发布或售卖。

## 更早的调研

- `调研笔记.md` — Clack Clack 拆解 + 焰光版设计 + 原声资料
- `原声/` — 278 条台词转录、元数据、24 条候选 WAV 样张