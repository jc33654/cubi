import Foundation
import CubiKit

/// Sessions opened in a role (C4b): checked when their SessionStart comes, and the role files no role
/// uses any more cleared at start. For now only the log says how a check went (ids, never a role's
/// text); the island shows it later.
extension SessionCoordinator {
    /// Which sessions' role look was looked up in vain (RoleLookAdoption): read only once for those.
    static var roleLooks = RoleLookAdoption()

    /// `isNew`: the store had not seen this session before this event. Call before `store.apply`.
    func checkRole(_ decoded: DecodedHook, isNew: Bool) {
        adoptRoleLook(decoded)
        guard case .sessionStart(let source) = decoded.event else { return }
        let id = decoded.session.id
        guard let verdict = SessionLauncher.roleExpectations.match(sessionID: id, directory: decoded.session.cwd, source: source, isNew: isNew,
                                                                   roleID: decoded.session.client.roleID,
                                                                   at: Date().timeIntervalSinceReferenceDate) else { return }
        CubiLog.write("role check: session=\(id.prefix(8)) \(verdict.logText)")
    }

    /// Launches whose time is up: each logged, and the island marks the session only when it is sure
    /// (RoleStatus.problem). The roles are read only when another role's name is needed.
    func settleRoles(_ settled: [RoleExpectations.Settled]) {
        var roles: RoleLookAdoption.Lookup?
        for s in settled {
            let session = s.sessionID.map { " session=\($0.prefix(8))" } ?? ""
            CubiLog.write("role check:\(session) \(s.verdict.logText)\(s.expectation.ambiguous ? " (ambiguous: another launch in the folder, not marked)" : "")")
            if case .different = s.verdict, roles == nil {
                do {
                    roles = .roles(try RoleStore(directory: RolesModel.directory).load())
                } catch {
                    CubiLog.write("role check: roles not readable (\(error)); a DIFFERENT is not marked")
                    roles = .unreadable
                }
            }
            guard let (id, problem) = RoleStatus.problem(for: s, roles: roles ?? .roles([])) else { continue }
            island.state.setRoleProblem(problem, for: id)
        }
    }

    /// The look of the role the session was opened in, copied the first time an event shows it (any
    /// event: after a restart the session's start is gone). The roles are read only when that may be
    /// needed; a role file that cannot be read is tried again on the next event.
    private func adoptRoleLook(_ decoded: DecodedHook) {
        let id = decoded.session.id
        guard let roleID = decoded.session.client.roleID,
              Self.roleLooks.wants(sessionID: id, roleID: roleID, looks: island.state.looks) else { return }
        let lookup: RoleLookAdoption.Lookup
        do {
            lookup = .roles(try RoleStore(directory: RolesModel.directory).load())
        } catch {
            // Read again on the next event; said once a session (it sends many).
            if Self.roleLooks.firstUnreadable(sessionID: id) {
                CubiLog.write("role look: roles not readable (\(error)); session=\(id.prefix(8)) tries again on its events")
            }
            lookup = .unreadable
        }
        guard let card = Self.roleLooks.card(from: lookup, sessionID: id, roleID: roleID) else { return }
        island.state.adoptRole(card, for: id)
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
