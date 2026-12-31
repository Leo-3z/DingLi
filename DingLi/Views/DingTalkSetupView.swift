import SwiftUI
import UIKit

struct DingTalkSetupView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var server = "https://calendar.dingtalk.com/dav/"
    @State private var username = ""
    @State private var password = ""
    @State private var errorMessage: String?
    @State private var isWorking = false
    @State private var didLoad = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("服务器地址", text: $server)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    TextField("CalDAV 用户名", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("CalDAV 专用密码", text: $password)
                        .textContentType(.password)
                } header: {
                    Text("连接信息")
                } footer: {
                    Text("钉钉默认服务器为 calendar.dingtalk.com。请使用钉钉日历生成的应用专用密码，不要填写钉钉登录密码。")
                }

                Section {
                    Button {
                        openDingTalk()
                    } label: {
                        Label("打开钉钉", systemImage: "arrow.up.right.square")
                    }

                    DisclosureGroup("如何获取 CalDAV 凭据") {
                        VStack(alignment: .leading, spacing: 10) {
                            instruction(1, "打开钉钉，进入「日历」")
                            instruction(2, "点击右上角菜单，进入「日历设置」")
                            instruction(3, "找到「CalDAV 同步」，选择 Android 设备")
                            instruction(4, "生成并复制用户名、专用密码和服务器地址")
                        }
                        .padding(.vertical, 8)
                    }
                } header: {
                    Text("获取凭据")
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
                        submit()
                    } label: {
                        HStack(spacing: 8) {
                            if isWorking {
                                ProgressView()
                                    .tint(.white)
                                    .controlSize(.small)
                            }
                            Text(isWorking ? "正在验证并同步" : "测试连接并保存")
                        }
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                    }
                    .listRowBackground(AppTheme.primary)
                    .disabled(isWorking || server.isEmpty || username.isEmpty || password.isEmpty)
                }

                Section {
                    Label("凭据仅保存在本机 Keychain", systemImage: "lock.shield")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .navigationTitle("连接钉钉日历")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                    .disabled(isWorking)
                }
            }
            .onAppear {
                guard !didLoad else {
                    return
                }
                didLoad = true
                server = model.settings.calDAVServer
                username = model.settings.calDAVUsername
                password = model.savedDingTalkPassword()
            }
        }
    }

    private func instruction(_ index: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Text("\(index)")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(AppTheme.primary)
                .clipShape(Circle())
            Text(text)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(AppTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func submit() {
        guard !isWorking else {
            return
        }
        isWorking = true
        errorMessage = nil
        Task {
            let error = await model.connectDingTalk(
                server: server,
                username: username,
                password: password
            )
            await MainActor.run {
                isWorking = false
                if let error {
                    errorMessage = error
                } else {
                    dismiss()
                }
            }
        }
    }

    private func openDingTalk() {
        guard let url = URL(string: "dingtalk://dingtalkclient/action/openapp") else {
            return
        }
        UIApplication.shared.open(url)
    }
}
