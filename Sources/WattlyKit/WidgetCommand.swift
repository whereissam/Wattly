import Foundation

/// Actions a widget button asks the app to perform.
///
/// Widget intents run in the widget extension, which can't reach the charge
/// controller, so a button posts a Darwin notification and the running app
/// acts on it, then refreshes the widget.
public enum WidgetCommand: String, CaseIterable, Sendable {
    case toggleTopUp
    case toggleDischarge

    var notificationName: CFNotificationName {
        CFNotificationName("\(BundleIDs.app).widget.\(rawValue)" as CFString)
    }

    /// Ask the app to perform this command.
    public func post() {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(), notificationName, nil, nil, true)
    }

    nonisolated(unsafe) private static var handler: (@Sendable (WidgetCommand) -> Void)?

    /// Start listening for widget commands. Call once, from the app.
    public static func observe(_ handler: @escaping @Sendable (WidgetCommand) -> Void) {
        self.handler = handler
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        for command in allCases {
            CFNotificationCenterAddObserver(center, nil, { _, _, name, _, _ in
                guard let raw = name?.rawValue as String?,
                      let command = WidgetCommand.allCases.first(where: { $0.notificationName.rawValue as String == raw })
                else { return }
                WidgetCommand.handler?(command)
            }, command.notificationName.rawValue, nil, .deliverImmediately)
        }
    }
}
