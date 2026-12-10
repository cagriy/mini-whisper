import Foundation
import MWConfig

public enum MeetingMode: String, Codable, Sendable, Equatable {
    case remote
    case inRoom = "in-room"
}

/// One recognised word; times are meeting seconds.
public struct Word: Codable, Sendable, Equatable {
    public var text: String
    public var start: Double
    public var end: Double

    public init(text: String, start: Double, end: Double) {
        self.text = text
        self.start = start
        self.end = end
    }

    enum CodingKeys: String, CodingKey {
        case text = "t"
        case start = "s"
        case end = "e"
    }
}

/// One line of `segments.jsonl`.
public struct Segment: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    /// `SpeakerLabel.id`.
    public var speaker: Int
    /// Meeting seconds.
    public var start: Double
    public var end: Double
    public var text: String
    public var words: [Word]
    public var session: Int
    public var providerLabel: String?
    public var turnOrder: Int?
    public var edited: Bool
    /// Manually reassigned; a speaker revision never changes it.
    public var pinned: Bool

    public init(
        id: UUID = UUID(),
        speaker: Int,
        start: Double,
        end: Double,
        text: String,
        words: [Word] = [],
        session: Int,
        providerLabel: String? = nil,
        turnOrder: Int? = nil,
        edited: Bool = false,
        pinned: Bool = false
    ) {
        self.id = id
        self.speaker = speaker
        self.start = start
        self.end = end
        self.text = text
        self.words = words
        self.session = session
        self.providerLabel = providerLabel
        self.turnOrder = turnOrder
        self.edited = edited
        self.pinned = pinned
    }
}

/// One line of `notes.jsonl`.
public struct Note: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    /// Meeting seconds of the first keystroke.
    public var time: Double
    public var text: String
    public var createdAt: Date

    public init(id: UUID = UUID(), time: Double, text: String, createdAt: Date) {
        self.id = id
        self.time = time
        self.text = text
        self.createdAt = createdAt
    }
}

public struct Marker: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable {
        case gap
        case paused
        /// A pause the Mac's sleep caused.
        case sleep
    }

    public var kind: Kind
    /// Meeting seconds.
    public var start: Double
    public var end: Double
    public var reason: String?

    public init(kind: Kind, start: Double, end: Double, reason: String? = nil) {
        self.kind = kind
        self.start = start
        self.end = end
        self.reason = reason
    }
}

public struct Summary: Codable, Sendable, Equatable {
    /// The model's Markdown, read through `SummaryDocument`: a `##` section per topic, or the
    /// four fixed sections of older summaries.
    public var text: String
    public var model: String
    public var createdAt: Date
    public var inputTokens: Int
    public var outputTokens: Int
    public var costUSD: Double

    public init(text: String, model: String, createdAt: Date, inputTokens: Int, outputTokens: Int, costUSD: Double) {
        self.text = text
        self.model = model
        self.createdAt = createdAt
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.costUSD = costUSD
    }
}

public struct SpeakerLabel: Codable, Sendable, Equatable, Identifiable {
    /// Stable; the user is 0.
    public var id: Int
    public var name: String
    public var isUser: Bool
    /// `"<session>:<provider label>"`, e.g. `"2:S1"`.
    public var providerKeys: [String]
    /// The confirmed identity.
    public var person: UUID?
    /// At most one per provider key the speaker owns.
    public var matches: [NameMatch]
    /// People never offered for this speaker again.
    public var rejected: [UUID]
    /// Names the conversation never suggests for this speaker again.
    public var rejectedNames: [String]

    public init(
        id: Int,
        name: String,
        isUser: Bool = false,
        providerKeys: [String] = [],
        person: UUID? = nil,
        matches: [NameMatch] = [],
        rejected: [UUID] = [],
        rejectedNames: [String] = []
    ) {
        self.id = id
        self.name = name
        self.isUser = isUser
        self.providerKeys = providerKeys
        self.person = person
        self.matches = matches
        self.rejected = rejected
        self.rejectedNames = rejectedNames
    }

    public static func defaultName(_ id: Int) -> String {
        "Speaker \(id)"
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, isUser, providerKeys, person, matches, rejected, rejectedNames
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        isUser = try container.decode(Bool.self, forKey: .isUser)
        providerKeys = try container.decode([String].self, forKey: .providerKeys)
        // Absent from files written before voices were remembered.
        person = try container.decodeIfPresent(UUID.self, forKey: .person)
        matches = try container.decodeIfPresent([NameMatch].self, forKey: .matches) ?? []
        rejected = try container.decodeIfPresent([UUID].self, forKey: .rejected) ?? []
        rejectedNames = try container.decodeIfPresent([String].self, forKey: .rejectedNames) ?? []
    }

