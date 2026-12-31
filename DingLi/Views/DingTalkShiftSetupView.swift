import SwiftUI

struct DingTalkShiftSetupView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var mode: AttendanceSyncMode = .direct
    @State private var userID = ""
    @State private var operatorUserID = ""
    @State private var gatewayEndpoint = ""
    @State private var accessToken = ""
    @State private var gatewayToken = ""
    @State private var errorMessage: String?
    @State private var isWorking = false
    @State private var didLoad = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("同步方式", selection: $mode) {
                        ForEach(AttendanceSyncMode.remoteModes) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("接入方式")
                } footer: {
                    Text("钉钉排班属于考勤数据，需要使用企业内部应用及「考勤组管理/查询权限」，不能由日历 CalDAV 凭据读取。")
                }

                Section {
                    TextField("员工 userId", text: $userID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("操作人 userId", text: $operatorUserID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("人员信息")
                } footer: {
                    Text("操作人必须拥有考勤数据查询权限；通常可填写有权限的管理员或应用负责人 userId。")
                }

                if mode == .direct {
                    Section {
                        SecureField("企业应用 access_token", text: $accessToken)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    } header: {
                        Text("官方接口直连")
                    } footer: {
                        Text("直接调用 oapi.dingtalk.com 的 listbydays 与 shift/query 接口。企业 access_token 通常约 2 小时过期，过期后需重新填写；长期自动同步建议使用 HTTPS 网关。")
                    }

                    Section {
                        Label("需开通 qyapi_attendance_group_manage", systemImage: "checkmark.shield")
                        Label("建议同时开通 qyapi_attendance_group_read 与 qyapi_base", systemImage: "checkmark.circle")
                        Label("AppSecret 不保存在 App 中", systemImage: "key.horizontal")
                    } header: {
                        Text("权限要求")
                    }
                } else {
                    Section {
                        TextField("https://example.com/shifts", text: $gatewayEndpoint)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                        SecureField("网关 Bearer Token（可选）", text: $gatewayToken)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    } header: {
                        Text("HTTPS 排班网关")
                    } footer: {
                        Text("网关负责保存 AppKey/AppSecret、刷新企业 token，并返回标准化 shifts JSON。工程内的 Bridge/dingtalk-shift-gateway.mjs 可直接部署为网关。")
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
                        submit()
                    } label: {
                        HStack(spacing: 8) {
                            if isWorking {
                                ProgressView()
                                    .tint(.white)
                                    .controlSize(.small)
                            }
                            Text(isWorking ? "正在验证并同步排班" : "测试连接并保存")
                        }
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                    }
                    .listRowBackground(AppTheme.primary)
                    .disabled(isWorking || userID.isEmpty || operatorUserID.isEmpty)
                }

                Section {
                    Label("班次会显示在今日页、月历和桌面小组件", systemImage: "calendar.badge.clock")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(AppTheme.textSecondary)
                    Label("同步的是计划班次，不包含实际打卡结果", systemImage: "clock.badge.checkmark")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .navigationTitle("连接钉钉排班")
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
                let attendance = model.settings.attendance
                mode = attendance.mode
                userID = attendance.userID
                operatorUserID = attendance.operatorUserID
                gatewayEndpoint = attendance.gatewayEndpoint
                accessToken = model.savedAttendanceAccessToken()
                gatewayToken = model.savedAttendanceGatewayToken()
            }
        }
    }

    private func submit() {
        guard !isWorking else {
            return
        }
        isWorking = true
        errorMessage = nil
        Task {
            let error = await model.connectAttendance(
                mode: mode,
                userID: userID,
                operatorUserID: operatorUserID,
                gatewayEndpoint: gatewayEndpoint,
                accessToken: accessToken,
                gatewayToken: gatewayToken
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
}
