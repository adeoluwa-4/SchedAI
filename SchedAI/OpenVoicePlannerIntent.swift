import AppIntents
import Foundation

/// App-side copy of the widget's "Open Voice Planner" intent.
///
/// Intents with `openAppWhenRun` are performed by the app after the system opens it,
/// so the app target must also contain an intent with the same type name and
/// behavior as the one in the widget extension.
struct OpenVoicePlannerIntent: AppIntent {
    static var title: LocalizedStringResource = "Open Voice Planner"
    static var description = IntentDescription("Open SchedAI and start voice planning.")
    static var openAppWhenRun: Bool = true

    private enum WidgetBridge {
        static let appGroupID = "group.me.SchedAI.shared"
        static let voiceRequestKey = "widget_voice_request_v1"
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        UserDefaults(suiteName: WidgetBridge.appGroupID)?.set(true, forKey: WidgetBridge.voiceRequestKey)
        NotificationCenter.default.post(name: AppNotifications.widgetVoiceIntentPerformed, object: nil)
        return .result()
    }
}
