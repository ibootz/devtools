import SwiftUI

enum QueryStringParserTool {
    static let tool = Tool(
        id: "querystringparser",
        name: "URL 解析器",
        subtitle: "解析 URL 协议、主机、端口、路径与查询参数",
        icon: "globe",
        category: .converter,
        keywords: ["URL", "Parser", "Query String", "查询参数"]
    ) {
        QueryStringParserView()
    }
}

struct QueryStringParserView: View {
    @State private var input = ""
    @State private var options = QueryStringParserLogic.Options(decode: true, plusAsSpace: true)

    private func evaluate() -> (parsed: QueryStringParserLogic.ParsedURL?, error: String?) {
        guard !input.allSatisfy(\.isWhitespace) else { return (nil, nil) }
        do {
            return (try QueryStringParserLogic.parse(input, options: options), nil)
        } catch {
            return (nil, error.localizedDescription)
        }
    }

    var body: some View {
        let result = evaluate()
        VStack(alignment: .leading, spacing: Theme.Spacing.regular) {
            CodeInput(
                "URL",
                text: $input,
                placeholder: "https://user:pass@example.com:8080/path?name=张三&tag=a&tag=b#section",
                minHeight: 80
            )
            .frame(height: 130)
            OptionBar {
                Toggle("解码百分号编码", isOn: $options.decode)
                Toggle("解码时 + 视为空格", isOn: $options.plusAsSpace)
                    .disabled(!options.decode)
            }
            ToolSplit {
                VStack(spacing: Theme.Spacing.regular) {
                    ResultPanel(
                        title: "URL 组成",
                        items: result.parsed.map(Self.components) ?? [],
                        labelWidth: 80,
                        emptyText: "粘贴 URL 或查询字符串，拆出各组成部分与参数",
                        emptyImage: "link",
                        error: result.error
                    )
                    if let items = result.parsed?.queryItems, !items.isEmpty {
                        ResultPanel(
                            title: "查询参数（\(items.count)）",
                            items: items.map { ResultItem($0.name.isEmpty ? "(空)" : $0.name, $0.value) }
                        )
                    }
                }
                CodeOutput(
                    "JSON",
                    text: result.parsed.map { QueryStringParserLogic.json($0, prettyPrinted: true) } ?? "",
                    placeholder: "结构化结果"
                )
            }
        }
    }

    private static func components(of url: QueryStringParserLogic.ParsedURL) -> [ResultItem] {
        [
            ResultItem("协议", url.scheme ?? ""),
            ResultItem("用户名", url.username ?? ""),
            ResultItem("密码", url.password ?? ""),
            ResultItem("主机", url.host ?? ""),
            ResultItem("端口", url.port.map { String($0) } ?? ""),
            ResultItem("路径", url.path),
            ResultItem("片段", url.fragment ?? ""),
        ]
    }
}
