import Foundation
import CubiKit

/// Installing or updating a plugin from Cubi's catalog: PluginInstall's flow (CubiKit) with the app's effects.
/// The network and the trash come in as closures so the app's tests reach neither.
@MainActor
struct AppInstallEffects: PluginInstallEffects {
    let registry: PluginRegistry
    let services: PluginServices?
    let panels: ToolPanels?
    /// The settings page showing what the verified plugin asks for (PluginInstall.declarations); true to go ahead.
    let ask: (ToolPlugin) async -> Bool
    var tag: (String) async -> String? = { await PluginInstall.latestTag(repo: $0) }
    var fetch: (URL, Int) async -> Result<Data, PluginDownload.Failure> = { url, limit in
        await PluginDownload.fetch(url, limits: .init(bytes: limit, timeout: PluginDownload.Limits.standard.timeout))
    }
    var trashItem: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

    func latestTag(repo: String) async -> String? { await tag(repo) }
    func download(_ url: URL, limit: Int) async -> Result<Data, PluginDownload.Failure> { await fetch(url, limit) }
    func isBusy(_ id: String) -> Bool { registry.isBusy(id, panels: panels) }
    func record(_ id: String) -> PluginInstall.Record? { registry.installRecord(id) }
    func writeRecord(_ id: String, _ record: PluginInstall.Record) { registry.setInstallRecord(id, record) }
    func stopService(_ id: String) async -> Bool { await services?.stopAndWait(id) ?? true }
    func reload(_ id: String) -> Bool {
        registry.reload()
        return registry.tools.contains { $0.id == id } || registry.plugins.contains { $0.id == id }
    }
    func setNewSwitchesOff(_ id: String) { registry.setNewSwitchesOff(id) }
    func confirm(_ tool: ToolPlugin) async -> Bool { await ask(tool) }
    func move(_ from: URL, to: URL) throws { try FileManager.default.moveItem(at: from, to: to) }
    func trash(_ url: URL) {
        do { try trashItem(url) } catch { CubiLog.write("install folder \(url.lastPathComponent) not trashed: \(error)") }
    }
}

extension PluginRegistry {
    var installPaths: PluginInstall.Paths {
        PluginInstall.Paths(plugins: directory, support: directory.deletingLastPathComponent(), home: CubiPaths.home.path)
    }

    /// Installs or updates `id` from the catalog (see PluginInstall for the order and what is put back).
    func install(_ id: String, services: PluginServices?, panels: ToolPanels?,
                 confirm: @escaping (ToolPlugin) async -> Bool,
                 catalog: [PluginCatalog.Entry] = PluginCatalog.entries,
                 effects: AppInstallEffects? = nil) async -> Result<PluginInstall.Outcome, PluginInstall.Failure> {
        guard beginOperation(id) else {
            CubiLog.write("plugin \(id) not installed: an install or removal of it is under way")
            return .failure(.busy)
        }
        // Every way out: the stop kept `id` from being launched; now its switches decide again, and a
        // service that was on starts (the new one, or the old one put back).
        defer {
            endOperation(id)
            services?.finishRemoving(id)
            services?.sync()
        }
        let result = await PluginInstall.install(id, catalog: catalog, paths: installPaths,
                                                 effects: effects ?? AppInstallEffects(registry: self, services: services, panels: panels, ask: confirm))
        switch result {
        case .success(let outcome): CubiLog.write("plugin \(id) \(outcome.fresh ? "installed" : "updated to") v\(outcome.version)")
        case .failure(let failure): CubiLog.write("plugin \(id) not installed: \(failure)")
        }
        return result
    }

