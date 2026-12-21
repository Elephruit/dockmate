import Foundation
import DockMateCore

/// Update the live setting as well as the stored preference. No input interception.
final class ScrollController {
    private typealias Get = @convention(c) () -> Bool
    private typealias Set = @convention(c) (Bool) -> Void
    private let defaults = UserDefaults.standard
    private let policy: ScrollPolicy?
    private(set) var errorMessage: String?
    var available: Bool { policy != nil }
    var reversed: Bool { policy?.original != nil && errorMessage == nil }
    var enabled: Bool {
        get { defaults.bool(forKey: "reverseScrollWhenDocked") }
        set { defaults.set(newValue, forKey: "reverseScrollWhenDocked") }
    }

    init() {
        defaults.register(defaults: ["reverseScrollWhenDocked": true])
        guard let handle = dlopen("/System/Library/PrivateFrameworks/PreferencePanesSupport.framework/PreferencePanesSupport", RTLD_LAZY),
              let getter = dlsym(handle, "swipeScrollDirection"),
              let setter = dlsym(handle, "setSwipeScrollDirection") else {
            policy = nil
            return
        }
        let read = unsafeBitCast(getter, to: Get.self)
        let apply = unsafeBitCast(setter, to: Set.self)
        let key = "scrollOriginalDirection"
        policy = ScrollPolicy(original: defaults.object(forKey: key) as? Bool, read: { read() },
            write: { natural in
                CFPreferencesSetValue("com.apple.swipescrolldirection" as CFString,
                    natural ? kCFBooleanTrue : kCFBooleanFalse, kCFPreferencesAnyApplication,
                    kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
                apply(natural)
                guard CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser,
                                               kCFPreferencesAnyHost) else {
                    throw Failure("Could not save Natural Scrolling.")
                }
                DistributedNotificationCenter.default().postNotificationName(
                    Notification.Name("SwipeScrollDirectionDidChangeNotification"),
                    object: nil, userInfo: nil, deliverImmediately: true)
            }, save: { [defaults] value in
                defaults.set(value, forKey: key)
                guard defaults.synchronize() else { throw Failure("Could not save scroll recovery settings.") }
            })
    }

    func update(docked: Bool) {
        do {
            try policy?.update(docked: enabled && docked)
            errorMessage = nil
        } catch {
            errorMessage = "Could not change Natural Scrolling. DockMate will retry."
        }
    }
}
