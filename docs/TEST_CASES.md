# TEST_CASES.md — 小象听核心业务验收清单（双端共用）

> 本清单与 `shared/fixtures/` 一一对应。iOS（XCTest + 真机验收）与未来 Android（JUnit + 真机验收）共用同一套标准，确保核心业务逻辑双端 100% 一致。

## 1. NAS 扫库、路径匹配与内外网切换（对应 `shared/fixtures/nas_matching_cases.json`）

- **TC-NAS-01 目录名含 `.MP3` 不误判为音频**
  - **Given** WebDAV 返回目录 `/英语学习/03 Wow English 动画/03.Wow English（1-9级完整版）配套音频.MP3/`（`resourcetype == collection`）
  - **When** 执行递归扫库
  - **Then** 将其识别为目录继续下钻，不生成音频 track 记录
- **TC-NAS-02 词边界防误判**
  - **Given** 路径含 `sport`、`crazy`、`Winnie the Pooh`、`L10` 或文件名含 `Red & Blue`
  - **When** 执行正则匹配
  - **Then** 均不误触发 `ort`、`raz`、`winnie`、`l1`、`S1-3` 等规则；未命中的归入 `stage-extra`
- **TC-NAS-03 冲突优先级**
  - **Given** 某目录同时命中家长手动绑定与自动规则
  - **When** 解析归属
  - **Then** 严格按 `folder_bindings` > `系列+级别双命中` > `仅系列命中` > `阶段序号小` 决定归属
- **TC-NAS-04 改名/搬家自动认回与删文件保时长**
  - **Given** `AA-69 At the Lake.mp3` 已有收藏、复习轮次 D+4 与 3 次播放事件；随后在 NAS 上改名或移动目录（或彻底删除）
  - **When** 重新扫库
  - **Then** 改名/搬家场景下通过 `file_fingerprint` 或唯一 `file_size_bytes` 原地认回旧 UUID，进度与收藏不丢失；彻底删除场景下标 `is_missing = 1`，但 `events` 与历史统计小时数 100% 保留
- **TC-NAS-05 内外网 WebDAV 自动切换与切网续播**
  - **Given** 同时配置了局域网 LAN 与公网 WAN WebDAV 地址，当前在 Wi-Fi 下通过 LAN 播放未完整缓存的音频至 `01:20`
  - **When** 断开 Wi-Fi 切换至 5G 蜂窝网络
  - **Then** `NWPathMonitor` 触发端点切换至 WAN，自动重建播放 URL 并从 `01:20` 左右断点续播；若两者均不可达则平滑切入离线模式

## 2. 离线缓存与断网降级

- **TC-CACHE-01 边播边缓存、批量缓存与 LRU 淘汰保护**
  - **Given** 缓存上限设为 `500MB`，用户手动「一键缓存今日队列」（120MB）并自动边播缓存了 420MB 历史自由听音频
  - **When** 触发配额检查与 LRU 清理，随后开启飞行模式
  - **Then** 优先淘汰最早未播放的自动缓存文件直至占用 `<= 500MB`，不误删今日队列与手动固定的系列缓存；飞行模式下已缓存曲目可正常播放并本地落库 `events`

## 3. 艾宾浩斯复习与播放闭环（对应 `shared/fixtures/ebbinghaus_cases.json`）

- **TC-REV-01 精确差值间隔**
  - **Given** 某本绘本于 `2026-12-01` 标记已陪读（`step = 0`）
  - **When** 按时在每次到期日完成有效播放（`>= 80%`）
  - **Then** 依次落在 `12-02 (D+1)` → `12-03 (D+2)` → `12-05 (D+4)` → `12-08 (D+7)` → `12-16 (D+15)` → `12-31 (D+30)`
