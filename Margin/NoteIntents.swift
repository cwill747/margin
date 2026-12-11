import AppIntents
import Foundation

@AppIntent(schema: .notes.createNote)
struct CreateMarginNote {
    var name: AttributedString
    var content: AttributedString?
    var attachments: [IntentFile]
    var isPinned: Bool
    var folder: MarginFolder?

    @MainActor
    func perform() async throws -> some ReturnsValue<MarginNote> {
        let workspace = Workspace.shared
        guard workspace.api != nil else {
            throw APIError(message: "Connect an Outline workspace in Margin to create a note.")
        }
        guard attachments.isEmpty, !isPinned else {
            throw APIError(message: "Margin supports text notes without attachments or pinning.")
        }
        if let folder, !workspace.collections.contains(where: { $0.id == folder.id }) {
            throw APIError(message: "That collection is unavailable in your workspace.")
        }
        let document = try await workspace.create(title: String(name.characters),
                                                  text: content.map { String($0.characters) } ?? "",
                                                  collection: folder?.id)
        return .result(value: MarginNote(document))
    }
}

@AppEntity(schema: .notes.note)
struct MarginNote {
    static let defaultQuery = NoteQuery()
    let id: String
    var name: AttributedString
    var content: AttributedString?
    var attachments: [IntentFile]
    var isPinned: Bool
    var folder: MarginFolder?

    var creationDate: Date?
    var modificationDate: Date?

    @MainActor
    init(_ document: OutlineDocument) {
        id = document.id
        attachments = []
        isPinned = false
        folder = Workspace.shared.collections.first { $0.id == document.collectionId }.map(MarginFolder.init)
        modificationDate = document.updatedAt.flatMap { try? Date($0, strategy: .iso8601) }
        name = AttributedString(document.title)
        content = document.text.map { AttributedString($0) }
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(String(name.characters))")
    }

    struct NoteQuery: EntityQuery {
        @MainActor
        func entities(for identifiers: [String]) async throws -> [MarginNote] {
            let workspace = Workspace.shared
            guard workspace.api != nil else { return [] }
            return identifiers.compactMap { id in
                (workspace.documents.first { $0.id == id } ?? workspace.saved.first { $0.id == id }).map(MarginNote.init)
            }
        }
    }
}

@AppEntity(schema: .notes.folder)
struct MarginFolder {
    static let defaultQuery = FolderQuery()
    let id: String
    var name: String
    var parentFolder: MarginFolder?
    var account: MarginAccount?

    @MainActor
    init(_ collection: OutlineCollection) {
        id = collection.id
        name = collection.name
        account = MarginAccount.current
    }

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    struct FolderQuery: EntityStringQuery {
        @MainActor
        func entities(matching string: String) async throws -> [MarginFolder] {
            Workspace.shared.collections.filter { $0.name.localizedCaseInsensitiveContains(string) }.map(MarginFolder.init)
        }

        @MainActor
        func entities(for identifiers: [String]) async throws -> [MarginFolder] {
            Workspace.shared.collections.filter { identifiers.contains($0.id) }.map(MarginFolder.init)
        }
    }
}

@AppEntity(schema: .notes.account)
struct MarginAccount {
    static let defaultQuery = AccountQuery()
    let id: String
    var name: String

    @MainActor static var current: MarginAccount? {
        guard let url = Workspace.shared.api?.baseURL else { return nil }
        return MarginAccount(id: url.absoluteString, name: Workspace.shared.name)
    }

    init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    struct AccountQuery: EntityQuery {
        @MainActor
        func entities(for identifiers: [String]) async throws -> [MarginAccount] {
            guard let account = MarginAccount.current, identifiers.contains(account.id) else { return [] }
            return [account]
        }
    }
}
