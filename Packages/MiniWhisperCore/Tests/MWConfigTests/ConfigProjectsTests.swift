import Foundation
import Testing

@testable import MWConfig

@Suite struct ConfigProjectsTests {
    private func decode(_ json: String) throws -> Config {
        try JSONDecoder().decode(Config.self, from: Data(json.utf8))
    }

    private func saved(_ config: Config) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: config.encoded()) as? [String: Any])
    }

    private func config(_ names: String...) -> Config {
        var config = Config()
        config.meetingProjects = names.map { MeetingProject(name: $0) }
        return config
    }

    // MARK: addProject

    @Test func addProjectSanitisesNameAndHint() {
        var config = Config()
        #expect(config.addProject(name: "  Northwind\nrenewal ", hint: "Client\nwork") == nil)
        #expect(config.meetingProjects == [MeetingProject(name: "Northwind renewal", hint: "Client work")])
    }

    @Test func addProjectRefusesEmpty() {
        var config = Config()
        #expect(config.addProject(name: " \n ", hint: "") == .empty)
        #expect(config.meetingProjects.isEmpty)
    }

    @Test func addProjectRefusesDuplicateIgnoringCase() {
        var config = config("Alpha")
        #expect(config.addProject(name: "ALPHA", hint: "x") == .duplicate)
        #expect(config.meetingProjects == [MeetingProject(name: "Alpha")])
    }

    @Test func addProjectRefusesTheHundredAndFirst() {
        var config = Config()
        for index in 1...100 { #expect(config.addProject(name: "P\(index)", hint: "") == nil) }
        #expect(config.addProject(name: "P101", hint: "") == .full)
        #expect(config.meetingProjects.count == 100)
        // A name already listed reads as present, not as a full list.
        #expect(config.addProject(name: "p7", hint: "") == .duplicate)
    }

    // MARK: renameProject

    @Test func renameProjectRenamesAndCarriesTheDefault() {
        var config = config("Alpha", "Beta")
        config.meetingDefaultProject = "Alpha"
        #expect(config.renameProject("alpha", to: " Gamma ") == nil)
        #expect(config.meetingProjects.map(\.name) == ["Gamma", "Beta"])
        #expect(config.meetingDefaultProject == "Gamma")
    }

    @Test func renameProjectKeepsTheHint() {
        var config = Config()
        config.meetingProjects = [MeetingProject(name: "Alpha", hint: "first")]
        #expect(config.renameProject("Alpha", to: "Omega") == nil)
        #expect(config.meetingProjects == [MeetingProject(name: "Omega", hint: "first")])
    }

    @Test func renameProjectMayChangeOnlyTheCase() {
        var config = config("alpha")
        #expect(config.renameProject("alpha", to: "Alpha") == nil)
        #expect(config.meetingProjects.map(\.name) == ["Alpha"])
    }

    @Test func renameProjectRefusesDuplicateUnknownAndEmpty() {
        var config = config("Alpha", "Beta")
        config.meetingDefaultProject = "Alpha"
        #expect(config.renameProject("Alpha", to: "beta") == .duplicate)
        #expect(config.renameProject("Zeta", to: "Omega") == .missing)
        #expect(config.renameProject("Alpha", to: "  ") == .empty)
        #expect(config.meetingProjects.map(\.name) == ["Alpha", "Beta"])
        #expect(config.meetingDefaultProject == "Alpha")
    }

    // MARK: setProjectHint

    @Test func setProjectHintMakesItSingleLineAndCutsIt() {
        var config = config("Alpha")
        #expect(config.setProjectHint("ALPHA", hint: "line one\nline two") == nil)
        #expect(config.meetingProjects[0].hint == "line one line two")

        #expect(config.setProjectHint("Alpha", hint: String(repeating: "h", count: 250)) == nil)
        #expect(config.meetingProjects[0].hint.count == 200)
        #expect(MeetingProject.maximumHintLength == 200)
    }

    @Test func setProjectHintRefusesUnknown() {
        var config = config("Alpha")
        #expect(config.setProjectHint("Beta", hint: "x") == .missing)
    }

    // MARK: removeProject

    @Test func removeProjectClearsTheDefaultWhenItWasThatProject() {
        var config = config("Alpha", "Beta")
        config.meetingDefaultProject = "Alpha"
        #expect(config.removeProject("alpha") == nil)
        #expect(config.meetingProjects.map(\.name) == ["Beta"])
        #expect(config.meetingDefaultProject == nil)
    }

    @Test func removeProjectKeepsAnotherDefault() {
        var config = config("Alpha", "Beta")
        config.meetingDefaultProject = "Beta"
        #expect(config.removeProject("Alpha") == nil)
        #expect(config.meetingDefaultProject == "Beta")
    }

    @Test func removeProjectRefusesUnknown() {
        var config = config("Alpha")
        #expect(config.removeProject("Beta") == .missing)
        #expect(config.meetingProjects.count == 1)
    }

    // MARK: setDefaultProject

    @Test func setDefaultProjectUsesTheListedSpelling() {
        var config = config("Alpha")
        #expect(config.setDefaultProject("aLPHA") == nil)
        #expect(config.meetingDefaultProject == "Alpha")
    }

    @Test func setDefaultProjectNilClears() {
        var config = config("Alpha")
        config.meetingDefaultProject = "Alpha"
        #expect(config.setDefaultProject(nil) == nil)
        #expect(config.meetingDefaultProject == nil)
    }

    @Test func setDefaultProjectRefusesUnknown() {
        var config = config("Alpha")
        #expect(config.setDefaultProject("Beta") == .missing)
        #expect(config.meetingDefaultProject == nil)
    }

    // MARK: validated

    @Test func validatedDropsNamelessEntriesAndLaterDuplicates() {
        var config = Config()
        config.meetingProjects = [
            MeetingProject(name: " Alpha ", hint: "first"),
            MeetingProject(name: "\n\t"),
            MeetingProject(name: "ALPHA", hint: "second"),
            MeetingProject(name: "Beta\nTwo"),
        ]
        #expect(config.validated().meetingProjects == [
            MeetingProject(name: "Alpha", hint: "first"),
            MeetingProject(name: "Beta Two"),
        ])
    }

    @Test func validatedCutsTheListAndRepairsValues() {
        var config = Config()
        config.meetingProjects = (1...120).map {
            MeetingProject(name: "P\($0)" + String(repeating: "x", count: 70), hint: "a\nb" + String(repeating: "h", count: 300))
        }
        let projects = config.validated().meetingProjects
        #expect(projects.count == 100)
        #expect(projects.allSatisfy { $0.name.count == 60 && $0.hint.count == 200 })
        #expect(projects[0].hint.hasPrefix("a b"))
    }

    @Test func validatedClearsADefaultThatIsNotListed() {
        var config = config("Alpha")
        config.meetingDefaultProject = "Beta"
        #expect(config.validated().meetingDefaultProject == nil)
    }

    @Test func validatedRewritesTheDefaultToTheListedSpelling() {
        var config = config("Alpha")
        config.meetingDefaultProject = " alpha "
        #expect(config.validated().meetingDefaultProject == "Alpha")
    }

    // MARK: coding

    @Test func fileWithoutTheKeysDecodesEmpty() throws {
        let config = try decode(#"{"hotkey": "cmd+space"}"#)
        #expect(config.meetingProjects == [])
        #expect(config.meetingDefaultProject == nil)
    }

    @Test func fileWithoutTheKeysRoundTripsWithOnlyAnEmptyList() throws {
        let object = try saved(decode(#"{"hotkey": "cmd+space"}"#))
        #expect((object["meeting_projects"] as? [Any])?.isEmpty == true)
        #expect(!object.keys.contains("meeting_default_project"))
    }

    @Test func malformedProjectsFallBackToEmpty() throws {
        let config = try decode(
            #"{"meeting_projects": "not a list", "meeting_default_project": 7, "hotkey": "cmd+space"}"#
        )
        #expect(config.meetingProjects == [])
        #expect(config.meetingDefaultProject == nil)
        #expect(config.hotkey == "cmd+space")
    }

    @Test func projectsRoundTripAsNameAndHint() throws {
        var config = config("Alpha")
        config.meetingProjects.append(MeetingProject(name: "Beta", hint: "the second"))
        config.meetingDefaultProject = "Beta"

        let object = try saved(config)
        let projects = try #require(object["meeting_projects"] as? [[String: String]])
        #expect(projects == [["name": "Alpha", "hint": ""], ["name": "Beta", "hint": "the second"]])
        #expect(object["meeting_default_project"] as? String == "Beta")

        let decoded = try JSONDecoder().decode(Config.self, from: config.encoded())
        #expect(decoded.meetingProjects == config.meetingProjects)
        #expect(decoded.meetingDefaultProject == "Beta")
    }

    @Test func entryWithoutAHintDecodes() throws {
        let config = try decode(#"{"meeting_projects": [{"name": "Alpha"}]}"#)
        #expect(config.meetingProjects == [MeetingProject(name: "Alpha")])
    }

    @Test func neitherKeyLandsInExtra() throws {
        let config = try decode(
            #"{"meeting_projects": [{"name": "Alpha", "hint": ""}], "meeting_default_project": "Alpha"}"#
        )
        #expect(config.extra["meeting_projects"] == nil)
        #expect(config.extra["meeting_default_project"] == nil)

        let broken = try decode(#"{"meeting_projects": 3, "meeting_default_project": []}"#)
        #expect(broken.extra.isEmpty)
    }
}
