import Foundation

/// 在足够大的栈上同步执行递归代码。
///
/// 后台转换跑在协作线程上，栈只有 512 KB，几百层嵌套就会溢出；
/// `JSONValue` 的析构同样逐层递归，所以递归值的创建、使用与释放要一起放进 `body`。
enum DeepStack {
    private static let stackSize = 64 << 20
    private static let requiredSpace = 16 << 20

    static func run<T>(_ body: () throws -> T) rethrows -> T {
        if remainingSpace >= requiredSpace { return try body() }
        return try withoutActuallyEscaping(body) { body in
            let call = Call(body)
            let thread = Thread { call.execute() }
            thread.stackSize = stackSize
            thread.qualityOfService = Thread.current.qualityOfService
            thread.start()
            call.finished.wait()
            return try call.result!.get()
        }
    }

    private static var remainingSpace: Int {
        let thread = pthread_self()
        var marker = 0
        let here = withUnsafeMutablePointer(to: &marker) { Int(bitPattern: $0) }
        return pthread_get_stacksize_np(thread) - (Int(bitPattern: pthread_get_stackaddr_np(thread)) - here)
    }

    /// 发起方在 `finished` 上等到执行结束才读 `result`，两个线程不会同时访问。
    private final class Call<T>: @unchecked Sendable {
        let finished = DispatchSemaphore(value: 0)
        private(set) var result: Result<T, Error>?
        private var body: (() throws -> T)?

        init(_ body: @escaping () throws -> T) {
            self.body = body
        }

        func execute() {
            consumeBody()
            finished.signal()
        }

        /// 单独成函数：`body` 实际不可逃逸，必须在 `signal` 之前释放掉全部引用。
        private func consumeBody() {
            guard let body else { return }
            self.body = nil
            result = Result { try body() }
        }
    }
}
