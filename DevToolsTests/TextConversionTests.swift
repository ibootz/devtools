import XCTest
@testable import DevTools

final class TextConversionTests: XCTestCase {

    private struct SampleError: LocalizedError {
        var errorDescription: String? { "第 3 行有误" }
    }

    func testBlankInputSkipsConvert() {
        for input in ["", "   ", " \n\t\r\n "] {
            var calls = 0
            let result = TextConversion(input: input) { _ in
                calls += 1
                throw SampleError()
            }
            XCTAssertEqual(result.output, "")
            XCTAssertNil(result.error)
            XCTAssertEqual(calls, 0)
        }
    }

    func testSuccessGivesOutputWithoutError() {
        let result = TextConversion(input: "abc") { $0.uppercased() }
        XCTAssertEqual(result.output, "ABC")
        XCTAssertNil(result.error)
    }

    func testFailureClearsOutputAndKeepsLocalizedDescription() {
        let result = TextConversion(input: "abc") { _ in throw SampleError() }
        XCTAssertEqual(result.output, "")
        XCTAssertEqual(result.error, "第 3 行有误")
    }

    func testConvertReceivesUntrimmedInputExactlyOnce() {
        var received: [String] = []
        _ = TextConversion(input: "  a\n") { received.append($0); return $0 }
        XCTAssertEqual(received, ["  a\n"])
    }
}
