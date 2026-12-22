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
        // Inspect a suspended task and its redirect decision without accessing the network.
        let session = HoYoLABZZZ.session
        let config = session.configuration
        check(!config.httpShouldSetCookies && config.httpCookieAcceptPolicy == .never &&
              config.httpCookieStorage == nil && config.urlCache == nil, "no cookie store or response cache")
        let request = HoYoLABZZZ.noteRequest(roleID:"1300000000",server:"prod_gf_jp",ltuid:"123",ltoken:"mock")!
        let url = request.url!
        check(url.scheme == "https" && url.host == "sg-act-public-api.hoyolab.com" &&
              url.query == "server=prod_gf_jp&role_id=1300000000", "note destination and query")
        check(!request.httpShouldHandleCookies && request.cachePolicy == .reloadIgnoringLocalCacheData &&
              request.value(forHTTPHeaderField:"Cookie") == "ltuid_v2=123; ltoken_v2=mock", "explicit cookies only")
        let task = session.dataTask(with:request)
        let redirect = HTTPURLResponse(url:url, statusCode:302, httpVersion:nil, headerFields:nil)!
        var rejected = false
        (session.delegate as? URLSessionTaskDelegate)?.urlSession?(session, task:task,
            willPerformHTTPRedirection:redirect, newRequest:URLRequest(url:URL(string:"https://example.invalid/")!)) {
                rejected = $0 == nil
            }
        task.cancel()
        check(rejected, "no redirect")
        do {
            _ = try HoYoLABZZZ.parse(Data(#"{"retcode":321,"message":"private-test-value"}"#.utf8))
            check(false, "server error expected")
        } catch {
            check(!String(describing:error).contains("private-test-value") &&
                  !error.localizedDescription.contains("private-test-value"), "discard server details")
        }
        print("PASS offline request policy, redirect refusal and error privacy")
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
