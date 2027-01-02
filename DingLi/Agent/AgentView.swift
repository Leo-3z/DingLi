import PhotosUI
import SwiftUI
import UIKit

private struct PendingAgentImage: Identifiable {
    let id = UUID()
    let preview: UIImage
    let payload: AgentImagePayload
    let byteCount: Int
}

private struct AgentQuickAction: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let prompt: String?
    let opensImagePicker: Bool
}

struct AgentView: View {
    @ObservedObject private var model: AppModel
    @StateObject private var viewModel: AgentViewModel
    @State private var draft = ""
    @State private var isShowingSettings = false
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var pendingImages: [PendingAgentImage] = []
    @State private var isProcessingImages = false
    @State private var attachmentError: String?
    @FocusState private var isComposerFocused: Bool
    private let imageProcessor = AgentImageProcessor()

    private let quickActions = [
        AgentQuickAction(
            id: "tomorrow-shift",
            title: "明天几点上班？",
            symbol: "clock.badge.checkmark",
            prompt: "明天几点上班？",
            opensImagePicker: false
        ),
        AgentQuickAction(
            id: "next-rest",
            title: "下一个休息日是什么时候？",
            symbol: "sun.max",
            prompt: "下一个休息日是什么时候？",
            opensImagePicker: false
        ),
        AgentQuickAction(
            id: "week-summary",
            title: "总结本周安排。",
            symbol: "list.bullet.clipboard",
            prompt: "总结本周安排。",
            opensImagePicker: false
        ),
        AgentQuickAction(
            id: "recognize-image",
            title: "识别这张排班表。",
            symbol: "text.viewfinder",
            prompt: nil,
            opensImagePicker: true
        )
    ]

