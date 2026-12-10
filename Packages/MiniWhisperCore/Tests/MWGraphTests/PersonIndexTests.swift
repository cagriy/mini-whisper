import Foundation
import Testing

import MWGraph
import MWMeetings
import MWVoices

@Suite struct PersonIndexTests {
    private static let created = Date(timeIntervalSince1970: 1_800_000_000)
    private static let user = Person(name: "Wren Halloway", isUser: true, createdAt: created)
    private static let orla = Person(
        id: UUID(uuidString: "6F1C0D2E-1111-4A2B-9C3D-0123456789AB")!,
        name: "Orla Fenwick", createdAt: created, aliases: [UUID(uuidString: "00000000-0000-0000-0000-00000000A11A")!]
    )
    private static let zoe = Person(name: "Zoë Marlow", createdAt: created)

    private let index = PersonIndex(people: [Self.user, Self.orla, Self.zoe])

    private func speaker(_ name: String, id: Int = 3, isUser: Bool = false, person: UUID? = nil) -> SpeakerRef {
        SpeakerRef(id: id, name: name, isUser: isUser, person: person)
    }

    @Test func theUserAnEmptyNameAndADefaultNameGiveNoKey() {
        #expect(index.key(for: speaker("Wren Halloway", id: 0, isUser: true)) == nil)
        #expect(index.key(for: speaker("")) == nil)
        #expect(index.key(for: speaker("   ")) == nil)
        #expect(index.key(for: speaker(SpeakerLabel.defaultName(3), id: 3)) == nil)
    }

    @Test func aLinkToAKnownPersonResolvesToThatPerson() {
        #expect(index.key(for: speaker("Somebody Else", person: Self.orla.id)) == .person(Self.orla.id))
    }

    @Test func aLinkToAnAliasResolvesToThePersonHoldingIt() {
        let alias = Self.orla.aliases[0]
        #expect(index.key(for: speaker("Orla F", person: alias)) == .person(Self.orla.id))
    }

    @Test func aLinkToTheUsersPersonGivesNoKey() {
        #expect(index.key(for: speaker("Wren", person: Self.user.id)) == nil)
    }

    @Test func anUnlinkedSpeakerWhoseNameMatchesOnePersonResolvesToThem() {
        #expect(index.key(for: speaker("zoe marlow")) == .person(Self.zoe.id))
        #expect(index.key(for: speaker("  ZOË   Marlow ")) == .person(Self.zoe.id))
    }

    @Test func anUnlinkedSpeakerNamedLikeTheUserGivesNoKey() {
        #expect(index.key(for: speaker("wren halloway")) == nil)
    }

    @Test func twoPeopleSharingANameLeaveItANameKey() {
        let twin = Person(name: "Zoe Marlow", createdAt: Self.created)
        let index = PersonIndex(people: [Self.zoe, twin])

        #expect(index.key(for: speaker("Zoë Marlow")) == .name("zoe marlow"))
    }

    @Test func aSpeakerLinkedToAForgottenPersonFallsToTheNameRules() {
        let forgotten = UUID()

        #expect(index.key(for: speaker("Zoe Marlow", person: forgotten)) == .person(Self.zoe.id))
        #expect(index.key(for: speaker("Pip Ardent", person: forgotten)) == .name("pip ardent"))
    }

    @Test func anyOtherSpeakerGroupsByFoldedName() {
        #expect(index.key(for: speaker("Pip  Ardént")) == .name("pip ardent"))
    }

    @Test func nameOfGivesThePersonsCurrentName() {
        #expect(index.name(of: .person(Self.orla.id)) == "Orla Fenwick")
        #expect(index.name(of: .person(UUID())) == nil)
        #expect(index.name(of: .name("pip ardent")) == nil)
    }

    @Test func aKeysIdIsPersonUUIDLowercasedOrTheFoldedName() {
        #expect(PersonKey.person(Self.orla.id).id == "person:6f1c0d2e-1111-4a2b-9c3d-0123456789ab")
        #expect(PersonKey.name("pip ardent").id == "name:pip ardent")
    }

    @Test func aSpeakerRefCopiesItsLabel() {
        let label = SpeakerLabel(id: 4, name: "Pip Ardent", providerKeys: ["1:S2"], person: Self.orla.id)

        #expect(SpeakerRef(label) == SpeakerRef(id: 4, name: "Pip Ardent", isUser: false, person: Self.orla.id))
    }
}
