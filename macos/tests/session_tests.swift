import Foundation
import Security

@main
enum SessionTests {
    static func main() throws {
        let domain = "local.dereqina.test." + UUID().uuidString
        let prefs = UserDefaults(suiteName: domain)!
        defer { prefs.removePersistentDomain(forName: domain) }
        var reads = [String]()
        var writes = 0
        var removals = 0
        var cancelled = 0
        var denyRemovalOf: String?
        var denied: OSStatus? = errSecUserCanceled
        var items = ["ltuid_v2": "123", "ltoken_v2": "fake"]
        var replies = [(Result<ZZZNote, Error>) -> Void]()
        let store = EnergySession.Store(read: { key in
            reads.append(key)
            if let denied { throw PetKeychain.Failure.status(denied) }
            guard let value = items[key] else { throw PetKeychain.Failure.status(errSecItemNotFound) }
            return value
        }, write: { key, value in
            writes += 1
            if let denied { throw PetKeychain.Failure.status(denied) }
            items[key] = value
        }, insertIfAbsent: { key, value in
            if items[key] == nil { items[key] = value }
        }, remove: { key in
            removals += 1
            if let denied, denyRemovalOf == nil || denyRemovalOf == key {
                return PetKeychain.deletionResult(denied)
            }
            return PetKeychain.deletionResult(items.removeValue(forKey:key) == nil ? errSecItemNotFound : errSecSuccess)
        })
        func session() -> EnergySession {
            EnergySession(defaults:prefs, store:store, fetch:{ _,_,_,_,reply in
                replies.append(reply)
                return { cancelled += 1 }
            })
        }
        func blockedLink(_ value: EnergySession) {
            let before = (writes, replies.count)
            for save in [true, false] {
                do {
                    try value.link(role:"1300000001",server:"prod_gf_jp",id:"321",token:"mock",remember:save)
                    preconditionFailure("must explicitly clear the previous account")
                } catch {}
            }
            _ = value.verify(role:"1300000001",server:"prod_gf_jp",id:"321",token:"mock") { result in
                if case .success = result { preconditionFailure("verification must be blocked") }
            }
            precondition(before == (writes, replies.count))
        }
        let clean = session()
        clean.refresh()
        clean.refresh(force:true)
        precondition(!clean.linked && !clean.canRefresh && reads.isEmpty && replies.isEmpty)
        prefs.set(true, forKey: "pet.hoyolab.enabled")
        prefs.set("1300000000", forKey: "pet.hoyolab.role")
        // A mismatched existing item must survive, and never become the active format.
        items[EnergySession.account] = "other"
        denied = nil
        let conflict = session()
        conflict.refresh(userInitiated:true)
        replies.removeFirst()(.success(ZZZNote(current:100,max:240,restore:20)))
        precondition(conflict.error != nil && !prefs.bool(forKey:"pet.hoyolab.combined"))
        precondition(items.removeValue(forKey:EnergySession.account) == "other" && reads.last == EnergySession.account)
        prefs.removeObject(forKey:"pet.hoyolab.legacyApproved")
        prefs.removeObject(forKey:"pet.hoyolab.snapshot.v2")
        reads.removeAll()
        denied = errSecUserCanceled
        let old = session()
        for _ in 0..<3 { old.refresh(force:true) }
        old.refresh(force:true)
        precondition(reads.isEmpty && old.pause == .legacy && old.canRefresh)
        old.refresh(userInitiated:true)
        for _ in 0..<100 { old.refresh(force:true) }
        precondition(old.canRecover && reads == ["ltuid_v2"] && replies.isEmpty)
        session().refresh(force:true)
        precondition(reads.count == 1)
        denied = nil
        old.refresh(userInitiated:true)
        precondition(reads == ["ltuid_v2","ltuid_v2","ltoken_v2"] && replies.count == 1 && !old.canRefresh)
        let note = ZZZNote(current:239,max:240,restore:30)
        replies.removeFirst()(.success(note))
        precondition(reads.count == 4 && reads.last == EnergySession.account && old.error == nil)
        precondition(items["ltuid_v2"] == "123" && items["ltoken_v2"] == "fake")
        precondition(prefs.bool(forKey:"pet.hoyolab.combined") && items[EnergySession.account] != nil)
        let restarted = session()
        restarted.refresh(force:true)
        precondition(reads.count == 5 && reads.last == EnergySession.account && replies.count == 1)
        replies.removeFirst()(.success(note))
        precondition(restarted.pause == nil && restarted.error == nil)
        let fetched = old.snapshot!.fetchedAt
        precondition(old.canRefresh && old.statusLine(at: fetched, compact: true).contains("約 1 分後滿"))
        precondition(old.statusLine(at: fetched.addingTimeInterval(30)).contains("推算已滿，待同步確認"))
        old.refresh(force:true)
        let timeout = NSError(domain:NSURLErrorDomain, code:NSURLErrorTimedOut,
                              userInfo:[NSLocalizedDescriptionKey:"private-test-value"])
        replies.removeFirst()(.failure(timeout))
        precondition(old.error == ZZZNoteError.network.localizedDescription)
        precondition(old.pause == nil && old.freshness() == .offline && reads.count == 5)
        precondition(old.freshnessLine().contains("上次同步") && old.freshnessLine(compact:true) == "離線")
        precondition(old.unlink().ok)
        try old.link(role:"1300000000",server:"prod_gf_jp",id:"123",token:"fake",verified:note)
        old.refresh()
        precondition(writes == 1 && replies.isEmpty && old.snapshot?.current == 239)
        let combined = session()
        combined.refresh(userInitiated:true)
        precondition(reads.last == EnergySession.account && reads.count == 6)
        replies.removeFirst()(.success(note))
        combined.refresh(force:true)
        precondition(reads.count == 6)
        replies.removeFirst()(.failure(ZZZNoteError.notLoggedIn))
        for _ in 0..<10 { combined.refresh(force:true); session().refresh(force:true) }
        precondition(replies.isEmpty && reads.count == 6 && combined.pause == .expired && !combined.canRefresh && !combined.confirmedFull)
        blockedLink(combined)
        precondition(combined.unlink().ok)
        try combined.link(role:"1300000000",server:"prod_gf_jp",id:"123",token:"fake",verified:note)
        denied = errSecInteractionNotAllowed
        let blocked = session()
        for _ in 0..<3 { blocked.refresh(force:true) }
        precondition(reads.count == 7 && reads.last == EnergySession.account && blocked.pause == .keychain && blocked.freshness() != .authExpired)
        blocked.refresh(userInitiated:true)
        session().refresh(force:true)
        precondition(reads.count == 8 && blocked.canRecover && replies.isEmpty)
        denied = nil
        blocked.refresh(userInitiated:true)
        precondition(reads.count == 9 && reads.last == EnergySession.account && replies.count == 1 && blocked.pause == nil)
        replies.removeFirst()(.success(note))
        blocked.refresh(force:true)
        precondition(reads.count == 9 && replies.count == 1)
        replies.removeFirst()(.success(note))

        denied = errSecInteractionNotAllowed
        let recovery = session()
        recovery.refresh(force:true)
        let priorItems = items
        let role = recovery.role, server = recovery.server
        precondition(recovery.canRecover)
        for (uid, region) in [("999",server),(role,"other")] {
            _ = recovery.verify(role:uid,server:region,id:"123",token:"new",recovering:true) { result in
                if case .success = result { preconditionFailure("changed role accepted") }
            }
            precondition(replies.isEmpty)
        }
        var applied = false
        let stop = recovery.verify(role:role,server:server,id:"123",token:"new",recovering:true) { _ in applied = true }
        stop()
        replies.removeFirst()(.success(note))
        precondition(!applied && recovery.canRecover && items == priorItems)
        _ = recovery.verify(role:role,server:server,id:"123",token:"new",recovering:true) { result in
            do {
                try recovery.recover(role:role,server:server,id:"123",token:"new",verified:result.get())
                preconditionFailure("read-back denied")
            } catch {}
        }
        replies.removeFirst()(.success(note))
        precondition(recovery.canRecover && prefs.string(forKey:"pet.hoyolab.activeSlot") == nil)
        denied = nil
        _ = recovery.verify(role:role,server:server,id:"123",token:"new",recovering:true) { result in
            try! recovery.recover(role:role,server:server,id:"123",token:"new",verified:result.get())
        }
        replies.removeFirst()(.success(note))
        precondition(recovery.pause == nil && items[EnergySession.account] == priorItems[EnergySession.account])
        let afterRecovery = session()
        afterRecovery.refresh(force:true)
        precondition(reads.last!.hasPrefix("session.v1.") && replies.count == 1)
        replies.removeFirst()(.success(note))
        precondition(afterRecovery.pause == nil && afterRecovery.snapshot?.current == note.current)
        print("PASS recovery UID and server lock, cancellation, denied read-back, original item preserved, restart")
        denied = errSecInteractionNotAllowed
        let priorRemovals = removals
        precondition(!afterRecovery.unlink().ok && removals == priorRemovals + 1 && afterRecovery.needsCleanup && !afterRecovery.linked)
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
        blockedLink(memory)
        precondition(memory.unlink().ok && !memory.temporary && !memory.linked)
        precondition(before == (reads.count, writes, removals))
        denied = nil
        let active = session()
        try active.link(role:"1300000000",server:"prod_gf_jp",id:"123",token:"fake",verified:note)
        let original = items
        let beforeActive = cancelled
        active.refresh(force:true)
        blockedLink(active)
        precondition(active.accountState == .permanent && items == original && cancelled == beforeActive)
        precondition(active.unlink().ok && items.isEmpty && cancelled == beforeActive + 1)
        try active.link(role:"1300000001",server:"prod_gf_jp",id:"321",token:"mock",verified:note,remember:false)
        replies.removeFirst()(.failure(ZZZNoteError.notLoggedIn))
        precondition(active.temporary && active.error == nil && active.pause == nil && !session().linked)
        precondition(active.unlink().ok && items.isEmpty && !session().linked)
        try active.link(role:"1300000000",server:"prod_gf_jp",id:"123",token:"mock",verified:note)
        let restored = session()
        precondition(restored.linked && restored.role == "1300000000" && restored.snapshot?.current == 239)
        restored.refresh(force:true)
        items["ltoken_v2"] = "mock"
        items["ltuid_v2"] = "123"
        denyRemovalOf = "ltoken_v2"
        denied = errSecAuthFailed
        precondition(!restored.unlink().ok && cancelled == beforeActive + 2 && restored.needsCleanup)
        precondition(items[EnergySession.account] == nil && items.count == 2)
        replies.removeFirst()(.success(note))
        precondition(restored.snapshot == nil && prefs.data(forKey:"pet.hoyolab.snapshot.v2") == nil)
        for status in [errSecUserCanceled, errSecInteractionNotAllowed, errSecNotAvailable] {
            denied = status
            let retry = session()
            retry.refresh(force:true)
            precondition(!retry.linked && retry.needsCleanup && replies.isEmpty)
            blockedLink(retry)
            precondition(!retry.unlink().ok && retry.needsCleanup && items.count == 2)
        }
        denied = nil
        precondition(session().unlink().ok && items.isEmpty && !session().needsCleanup)
        session().refresh(force:true)
        precondition(replies.isEmpty && PetKeychain.deletionResult(errSecItemNotFound).missing)
        print("PASS unlinked startup, cancellation, temporary account isolation, partial deletion and retry after restart")
        // Missing or malformed records cannot be repaired by approving another read.
        for bad in [nil, "not-json"] as [String?] {
            denied = nil
            let saved = session()
            try saved.link(role:"1300000000",server:"prod_gf_jp",id:"123",token:"fake",verified:note)
            items[EnergySession.account] = bad
            let initialReads = reads.count
            let broken = session()
            broken.refresh()
            precondition(broken.requiresRelink && !broken.canLink, "broken records require relinking")
            for _ in 0..<20 {
                let restarted = session()
                restarted.refresh(force:true)
                restarted.refresh(userInitiated:true)
                precondition(restarted.requiresRelink && !restarted.canLink)
            }
            precondition(reads.count == initialReads + 1 && replies.isEmpty)
            precondition(broken.unlink().ok)
            try broken.link(role:"1300000000",server:"prod_gf_jp",id:"123",token:"fake",verified:note)
            precondition(session().pause == nil && broken.unlink().ok)
        }
        let policy = session()
        precondition(!policy.offline && policy.pauseWhenHidden)
        let initialCancels = cancelled
        var completed = false
        let cancel = policy.verify(role:"1300000000",server:"prod_gf_jp",id:"123",token:"mock") { _ in completed = true }
        policy.setOffline(true)
        cancel()
        blockedLink(policy)
        policy.setOffline(false)
        replies.removeFirst()(.success(note))
        precondition(!completed && cancelled == initialCancels+1)
        try policy.link(role:"1300000000",server:"prod_gf_jp",id:"123",token:"mock",verified:note)
        policy.refresh(force:true)
        policy.setHidden(true)
        policy.refresh(force:true)
        precondition(cancelled == initialCancels+2 && !policy.fetching && replies.count == 1)
        policy.refresh(userInitiated:true)
        policy.setHidden(true)
        precondition(policy.fetching && replies.count == 2)
        replies.removeFirst()(.success(ZZZNote(current:1,max:240)))
        precondition(policy.fetching && policy.snapshot?.current == 239)
        policy.setOffline(true)
        precondition(!policy.fetching && cancelled == initialCancels+3 && policy.linked)
        let loaded = session()
        let readCount = reads.count
        for _ in 0..<5 {
            loaded.refresh()
            loaded.refresh(force:true)
            loaded.refresh(userInitiated:true)
        }
        precondition(loaded.offline && reads.count == readCount && replies.count == 1)
        precondition(loaded.freshness() == .offline && !loaded.canRefresh && !loaded.confirmedFull && loaded.snapshot?.current == 239)
        policy.setOffline(false)
        policy.setHidden(false)
        policy.refresh()
        policy.refresh()
        precondition(replies.count == 2)
        replies.removeFirst()(.failure(ZZZNoteError.notLoggedIn))
        precondition(policy.fetching && policy.pause == nil)
        replies.removeFirst()(.success(note))
        policy.setPauseWhenHidden(false)
        policy.setHidden(true)
        policy.refresh(force:true)
        precondition(policy.fetching && !session().pauseWhenHidden)
        replies.removeFirst()(.success(note))
        policy.setOffline(true)
        precondition(policy.unlink().ok && items.isEmpty && session().offline && !session().linked)
        print("PASS one account, hidden sync, offline persistence, cancelled verification, late replies and offline unlink")
        print("PASS missing and malformed credentials, restart, relink without repeated reads")
        print("PASS session-only link, refresh and logout, zero keychain access")
        print("PASS old account, 100 blocked retries, restart, silent access, session reuse, failure classification, unlink retry")
    }
}
