import XCTest
@testable import DevTools

final class DeepStackTests: XCTestCase {

    private struct SampleError: Error, Equatable {}

    func testReturnsValueAndRethrows() throws {
        XCTAssertEqual(DeepStack.run { 42 }, 42)
        XCTAssertThrowsError(try DeepStack.run { throw SampleError() }) { error in
            XCTAssertEqual(error as? SampleError, SampleError())
        }
    }

    func testSwitchesThreadOnlyWhenStackIsSmall() {
        let caller = Thread.current
        DeepStack.run {
            let outer = Thread.current
            XCTAssertFalse(outer === caller)
            DeepStack.run { XCTAssertTrue(Thread.current === outer) }
        }
    }

    /// 后台转换跑在协作线程上，这里照样从协作线程发起。
    func testToolsHandleMaximumDepthOnCooperativeThread() async throws {
        let depth = JSONDocument.maxDepth
        let results = try await Task.detached { () -> [String] in
            let arrays = String(repeating: "[", count: depth) + String(repeating: "]", count: depth)
            let objects = String(repeating: "{\"a\":", count: depth) + "1" + String(repeating: "}", count: depth)
            let nestedCell = String(repeating: "[", count: depth - 2) + String(repeating: "]", count: depth - 2)
            return [
                try JSONFormatterLogic.minify(arrays) == arrays ? "ok" : "minify",
                try JSONFormatterLogic.validate(objects).valueType,
                try JSON2CSVLogic.convert("[{\"x\":\(nestedCell)}]") == "x\n\(nestedCell)" ? "ok" : "csv",
                try JSONToYAMLLogic.convert(arrays) == String(repeating: "- ", count: depth - 1) + "[]" ? "ok" : "yaml",
                try YAMLToJSONLogic.convert(arrays).filter { !$0.isWhitespace } == arrays ? "ok" : "flow",
                try YAMLToJSONLogic.convert(String(repeating: "- ", count: depth) + "x").filter { $0 == "[" }.count == depth
                    ? "ok" : "block",
            ]
        }.value
        XCTAssertEqual(results, ["ok", "Object", "ok", "ok", "ok", "ok"])
    }
}
