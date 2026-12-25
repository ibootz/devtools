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
    @State private var options = PHPSerializerLogic.Options(objectsAsStdClass: false)

    var body: some View {
        TextConversionView(
            inputTitle: "JSON",
            inputPlaceholder: "{\"name\":\"张三\",\"age\":30,\"tags\":[\"a\",\"b\"]}",
            outputTitle: "serialize 字符串",
            settings: options
        ) { input, options in
            try PHPSerializerLogic.serialize(input, options: options)
        } options: {
            Toggle("JSON 对象序列化为 stdClass（O: 格式）", isOn: $options.objectsAsStdClass)
            HintText("字符串长度按 UTF-8 字节数计算")
        }
    }
}
