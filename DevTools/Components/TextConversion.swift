import Foundation

/// 一次文本转换的结果：空白输入既无输出也无错误；失败时输出为空、只留错误文案。
struct TextConversion: Equatable {
    let output: String
    let error: String?

    init(input: String, convert: (String) throws -> String) {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            output = ""
            error = nil
            return
        }
        do {
            output = try convert(input)
            error = nil
        } catch {
            output = ""
            self.error = error.localizedDescription
        }
    }
}
