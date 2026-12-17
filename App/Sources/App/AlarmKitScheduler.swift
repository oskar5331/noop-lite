import SwiftUI
#if canImport(AlarmKit)
import AlarmKit
#endif

#if canImport(AlarmKit)
/// AlarmKit (iOS 26+) behind `PhoneAlarmScheduler`. Only the phone backup for strap alarms uses it.
@available(iOS 26.0, *)
struct AlarmKitScheduler: PhoneAlarmScheduler {
    struct Metadata: AlarmMetadata {}

    func requestAuthorization() async -> String {
        do {
            let state = try await AlarmManager.shared.requestAuthorization()
            return state == .authorized ? "granted" : "denied"
        } catch {
            return "failed: \(error)"
        }
    }

    func schedule(id: UUID, at date: Date, title: String) async throws {
        let stop = AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.circle")
        let alert = AlarmPresentation.Alert(title: LocalizedStringResource(stringLiteral: title), stopButton: stop)
        let attributes = AlarmAttributes<Metadata>(presentation: AlarmPresentation(alert: alert),
                                                   metadata: Metadata(), tintColor: Color.accentColor)
        let configuration = AlarmManager.AlarmConfiguration<Metadata>.alarm(schedule: .fixed(date),
                                                                            attributes: attributes)
        _ = try await AlarmManager.shared.schedule(id: id, configuration: configuration)
    }

    func cancel(id: UUID) throws {
        try AlarmManager.shared.cancel(id: id)
    }
}
#endif

enum AlarmKitBackend {
    /// nil on an iOS or SDK without AlarmKit.
    @MainActor static func install() {
        PhoneAlarmBackend.make = {
            #if canImport(AlarmKit)
            if #available(iOS 26.0, *) { return AlarmKitScheduler() }
            #endif
            return nil
        }
    }
}
