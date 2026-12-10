import Foundation
import MWMeetings
import MWNaming
import MWVoices

/// Who a speaker is on the graph: a remembered person, or a name grouped ignoring case and
/// diacritics.
public enum PersonKey: Sendable, Hashable {
    case person(UUID)
    /// A `NameFold.key`.
    case name(String)

    public var id: String {
        switch self {
        case .person(let id): "person:\(id.uuidString.lowercased())"
        case .name(let folded): "name:\(folded)"
        }
    }
}

/// R6: resolves a speaker against the remembered people (design §5 Data model › People).
public struct PersonIndex: Sendable {
    private let byID: [UUID: Person]
    private let byName: [String: [Person]]

    public init(people: [Person]) {
        var byID: [UUID: Person] = [:]
        for person in people {
            for alias in person.aliases { byID[alias] = person }
        }
        // A person's own id wins over another's alias.
        for person in people { byID[person.id] = person }
        self.byID = byID
        byName = Dictionary(grouping: people) { NameFold.key($0.name) }
    }

    /// Nil for the user and for a speaker with no name of its own.
    public func key(for speaker: SpeakerRef) -> PersonKey? {
        let folded = NameFold.key(speaker.name)
        guard !speaker.isUser, !folded.isEmpty, speaker.name != SpeakerLabel.defaultName(speaker.id) else {
            return nil
        }
        if let id = speaker.person, let person = byID[id] { return Self.key(of: person) }
        if let named = byName[folded], named.count == 1 { return Self.key(of: named[0]) }
        return .name(folded)
    }

    /// A person's current name; nil for a name key, whose spelling comes from its meetings.
    public func name(of key: PersonKey) -> String? {
        guard case .person(let id) = key else { return nil }
        return byID[id]?.name
    }

    private static func key(of person: Person) -> PersonKey? {
        person.isUser ? nil : .person(person.id)
    }
}
