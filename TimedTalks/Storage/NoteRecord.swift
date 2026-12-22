import Foundation
import SwiftData

/// The stored form of a `Note`, used only inside the storage layer.
///
/// The schema follows the rules of CloudKit: no unique constraints, a default value for every
/// property. Once it was promoted to production in iCloud, it can only be added to.
@Model
final class NoteRecord {
    /// Kept in the history of a deleted note, to tell which note another device deleted.
    @Attribute(.preserveValueOnDeletion)
    var id: UUID = UUID()
    var createdAt: Date = Date.now
    var modifiedAt: Date = Date.now
    /// See `StoredLines`.
    var linesData: Data = Data()

    init(_ note: Note) throws {
        id = note.id
        createdAt = note.createdAt
        modifiedAt = note.modifiedAt
        linesData = try StoredLines.encode(note.lines)
    }

    func update(from note: Note) throws {
        linesData = try StoredLines.encode(note.lines)
        createdAt = note.createdAt
        modifiedAt = note.modifiedAt
    }

    func note() throws -> Note {
        Note(id: id, createdAt: createdAt, modifiedAt: modifiedAt, lines: try StoredLines.decode(linesData))
    }
}
