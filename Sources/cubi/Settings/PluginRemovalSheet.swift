import SwiftUI
import CubiKit

/// Settings → 插件 → 移除…: what removing does, one question (also delete its data? off by default),
/// then what happened and what is still on this Mac.
struct PluginRemovalSheet: View {
    let id: String
    let name: String
    let registry: PluginRegistry
    let done: () -> Void
    @State private var deleteData = false
    @State private var working = false
    @State private var result: Result<PluginRemoval.Outcome, PluginRemoval.Refusal>?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("移除「\(name)」").font(.headline)
            switch result {
            case nil: question
            case .failure(let refusal): Text("沒有移除：\(refusal.text)").fixedSize(horizontal: false, vertical: true)
            case .success(let outcome): report(outcome)
            }
            HStack {
                Spacer()
                if result == nil {
                    Button("取消", role: .cancel) { done() }.keyboardShortcut(.cancelAction)
                    Button("移除", role: .destructive) { remove() }.disabled(working)
                } else {
                    Button("完成") { done() }.keyboardShortcut(.defaultAction)
                }
            }
        }
        .font(.system(size: 12))
        .padding(20)
        .frame(width: 440)
    }

    private var question: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("會先停掉它的背景服務、關掉它在 Cubi 裡的開關，再把套件資料夾移到垃圾桶。")
                .fixedSize(horizontal: false, vertical: true)
            Toggle("同時刪除這個套件的資料（Application Support/cubi/\(id)、Cubi 為它存在鑰匙圈的密語）", isOn: $deleteData)
            Text("不勾就保留，之後重新安裝還用得到。").foregroundStyle(.secondary)
        }
    }

    private func report(_ outcome: PluginRemoval.Outcome) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let failed = outcome.failed {
                Text("沒有做完：\(failed.why)").foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("已移除。")
            }
            if !outcome.leftovers.isEmpty {
                Text("還留在這台 Mac 上的：").foregroundStyle(.secondary)
                ForEach(outcome.leftovers, id: \.self) { Text("・\($0)").fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
            }
        }
    }

    private func remove() {
        working = true
        Task { @MainActor in
            result = await registry.remove(id, deleteData: deleteData, services: registry.services, panels: registry.panels)
            working = false
        }
    }
}