    /// The voice and naming fields only when set, so a meeting without them is written as before.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(isUser, forKey: .isUser)
        try container.encode(providerKeys, forKey: .providerKeys)
        try container.encodeIfPresent(person, forKey: .person)
        if !matches.isEmpty { try container.encode(matches, forKey: .matches) }
        if !rejected.isEmpty { try container.encode(rejected, forKey: .rejected) }
        if !rejectedNames.isEmpty { try container.encode(rejectedNames, forKey: .rejectedNames) }
    }
}

public struct Billing: Codable, Sendable, Equatable {
    public var engineSeconds: Double
    public var diarizationSeconds: Double
    public var costUSD: Double
    /// The summed cost of the summaries a regenerate replaced.
    public var replacedSummaryCostUSD: Double
    /// The summed cost of every request for speaker names.
    public var namingCostUSD: Double
    /// The summed cost of Tag older meetings requests, billed with the summary purpose.
    public var filingCostUSD: Double

    public init(
        engineSeconds: Double = 0,
        diarizationSeconds: Double = 0,
        costUSD: Double = 0,
        replacedSummaryCostUSD: Double = 0,
        namingCostUSD: Double = 0,
        filingCostUSD: Double = 0
    ) {
        self.engineSeconds = engineSeconds
        self.diarizationSeconds = diarizationSeconds
        self.costUSD = costUSD
        self.replacedSummaryCostUSD = replacedSummaryCostUSD
        self.namingCostUSD = namingCostUSD
        self.filingCostUSD = filingCostUSD
    }

    private enum CodingKeys: String, CodingKey {
        case engineSeconds, diarizationSeconds, costUSD, replacedSummaryCostUSD, namingCostUSD, filingCostUSD
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        engineSeconds = try container.decode(Double.self, forKey: .engineSeconds)
        diarizationSeconds = try container.decode(Double.self, forKey: .diarizationSeconds)
        costUSD = try container.decode(Double.self, forKey: .costUSD)
        // Absent from files written before summaries could be regenerated.
        replacedSummaryCostUSD = try container.decodeIfPresent(Double.self, forKey: .replacedSummaryCostUSD) ?? 0
        namingCostUSD = try container.decodeIfPresent(Double.self, forKey: .namingCostUSD) ?? 0
        filingCostUSD = try container.decodeIfPresent(Double.self, forKey: .filingCostUSD) ?? 0
    }

    /// The naming and filing costs only when set, so a meeting without them is written as before.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(engineSeconds, forKey: .engineSeconds)
        try container.encode(diarizationSeconds, forKey: .diarizationSeconds)
        try container.encode(costUSD, forKey: .costUSD)
        try container.encode(replacedSummaryCostUSD, forKey: .replacedSummaryCostUSD)
        if namingCostUSD != 0 { try container.encode(namingCostUSD, forKey: .namingCostUSD) }
        if filingCostUSD != 0 { try container.encode(filingCostUSD, forKey: .filingCostUSD) }
    }
}

/// Seconds the live transcript ran behind the meeting.
public struct DelayStats: Codable, Sendable, Equatable {
    public var median: Double
    public var p90: Double
    public var count: Int

    public init(median: Double, p90: Double, count: Int) {
        self.median = median
        self.p90 = p90
        self.count = count
    }

    /// The median of an even count is the mean of the two middle values; p90 is the nearest rank.
    public init?(samples: [Double]) {
        guard !samples.isEmpty else { return nil }
        let sorted = samples.sorted()
        let middle = sorted.count / 2
        let median = sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
        let rank = Int((0.9 * Double(sorted.count)).rounded(.up))
        self.init(median: median, p90: sorted[rank - 1], count: sorted.count)
    }
}

/// Nil fields were not measured.
public struct MeetingTiming: Codable, Sendable, Equatable {
    public var transcriptDelay: DelayStats?
    public var summaryWaitSeconds: Double?

    public init(transcriptDelay: DelayStats? = nil, summaryWaitSeconds: Double? = nil) {
        self.transcriptDelay = transcriptDelay
        self.summaryWaitSeconds = summaryWaitSeconds
    }
}

/// `meeting.json`.
public struct Meeting: Codable, Sendable, Equatable, Identifiable {
    public static let currentSchema = 1

    public var id: UUID
    public var title: String
    public var startedAt: Date
    public var endedAt: Date?
    /// Excludes paused spans.
    public var durationSeconds: Double
    public var mode: MeetingMode
    public var app: String?
    public var engine: MeetingEngine
    public var userName: String
    public var speakers: [SpeakerLabel]
    public var markers: [Marker]
    public var summary: Summary?
    public var billing: Billing
    public var schema: Int
    /// Set only on a test call.
    public var test: TestCallTag?
    /// Set when the meeting stopped itself after this many seconds without speech.
    public var silenceStopSeconds: Int?
    /// True once the user has named the meeting; false while the title is the app's, the default
    /// or a summary's subject. Nil in files written before titles followed summaries.
    public var titleByUser: Bool?
    /// The offset of the time zone the meeting started in. This and `timing` are nil in files
    /// written before statistics, and left out of `init` so its callers stay as they are.
    public var utcOffsetSeconds: Int?
    public var timing: MeetingTiming?
    /// Project and tags. Nil when nothing is set, so an unfiled meeting is written as before; left
    /// out of `init` like `utcOffsetSeconds`.
    public private(set) var filing: MeetingFiling?

