import Darwin
import Foundation

/// Abstraction over system wall-clock time, monotonic continuous uptime, and boot session identity.
protocol ClockSource: Sendable {
    var now: Date { get }
    var continuousUptimeSeconds: TimeInterval? { get }
    var bootSessionID: String? { get }
}

/// Production macOS clock source backed by `Date`, `mach_continuous_time()` (advances across sleep), and `kern.bootuuid`.
struct SystemClockSource: ClockSource {
    var now: Date {
        Date()
    }

    var continuousUptimeSeconds: TimeInterval? {
        var info = mach_timebase_info_data_t()
        guard mach_timebase_info(&info) == KERN_SUCCESS, info.denom > 0 else {
            return nil
        }
        let ticks = mach_continuous_time()
        guard ticks > 0 else { return nil }
        let nanoseconds = (Double(ticks) * Double(info.numer)) / Double(info.denom)
        return nanoseconds / 1_000_000_000.0
    }

    var bootSessionID: String? {
        var size = 0
        guard sysctlbyname("kern.bootuuid", nil, &size, nil, 0) == 0, size > 0 else {
            return nil
        }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("kern.bootuuid", &buffer, &size, nil, 0) == 0 else {
            return nil
        }
        let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        let uuid = String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return uuid.isEmpty ? nil : uuid
    }
}

struct SessionTimingEvaluation: Equatable, Sendable {
    let elapsedSeconds: TimeInterval
    let remainingSeconds: TimeInterval
    let progress: Double
    let isExpired: Bool
}

/// Pure timestamp-based timing evaluator.
/// Uses same-boot `mach_continuous_time()` when available (immune to sleep pauses and wall-clock tampering)
/// and falls back to wall-clock timestamps across reboots or when continuous uptime is unavailable.
enum SessionTimingCalculator {
    static func evaluate(
        startedAt: Date,
        plannedEndAt: Date,
        durationSeconds: TimeInterval,
        startedContinuousSeconds: TimeInterval?,
        startedBootSessionID: String?,
        now: Date,
        nowContinuousSeconds: TimeInterval?,
        nowBootSessionID: String?
    ) -> SessionTimingEvaluation {
        let expectedDuration = max(durationSeconds, plannedEndAt.timeIntervalSince(startedAt))
        guard durationSeconds.isFinite, durationSeconds > 0, plannedEndAt > startedAt else {
            return SessionTimingEvaluation(
                elapsedSeconds: 0,
                remainingSeconds: 0,
                progress: 1.0,
                isExpired: true
            )
        }

        let elapsed: TimeInterval
        if let startCont = startedContinuousSeconds,
           let nowCont = nowContinuousSeconds,
           let startBoot = startedBootSessionID,
           let nowBoot = nowBootSessionID,
           startBoot == nowBoot,
           nowCont >= startCont {
            elapsed = max(0, nowCont - startCont)
        } else {
            elapsed = max(0, now.timeIntervalSince(startedAt))
        }

        let clampedElapsed = min(expectedDuration, elapsed)
        let remaining = max(0, expectedDuration - clampedElapsed)
        let progress = min(1.0, max(0.0, clampedElapsed / expectedDuration))

        return SessionTimingEvaluation(
            elapsedSeconds: clampedElapsed,
            remainingSeconds: remaining,
            progress: progress,
            isExpired: remaining <= 0
        )
    }
}
