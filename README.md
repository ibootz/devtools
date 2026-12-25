# DevTools

DevTools 是一款面向开发者的 macOS 原生工具箱，内置 47 个常用工具，覆盖检查、格式化、编码、转换、生成五大类。界面使用 SwiftUI 编写，需要 macOS 14 或更高版本。输入即出结果，全部在本机计算。

## 构建与运行

下面的命令直接使用 Xcode 的开发者目录，`xcode-select -p` 指向 CommandLineTools 时也能构建：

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

在命令末尾加 `-parallel-testing-enabled YES` 可以并行跑，更快。测试期间会短暂弹出 DevTools 窗口，属正常现象。

也可以直接用 Xcode 打开 `DevTools.xcodeproj` 后 ⌘R / ⌘U。

## 安装

需要 macOS 14 或更高版本、Xcode 和 Node.js 18 或更高版本。

```sh
git clone https://github.com/ibootz/devtools.git
cd devtools
npm run setup
```

它会逐项询问要装什么，没有第三方依赖，不用先运行 `npm install`：

| 内容 | 安装位置 |
|---|---|
| 应用和命令行 `devtools`（两者是同一个程序，一起安装） | `/Applications/DevTools.app`、`~/.local/bin/devtools` |
| 给 Claude Code 用的 skill，装了之后它会主动使用 `devtools` | 所有项目：`~/.claude/skills/devtools/`；单个项目：`<项目>/.claude/skills/devtools/` |

更新时先退出 DevTools，拉取新代码后再运行一次。不想逐项回答时用选项指定，例如 `npm run setup -- --cli --skill`，全部选项见 `npm run setup -- --help`。

## 使用

| 快捷键 | 作用 |
|---|---|
| ⌘K | 搜索工具；多个词用空格隔开，须全部命中 |
| ⌘D | 收藏或取消收藏当前工具，收藏的工具排在侧边栏最前 |
| ⇧⌘V | 把剪贴板内容粘贴进主输入框 |
| ⇧⌘C | 复制主要结果 |
| ⌘R | 重新生成（UUID、Lorem Ipsum、随机字符串）；在 Unix 时间戳里填入当前时间 |

上次打开的工具、收藏和折叠的分组会跨启动保留；输入内容不写入磁盘，只在最近用过的 6 个工具之间切换时保留。

## 命令行

`devtools` 与界面共用同一份逻辑，供脚本和 AI agent 调用。内容来自文件、标准输入或 `--text`，结果写到标准输出：

```sh
devtools sql query.sql
pbpaste | devtools json2code --lang swift --name User
devtools cron --text '*/5 9-18 * * 1-5'
```

`devtools --help` 列出全部命令与选项。命令定义在 `DevTools/App/CommandLineTool.swift`，只收录系统没有现成命令的转换。

## 目录

| 路径 | 内容 |
|---|---|
| `DevTools.xcodeproj/` | 手写工程文件（objectVersion 77，文件夹自动同步，新增文件不用改工程） |
| `DevTools/App/` | 入口 `DevToolsApp.swift`、命令行 `CommandLineTool.swift`、主窗口 `ContentView.swift`、侧边栏 `Sidebar.swift` |
| `DevTools/Core/` | `Tool` 模型、`ToolRegistry` 注册表与搜索、`ToolLibrary` 收藏与选中状态、`ToolView` 外壳，以及多个工具共用的 `JSONDocument`（JSON 解析与输出）、`Base64Decoding` |
| `DevTools/Components/` | 共用界面：`Theme` 尺寸与颜色、`CodeTextView` 代码编辑区、`Panels` 与 `Controls` 面板和选项、`TextConversionView` 单输入单输出工具的整页视图 |
| `DevTools/Services/` | `LicenseService` 预留接口（当前为免费实现） |
| `DevTools/Tools/` | 47 个工具，每个工具一个子目录（逻辑 + 视图 + `XxxTool.swift`） |
| `DevToolsTests/` | 每个工具一个 `XxxTests.swift` 测逻辑；`ToolRenderingTests.swift` 把每个工具渲染到窗口里，键入内容并核对界面上的结果；`SmokeTests.swift` 校验 47 个工具全部注册 |
| `scripts/` | 安装向导 `setup.js` 与它的用例，用 `npm run test:setup` 运行 |
| `skills/devtools/` | 给 AI agent 的使用说明，由安装向导复制出去 |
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

1. 在 `DevTools/Tools/<工具名>/` 下建 `XxxLogic.swift`（纯函数，不引用 SwiftUI）和 `XxxTool.swift`（视图与 `static let tool = Tool(...)`）。只有一个输入框和一个结果框的工具直接用 `TextConversionView`。
2. 在 `DevTools/Core/ToolRegistry.swift` 的 `tools` 数组里加一行 `XxxTool.tool`。
3. 在 `DevToolsTests/` 下加对应的 `XxxTests.swift`，把工具 id 加进 `SmokeTests.swift`，再到 `ToolRenderingTests.swift` 的 `samples` 里加一行示例输入与预期结果。

工程用文件夹同步，新文件会随文件夹自动进 target，不用改 `project.pbxproj`。

## 检查界面外观

设置 `TEST_RUNNER_DT_SHOTS` 后运行界面测试，会把每个工具的浅色与深色截图写进该目录：

```sh
TEST_RUNNER_DT_SHOTS="$PWD/build/shots" \
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  /Applications/Xcode.app/Contents/Developer/usr/bin/xcodebuild \
  -project DevTools.xcodeproj -scheme DevTools -configuration Debug \
  -derivedDataPath build/DerivedData -destination 'platform=macOS' test
```

## 许可证

[MIT](LICENSE)
