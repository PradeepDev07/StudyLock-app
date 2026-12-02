import AppKit
import SwiftUI

struct GuardianSetupSheet: View {
    let guardianService: GuardianAuthorizationService
    let isRegeneratingRecoveryOnly: Bool
    let onCompleted: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var currentPassword = ""
    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var confirmedSaved = false
    @State private var verificationEntry = ""
    @State private var copiedFeedback = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.lg) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(isRegeneratingRecoveryOnly ? "Regenerate Recovery Key" : "Set Up Guardian Authorization")
                        .font(StudyLockTypography.sectionTitle)
                        .foregroundStyle(StudyLockTheme.primaryText)
                    Text("Guardian credentials protect active study sessions from casual cancellation and mid-session restriction changes.")
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                }
                Spacer()
            }

            switch guardianService.setupStage {
            case .idle:
                step1CredentialEntry

            case .awaitingRecoveryKeySaveConfirmation:
                step2RecoveryKeyDisplay

            case .awaitingRecoveryKeyVerification:
                step3RecoveryKeyVerification

            case .completed:
                step4Completed
            }

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.dangerCrimson)
            }
        }
        .padding(StudyLockSpacing.xl)
        .frame(width: 560)
        .background(StudyLockTheme.canvasBackground)
        .onDisappear {
            if guardianService.setupStage != .completed {
                guardianService.cancelPendingSetup()
            }
        }
    }

    private var step1CredentialEntry: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.md) {
            if isRegeneratingRecoveryOnly {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Current Guardian Password")
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                    SecureField("Enter current Guardian password", text: $currentPassword)
                        .textFieldStyle(.roundedBorder)
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Guardian Password (minimum \(PasswordHasher.minimumPasswordLength) characters)")
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                    SecureField("Enter Guardian password", text: $password)
                        .textFieldStyle(.roundedBorder)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Confirm Guardian Password")
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                    SecureField("Re-enter Guardian password", text: $confirmPassword)
                        .textFieldStyle(.roundedBorder)
                }
            }

            Text("Next, StudyLock will generate a one-time 24-character recovery key. Store it safely; it will never be shown again after setup.")
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.tertiaryText)

            HStack {
                Button("Cancel") {
                    guardianService.cancelPendingSetup()
                    dismiss()
                }
                .buttonStyle(SecondaryActionButtonStyle())

                Spacer()

                Button(isRegeneratingRecoveryOnly ? "Generate New Recovery Key" : "Continue & Generate Recovery Key") {
                    beginStep2()
                }
                .buttonStyle(PrimaryActionButtonStyle())
            }
        }
    }

    private var step2RecoveryKeyDisplay: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.md) {
            StatusBadge(title: "Save This Key Now — Shown Once Only", systemImage: "key.fill", tone: .warning)

            if let key = guardianService.pendingRecoveryKeyDisplay {
                HStack {
                    Text(key)
                        .font(StudyLockTypography.monoCode)
                        .foregroundStyle(StudyLockTheme.primaryText)
                        .textSelection(.enabled)

                    Spacer()

                    Button(copiedFeedback ? "Copied" : "Copy Key") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(key, forType: .string)
                        copiedFeedback = true
                    }
                    .buttonStyle(SecondaryActionButtonStyle())
                }
                .padding(StudyLockSpacing.md)
                .background(
                    RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                        .fill(StudyLockTheme.subtleSurface)
                )
            }

            Text("Warning: StudyLock stores only a salted cryptographic verifier in your macOS Keychain. If you lose both your Guardian password and this recovery key, Keychain credentials cannot be recovered automatically.")
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.secondaryText)

            Toggle("I have saved this 24-character recovery key in a safe place.", isOn: $confirmedSaved)
                .toggleStyle(.checkbox)

            HStack {
                Button("Cancel") {
                    guardianService.cancelPendingSetup()
                    dismiss()
                }
                .buttonStyle(SecondaryActionButtonStyle())

                Spacer()

                Button("Verify Recovery Key") {
                    errorMessage = nil
                    guardianService.confirmRecoveryKeySaved()
                }
                .buttonStyle(PrimaryActionButtonStyle())
                .disabled(!confirmedSaved)
            }
        }
    }

    private var step3RecoveryKeyVerification: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.md) {
            Text("Confirm Your Recovery Key")
                .font(StudyLockTypography.cardTitle)
                .foregroundStyle(StudyLockTheme.primaryText)

            Text("Re-enter the 24-character recovery key you saved to verify it before completing setup.")
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.secondaryText)

            TextField("XXXX-XXXX-XXXX-XXXX-XXXX-XXXX", text: $verificationEntry)
                .textFieldStyle(.roundedBorder)
                .font(StudyLockTypography.monoCode)
                .onSubmit(completeVerification)

            HStack {
                Button("Cancel") {
                    guardianService.cancelPendingSetup()
                    dismiss()
                }
                .buttonStyle(SecondaryActionButtonStyle())

                Spacer()

                Button("Complete Setup", action: completeVerification)
                    .buttonStyle(PrimaryActionButtonStyle(tint: StudyLockTheme.activeEmerald))
                    .disabled(verificationEntry.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private var step4Completed: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.md) {
            StatusBadge(title: "Guardian Setup Complete", systemImage: "checkmark.shield.fill", tone: .success)

            Text("Your Guardian password verifier and recovery key verifier are stored securely in the macOS Keychain. The plaintext recovery key has been cleared from memory.")
                .font(StudyLockTypography.body)
                .foregroundStyle(StudyLockTheme.secondaryText)

            HStack {
                Spacer()
                Button("Done") {
                    guardianService.cancelPendingSetup()
                    onCompleted()
                    dismiss()
                }
                .buttonStyle(PrimaryActionButtonStyle())
            }
        }
    }

    private func beginStep2() {
        errorMessage = nil
        do {
            if isRegeneratingRecoveryOnly {
                _ = try guardianService.beginRecoveryKeyRegeneration(currentPassword: currentPassword)
                currentPassword = ""
            } else {
                _ = try guardianService.beginSetup(password: password, confirmPassword: confirmPassword)
                password = ""
                confirmPassword = ""
            }
            confirmedSaved = false
            copiedFeedback = false
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func completeVerification() {
        errorMessage = nil
        do {
            try guardianService.completeSetupVerification(enteredRecoveryKey: verificationEntry)
            verificationEntry = ""
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
