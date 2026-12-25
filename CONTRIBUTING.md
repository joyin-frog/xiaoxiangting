# 贡献指南（Contributing）

感谢关注 **小象听（XiaoXiangTing）**！本项目欢迎 Bug 反馈、体验建议与 Pull Request。

## 开发环境

- macOS + Xcode 16+（体验完整 iOS 26 Liquid Glass 效果建议 Xcode 26+ 与 iOS 26 模拟器）
- 零第三方 SwiftPM 依赖，开箱即用

## 本地验证

提交 PR 前请确认以下检查通过：

```bash
# 1. 核心包单元测试
cd ios/XiaoXiangTingCore && swift test

# 2. Info.plist 与 entitlements 校验
plutil -lint \
  ios/XiaoXiangTing/Resources/Info.plist \
  ios/XiaoXiangTing/Resources/XiaoXiangTing.entitlements \
  ios/XiaoXiangTingWidgetExtension/Info.plist \
  ios/XiaoXiangTingWidgetExtension/XiaoXiangTingWidgetExtension.entitlements
```

随后在 Xcode 中打开 `ios/XiaoXiangTing.xcodeproj` 编译运行（如涉及 UI 变动，建议同时检查 **早安晴空 / 午后暖阳 / 晚安星空** 三种氛围）。

## 提交规范

采用 Conventional Commits 风格：

- `feat(ios): ...` / `feat(core): ...`：新功能
- `fix(ios): ...` / `fix(core): ...`：Bug 修复
- `docs: ...`：文档与设计规范同步
- `ci: ...` / `chore: ...`：工程配置与自动化检查

## 隐私提醒

请勿在 Issue、PR 或测试样例中提交真实的家庭 NAS 密码、DDNS 域名或个人信息；示例代码统一使用 `192.168.1.10` 或 `example.com` 占位符。

## 协议

提交代码即表示同意以本项目根目录 [LICENSE](LICENSE)（MIT License）发布你的贡献。
