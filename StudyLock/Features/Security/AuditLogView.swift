import SwiftUI

struct AuditLogView: View {
    let auditLog: SecurityAuditLog
    @Environment(\.dismiss) private var dismiss

    private var chainBadge: (title: String, icon: String, tone: BadgeTone) {
        switch auditLog.chainStatus {
        case .empty:
            ("No Events Yet", "tray", .neutral)
        case let .valid(count):
            ("HMAC Chain Valid (\(count))", "checkmark.shield.fill", .success)
        case let .tampered(index, _):
            ("Chain Mismatch at #\(index)", "exclamationmark.triangle.fill", .danger)
        case .corrupted:
            ("Audit Log Corrupted", "xmark.shield.fill", .danger)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.md) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Security Audit Events")
                        .font(StudyLockTypography.sectionTitle)
                        .foregroundStyle(StudyLockTheme.primaryText)
                    Text("Tamper-evident local log of Guardian, session integrity, recovery, and restriction events (no passwords, keys, or URLs).")
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                }
                Spacer()
                StatusBadge(title: chainBadge.title, systemImage: chainBadge.icon, tone: chainBadge.tone)
            }

            if auditLog.events.isEmpty {
                EmptyStateView(
                    title: "No Security Audit Events",
                    message: "Events appear here as you configure Guardian credentials, start sessions, or run recovery checks.",
                    systemImage: "doc.text.magnifyingglass"
                )
            } else {
                List(auditLog.events.reversed()) { event in
                    HStack(alignment: .top, spacing: StudyLockSpacing.sm) {
                        StatusBadge(
                            title: event.outcome.rawValue.uppercased(),
                            systemImage: icon(for: event.outcome),
                            tone: tone(for: event.outcome)
                        )

                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(event.eventType.displayTitle)
                                    .font(StudyLockTypography.bodyMedium)
                                    .foregroundStyle(StudyLockTheme.primaryText)
                                Spacer()
                                Text(event.timestamp.formatted(date: .abbreviated, time: .standard))
                                    .font(StudyLockTypography.caption)
                                    .foregroundStyle(StudyLockTheme.tertiaryText)
                            }
                            Text(event.safeContext)
                                .font(StudyLockTypography.caption)
                                .foregroundStyle(StudyLockTheme.secondaryText)
                            if let sessionID = event.sessionID {
                                Text("Session: \(sessionID.uuidString.prefix(8))...")
                                    .font(StudyLockTypography.monoCode)
                                    .foregroundStyle(StudyLockTheme.tertiaryText)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
                .listStyle(.bordered)
            }

            HStack {
                Text("Note: HMAC chaining detects unauthorized edits by non-admin processes; it cannot prevent a macOS administrator from deleting local files.")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.tertiaryText)
                Spacer()
                Button("Close") { dismiss() }
                    .buttonStyle(PrimaryActionButtonStyle())
            }
        }
        .padding(StudyLockSpacing.xl)
        .frame(width: 720, height: 520)
        .background(StudyLockTheme.canvasBackground)
    }

    private func icon(for outcome: SecurityAuditOutcome) -> String {
        switch outcome {
        case .success: "checkmark.circle"
        case .failure: "xmark.circle"
        case .warning: "exclamationmark.triangle"
        case .blocked: "hand.raised"
        }
    }

    private func tone(for outcome: SecurityAuditOutcome) -> BadgeTone {
        switch outcome {
        case .success: .success
        case .failure: .danger
        case .warning: .warning
        case .blocked: .accent
        }
    }
}
