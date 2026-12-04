import SwiftUI
import TCGScrollTesting
import Testing

public actor PaginationRequestGate {
    public private(set) var requestCount = 0
    private var released = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    public init() {}

    public func suspend() async {
        requestCount += 1
        guard !released else { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    public func release() {
        released = true
        for request in waiting { request.resume() }
        waiting.removeAll()
    }
}

@MainActor
public func assertPaginationPreservesViewport<Content: View>(
    _ content: Content,
    gate: PaginationRequestGate,
    didAppend: () -> Bool
) async throws {
    await ScreenTestQueue.acquire()
    defer { ScreenTestQueue.release() }

    let viewport = CGRect(x: 0, y: 0, width: 390, height: 480)
    let host = PaginationScrollHost(
        content.frame(width: viewport.width, height: viewport.height),
        viewport: viewport
    )
    defer {
        host.close()
        Task { await gate.release() }
    }

    try await waitForPagination("Render a first page taller than the viewport") {
        host.metrics.maxOffset > 300
    }
    try #require(await gate.requestCount == 0)

    var before = host.metrics
    try await waitForPagination("Scroll to the end and request the continuation") {
        if await gate.requestCount > 0 { return true }
        let current = host.metrics
        let remaining = current.maxOffset - current.offset
        // Let lazy rows resolve their heights before reaching the continuation marker.
        host.scrollDown(by: remaining > 240 ? 200 : 12)
        before = host.metrics
        return false
    }
    try #require(before.offset > 200)
    let loading = host.metrics
    // A lazy grid can revise its estimated height and clamp the scroll view to its true end.
    let expectedOffset = min(before.offset, loading.maxOffset)
    try #require(loading.offset > 200)
    #expect(abs(loading.offset - expectedOffset) < viewport.height / 4, "Started at \(before), loading at \(loading)")

    await gate.release()
    try await waitForPagination("Render the appended results") {
        didAppend() && host.metrics.height > before.height + 300
    }
    let appended = host.metrics
    #expect(abs(appended.offset - loading.offset) < 8, "Started at \(loading), appended at \(appended)")
    #expect(await gate.requestCount == 1)
}

@MainActor
private func waitForPagination(_ milestone: String, _ condition: () async -> Bool) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now + .seconds(15)
    while clock.now < deadline {
        if await condition() { return }
        try await Task.sleep(for: .milliseconds(10))
    }
    try #require(await condition(), "\(milestone)")
}