- **TC-REV-02 逾期优先与逾期 >2x 退一轮**
  - **Given** 队列同时存在 `D+1` 新学、逾期 1 天的 `step 2`、以及逾期 7 天的 `step 2`（间隔 2 天，`7 > 2*2`）
  - **When** 生成今日队列并完成该严重逾期项
  - **Then** 排序为 `D+1` > 逾期 7 天 > 逾期 1 天；严重逾期项退回 `step 1` 重新巩固
- **TC-REV-03 软上限截断与自由熏听衔接**
  - **Given** 今日到期队列共 12 本（累计 38 分钟）
  - **When** 展示今日队列并听完截断后的全部曲目
  - **Then** 今日队列截断为 `<= 8 本` 且 `<= 25 分钟`，其余顺延次日；队列听完后「熏听」页切换 `mascot_celebrate_1024.png` 与 `今日复习已完成 ✓`，并自动衔接「自由熏听」（计时但不推进复习轮次）
- **TC-PLAY-04 拖动跳过不计有效时长**
  - **Given** 一首 5 分钟音频，用户从 `00:10` 直接拖到 `04:50` 播完
  - **When** 播放结束
  - **Then** 有效播放仅 20 秒（`< 80%`），不触发自动完播，也不推进复习轮次

## 4. 陪读计时、04:00 跨日、补偿事件与多设备同步（对应 `shared/fixtures/event_replay_cases.json`）

- **TC-TIME-01 `04:00` 跨日归属与达标线**
  - **Given** 凌晨 `02:30` 播放 12 分钟音频
  - **When** 写入 `track_listened` 事件
  - **Then** `logical_date` 归属前一天，且前一天 `qualified = 1` 并延续 `streakDays`
- **TC-COMP-02 锁屏计时精准与库外归属**
  - **Given** 激活阶段为 `常规 1`，开启库外自定义绘本计时 15 分钟期间锁屏 10 分钟
  - **When** 解锁并结束结算
  - **Then** 计时按时间戳差值准确显示 15 分钟，时长计入 `常规 1`，且「入明日 D+1」开关自动置灰
- **TC-COMP-03 熏听播放与陪读计时严格互斥**
  - **Given** 场景 A：正在后台播放熏听音频；场景 B：陪读计时已进行 8 分钟并收起在后台
  - **When** 场景 A 点击开始陪读计时；场景 B 在首页或路线页点击播放任意音频（或使用手动补录）
  - **Then** 场景 A 自动暂停音频并收起迷你播放条，底部仅保留唯一悬浮槽位；场景 B 点击播放音频时拦截并弹出「先结算陪读或继续陪读」提示，绝不同时出现双悬浮条或重复计时；而打开「手动补录」不打断正在进行的熏听播放
- **TC-SYNC-03 双设备 JSONL 合并零冲突**
  - **Given** 设备 A 与设备 B 分别离线产生 `track_listened` 与 `companion_logged` 事件（均带 `profile_id: "default"`）
  - **When** 各自上传 `events-YYYY-MM.jsonl` 并拉取重放
  - **Then** 两台设备按 `event_id` 去重重放后，累计小时数、连续天数、复习轮次完全一致
- **TC-SYNC-04 撤销勾选与陪读记录编辑/删除重放**
  - **Given** 写入 20 分钟 `companion_logged` 后通过 `companion_updated` 改为 15 分钟；另有一条 10 分钟误录被 `companion_deleted` 删除；某曲目手动勾选后触发 `review_reverted`
  - **When** 执行事件重放重建投影
  - **Then** `daily_stats.manual_min == 15`，活跃陪读记录为 1 条，该曲目恢复为 `step_index = 0` 且 `next_due_date` 还原为当日
- **TC-SYNC-05 路线个性化设置重放**
  - **Given** 写入 `series_visibility_changed`（隐藏 `s1-peppa`）与 `stage_goal_updated`（将 `stage-1` 目标改为 180 小时）
  - **When** 执行事件重放
  - **Then** 路线页默认隐藏 `s1-peppa`，且 `stage-1` 进度按 180 小时目标计算百分比
