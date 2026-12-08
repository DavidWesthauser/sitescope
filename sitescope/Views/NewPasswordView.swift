import SwiftUI

/// Choose a new password after opening the reset link from the email. The person is already signed in by the link.
struct NewPasswordView: View {
    @Environment(AppViewModel.self) var appModel
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var repeated = ""
    @State private var saving = false
    @State private var problem: String?

    private var valid: Bool { password.count >= SignInView.minimumPasswordLength && password == repeated }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("New Password", text: $password).textContentType(.newPassword)
                        .accessibilityIdentifier("password.new")
                    SecureField("Repeat Password", text: $repeated).textContentType(.newPassword)
                        .accessibilityIdentifier("password.repeat")
                } footer: {
                    if let problem {
                        Text(problem).foregroundStyle(Color("Warning"))
                    } else if !repeated.isEmpty && password != repeated {
                        Text("The passwords don’t match.").foregroundStyle(Color("Warning"))
                    } else {
                        Text("Use at least \(SignInView.minimumPasswordLength) characters.")
                    }
                }
            }
            .navigationTitle("New Password")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if saving {
                        ProgressView()
                    } else {
                        Button("Save", action: save).disabled(!valid).accessibilityIdentifier("password.save")
                    }
                }
            }
            .interactiveDismissDisabled(saving)
        }
    }

    private func save() {
        saving = true
        problem = nil
        Task {
            defer { saving = false }
            do {
                try await appModel.setNewPassword(password)
                dismiss()
            } catch { problem = error.localizedDescription }
        }
    }
}
