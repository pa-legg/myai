import Foundation
import SwiftData

enum MessageRole: String, Codable, CaseIterable {
    case user
    case assistant
    case system
}

enum AttachmentKind: String, Codable {
    case image
    case pdf
}

@Model
final class ChatMessage {
    var id: UUID
    var roleRaw: String
    var content: String
    var createdAt: Date
    var attachmentKindRaw: String?
    var attachmentFileName: String?
    @Attribute(.externalStorage) var attachmentData: Data?

    var conversation: ChatConversation?

    var role: MessageRole {
        get { MessageRole(rawValue: roleRaw) ?? .user }
        set { roleRaw = newValue.rawValue }
    }

    var attachmentKind: AttachmentKind? {
        get {
            guard let attachmentKindRaw else { return nil }
            return AttachmentKind(rawValue: attachmentKindRaw)
        }
        set { attachmentKindRaw = newValue?.rawValue }
    }

    init(
        id: UUID = UUID(),
        role: MessageRole,
        content: String,
        createdAt: Date = .now,
        attachmentKind: AttachmentKind? = nil,
        attachmentFileName: String? = nil,
        attachmentData: Data? = nil
    ) {
        self.id = id
        self.roleRaw = role.rawValue
        self.content = content
        self.createdAt = createdAt
        self.attachmentKindRaw = attachmentKind?.rawValue
        self.attachmentFileName = attachmentFileName
        self.attachmentData = attachmentData
    }
}
