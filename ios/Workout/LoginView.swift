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
            Form {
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
                        Text(problem).foregroundStyle(.red)
                    } else if sent {
                        Text("Check your email on this iPhone and tap the link to sign in.")
                    }
                }
                Section {
                    Button(action: send) {
                        HStack {
                            Text(sent ? "Send Another Link" : "Send Sign-In Link").fontWeight(.semibold)
                            if busy { Spacer(); ProgressView() }
                        }
                    }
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
