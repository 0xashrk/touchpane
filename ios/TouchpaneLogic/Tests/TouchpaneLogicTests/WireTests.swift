import Foundation
import Testing
@testable import TouchpaneLogic

struct WireTests {
    @Test(arguments: ["192.168.1.40", "10.0.0.7", "172.20.3.4", "169.254.9.9", "127.0.0.1", "::1", "fe80::1%en0",
                      "fd12:3456::1", "::ffff:192.168.1.40"])
    func localAddressesAreAccepted(_ host: String) { #expect(NetworkScope.isLocal(host)) }

    @Test(arguments: ["8.8.8.8", "172.32.0.1", "192.169.1.1", "2a00:1450::1", "example.com", "1.2.3", "300.1.1.1"])
    func everythingElseIsRefused(_ host: String) { #expect(!NetworkScope.isLocal(host)) }

    @Test func aBatchRoundTripsThroughJSON() throws {
        let batch = MotionBatch(session: "s1", sentAt: 12.5, samples: [
            MotionSample(seq: 3, watchUptime: 12.48, q: [0, 0, 0.1, 0.99], rot: [0.1, 0, 0], acc: [0, 0.01, 0], grav: [0, 0, -1]),
        ])
        #expect(try JSONDecoder().decode(MotionBatch.self, from: JSONEncoder().encode(batch)) == batch)
        let time = Wire.TimeRequest(t0: 5, last: ClockSync.Exchange(t0: 1, t1: 2, t2: 2.1, t3: 1.2))
        #expect(try JSONDecoder().decode(Wire.TimeRequest.self, from: JSONEncoder().encode(time)) == time)
    }

    @Test(arguments: [
        #"{"seq":1,"watchUptime":1,"q":[0,0,1],"rot":[0,0,0],"acc":[0,0,0],"grav":[0,0,-1]}"#,
        #"{"seq":1,"watchUptime":1,"q":[0,0,0,1],"rot":[0,0],"acc":[0,0,0],"grav":[0,0,-1]}"#,
        #"{"seq":1,"watchUptime":1,"q":[0,0,0,1],"rot":[0,0,0],"acc":[0,0,0,0],"grav":[0,0,-1]}"#,
        #"{"seq":1,"watchUptime":1,"q":[0,0,0,1],"rot":[0,0,0],"acc":[0,0,0]}"#,
    ])
    func malformedSamplesAreRejectedNotTrusted(_ json: String) {
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(MotionSample.self, from: Data(json.utf8)) }
    }

    @Test func nonFiniteNumbersAreRejected() throws {
        // JSON can't carry NaN directly; the decoder's string strategy can, so check it's refused either way.
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        let json = #"{"seq":1,"watchUptime":1,"q":[0,0,0,"nan"],"rot":[0,0,0],"acc":[0,0,0],"grav":[0,0,-1]}"#
        #expect(throws: DecodingError.self) { try decoder.decode(MotionSample.self, from: Data(json.utf8)) }
    }

    @Test func batchesAreCheckedAsAWhole() {
        func sample(_ seq: Int, _ t: Double) -> MotionSample {
            MotionSample(seq: seq, watchUptime: t, q: [0, 0, 0, 1], rot: [0, 0, 0], acc: [0, 0, 0], grav: [0, 0, -1])
        }
        #expect(MotionBatch(session: "s", sentAt: 1, samples: [sample(1, 1), sample(2, 1.02)]).problem == nil)
        #expect(MotionBatch(session: "s", sentAt: 1, samples: [sample(2, 1), sample(1, 1.02)]).problem == "samples out of order")
        #expect(MotionBatch(session: "s", sentAt: 1, samples: [sample(1, 1), sample(2, 1)]).problem == "samples out of order")
        #expect(MotionBatch(session: "s", sentAt: .nan, samples: []).problem == "bad send time")
        #expect(MotionBatch(session: String(repeating: "x", count: 65), sentAt: 1, samples: []).problem == "bad session")
        let flood = (0...MotionBatch.maxSamples).map { sample($0, Double($0)) }
        #expect(MotionBatch(session: "s", sentAt: 1, samples: flood).problem == "too many samples")
    }
}
