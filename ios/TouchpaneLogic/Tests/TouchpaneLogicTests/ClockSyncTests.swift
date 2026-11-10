import Testing
@testable import TouchpaneLogic

struct ClockSyncTests {
    /// Mac clock is 2.5 s ahead; delays are uneven on slow round trips.
    func exchange(_ start: Double, up: Double, down: Double, offset: Double = 2.5) -> ClockSync.Exchange {
        ClockSync.Exchange(t0: start, t1: start + up + offset, t2: start + up + offset + 0.001, t3: start + up + 0.001 + down)
    }

    @Test func symmetricRoundTripsGiveTheOffsetExactly() {
        var sync = ClockSync()
        for i in 0..<5 { sync.add(exchange(Double(i), up: 0.01, down: 0.01)) }
        #expect(abs(sync.offset! - 2.5) < 1e-9)
        #expect(abs(sync.uncertainty! - 0.01) < 1e-9)
    }

    @Test func slowLopsidedTripsDontPullTheEstimate() {
        var sync = ClockSync()
        for i in 0..<10 { sync.add(exchange(Double(i), up: 0.008, down: 0.008)) }
        for i in 10..<15 { sync.add(exchange(Double(i), up: 0.4, down: 0.01)) }  // Wi-Fi hiccups one way
        #expect(abs(sync.offset! - 2.5) < 0.005)
    }

    @Test func impossibleExchangesAreIgnoredAndOldOnesAgeOut() {
        var sync = ClockSync(window: 3)
        sync.add(ClockSync.Exchange(t0: 0, t1: 5, t2: 5, t3: -1))  // negative round trip
        #expect(sync.offset == nil)
        for i in 0..<5 { sync.add(exchange(Double(i), up: 0.01, down: 0.01, offset: Double(i))) }
        #expect(sync.exchanges.count == 3 && abs(sync.offset! - 3) < 1e-9)  // median of the three kept  // equal round trips: the newest wins
    }
}
