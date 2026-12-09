import Foundation
import Testing
@testable import RiyalEngine

// Every fixture is made up. Never paste a real bank message into a test.

@Test func rawSmsRoundTripsThroughJson() throws {
    let msg = RawSms(
        id: 1,
        sender: "TestBank",
        body: "Purchase of OMR 1.250 at Sample Cafe. Bal OMR 99.000",
        atMillis: 1_765_000_000_000
    )
    let data = try JSONEncoder().encode(msg)
    let back = try JSONDecoder().decode(RawSms.self, from: data)
    #expect(back == msg)
}

@Test func rawSmsKeepsArabicTextAndDigits() throws {
    let msg = RawSms(id: 2, sender: "بنك", body: "تم خصم ١٫٥٠٠ ر.ع", atMillis: 0)
    let back = try JSONDecoder().decode(RawSms.self, from: JSONEncoder().encode(msg))
    #expect(back.body == "تم خصم ١٫٥٠٠ ر.ع")
    #expect(back.sender == "بنك")
}
