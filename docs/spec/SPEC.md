# SPEC.md — 小象听（XiaoXiangTing）V1.0 产品功能、数据引擎与实施总纲

> **文档状态**：V1.0 实现对齐基线（位置：`docs/spec/SPEC.md`；后续版本迭代可在本目录下按 `SPEC-v1.1.md` 增量演进）。
> **配套文件**：视觉与交互规范见 `docs/DESIGN.md`、`docs/MOTION.md` 与 `shared/design_tokens.json`；验收清单见 `docs/TEST_CASES.md`；待评估想法与灵感池见 `docs/IDEAS.md`；共享数据契约、种子书目与黄金测试集见 `shared/`。

---

## 1. 产品定位、技术栈与跨端约束

- **产品形态**：纯客户端移动 App，不依赖自建后端服务器，支持**本机导入**、**家庭 NAS（WebDAV）**与**百度网盘**多源音频，并可选联动小爱音箱（XiaoMusic）。
- **平台节奏**：
  - **本期（V1.0）**：**iOS 优先，采用原生 SwiftUI（iOS 17+，仅适配 iPhone；iOS 26+ 自动启用原生 Liquid Glass）**，追求极致动效手感、原生毛玻璃质感与稳定的后台音频/计时体验。
  - **后续扩展**：跑顺家庭日常使用后，再按同一套 `shared/` 契约启动 **Android（Kotlin + Jetpack Compose）** 客户端。
- **SwiftUI 核心技术栈（零第三方 SwiftPM 依赖）**：
  - UI、小组件与海报导出：`SwiftUI` + `@Observable` 状态管理 + `WidgetKit` / `ActivityKit`（灵动岛与锁屏 Live Activity）+ `ImageRenderer(scale: 3.0)` + `ShareLink`
  - 后台播放与锁屏：`AVPlayer` + `AVAudioSession(.playback)` + `MPNowPlayingInfoCenter` + `MPRemoteCommandCenter`
  - 本地存储（Event Sourcing）：**原生 `SQLite3`（WAL 模式，Schema v2）** + 系统 `Keychain` 存 WebDAV/百度网盘凭证
  - 网络与缓存：`URLSession`（WebDAV `PROPFIND` / `GET` / `PUT` / `MKCOL` + Basic/Digest 鉴权 + **流式落盘下载**）+ `NWPathMonitor` 内外网自动切换 + 本地持久化 LRU 音频缓存 + iCloud Drive / WebDAV JSONL 同步（支持远端分片 ETag 缓存）
- **iOS 签名与构建配置**：工程通过 `ios/Config/Signing.xcconfig` 引入本地忽略的 `ios/Config/LocalSigning.xcconfig`（模板见 `LocalSigning.xcconfig.example`），不硬编码个人 `DEVELOPMENT_TEAM`；免费账号支持开发调试与 SideStore/AltStore 续签，付费开发者账号可在 `LocalSigning.xcconfig` 中按需启用 App Groups 与 iCloud 权限文件。
- **面向未来 Android 与多孩扩展的四条硬约束**：
  1. **事件日志跨端互通**：所有写操作产出符合 `shared/event_schema.json` 的标准事件，按设备写入 `devices/<deviceId>/events-YYYY-MM.jsonl`，保证未来 iOS 与 Android 混用零冲突。
  2. **底层预留 `profile_id`**：每条事件顶层均携带 `profile_id`（V1.0 固定 `"default"`，UI 按单孩展示），`review_schedules` 与 `daily_stats` 均采用包含 `profile_id` 的复合主键，为未来二宝/多孩切换预留无痛扩展位。
  3. **算法对齐黄金测试集**：扫库匹配、艾宾浩斯排单、事件重放（含撤销/编辑/删除补偿事件）在 `ios/XiaoXiangTingCore` 下用 XCTest 跑通 `shared/fixtures/` 全部样本；未来 Android 用 JUnit 跑同一套样本。
  4. **资源与契约集中沉淀**：所有图标、设计 Token、种子规则与事件 Schema 统一源于 `shared/`。

---

## 2. 全局导航与四大主页面 + 补充页面清单

