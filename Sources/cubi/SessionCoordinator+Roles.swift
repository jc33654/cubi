import Foundation
import CubiKit

/// Sessions opened in a role (C4b): checked when their SessionStart comes, and the role files no role
/// uses any more cleared at start. For now only the log says how a check went (ids, never a role's
/// text); the island shows it later.
extension SessionCoordinator {
    /// `isNew`: the store had not seen this session before this event. Call before `store.apply`.
    func checkRole(_ decoded: DecodedHook, isNew: Bool) {
        guard case .sessionStart(let source) = decoded.event else { return }
        let id = decoded.session.id
        guard let verdict = SessionLauncher.roleExpectations.match(sessionID: id, directory: decoded.session.cwd, source: source, isNew: isNew,
                                                                   roleID: decoded.session.client.roleID,
                                                                   at: Date().timeIntervalSinceReferenceDate) else { return }
        CubiLog.write("role check: session=\(id.prefix(8)) \(verdict.logText)")
    }

    /// Keeps the file of every role's current text; nothing is cleared when the roles cannot be read
    /// (which files are still in use is then not known).
    func clearUnusedRoleFiles() {
        let roles: [RoleCard]
        do {
            roles = try RoleStore(directory: RolesModel.directory).load()
        } catch {
            CubiLog.write("role files: roles not readable (\(error)); none cleared")
            return
        }
        let keeping = Set(roles.map { SessionLaunch.roleFileName(id: $0.id, duties: $0.duties) })
        SessionLaunch.clearRoleFiles(in: SessionLauncher.launchDirectory, keeping: keeping)
    }
}
