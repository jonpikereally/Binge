//
//  TimeFormatTests.swift
//  BingeTests
//

import Testing
@testable import Binge

struct TimeFormatTests {

    @Test(arguments: [
        (0, "0:00"),
        (999, "0:00"),
        (1_000, "0:01"),
        (65_000, "1:05"),
        (599_000, "9:59"),
        (3_599_000, "59:59"),
        (3_600_000, "1:00:00"),
        (3_723_000, "1:02:03"),
        (-5_000, "0:00"),
    ])
    func clock(ms: Int, expected: String) {
        #expect(TimeFormat.clock(ms: ms) == expected)
    }
}
