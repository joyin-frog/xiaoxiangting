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

    @State private var activePickerMode: DocumentImportMode? = nil
    @State private var showBaiduPanSheet: Bool = false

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
                        vm.completeOnboarding()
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
                    step2ChooseAudioSource
                        .tag(1)
                    step3CloudSetup
                        .tag(2)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .animation(AppSpring.soft, value: step)
                .onChange(of: step) { oldStep, newStep in
                    if oldStep == 0 && newStep != 0 && vm.settings.activeStageId != selectedStageId {
                        vm.setActiveStage(selectedStageId)
                    }
                }
            }
        }
        .onAppear {
            selectedStageId = vm.settings.activeStageId
            lanURL = vm.settings.webdavLanBaseURL ?? ""
            wanURL = vm.settings.webdavWanBaseURL ?? ""
            rootPath = vm.settings.webdavRootPath
            username = vm.settings.webdavUsername ?? ""
            password = vm.webdavPassword
            vm.clearConnectionTestState()
        }
        .sheet(item: $activePickerMode) { mode in
            DocumentImportPicker(mode: mode) { urls in
                Task {
                    let result = await vm.importLocalAudioURLs(urls)
                    if !result.importedTracks.isEmpty {
                        vm.completeOnboarding()
                    }
                }
            }
        }
        .sheet(isPresented: $showBaiduPanSheet) {
            BaiduPanConfigSheet(vm: vm)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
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

                    Text("选择当前启蒙阶段")
                        .font(AppTypography.pageTitle)
                        .foregroundStyle(palette.textPrimary)

                    VStack(spacing: 10) {
                        ForEach(selectableStages) { stage in
                            let selected = selectedStageId == stage.id
                            let style = stage.themeStyle
                            Button {
                                Haptics.selection()
                                selectedStageId = stage.id
                                vm.setActiveStage(stage.id)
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
                                        Text("\(stage.targetHoursMin ?? 60)H · \(stage.phaseTarget)")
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

            bottomPrimaryButton(title: "下一步") {
                vm.setActiveStage(selectedStageId)
                withAnimation(AppSpring.soft) { step = 1 }
            }
        }
    }

    // MARK: - Step 2: Choose Audio Source

    private var step2ChooseAudioSource: some View {
        VStack(spacing: 14) {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("选择音频来源")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.textPrimary)
                        .padding(.top, 10)

                    // Card 1: Phone Local Import (Recommended)
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            sourceIcon("iphone.and.arrow.forward", tint: palette.accent, bg: palette.accentSoft)
                            HStack(spacing: 6) {
                                Text("从手机导入")
                                    .font(.system(size: 15.5, weight: .bold))
                                    .foregroundStyle(palette.textPrimary)
                                Text("推荐")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(palette.qualifiedText)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(palette.qualifiedBg))
                            }
                        }

                        HStack(spacing: 10) {
                            Button {
                                Haptics.medium()
                                activePickerMode = .folders
                            } label: {
                                Text("选整个文件夹")
                                    .font(.system(size: 13.5, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(palette.accentGradient))
                            }
                            .buttonStyle(SpringPressButtonStyle())

                            Button {
                                Haptics.light()
                                activePickerMode = .audioFiles
                            } label: {
                                Text("选音频文件")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(palette.accent)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(palette.accentSoft))
                            }
                            .buttonStyle(SpringPressButtonStyle())
                        }
                    }
                    .padding(16)
                    .background(cardSurface)

                    // Card 2: Companion-only / Built-in Sample
                    Button {
                        Haptics.light()
                        vm.completeOnboarding()
                    } label: {
                        HStack(spacing: 12) {
                            sourceIcon("book.closed.fill", tint: Color(hex: "#D97706"), bg: Color(hex: "#F59E0B", alpha: palette.isNight ? 0.22 : 0.14))
                            Text("只记陪读 / 先体验")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(palette.textPrimary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.textSecondary)
                        }
                        .padding(16)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(SpringPressButtonStyle(pressedScale: 0.98))
                    .background(cardSurface)

                    // Card 3: Baidu Pan
                    Button {
                        Haptics.light()
                        showBaiduPanSheet = true
                    } label: {
                        HStack(spacing: 12) {
                            sourceIcon("cloud.fill", tint: Color(hex: "#2563EB"), bg: Color(hex: "#2563EB", alpha: palette.isNight ? 0.22 : 0.12))
                            Text("百度网盘")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(palette.textPrimary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.textSecondary)
                        }
                        .padding(16)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(SpringPressButtonStyle(pressedScale: 0.98))
                    .background(cardSurface)

                    // Card 4: Family Cloud / NAS
                    Button {
                        Haptics.light()
                        withAnimation(AppSpring.soft) { step = 2 }
                    } label: {
                        HStack(spacing: 12) {
                            sourceIcon("externaldrive.connected.to.line.below", tint: palette.textSecondary, bg: palette.isNight ? Color.white.opacity(0.08) : Color.black.opacity(0.05))
                            HStack(spacing: 6) {
                                Text("家庭云盘")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(palette.textPrimary)
                                Text("WebDAV")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(palette.textSecondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(palette.isNight ? Color.white.opacity(0.08) : Color.black.opacity(0.06)))
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.textSecondary)
                        }
                        .padding(16)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(SpringPressButtonStyle(pressedScale: 0.98))
                    .background(cardSurface)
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
                    vm.completeOnboarding()
                } label: {
                    Text(vm.hasRealAudioLibrary ? "进入小象听" : "直接开始")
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

    // MARK: - Step 3: Family Cloud (WebDAV) Configuration

    private var hasWebDAVHost: Bool {
        !lanURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            !wanURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var step3CloudSetup: some View {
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

                        Text("家庭云盘（WebDAV）")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.textPrimary)
                    }
                    .padding(.top, 8)

                    VStack(spacing: 12) {
                        formField(title: "局域网地址", placeholder: "http://192.168.1.10:5005", text: $lanURL, keyboard: .URL)
                        formField(title: "外网地址（可选）", placeholder: "https://nas.example.com:5006", text: $wanURL, keyboard: .URL)
                        formField(title: "音频根目录", placeholder: "/英语启蒙", text: $rootPath, keyboard: .default)
                        formField(title: "账号", placeholder: "webdav_user", text: $username, keyboard: .default)
                        secureFormField(title: "密码", placeholder: "请输入密码", text: $password)
                    }
                    .padding(16)
                    .background(cardSurface)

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
                                ProgressView().tint(palette.accent)
                            } else {
                                Image(systemName: "antenna.radiowaves.left.and.right")
                            }
                            Text(vm.isTestingConnection ? "正在测试连通性…" : "测试连接")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .foregroundStyle(palette.accent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(RoundedRectangle(cornerRadius: AppRadius.strip, style: .continuous).fill(palette.accentSoft))
                    }
                    .disabled(vm.isTestingConnection || !hasWebDAVHost)
                    .opacity(hasWebDAVHost ? 1 : 0.45)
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
                    withAnimation(AppSpring.soft) { step = 1 }
                } label: {
                    Text("返回")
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
                    vm.completeOnboarding()
                    Task { await vm.scanNASLibrary() }
                } label: {
                    Text("保存并扫描曲库")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(Capsule().fill(palette.accentGradient))
                }
                .disabled(!hasWebDAVHost)
                .opacity(hasWebDAVHost ? 1 : 0.45)
                .buttonStyle(SpringPressButtonStyle())
            }
            .padding(.horizontal, AppSpacing.pageHorizontal)
            .padding(.bottom, 18)
        }
    }

    // MARK: - Helpers

    private var cardSurface: some View {
        RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
            .fill(palette.cardElevated)
            .overlay(
                RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                    .strokeBorder(palette.borderHairline, lineWidth: 1)
            )
    }

    private func sourceIcon(_ systemName: String, tint: Color, bg: Color) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 40, height: 40)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(bg))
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
