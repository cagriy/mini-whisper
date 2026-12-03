import Foundation

/// One entry of the Settings project list: a name the summary may file a meeting under,
/// and an optional one-line hint telling it what belongs there.
public struct MeetingProject: Equatable, Hashable, Sendable {
    public static let maximumHintLength = 200
    public var name: String
    public var hint: String

    public init(name: String, hint: String = "") {
        self.name = name
        self.hint = hint
    }

    static func sanitisedHint(_ raw: String) -> String {
        ProjectName.singleLine(raw, limit: maximumHintLength)
    }
}

extension MeetingProject: Codable {
    enum CodingKeys: String, CodingKey {
        case name, hint
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        hint = try container.decodeIfPresent(String.self, forKey: .hint) ?? ""
    }
}

/// Why a change to the project list was refused.
public enum ProjectListError: Error, Equatable, Sendable {
    /// The name is empty once sanitised.
    case empty
    /// Another project has this name, ignoring case.
    case duplicate
    /// The list already holds `Config.maximumProjects`.
    case full
    /// No project has the given name.
    case missing
}

extension Config {
    public static let maximumProjects = 100

    // Each operation looks names up ignoring case and leaves the config unchanged when it
    // returns an error.
    @discardableResult
    public mutating func addProject(name: String, hint: String) -> ProjectListError? {
        guard let name = ProjectName.sanitised(name) else { return .empty }
        guard projectIndex(name) == nil else { return .duplicate }
        guard meetingProjects.count < Self.maximumProjects else { return .full }
        meetingProjects.append(MeetingProject(name: name, hint: MeetingProject.sanitisedHint(hint)))
        return nil
    }

    @discardableResult
    public mutating func renameProject(_ old: String, to new: String) -> ProjectListError? {
        guard let new = ProjectName.sanitised(new) else { return .empty }
        guard let index = projectIndex(old) else { return .missing }
        if let other = projectIndex(new), other != index { return .duplicate }
        if let defaultName = meetingDefaultProject, ProjectName.same(defaultName, old) {
            meetingDefaultProject = new
        }
        meetingProjects[index].name = new
        return nil
    }

    @discardableResult
    public mutating func setProjectHint(_ name: String, hint: String) -> ProjectListError? {
        guard let index = projectIndex(name) else { return .missing }
        meetingProjects[index].hint = MeetingProject.sanitisedHint(hint)
        return nil
    }

    @discardableResult
    public mutating func removeProject(_ name: String) -> ProjectListError? {
        guard let index = projectIndex(name) else { return .missing }
        if let defaultName = meetingDefaultProject, ProjectName.same(defaultName, name) {
            meetingDefaultProject = nil
        }
        meetingProjects.remove(at: index)
        return nil
    }

    /// `nil` clears the default; a name is stored in the listed spelling.
    @discardableResult
    public mutating func setDefaultProject(_ name: String?) -> ProjectListError? {
        guard let name else {
            meetingDefaultProject = nil
            return nil
        }
        guard let index = projectIndex(name) else { return .missing }
        meetingDefaultProject = meetingProjects[index].name
        return nil
    }

    private func projectIndex(_ name: String) -> Int? {
        meetingProjects.firstIndex { ProjectName.same($0.name, name) }
    }

    /// The `validated()` rules for a hand-edited file: sanitised names and hints, nameless
    /// entries and later duplicates dropped, the list cut to 100, and the default kept only
    /// when it names a listed project, in that project's spelling.
    func validatedProjects() -> (projects: [MeetingProject], defaultProject: String?) {
        var projects: [MeetingProject] = []
        for project in meetingProjects where projects.count < Self.maximumProjects {
            guard let name = ProjectName.sanitised(project.name),
                !projects.contains(where: { ProjectName.same($0.name, name) })
            else { continue }
            projects.append(MeetingProject(name: name, hint: MeetingProject.sanitisedHint(project.hint)))
        }
        let defaultProject = meetingDefaultProject
            .flatMap(ProjectName.sanitised)
            .flatMap { name in projects.first { ProjectName.same($0.name, name) }?.name }
        return (projects, defaultProject)
    }
}
