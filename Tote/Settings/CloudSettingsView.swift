import SwiftUI

/// 「雲端上傳」頁：管理多組 R2／S3 設定。每一組在「傳送檔案」裡變成一個「上傳到〇〇」
struct CloudSettings: View {
    @State private var profiles = CloudProfileStore.load()
    @State private var editing: CloudProfile?
    @State private var deleting: CloudProfile?

    var body: some View {
        Form {
            Section {
                if profiles.isEmpty {
                    Text("還沒有設定。按「新增」選擇服務，填好後在暫存框的「傳送」裡就會多一個「上傳到〇〇」。")
                        .foregroundStyle(.secondary)
                }
                ForEach(profiles) { profile in
                    CloudProfileRow(profile: profile, edit: { editing = profile }, delete: { deleting = profile })
                }
                Menu("新增…") {
                    ForEach(CloudProfile.Preset.allCases) { preset in
                        Button(preset.title) { editing = CloudProfile.make(preset) }
                    }
                }
                .fixedSize()
            } header: {
                Text("雲端儲存空間")
            } footer: {
                Text("上傳後連結會自動複製。多個檔案要不要壓縮、連結的格式，在「傳送檔案」頁設定。密鑰存在 macOS 鑰匙圈。單一檔案目前最大 100 MB。")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("雲端上傳")
        .sheet(item: $editing) { profile in
            CloudProfileEditor(profile: profile, isNew: !profiles.contains { $0.id == profile.id }) { saved in
                if let index = profiles.firstIndex(where: { $0.id == saved.id }) {
                    profiles[index] = saved
                } else {
                    profiles.append(saved)
                }
                CloudProfileStore.save(profiles)
            }
        }
        .confirmationDialog("刪除「\(deleting?.name ?? "")」？", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        )) {
            Button("刪除", role: .destructive) {
                guard let profile = deleting else { return }
                profiles.removeAll { $0.id == profile.id }
                CloudProfileStore.save(profiles)
                CloudSecrets.delete(for: profile.id)
            }
        } message: {
            Text("只會刪除 Tote 裡的這組設定和密鑰，已經上傳的檔案不受影響。")
        }
    }
}

private struct CloudProfileRow: View {
    let profile: CloudProfile
    let edit: () -> Void
    let delete: () -> Void

