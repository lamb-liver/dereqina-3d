import Foundation

@main
enum HoYoLABTests {
    static func check(_ ok: Bool, _ message: String) {
        if !ok {
            fputs("ERROR: \(message)\n", stderr)
            exit(1)
        }
    }

    static func main() {
        check(ZZZServer.all.map(\.code) == ["prod_gf_jp", "prod_gf_sg", "prod_gf_us", "prod_gf_eu"], "four servers")
        check(ZZZServer.guess(uid: "1500123489") == "prod_gf_eu", "uid 15 is EU")
        check(ZZZServer.guess(uid: "1000123489") == "prod_gf_us", "uid 10 is US")
        check(ZZZServer.guess(uid: "1300123489") == "prod_gf_jp", "uid 13 is Asia")
        check(ZZZServer.guess(uid: "1700123489") == "prod_gf_sg", "uid 17 is TW")
        check(ZZZServer.suggested(uid: "1500123489", current: "prod_gf_jp", userPicked: false) == "prod_gf_eu", "suggest EU")
        check(ZZZServer.suggested(uid: "1300123489", current: "prod_gf_eu", userPicked: true) == "prod_gf_eu", "explicit EU kept")
        check(ZZZServer.saved("prod_gf_eu") == "prod_gf_eu", "saved EU")
        check(ZZZServer.saved("nope") == "prod_gf_jp", "unknown falls back")
        print("PASS hoyolab tests")
    }
}