### 2.0 全局导航框架（Apple Music 式双独立悬浮胶囊 + 5 格底栏居中 3D 闹钟）
- **冷启动默认首页**：**「今日」页**（打开即可一眼看到今日磨耳朵进度、连续打卡与待听队列）。
- **底栏结构（5 格悬浮玻璃胶囊）**：`今日` · `熏听` · **`[3D 软陶闹钟]`** · `路线` · `我的`（居中圆钮使用 3D 软陶秒表/闹钟图标，任意页面一步开表/补录；后台计时中亮起暖琥珀脉冲光环；支持横向拖动玻璃透镜切 Tab）。
- **熏听播放与计时严格互斥（核心业务与 UI 铁律）**：
  - **业务原因**：熏听音频本身即在自动计时计入当日与阶段小时数，若同时开启陪读计时会导致重复累计时长；
  - **UI 收益**：底部悬浮栏上方**同一时刻永远最多只存在 1 条活动悬浮胶囊**（要么是迷你播放条，要么是暖琥珀计时条），绝不出现双悬浮条堆叠打架；
  - **切换规则**：
    1. **熏听播放中 → 开启计时**：自动暂停当前音频（收起迷你播放条），平滑切入全屏计时并轻提示「已自动暂停熏听」；
    2. **计时进行中（含后台运行或暂停待结算）→ 触发音频播放**：拦截播放并弹出轻量确认（「当前有进行中的计时，是否先结算后再熏听？」→ `去结算` / `继续计时`），避免丢失已计时长且杜绝双浮条共存；
    3. **例外（手动补录）**：切换到「手动补录」补记刚才看过的动画/绘本时**不开启实时走表**，不打断当前后台熏听播放。
- **双独立悬浮胶囊（仿 Apple Music）**：
  - 非「熏听」页且存在当前曲目时：在 5 格底栏胶囊上方间隔 `8pt` 独立悬浮第二枚圆角**迷你播放条胶囊**（暂停后亦常驻便于随时续播，支持左滑手势或操作收起）；列表向下滚动时收拢为 Apple Music 式三件套极薄单行条（左 `48pt` 当前 Tab 圆钮 + 中极薄播放胶囊 + 右 `48pt` 3D 闹钟圆钮）。
  - **计时后台运行中**（此时音频必为暂停态）：在底栏上方唯一悬浮一枚暖琥珀秒表条（显示书名、实时 `MM:SS`、暂停/继续与「完成」），同时通过 **灵动岛 / 锁屏 Live Activity** 持续展示计时状态与持久化时间戳，且在连续计时达 90 分钟时推送本地防忘关通知提醒（首次开启计时时自动请求通知权限）。
- **三时段天空氛围**：默认按本地时间自动切换 `早安晴空 (05:00–13:59)` / `午后暖阳 (14:00–18:59)` / `晚安星空 (19:00–04:59)`，支持在「我的 → 氛围」中手动锁定；其中午后暖阳下「陪读/计时」辅色自动切为翡翠绿 `#10B981` 以与暖橙主色清晰区分，早安晴空与晚安星空沿用暖琥珀 `#F59E0B`。

### 2.1 「今日」页（Today Dashboard — 冷启动默认首页）
- **全景天空舞台（Living Sky Stage）**：
  - 顶部双悬浮胶囊：左「当前阶段切换器」（带阶段微主题圆点），右「连续打卡天数」（点击进统一日历统计页）。
  - 左侧：`52pt` 今日总分钟数（达标时基线右侧内联显示绿色对号）+ `音频 Xm · 陪读 Xm`；右侧：动态状态蓝小象（点击进「熏听」全屏页）。
  - **极简无冗余播放动线**：仅在未播放/暂停时显示主钮；**播放中自动隐藏顶部按钮**，由底部独立悬浮迷你播放条全权接管控制。
- **跨界悬浮「本周熏听节奏」卡**：紧凑型 7 天双色胶囊柱图（音频主色 + 陪读主题辅色），仅「今天」下方保留 1 颗小圆点，未来日期弱化无柱无点；点按某日切换上方数字预览，点击标题栏进入统一「熏听日历与统计」页。
- **对称双子柔彩卡**：
  - **左卡**：当前激活阶段路线进度（已听小时 / 目标小时 + 百分比 + 分段进度条，点击进阶段路线）。
  - **右卡**：`今日复习` 完成进度环 + `done / total`。当队列为空时清晰展示 `0%`、`0/0` 与「暂无待复习 / 去路线选书」（点击跳转路线页）；仅当队列非空且全部完成时展示 `100%` / `已清空`。
