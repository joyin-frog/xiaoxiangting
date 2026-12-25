# 小象听（XiaoXiangTing）

[![CI](https://github.com/joyin-frog/xiaoxiangting/actions/workflows/ci.yml/badge.svg)](https://github.com/joyin-frog/xiaoxiangting/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/joyin-frog/xiaoxiangting)](https://github.com/joyin-frog/xiaoxiangting/releases)
[![Platform](https://img.shields.io/badge/platform-iOS%2017%2B%20%7C%20iOS%2026%20Liquid%20Glass-2563EB.svg)](#)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

围绕「常规素材 2.0」7 阶段启蒙路线、直连家庭 NAS（WebDAV）并可选联动小爱音箱（XiaoMusic）的纯客户端儿童英语熏听与计时记录 App。本期主线为 **SwiftUI（iOS 17+，iPhone 竖屏；iOS 26+ 启用原生 Liquid Glass）**，零第三方 SwiftPM 依赖（原生 `SQLite3` WAL），并通过 `shared/` 为未来 **Android（Jetpack Compose）** 保持数据与资产互通。

## 文档权威与阅读顺序

1. **`docs/DESIGN.md`** + **`docs/MOTION.md`**：V1.0 定稿 UI/UX 设计系统（以当前 SwiftUI 实现与 `shared/design_tokens.json` 为准，含三时段天光、iOS 26 Liquid Glass、双独立悬浮底栏、顶部胶囊提示与物理动效规范）。
2. **`docs/spec/SPEC.md`**：V1.0 功能总纲、Event Sourcing 数据模型（13 种事件 + `profile_id` 预留）、离线 LRU 缓存、内外网 WebDAV 自动切换、小爱音箱（XiaoMusic）轻联动及核心算法。
3. **`docs/TEST_CASES.md`** + **`shared/fixtures/`**：核心业务场景 Given/When/Then 验收清单与跨端黄金测试集。
4. **`shared/roadmap_seed.json`** + **`shared/event_schema.json`**：7 阶段种子书目、目录级匹配正则与跨端 JSONL 事件日志 Schema。
5. **`docs/IDEAS.md`**：功能想法与灵感池（记录待评估点子，追踪 `IDEA → SPEC → 实现` 流转状态）。

## V1.0 当前特性

- **无痕三时段天光剧场**：晴空 / 暖阳 / 星空自动流转与手动锁定，固定恒定渐淡背景 + 滚动云朵光晕 + 顶部状态栏渐隐；**iOS 26 原生 Liquid Glass** 控制层（iOS 17–25 自动回退通透毛玻璃）。
- **Apple Music 式双独立悬浮底栏**：`今日 · 熏听 · [52pt 3D 闹钟] · 路线 · 我的`，支持横向滑动玻璃透镜切 Tab、暂停常驻、音频与计时严格互斥、下滑自动收拢为 `48pt` 三件套。
- **艾宾浩斯熏听与防误触计时**：`D+1 / D+2 / D+4 / D+7 / D+15` 复习队列、80% 有效完播判定、单时钟 60 秒沉浸表盘、超 60s 短按抖动红环防误触 + 长按 `0.8s` 放弃、灵动岛 Live Activity 与 90 分钟超时提醒。
- **统计与三态主题海报**：月度热力日历、默认「按系列」防重叠环绕标签饼图（可切按分类）、跟随当前氛围的 3x 高清分享长图（`保存相册` 原地变形 `✓ 已保存`）。
- **多源音频 + 离线缓存 + 多端同步 + 小爱音箱**：支持家庭云盘 WebDAV（LAN `1.5s` / WAN `5s` 自动切换、流式下载）、百度网盘与本机导入；3 级 pin 保护 LRU 离线缓存；iCloud / WebDAV JSONL（含 ETag 缓存）同步；XiaoMusic 曲目与队列推送。

## 目录结构

- `ios/XiaoXiangTing/`：SwiftUI App 源码、Xcode 工程（`XiaoXiangTing.xcodeproj`）与资源目录。
- `ios/XiaoXiangTingCore/`：零依赖核心 Swift Package（领域规则、SQLite WAL EventStore、WebDAV/百度网盘、缓存、XiaoMusic 与单元测试）。
- `ios/XiaoXiangTingShared/` 与 `ios/XiaoXiangTingWidgetExtension/`：灵动岛 Live Activity、锁屏/桌面小组件与共享数据契约。
- `shared/`：跨端共享资产（图标、设计 Token、种子规则、事件 Schema、黄金测试集）。
- `docs/`：设计、动效、规格与测试用例文档。
- `android/`：未来 Android 工程占位（直接消费 `../shared`）。

## 运行与验证

- **真机签名配置**：复制 `ios/Config/LocalSigning.xcconfig.example` 为 `ios/Config/LocalSigning.xcconfig`（已被 `.gitignore` 忽略），填入你的 `DEVELOPMENT_TEAM` 即可；纯模拟器运行无需配置。
- **打开 App**：使用 Xcode 打开 `ios/XiaoXiangTing.xcodeproj`，选择 iPhone 模拟器或真机按 `Cmd + R`。
- **核心单元测试**：
  ```bash
  cd ios/XiaoXiangTingCore && swift test
  ```
- **注**：若更新启动屏图标后模拟器仍显示旧图，长按删除模拟器内 App 再重新 `Cmd + R` 安装即可刷新系统 LaunchScreen 缓存。

## 参与贡献与开源协议

- 提交 Issue / PR 请先阅读 [CONTRIBUTING.md](CONTRIBUTING.md)（仓库已配置 GitHub Actions 自动检查、PR 模板与 Bug/Feature 表单）。
- 本项目基于 [MIT License](LICENSE) 开源。
