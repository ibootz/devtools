# DevTools

DevTools 是一款面向开发者的 macOS 原生工具箱，内置 47 个常用工具，覆盖检查、格式化、编码、转换、生成五大类。界面使用 SwiftUI 编写，每个工具带独立逻辑层、SwiftUI 视图与 XCTest 单元测试。

## 构建与运行

本机 `xcode-select -p` 指向 CommandLineTools，需要用 Xcode 的开发者目录：

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  /Applications/Xcode.app/Contents/Developer/usr/bin/xcodebuild \
  -project DevTools.xcodeproj -scheme DevTools -configuration Debug \
  -derivedDataPath build/DerivedData build

open build/DerivedData/Build/Products/Debug/DevTools.app
```

运行全部测试：

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  /Applications/Xcode.app/Contents/Developer/usr/bin/xcodebuild \
  -project DevTools.xcodeproj -scheme DevTools -configuration Debug \
  -derivedDataPath build/DerivedData -destination 'platform=macOS' test
```

也可以直接用 Xcode 打开 `DevTools.xcodeproj` 后 ⌘R / ⌘U。

## 目录

| 路径 | 内容 |
|---|---|
| `DevTools.xcodeproj/` | 手写工程文件（objectVersion 77，文件夹自动同步，新增文件不用改工程） |
| `DevTools/App/` | 入口 `DevToolsApp.swift`、主窗口 `ContentView.swift` |
| `DevTools/Core/` | `Tool` 模型、`ToolRegistry` 注册表、`ToolView` 外壳 |
| `DevTools/Components/` | 共享组件：复制/粘贴按钮、文本编辑器、输出框、错误横幅等 |
| `DevTools/Services/` | `LicenseService` 预留接口（当前为免费实现） |
| `DevTools/Tools/` | 47 个工具，每个工具一个子目录（逻辑 + 视图 + `XxxTool.swift`） |
| `DevToolsTests/` | 每个工具一个 `XxxTests.swift`，另有 `SmokeTests.swift` 校验 47 个工具全部注册 |
| `build/` | 本机构建产物（可删，重建即恢复） |

## 工具一览

按侧边栏五个分类分组（共 47 个）：

| 分类 | 数量 | 工具 |
|---|---|---|
| 检查（`.inspector`） | 9 | Unix 时间戳、JWT、正则测试、HTML 预览、文本对比、Markdown 预览、字符串检查、Cron 解析、颜色工具 |
| 格式化（`.formatter`） | 9 | JSON、HTML、CSS、JS、ERB、LESS、SCSS、XML、SQL |
| 编码（`.encoder`） | 6 | Base64 编解码、Base64 转图片、URL 编解码、HTML 实体编解码、反斜杠转义、证书解码 |
| 转换（`.converter`） | 18 | YAML ↔ JSON、进制转换、JSON ↔ CSV、HTML → JSX、大小写转换、PHP ↔ JSON、PHP 序列化/反序列化、SVG → CSS、cURL → 代码、JSON → 代码（QuickType）、Hex ↔ ASCII、查询串解析、行排序去重 |
| 生成（`.generator`） | 5 | UUID、哈希、Lorem Ipsum、二维码、随机字符串 |

## 新增一个工具

1. 在 `DevTools/Tools/<工具名>/` 下建逻辑、视图和 `XxxTool.swift`，写一个 `static let tool = Tool(...)`。
2. 在 `DevTools/Core/ToolRegistry.swift` 的 `tools` 数组里加一行 `XxxTool.tool`。
3. 在 `DevToolsTests/` 下加对应的 `XxxTests.swift`。

工程用文件夹同步，新文件会随文件夹自动进 target，不用改 `project.pbxproj`。