- **今日熏听队列**：
  - 标题行右侧提供**一键全选/取消全选对号圆钮**；
  - 筛选行统一收口 `全部 / 新学 / 复习 / 隐藏已听` 胶囊；点整行即播，点右侧圆圈手动勾选完成（推进复习曲线但不增加时长）。
  - **支持撤销误勾选**：勾选或全选后弹出带「撤销」按钮的顶部胶囊提示；再次点击已勾圆圈写入 `review_reverted` 补偿事件恢复上一轮复习状态。

### 2.2 「熏听」页（Focus Player Home）
- **三种播放来源**：
  1. **今日任务队列**：按艾宾浩斯曲线生成的当日待听列表；单曲有效播放 `>= 80%` 自动完成并推进复习轮次；今日队列全部听完后自动无缝衔接「自由熏听」。
  2. **系列连播**：从「路线」页点进任意系列播放，按目录顺序连播；照常计时并计入该系列所属阶段。
  3. **自由熏听（空队列 / 已完成默认态）**：当今日队列为空或已全部听完时，点播放键进入「自由熏听」——按顺序连播当前激活阶段已入库的系列（从上次停下的位置继续），**照常计时并计入阶段小时数，但不推进复习轮次**。
- **播放控制与状态插画**：
  - 后台持续播放、锁屏封面/进度控制、蓝牙耳机/车载线控响应、音频路由切换与电话中断恢复。
  - 顶栏右上角 `···` 内收 `定时关闭：关闭/15m/30m/播完本首` 与 `播放语速：0.8x/1.0x/1.2x`；开启小爱开关时居中显示 `本机 / 小爱` 切换。
  - 蓝小象状态联动：常态展示 `blue_elephant_mascot_1024`；开启睡眠定时时切为 `mascot_sleepy_1024`；今日队列全部听完时切为 `mascot_celebrate_1024`。
  - 底部单排黄金 5 键（`循环模式：顺序/单曲3遍/单曲循环` · `⏮` · `▶/⏸` · `⏭` · `播单队列`），配合收藏按钮与灵动岛 Live Activity 同步。

### 2.3 「路线」页（7 阶段启蒙路线与多源素材库）
- **阶段切换、目标自定义与范围搜索**：
  - 顶栏阶段徽章切换（`常规 1` → `准桥梁` + `其他拓展`），支持自定义当前阶段的目标小时数（写入 `stage_goal_updated`）。
  - 搜索范围筛选呈现为 **`当前` / `全部`** 两枚胶囊；无匹配时展示 `mascot_nas_cloud_1024` 空状态。
- **2 列语义粉彩文件夹 & 系列管理**：
  - 按 5 大品类自动匹配专属 3D 软陶图标与柔彩底色。
  - **隐藏不需要的系列**：可隐藏暂不使用的系列（写入 `series_visibility_changed`），并在管理入口随时恢复。
  - **系列详情页快捷能力**：右上角提供轻量计时入口（带入该系列开表/补录）与「离线缓存本系列」按钮。
- **复习最小单位与标已读**：
  - 默认 **1 个音频文件 = 1 本**；在系列设置中提供 **「按文件夹合并为 1 本」** 开关，合并后整个文件夹连播并一起推进复习。
  - 除「融合 APP」（无音频文件）外，所有品类列表右侧均提供极简「圆圈 → 勾选对号」按钮，一点即标已读并进入艾宾浩斯 D+1 队列（再次点击可取消）。
- **「其他拓展」定位与手动绑定**：
  - 在路线页仅作为一个浏览分类，**不设目标小时数**；播放「其他拓展」音频时，时长计入**播放当时的激活阶段**并快照固定。
  - 支持对任意目录执行**「手动绑定到指定阶段与系列」**（写入 `folder_bound`），绑定后立即生效并覆盖自动规则。