    var body: some View {
        let ready = profile.isReady
        HStack(spacing: 10) {
            Image(systemName: ready ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(ready ? Color.green : Color.orange)
                .font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text(profile.name)
                Text(ready ? "\(profile.bucket)・\(profile.linkMode == .publicURL ? "公開網址" : "臨時連結 \(expiryText(profile.expiryHours))")"
                           : "設定還沒完成")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("編輯…", action: edit).buttonStyle(.link).foregroundStyle(Brand.accent)
            Button(role: .destructive, action: delete) {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help("刪除這組設定")
        }
    }
}

private func expiryText(_ hours: Int) -> String {
    hours % 24 == 0 ? "\(hours / 24) 天" : "\(hours) 小時"
}

/// 新增或編輯一組設定
private struct CloudProfileEditor: View {
    @State var profile: CloudProfile
    let isNew: Bool
    let onSave: (CloudProfile) -> Void
    @Environment(\.dismiss) private var dismiss

    /// 新輸入的密鑰；空的代表沿用鑰匙圈裡的
    @State private var secret = ""
    @State private var testing = false
    @State private var testResult: (ok: Bool, text: String)?

    private var hasStoredSecret: Bool { !isNew && profile.hasSecret }
    private var trimmedSecret: String { secret.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// 畫面判斷只看「有沒有存過」，不讀鑰匙圈（每次重畫都讀會很慢）
    private var hasSecret: Bool { !trimmedSecret.isEmpty || hasStoredSecret }
    private var canSave: Bool { missing.isEmpty }

    /// 還缺的欄位：顯示在「測試連線」下面，不然按鈕變灰卻不知道為什麼
    private var missing: [String] {
        var fields = profile.missingFields
        if profile.name.trimmingCharacters(in: .whitespaces).isEmpty { fields.insert("名稱", at: 0) }
        if !hasSecret { fields.append("密鑰") }
        return fields
    }

    private static let expiryChoices = [1, 6, 24, 72, 168]

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("名稱", text: $profile.name, prompt: Text("例如：公司 R2"))
                } footer: {
                    Text("會顯示成「上傳到 \(profile.name.isEmpty ? "〇〇" : profile.name)」").foregroundStyle(.secondary)
                }

                Section {
                    TextField("服務網址", text: $profile.endpoint, prompt: Text(profile.provider.endpointExample))
                    TextField("區域", text: $profile.region, prompt: Text("R2 填 auto"))
                    TextField("儲存桶", text: $profile.bucket)
                    TextField("存取金鑰 ID", text: $profile.accessKeyID)
                    SecureField("密鑰", text: $secret, prompt: Text(hasStoredSecret ? "已儲存（不改就留空）" : ""))
                    Picker("網址樣式", selection: $profile.pathStyle) {
                        Text("路徑式（R2、MinIO）").tag(true)
                        Text("虛擬主機式（AWS）").tag(false)
                    }
                } header: {
                    Text("連線")
                } footer: {
                    Text(helpText).foregroundStyle(.secondary)
                }

                Section {
                    TextField("放在資料夾", text: $profile.prefix, prompt: Text("例如 tote/，空白就放最上層"))
                    Picker("連結", selection: $profile.linkMode) {
                        Text("臨時連結（到期失效）").tag(CloudProfile.LinkMode.presigned)
                        Text("公開網址（永久）").tag(CloudProfile.LinkMode.publicURL)
                    }
                    if profile.linkMode == .presigned {
                        Picker("有效時間", selection: $profile.expiryHours) {
                            ForEach(Self.expiryChoices, id: \.self) { Text(expiryText($0)).tag($0) }
                        }
                    } else {
                        TextField("公開網址", text: $profile.publicBaseURL, prompt: Text("https://files.example.com"))
                    }
                } header: {
                    Text("上傳後的連結")
                } footer: {
                    Text(profile.linkMode == .presigned
                         ? "儲存桶不用公開，拿到連結的人在有效時間內可以下載。"
                         : "儲存桶要綁自己的網域或開啟公開存取（R2：儲存桶設定 → 自訂網域或 r2.dev）。連結不會過期。")
                        .foregroundStyle(.secondary)
                }

                Section {
                    HStack {
                        Button("測試連線") { test() }
                            .disabled(!missing.isEmpty || testing)
                        if testing { ProgressView().controlSize(.small) }
                        if let result = testResult {
                            Label(result.text, systemImage: result.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(result.ok ? Color.green : Color.red)
                                .font(.callout)
                                .lineLimit(3)
                        }
                    }
                } footer: {
                    if missing.isEmpty {
                        Text("會上傳一個很小的測試檔再刪掉。").foregroundStyle(.secondary)
                    } else {
                        Label("還缺：\(missing.joined(separator: "、"))", systemImage: "exclamationmark.circle")
                            .foregroundStyle(.orange)
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("取消", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("儲存") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
            .padding(16)
        }
        .frame(width: 540, height: 640)
        .onChange(of: profile.endpoint) { _, value in splitBucket(from: value) }
    }

    /// Cloudflare 顯示的「S3 API」網址結尾帶了儲存桶名稱：貼上時自動拆到「儲存桶」欄位
    private func splitBucket(from endpoint: String) {
        guard let url = URL(string: endpoint.trimmingCharacters(in: .whitespaces)), url.host != nil else { return }
        let parts = url.path.split(separator: "/")
        guard parts.count == 1 else { return }
        if profile.bucket.isEmpty { profile.bucket = String(parts[0]) }
        if profile.bucket == parts[0], var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            components.path = ""
            profile.endpoint = components.string ?? endpoint
        }
    }

    private var helpText: String {
        switch profile.provider {
        case .r2:
            return "在 Cloudflare 後台「R2 → 管理 API 權杖」建立「物件讀寫」權杖，會拿到存取金鑰 ID 和密鑰；服務網址是儲存桶設定頁的「S3 API」，整串貼上就好，結尾的儲存桶名稱會自動拆到「儲存桶」。"
        case .aws:
            return "服務網址和區域要對應儲存桶所在的區域，例如 https://s3.ap-northeast-1.amazonaws.com 配 ap-northeast-1。金鑰在 IAM 建立，需要 s3:PutObject 權限。"
        case .other:
            return "填服務商提供的 S3 相容網址、區域和金鑰。"
        }
    }

    private func test() {
        // 真的要連線才讀鑰匙圈
        guard let secret = trimmedSecret.isEmpty ? CloudSecrets.read(for: profile.id) : trimmedSecret else {
            testResult = (false, "讀不到已儲存的密鑰，請重新輸入")
            return
        }
        testing = true
        testResult = nil
        let client = S3Client(profile: profile, secret: secret)
        Task {
            do {
                try await client.testConnection()
                testResult = (true, "連線成功，可以上傳")
            } catch {
                testResult = (false, error.localizedDescription)
            }
            testing = false
        }
    }

    private func save() {
        var saved = profile.cleaned()
        if !trimmedSecret.isEmpty { saved.hasSecret = CloudSecrets.save(trimmedSecret, for: profile.id) }
        onSave(saved)
        dismiss()
    }
}
