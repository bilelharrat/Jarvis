import UIKit
import UserNotifications

/// Eden Code's notification extension: an ask or a Done from Eden Code on the Mac arrives
/// with the Mac's own words ("Eden Code in askeden wants to run a command") and the owner's
/// own words sealed for this iPhone (the session's title, the step's description, the
/// command). Opened here, with the key the app keeps (EdenCodeCommon/Sealed.swift), they take
/// the Mac's words' place on the Lock Screen: "Passkey sign-in needs your OK", "Run a
/// database migration on your Mac." and the command. Anything it can't open shows as it came.
final class NotificationService: UNNotificationServiceExtension {
    private var handler: ((UNNotificationContent) -> Void)?
    private var original: UNNotificationContent?

    override func didReceive(_ request: UNNotificationRequest, withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        handler = contentHandler
        original = request.content
        // (the iPhone's Lock Screen only: the iPad's notifications stay as they were)
        guard UIDevice.current.userInterfaceIdiom == .phone,
              let content = request.content.mutableCopy() as? UNMutableNotificationContent else {
            contentHandler(request.content)
            return
        }
        SealedNotification.apply(to: content)
        contentHandler(content)
    }

    override func serviceExtensionTimeWillExpire() {
        if let handler, let original { handler(original) }
    }
}