    init(model: AppModel) {
        _model = ObservedObject(wrappedValue: model)
        _viewModel = StateObject(
            wrappedValue: AgentViewModel(
                snapshotProvider: { model.finalScheduleSnapshot },
                calendarProvider: { model.calendar },
                todayProvider: { model.today },
                applyShiftOverride: { date, preset in
                    model.applyShiftOverride(on: date, preset: preset)
                },
                restoreShiftOverride: { date in
                    model.restoreShiftOverride(on: date)
                },
                hasShiftOverride: { date in
                    model.hasShiftOverride(on: date)
                },
                rawShiftProvider: { date in
                    model.rawShift(on: date)
                },
                proactiveSettingsSummary: {
                    model.proactiveSettingsSummary()
                },
                applyProactiveChanges: { changes in
                    await model.applyProactiveChanges(changes)
                }
            )
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            if !viewModel.isCloudConsentGranted {
                consentCard
                    .padding(.horizontal, 20)
                    .padding(.bottom, 10)
            } else if !viewModel.isConfigured {
                proxyPrompt
                    .padding(.horizontal, 20)
                    .padding(.bottom, 10)
            }

            Divider()
                .overlay(AppTheme.separator.opacity(0.35))

            conversation
        }
        .background(AppTheme.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                if let proposal = viewModel.pendingShiftProposal {
                    proposalConfirmationCard(proposal)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(AppTheme.background)
                }
                if let proposal = viewModel.pendingProactiveProposal {
                    proactiveProposalCard(proposal)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(AppTheme.background)
                }
                composer
            }
        }
        .sheet(isPresented: $isShowingSettings) {
            AgentSettingsView(viewModel: viewModel)
        }
        .onChange(of: selectedPhotoItems) { _, items in
            guard !items.isEmpty else {
                return
            }
            Task {
                await processSelectedPhotos(items)
            }
        }
        .onChange(of: viewModel.provider) { _, _ in
            pendingImages = []
            selectedPhotoItems = []
            attachmentError = nil
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Agent")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)
                HStack(spacing: 6) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 6, height: 6)
                    Text(statusText)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }

            Spacer(minLength: 8)

            Button {
                viewModel.clearConversation()
            } label: {
                Image(systemName: "square.and.pencil")
            }
            .buttonStyle(IconActionButtonStyle())
            .disabled(viewModel.messages.isEmpty || viewModel.isSending)
            .opacity(viewModel.messages.isEmpty ? 0.45 : 1)
            .accessibilityLabel("新对话")

            Button {
                isShowingSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
            }
            .buttonStyle(IconActionButtonStyle())
            .disabled(viewModel.isSending)
            .accessibilityLabel("Agent 设置")
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 12)
    }

    private var statusText: String {
        if viewModel.isCloudConsentGranted {
            guard viewModel.isConfigured else {
                return "已授权 · 尚未完成模型连接"
            }
            let connection = viewModel.connectionMode == .direct ? "直连" : "代理"
            return "已授权 · \(viewModel.provider.title) · \(connection)"
        }
        return "云端查询未授权"
    }

    private var statusColor: Color {
        if viewModel.isCloudConsentGranted && viewModel.isConfigured {
            return AppTheme.primary
        }
        return viewModel.isCloudConsentGranted ? AppTheme.gold : AppTheme.textTertiary
    }

    private var consentCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(AppTheme.primary.opacity(0.11))
                    Image(systemName: "cloud")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(AppTheme.primary)
                }
                .frame(width: 38, height: 38)

                VStack(alignment: .leading, spacing: 2) {
                    Text("云端查询授权")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text("对话、附图与按需查询结果会发送到所选 AI 服务")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 6)
                Toggle(
                    "",
                    isOn: Binding(
                        get: { viewModel.isCloudConsentGranted },
                        set: { viewModel.setCloudConsent($0) }
                    )
                )
                .labelsHidden()
                .accessibilityLabel("云端查询授权")
                .tint(AppTheme.primary)
                .disabled(viewModel.isSending)
            }

            Label("附图和查询结果仅在本次请求中发送，不会修改日程与班次。", systemImage: "lock.shield")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(AppTheme.textSecondary)
        }
        .padding(14)
        .background(AppTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var proxyPrompt: some View {
        Button {
            isShowingSettings = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "server.rack")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppTheme.gold)
                Text(
                    viewModel.connectionMode == .direct
                        ? "尚未配置 API Key 与模型服务"
                        : "尚未配置 Agent 代理服务"
                )
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer(minLength: 6)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(AppTheme.textTertiary)
            }
            .padding(.horizontal, 14)
            .frame(height: 46)
            .background(AppTheme.gold.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 16) {
                    if viewModel.messages.isEmpty {
                        emptyConversation
                    } else {
                        ForEach(viewModel.messages) { message in
                            messageBubble(message)
                                .id(message.id)
                        }
                    }

                    if viewModel.isSending {
                        HStack {
                            typingIndicator
                            Spacer(minLength: 50)
                        }
                        .id("typing-indicator")
                    }

                    Color.clear
                        .frame(height: 1)
                        .id("conversation-bottom")
                }
                .padding(.horizontal, 16)
                .padding(.top, 18)
                .padding(.bottom, 10)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: viewModel.messages) { _, _ in
                scrollToBottom(proxy)
            }
            .onChange(of: viewModel.isSending) { _, _ in
                scrollToBottom(proxy)
            }
            .onChange(of: isComposerFocused) { _, focused in
                if focused {
                    scrollToBottom(proxy)
                }
            }
        }
    }

    private var emptyConversation: some View {
        VStack(spacing: 22) {
            VStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(AppTheme.primary.opacity(0.11))
                    Image(systemName: "sparkles")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(AppTheme.primary)
                }
                .frame(width: 64, height: 64)

                Text("钉历 Agent")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)
                Text("查询日程与排班，也可以结合图片提问。")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(AppTheme.textSecondary)
                    .multilineTextAlignment(.center)
            }

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 10),
                    GridItem(.flexible(), spacing: 10)
                ],
                spacing: 10
            ) {
                ForEach(quickActions) { action in
                    quickActionView(action)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 4)
        .padding(.top, 28)
        .padding(.bottom, 20)
    }

    @ViewBuilder
    private func quickActionView(_ action: AgentQuickAction) -> some View {
        if action.opensImagePicker {
            PhotosPicker(
                selection: $selectedPhotoItems,
                maxSelectionCount: max(
                    1,
                    AgentImageProcessor.maxImageCount - pendingImages.count
                ),
                matching: .images,
                photoLibrary: .shared()
            ) {
                quickActionLabel(action, isEnabled: canAttachImages)
            }
            .buttonStyle(.plain)
            .disabled(!canAttachImages)
        } else if let prompt = action.prompt {
            Button {
                Task { await viewModel.send(prompt) }
            } label: {
                quickActionLabel(action, isEnabled: viewModel.canSend)
            }
            .buttonStyle(.plain)
            .disabled(!viewModel.canSend)
        }
    }

    private func quickActionLabel(
        _ action: AgentQuickAction,
        isEnabled: Bool
    ) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: action.symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isEnabled ? AppTheme.primary : AppTheme.textTertiary)
                .frame(width: 18)
                .padding(.top, 1)
            Text(action.title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isEnabled ? AppTheme.textPrimary : AppTheme.textSecondary)
                .multilineTextAlignment(.leading)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 58, alignment: .topLeading)
        .background(AppTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(
                    isEnabled
                        ? AppTheme.separator.opacity(0.28)
                        : AppTheme.separator.opacity(0.15),
                    lineWidth: 0.6
                )
        }
    }

    @ViewBuilder
    private func messageBubble(_ message: AgentChatMessage) -> some View {
        if let activity = message.toolActivity {
            HStack(alignment: .top, spacing: 8) {
                assistantAvatar
                AgentToolActivityView(activity: activity)
                Spacer(minLength: 18)
            }
        } else if message.role == .user {
            HStack(alignment: .bottom, spacing: 0) {
                Spacer(minLength: 46)
                VStack(alignment: .trailing, spacing: 6) {
                    if !message.images.isEmpty {
                        messageImagesView(message.images)
                    }
                    if !message.text.isEmpty {
                        Text(message.text)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 9)
                            .background(AppTheme.primary)
                            .clipShape(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                            )
                    }
                }
            }
        } else {
            HStack(alignment: .top, spacing: 8) {
                assistantAvatar
                Group {
                    if message.isError {
                        Text(message.text)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(AppTheme.textPrimary)
                            .padding(11)
                            .background(AppTheme.coral.opacity(0.1))
                            .clipShape(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(AppTheme.coral.opacity(0.3), lineWidth: 0.7)
                            }
                    } else {
                        AgentMarkdownView(text: message.text)
                    }
                }
                Spacer(minLength: 18)
            }
        }
    }

    private var assistantAvatar: some View {
        ZStack {
            Circle()
                .fill(AppTheme.primary.opacity(0.12))
            Image(systemName: "sparkles")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(AppTheme.primary)
        }
        .frame(width: 26, height: 26)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func messageImagesView(_ images: [AgentChatImage]) -> some View {
        if images.count == 1, let image = images.first {
            messageImageView(image, width: 204, height: 138)
        } else {
            LazyVGrid(
                columns: [
                    GridItem(.fixed(96), spacing: 4),
                    GridItem(.fixed(96), spacing: 4)
                ],
                spacing: 4
            ) {
                ForEach(images) { image in
                    messageImageView(image, width: 96, height: 96)
                }
            }
            .frame(width: 196)
        }
    }

    @ViewBuilder
    private func messageImageView(
        _ image: AgentChatImage,
        width: CGFloat,
        height: CGFloat
    ) -> some View {
        if let uiImage = UIImage(data: image.data) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFill()
                .frame(width: width, height: height)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.white.opacity(0.22), lineWidth: 0.6)
                }
        } else {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(AppTheme.fill)
                .frame(width: width, height: height)
                .overlay {
                    Image(systemName: "photo")
                        .foregroundStyle(AppTheme.textTertiary)
                }
        }
    }

    private var typingIndicator: some View {
        HStack(alignment: .top, spacing: 8) {
            assistantAvatar
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                    .tint(AppTheme.primary)
                Text(analyzingImages ? "正在理解图片" : "正在思考")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(AppTheme.textSecondary)
            }
            .padding(.horizontal, 13)
            .frame(height: 34)
            .background(AppTheme.fill.opacity(0.55))
            .clipShape(Capsule())
        }
    }

    private var analyzingImages: Bool {
        viewModel.messages.last(where: { $0.role == .user })?.images.isEmpty == false
    }

    private func proposalConfirmationCard(_ proposal: AgentShiftProposal) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "checkmark.shield")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AppTheme.gold)
                    .frame(width: 28, height: 28)
                    .background(AppTheme.gold.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(proposal.title)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text(proposal.detail)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(AppTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("仅保存为本地覆盖，不会修改钉钉原始排班。")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(AppTheme.textTertiary)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 9) {
                Button("取消") {
                    viewModel.cancelPendingShiftProposal()
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppTheme.textSecondary)
                .frame(maxWidth: .infinity)
                .frame(height: 38)
                .background(AppTheme.fill.opacity(0.6))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                Button("确认并保存") {
                    viewModel.confirmPendingShiftProposal()
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 38)
                .background(AppTheme.primary)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .padding(13)
        .background(AppTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(AppTheme.gold.opacity(0.35), lineWidth: 0.8)
        }
    }

    private func proactiveProposalCard(
        _ proposal: AgentProactiveSettingsProposal
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "bell.badge")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AppTheme.primary)
                    .frame(width: 28, height: 28)
                    .background(AppTheme.primary.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text("确认调整主动服务")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text(proposal.summaries.joined(separator: "；"))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(AppTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 9) {
                Button("取消") {
                    viewModel.cancelPendingProactiveProposal()
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppTheme.textSecondary)
                .frame(maxWidth: .infinity)
                .frame(height: 38)
                .background(AppTheme.fill.opacity(0.6))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                Button("确认并保存") {
                    Task { await viewModel.confirmPendingProactiveProposal() }
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 38)
                .background(AppTheme.primary)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .padding(13)
        .background(AppTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(AppTheme.primary.opacity(0.3), lineWidth: 0.8)
        }
    }

    private var composer: some View {
        VStack(spacing: 0) {
            Divider()
                .overlay(AppTheme.separator.opacity(0.35))

            VStack(alignment: .leading, spacing: 8) {
                if !pendingImages.isEmpty || isProcessingImages {
                    pendingImagesStrip
                }

                if let errorMessage = viewModel.errorMessage {
                    composerErrorRow(errorMessage) {
                        viewModel.dismissError()
                    }
                }

                if let attachmentError {
                    composerErrorRow(attachmentError) {
                        self.attachmentError = nil
                    }
                }

                HStack(alignment: .bottom, spacing: 6) {
                    PhotosPicker(
                        selection: $selectedPhotoItems,
                        maxSelectionCount: max(
                            1,
                            AgentImageProcessor.maxImageCount - pendingImages.count
                        ),
                        matching: .images,
                        photoLibrary: .shared()
                    ) {
                        ZStack {
                            if isProcessingImages {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Image(systemName: "photo.on.rectangle")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(
                                        canAttachImages
                                            ? AppTheme.primary
                                            : AppTheme.textTertiary
                                    )
                            }
                        }
                        .frame(width: 36, height: 36)
                        .background(AppTheme.fill.opacity(0.55))
                        .clipShape(Circle())
                    }
                    .disabled(!canAttachImages)
                    .accessibilityLabel("添加图片")

                    TextField(
                        composerPlaceholder,
                        text: $draft,
                        axis: .vertical
                    )
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1...5)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 8)
                    .focused($isComposerFocused)
                    .disabled(!viewModel.canSend)
                    .submitLabel(.send)
                    .onSubmit {
                        submit()
                    }

                    Button {
                        submit()
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(
                                canSubmit ? AppTheme.primary : AppTheme.textTertiary.opacity(0.45)
                            )
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSubmit)
                    .accessibilityLabel("发送")
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 6)
                .background(AppTheme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(AppTheme.separator.opacity(0.3), lineWidth: 0.6)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 8)
        }
        .background(AppTheme.background)
    }

    private var pendingImagesStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(pendingImages) { item in
                    ZStack(alignment: .topTrailing) {
                        Image(uiImage: item.preview)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 64, height: 64)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                        Button {
                            removePendingImage(item.id)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 20, height: 20)
                                .background(Color.black.opacity(0.68))
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .offset(x: 4, y: -4)
                        .accessibilityLabel("移除图片")
                    }
                    .padding(.top, 4)
                }

                if isProcessingImages {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                        Text("处理图片")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                    .frame(height: 64)
                }
            }
        }
    }

    private func composerErrorRow(
        _ message: String,
        onDismiss: @escaping () -> Void
    ) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppTheme.coral)
                .padding(.top, 1)
            Text(message)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(AppTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(AppTheme.textSecondary)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭提示")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(AppTheme.coral.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var canAttachImages: Bool {
        viewModel.canSend &&
            viewModel.provider.supportsImages &&
            !isProcessingImages &&
            pendingImages.count < AgentImageProcessor.maxImageCount
    }

    private var composerPlaceholder: String {
        guard viewModel.canSend else {
            return "开启授权并完成模型连接"
        }
        return pendingImages.isEmpty ? "输入问题" : "补充问题（可选）"
    }

    private var canSubmit: Bool {
        viewModel.canSend &&
            !isProcessingImages &&
            (!draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                !pendingImages.isEmpty)
    }

    private func submit() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !pendingImages.isEmpty, canSubmit else {
            return
        }
        let images = pendingImages.map(\.payload)
        draft = ""
        pendingImages = []
        selectedPhotoItems = []
        attachmentError = nil
        isComposerFocused = false
        Task { await viewModel.send(text, images: images) }
    }

    @MainActor
    private func processSelectedPhotos(_ items: [PhotosPickerItem]) async {
        guard !items.isEmpty else {
            return
        }
        isProcessingImages = true
        attachmentError = nil
        defer {
            isProcessingImages = false
            selectedPhotoItems = []
        }

        for item in items {
            guard pendingImages.count < AgentImageProcessor.maxImageCount else {
                break
            }
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    throw AgentImageProcessingError.unreadableImage
                }
                let processed = try await imageProcessor.process(data)
                let nextTotal = pendingImageBytes + processed.previewData.count
                guard nextTotal <= AgentImageProcessor.maxTotalBytes else {
                    attachmentError = "图片总大小不能超过 5 MB，请减少图片后重试"
                    break
                }
                guard let preview = UIImage(data: processed.previewData) else {
                    throw AgentImageProcessingError.unreadableImage
                }
                pendingImages.append(
                    PendingAgentImage(
                        preview: preview,
                        payload: processed.payload,
                        byteCount: processed.previewData.count
                    )
                )
            } catch {
                attachmentError = error.localizedDescription
            }
        }
    }

    private var pendingImageBytes: Int {
        pendingImages.reduce(0) { $0 + $1.byteCount }
    }

    private func removePendingImage(_ id: UUID) {
        pendingImages.removeAll { $0.id == id }
        attachmentError = nil
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        DispatchQueue.main.async {
            withAnimation(.snappy(duration: 0.25)) {
                proxy.scrollTo("conversation-bottom", anchor: .bottom)
            }
        }
    }
}

