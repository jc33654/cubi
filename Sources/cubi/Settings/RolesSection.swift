import SwiftUI
import AppKit
import CubiKit

/// Settings → 角色: the roles a session can be opened in. Add, edit (one form for both) and delete; a
/// change never reaches a session already open. When the file cannot be read, only why and where it is.
struct RolesSection: View {
    @Environment(\.roles) private var source

    var body: some View {
        switch source {
        case .model(let model):
            RolesPage(roles: model.roles, loadError: model.loadError, path: model.path, actions: .init(
                add: { model.add($0) }, update: { model.update($0) }, delete: { model.delete(id: $0) },
                reveal: { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: model.path)]) }))
        case .sample(let sample):
            RolesPage(roles: sample.roles, loadError: sample.loadError,
                      path: RolesModel.directory.appendingPathComponent(RoleStore.fileName).path, actions: .none)
        case nil:
            EmptyView()
        }
    }
}

/// What the page's buttons do: the model's, or nothing at all (a sample).
struct RolesActions {
    var add: (RoleCard) -> RolesModel.Outcome
    var update: (RoleCard) -> RolesModel.Outcome
    var delete: (String) -> Void
    var reveal: () -> Void

    static var none: RolesActions { RolesActions(add: { _ in .saved }, update: { _ in .saved }, delete: { _ in }, reveal: {}) }
}

private struct RolesPage: View {
    let roles: [RoleCard]
    let loadError: RoleStore.Failure?
    let path: String
    let actions: RolesActions
    @State private var editing: RoleCard?
    @State private var deleting: RoleCard?

    var body: some View {
        if let loadError {
            DashCard(title: "角色", icon: "exclamationmark.triangle") {
                VStack(alignment: .leading, spacing: 8) {
                    Text(RolesModel.message(loadError)).foregroundStyle(Dash.danger)
                    Text("Cubi 不會改動這個檔。請自己修好或移走它，再重新打開設定。").font(.callout).foregroundStyle(.secondary)
                    Text(PathFormat.abbreviatingHome(path, home: CubiPaths.home.path)).font(.system(size: 12, design: .monospaced))
                        .textSelection(.enabled)
                    Button("在 Finder 中顯示", action: actions.reveal)
                }
            }
        } else {
            DashCard(title: "角色", icon: "person.2",
                     help: "開新 session 時可以選一個角色：它的職責會附加在 Claude Code 原本的規矩後面，島上用它的形狀與顏色。角色不能設定權限。") {
                Button("新增角色") { editing = RoleCard(id: "", name: "", duties: "") }
            } content: {
                if roles.isEmpty {
                    Text("還沒有角色。新增一個之後，開新 session 時就能選它。").foregroundStyle(.secondary)
                } else {
                    VStack(spacing: 0) {
                        ForEach(roles) { role in
                            RoleRow(role: role, edit: { editing = role }, delete: { deleting = role })
                            if role.id != roles.last?.id { Divider() }
                        }
                    }
                }
            }
            .sheet(item: $editing) { draft in
                RoleForm(draft: draft, isNew: draft.id.isEmpty, save: { draft.id.isEmpty ? actions.add($0) : actions.update($0) },
                         done: { editing = nil })
            }
            .alert("刪除「\(deleting?.name ?? "")」？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
                Button("刪除", role: .destructive) {
                    if let id = deleting?.id { actions.delete(id) }
                    deleting = nil
                }
                Button("取消", role: .cancel) { deleting = nil }
            } message: {
                Text("已經開著的 session 不受影響，外觀保留到它結束。")
            }
        }
    }
}

private struct RoleRow: View {
    let role: RoleCard
    let edit: () -> Void
    let delete: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            ShapeSwatch(shape: role.shape, color: RoleForm.color(role.colorIndex), size: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(role.name).fontWeight(.medium)
                if !role.summary.isEmpty { Text(role.summary).font(.callout).foregroundStyle(.secondary) }
            }
            Spacer()
            Text(RoleForm.modelName(role.model)).font(.callout).foregroundStyle(.secondary)
            Button("編輯", action: edit)
            Button("刪除", action: delete)
        }
        .padding(.vertical, 8)
    }
}

private struct RoleForm: View {
    @State var draft: RoleCard
    let isNew: Bool
    let save: (RoleCard) -> RolesModel.Outcome
    let done: () -> Void
    @State private var problems: [RoleCard.Problem] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(isNew ? "新增角色" : "編輯角色").font(.headline)
            field("名稱", problems: [.emptyName, .nameTooLong, .colonInName, .nameTaken]) {
                TextField("例如：審查員", text: $draft.name)
            }
            field("說明（選填，一行）", problems: [.summaryTooLong]) {
                TextField("例如：看過才放行，找出錯誤與風險", text: $draft.summary)
            }
            field("職責（\(draft.duties.count)／\(RoleCard.dutiesLimit)）", problems: [.emptyDuties, .dutiesTooLong]) {
                TextEditor(text: $draft.duties)
                    .font(.body)
                    .frame(height: 140)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
            }
            Picker("模型", selection: $draft.model) {
                ForEach(RoleModel.allCases, id: \.self) { Text(Self.modelName($0)).tag($0) }
            }
            Picker("形狀", selection: $draft.shape) {
                ForEach(BotShape.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            field("顏色", problems: [.colorOutOfRange]) {
                Picker("顏色", selection: $draft.colorIndex) {
                    Text("自動").tag(Int?.none)
                    ForEach(SessionPalette.names.indices, id: \.self) { Text(SessionPalette.names[$0]).tag(Int?.some($0)) }
                }
                .labelsHidden()
            }
            ForEach(Array(problems.filter { [.badID, .idTaken].contains($0) }.enumerated()), id: \.offset) { Text(RolesModel.message($0.element)).foregroundStyle(Dash.danger) }
            Text("改了之後，已經開著的 session 不受影響。").font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("取消", action: done).keyboardShortcut(.cancelAction)
                Button("儲存") {
                    switch save(draft) {
                    case .saved, .failed: done()
                    case .problems(let found): problems = found
                    }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 460)
    }

    private func field<Content: View>(_ title: String, problems related: [RoleCard.Problem],
                                      @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            content()
            ForEach(Array(problems.filter(related.contains).enumerated()), id: \.offset) { Text(RolesModel.message($0.element)).font(.caption).foregroundStyle(Dash.danger) }
        }
    }

    static func modelName(_ model: RoleModel) -> String {
        switch model {
        case .inherit: "沿用預設"
        case .sonnet: "Sonnet"
        case .opus: "Opus"
        case .haiku: "Haiku"
        case .fable: "Fable"
        }
    }

    static func color(_ index: Int?) -> RGB {
        index.flatMap { SessionPalette.colors.indices.contains($0) ? SessionPalette.colors[$0] : nil } ?? SessionPalette.colors[0]
    }
}
