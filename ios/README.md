# ios/ — 小象听 SwiftUI 客户端（V1.0 主线）

- **目标平台**：iOS 17+（仅 iPhone；iOS 26+ 自动启用原生 Liquid Glass）
- **开发起点**：阅读根目录 `README.md` → `docs/DESIGN.md` → `docs/MOTION.md` → `docs/spec/SPEC.md`
- **共享资产**：与 `../shared/roadmap_seed.json`、`../shared/design_tokens.json`、`../shared/icons/` 保持同步（App Bundle 镜像位于 `XiaoXiangTing/Resources/`）
- **真机签名**：复制 `Config/LocalSigning.xcconfig.example` 为 `Config/LocalSigning.xcconfig`（本地忽略）并填入你的 `DEVELOPMENT_TEAM`；付费开发者账号还可按示例启用 App Groups / iCloud 权限文件
- **单元测试**：`XiaoXiangTing` Scheme 已挂载 `XiaoXiangTingCoreTests`，可直接 `Cmd + U` 或运行 `cd XiaoXiangTingCore && swift test` 校验 `../shared/fixtures/*.json`
- **UI 截屏快照**：本地切换 `XiaoXiangTingSnapshots` Scheme 按 `Cmd + U`，或在 GitHub Actions 手动运行 `UI Snapshots (iOS)`（或给 PR 打上 `ui-snapshot` 标签）即可按需生成 10 张晨/午/夜 iPhone 模拟器 PNG 快照与 `index.html` 预览页（不阻塞日常 CI）
