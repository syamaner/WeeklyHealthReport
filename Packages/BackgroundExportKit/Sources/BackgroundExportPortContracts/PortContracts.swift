import BackgroundExportApplication
import BackgroundExportDomain
import Foundation

// Shared port contract suites (docs/background-export-v1.md section 11, P2 gate D11). Each suite
// drives a conformer through its cases and returns the violations it found; every test target
// asserts that the list is empty with its own XCTest. Foundation only: no XCTest here.

public struct ContractViolation: Equatable, Sendable, CustomStringConvertible {
    public let contractCase: String
    public let message: String

    public init(_ contractCase: String, _ message: String) {
        self.contractCase = contractCase
        self.message = message
    }

    public var description: String { "\(contractCase): \(message)" }
}

// MARK: ExportQueueStoring

public enum ExportQueueCommitBoundary: Sendable {
    /// New payload files are written; the state document is not yet replaced.
    case payloadsWritten
    /// The state document is replaced; removed payloads are not yet deleted.
    case stateReplaced
}

/// One conformer under test, with the hooks the suite needs to reach each boundary.
public protocol ExportQueueContractSubject: AnyObject {
    var store: any ExportQueueStoring { get }
    /// Makes the store's storage unavailable (as when the device is locked) or available.
    func setUnavailable(_ unavailable: Bool)
    /// Runs `transaction` but stops after `boundary`, as a crash there would.
    func commitInterrupted(_ transaction: ExportQueueTransaction, after boundary: ExportQueueCommitBoundary) throws
    /// Payload identifiers in active storage, named by the state or not.
    func storedPayloadIDs() -> Set<String>
    /// Payload identifiers kept in `retained/`.
    func retainedPayloadIDs() -> Set<String>
    /// Replaces a stored payload's bytes.
    func overwritePayload(_ itemID: String, with data: Data)
    /// Deletes a stored payload.
    func deletePayload(_ itemID: String)
}

