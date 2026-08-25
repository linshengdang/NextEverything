import Foundation

public struct IndexLocation: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let path: String
    public let systemImage: String

    public init(name: String, path: String, systemImage: String) {
        let normalized = PathUtilities.normalizeRoot(path)
        id = normalized
        self.name = name
        self.path = normalized
        self.systemImage = systemImage
    }
}

public enum IndexLocationCatalog {
    public static func locations(
        homePath: String = FileManager.default.homeDirectoryForCurrentUser.path,
        mountedVolumePaths: [String]? = nil,
        existingRoots: [String] = []
    ) -> [IndexLocation] {
        let fileManager = FileManager.default
        let home = PathUtilities.normalizeRoot(homePath)
        var locations: [IndexLocation] = [
            IndexLocation(name: "整台 Mac", path: "/", systemImage: "desktopcomputer"),
            IndexLocation(name: "个人目录", path: home, systemImage: "house.fill")
        ]

        let standardLocations: [(String, String, String)] = [
            ("桌面", "Desktop", "menubar.dock.rectangle"),
            ("文稿", "Documents", "doc.fill"),
            ("下载", "Downloads", "arrow.down.circle.fill"),
            ("工作区", "workspace", "hammer.fill"),
            ("图片", "Pictures", "photo.fill"),
            ("音乐", "Music", "music.note"),
            ("影片", "Movies", "film.fill")
        ]
        for (name, component, image) in standardLocations {
            let path = URL(fileURLWithPath: home, isDirectory: true)
                .appendingPathComponent(component, isDirectory: true)
                .path
            var isDirectory: ObjCBool = false
            if fileManager.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue {
                locations.append(IndexLocation(name: name, path: path, systemImage: image))
            }
        }

        let volumes: [String]
        if let mountedVolumePaths {
            volumes = mountedVolumePaths
        } else {
            volumes = (try? fileManager.contentsOfDirectory(atPath: "/Volumes"))?.map {
                URL(fileURLWithPath: "/Volumes", isDirectory: true)
                    .appendingPathComponent($0, isDirectory: true)
                    .path
            } ?? []
        }
        for path in volumes.sorted() {
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: path, isDirectory: &isDirectory),
                  isDirectory.boolValue else { continue }
            let name = URL(fileURLWithPath: path).lastPathComponent
            locations.append(IndexLocation(
                name: name.isEmpty ? "外置磁盘" : name,
                path: path,
                systemImage: "externaldrive.fill"
            ))
        }

        let knownPaths = Set(locations.map(\.path))
        for root in RootSet.minimal(existingRoots) where !knownPaths.contains(root) {
            let name = URL(fileURLWithPath: root).lastPathComponent
            locations.append(IndexLocation(
                name: name.isEmpty ? root : name,
                path: root,
                systemImage: "folder.fill"
            ))
        }

        var seen = Set<String>()
        return locations.filter { seen.insert($0.path).inserted }
    }
}
