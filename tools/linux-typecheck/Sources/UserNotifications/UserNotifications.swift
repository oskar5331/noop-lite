// Type-only UserNotifications surface for Linux type-checking. Nothing here runs.
import Foundation

public struct UNAuthorizationOptions: OptionSet {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let alert = UNAuthorizationOptions(rawValue: 1)
    public static let sound = UNAuthorizationOptions(rawValue: 2)
}
public struct UNNotificationPresentationOptions: OptionSet {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let banner = UNNotificationPresentationOptions(rawValue: 1)
    public static let sound = UNNotificationPresentationOptions(rawValue: 2)
}
public final class UNNotificationSound {
    public static let `default` = UNNotificationSound()
}
public class UNNotificationContent {
    public var title = ""
    public var body = ""
    public var sound: UNNotificationSound?
}
public final class UNMutableNotificationContent: UNNotificationContent {
    public override init() {}
}
public class UNNotificationTrigger {}
public final class UNCalendarNotificationTrigger: UNNotificationTrigger {
    public init(dateMatching: DateComponents, repeats: Bool) {}
}
public final class UNTimeIntervalNotificationTrigger: UNNotificationTrigger {
    public init(timeInterval: TimeInterval, repeats: Bool) {}
}
public final class UNNotificationRequest {
    public init(identifier: String, content: UNNotificationContent, trigger: UNNotificationTrigger?) {}
}
public final class UNNotification {}
public enum UNAuthorizationStatus: Int { case notDetermined, denied, authorized, provisional, ephemeral }
public final class UNNotificationSettings {
    public var authorizationStatus: UNAuthorizationStatus { .notDetermined }
}
public protocol UNUserNotificationCenterDelegate: AnyObject {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void)
}
public final class UNUserNotificationCenter {
    public weak var delegate: UNUserNotificationCenterDelegate?
    public static func current() -> UNUserNotificationCenter { UNUserNotificationCenter() }
    public func requestAuthorization(options: UNAuthorizationOptions,
                                     completionHandler: @escaping (Bool, Error?) -> Void) {}
    public func removePendingNotificationRequests(withIdentifiers: [String]) {}
    public func removeDeliveredNotifications(withIdentifiers: [String]) {}
    public func getNotificationSettings(completionHandler: @escaping (UNNotificationSettings) -> Void) {}
    public func add(_ request: UNNotificationRequest, withCompletionHandler: ((Error?) -> Void)? = nil) {}
}
