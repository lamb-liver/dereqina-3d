import Foundation
import Security

@main
enum SessionTests {
    static func main() throws {
        let domain = "local.dereqina.test." + UUID().uuidString
        let prefs = UserDefaults(suiteName: domain)!
        defer { prefs.removePersistentDomain(forName: domain) }
        prefs.set(true, forKey: "pet.hoyolab.enabled")
        prefs.set("1300000000", forKey: "pet.hoyolab.role")
        var reads = [Bool]()
        var writes = 0
        var removals = 0
        var denied: OSStatus? = errSecUserCanceled
        var items = ["ltuid_v2": "123", "ltoken_v2": "fake"]
        var replies = [(Result<ZZZNote, Error>) -> Void]()
        let store = EnergySession.Store(read: { key, interactive in
            reads.append(interactive)
            if let denied { throw PetKeychain.Failure.status(denied) }
            guard let value = items[key] else { throw PetKeychain.Failure.status(errSecItemNotFound) }
            return value
        }, write: { key, value in
            writes += 1
            if let denied { throw PetKeychain.Failure.status(denied) }
            items[key] = value
        }, remove: { key in
            removals += 1
            if denied != nil { return .init(ok:false, error:"cancelled") }
            items.removeValue(forKey:key)
            return .init()
        })
        func session() -> EnergySession {
            EnergySession(defaults:prefs, store:store, fetch:{ _,_,_,_,reply in replies.append(reply) })
        }
        let old = session()
        for _ in 0..<3 { old.refresh(force:true) }
        precondition(reads.isEmpty && old.pause == .legacy)
        old.refresh(userInitiated:true)
        for _ in 0..<100 { old.refresh(force:true) }
        precondition(old.error?.contains("取消") == true && reads == [true] && replies.isEmpty)
        session().refresh(force:true)
        precondition(reads.count == 1)
        denied = nil
        old.refresh(userInitiated:true)
        precondition(reads == [true,true,true] && replies.count == 1)
        let note = ZZZNote(current:239,max:240,restore:30)
        replies.removeFirst()(.success(note))
        old.refresh(force:true)
        replies.removeFirst()(.failure(ZZZNoteError.network("offline")))
        precondition(old.pause == nil && old.freshness() == .offline && reads.count == 3)
        precondition(old.freshnessLine().contains("上次同步") && old.freshnessLine(compact:true) == "離線")
        try old.link(role:"1300000000",server:"prod_gf_jp",id:"123",token:"fake",verified:note)
        old.refresh()
        precondition(writes == 1 && replies.isEmpty && old.snapshot?.current == 239)
        let combined = session()
        combined.refresh(force:true)
        precondition(reads.last == false && reads.count == 4)
        replies.removeFirst()(.success(note))
        combined.refresh(force:true)
        precondition(reads.count == 4)
        replies.removeFirst()(.failure(ZZZNoteError.notLoggedIn))
        for _ in 0..<10 { combined.refresh(force:true); session().refresh(force:true) }
        precondition(replies.isEmpty && reads.count == 4 && combined.pause == .expired && !combined.confirmedFull)
        try combined.link(role:"1300000000",server:"prod_gf_jp",id:"123",token:"fake",verified:note)
        denied = errSecInteractionNotAllowed
        let blocked = session()
        for _ in 0..<3 { blocked.refresh(force:true) }
        precondition(reads.count == 5 && !reads.last! && blocked.pause == .keychain && blocked.freshness() != .authExpired)
        precondition(!blocked.unlink().ok && removals == 1 && blocked.needsCleanup && !blocked.linked)
        denied = nil
        precondition(session().unlink().ok && items.isEmpty && !blocked.needsCleanup)
        let memory = session()
        denied = errSecAuthFailed
        let before = (reads.count, writes, removals)
        try memory.link(role:"1300000001",server:"prod_gf_jp",id:"123",token:"fake",verified:note,remember:false)
        memory.refresh(force:true)
        replies.removeFirst()(.success(note))
        precondition(memory.temporary && memory.linked && !session().linked)
        precondition(prefs.data(forKey:"pet.hoyolab.snapshot.v2") == nil && prefs.string(forKey:"pet.hoyolab.role") == nil)
        precondition(memory.unlink().ok && !memory.temporary && !memory.linked)
        precondition(before == (reads.count, writes, removals))
        // Missing or malformed records cannot be repaired by approving another read.
        for bad in [nil, "not-json"] as [String?] {
            denied = nil
            let saved = session()
            try saved.link(role:"1300000000",server:"prod_gf_jp",id:"123",token:"fake",verified:note)
            items[EnergySession.account] = bad
            let initialReads = reads.count
            let broken = session()
            broken.refresh()
            precondition(broken.retryTitle == "重新連動 HoYoLAB…", "broken records require relinking")
            for _ in 0..<20 {
                let restarted = session()
                restarted.refresh(force:true)
                restarted.refresh(userInitiated:true)
                precondition(restarted.retryTitle == "重新連動 HoYoLAB…")
            }
            precondition(reads.count == initialReads + 1 && replies.isEmpty)
            try broken.link(role:"1300000000",server:"prod_gf_jp",id:"123",token:"fake",verified:note)
            precondition(session().pause == nil)
        }
        print("PASS missing and malformed credentials, restart, relink without repeated reads")
        print("PASS session-only link, refresh and logout, zero keychain access")
        print("PASS old account, 100 blocked retries, restart, silent access, session reuse, failure classification, unlink retry")
    }
}
