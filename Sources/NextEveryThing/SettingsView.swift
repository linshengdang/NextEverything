import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 5) {
                Text("索引位置")
                    .font(.title2.bold())
                Text("勾选需要搜索的位置。多个互不包含的目录会作为独立查询分区，最多 3 路并行；选择父目录后，已包含的子目录会自动合并。")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            List(model.indexLocations) { location in
                Toggle(isOn: Binding(
                    get: { model.isLocationSelected(location.path) },
                    set: { model.setLocation(location.path, selected: $0) }
                )) {
                    HStack(spacing: 10) {
                        Image(systemName: location.systemImage)
                            .frame(width: 22)
                            .foregroundStyle(.tint)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(location.name)
                                    .fontWeight(.medium)
                                if let coveringRoot = model.coveringRoot(for: location.path) {
                                    Text("已包含在 \(displayName(for: coveringRoot))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Text(location.path)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                }
                .toggleStyle(.checkbox)
                .disabled(model.coveringRoot(for: location.path) != nil)
            }

            HStack {
                Text("已选择 \(model.roots.count) 个独立索引范围")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("重新索引全部位置") {
                    model.reindexAll()
                }
                .disabled(model.roots.isEmpty)
            }

            Text("提示：Workspace 很大时，可取消勾选它的父目录，再单独勾选“工作区”和其他需要的同级目录，以获得分区并行查询。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("登录时自动启动", isOn: Binding(
                        get: { model.launchAtLoginEnabled },
                        set: { model.setLaunchAtLogin($0) }
                    ))
                    .toggleStyle(.checkbox)

                    HStack(alignment: .firstTextBaseline) {
                        Text(model.launchAtLoginStatusText)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if model.launchAtLoginRequiresApproval {
                            Button("打开登录项设置") {
                                model.openLoginItemSettings()
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } label: {
                Label("自动运行", systemImage: "power")
            }

            GroupBox {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "hand.raised.fill")
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("隐私与访问权限")
                            .fontWeight(.semibold)
                        Text("NextEveryThing 不读取文件内容，也不联网。受 macOS 保护的位置可能需要在“系统设置 → 隐私与安全性 → 完全磁盘访问权限”中授权，然后重新启动并重建索引。")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(24)
        .frame(minWidth: 660, minHeight: 520)
    }

    private func displayName(for path: String) -> String {
        if path == "/" { return "整台 Mac" }
        let name = URL(fileURLWithPath: path).lastPathComponent
        return name.isEmpty ? path : name
    }
}
