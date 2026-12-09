import Foundation

/// Looks up the cmux-resort title for a session's workspace — the same
/// evolving, LLM-maintained "mission" titles (and manual renames) the user
/// already sees on their cmux tabs, read from `~/.cache/cmux-resort/state.json`.
/// Reusing them keeps Bubble labels aligned with how sessions are actually
/// named as their topic shifts.
enum CmuxWorkspaceTitle {
    nonisolated static var stateFileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".cache/cmux-resort/state.json")
    }

    static func title(forWorkspace uuid: String?) -> String? {
        guard
            let uuid, !uuid.isEmpty,
            let data = try? Data(contentsOf: stateFileURL)
        else { return nil }
        return title(forWorkspace: uuid, in: data)
    }

    /// Mirrors cmux-resort's own precedence: manual rename → LLM sticky title
    /// → first-prompt placeholder.
    static func title(forWorkspace uuid: String, in data: Data) -> String? {
        guard
            let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let workspaces = root["workspaces"] as? [String: Any],
            let workspace = workspaces[uuid] as? [String: Any]
        else { return nil }

        var candidate: String?
        if workspace["manual_frozen"] as? Bool == true, let manual = workspace["manual_text"] as? String {
            candidate = manual
        }
        candidate = candidate
            ?? workspace["sticky_title"] as? String
            ?? workspace["placeholder_title"] as? String

        return BubbleText.label(candidate)
    }
}
