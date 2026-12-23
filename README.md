# 小象听（XiaoXiangTing）

围绕「常规素材 2.0」7 阶段启蒙路线、连接家庭 NAS（WebDAV）的纯客户端儿童英语熏听与陪读记录 App。本期优先以 **SwiftUI（iOS 17+，仅 iPhone）** 落地日常使用，底层通过 `shared/` 的事件契约、种子规则、设计 Token 与黄金测试集为未来 **Android（Jetpack Compose）** 保持 100% 互通。

## 文档权威与阅读顺序（开工必读）

1. **`docs/xiaoxiangting_sky_prototype.html`**（最高视觉与交互参照 — 晨空剧场定稿版）：页面布局、双独立悬浮胶囊底栏（中间 3D 软陶闹钟）、三时段氛围、交互动线与视觉细节第一准绳。
2. **`docs/DESIGN.md`**：纯 UI/UX 设计系统规范（晨/午/夜三时段色彩、无痕渐变天光、轻字重体系、双悬浮胶囊底栏、补充页面与异常态；机器可读版见 `shared/design_tokens.json`）。
3. **`docs/spec/SPEC.md`**：V1.0 一步到位功能总纲、Event Sourcing 数据模型（12 种事件 + `profile_id` 预留）、离线缓存、内外网 WebDAV 切换、核心算法与完整模块实施架构（后续版本迭代新增 `SPEC-v1.x.md` 于 `docs/spec/`）。
4. **`docs/TEST_CASES.md`** + **`shared/fixtures/`**：核心业务场景 Given/When/Then 验收清单与黄金测试集（iOS XCTest 与未来 Android JUnit 共用）。
5. **`shared/roadmap_seed.json`** + **`shared/event_schema.json`**：7 阶段种子书目、目录级匹配正则与跨端 JSONL 事件日志 Schema。

> 历史原型归档参考：`docs/tingxia_bento_prototype.html`（早期 Bento 探索版）、`docs/xiaoxiangting_threads_concept.html`（极简概念探索）、`docs/xiaoxiangting_sky_edition.html`（早期天空探索版），均仅供回溯，开发一律以 `docs/xiaoxiangting_sky_prototype.html` 为准。

## 目录结构

- `docs/`：文档、定稿交互原型、验收清单与 V1.0 基准截图（`docs/screenshots/ios/`）。
- `shared/`：双端共享资产（图标、设计 Token、种子规则、事件 Schema、黄金测试集）。
- `ios/`：SwiftUI 源码与单元测试（本期主战场）。
- `android/`：未来 Android 工程占位（直接消费 `../shared`）。
