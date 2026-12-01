import SwiftUI

struct GuardianAuthPromptSheet: View {
    let request: GuardianPromptRequest
    let guardianService: GuardianAuthorizationService
    let onCancel: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var passwordInput = ""
    @State private var recoveryKeyInput = ""
    @State private var newPasswordInput = ""
    @State private var confirmNewPasswordInput = ""
    @State private var isRecoveryMode = false
    @State private var errorMessage: String?
    @State private var infoMessage: String?
    @State private var nowTick = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.lg) {
            HStack(spacing: StudyLockSpacing.sm) {
                Image(systemName: isRecoveryMode ? "key.fill" : "lock.shield.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(StudyLockTheme.primaryAccent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(isRecoveryMode ? "Recover Guardian Password" : request.action.title)
                        .font(StudyLockTypography.sectionTitle)
                        .foregroundStyle(StudyLockTheme.primaryText)
                    Text(isRecoveryMode
                         ? "Enter your 24-character recovery key and choose a new Guardian password."
                         : request.action.explanation)
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                }
            }

            if isRecoveryMode {
                recoveryForm
            } else {
                passwordForm
            }

            if let infoMessage {
                Label(infoMessage, systemImage: "checkmark.circle.fill")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.activeEmerald)
            }

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.dangerCrimson)
            }
        }
        .padding(StudyLockSpacing.xl)
        .frame(width: 500)
        .task {
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(1))
                    nowTick = Date()
                } catch {
                    break
                }
            }
        }
    }

    private var passwordForm: some View {
        let _ = nowTick
        let limit = guardianService.passwordRateLimitStatus()

        return VStack(alignment: .leading, spacing: StudyLockSpacing.md) {
            if limit.isLockedOut {
                rateLimitBanner(for: limit)
            } else if limit.failedAttempts > 0 {
                Text("Failed attempts: \(limit.failedAttempts). Remaining before cooldown: \(limit.freeAttemptsRemaining).")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.warningAmber)
            }

            SecureField("Guardian Password", text: $passwordInput)
                .textFieldStyle(.roundedBorder)
                .disabled(limit.isLockedOut)
                .onSubmit(submitPassword)

            HStack {
                if guardianService.hasRecoveryKey {
                    Button("Forgot Password? Use Recovery Key") {
                        errorMessage = nil
                        infoMessage = nil
                        passwordInput = ""
                        isRecoveryMode = true
                    }
                    .buttonStyle(.plain)
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.primaryAccent)
                }

                Spacer()

                Button("Cancel") {
                    passwordInput = ""
                    onCancel()
                    dismiss()
                }
                .buttonStyle(SecondaryActionButtonStyle())

                Button("Authorize", action: submitPassword)
                    .buttonStyle(PrimaryActionButtonStyle())
                    .disabled(limit.isLockedOut || passwordInput.isEmpty)
            }
        }
    }

    private var recoveryForm: some View {
        let _ = nowTick
        let limit = guardianService.recoveryRateLimitStatus()

        return VStack(alignment: .leading, spacing: StudyLockSpacing.md) {
            if limit.isLockedOut {
                rateLimitBanner(for: limit)
            } else if limit.failedAttempts > 0 {
                Text("Failed recovery attempts: \(limit.failedAttempts). Remaining before cooldown: \(limit.freeAttemptsRemaining).")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.warningAmber)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("24-Character Recovery Key")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.secondaryText)
                TextField("XXXX-XXXX-XXXX-XXXX-XXXX-XXXX", text: $recoveryKeyInput)
                    .textFieldStyle(.roundedBorder)
                    .font(StudyLockTypography.monoCode)
                    .disabled(limit.isLockedOut)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("New Guardian Password (min \(PasswordHasher.minimumPasswordLength) characters)")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.secondaryText)
                SecureField("New Password", text: $newPasswordInput)
                    .textFieldStyle(.roundedBorder)
                    .disabled(limit.isLockedOut)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Confirm New Password")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.secondaryText)
                SecureField("Confirm Password", text: $confirmNewPasswordInput)
                    .textFieldStyle(.roundedBorder)
                    .disabled(limit.isLockedOut)
                    .onSubmit(submitRecovery)
            }

            HStack {
                Button("Back to Password") {
                    errorMessage = nil
                    isRecoveryMode = false
                }
                .buttonStyle(.plain)
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.primaryAccent)

                Spacer()

                Button("Cancel") {
                    recoveryKeyInput = ""
                    newPasswordInput = ""
                    confirmNewPasswordInput = ""
                    onCancel()
                    dismiss()
                }
                .buttonStyle(SecondaryActionButtonStyle())

                Button("Reset Password", action: submitRecovery)
                    .buttonStyle(PrimaryActionButtonStyle())
                    .disabled(limit.isLockedOut || recoveryKeyInput.isEmpty || newPasswordInput.isEmpty)
            }
        }
    }

    private func rateLimitBanner(for status: RateLimitStatus) -> some View {
        HStack(spacing: StudyLockSpacing.sm) {
            Image(systemName: "clock.badge.exclamationmark")
                .foregroundStyle(StudyLockTheme.dangerCrimson)
            Text("Rate limit active for \(status.channel.displayTitle): wait \(Int(ceil(status.remainingCooldownSeconds)))s before retrying.")
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.dangerCrimson)
        }
        .padding(StudyLockSpacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                .fill(StudyLockTheme.dangerCrimson.opacity(0.08))
        )
    }

    private func submitPassword() {
        errorMessage = nil
        do {
            let outcome = try guardianService.verifyForProtectedAction(
                request.action,
                password: passwordInput,
                sessionID: request.sessionID
            )
            passwordInput = ""
            request.onAuthorized(outcome)
            dismiss()
        } catch {
            passwordInput = ""
            errorMessage = error.localizedDescription
        }
    }

    private func submitRecovery() {
        errorMessage = nil
        do {
            try guardianService.recoverAndResetPassword(
                enteredRecoveryKey: recoveryKeyInput,
                newPassword: newPasswordInput,
                confirmPassword: confirmNewPasswordInput,
                sessionID: request.sessionID
            )
            recoveryKeyInput = ""
            newPasswordInput = ""
            confirmNewPasswordInput = ""
            infoMessage = "Guardian password reset successfully. Enter your new password to authorize."
            isRecoveryMode = false
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
