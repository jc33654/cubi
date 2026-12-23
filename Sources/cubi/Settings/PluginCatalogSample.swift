import Foundation
import CubiKit

/// `--render-settings plugins … --catalog-sample`: one row per state of the 從 Cubi 安裝 block, made by the
/// same `CatalogRowDisplay.make` as the live page. Text only: no catalog entry, no model, nothing to install.
enum PluginCatalogSample {
    private static let repo = "example/plugin"
    private static func v(_ s: String) -> PluginVersion { PluginVersion(s)! }

    /// A made-up plugin for the confirmation row: commands run the same way, one a restricted session may run,
    /// one revealed in the Finder, and a service.
    private static let tool: ToolPlugin? = {
        let manifest = #"""
        {"schema": 1, "kind": "tool", "id": "sample", "name": "範例",
         "panel": {"file": "index.html"},
         "commands": {"list": {"run": ["/usr/bin/python3", "$plugin/tool.py", "list"]},
                      "add": {"run": ["/usr/bin/python3", "$plugin/tool.py", "add", "$1"], "args": ["value"]},
                      "done": {"run": ["/usr/bin/python3", "$plugin/tool.py", "done", "$1"], "args": ["name"], "sessionAllowed": true},
                      "export": {"run": ["$plugin/export.sh"], "reveal": true}},
         "service": {"run": ["$plugin/helper", "--port", "0"], "events": ["notice"]}}
        """#
        guard let value = try? JSONDecoder().decode(JSONValue.self, from: Data(manifest.utf8)),
              case .tool(let tool)? = try? PluginManifest.check(value, folder: "sample", baseDirectory: "/sample", home: "/home").plugin
        else { return nil }
        return tool
    }()

    /// A made-up time, the same in every picture.
    static let lastChecked = CatalogHeader.lastChecked(Date(timeIntervalSince1970: 1_000_000), timeZone: .gmt)

    static var rows: [CatalogRowDisplay] {
        typealias Row = (String, PluginInstall.Installed?, PluginCatalogModel.Latest?, PluginCatalogModel.Phase?, PluginCatalogModel.Message?)
        var cases: [Row] = [
            ("範例：還沒查、未安裝", .notInstalled, .notChecked, nil, nil),
            ("範例：還沒查、版本不明", .unknown, .notChecked, nil, nil),
            ("範例：還沒查、Cubi 裝的", .current(v("0.1.2")), .notChecked, nil, nil),
            ("範例：還沒查、資料夾改過", .changed(v("0.1.2")), .notChecked, nil, nil),
            ("範例：查詢中", nil, .checking, nil, nil),
            ("範例：查不到最新版", .notInstalled, .failed, nil, nil),
            ("範例：未安裝", .notInstalled, .found(v("0.2.0")), nil, nil),
            ("範例：已安裝最新", .current(v("0.2.0")), .found(v("0.2.0")), nil, nil),
            ("範例：有新版", .current(v("0.1.2")), .found(v("0.2.0")), nil, nil),
            ("範例：裝的比 GitHub 上的新", .current(v("0.2.0")), .found(v("0.1.2")), nil, nil),
            ("範例：版本不明", .unknown, .found(v("0.2.0")), nil, nil),
            ("範例：資料夾改過、同版", .changed(v("0.2.0")), .found(v("0.2.0")), nil, nil),
            ("範例：資料夾改過、有新版", .changed(v("0.1.2")), .found(v("0.2.0")), nil, nil),
            ("範例：下載驗證中", .current(v("0.1.2")), .found(v("0.2.0")), .downloading(v("0.2.0")), nil),
        ]
        if let tool { cases.append(("範例：等確認（新裝）", .notInstalled, .found(v("0.2.0")), .confirming(v("0.2.0"), tool), nil)) }
        cases += [
            ("範例：安裝中", .current(v("0.1.2")), .found(v("0.2.0")), .installing(v("0.2.0")), nil),
            ("範例：忙碌中", .current(v("0.1.2")), .found(v("0.2.0")), nil, .failure(PluginInstall.Failure.busy.text(repo: repo))),
            ("範例：下載失敗", .current(v("0.1.2")), .found(v("0.2.0")), nil, .failure(PluginInstall.Failure.download(.failed).text(repo: repo))),
            ("範例：沒有簽章檔", .current(v("0.1.2")), .found(v("0.2.0")), nil, .failure(PluginInstall.Failure.download(.status(404)).text(repo: repo))),
            ("範例：簽章對不上", .current(v("0.1.2")), .found(v("0.2.0")), nil,
             .failure(PluginInstall.Failure.signature(.signatureMismatch).text(repo: repo))),
            ("範例：安裝成功", .current(v("0.2.0")), .found(v("0.2.0")), nil, .success(PluginCatalogModel.successText(v("0.2.0"), fresh: true))),
            ("範例：更新成功", .current(v("0.2.0")), .found(v("0.2.0")), nil, .success(PluginCatalogModel.successText(v("0.2.0"), fresh: false))),
        ]
        return cases.map { CatalogRowDisplay.make(name: $0.0, installed: $0.1, latest: $0.2, phase: $0.3, message: $0.4, repo: repo) }
    }
}
