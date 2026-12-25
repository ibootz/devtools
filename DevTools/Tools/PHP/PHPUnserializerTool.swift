import SwiftUI

enum PHPUnserializerTool {
    static let tool = Tool(
        id: "phpunserializer",
        name: "PHP 反序列化",
        subtitle: "将 PHP serialize 字符串还原为 JSON 结构",
        icon: "tray.and.arrow.down",
        category: .converter,
        keywords: ["PHP", "Unserialize", "反序列化"]
    ) {
        PHPUnserializerView()
    }
}

struct PHPUnserializerView: View {
    @State private var options = PHPUnserializerLogic.Options(prettyPrinted: true, includeClassName: false)

    var body: some View {
        TextConversionView(
            inputTitle: "serialize 字符串",
            inputPlaceholder: "a:2:{s:4:\"name\";s:6:\"张三\";s:3:\"age\";i:30;}",
            outputTitle: "JSON",
            settings: options
        ) { input, options in
            try PHPUnserializerLogic.convert(input, options: options)
        } options: {
            Toggle("美化输出", isOn: $options.prettyPrinted)
            Toggle("在对象中保留类名（__class）", isOn: $options.includeClassName)
        }
    }
}