    public init(
        id: UUID = UUID(),
        title: String,
        startedAt: Date,
        endedAt: Date? = nil,
        durationSeconds: Double = 0,
        mode: MeetingMode,
        app: String? = nil,
        engine: MeetingEngine,
        userName: String,
        speakers: [SpeakerLabel] = [],
        markers: [Marker] = [],
        summary: Summary? = nil,
        billing: Billing = Billing(),
        test: TestCallTag? = nil,
        silenceStopSeconds: Int? = nil,
        titleByUser: Bool? = nil
    ) {
        self.id = id
        self.title = title
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.durationSeconds = durationSeconds
        self.mode = mode
        self.app = app
        self.engine = engine
        self.userName = userName
        self.speakers = speakers
        self.markers = markers
        self.summary = summary
        self.billing = billing
        schema = Self.currentSchema
        self.test = test
        self.silenceStopSeconds = silenceStopSeconds
        self.titleByUser = titleByUser
    }

    /// The user's rename: a later summary leaves the title alone.
    public mutating func rename(_ title: String) {
        self.title = title
        titleByUser = true
    }

    /// Puts a summary's subject in the title's name, keeping its date, unless the title is the
    /// user's or a test call's; an older file only while its title is still the default.
    /// Returns whether the title changed.
    @discardableResult
    public mutating func name(after subject: String) -> Bool {
        let subject = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        guard test == nil, !subject.isEmpty,
              titleByUser.map({ !$0 }) ?? MeetingTitle.isDefault(title, app: app)
        else { return false }
        let named = MeetingTitle.named(subject, from: title)
        titleByUser = false
        guard named != title else { return false }
        title = named
        return true
    }

    /// Stores `filing`, or nil when it is empty.
    public mutating func updateFiling(_ filing: MeetingFiling) {
        self.filing = filing.isEmpty ? nil : filing
    }

    /// Transcription, naming, filing, the current summary and every summary it replaced.
    public var totalCostUSD: Double {
        billing.costUSD + billing.replacedSummaryCostUSD + billing.namingCostUSD + billing.filingCostUSD
            + (summary?.costUSD ?? 0)
    }

    /// A candidate for Tag older meetings (R22): ended, summarised, no test call, no project or
    /// tags, and no filing request answered. A project cleared by hand still qualifies.
    public var awaitsFiling: Bool {
        test == nil && endedAt != nil && summary != nil && filing?.asked != true
            && filing?.project == nil && (filing?.tags ?? []).isEmpty
    }
}

/// A meeting with its transcript and notes, as read from its folder.
public struct LoadedMeeting: Codable, Sendable, Equatable {
    public var meeting: Meeting
    public var segments: [Segment]
    public var notes: [Note]

    public init(meeting: Meeting, segments: [Segment] = [], notes: [Note] = []) {
        self.meeting = meeting
        self.segments = segments
        self.notes = notes
    }
}

/// One row of `index.json`.
public struct IndexEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var title: String
    public var startedAt: Date
    public var endedAt: Date?
    public var duration: Double
    public var mode: MeetingMode
    public var app: String?
    public var engine: MeetingEngine
    public var speakerCount: Int
    /// `Meeting.totalCostUSD`.
    public var costUSD: Double
    public var hasSummary: Bool
    public var audioBytes: Int
    /// `SummaryDocument.excerpt(ofSummary:)`, or else the first segment's text.
    public var excerpt: String
    public var test: TestCallTag?
    /// `MeetingFiling.project`.
    public var project: String?
    /// `MeetingFiling.tags`, nil when there are none.
    public var tags: [String]?

    public init(
        id: UUID,
        title: String,
        startedAt: Date,
        endedAt: Date?,
        duration: Double,
        mode: MeetingMode,
        app: String?,
        engine: MeetingEngine,
        speakerCount: Int,
        costUSD: Double,
        hasSummary: Bool,
        audioBytes: Int,
        excerpt: String,
        test: TestCallTag? = nil,
        project: String? = nil,
        tags: [String]? = nil
    ) {
        self.id = id
        self.title = title
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.duration = duration
        self.mode = mode
        self.app = app
        self.engine = engine
        self.speakerCount = speakerCount
        self.costUSD = costUSD
        self.hasSummary = hasSummary
        self.audioBytes = audioBytes
        self.excerpt = excerpt
        self.test = test
        self.project = project
        self.tags = tags
    }
}

/// The one JSON shape of every meeting file: ISO 8601 dates, one line per value.
public enum MeetingCoding {
    public static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    public static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
