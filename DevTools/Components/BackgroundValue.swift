import Foundation
import Observation

/// 由输入推导出的值：小输入当场算完，大输入去抖后在后台算，旧结果作废。
///
/// 界面因此不会在大文本上逐键卡顿，小文本也没有延迟与闪烁。
@MainActor
@Observable
final class BackgroundValue<Value: Sendable> {
    private(set) var value: Value
    /// 后台计算进行中；此时 `value` 仍是上一次的结果。
    private(set) var isUpdating = false

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let syncLimit: Int
    @ObservationIgnored private let debounce: Duration

    init(_ initial: Value, syncLimit: Int = 32_768, debounce: Duration = .milliseconds(150)) {
        value = initial
        self.syncLimit = syncLimit
        self.debounce = debounce
    }

    /// - Parameter size: 输入规模（UTF-8 字节数），决定当场算还是后台算。
    func update(size: Int, _ compute: @escaping @Sendable () -> Value) {
        task?.cancel()
        guard size > syncLimit else {
            task = nil
            isUpdating = false
            value = compute()
            return
        }
        isUpdating = true
        task = Task { [weak self, debounce] in
            try? await Task.sleep(for: debounce)
            guard !Task.isCancelled else { return }
            let result = await Task.detached(priority: .userInitiated, operation: compute).value
            guard !Task.isCancelled, let self else { return }
            self.value = result
            self.isUpdating = false
        }
    }
}
