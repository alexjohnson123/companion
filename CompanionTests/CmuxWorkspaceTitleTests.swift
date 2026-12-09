import Foundation
import Testing
@testable import Companion

struct CmuxWorkspaceTitleTests {
    private let fixture = Data("""
    {"workspaces": {
        "ws-sticky": {"manual_frozen": false, "manual_text": null, "sticky_title": "Fixing PDF export bug", "placeholder_title": "fix the pdf export"},
        "ws-manual": {"manual_frozen": true, "manual_text": "My renamed tab", "sticky_title": "Stale mission"},
        "ws-placeholder": {"manual_frozen": false, "sticky_title": null, "placeholder_title": "first prompt words"},
        "ws-empty": {"manual_frozen": false, "sticky_title": null, "placeholder_title": null}
    }}
    """.utf8)

    @Test func mirrorsCmuxPrecedence() {
        #expect(CmuxWorkspaceTitle.title(forWorkspace: "ws-sticky", in: fixture) == "Fixing PDF export bug")
        #expect(CmuxWorkspaceTitle.title(forWorkspace: "ws-manual", in: fixture) == "My renamed tab")
        #expect(CmuxWorkspaceTitle.title(forWorkspace: "ws-placeholder", in: fixture) == "first prompt words")
    }

    @Test func missingOrEmptyWorkspacesReturnNil() {
        #expect(CmuxWorkspaceTitle.title(forWorkspace: "ws-empty", in: fixture) == nil)
        #expect(CmuxWorkspaceTitle.title(forWorkspace: "nope", in: fixture) == nil)
        #expect(CmuxWorkspaceTitle.title(forWorkspace: "ws-sticky", in: Data("garbage".utf8)) == nil)
    }
}
