import SwiftUI

enum HashingTool {
    static let tool = Tool(
        id: "hashing",
        name: "哈希生成器",
        subtitle: "计算字符串的 MD5、SHA1、SHA2 系列哈希",
        icon: "number.square",
        category: .generator,
        keywords: ["Hash", "MD5", "SHA", "哈希"]
    ) {
        HashingView()
    }
}

struct HashingView: View {
    private struct Request: Equatable {
        var input = ""
        var uppercase = false
    }

    @State private var request = Request()
    @State private var results = BackgroundValue<[HashResult]>([])

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.regular) {
            OptionBar { Toggle("大写输出", isOn: $request.uppercase) }
            CodeInput("文本", text: $request.input, placeholder: "输入要计算哈希的文本", minHeight: 160)
            ResultPanel(
                title: "哈希值",
                items: results.value.map { ResultItem($0.algorithm.title, $0.value) },
                labelWidth: 80,
                emptyText: "输入文本后实时显示 MD5、SHA-1、SHA-256、SHA-384、SHA-512",
                emptyImage: "number.square"
            )
            .fixedSize(horizontal: false, vertical: true)
        }
        .onChange(of: request) {
            results.update(size: request.input.utf8.count) { [request] in
                request.input.isEmpty ? [] : HashingLogic.allHashes(of: request.input, uppercase: request.uppercase)
            }
        }
    }
}