private struct AgentSettingsView: View {
    @ObservedObject var viewModel: AgentViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var connectionMode: AgentConnectionMode
    @State private var baseURL: String
    @State private var token = ""
    @State private var provider: AgentProviderKind
    @State private var model: String
    @State private var providerBaseURL: String
    @State private var providerAPIKey = ""
    @State private var hasSavedProviderKey: Bool
    @State private var errorMessage: String?
    @State private var isConfirmingRemoval = false

    init(viewModel: AgentViewModel) {
        self.viewModel = viewModel
        _connectionMode = State(initialValue: viewModel.connectionMode)
        _baseURL = State(initialValue: viewModel.proxyBaseURL)
        _provider = State(initialValue: viewModel.provider)
        _model = State(initialValue: viewModel.model)
        _providerBaseURL = State(initialValue: viewModel.providerBaseURL)
        _hasSavedProviderKey = State(
            initialValue: viewModel.hasProviderAPIKey(for: viewModel.provider)
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("连接方式", selection: $connectionMode) {
                        ForEach(AgentConnectionMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                } header: {
                    Text("连接方式")
                } footer: {
                    Text(
                        connectionMode == .direct
                            ? "无需部署 Node.js。API Key 仅保存在本机，并直接通过 HTTPS 请求模型服务商。"
                            : "使用你自行部署的 DingLi Agent Proxy，代理地址和令牌由你维护。"
                    )
                }

                Section {
                    Picker("服务商", selection: $provider) {
                        ForEach(availableProviders) { option in
                            Text(option.title).tag(option)
                        }
                    }

                    TextField("模型名称", text: $model)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    if connectionMode == .direct || provider.requiresBaseURL {
                        TextField(
                            provider.defaultBaseURL ?? "https://your-provider.example/v1",
                            text: $providerBaseURL
                        )
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                    } else if let defaultBaseURL = provider.defaultBaseURL {
                        HStack(spacing: 8) {
                            Text("默认接口")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(AppTheme.textSecondary)
                            Spacer(minLength: 8)
                            Text(defaultBaseURL)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(AppTheme.textTertiary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }

                    if !provider.supportsImages {
                        Label(
                            "当前服务仅支持文本与工具调用",
                            systemImage: "text.bubble"
                        )
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(AppTheme.textSecondary)
                    }

                    if connectionMode == .direct {
                        SecureField(
                            hasSavedProviderKey
                                ? "新 API Key（留空则保留）"
                                : "API Key",
                            text: $providerAPIKey
                        )
                        .textContentType(.password)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                        if hasSavedProviderKey {
                            Button(role: .destructive) {
                                viewModel.removeProviderAPIKey(for: provider)
                                providerAPIKey = ""
                                hasSavedProviderKey = false
                            } label: {
                                Label("清除当前服务商 API Key", systemImage: "key.slash")
                            }
                        }
                    } else {
                        Label(
                            "模型密钥由代理服务端配置，iOS 不会上传个人 API Key",
                            systemImage: "key.horizontal"
                        )
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(AppTheme.textSecondary)
                    }
                } header: {
                    Text("模型服务")
                } footer: {
                    Text(
                        connectionMode == .direct
                            ? "API Key 仅保存在本机 Keychain，并且只通过 HTTPS 直接发送给所选模型服务商。图片理解能力取决于所选模型。"
                            : "代理模式使用自建服务器环境变量中的模型密钥；个人 API Key 不会发送到代理。"
                    )
                }

                if connectionMode == .proxy {
                    Section {
                        TextField("https://agent.example.com", text: $baseURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                        SecureField(
                            viewModel.hasProxyToken ? "新代理令牌（留空则保留）" : "代理令牌",
                            text: $token
                        )
                        .textContentType(.password)
                    } header: {
                        Text("代理服务")
                    } footer: {
                        Text("代理令牌用于保护你自行部署的 Node.js 代理。模型服务商 API Key 请配置在代理服务端环境变量中。")
                    }
                }

                if let errorMessage {
                    Section {
                        ErrorBanner(message: errorMessage)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }

                Section {
                    Button {
                        save()
                    } label: {
                        Label("保存配置", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                    }
                    .listRowBackground(AppTheme.primary)
                }

                Section {
                    Button(role: .destructive) {
                        viewModel.clearConversation()
                    } label: {
                        Label("清除当前对话", systemImage: "square.and.pencil")
                    }
                    .disabled(viewModel.messages.isEmpty || viewModel.isSending)

                    if connectionMode == .proxy &&
                        (viewModel.hasProxyToken || !viewModel.proxyBaseURL.isEmpty) {
                        Button(role: .destructive) {
                            isConfirmingRemoval = true
                        } label: {
                            Label("移除代理配置", systemImage: "trash")
                        }
                        .disabled(viewModel.isSending)
                    }
                } header: {
                    Text("会话")
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .navigationTitle("Agent 设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onChange(of: connectionMode) { _, newMode in
                if newMode == .direct && !provider.supportsDirectConnection {
                    provider = .openAI
                    model = AgentProviderKind.openAI.defaultModel
                    providerBaseURL = AgentProviderKind.openAI.defaultBaseURL ?? ""
                } else if newMode == .direct && providerBaseURL.isEmpty {
                    providerBaseURL = provider.defaultBaseURL ?? ""
                }
                providerAPIKey = ""
                hasSavedProviderKey = viewModel.hasProviderAPIKey(for: provider)
                errorMessage = nil
            }
            .onChange(of: provider) { oldProvider, newProvider in
                let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmedModel.isEmpty || trimmedModel == oldProvider.defaultModel {
                    model = newProvider.defaultModel
                }
                if connectionMode == .direct {
                    providerBaseURL = newProvider.defaultBaseURL ?? ""
                } else if !newProvider.requiresBaseURL {
                    providerBaseURL = ""
                }
                providerAPIKey = ""
                hasSavedProviderKey = viewModel.hasProviderAPIKey(for: newProvider)
                errorMessage = nil
            }
            .confirmationDialog(
                "移除代理配置？",
                isPresented: $isConfirmingRemoval,
                titleVisibility: .visible
            ) {
                Button("移除配置与令牌", role: .destructive) {
                    viewModel.removeProxyConfiguration()
                    baseURL = ""
                    token = ""
                    dismiss()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("会删除本机保存的代理令牌和地址，不影响 API Key 直连配置。")
            }
        }
    }

    private var availableProviders: [AgentProviderKind] {
        connectionMode == .direct
            ? AgentProviderKind.directProviders
            : AgentProviderKind.allCases
    }

    private func save() {
        errorMessage = viewModel.saveConfiguration(
            baseURL: baseURL,
            newProxyToken: token,
            provider: provider,
            model: model,
            providerBaseURL: providerBaseURL,
            newProviderAPIKey: connectionMode == .direct ? providerAPIKey : "",
            connectionMode: connectionMode
        )
        if errorMessage == nil {
            dismiss()
        }
    }
}
