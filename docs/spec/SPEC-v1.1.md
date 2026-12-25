# SPEC-v1.1.md — 历史进度结转、iHour 截图本地 OCR 导入与数据导入导出

> **基线**：增量演进自 [`docs/spec/SPEC.md`](SPEC.md)（V1.0）；来源想法：[`docs/IDEAS.md#idea-001`](../IDEAS.md#idea-001-数据导入导出与-ihour-迁移方案)。

---

## 1. 目标与边界

解决已处于常规 2/3 及以上阶段的家长从 **iHour** 等外部工具迁移的沉没成本，并提供透明的数据导出能力：

1. **iHour 统计页截图本地 OCR 导入**：纯离线 `Vision` 框架识别，多图合并、坐标结构化解析、百分比自校验、阶段上下文消歧匹配，确认后一键结转。
2. **手动历史阶段结转**：按 7 个阶段直接填报历史累计时长（支持一键标满目标小时数）。
3. **全量数据导出与备份恢复**：支持导出 UTF-8 BOM CSV 表格与完整 JSONL 事件日志，支持 JSONL 幂等合并恢复与通用 CSV 导入。
4. **零污染 & 可反悔**：结转数据独立于 `daily_stats`，绝不污染每日热力日历、连续打卡与日均分钟数；按批次支持一键整批撤销与单条编辑。

---

## 2. 事件契约扩展（`shared/event_schema.json`）

在 V1.0 现有 13 种事件基础上新增 3 种历史结转事件（100% 向后兼容 `schema_version: "1.0.0"`）：

| 事件类型 | 核心 Payload 字段 | 语义 |
| :--- | :--- | :--- |
| `baseline_logged` | `batch_id`, `source` (`ihour_ocr` \| `manual` \| `csv`), `stage_id`, `series_id?`, `category_key`, `duration_min`, `title`, `external_fingerprint?` | 写入一条历史结转记录 |
| `baseline_updated` | `target_event_id`, `stage_id`, `series_id?`, `category_key`, `duration_min`, `title` | 编辑单条结转记录 |
| `baseline_deleted` | `target_event_ids: [String]` | 删除单条或一键撤销整批结转 |

### 投影与统计口径（`baseline_logs` 表）

| 统计维度 | 是否计入历史结转 |
| :--- | :---: |
| 总累计输入小时数（「我的」主卡、`全部` 范围统计、分享海报） | ✅ 计入 |
| 7 阶段进度条与阶段里程碑（`allStageAccumulatedSeconds`） | ✅ 计入 |
| `全部` 范围的按系列 / 按分类圆环分布与系列明细 | ✅ 计入（含自定义项） |
| 每日热力日历、`本周` / `本月` 统计、连续打卡天数、日均分钟数 | ❌ 不计入 |

---

## 3. iHour 截图 OCR 结构化解析规范（`IHourOCRParser`）

- **架构分层**：
  - iOS 壳层（`IHourVisionRecognizer`）：后台线程 `VNRecognizeTextRequest(.accurate)`，语言 `["zh-Hans", "en-US"]`，动态注入 `roadmap_seed.json` 英文书名至 `customWords`；长图（`h/w > 2.5`）自动重叠切片；逐张 `autoreleasepool` 释放内存。
  - 核心解析层（`XiaoXiangTingCore/Domain/IHourOCRParser.swift`）：纯 Swift 无 UIKit 依赖，输入标准化左上原点坐标块 `[OCRTextBlock]`，输出 `[IHourParsedStageSection]`。
- **解析与防错规则**：
  1. **多阶段切分**：识别 `常规1 / 常规一 / 常规① / 准桥梁` 等阶段头，强制取最右侧（`x > 0.60`）`XX 小时` 作阶段实际时长，忽略标题内目标字样（如 `80h` / `100H`）。
  2. **双列网格配对**：切掉上方圆环区，仅解析阶段头下方左列（`centerX < 0.5`）与右列（`centerX >= 0.5`）网格，并将正下方 `%` 行绑定为 `percentageHint`。
  3. **百分比反算防粘连**：校验 `parsedHours` 与 `stageTotal × pct%`；若识别出现末尾序号与时长粘连（如 `词汇妙趣屋1 3.1 小时` 合并为 `13.1`），自动拆回并标黄提示确认。
  4. **圆环区全称补全与取整修正**：对 `...` 截断项用前缀 + 数值回查圆环框补全全称；对列表 `>= 10h` 取整项优先回查圆环精确小数。
  5. **阶段上下文匹配**：结合当前区块 `stageId` + `roadmap_seed.json` + 常见别名容错表精准消歧跨阶段系列；未命中项按关键词推断品类保留为自定义记录。
  6. **多图去重**：合并同阶段区块，按 `(stageId, 标题前缀, 时长)` 自动去重翻屏重叠行与底边裁切行。

---

## 4. 数据导出与恢复规范（`DataExportService`）

- **CSV 导出**：UTF-8 with BOM（`\u{FEFF}`），列头为 `类型,日期,阶段,分类,系列,标题,时长(分钟),时长(小时),来源`，涵盖音频熏听汇总、陪读记录与历史结转。
- **JSONL 备份与恢复**：导出全部 `events` 标准 JSONL；恢复时通过 `EventStore.mergeJSONL` 按 `event_id` 幂等合并。
- **通用 CSV 导入**：解析含 `标题/项目` 与 `时长` 列的 CSV，进入同一确认页后以 `source: "csv"` 结转。

---

## 5. UI 入口与精简文案原则

- 入口：「我的」→ `我的资产` → **`导入与导出`**（`DataTransferView`）。
- 界面严格遵循精简文案原则：去掉冗余解释段落，直接呈现 `iHour 截图导入`、`手动填写阶段时长`、`导出表格 (CSV)`、`导出备份 (JSONL)`、`导入备份 (JSONL / CSV)` 与 `已结转记录`（支持单条编辑与一键撤销）。
- 弹窗顶栏遵循 V1.0 HIG 规范：左上原生 `✕`，右上原生 `✓`。
