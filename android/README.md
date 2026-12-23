# android/ — 未来 Android 客户端占位（Kotlin + Jetpack Compose）

待 iOS 版在家庭日常使用跑顺后再启动本目录开发。开工时直接复用：
1. 视觉规范与基准：`../docs/DESIGN.md`、`../shared/design_tokens.json`、`../docs/screenshots/ios/`、`../shared/icons/`
2. 业务与数据契约：`../docs/spec/SPEC.md`、`../shared/roadmap_seed.json`、`../shared/event_schema.json`
3. 单元测试基线：使用 JUnit 跑通 `../shared/fixtures/*.json` 全部黄金样本，即可保证与 iOS 端数据 100% 互通
