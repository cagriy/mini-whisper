import Foundation
import MWConfig

/// A meeting's project and tags, and the rules every hand edit, summary and Settings sweep
/// applies to them (design §5 Data model).
public struct MeetingFiling: Sendable, Equatable {
    public static let maximumTags = 12
    /// The most tags one summary writes.
    public static let maximumModelTags = 5
    static let declinedLimit = 20
    static let removedLimit = 50

    /// The assigned project's name.
    public private(set) var project: String?
    /// The user set or cleared the project; a summary leaves it alone.
    public private(set) var projectByUser: Bool
    /// The summary's new-project suggestion, shown until accepted or dismissed.
    public private(set) var suggestedProject: String?
    /// Suggestions dismissed on this meeting, never offered here again; the latest 20.
    public private(set) var declinedProjects: [String]
    /// The tags shown: the model's in reply order, then the user's.
    public private(set) var tags: [String]
    /// The subset of `tags` the user added.
    public private(set) var tagsAdded: [String]
    /// Tags the user removed, never re-added by a summary; the latest 50.
    public private(set) var tagsRemoved: [String]
    /// A filing request was answered for this meeting, by a summary or by Tag older meetings,
    /// even when its block stored nothing.
    public private(set) var asked: Bool

    public init(
        project: String? = nil,
        projectByUser: Bool = false,
        suggestedProject: String? = nil,
        declinedProjects: [String] = [],
        tags: [String] = [],
        tagsAdded: [String] = [],
        tagsRemoved: [String] = [],
        asked: Bool = false
    ) {
        self.project = project
        self.projectByUser = projectByUser
        self.suggestedProject = suggestedProject
        self.declinedProjects = declinedProjects
        self.tags = tags
        self.tagsAdded = tagsAdded
        self.tagsRemoved = tagsRemoved
        self.asked = asked
    }

    public var isEmpty: Bool {
        project == nil && !projectByUser && suggestedProject == nil && declinedProjects.isEmpty
            && tags.isEmpty && tagsAdded.isEmpty && tagsRemoved.isEmpty && !asked
    }

    public mutating func setProject(_ name: String) {
        project = name
        projectByUser = true
        suggestedProject = nil
    }

    public mutating func clearProject() {
        project = nil
        projectByUser = true
        suggestedProject = nil
    }

    /// Adds `text` through `TagText`; a no-op when refused, present or at 12.
    @discardableResult
    public mutating func addTag(_ text: String) -> Bool {
        guard let tag = TagText.sanitised(text), !tags.contains(tag), tags.count < Self.maximumTags else {
            return false
        }
        tags.append(tag)
        tagsAdded.append(tag)
        tagsRemoved.removeAll { $0 == tag }
        return true
    }

    public mutating func removeTag(_ tag: String) {
        guard tags.contains(tag) else { return }
        tags.removeAll { $0 == tag }
        tagsAdded.removeAll { $0 == tag }
        tagsRemoved.removeAll { $0 == tag }
        tagsRemoved = Array((tagsRemoved + [tag]).suffix(Self.removedLimit))
    }

    /// A summary's filing, already validated: a hand-set or hand-cleared project stays, removed
    /// tags stay out, and hand-added tags follow the model's (R9). Marks the request answered.
    public mutating func adopt(project: String?, tags modelTags: [String], suggestion: String?) {
        asked = true
        if !projectByUser {
            self.project = project
            suggestedProject = suggestion
        }
        var merged: [String] = []
        for tag in modelTags where !tagsRemoved.contains(tag) && !merged.contains(tag) {
            guard merged.count < Self.maximumModelTags else { break }
            merged.append(tag)
        }
        for tag in tagsAdded where !merged.contains(tag) {
            merged.append(tag)
        }
        tags = Array(merged.prefix(Self.maximumTags))
    }

    /// Assigns the suggestion as the user's choice; false when there is none.
    @discardableResult
    public mutating func acceptSuggestion() -> Bool {
        guard let suggestedProject else { return false }
        setProject(suggestedProject)
        return true
    }

    public mutating func dismissSuggestion() {
        guard let suggestedProject else { return }
        declinedProjects.removeAll { ProjectName.same($0, suggestedProject) }
        declinedProjects = Array((declinedProjects + [suggestedProject]).suffix(Self.declinedLimit))
        self.suggestedProject = nil
    }

    /// A Settings rename (`to` a name) or delete (`to: nil`) of `old`. A rename keeps whose choice
    /// it was; a delete hands the project back to the summary. Returns whether anything changed.
    @discardableResult
    public mutating func refile(from old: String, to new: String?) -> Bool {
        guard let project, ProjectName.same(project, old) else { return false }
        if let new {
            self.project = new
        } else {
            self.project = nil
            projectByUser = false
        }
        return true
    }
}

/// Leaves out nil, false and empty values, so a filing holds only what was set.
extension MeetingFiling: Codable {
    enum CodingKeys: String, CodingKey {
        case project, projectByUser, suggestedProject, declinedProjects, tags, tagsAdded, tagsRemoved, asked
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            project: try container.decodeIfPresent(String.self, forKey: .project),
            projectByUser: try container.decodeIfPresent(Bool.self, forKey: .projectByUser) ?? false,
            suggestedProject: try container.decodeIfPresent(String.self, forKey: .suggestedProject),
            declinedProjects: try container.decodeIfPresent([String].self, forKey: .declinedProjects) ?? [],
            tags: try container.decodeIfPresent([String].self, forKey: .tags) ?? [],
            tagsAdded: try container.decodeIfPresent([String].self, forKey: .tagsAdded) ?? [],
            tagsRemoved: try container.decodeIfPresent([String].self, forKey: .tagsRemoved) ?? [],
            asked: try container.decodeIfPresent(Bool.self, forKey: .asked) ?? false
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(project, forKey: .project)
        if projectByUser { try container.encode(true, forKey: .projectByUser) }
        try container.encodeIfPresent(suggestedProject, forKey: .suggestedProject)
        try encodeUnlessEmpty(declinedProjects, .declinedProjects, in: &container)
        try encodeUnlessEmpty(tags, .tags, in: &container)
        try encodeUnlessEmpty(tagsAdded, .tagsAdded, in: &container)
        try encodeUnlessEmpty(tagsRemoved, .tagsRemoved, in: &container)
        if asked { try container.encode(true, forKey: .asked) }
    }

    private func encodeUnlessEmpty(
        _ values: [String], _ key: CodingKeys, in container: inout KeyedEncodingContainer<CodingKeys>
    ) throws {
        if !values.isEmpty { try container.encode(values, forKey: key) }
    }
}
