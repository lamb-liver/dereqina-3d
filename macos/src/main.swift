import AppKit
import Darwin

setbuf(stdout, nil)
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let companion = Companion3D()
app.delegate = companion

if !companion.testing, let id = Bundle.main.bundleIdentifier {
    // Subscribe before claiming ownership so a simultaneous launch can always
    // request recovery, even before the first run loop or the pack is ready.
    let center = DistributedNotificationCenter.default()
    let recover = Notification.Name(id + ".recover")
    center.addObserver(companion, selector: #selector(Companion3D.handleRelaunchRecovery),
                       name: recover, object: id, suspensionBehavior: .deliverImmediately)

    // Per-user, independent of the app's path. Keep the descriptor until exit.
    // Never unlink the locked file: another launch must see the same inode.
    let path = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(id + ".lock").path
    let fd = open(path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC | O_EXLOCK | O_NONBLOCK, 0o600)
    if fd == -1 && errno != EWOULDBLOCK {
        perror("無法取得桌寵啟動鎖")
        exit(1)
    }
    // Builds before 32 don't take the lock. Ignore other contenders still
    // starting up, otherwise simultaneous launches could all decide to exit.
    if fd == -1 || NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: {
        $0.processIdentifier != getpid() && $0.isFinishedLaunching && !$0.isTerminated
    }) {
        center.removeObserver(companion)
        center.postNotificationName(recover, object: id, userInfo: nil, deliverImmediately: true)
        exit(0)
    }
}
app.run()