### 2.4 全屏沉浸计时与手动补录
- **入口**：底部居中 3D 软陶闹钟按钮（全局一键直达），或「路线」系列详情页右上角计时按钮；开表页支持左右滑动或点击顶部标签在 `计时 | 补录` 间切换。
- **开表页**：范围搜索（`当前 / 全部`）+ **库外自定义内容录入**（输入任意名称选择 `绘本 / 动画 / APP`）+ 2×2「猜你今晚想读」本地推荐卡片。
- **全屏沉浸实时计时表盘**：全屏铺展三时段天空剧场 + 60 秒 12 刻度顺时针时钟表盘 + 磨砂「顺手勾已读」托盘 + 防误触放弃机制（超过 60s 短按抖动红环提示、长按 `0.8s` 确认放弃）+ `收起`（后台计时基于持久化时间戳差值，App 被系统清理重启后自动恢复计时不丢秒）。
- **时长归属规则**：
  - **库内系列**（无论陪读或播放）：一律计入该系列**自身所属阶段**；
  - **库外自定义内容**：计入记录当时的**当前激活阶段**，不排入音频 D+1 队列。
- **编辑与删除记录**：
  - 在统一「熏听日历与统计」页的单日明细或补录流水中，支持对任意陪读记录「编辑」（改时长/书名/品类/关联音频，写 `companion_updated`；若调整关联音频则同步补建新增曲目的 D+1 计划并移除取消关联且未开始复习的 D+1 计划）或「删除」（写 `companion_deleted`）。
  - 同时支持删除单条或当日全部音频熏听记录（写 `track_listened_deleted`），日历、连续天数与阶段小时数即时重算。

### 2.5 「我的」页、统一「熏听日历与统计」与 3x 分享海报
- **「我的」页**：成长主卡（点击进统一日历统计页）+ `我的资产`（`宝贝最爱`、独立 `离线缓存` 管理页）+ `音频来源与同步`（本机导入、家庭云盘 WebDAV、百度网盘、iCloud/WebDAV 多端同步、小爱音箱、氛围锁定）+ 底部**可折叠「更多设置」分组**（复习上限/日切查看、已隐藏系列、重建本地统计索引与导出诊断日志）。
- **统一「熏听日历与统计」页**：顶部双切 `月度日历 | 时间分布` + 右上角 `分享` 按钮。
  - `月度日历`：支持切月、热力蓝格与单日明细展开（单日明细中的音频熏听与陪读记录均支持查看与左滑/操作删除或编辑）。
  - `时间分布`：主卡 + 可点按联动的环形图（默认按系列，可切按分类；支持 `全部 / 本月 / 本周` 切换，**本月日均按当月实际已过天数计算**）+ 双轨条 + 核心 KPI + 系列明细 + 7 阶段里程碑 + 陪读流水。
- **高清分享海报**：使用 SwiftUI `ImageRenderer(scale: 3.0)` 导出高清 PNG，跟随当前三时段氛围与陪读主题色，支持保存相册与系统分享。

### 2.6 四类补充页面与异常态规范
1. **首次启动引导（Onboarding）**：
   - 3 步轻向导：① 欢迎页（选择宝宝当前启蒙阶段，默认 `常规 1`）→ ② 连接音源（家庭 NAS WebDAV 测试连接，或跳过进入体验）→ ③ 首次扫库进度页。
   - 点击跳过直接完成引导进入「今日」页，后续随时可在「我的」中配置本机导入、WebDAV 或百度网盘。
2. **离线缓存管理页（「我的」→ `离线缓存`）**：
   - 顶部存储仪表盘：已用空间 / 上限配额（`500MB / 1GB(默认) / 2GB / 5GB`）+ 「一键缓存今日队列」变形按钮（队列为空时自动禁用；存在失败曲目时如实提示成功/失败数量，不误报绿色完成）。
   - 已缓存系列分组列表（支持单独清理或「清空全部缓存」）。
   - **自动缓存与 LRU 淘汰**：在线播放音频时默认边播边落盘（支持开关）；当总占用超出配额时，按 LRU 淘汰最早未播放的自动缓存文件，**优先保护「今日队列」与用户手动固定的系列缓存**。
3. **异常、断网与空态规范**：
   - **断网自动降级**：Wi-Fi/蜂窝全部断开或内外网均不可达时自动切入离线态；未缓存远程曲目不可播并提示原因，已缓存与本机导入曲目照常播放并落盘 `events`，恢复联网后自动补同步。
   - **扫库报错**：认证失败（401/403）、路径不存在（404）、证书或超时错误均给出明确提示，不覆盖已有本地曲目索引。
   - **空态统一视觉**：无结果/未配置音源均使用 `mascot_nas_cloud_1024` + 简洁主操作按钮。

