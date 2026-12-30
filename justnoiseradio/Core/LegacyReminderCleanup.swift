import UserNotifications

/// Previous builds left these local reminders in the system queue across updates.
/// Removing only their identifiers leaves the current session’s Live Activity untouched.
enum LegacyReminderCleanup {
    static func cancelPending() {
        let ids = ["pre-session-nudge", "streak-save", "noise-rewind-ready"]
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }
}
