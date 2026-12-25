import SwiftUI

enum PHPSerializerTool {
    static let tool = Tool(
        id: "phpserializer",
        name: "PHP 序列化",
        subtitle: "将 JSON 数据序列化为 PHP serialize 字符串",
        icon: "square.stack.3d.up",
        category: .converter,
        keywords: ["PHP", "Serialize", "序列化"]
    ) {
        PHPSerializerView()
    }
}

struct PHPSerializerView: View {
    @State private var objectsAsStdClass = false

    var body: some View {
        TextConversionView(
            inputTitle: "JSON 输入",
            inputPlaceholder: "粘贴 JSON，例如 {\"name\":\"张三\",\"age\":30,\"tags\":[\"a\",\"b\"]}",
            outputTitle: "PHP serialize 输出",
            outputPlaceholder: "序列化结果",
            copyTitle: "Copy Serialized"
        ) { input in
            try PHPSerializerLogic.serialize(
                input,
                options: PHPSerializerLogic.Options(objectsAsStdClass: objectsAsStdClass)
            )
        } options: {
            HStack(spacing: 16) {
                Toggle("JSON 对象序列化为 stdClass（O: 格式）", isOn: $objectsAsStdClass)
                    .toggleStyle(.checkbox)
            }
            .font(.callout)

            Text("数组输出 a:<个数>:{...}；字符串长度按 UTF-8 字节数计算。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
