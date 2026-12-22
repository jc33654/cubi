import Testing
@testable import CubiKit

// The numbers and names docs/plugins/reference.md promises a service (stable from 0.4), written out:
// the other tests compare with the constants themselves, so a changed constant would pass them. A
// change here is a change to the promise (reference.md's 相容承諾: limits are never lowered).

private typealias P = ServiceProtocol

@Test func theProtocolsNumbersAreTheOnesReferenceMdPromises() {
    #expect(P.version == 1)
    #expect(P.features == ["face", "sticky", "companion"])
    #expect(P.lineLimit == 16_384)
    #expect(P.linesPerSecond == 10)
    #expect(P.logsPerMinute == 20)
    #expect(P.noticeInterval == .seconds(5))
    #expect(P.titleLimit == 40 && P.bodyLimit == 120 && P.logLimit == 200 && P.messageLimit == 60)
    #expect(P.presentSeconds == 1...10 && P.defaultPresentSeconds == 2 && P.faceMinSeconds == 4)
    #expect(P.callTimeout == .seconds(10))
    #expect(ServiceProcess.pendingLimit == 65_536)
}

@Test func theProtocolsNamesAreTheOnesReferenceMdPromises() {
    #expect(P.sounds == ["knock", "zap", "thud"])
    #expect(P.effects == ["knock", "zap", "shake", "face"])
    #expect(P.presentFailures == ["busy", "unavailable"])
}

@Test func restartingAndEndingTakeTheTimesReferenceMdPromises() {
    #expect(ServiceRestartPolicy.delays == [1, 2, 4, 8].map { .seconds($0) })
    #expect(ServiceRestartPolicy.maxFailures == 5)
    #expect(ServiceRestartPolicy.failureWindow == .seconds(600))
    #expect(ServiceRestartPolicy.quickExit == .seconds(10))
    #expect(ServiceTail.limit == 8192)
    #expect(ServiceProcess.stopGrace == 2 && ServiceProcess.quitWait == 1)
}
