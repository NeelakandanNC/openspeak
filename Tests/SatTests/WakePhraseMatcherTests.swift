import Testing
@testable import Sat

@Suite("WakePhraseMatcher")
struct WakePhraseMatcherTests {

    @Test func exactMatch() {
        let m = WakePhraseMatcher()
        #expect(m.match("hey sat") == "hey sat")
        #expect(m.match("Hey, sat") == "hey sat")
    }

    @Test func commonMisrecognitions() {
        let m = WakePhraseMatcher()
        #expect(m.match("hey sad") != nil)
        #expect(m.match("hey said") != nil)
        #expect(m.match("okay sat") != nil)
        #expect(m.match("hi sat") != nil)
    }

    @Test func embeddedInLongerUtterance() {
        let m = WakePhraseMatcher()
        #expect(m.match("um ok so hey sat") != nil)
    }

    @Test func doesNotFireOnUnrelated() {
        let m = WakePhraseMatcher()
        #expect(m.match("today is wednesday") == nil)
        #expect(m.match("listen to the song") == nil)
    }
}
