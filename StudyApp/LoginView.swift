import SwiftUI

// MARK: - 登录（Firebase Auth，邮箱 + 密码）
//
// 只在需要写云端时用（添加卡片、拖动排序）。登一次后凭证存钥匙串、自动续，
// 以后不用反复登。密码只进一次登录请求，不存盘、不进日志。

struct LoginView: View {
    @ObservedObject var auth: FirebaseAuthStore
    @Environment(\.dismiss) private var dismiss

    @State private var email = "mmmapr26@gmail.com"
    @State private var password = ""

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("登录后才能添加卡片、拖动排序并同步到网页。")
                    .appFont(15, .medium)
                    .foregroundColor(AppTheme.secondaryText)

                VStack(spacing: 12) {
                    TextField("邮箱", text: $email)
                        .appFont(16)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(12)
                        .background(AppTheme.noteBackground)
                        .cornerRadius(10)

                    SecureField("密码", text: $password)
                        .appFont(16)
                        .padding(12)
                        .background(AppTheme.noteBackground)
                        .cornerRadius(10)
                }

                if let error = auth.errorMessage {
                    Text(error)
                        .appFont(14, .medium)
                        .foregroundColor(.red)
                }

                Button(action: signIn) {
                    if auth.isBusy {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    } else {
                        Text("登录")
                            .appFont(16, .semibold)
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(AppTheme.blue)
                            .cornerRadius(10)
                    }
                }
                .disabled(auth.isBusy || email.isEmpty || password.isEmpty)
                .buttonStyle(.plain)

                Text("密码只用于这一次登录，不会保存在 App 里；登录凭证存在系统钥匙串，换设备要重新登。")
                    .appFont(12, .medium)
                    .foregroundColor(AppTheme.secondaryText)

                Spacer()
            }
            .padding(20)
            .navigationTitle("登录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .onChange(of: auth.isSignedIn) { signedIn in
                if signedIn { dismiss() }
            }
        }
    }

    private func signIn() {
        Task { await auth.signIn(email: email, password: password) }
    }
}
