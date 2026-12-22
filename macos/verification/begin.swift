let domain = "local.dereqina.test." + UUID().uuidString
let prefs = UserDefaults(suiteName:domain)!
defer { prefs.removePersistentDomain(forName:domain) }
var mockWindows:[(CGWindowID,CGRect)] = []
var mockCursor = CGPoint(x: -9000, y: -9000)