---

## 3. 数据模型：Event Sourcing（事件日志真相源 + SQLite v2 本地投影）

底层采用 **Event Sourcing** 架构（原生 `SQLite3` WAL 落库并支持 iCloud Drive / WebDAV JSONL 双向同步），契约以 `shared/event_schema.json` 为准：

### 3.1 真相源：`events` 表与跨端 JSONL 日志
- **跨端文件格式**：每台设备只在远端目录追加写自己的月度事件日志，互不覆盖、天然零冲突：
  `/.xiaoxiangting/devices/<deviceId>/events-YYYY-MM.jsonl`
- **`events` 表字段**：

| 字段 | 类型 | 说明 |
| :--- | :--- | :--- |
| `event_id` | `TEXT PK` | ULID / UUID（全局唯一、按时间有序） |
| `profile_id` | `TEXT` | 孩子档案 ID（V1.0 固定 `"default"`，预留多孩扩展） |
| `device_id` | `TEXT` | 产生事件的设备唯一 ID |
| `event_type` | `TEXT` | 事件类型（**13 种标准类型**，见 `shared/event_schema.json`） |
| `logical_date` | `TEXT` | `04:00` 跨日后的逻辑日期 `YYYY-MM-DD` |
| `payload_json` | `TEXT` | 完整结构化事件载荷（含当时 `stage_id`、`series_id` 快照） |
| `created_at` | `INTEGER` | Unix 毫秒时间戳 |
| `synced_at` | `INTEGER NULL` | 已写入本设备远端 JSONL 的时间戳 |

- **13 种标准事件类型**：
  - 播放与学习：`track_listened`、`track_listened_deleted`（删除单条/当日音频熏听记录）、`track_read_toggled`、`review_completed`、`review_reverted`（撤销误勾选）、`track_favorite_toggled`
  - 陪读与补录：`companion_logged`、`companion_updated`（编辑误录并同步关联曲目 D+1 计划）、`companion_deleted`（删除误录）
  - 路线与配置：`folder_bound`、`stage_changed`、`series_visibility_changed`（隐藏/恢复系列）、`stage_goal_updated`（自定义阶段目标小时数）

### 3.2 本地投影表（Projection Tables，SQLite Schema v2，可随时由 `events` 重建）
1. **`tracks`（多源音频索引表）**：
   - 主键 `id`（内部独立 UUID，与路径解耦）、`source_kind`（`webdav` / `baidu_pan` / `local` / `demo`）、`relative_path`（**复合唯一约束 `UNIQUE(source_kind, relative_path)`**，避免多音源同相对路径冲突）、`remote_file_id`、`file_fingerprint`（`normalize(filename) + ':' + file_size_bytes`）、`file_size_bytes`、`display_title`、`stage_id`、`series_id`、`category_key`、`sub_level`、`duration_sec`、`is_favorite`、`is_read`、`is_missing`（软缺失标记）、`cached_local_path`、`updated_at`。
   - **NAS 改名/搬家自动认回**：扫库时先精确匹配 `relative_path`，未出现的旧路径先标 `is_missing = 1`；对新路径按 `file_fingerprint`（或唯一命中的 `file_size_bytes`）认回旧记录并原地更新路径，收藏与复习进度完整保留。即使文件彻底删除，`events` 中的历史时长与统计也不受影响。
2. **`review_schedules`（艾宾浩斯复习投影表）**：**复合主键 `PRIMARY KEY (profile_id, track_id)`**，`step_index (0..6)`, `next_due_date`, `last_completed_date`, `last_review_event_id`, `updated_at`（支持多档案隔离互不覆盖）。
3. **`companion_logs`（陪读/补录流水投影表）**：`event_id PK`, `profile_id`, `logical_date`, `stage_id`, `series_id`, `category_key`, `duration_min`, `is_custom`, `title`, `linked_track_ids_json`, `is_deleted`, `updated_at`。
4. **`folder_bindings`（目录手动绑定表）**：`folder_path PK`, `stage_id`, `series_id`, `category_key`, `updated_at`。
5. **`series_preferences` & `stage_goals`（路线个性化投影表）**：存储家长隐藏/合并文件夹的系列偏好与自定义阶段目标小时数。
6. **`daily_stats`（每日统计物化视图）**：`PRIMARY KEY (profile_id, logical_date)`, `audio_sec`, `manual_min`, `qualified (0/1)`，按 `events` 增量维护，供日历热力图与连续天数毫秒级查询。
7. **`offline_cache_entries`（本地离线缓存索引表）**：`track_id PK`, `local_filename`, `size_bytes`, `pin_level (auto | queue | series)`, `last_accessed_at`, `created_at`。
8. **`custom_series_history`（库外内容历史记忆）**：`id PK`, `title`, `category_key`, `stage_id`, `total_minutes`, `last_used_at`。
9. **`app_settings`（本地键值对配置表）**：存储应用配置 JSON、WebDAV 远端事件分片指纹缓存（`webdav_sync_shard_fingerprints`）等；敏感凭证均存系统 Keychain。