    /// `.install-*` folders an install left in Application Support/cubi (Cubi quit mid-swap, or a failed swap
    /// could not put the old one back). If the plugin's folder is missing, its `previous` goes back in place;
    /// then the leftover goes to the trash. `unpacked/` holds `<id>` until the new one is moved in.
    func recoverInterruptedInstalls(trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) {
        let fm = FileManager.default
        let support = directory.deletingLastPathComponent()
        func type(_ url: URL) -> FileAttributeType? { (try? fm.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType }
        var restored = false
        for name in ((try? fm.contentsOfDirectory(atPath: support.path)) ?? []).sorted() where name.hasPrefix(".install-") {
            let stage = support.appendingPathComponent(name, isDirectory: true)
            guard type(stage) == .typeDirectory else { CubiLog.write("install leftover \(name) is not a folder, left alone"); continue }
            let previous = stage.appendingPathComponent("previous", isDirectory: true)
            let ids = (try? fm.contentsOfDirectory(atPath: stage.appendingPathComponent("unpacked").path)) ?? []
            if type(previous) == .typeDirectory, ids.count == 1, let id = ids.first, PluginRemoval.isAcceptableID(id) {
                let target = directory.appendingPathComponent(id, isDirectory: true)
                if type(target) == nil {
                    do {
                        try fm.moveItem(at: previous, to: target)
                        restored = true
                        CubiLog.write("plugin \(id) put back from \(name)")
                    } catch {
                        CubiLog.write("plugin \(id) not put back from \(name), left there: \(error)")
                        continue
                    }
                }
            }
            do { try trash(stage); CubiLog.write("install leftover \(name) trashed") } catch { CubiLog.write("install leftover \(name) not trashed: \(error)") }
        }
        if restored { reload() }
    }
}

extension PluginInstall.Failure {
    /// For the settings page. `repo` is the catalog's, for the curl fallback: offered only where the file itself is
    /// not in doubt. A signature that does not match, a zip that breaks the rules or a version below the
    /// minimum may be a replaced or re-tagged release, which curl would install just the same.
    func text(repo: String) -> String {
        let fallback = "也可以照套件 README 的指令，用 curl … | bash 安裝：https://github.com/\(repo)"
        switch self {
        case .notInCatalog: return "這個套件不在 Cubi 的目錄裡，Cubi 不能安裝它。"
        case .busy: return PluginRegistry.busyText
        case .latestUnknown: return "查不到最新版本：可能連不到 GitHub，或短時間內查太多次被 GitHub 擋了（最多一小時）。過一陣子再試。\(fallback)"
        case .upToDate(let v): return "已經是最新版 v\(v)。"
        case .downgrade(let have, let latest): return "GitHub 上的最新版 v\(latest) 比 Cubi 裝的 v\(have) 舊，Cubi 不降版。"
        case .sameVersionDifferentFile: return "GitHub 上這一版的檔案，跟 Cubi 當初裝的同一版不同，Cubi 不裝。請到 https://github.com/\(repo) 回報。"
        case .download(let f):
            let why = switch f {
            case .notHTTPS, .hostNotAllowed: "下載被轉到 Cubi 不接受的位址"
            case .status(let code): "GitHub 回應 \(code)，這一版可能沒有附上 Cubi 要的檔案或簽章"
            case .tooLarge: "檔案超過 Cubi 的上限"
            case .failed: "連線失敗或逾時"
            }
            return "下載失敗：\(why)。\(fallback)"
        case .signature(.belowMinimum(let v)): return "這一版比 Cubi 接受的最低版本 v\(v) 舊，Cubi 不裝。"
        case .signature: return "沒有安裝：這個版本的簽章對不上 Cubi 認得的鑰匙。可能是套件換了簽名鑰匙，需要先更新 Cubi；也可能是檔案被換掉了。已經裝好的版本照常可以用。"
        case .unpack(let f): return "壓縮檔的內容不符合 Cubi 的規則（\(f)），Cubi 不裝。"
        case .manifest(let why): return "套件的 manifest 載不進來：\(why)"
        case .notATool: return "這個版本不是工具套件，Cubi 的目錄只裝工具套件。"
        case .cancelled: return ""
        case .staging: return "沒辦法在 Application Support/cubi 建立暫存資料夾或寫入檔案。"
        case .serviceDidNotStop: return "背景服務沒有在時間內停下來，沒有更新，原本的版本照舊。"
        case .replace(restored: true): return "換上新版失敗，原本的版本已經放回去。"
        case .replace(restored: false): return "換上新版失敗，也沒能完整放回原本的版本；Cubi 下次啟動時會檢查，套件資料夾不見的話就把原本的放回去。"
        }
    }
}
