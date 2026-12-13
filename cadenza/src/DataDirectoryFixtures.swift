import Foundation

enum DataDirectoryFixtures {
    static func run(_ c: (String, Bool) -> Void) {
        func requested(_ arguments: [String]) -> Result<URL?, DataDirectory.Failure> { DataDirectory.requested(arguments: ["Cadenza"] + arguments) }
        func folder(_ arguments: [String]) -> String? { (try? requested(arguments).get())?.path }

        c("数据目录：没有 --data-dir 时用标准目录", requested(["--inspect-page=1"]) == .success(nil) && requested(["--data-directory=/x"]) == .success(nil))
        c("数据目录：不带参数时 supportDir 不变，仍是 ~/Library/Application Support/Cadenza",
          AppPaths.supportDir(customFolder: nil).path == NSHomeDirectory() + "/Library/Application Support/Cadenza")
        c("数据目录：绝对路径原样使用，并去掉 . 和 ..", folder(["--data-dir=/tmp/cadenza dev"]) == "/tmp/cadenza dev" && folder(["--data-dir=/tmp/a/./b/../dev"]) == "/tmp/a/dev")
        c("数据目录：给了多次时以最后一个为准", folder(["--data-dir=/a", "--data-dir=/b"]) == "/b")
        c("数据目录：没有路径时报错", requested(["--data-dir="]) == .failure(.missingPath) && requested(["--data-dir"]) == .failure(.missingPath))
        c("数据目录：相对路径和 ~ 开头的路径报错", requested(["--data-dir=dev"]) == .failure(.notAbsolute("dev")) && requested(["--data-dir=~/dev"]) == .failure(.notAbsolute("~/dev")))

        let fm = FileManager.default
        func mode(_ url: URL) -> Int? { (try? fm.attributesOfItem(atPath: url.path))?[.posixPermissions] as? Int }
        let root = fm.temporaryDirectory.appendingPathComponent("data-dir-\(UUID().uuidString)", isDirectory: true)
        let nested = root.appendingPathComponent("a/b", isDirectory: true)
        c("创建目录：不存在时连同上级目录以 0700 创建", DataDirectory.prepare(nested) == nil && mode(nested) == 0o700 && mode(root) == 0o700)
        c("创建目录：已有的目录直接使用", DataDirectory.prepare(nested) == nil)
        let file = root.appendingPathComponent("file")
        fm.createFile(atPath: file.path, contents: Data())
        c("创建目录：路径是文件时报错", DataDirectory.prepare(file) == .notAFolder(file.path))
        let locked = root.appendingPathComponent("locked", isDirectory: true)
        try? fm.createDirectory(at: locked, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o500])
        defer { try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked.path); try? fm.removeItem(at: root) }
        c("创建目录：目录不可写时报错", DataDirectory.prepare(locked) == .notWritable(locked.path))
        let blocked = locked.appendingPathComponent("dev", isDirectory: true)
        if case .notCreated(let path, _) = DataDirectory.prepare(blocked) { c("创建目录：创建失败时报错", path == blocked.path) } else { c("创建目录：创建失败时报错", false) }

        let key = "dataDirFixture-\(UUID().uuidString)"
        let preferences = DataDirectory.preferences(in: nested)
        preferences.set("value", forKey: key)
        preferences.synchronize()
        c("偏好设置：存进数据目录里的 preferences.plist",
          fm.fileExists(atPath: nested.appendingPathComponent("preferences.plist").path) && DataDirectory.preferences(in: nested).string(forKey: key) == "value")
        c("偏好设置：不写进标准偏好域", UserDefaults.standard.object(forKey: key) == nil)
        c("偏好设置：没有数据目录时就是标准偏好域", DataDirectory.preferences(in: nil) === UserDefaults.standard)
        c("偏好设置：本进程的偏好跟着 --data-dir 走", (DataDirectory.defaults === UserDefaults.standard) == (DataDirectory.customURL == nil))

        if DataDirectory.customURL != nil {
            let prior = DataDirectory.defaults.object(forKey: PlushTheme.key)
            let standard = UserDefaults.standard.string(forKey: PlushTheme.key)
            defer {
                if let prior { DataDirectory.defaults.set(prior, forKey: PlushTheme.key) }
                else { DataDirectory.defaults.removeObject(forKey: PlushTheme.key) }
            }
            let alternate: PlushSkin = standard == PlushSkin.mint.rawValue ? .rose : .mint
            DataDirectory.defaults.set(alternate.rawValue, forKey: PlushTheme.key)
            c("Plush theme reads the selected data directory", PlushTheme().skin == alternate)
        }

        c("路径派生：给了 --data-dir 时 supportDir 就是那个目录", AppPaths.supportDir(customFolder: root) == root)
        let files = [AppPaths.configFile, AppPaths.logFile, AppPaths.testField, LocalAPIStore.standard.settingsURL, LocalAPIStore.standard.tokenURL,
                     LocalModelCenter.shared.root, VocabularyStore().userFile]
        c("路径派生：配置、日志、Local API、模型和词库都在本进程的 supportDir 里",
          files.allSatisfy { $0.deletingLastPathComponent().path == AppPaths.supportDir.path })

        c("窗口副标题：标准目录时没有", DataDirectory.displayName(nil) == nil)
        c("窗口副标题：只有目录名的最后一段，不带上级路径", DataDirectory.displayName(URL(fileURLWithPath: "/Users/example/dev-data", isDirectory: true)) == "dev-data")

        c("钥匙串：给了 --data-dir 时即使不隔离也只用内存",
          KeychainStore.keepsInMemory(isolated: false, customFolder: root) && KeychainStore.keepsInMemory(isolated: true, customFolder: nil)
            && !KeychainStore.keepsInMemory(isolated: false, customFolder: nil))

        let fresh = BridgeConfig.initial(customFolder: root)
        c("快捷键：新的 --data-dir 目录不开任何全局快捷键",
          !fresh.anyShortcutOn && fresh.translate.trigger == nil && fresh.screenshot.trigger == nil && fresh.screenshot.ocrTrigger == nil && BridgeConfig.validate(fresh).isEmpty)
        c("快捷键：标准目录仍默认开启按住说话", BridgeConfig.initial(customFolder: nil).holdShortcutEnabled)
        let configFile = root.appendingPathComponent("config/config.json")
        let written = ConfigStore(fileURL: configFile, initial: fresh).config.holdShortcutEnabled
        c("快捷键：新目录第一次启动时写出关闭的设置，之后按这个目录自己的设置", !written && !ConfigStore(fileURL: configFile).config.holdShortcutEnabled)
        c("Local API：新目录默认关闭", !LocalAPIStore(directory: root).settings.enabled)

        c("旧版迁移：只在标准目录下进行", LegacyMigration.applies(customFolder: nil) && !LegacyMigration.applies(customFolder: root))
    }
}
