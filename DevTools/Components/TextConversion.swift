import Foundation

/// 一次文本转换的结果：空白输入既无输出也无错误；失败时输出为空、只留错误文案。
struct TextConversion: Equatable, Sendable {
    let output: String
    let error: String?

    static let empty = TextConversion(output: "", error: nil)

    private init(output: String, error: String?) {
        self.output = output
        self.error = error
    }

    /// - Parameter skipsBlank: 为 false 时仅空串视为无输入，空格与换行照常转换（编码类工具需要）。
    init(input: String, skipsBlank: Bool = true, convert: (String) throws -> String) {
        let isBlank = skipsBlank ? input.allSatisfy(\.isWhitespace) : input.isEmpty
        guard !isBlank else {
            self = .empty
            return
        }
        do {
            self.init(output: try convert(input), error: nil)
        } catch {
            self.init(output: "", error: error.localizedDescription)
        }
    }
}
