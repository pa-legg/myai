import Foundation

/// Tracks which Hugging Face repos are reachable without authentication.
enum HuggingFaceAccessibility {
    private static let blockedKey = "myAI.huggingFace.blockedRepoIDs"
    private static let verifiedKey = "myAI.huggingFace.verifiedRepoIDs"

    static var blockedRepoIDs: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: blockedKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue).sorted(), forKey: blockedKey) }
    }

    static var verifiedRepoIDs: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: verifiedKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue).sorted(), forKey: verifiedKey) }
    }

    static func isBlocked(_ repoID: String) -> Bool {
        blockedRepoIDs.contains(repoID)
    }

    static func isVerified(_ repoID: String) -> Bool {
        verifiedRepoIDs.contains(repoID)
    }

    static func markBlocked(_ repoID: String) {
        var blocked = blockedRepoIDs
        blocked.insert(repoID)
        blockedRepoIDs = blocked
        var verified = verifiedRepoIDs
        verified.remove(repoID)
        verifiedRepoIDs = verified
    }

    static func markVerified(_ repoID: String) {
        var verified = verifiedRepoIDs
        verified.insert(repoID)
        verifiedRepoIDs = verified
        var blocked = blockedRepoIDs
        blocked.remove(repoID)
        blockedRepoIDs = blocked
    }

    static func filter(_ models: [RecommendedModel]) -> [RecommendedModel] {
        models.filter { !isBlocked($0.repoID) }
    }
}
