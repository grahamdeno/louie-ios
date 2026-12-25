import UIKit

/// Keeps the screen on while anything needs it, so one part of Louie finishing doesn't let the phone lock on another.
@MainActor
enum Awake {
    private static var needs: Set<String> = []
    static func keep(_ who: String, _ on: Bool) {
        if on { needs.insert(who) } else { needs.remove(who) }
        UIApplication.shared.isIdleTimerDisabled = !needs.isEmpty
    }
}
