import SwiftUI
import XiaoXiangTingCore

public struct OnboardingView: View {
    @Bindable public var vm: AppViewModel

    @State private var step: Int = 0
    @State private var selectedStageId: String = "stage-1"
    @State private var lanURL: String = ""
    @State private var wanURL: String = ""
    @State private var rootPath: String = "/英语启蒙"
    @State private var username: String = ""
    @State private var password: String = ""

    public init(vm: AppViewModel) {
        self.vm = vm
    }

    private var palette: SkyPalette { vm.palette }

    private var selectableStages: [RoadmapStage] {
        vm.orderedStages.filter { !$0.isBrowseOnly }
    }

    public var body: some View {
        LivingSkyStage(mood: vm.currentMood, fullScreen: true) {
            VStack(spacing: 0) {
                // Step Indicator & Skip Action
                HStack {
                    HStack(spacing: 6) {
                        ForEach(0..<3, id: \.self) { idx in
                            Capsule()
                                .fill(idx <= step ? palette.accent : palette.textMuted.opacity(0.6))
                                .frame(width: idx == step ? 24 : 8, height: 6)
                                .animation(AppSpring.settle, value: step)
                        }
                    }

                    Spacer()

                    Button {
                        Haptics.light()
                        vm.skipOnboardingForCompanionOnly()
                    } label: {
                        Text("跳过")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(palette.textSecondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(palette.isNight ? Color.white.opacity(0.08) : Color.white.opacity(0.75)))
                    }
                    .buttonStyle(SpringPressButtonStyle())
                }
                .padding(.horizontal, AppSpacing.pageHorizontal)
                .padding(.top, 14)

                // Step Content
                TabView(selection: $step) {
                    step1WelcomeStage
                        .tag(0)
                    step2WebDAVConfig
                        .tag(1)
                    step3InitialScan
                        .tag(2)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .animation(AppSpring.soft, value: step)
            }
        }
        .onAppear {
            selectedStageId = vm.settings.activeStageId
            lanURL = vm.settings.webdavLanBaseURL ?? ""
            wanURL = vm.settings.webdavWanBaseURL ?? ""
            rootPath = vm.settings.webdavRootPath
            username = vm.settings.webdavUsername ?? ""
            password = vm.webdavPassword
        }
    }

    // MARK: - Step 1: Welcome & Choose Stage

    private var step1WelcomeStage: some View {
        VStack(spacing: 16) {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    ClayIconImage(AppAsset.mascot, fallbackSymbol: "headphones.circle.fill", fallbackColor: palette.accent)
                        .frame(width: 112, height: 112)
                        .padding(.top, 10)

                    VStack(spacing: 6) {
                        Text("欢迎来到小象听")
                            .font(AppTypography.pageTitle)
                            .foregroundStyle(palette.textPrimary)
                        Text("直连家庭 NAS 的儿童英文熏听与亲子陪读助手\n先为宝贝选择当前启蒙阶段（默认常规 1）")
                            .font(AppTypography.bodyMeta)
                            .foregroundStyle(palette.textSecondary)
                            .multilineTextAlignment(.center)
                    }

                    VStack(spacing: 10) {
                        ForEach(selectableStages) { stage in
                            let selected = selectedStageId == stage.id
                            let style = stage.themeStyle
                            Button {
                                Haptics.selection()
                                selectedStageId = stage.id
                            } label: {
                                HStack(spacing: 12) {
                                    Circle()
                                        .fill(style.dot)
                                        .frame(width: 11, height: 11)

                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(stage.name)
                                                .font(AppTypography.bodyCard)
                                                .foregroundStyle(palette.textPrimary)
                                            Text(stage.vocabRange)
                                                .font(AppTypography.labelMicro)
                                                .foregroundStyle(style.pillText(isNight: palette.isNight))
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 2)
                                                .background(Capsule().fill(style.pillBackground(isNight: palette.isNight)))
                                        }
                                        Text("建议目标 \(stage.targetHoursMin ?? 60) 小时 · 对应 \(stage.phaseTarget)")
                                            .font(AppTypography.bodyMeta)
                                            .foregroundStyle(palette.textSecondary)
                                    }

                                    Spacer()

                                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 20))
                                        .foregroundStyle(selected ? palette.accent : palette.textMuted)
                                }
                                .padding(14)
                                .background(
                                    RoundedRectangle(cornerRadius: AppRadius.row, style: .continuous)
                                        .fill(selected ? palette.accentSoft : palette.cardElevated)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: AppRadius.row, style: .continuous)
                                                .strokeBorder(selected ? palette.accent.opacity(0.45) : palette.borderHairline, lineWidth: 1)
                                        )
                                )
                            }
                            .buttonStyle(SpringPressButtonStyle(pressedScale: 0.98))
                        }
                    }
                    .padding(.top, 4)
                }
                .padding(.horizontal, AppSpacing.pageHorizontal)
                .padding(.bottom, 20)
            }

            bottomPrimaryButton(title: "下一步：连接家庭 NAS") {
                vm.setActiveStage(selectedStageId)
                withAnimation(AppSpring.soft) { step = 1 }
            }
        }
    }

    // MARK: - Step 2: LAN / WAN WebDAV Configuration & Connection Test

    private var step2WebDAVConfig: some View {
        VStack(spacing: 14) {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(palette.cardElevated)
                            ClayIconImage(AppAsset.nas, fallbackSymbol: "externaldrive.connected.to.line.below.fill", fallbackColor: palette.accent)
                                .padding(8)
                        }
                        .frame(width: 52, height: 52)

                        VStack(alignment: .leading, spacing: 3) {
                            Text("连接家庭 NAS WebDAV")
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .foregroundStyle(palette.textPrimary)
                            Text("在家自动走内网高速播放，外出自动切外网或离线缓存")
                                .font(AppTypography.bodyMeta)
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                    .padding(.top, 8)

                    VStack(spacing: 12) {
                        formField(title: "局域网地址（LAN，推荐）", placeholder: "http://192.168.1.10:5005", text: $lanURL, keyboard: .URL)
                        formField(title: "外网地址（WAN / DDNS，可选）", placeholder: "https://nas.example.com:5006", text: $wanURL, keyboard: .URL)
                        formField(title: "英文素材根目录", placeholder: "/英语启蒙", text: $rootPath, keyboard: .default)
                        formField(title: "WebDAV 账号", placeholder: "admin", text: $username, keyboard: .default)
                        secureFormField(title: "WebDAV 密码（加密存入 Keychain）", placeholder: "请输入密码", text: $password)
                    }
                    .padding(16)
                    .background(
                        RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                            .fill(palette.cardElevated)
                            .overlay(
                                RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                    .strokeBorder(palette.borderHairline, lineWidth: 1)
                            )
                    )

                    // Connection Test Button & Live Status Pill
                    Button {
                        Haptics.light()
                        Task {
                            _ = await vm.testWebDAVConnection(
                                lanURL: lanURL,
                                wanURL: wanURL,
                                rootPath: rootPath,
                                username: username,
                                password: password
                            )
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if vm.isTestingConnection {
                                ProgressView()
                                    .tint(palette.accent)
                            } else {
                                Image(systemName: "antenna.radiowaves.left.and.right")
                            }
                            Text(vm.isTestingConnection ? "正在测试连通性…" : "测试 WebDAV 连接")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .foregroundStyle(palette.accent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(
                            RoundedRectangle(cornerRadius: AppRadius.strip, style: .continuous)
                                .fill(palette.accentSoft)
                        )
                    }
                    .disabled(vm.isTestingConnection)
                    .buttonStyle(SpringPressButtonStyle())

                    if let message = vm.connectionTestMessage {
                        let ok = vm.connectionTestSucceeded == true
                        HStack(spacing: 8) {
                            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(ok ? palette.qualifiedText : palette.destructive)
                            Text(message)
                                .font(AppTypography.bodyMeta)
                                .foregroundStyle(ok ? palette.qualifiedText : palette.destructive)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(ok ? palette.qualifiedBg : palette.destructive.opacity(0.12))
                        )
                    }
                }
                .padding(.horizontal, AppSpacing.pageHorizontal)
                .padding(.bottom, 16)
            }

            HStack(spacing: 10) {
                Button {
                    Haptics.light()
                    withAnimation(AppSpring.soft) { step = 0 }
                } label: {
                    Text("上一步")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(palette.textSecondary)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 15)
                        .background(Capsule().fill(palette.cardNeutral))
                }
                .buttonStyle(SpringPressButtonStyle())

                Button {
                    Haptics.medium()
                    vm.saveWebDAVConfig(lanURL: lanURL, wanURL: wanURL, rootPath: rootPath, username: username, password: password)
                    withAnimation(AppSpring.soft) { step = 2 }
                    Task { await vm.scanNASLibrary() }
                } label: {
                    Text("保存并首次扫库")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(Capsule().fill(palette.accentGradient))
                }
                .buttonStyle(SpringPressButtonStyle())
            }
            .padding(.horizontal, AppSpacing.pageHorizontal)
            .padding(.bottom, 18)
        }
    }

    // MARK: - Step 3: Initial Library Scan Progress

    private var step3InitialScan: some View {
        VStack(spacing: 24) {
            Spacer()

            ZStack {
                Circle()
                    .fill(palette.accentSoft)
                    .frame(width: 156, height: 156)
                ClayIconImage(
                    vm.isScanningLibrary ? AppAsset.mascotCloud : AppAsset.mascotCelebrate,
                    fallbackSymbol: "sparkles",
                    fallbackColor: palette.accent
                )
                .frame(width: 120, height: 120)
            }

            VStack(spacing: 8) {
                Text(vm.isScanningLibrary ? "正在建立启蒙曲库索引" : "曲库已准备就绪")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(palette.textPrimary)

                Text(vm.scanStatusText.isEmpty ? "自动过滤伴奏/慢速音轨并按路线精准归类" : vm.scanStatusText)
                    .font(AppTypography.bodyMeta)
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }

            HStack(spacing: 14) {
                scanStatTile(title: "已扫描目录", value: "\(vm.scanProgressFolders)")
                scanStatTile(title: "识别精选音频", value: "\(max(vm.scanProgressTracks, vm.tracks.count))")
            }
            .padding(.horizontal, AppSpacing.pageHorizontal)

            if vm.isScanningLibrary {
                ProgressView()
                    .scaleEffect(1.1)
                    .tint(palette.accent)
            }

            Spacer()

            bottomPrimaryButton(title: vm.isScanningLibrary ? "正在扫库…" : "开始今日磨耳朵") {
                vm.completeOnboarding()
            }
            .disabled(vm.isScanningLibrary)
            .opacity(vm.isScanningLibrary ? 0.6 : 1.0)
        }
    }

    // MARK: - Helpers

    private func scanStatTile(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(palette.accent)
            Text(title)
                .font(AppTypography.bodyMeta)
                .foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.tile, style: .continuous)
                .fill(palette.cardElevated)
                .overlay(
                    RoundedRectangle(cornerRadius: AppRadius.tile, style: .continuous)
                        .strokeBorder(palette.borderHairline, lineWidth: 1)
                )
        )
    }

    private func formField(title: String, placeholder: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(palette.textSecondary)
            TextField(placeholder, text: text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(keyboard)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(palette.textPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(palette.cardNeutral)
                )
        }
    }

    private func secureFormField(title: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(palette.textSecondary)
            SecureField(placeholder, text: text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(palette.textPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(palette.cardNeutral)
                )
        }
    }

    private func bottomPrimaryButton(title: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.medium()
            action()
        } label: {
            Text(title)
                .font(.system(size: 15.5, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(
                    Capsule()
                        .fill(palette.accentGradient)
                        .shadow(color: palette.accent.opacity(0.28), radius: 12, y: 6)
                )
        }
        .buttonStyle(SpringPressButtonStyle())
        .padding(.horizontal, AppSpacing.pageHorizontal)
        .padding(.bottom, 18)
    }
}
