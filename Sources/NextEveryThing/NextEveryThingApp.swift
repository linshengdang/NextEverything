import SwiftUI

@main
struct NextEveryThingApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
        }
        .defaultSize(width: 980, height: 640)
        .commands {
            CommandGroup(after: .newItem) {
                Button("打开所选项目") {
                    model.openSelected()
                }
                .keyboardShortcut(.return, modifiers: [])
                .disabled(model.selectedID == nil)

                Button("在 Finder 中显示") {
                    model.revealSelected()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(model.selectedID == nil)

                Button("复制完整路径") {
                    model.copySelectedPath()
                }
                .keyboardShortcut("c", modifiers: [.command, .option])
                .disabled(model.selectedID == nil)
            }

            CommandMenu("索引") {
                Button("索引位置设置…") {
                    model.showSettings()
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])

                Button("重新索引全部目录") {
                    model.reindexAll()
                }
                .keyboardShortcut("r", modifiers: [.command])
            }
        }

        Settings {
            SettingsView()
                .environmentObject(model)
        }
        .defaultSize(width: 680, height: 500)
    }
}