---

## 4. 核心算法与网络口径（详见 `shared/fixtures/` 黄金测试集）

### 4.1 `04:00` 跨日与每日达标
- `logicalDate(dt) = formatYYYYMMDD(dt - 4 hours)`（凌晨 00:00–03:59 归入前一天）。
- 当日 `audio_sec / 60 + manual_min >= 10` 分钟即计为达标并延续 `streakDays`。

### 4.2 艾宾浩斯复习曲线（精确差值 + 逾期优先 + 逾期退轮 + 撤销）
- **差值间隔数组**：`INTERVALS = [1, 1, 2, 3, 8, 15]` 天（从**实际完成日**起算 `next_due_date = actual_complete_date + INTERVALS[step_index]`，按时完成正好落在 `D+1 / D+2 / D+4 / D+7 / D+15 / D+30`）。
- **逾期退轮规则**：若某曲目完成（或排单）时已逾期超过当前轮次间隔的 **2 倍**（`overdueDays > INTERVALS[step_index] * 2` 且 `step_index > 0`），自动退回上一轮（`step_index = max(0, step_index - 1)`）重新巩固。
- **每日队列排序优先级**：第 1 轮（`D+1` 新学） > 逾期天数多的 > 轮次低的 > 轮次高的。
- **软上限（`25 分钟 / 8 本`）**：累加满 8 本或预估时长超过 25 分钟即截断，其余待复习曲目顺延至次日；**当队列为空且最高优先级的单曲本身超过 25 分钟时，允许该首曲目作为今日唯一任务入选**，避免长音频永久卡死。
- **有效播放与完播**：暂停与拖动跳过的区间不计入 `effective_sec`；单曲累计有效播放 `>= 80%` 自动完成并推进轮次；手动勾选仅推进轮次不加时长；撤销勾选时写入 `review_reverted` 还原 `prev_step_index` 与 `prev_due_date`。

### 4.3 内外网 WebDAV 自动切换、流式下载与增量同步
1. **端点配置**：支持同时配置 `lanBaseURL`（局域网 IP/端口）与 `wanBaseURL`（DDNS/域名/Tailscale）以及共享 WebDAV 根目录与 Basic/Digest 凭证（存 Keychain）。
2. **自动探测策略**：
   - App 启动、回前台或 `NWPathMonitor` 监测到网络切换时触发端点解析；
   - Wi-Fi 下优先短超时探测 LAN（`1.5s`），失败回退 WAN（`5s`）；蜂窝网络直连 WAN；均不可达则切入 `offline` 模式。
3. **流式落盘下载**：WebDAV 与百度网盘音频下载均通过 `URLSession.download(for:)` 流式写入磁盘并原子替换，避免整首大音频加载进内存造成峰值飙升。
4. **JSONL 分片增量同步**：拉取其他设备的月度 JSONL 文件前，先核对 WebDAV `PROPFIND` 返回的 `etag / lastModified / contentLength` 指纹缓存（存 `app_settings`），仅下载有变化的分片。
5. **小爱音箱（XiaoMusic）联动**：支持连通性测试、单曲推送（`pushTrack`）及开启「自动同步今日歌单」后播放今日队列时整队推送（`pushQueue`），并回写估算 `track_listened` 事件；推送不可达时自动平滑回退本机播放。

