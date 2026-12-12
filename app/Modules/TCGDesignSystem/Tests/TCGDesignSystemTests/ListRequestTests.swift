import TCGListCore
import Testing

struct ListRequestTests {
    @Test func `Finishing a superseded request leaves the newer request loading`() {
        var request = ListRequest()
        let old = request.begin()
        let latest = request.begin()
        let stale = request.finish(old)
        #expect(!stale)
        #expect(request.isLoading)
        let applied = request.finish(latest)
        #expect(applied)
        #expect(!request.isLoading)
        let duplicate = request.finish(latest)
        #expect(!duplicate)
    }

    @Test func `Cancellation rejects late responses`() {
        var request = ListRequest()
        let id = request.begin()
        request.cancel()
        #expect(!request.isCurrent(id))
        let cancelled = request.finish(id)
        #expect(!cancelled)
    }
}
