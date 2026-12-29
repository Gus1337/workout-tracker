import SwiftUI

struct LoginView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("email") private var email = ""
    @State private var sent = false
    @State private var busy = false
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            CardList {
                Section {
                    TextField("Email", text: $email)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focused)
                        .onSubmit(send)
                } footer: {
                    if let problem = error ?? model.linkError {
                        Text(problem).foregroundStyle(.destructive)
                    } else if sent {
                        Footnote("Check your email on this iPhone and tap the link to sign in.")
                    }
                }
                Section {
                    Button(action: send) {
                        HStack(spacing: 10) {
                            Text(sent ? "Send Another Link" : "Send Sign-In Link")
                            if busy { ProgressView().tint(.onAccent) }
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .bareRow()
                    .disabled(busy || email.isEmpty)
                }
            }
            .navigationTitle("Workout")
            .onAppear { focused = email.isEmpty }
        }
    }

    private func send() {
        guard !busy else { return }
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                email = email.trimmingCharacters(in: .whitespaces).lowercased()
                try await model.sendLink(to: email)
                sent = true
                focused = false
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

#if DEBUG
#Preview { LoginView().environment(AppModel.demo()) }
#endif
