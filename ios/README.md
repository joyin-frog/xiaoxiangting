# ios/ — 小象听 SwiftUI 客户端（V1.0 主线）

- **目标平台**：iOS 17+（仅 iPhone）
- **开发起点**：阅读根目录 `README.md` → `docs/spec/SPEC.md` → `docs/DESIGN.md` → `docs/tingxia_bento_prototype.html`
- **共享资产**：直接读取 `../shared/roadmap_seed.json`、`../shared/design_tokens.json`、`../shared/icons/`
- **单元测试**：XCTest 直接加载 `../shared/fixtures/*.json` 校验扫库匹配、艾宾浩斯排单与事件重放逻辑
