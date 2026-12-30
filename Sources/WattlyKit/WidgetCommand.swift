import Foundation

/// Actions a widget button asks the app to perform.
///
/// Widget intents run in the widget extension, which can't reach the charge
/// controller. A button writes a one-time request into the App Group
/// container and posts a Darwin notification as a wake-up hint. The app acts
/// only on a fresh, unseen request it can read from the container, then
/// deletes it, so posting the notification alone (which any process can do)
/// does nothing.
public enum WidgetCommand: String, CaseIterable, Codable, Sendable {
    case toggleTopUp
    case toggleDischarge

    private struct Request: Codable {
        let command: WidgetCommand
        let nonce: UUID
        let issuedAt: Date
    }

    /// Requests older than this are ignored.
    static let maximumAge: TimeInterval = 15
    /// Commands closer together than this are dropped.
    static let minimumInterval: TimeInterval = 1

    private static let notificationName = CFNotificationName("\(BundleIDs.app).widget.command" as CFString)
    private static var requestURL: URL {
        SharedContainer.sharedDirectory.appendingPathComponent("widget-command.json")
    }

    /// Ask the app to perform this command.
    public func post() {
        let request = Request(command: self, nonce: UUID(), issuedAt: Date())
        guard let data = try? JSONEncoder().encode(request),
              (try? data.write(to: Self.requestURL, options: .atomic)) != nil else { return }
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(), Self.notificationName, nil, nil, true)
    }

    nonisolated(unsafe) private static var handler: (@Sendable (WidgetCommand) -> Void)?
    nonisolated(unsafe) private static var lastNonce: UUID?
    nonisolated(unsafe) private static var lastHandled: Date = .distantPast
    private static let lock = NSLock()

    /// Start listening for widget commands. Call once, from the app.
    public static func observe(_ handler: @escaping @Sendable (WidgetCommand) -> Void) {
        self.handler = handler
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), nil,
            { _, _, _, _, _ in
                if let command = WidgetCommand.consumeRequest() { WidgetCommand.handler?(command) }
            },
            notificationName.rawValue, nil, .deliverImmediately)
    }

    /// Read, validate and delete the pending request.
    static func consumeRequest(now: Date = Date()) -> WidgetCommand? {
        lock.lock()
        defer { lock.unlock() }
        let url = requestURL
        guard let data = try? Data(contentsOf: url) else { return nil }
        try? FileManager.default.removeItem(at: url)
        guard let request = try? JSONDecoder().decode(Request.self, from: data),
              request.nonce != lastNonce,
              abs(now.timeIntervalSince(request.issuedAt)) <= maximumAge,
              now.timeIntervalSince(lastHandled) >= minimumInterval else { return nil }
        lastNonce = request.nonce
        lastHandled = now
        return request.command
    }
}
