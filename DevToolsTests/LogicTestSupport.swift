import XCTest

/// 大输入必须在这个时限内转换完。线性实现在调试配置下不到 0.6 秒，平方级实现要几十秒。
private let largeInputLimit: TimeInterval = 5

extension XCTestCase {
    func assertScales(file: StaticString = #filePath, line: UInt = #line, _ work: () throws -> Void) rethrows {
        let start = Date()
        try work()
        XCTAssertLessThan(Date().timeIntervalSince(start), largeInputLimit, file: file, line: line)
    }

    /// 在 512KB 栈的线程上执行，与界面后台转换所用的协作线程一致。
    func onSmallStack<T>(_ work: @escaping () throws -> T) throws -> T {
        var result: Result<T, Error>?
        let done = expectation(description: "小栈线程")
        let thread = Thread {
            result = Result { try work() }
            done.fulfill()
        }
        thread.stackSize = 512 * 1024
        thread.start()
        wait(for: [done], timeout: 30)
        return try XCTUnwrap(result).get()
    }
}
