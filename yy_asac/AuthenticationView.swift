import SwiftUI

struct AuthenticationView: View {
    @EnvironmentObject private var store: FoundItStore
    @State private var isCreatingAccount = false
    @State private var username = ""
    @State private var password = ""
    @State private var passwordConfirmation = ""
    @State private var humanCheckAnswer = ""
    @State private var firstNumber = Int.random(in: 2...9)
    @State private var secondNumber = Int.random(in: 2...9)
    @State private var message = ""

    private var expectedAnswer: String {
        String(firstNumber + secondNumber)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Username", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.username)

                    SecureField("Password", text: $password)
                        .textContentType(isCreatingAccount ? .newPassword : .password)

                    if isCreatingAccount {
                        SecureField("Confirm password", text: $passwordConfirmation)
                            .textContentType(.newPassword)
                    }
                } header: {
                    Text(isCreatingAccount ? "Create account" : "Sign in")
                } footer: {
                    if isCreatingAccount {
                        Text("Use at least 10 characters. Usernames can contain letters, numbers, and underscores.")
                    }
                }

                Section("Human check") {
                    Text("Solve \(firstNumber) + \(secondNumber) to continue.")
                    TextField("Answer", text: $humanCheckAnswer)
                        .keyboardType(.numberPad)
                    Text("This CAPTCHA-style check helps deter automated submissions. It is not a second authentication factor.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if !message.isEmpty {
                    Section {
                        Text(message)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    Button(isCreatingAccount ? "Create account" : "Sign in") {
                        submit()
                    }
                    .disabled(
                        username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                        password.isEmpty ||
                        humanCheckAnswer.isEmpty
                    )

                    Button(isCreatingAccount ? "Already have an account? Sign in" : "New here? Create an account") {
                        isCreatingAccount.toggle()
                        passwordConfirmation = ""
                        message = ""
                        refreshHumanCheck()
                    }
                    .font(.subheadline)
                }

                Section {
                    Label("Your password is stored in the device Keychain. Lost-and-found records are encrypted on this device.", systemImage: "lock.shield")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Found It!")
        }
    }

    private func submit() {
        guard humanCheckAnswer.trimmingCharacters(in: .whitespacesAndNewlines) == expectedAnswer else {
            message = "That human-check answer was not correct. Try the new question."
            refreshHumanCheck()
            return
        }

        let result: AuthenticationResult
        if isCreatingAccount {
            guard password == passwordConfirmation else {
                message = "The passwords do not match."
                refreshHumanCheck()
                return
            }
            result = store.signUp(username: username, password: password)
        } else {
            result = store.signIn(username: username, password: password)
        }

        switch result {
        case .success:
            message = ""
        case .invalidCredentials:
            message = "The username or password is incorrect."
        case .usernameAlreadyExists:
            message = "That username is already in use."
        case .invalidInput:
            message = "Choose a username with at least 3 letters or numbers and a password with at least 10 characters."
        case .storageFailure:
            message = "The account could not be saved securely on this device."
        }

        password = ""
        passwordConfirmation = ""
        humanCheckAnswer = ""
        refreshHumanCheck()
    }

    private func refreshHumanCheck() {
        firstNumber = Int.random(in: 2...9)
        secondNumber = Int.random(in: 2...9)
        humanCheckAnswer = ""
    }
}
