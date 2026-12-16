import Foundation
import LocalAuthentication

@MainActor
final class AppLockManager: ObservableObject {
    @Published var isLocked: Bool = false
    @Published var isLockEnabled: Bool {
        didSet { UserDefaults.standard.set(isLockEnabled, forKey: "ashdgk_lock_enabled") }
    }

    static let shared = AppLockManager()

    private init() {
        let enabled = UserDefaults.standard.bool(forKey: "ashdgk_lock_enabled")
        self.isLockEnabled = enabled
        self.isLocked = enabled
    }

    func authenticate() {
        guard isLockEnabled else {
            isLocked = false
            return
        }
        let context = LAContext()
        var error: NSError?
        if context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) {
            context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock Ashdgk Downloader") { success, _ in
                Task { @MainActor in
                    self.isLocked = !success
                }
            }
        } else {
            isLocked = false
        }
    }
}
