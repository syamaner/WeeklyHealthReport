import Foundation
import FoodLedgerDomain

/// `label-photo-ai-uk-v2` (docs/label-photo-ai-uk-v1.md section 7, docs/confirm-column-choice-v1.md
/// 16.2): every member of `label-photo-ai-uk-v1` with the same name, type and rule, plus
/// `column_choice`. Written only when the person switched the stored column on Confirm to another
/// as-sold column; an unswitched save keeps writing UK v1, whose codec this one calls, not copies.
public struct LabelPhotoUKManifestV2: Codable, Equatable, Sendable {
    public static let version = "label-photo-ai-uk-v2"

    /// The UK v1 members as recorded. In memory only its `version` reads v1's; v2 bytes say v2.
    public let members: LabelPhotoUKManifest
    public let columnChoice: LabelColumnChoice

    public var version: String { Self.version }

    public init(members: LabelPhotoUKManifest, columnChoice: LabelColumnChoice) {
        self.members = members; self.columnChoice = columnChoice
    }

    /// The v1 keys and `column_choice`.
    struct CodingKeys: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
        init(_ key: LabelPhotoUKManifest.CodingKeys) { stringValue = key.stringValue }
        static let columnChoice = CodingKeys(stringValue: "column_choice")!
        static let all = LabelPhotoUKManifest.CodingKeys.allCases.map(CodingKeys.init) + [columnChoice]
    }

    public init(from decoder: any Decoder) throws {
        let present = try decoder.container(keyedBy: CodingKeys.self).allKeys.map(\.stringValue)
        let required = Set(CodingKeys.all.map(\.stringValue)).subtracting(["brand"])
        guard Set(present).isSuperset(of: required), Set(present).isSubset(of: Set(CodingKeys.all.map(\.stringValue))),
              Set(present).count == present.count else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unexpected or missing manifest members"))
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard try c.decode(String.self, forKey: CodingKeys(.version)) == Self.version else {
            throw DecodingError.dataCorruptedError(forKey: CodingKeys(.version), in: c, debugDescription: "Not a UK label photo v2 manifest")
        }
        members = try LabelPhotoUKManifest(decodingMembersOf: c, version: LabelPhotoUKManifest.version, key: CodingKeys.init)
        columnChoice = try c.decode(LabelColumnChoice.self, forKey: .columnChoice)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(Self.version, forKey: CodingKeys(.version))
        try members.encodeMembers(into: &c, key: CodingKeys.init)
        try c.encode(columnChoice, forKey: .columnChoice)
    }
}

/// A stored UK label photo manifest of either version, read by its `version` member: v1 through its
/// codec, v2 through `LabelPhotoUKManifestV2`.
public enum LabelPhotoUKEvidenceManifest: Equatable, Sendable, Encodable {
    case v1(LabelPhotoUKManifest)
    case v2(LabelPhotoUKManifestV2)

    /// The capture-method versions this route writes and reads, in order. Append-only.
    public static let versions = [LabelPhotoUKManifest.version, LabelPhotoUKManifestV2.version]

    public static func isVersion(_ version: String) -> Bool { versions.contains(version) }

    /// The v1 manifest when there is no choice, else v2: v2 is written only on a switch.
    public init(_ members: LabelPhotoUKManifest, columnChoice: LabelColumnChoice?) {
        self = columnChoice.map { .v2(LabelPhotoUKManifestV2(members: members, columnChoice: $0)) } ?? .v1(members)
    }

    /// Stored manifest bytes decoded strictly by their version; nil otherwise.
    public static func decode(_ data: Data) -> LabelPhotoUKEvidenceManifest? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        guard let probe = try? decoder.decode(ManifestVersionProbe.self, from: data) else { return nil }
        switch probe.version {
        case LabelPhotoUKManifest.version: return LabelPhotoUKManifest.decode(data).map(Self.v1)
        case LabelPhotoUKManifestV2.version: return (try? decoder.decode(LabelPhotoUKManifestV2.self, from: data)).map(Self.v2)
        default: return nil
        }
    }

    public func encode(to encoder: any Encoder) throws {
        switch self {
        case let .v1(manifest): try manifest.encode(to: encoder)
        case let .v2(manifest): try manifest.encode(to: encoder)
        }
    }

    public var version: String { switch self { case let .v1(m): m.version; case let .v2(m): m.version } }
    /// The UK v1 members, which every rule of the route reads.
    public var members: LabelPhotoUKManifest { switch self { case let .v1(m): m; case let .v2(m): m.members } }
    public var columnChoice: LabelColumnChoice? { switch self { case .v1: nil; case let .v2(m): m.columnChoice } }
}
