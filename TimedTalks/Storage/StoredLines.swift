import Foundation

/// The JSON that holds the lines of a note in the data store.
///
/// The version belongs to the storage format, so that devices with different versions of the app
/// can sync the same note.
struct StoredLines: Codable {
    static let currentVersion = 1

    var schemaVersion = currentVersion
    var lines: [NoteLine]

    static func encode(_ lines: [NoteLine]) throws -> Data {
        try JSONEncoder().encode(StoredLines(lines: lines))
    }

    static func decode(_ data: Data) throws -> [NoteLine] {
        let decoder = JSONDecoder()
        // The version first: the lines of a newer format may look completely different.
        let version = try decoder.decode(Version.self, from: data).schemaVersion
        guard version <= currentVersion else { throw NewerVersionError(version: version) }
        return try decoder.decode(StoredLines.self, from: data).lines
    }

    struct NewerVersionError: Error {
        var version: Int
    }

    private struct Version: Decodable {
        var schemaVersion: Int
    }
}