### 4.4 真实 NAS 扫库与精确匹配规则（防误判）
1. **目录判定**：按 WebDAV `PROPFIND` 返回的 `resourcetype == collection` 判定文件夹，绝不因文件夹名含 `.MP3` / `.mp3` 误当音频文件；过滤 `伴奏 / 慢速 / 跟读 / 纯音乐 / 朗读版` 等辅助音轨。
2. **匹配范围与完整词边界**：
   - **系列名与级别仅匹配目录路径段**（文件名仅用于提取开头的级别前缀，如 `AA-69`、`B-02`，不扫描英文正片标题）；
   - 所有英文关键词按**完整词边界**匹配（避免 `ort` 命中 `sport/short`、`raz` 命中 `crazy`、`l1` 命中 `L10`、`winnie` 命中 `Winnie the Pooh`）。
3. **多命中冲突优先级**：`家长手动绑定 (folder_bindings)` > `同时命中系列名和级别` > `只命中系列名` > `阶段序号小的`；未命中任何规则的音频归入 `stage-extra`（其他拓展）按父目录聚类。

### 4.5 「猜你今晚想读」本地推荐打分
`score = 40 * recencyDecay(1-3天) + 25 * timeSlotAffinity(17-20点偏动画APP / 20点后偏绘本分级) + 20 * recent14dFreq + 15 * activeStageBonus - 25 * allBooksReadPenalty`。冷启动默认返回当前阶段「1 动画 + 1 绘本 + 1 融合 APP + 1 分级」均衡组合。

---

## 5. 工程目录与验证标准（iOS SwiftUI）

### 5.1 工程目录与模块分层（`ios/`）
- **`ios/Config/`**：`Signing.xcconfig` 与 `LocalSigning.xcconfig.example`（签名解耦与可选付费权限覆盖）。
- **`ios/XiaoXiangTingCore/`（零依赖 Swift Package）**：
  - `Domain/`：`LogicalClock`、`EbbinghausEngine`、`EffectivePlaybackTracker`、`NASLibraryMatcher`、`RoadmapCatalog`、`TonightRecommendationEngine`、`CompanionTimer`、`FolderMergeHelper`；
  - `Storage/`：原生 `SQLite3` WAL `EventStore`（Schema v2、13 种标准事件与全量投影重建）、`OfflineCacheManager`（3 级 Pin + LRU 淘汰）、`KeychainStore`；
  - `Network/`：`WebDAVClient`（Basic/Digest + 流式下载）、`BaiduPanClient`（OAuth + 流式下载）、`EndpointResolver`、`NetworkMonitor`、`EventSyncService`（含 ETag 缓存）、`ICloudSyncService`、`XiaoMusicClient`；
  - `Audio/`：`AudioPlayerEngine`、`WebDAVAssetResourceLoader`、`AudioRouteMonitor`、`NowPlayingController`、`LocalAudioImporter`；
  - `Tests/`：覆盖 `shared/fixtures/` 黄金测试集、EventStore 重放与 Schema v2 迁移、WebDAV/XiaoMusic/同步/缓存单元测试。
- **`ios/XiaoXiangTingShared/` & `ios/XiaoXiangTingWidgetExtension/`**：灵动岛 Live Activity 契约、锁屏/桌面小组件与 `AppGroup` 共享快照。
- **`ios/XiaoXiangTing/`（SwiftUI 主 App）**：
  - `App/`：`XiaoXiangTingApp`、`AppViewModel`、`LiveActivityManager`、`AppSettings`；
  - `DesignSystem/`：`Theme`（三时段 `SkyPalette` 与 Liquid Glass / 毛玻璃适配）、`FloatingDock`、`FloatingToast`、`Motion`、`AudioWaveformView`；
  - `Features/`：`Onboarding/`、`Today/`、`Focus/`、`Route/`、`CompanionTimer/`、`Stats/`（日历统计与 3x 海报）、`Mine/`（含离线缓存、多音源与同步设置）。

### 5.2 整体验收标准
1. **自动化单元测试**：`cd ios/XiaoXiangTingCore && swift test`（或 Xcode `Cmd + U`）100% 通过全部核心算法、EventStore、网络与黄金夹具测试。
2. **真机全链路闭环**：iPhone 真机安装运行，完成首次引导 → 本机/WebDAV/百度网盘导入与内外网切换 → 离线缓存与飞行模式播放 → 锁屏播放与 80% 自动完播 → 灵动岛实时计时、后台恢复与记录编辑/删除 → 3x 海报导出 → iCloud/WebDAV 同步与小爱队列推送全流程验证。
