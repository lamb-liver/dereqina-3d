let domain = "local.dereqina.test." + UUID().uuidString
let prefs = UserDefaults(suiteName:domain)!
defer { prefs.removePersistentDomain(forName:domain) }
var mockWindows:[(CGWindowID,CGRect)] = []
var mockCursor = CGPoint(x: -9000, y: -9000)
// Keep verification off the morning window unless a case overrides the clock.
PetRuntime.now = { Date(timeIntervalSince1970: 1_700_000_000) }
