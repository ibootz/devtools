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
    @State private var decode = true
    @State private var plusAsSpace = true

    private var state: (parsed: QueryStringParserLogic.ParsedURL?, json: String, error: String?) {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return (nil, "", nil)
        }
        do {
            let parsed = try QueryStringParserLogic.parse(
                input,
                options: QueryStringParserLogic.Options(decode: decode, plusAsSpace: plusAsSpace)
            )
            let json = QueryStringParserLogic.json(parsed, prettyPrinted: true)
            return (parsed, json, nil)
        } catch {
            return (nil, "", error.localizedDescription)
        }
    }

    var body: some View {
        let current = state
        VStack(alignment: .leading, spacing: 12) {
            ToolSectionTitle("URL 输入")
            MonospaceTextEditor(
                placeholder: "粘贴 URL，例如 https://user:pass@example.com:8080/path?name=张三&tag=a&tag=b#section",
                text: $input,
                minHeight: 100
            )

            HStack(spacing: 8) {
                PasteButton(text: $input)
                Button("Clear") { input = "" }
                Spacer()
                CopyButton(text: current.json, title: "Copy JSON")
            }

            HStack(spacing: 16) {
                Toggle("解码百分号编码", isOn: $decode)
                    .toggleStyle(.checkbox)

                Toggle("解码时 + 视为空格", isOn: $plusAsSpace)
                    .toggleStyle(.checkbox)
                    .disabled(!decode)
            }
            .font(.callout)

            if let error = current.error {
                ErrorBanner(message: error)
            }

            if let parsed = current.parsed {
                ToolSectionTitle("解析结果")
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                    row("协议 (scheme)", parsed.scheme ?? "—")
                    row("用户名 (username)", parsed.username ?? "—")
                    row("密码 (password)", parsed.password ?? "—")
                    row("主机 (host)", parsed.host ?? "—")
                    row("端口 (port)", parsed.port.map { String($0) } ?? "—")
                    row("路径 (path)", parsed.path.isEmpty ? "—" : parsed.path)
                    row("片段 (fragment)", parsed.fragment ?? "—")
                    row("查询参数数量", "\(parsed.queryItems.count)")
                }
                .textSelection(.enabled)

                if !parsed.queryItems.isEmpty {
                    ToolSectionTitle("查询参数")
                    Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                        ForEach(Array(parsed.queryItems.enumerated()), id: \.offset) { _, item in
                            GridRow(alignment: .firstTextBaseline) {
                                Text(item.name.isEmpty ? "(空)" : item.name)
                                    .font(.system(.body, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .gridColumnAlignment(.trailing)
                                Text(item.value.isEmpty ? "(空)" : item.value)
                                    .font(.system(.body, design: .monospaced))
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }

                ToolSectionTitle("结构化输出 (JSON)")
                OutputBox(text: current.json, minHeight: 160, placeholder: "解析结果")
            }
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow(alignment: .firstTextBaseline) {
            Text(label)
                .foregroundStyle(.secondary)
                .gridColumnAlignment(.trailing)
            Text(value)
                .font(.system(.body, design: .monospaced))
        }
    }
}
