import SwiftUI
import CubiKit

/// Settings → 角色: the role cards in ~/.cubi/roles (a folder of their own: RoleStore closes it, 0700).
/// Every change is the whole new list saved first; the list on screen moves only once it is on disk.
/// A file this Cubi cannot read stops all changes: it is the user's to deal with, never written over.
@MainActor
@Observable
final class RolesModel {
    static var directory: URL { CubiPaths.home.appendingPathComponent(".cubi/roles") }

    private let store: RoleStore
    private(set) var roles: [RoleCard] = []
    private(set) var loadError: RoleStore.Failure?

    init(directory: URL = RolesModel.directory) {
        store = RoleStore(directory: directory)
        reload()
    }

    var path: String { store.url.path }

    func reload() {
        do {
            roles = try store.load()
            loadError = nil
        } catch {
            roles = []
            loadError = error
        }
    }

    enum Outcome: Equatable {
        case saved
        /// Not saved: what is wrong with the card, for the form.
        case problems([RoleCard.Problem])
        /// Not saved: the file cannot be read or written (`loadError` says why).
        case failed
    }

    /// A new role made from `draft` (its id is given here).
    func add(_ draft: RoleCard) -> Outcome {
        var card = draft
        card.id = RoleCard.newID(taken: Set(roles.map(\.id)))
        return save(roles + [card], checking: card, among: roles)
    }

    func update(_ card: RoleCard) -> Outcome {
        guard let i = roles.firstIndex(where: { $0.id == card.id }) else { return .problems([.badID]) }
        var next = roles
        next[i] = card
        return save(next, checking: card, among: roles.filter { $0.id != card.id })
    }

    @discardableResult
    func delete(id: String) -> Outcome {
        guard roles.contains(where: { $0.id == id }) else { return .problems([.badID]) }
        return save(roles.filter { $0.id != id }, checking: nil, among: [])
    }

    /// A file it could not read is refused by RoleStore itself (it loads before it writes): `.failed`.
    private func save(_ next: [RoleCard], checking card: RoleCard?, among others: [RoleCard]) -> Outcome {
        if let card {
            let problems = card.problems(among: others)
            guard problems.isEmpty else { return .problems(problems) }
        }
        do {
            try store.save(next)
        } catch {
            // The file changed under us (or cannot be written): say so as the page does, and stop.
            loadError = error
            return .failed
        }
        roles = next
        return .saved
    }

    /// What a problem means, for the form. No default: a new problem must say what it is here.
    static func message(_ problem: RoleCard.Problem) -> String {
        switch problem {
        case .badID: "這個角色的代號不對（只能有小寫英文、數字與連字號）"
        case .emptyName: "請填名稱"
        case .nameTooLong: "名稱最多 \(RoleCard.nameLimit) 個字"
        case .colonInName: "名稱不能有冒號（:）"
        case .summaryTooLong: "說明最多 \(RoleCard.summaryLimit) 個字"
        case .emptyDuties: "請填職責"
        case .dutiesTooLong: "職責最多 \(RoleCard.dutiesLimit) 個字"
        case .colorOutOfRange: "請從色盤裡選顏色"
        case .nameTaken: "已經有同名的角色"
        case .idTaken: "這個角色的代號已經被用了"
        }
    }

    /// Why the file could not be read, for the page.
    static func message(_ failure: RoleStore.Failure) -> String {
        switch failure {
        case .unreadable: "讀不到角色檔。"
        case .malformed: "角色檔的格式壞了。"
        case .newerVersion(let v): "角色檔是比較新版本的 Cubi 寫的（第 \(v) 版），這個 Cubi 看不懂。"
        case .invalid(let index, let problems):
            "第 \(index + 1) 個角色不合格：" + problems.map(message).joined(separator: "、") + "。"
        case .writeFailed: "角色檔寫不進去。"
        }
    }
}

/// Where the 角色 page gets its roles: the app's model, or (`--render-settings roles --roles-sample`)
/// a sample that only has what the page shows: no store, nothing it does is saved anywhere.
enum RolesSource {
    case model(RolesModel)
    case sample(RolesSample)
}

enum RolesSample: String, CaseIterable {
    case empty, two, broken

    var roles: [RoleCard] {
        switch self {
        case .empty, .broken: []
        case .two: [
            RoleCard(id: "role-sample01", name: "審查員", summary: "看過才放行，找出錯誤與風險", duties: "找出程式碼的錯誤。", model: .opus,
                     shape: .hexagon, colorIndex: 4),
            RoleCard(id: "role-sample02", name: "PM", summary: "排順序、協調、跟使用者確認", duties: "統籌。", model: .inherit,
                     shape: .circle, colorIndex: nil),
        ]
        }
    }

    var loadError: RoleStore.Failure? { self == .broken ? .malformed : nil }
}

private struct RolesSourceKey: EnvironmentKey {
    static let defaultValue: RolesSource? = nil
}

extension EnvironmentValues {
    var roles: RolesSource? {
        get { self[RolesSourceKey.self] }
        set { self[RolesSourceKey.self] = newValue }
    }
}
