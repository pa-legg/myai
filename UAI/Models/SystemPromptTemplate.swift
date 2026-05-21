import Foundation

struct SystemPromptTemplate: Identifiable, Codable, Equatable {
    let id: String
    var name: String
    var body: String
    let isBuiltIn: Bool
    var createdAt: Date?

    init(
        id: String = UUID().uuidString,
        name: String,
        body: String,
        isBuiltIn: Bool = false,
        createdAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.body = body
        self.isBuiltIn = isBuiltIn
        self.createdAt = createdAt
    }
}
