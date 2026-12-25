import SwiftUI

/// 同一个可执行文件既是应用也是命令行工具，按启动时的名字区分。
@main
enum Launcher {
    @MainActor
    static func main() {
        let name = (CommandLine.arguments.first as NSString?)?.lastPathComponent
        if name == CommandLineTool.name { CommandLineTool.main() }
        DevToolsApp.main()
    }
}

struct DevToolsApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .defaultSize(width: 1180, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) { }
            LibraryCommands()
        }
    }
}

/// 当前窗口提供给菜单命令的动作。
struct LibraryActions {
    let search: () -> Void
    let toggleFavorite: () -> Void
}

extension FocusedValues {
    @Entry var libraryActions: LibraryActions?
}

private struct LibraryCommands: Commands {
    @FocusedValue(\.libraryActions) private var actions

    var body: some Commands {
        CommandMenu("工具") {
            Button("搜索工具") { actions?.search() }
                .keyboardShortcut("k")
            Button("收藏 / 取消收藏") { actions?.toggleFavorite() }
                .keyboardShortcut("d")
        }
    }
}
