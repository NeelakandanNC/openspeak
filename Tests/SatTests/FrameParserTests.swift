import Foundation
import Testing
@testable import Sat

@Suite("FrameParser")
struct FrameParserTests {

    @Test func singleFrame() {
        let parser = FrameParser()
        let payload = #"{"jsonrpc":"2.0","id":1,"result":{"ok":true}}"#.data(using: .utf8)!
        let header = "Content-Length: \(payload.count)\r\n\r\n".data(using: .ascii)!
        parser.feed(header)
        parser.feed(payload)
        #expect(parser.next() == payload)
        #expect(parser.next() == nil)
    }

    @Test func frameSplitAcrossChunks() {
        let parser = FrameParser()
        let payload = #"{"a":1}"#.data(using: .utf8)!
        let header = "Content-Length: \(payload.count)\r\n\r\n".data(using: .ascii)!

        parser.feed(header.subdata(in: 0..<5))
        #expect(parser.next() == nil)
        parser.feed(header.subdata(in: 5..<header.count))
        #expect(parser.next() == nil)
        parser.feed(payload.subdata(in: 0..<3))
        #expect(parser.next() == nil)
        parser.feed(payload.subdata(in: 3..<payload.count))
        #expect(parser.next() == payload)
    }

    @Test func multipleFramesInOneChunk() {
        let parser = FrameParser()
        let p1 = #"{"id":1}"#.data(using: .utf8)!
        let p2 = #"{"id":2}"#.data(using: .utf8)!
        var combined = Data()
        combined.append("Content-Length: \(p1.count)\r\n\r\n".data(using: .ascii)!)
        combined.append(p1)
        combined.append("Content-Length: \(p2.count)\r\n\r\n".data(using: .ascii)!)
        combined.append(p2)
        parser.feed(combined)
        #expect(parser.next() == p1)
        #expect(parser.next() == p2)
        #expect(parser.next() == nil)
    }
}
