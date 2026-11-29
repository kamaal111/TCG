import TCGCache
import Testing

@MainActor
struct InFlightRequestsTests {
    @Test func `Concurrent reads of the same page share one request`() async {
        let requests = InFlightRequests<String, Int>()
        let gate = ReadGate()
        let first = Task { await requests.read("sets:page-2", perform: gate.read) }
        await gate.waitUntilStarted()
        let release = Task { gate.complete(with: 42) }
        let joined = await requests.read("sets:page-2") { 999 }

        #expect(joined == 42)
        #expect(await first.value == 42)
        await release.value
        #expect(requests.request(for: "sets:page-2") == nil)
    }

    @Test func `A replaced request cannot publish or clear its replacement`() async {
        let requests = InFlightRequests<String, Int>()
        let key = "sets:page-2"
        let firstGate = ReadGate()
        let first = requests.start(key) { id in
            let value = await firstGate.read()
            return requests.isCurrent(id, for: key) ? value : -1
        }
        await firstGate.waitUntilStarted()
        let replacementGate = ReadGate()
        let replacement = requests.start(key) { _ in await replacementGate.read() }
        await replacementGate.waitUntilStarted()

        firstGate.complete(with: 23)
        #expect(await first.task.value == -1)
        #expect(requests.request(for: key)?.id == replacement.id)
        replacementGate.complete(with: 42)
        #expect(await replacement.task.value == 42)
        #expect(requests.request(for: key) == nil)
    }

    @Test func `Cancelling one scope leaves an unrelated request running`() async {
        let requests = InFlightRequests<String, Int>()
        let setsGate = ReadGate()
        let sets = requests.start("sets:page-2") { _ in await setsGate.read() }
        let other = ReadGate()
        let unrelated = requests.start("checklist:page-2") { _ in await other.read() }
        await setsGate.waitUntilStarted()
        await other.waitUntilStarted()

        requests.cancel { $0.hasPrefix("sets:") }
        #expect(sets.task.isCancelled)
        #expect(requests.request(for: "sets:page-2") == nil)
        #expect(!unrelated.task.isCancelled)
        #expect(requests.request(for: "checklist:page-2")?.id == unrelated.id)
        other.complete(with: 42)
        #expect(await unrelated.task.value == 42)
        setsGate.complete(with: 23)
        _ = await sets.task.value
    }
}

@MainActor
private final class ReadGate {
    private let started = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
    private var result: CheckedContinuation<Int, Never>?

    func read() async -> Int {
        await withCheckedContinuation { result in
            self.result = result
            started.continuation.yield()
        }
    }

    func waitUntilStarted() async {
        var iterator = started.stream.makeAsyncIterator()
        _ = await iterator.next()
    }

    func complete(with value: Int) {
        result?.resume(returning: value)
        result = nil
    }
}