public enum ExportQueueStoringContract {
    /// Runs every case, each against a fresh subject.
    public static func run(
        hashing: any ExportHashing,
        makeSubject: () throws -> any ExportQueueContractSubject
    ) -> [ContractViolation] {
        var violations: [ContractViolation] = []
        func check(_ name: String, _ body: (any ExportQueueContractSubject, inout [ContractViolation]) throws -> Void) {
            do {
                let subject = try makeSubject()
                try body(subject, &violations)
            } catch {
                violations.append(ContractViolation(name, "unexpected error \(error)"))
            }
        }
        let first = Data(#"{"synthetic":1}"#.utf8)
        let second = Data(#"{"synthetic":2}"#.utf8)
        let stateOne = sampleState(itemIDs: ["item-1"], hashes: ["item-1": hashing.sha256(first)])
        let stateTwo = sampleState(itemIDs: ["item-2"], hashes: ["item-2": hashing.sha256(second)])

        check("empty load") { subject, violations in
            let state = try subject.store.load()
            if state != .empty { violations.append(ContractViolation("empty load", "a new queue must load empty")) }
        }

        check("round trip") { subject, violations in
            try subject.store.commit(ExportQueueTransaction(state: stateOne, addedPayloads: ["item-1": first]))
            if try subject.store.load() != stateOne {
                violations.append(ContractViolation("round trip", "the committed state must load unchanged"))
            }
            if try subject.store.payload(for: "item-1", expectedSHA256: hashing.sha256(first)) != first {
                violations.append(ContractViolation("round trip", "payload bytes must round trip exactly"))
            }
        }

        check("round trip under a changed default time zone") { subject, violations in
            try subject.store.commit(ExportQueueTransaction(state: stateOne, addedPayloads: ["item-1": first]))
            let original = NSTimeZone.default
            defer { NSTimeZone.default = original }
            for zone in ["Pacific/Kiritimati", "America/Adak"] {
                NSTimeZone.default = TimeZone(identifier: zone)!
                if try subject.store.load() != stateOne {
                    violations.append(ContractViolation("round trip under a changed default time zone", "state differs under \(zone)"))
                }
            }
        }

        check("payload checks") { subject, violations in
            try subject.store.commit(ExportQueueTransaction(state: stateOne, addedPayloads: ["item-1": first]))
            subject.overwritePayload("item-1", with: second)
            expect(PayloadReadFailure.hashMismatch, "payload checks", "a changed payload is a hash mismatch", &violations) {
                _ = try subject.store.payload(for: "item-1", expectedSHA256: hashing.sha256(first))
            }
            subject.deletePayload("item-1")
            expect(PayloadReadFailure.missing, "payload checks", "a deleted payload is missing", &violations) {
                _ = try subject.store.payload(for: "item-1", expectedSHA256: hashing.sha256(first))
            }
        }

        check("unavailable is not empty") { subject, violations in
            try subject.store.commit(ExportQueueTransaction(state: stateOne, addedPayloads: ["item-1": first]))
            subject.setUnavailable(true)
            expect(QueueLoadFailure.unavailable, "unavailable is not empty", "load while unavailable", &violations) {
                _ = try subject.store.load()
            }
            expect(PayloadReadFailure.unavailable, "unavailable is not empty", "payload while unavailable", &violations) {
                _ = try subject.store.payload(for: "item-1", expectedSHA256: hashing.sha256(first))
            }
            expect(QueueCommitFailure.unavailable, "unavailable is not empty", "commit while unavailable", &violations) {
                try subject.store.commit(ExportQueueTransaction(state: stateTwo, addedPayloads: ["item-2": second], removedPayloads: ["item-1"]))
            }
            subject.setUnavailable(false)
            if try subject.store.load() != stateOne {
                violations.append(ContractViolation("unavailable is not empty", "nothing may change while unavailable"))
            }
        }

        check("crash after new payloads") { subject, violations in
            try subject.store.commit(ExportQueueTransaction(state: stateOne, addedPayloads: ["item-1": first]))
            try subject.commitInterrupted(
                ExportQueueTransaction(state: stateTwo, addedPayloads: ["item-2": second], removedPayloads: ["item-1"]),
                after: .payloadsWritten
            )
            if try subject.store.load() != stateOne {
                violations.append(ContractViolation("crash after new payloads", "load must return the state before the commit"))
            }
            if subject.storedPayloadIDs() != ["item-1"] {
                violations.append(ContractViolation("crash after new payloads", "an orphan payload must be deleted on load"))
            }
        }

        check("crash after the state") { subject, violations in
            try subject.store.commit(ExportQueueTransaction(state: stateOne, addedPayloads: ["item-1": first]))
            try subject.commitInterrupted(
                ExportQueueTransaction(state: stateTwo, addedPayloads: ["item-2": second], removedPayloads: ["item-1"]),
                after: .stateReplaced
            )
            if try subject.store.load() != stateTwo {
                violations.append(ContractViolation("crash after the state", "load must return the state after the commit"))
            }
            if subject.storedPayloadIDs() != ["item-2"] {
                violations.append(ContractViolation("crash after the state", "a removed payload must be deleted on load"))
            }
        }

        check("retained payloads") { subject, violations in
            try subject.store.commit(ExportQueueTransaction(state: stateOne, addedPayloads: ["item-1": first]))
            try subject.store.commit(ExportQueueTransaction(state: .empty, retainedPayloads: ["item-1"]))
            if !subject.storedPayloadIDs().isEmpty || subject.retainedPayloadIDs() != ["item-1"] {
                violations.append(ContractViolation("retained payloads", "a retained payload moves to retained/ and is never deleted"))
            }
            _ = try subject.store.load()
            if subject.retainedPayloadIDs() != ["item-1"] {
                violations.append(ContractViolation("retained payloads", "orphan cleanup must leave retained/ alone"))
            }
        }

        // #628: payloads retained for checking follow the same rule, including across a crash
        // after the state is replaced (copied before the state stops naming them).
        check("retained for checking") { subject, violations in
            try subject.store.commit(ExportQueueTransaction(state: stateOne, addedPayloads: ["item-1": first]))
            try subject.commitInterrupted(ExportQueueTransaction(state: .empty, retainedForCheck: ["item-1"]), after: .stateReplaced)
            _ = try subject.store.load()
            if !subject.storedPayloadIDs().isEmpty || subject.retainedPayloadIDs() != ["item-1"] {
                violations.append(ContractViolation("retained for checking", "a payload retained for checking survives a crash in retained/"))
            }
        }
        return violations
    }

    /// A state with one captured item per identifier, every optional field set where it has one.
    public static func sampleState(itemIDs: [String], hashes: [String: String]) -> ExportQueueState {
        let day = ReportDay(date: "2026-11-29", timeZoneID: "Europe/London")
        let instant = Date(timeIntervalSince1970: 1_796_000_000.123)
        return ExportQueueState(
            consent: ExportConsentRecord(
                revision: 3, enabled: true,
                kinds: [ExportKindConsent(kind: .health, enabledOn: "2026-11-29", timeZoneID: "Europe/London")],
                interval: .oneHour, bindingRef: "binding-1",
                healthInclusions: HealthInclusions(glucoseReadings: false, nutritionSourceBundleID: "invented.source"),
                disclosureVersion: "background-export-consent-v1", changedAt: instant
            ),
            reads: [ExportReadRecord(day: day, window: .provisionalToday, kinds: [.health], startedAt: instant, outcome: .captured)],
            tracks: [ExportTrack(key: ExportTrackKey(day: day, kind: .health), attempts: 1, nextAttemptAt: instant)],
            items: itemIDs.map { id in
                ExportQueueItem(
                    itemID: id, day: day, kind: .health, window: .provisionalToday, cutoff: instant,
                    consentRevision: 3, bindingRef: "binding-1", transportSHA256: hashes[id] ?? "",
                    contentFingerprint: "fp-\(id)", fingerprintVersion: ContentFingerprint.version,
                    orderingToken: "token-\(id)", byteCount: 15, capturedAt: instant, updatedAt: instant
                )
            }
        )
    }

    private static func expect<Failure: Error & Equatable>(
        _ expected: Failure,
        _ contractCase: String,
        _ message: String,
        _ violations: inout [ContractViolation],
        _ body: () throws -> Void
    ) {
        do {
            try body()
            violations.append(ContractViolation(contractCase, "\(message): expected \(expected), nothing thrown"))
        } catch let failure as Failure where failure == expected {
        } catch {
            violations.append(ContractViolation(contractCase, "\(message): expected \(expected), got \(error)"))
        }
    }
}

// MARK: ExportTransferring

public protocol ExportTransferContractSubject: AnyObject {
    var transfer: any ExportTransferring { get }
    var bindingRef: String { get }
    /// A valid payload of `kind` for `reportDate`; a higher generation orders later.
    func payload(kind: ExportFileKind, reportDate: String, generation: Int) -> Data
    func sha256(_ data: Data) -> String
    /// The ordering token `payload` carries.
    func orderingToken(_ payload: Data) -> String
    /// Create and update submissions made so far.
    func submissionCount() async -> Int
    /// The next submission commits remotely but its response is lost, and the read-back that
    /// would reconcile it fails too.
    func arrangeLostResponse() async
    /// Protected data is unavailable for the next call.
    func arrangeLocked() async
    /// The network path is unsatisfied for the next call.
    func arrangeOffline() async
    /// Automatic work is cancelled before the next call submits.
    func arrangeCancellationBeforeSubmission() async
    /// What the Drive registry records as verified for the identity.
    func registryVerified(kind: ExportFileKind, reportDate: String) async -> RemoteVerifiedRecord?
}

public enum ExportTransferringContract {
    public static func run(makeSubject: () async throws -> any ExportTransferContractSubject) async -> [ContractViolation] {
        var violations: [ContractViolation] = []
        let date = "2026-11-29"

        do {
            let subject = try await makeSubject()
            await subject.arrangeLostResponse()
            let outcome = await subject.transfer.submit(kind: .health, reportDate: date, payload: subject.payload(kind: .health, reportDate: date, generation: 1), bindingRef: subject.bindingRef)
            if case .retryable = outcome {
                violations.append(ContractViolation("no retryable after a possible submission", "a lost response gave retryable"))
            }
            let sent = await subject.submissionCount()
            let lost = subject.payload(kind: .health, reportDate: date, generation: 1)
            let reconciled = await subject.transfer.reconcileOnly(
                kind: .health, reportDate: date, bindingRef: subject.bindingRef,
                expectedSHA256: subject.sha256(lost), orderingToken: subject.orderingToken(lost)
            )
            if await subject.submissionCount() != sent {
                violations.append(ContractViolation("reconcileOnly never submits", "reconcileOnly made a submission (\(reconciled))"))
            }
        } catch {
            violations.append(ContractViolation("no retryable after a possible submission", "unexpected error \(error)"))
        }

        for (name, arrange, expected) in [
            ("waiting while locked", { (subject: any ExportTransferContractSubject) async in await subject.arrangeLocked() }, TransferOutcome.waiting(.locked)),
            ("waiting while offline", { (subject: any ExportTransferContractSubject) async in await subject.arrangeOffline() }, TransferOutcome.waiting(.offline)),
            ("notSubmitted before submission", { (subject: any ExportTransferContractSubject) async in await subject.arrangeCancellationBeforeSubmission() }, TransferOutcome.notSubmitted)
        ] {
            do {
                let subject = try await makeSubject()
                await arrange(subject)
                let outcome = await subject.transfer.submit(kind: .food, reportDate: date, payload: subject.payload(kind: .food, reportDate: date, generation: 1), bindingRef: subject.bindingRef)
                if outcome != expected { violations.append(ContractViolation(name, "expected \(expected), got \(outcome)")) }
                if await subject.submissionCount() != 0 { violations.append(ContractViolation(name, "a submission was made")) }
            } catch {
                violations.append(ContractViolation(name, "unexpected error \(error)"))
            }
        }

        do {
            let subject = try await makeSubject()
            let payload = subject.payload(kind: .health, reportDate: date, generation: 2)
            let outcome = await subject.transfer.submit(kind: .health, reportDate: date, payload: payload, bindingRef: subject.bindingRef)
            guard case .verified = outcome else {
                violations.append(ContractViolation("lastVerified reflects the registry", "a clean submit gave \(outcome)"))
                return violations
            }
            let reported = await subject.transfer.lastVerified(kind: .health, reportDate: date, bindingRef: subject.bindingRef)
            let registry = await subject.registryVerified(kind: .health, reportDate: date)
            if reported != registry || reported?.payloadSHA256 != subject.sha256(payload) {
                violations.append(ContractViolation("lastVerified reflects the registry", "reported \(String(describing: reported)), registry \(String(describing: registry))"))
            }
            if await subject.transfer.lastVerified(kind: .food, reportDate: date, bindingRef: subject.bindingRef) != nil {
                violations.append(ContractViolation("lastVerified reflects the registry", "an identity with nothing verified must be nil"))
            }

            // A held item older than the verified file, with no pending record of its own left, is
            // resolved as superseded: never committed for the wrong hash, never left unknown.
            let older = subject.payload(kind: .health, reportDate: date, generation: 1)
            let sent = await subject.submissionCount()
            let displaced = await subject.transfer.reconcileOnly(
                kind: .health, reportDate: date, bindingRef: subject.bindingRef,
                expectedSHA256: subject.sha256(older), orderingToken: subject.orderingToken(older)
            )
            if displaced != .superseded {
                violations.append(ContractViolation("a displaced held item is superseded", "expected superseded, got \(displaced)"))
            }
            if await subject.submissionCount() != sent {
                violations.append(ContractViolation("a displaced held item is superseded", "reconcileOnly made a submission"))
            }
        } catch {
            violations.append(ContractViolation("lastVerified reflects the registry", "unexpected error \(error)"))
        }
        return violations
    }
}

// MARK: DailySnapshotReading

public protocol DailySnapshotReadingContractSubject: AnyObject {
    var reader: any DailySnapshotReading { get }
    /// Protected data becomes unavailable while `kind` is being read.
    func arrangeLock(during kind: ExportFileKind) async
    /// The read of `kind` fails.
    func arrangeFailure(of kind: ExportFileKind) async
    /// The live Export screen's choices, which a capture must never use.
    func setLiveInclusions(_ inclusions: HealthInclusions) async
    /// The inclusions the last health read used.
    func lastUsedInclusions() async -> HealthInclusions?
    /// A request for a synthetic day the subject's stores hold.
    func request(kinds: Set<ExportFileKind>, inclusions: HealthInclusions) -> CaptureRequest
}

public enum DailySnapshotReadingContract {
    public static func run(makeSubject: () async throws -> any DailySnapshotReadingContractSubject) async -> [ContractViolation] {
        var violations: [ContractViolation] = []
        let inclusions = HealthInclusions(glucoseReadings: false, nutritionSourceBundleID: nil)

        for kind in ExportFileKind.allCases {
            let name = "a lock during the \(kind.rawValue) read"
            do {
                let subject = try await makeSubject()
                await subject.arrangeLock(during: kind)
                let outcome = await subject.reader.capture(subject.request(kinds: [kind], inclusions: inclusions))
                guard case .inaccessible = outcome else {
                    violations.append(ContractViolation(name, "must be inaccessible, never captured or an empty day; got \(outcome)"))
                    continue
                }
            } catch {
                violations.append(ContractViolation(name, "unexpected error \(error)"))
            }
        }

        for failing in ExportFileKind.allCases {
            let other: ExportFileKind = failing == .health ? .food : .health
            let name = "the \(other.rawValue) file survives a failed \(failing.rawValue) read"
            do {
                let subject = try await makeSubject()
                await subject.arrangeFailure(of: failing)
                let outcome = await subject.reader.capture(subject.request(kinds: [.health, .food], inclusions: inclusions))
                let files: [CapturedFile]
                switch outcome {
                case let .captured(captured), let .partial(captured, _): files = captured
                case .inaccessible, .failed: files = []
                }
                if !files.contains(where: { $0.kind == other }) || files.contains(where: { $0.kind == failing }) {
                    violations.append(ContractViolation(name, "kinds must succeed and fail independently; got \(outcome)"))
                }
            } catch {
                violations.append(ContractViolation(name, "unexpected error \(error)"))
            }
        }

        do {
            let subject = try await makeSubject()
            await subject.setLiveInclusions(HealthInclusions(glucoseReadings: true, nutritionSourceBundleID: "invented.live"))
            let requested = HealthInclusions(glucoseReadings: false, nutritionSourceBundleID: "invented.consented")
            _ = await subject.reader.capture(subject.request(kinds: [.health], inclusions: requested))
            if await subject.lastUsedInclusions() != requested {
                violations.append(ContractViolation("the request's inclusions", "a capture must use the request's inclusions, not live settings"))
            }
        } catch {
            violations.append(ContractViolation("the request's inclusions", "unexpected error \(error)"))
        }
        return violations
    }
}

// MARK: ExportQueueResetting (spec 5.4, P3 gate D18)

/// A resettable queue under test. Its payload identity reads the synthetic payloads this suite
/// builds with `payload(kind:reportDate:)`.
public protocol ExportQueueResetContractSubject: AnyObject {
    var store: any ExportQueueStoring { get }
    var resetting: any ExportQueueResetting { get }
    func setUnavailable(_ unavailable: Bool)
    /// A payload the subject's identity validation accepts as `kind` for `reportDate`.
    func payload(kind: ExportFileKind, reportDate: String, content: Int) -> Data
    /// Replaces the state document with bytes that do not decode.
    func corruptStateDocument()
    /// Replaces the state document with one of an unknown `queue_version`.
    func writeUnknownVersionStateDocument()
    /// Writes a payload file with no state document entry, as after a lost state document.
    func writeStrayPayload(_ itemID: String, data: Data)
    /// Seeds a retained payload kept when its folder was forgotten.
    func retainForgotten(_ itemID: String, data: Data)
    func storedPayloadIDs() -> Set<String>
}

public enum ExportQueueResettingContract {
    public static func run(
        hashing: any ExportHashing,
        makeSubject: () throws -> any ExportQueueResetContractSubject
    ) -> [ContractViolation] {
        var violations: [ContractViolation] = []
        func check(_ name: String, _ body: (any ExportQueueResetContractSubject, inout [ContractViolation]) throws -> Void) {
            do {
                let subject = try makeSubject()
                try body(subject, &violations)
            } catch {
                violations.append(ContractViolation(name, "unexpected error \(error)"))
            }
        }
        let date = "2026-11-29"

        check("nothing to reset") { subject, violations in
            if try subject.resetting.hasResettableContent() {
                violations.append(ContractViolation("nothing to reset", "an empty queue has nothing to reset"))
            }
            if try !subject.resetting.retained().isEmpty {
                violations.append(ContractViolation("nothing to reset", "an empty queue retains nothing"))
            }
        }

        check("reset keeps hash-matched payloads") { subject, violations in
            let bytes = subject.payload(kind: .health, reportDate: date, content: 1)
            let state = ExportQueueStoringContract.sampleState(itemIDs: ["item-1"], hashes: ["item-1": hashing.sha256(bytes)])
            try subject.store.commit(ExportQueueTransaction(state: state, addedPayloads: ["item-1": bytes]))
            if try !subject.resetting.hasResettableContent() {
                violations.append(ContractViolation("reset keeps hash-matched payloads", "a queue with a state document has content"))
            }
            let kept = try subject.resetting.reset { _ in false }
            let expected = RetainedPayloadSummary(id: "item-1", origin: .reset, kind: .health, reportDate: date, sha256: hashing.sha256(bytes))
            if kept != [expected] {
                violations.append(ContractViolation("reset keeps hash-matched payloads", "expected \([expected]), got \(kept)"))
            }
            if try subject.resetting.retained() != [expected] {
                violations.append(ContractViolation("reset keeps hash-matched payloads", "the retained listing must show it"))
            }
            if try subject.resetting.hasResettableContent() || !subject.storedPayloadIDs().isEmpty {
                violations.append(ContractViolation("reset keeps hash-matched payloads", "after a reset nothing is left to reset"))
            }
            if try subject.store.load() != .empty {
                violations.append(ContractViolation("reset keeps hash-matched payloads", "the state document must be gone"))
            }
        }

        for (name, damage) in [
            ("reset of a corrupt document", { (subject: any ExportQueueResetContractSubject) in subject.corruptStateDocument() }),
            ("reset of an unknown version", { (subject: any ExportQueueResetContractSubject) in subject.writeUnknownVersionStateDocument() })
        ] {
            check(name) { subject, violations in
                let good = subject.payload(kind: .food, reportDate: date, content: 2)
                let junk = Data("not a payload".utf8)
                let state = ExportQueueStoringContract.sampleState(itemIDs: ["item-1"], hashes: ["item-1": hashing.sha256(good)])
                try subject.store.commit(ExportQueueTransaction(state: state, addedPayloads: ["item-1": good]))
                subject.writeStrayPayload("item-2", data: junk)
                damage(subject)
                // The stored hashes cannot be read; only `keep` decides, and nothing it accepts is lost.
                let kept = try subject.resetting.reset { $0 == good }
                if kept.map(\.id) != ["item-1"] || kept.first?.kind != .food || kept.first?.reportDate != date {
                    violations.append(ContractViolation(name, "the accepted payload must be retained with its identity, got \(kept)"))
                }
                if !subject.storedPayloadIDs().isEmpty {
                    violations.append(ContractViolation(name, "no payload may remain in active storage"))
                }
                if try subject.store.load() != .empty {
                    violations.append(ContractViolation(name, "the state document must be gone"))
                }
            }
        }

        check("an unreadable hash never deletes an accepted payload") { subject, violations in
            let bytes = subject.payload(kind: .health, reportDate: date, content: 3)
            subject.writeStrayPayload("stray-1", data: bytes)
            let kept = try subject.resetting.reset { _ in true }
            if kept.map(\.id) != ["stray-1"] {
                violations.append(ContractViolation("an unreadable hash never deletes an accepted payload", "got \(kept)"))
            }
        }

        check("retained listing and removal") { subject, violations in
            let bytes = subject.payload(kind: .health, reportDate: date, content: 4)
            let state = ExportQueueStoringContract.sampleState(itemIDs: ["item-1"], hashes: ["item-1": hashing.sha256(bytes)])
            try subject.store.commit(ExportQueueTransaction(state: state, addedPayloads: ["item-1": bytes]))
            _ = try subject.resetting.reset { _ in false }
            let forgotten = subject.payload(kind: .food, reportDate: date, content: 5)
            subject.retainForgotten("item-9", data: forgotten)
            let listed = try subject.resetting.retained()
            let origins = Dictionary(uniqueKeysWithValues: listed.map { ($0.id, $0.origin) })
            if origins != ["item-1": .reset, "item-9": .forgottenDestination] {
                violations.append(ContractViolation("retained listing and removal", "expected one reset and one forgotten payload, got \(listed)"))
            }
            try subject.resetting.removeRetained(id: "item-1")
            if try subject.resetting.retained().map(\.id) != ["item-9"] {
                violations.append(ContractViolation("retained listing and removal", "removal must delete exactly the named payload"))
            }
        }

        check("unavailable") { subject, violations in
            subject.setUnavailable(true)
            do {
                _ = try subject.resetting.hasResettableContent()
                violations.append(ContractViolation("unavailable", "hasResettableContent must throw while unavailable"))
            } catch {}
            do {
                _ = try subject.resetting.reset { _ in true }
                violations.append(ContractViolation("unavailable", "reset must throw while unavailable"))
            } catch {}
        }
        return violations
    }
}

// MARK: reconcileRetained (P3 gate D17)

/// A transfer whose retained-payload reconcile is under test.
public protocol RetainedReconcileContractSubject: AnyObject {
    var transfer: any ExportTransferring { get }
    func payload(kind: ExportFileKind, reportDate: String, generation: Int) -> Data
    func sha256(_ data: Data) -> String
    /// Create and update submissions made so far.
    func submissionCount() async -> Int
    /// Leaves a pending operation of `payload` under a second binding, committed or not.
    func arrangePending(_ payload: Data, kind: ExportFileKind, reportDate: String, committed: Bool) async
}

public enum RetainedReconcileContract {
    public static func run(makeSubject: () async throws -> any RetainedReconcileContractSubject) async -> [ContractViolation] {
        var violations: [ContractViolation] = []
        let date = "2026-11-29"
        do {
            let subject = try await makeSubject()
            let payload = subject.payload(kind: .health, reportDate: date, generation: 1)
            let none = await subject.transfer.reconcileRetained(kind: .health, reportDate: date, expectedSHA256: subject.sha256(payload))
            if !none.isEmpty {
                violations.append(ContractViolation("nothing pending", "no pending operation carries the hash, got \(none)"))
            }
            await subject.arrangePending(payload, kind: .health, reportDate: date, committed: true)
            let sent = await subject.submissionCount()
            let committed = await subject.transfer.reconcileRetained(kind: .health, reportDate: date, expectedSHA256: subject.sha256(payload))
            if committed.count != 1 || !committed.allSatisfy({ if case .committed = $0 { true } else { false } }) {
                violations.append(ContractViolation("a committed retained payload", "expected one committed, got \(committed)"))
            }
            if await subject.submissionCount() != sent {
                violations.append(ContractViolation("reconcileRetained never submits", "a submission was made"))
            }
            let again = await subject.transfer.reconcileRetained(kind: .health, reportDate: date, expectedSHA256: subject.sha256(payload))
            // The pending record is gone; a binding whose verified file holds these bytes still
            // reports them committed, never pending again (P3 review F6).
            if !again.allSatisfy({ if case .committed = $0 { true } else { false } }) {
                violations.append(ContractViolation("a committed retained payload", "expected nothing pending or committed, got \(again)"))
            }
        } catch {
            violations.append(ContractViolation("a committed retained payload", "unexpected error \(error)"))
        }
        do {
            let subject = try await makeSubject()
            let payload = subject.payload(kind: .food, reportDate: date, generation: 1)
            await subject.arrangePending(payload, kind: .food, reportDate: date, committed: false)
            let sent = await subject.submissionCount()
            let released = await subject.transfer.reconcileRetained(kind: .food, reportDate: date, expectedSHA256: subject.sha256(payload))
            if released != [.notCommittedReleased] {
                violations.append(ContractViolation("an uncommitted retained payload", "expected notCommittedReleased, got \(released)"))
            }
            if await subject.submissionCount() != sent {
                violations.append(ContractViolation("reconcileRetained never submits", "a submission was made"))
            }
        } catch {
            violations.append(ContractViolation("an uncommitted retained payload", "unexpected error \(error)"))
        }
        return violations
    }
}
