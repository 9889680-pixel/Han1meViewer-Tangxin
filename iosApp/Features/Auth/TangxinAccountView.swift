import SwiftUI

/// 糖心Vlog 接口使用内置 Token：不需要网页账号登录，Token 失效时自动从 splash 接口重新获取。
struct TangxinAccountView: View {
    var body: some View {
        List {
            Section {
                Label("Token 已内置，无需登录", systemImage: "checkmark.seal.fill")
                Text("糖心接口的 Token 已内置在 App 中；失效时会自动重新获取并注入，无需手动操作。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("当前站点") {
                Text(verbatim: AppDomain.currentHost)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("账号登录")
        .navigationBarTitleDisplayMode(.inline)
    }
}
