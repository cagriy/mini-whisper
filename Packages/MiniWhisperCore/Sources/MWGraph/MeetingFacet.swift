import Foundation
import MWMeetings

/// What the graph needs of one speaker: free of identity, so one facet serves any `PersonIndex`.
public struct SpeakerRef: Sendable, Equatable {
    public let id: Int
    public let name: String
    public let isUser: Bool
    public let person: UUID?

    public init(id: Int, name: String, isUser: Bool, person: UUID?) {
        self.id = id
        self.name = name
        self.isUser = isUser
        self.person = person
    }

    public init(_ label: SpeakerLabel) {
        self.init(id: label.id, name: label.name, isUser: label.isUser, person: label.person)
    }
}
