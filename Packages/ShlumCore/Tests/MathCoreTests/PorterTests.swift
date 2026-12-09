import Foundation
import Testing
@testable import MathCore

/// Edits one member of a JSON object.
private func setting(_ value: JSONValue, _ key: String, _ newValue: JSONValue) -> JSONValue {
    guard case var .object(members) = value else {
        return value
    }

    if let index = members.firstIndex(where: { $0.0 == key }) {
        members[index].1 = newValue
    } else {
        members.append((key, newValue))
    }

    return .object(members)
}

/// Edits every element of an array member of the root object.
private func mapRows(_ root: JSONValue, _ key: String, _ transform: (Int, JSONValue) -> JSONValue) -> JSONValue {
    guard case let .array(rows)? = try? root.member(key) else {
        return root
    }

    return setting(root, key, .array(rows.enumerated().map { transform($0.offset, $0.element) }))
}

private func data(_ value: JSONValue) -> Data { Data(JSONWriter.compact(value).utf8) }

private func exportJSON(_ h: Harness) throws -> JSONValue {
    try JSONParser.parse(ProgressPorter.export(store: h.store, settings: h.settings, now: h.clock.utcNow, appVersion: "1.0.0"))
}

@Suite struct ProgressPorterTests {
    @Test func exportThenImportReproducesProgress() throws {
        let source = try Harness()
        source.settings.current.window = WindowPlacement(x: 1, y: 2, width: 3, height: 4, isMaximized: false)
        try source.answer(try source.service.startOrResumeDaily(), 20)
        try source.answer(try source.service.startEndless(.fixed(4)), 12)
        let file = try ProgressPorter.export(store: source.store, settings: source.settings, now: source.clock.utcNow, appVersion: "1.0.0")
        let sourceDashboard = try source.service.getDashboard(.all)

        let json = try JSONParser.parse(file)
        #expect(try json.string("format") == "mentalmather-progress")
        #expect(try json.integer("version", range: int32Range) == 1)
        #expect(try json.member("settings")?.member("window") == .null)

        let target = try Harness(clock: FakeClock(utcNow: utc(2026, 4, 1)))
        let result = try ProgressPorter.import(file, store: target.store, settings: target.settings, now: target.clock.utcNow)
        #expect(result.isValid, "\(result.error ?? "")")
        #expect(result.attempts == 32)
        #expect(result.sessions == 2)

        let imported = try target.restarted()
        imported.clock.utcNow = source.clock.utcNow
        imported.clock.today = source.clock.today
        #expect(try target.store.getAttemptsSince(nil).count == 32)
        let importedDashboard = try imported.service.getDashboard(.all)
        #expect(importedDashboard.answered == sourceDashboard.answered)
        #expect(importedDashboard.correct == sourceDashboard.correct)
        #expect(importedDashboard.currentStreak == sourceDashboard.currentStreak)
        #expect(try imported.service.getDailyStatus().state == .completed)
        #expect(try target.store.progressSnapshot().attempts == source.store.attempts)
        #expect(try target.store.progressSnapshot().sessions.count == 2)
        #expect(try target.store.getLevelProgress() == source.store.getLevelProgress())
    }

    @Test func importKeepsTheCurrentWindowAndNormalizesSettings() throws {
        let source = try Harness()
        source.settings.current.dailyQuestionCount = 40
        source.settings.current.theme = .dark
        var file = try exportJSON(source)
        file = setting(file, "settings", setting(try #require(try file.member("settings")), "dailyQuestionCount", .int(17)))

        let target = try Harness()
        let window = WindowPlacement(x: 10, y: 20, width: 1180, height: 800, isMaximized: true)
        target.settings.current.window = window
        #expect(try ProgressPorter.import(data(file), store: target.store, settings: target.settings, now: target.clock.utcNow).isValid)
        #expect(target.settings.current.window == window)
        #expect(target.settings.current.theme == .dark)
        #expect(target.settings.current.dailyQuestionCount == 20)
    }

    @Test func tamperedFileIsRejectedAndChangesNothing() throws {
        let source = try Harness()
        try source.answer(try source.service.startOrResumeDaily(), 5)
        let json = try exportJSON(source)
        let tampered = mapRows(json, "attempts") { index, row in
            guard index == 0, let expected = try? row.integer("expected", range: int64Range) else {
                return row
            }

            return setting(row, "expected", .int(expected + 1))
        }

        let target = try Harness()
        try target.answer(try target.service.startEndless(.fixed(2)), 3)

        let result = try ProgressPorter.import(data(tampered), store: target.store, settings: target.settings, now: target.clock.utcNow)
        #expect(!result.isValid)
        #expect(result.error == ImportResult.invalidMessage)
        #expect(try target.store.getAttemptsSince(nil).count == 3)

        let otherFormat = Data(#"{"format":"something-else","version":1}"#.utf8)
        #expect(!(try ProgressPorter.import(otherFormat, store: target.store, settings: target.settings, now: target.clock.utcNow).isValid))
        #expect(!(try ProgressPorter.import(Data("not json".utf8), store: target.store, settings: target.settings, now: target.clock.utcNow).isValid))
        #expect(try target.store.getAttemptsSince(nil).count == 3)
    }

    @Test func importStoresTheAppsOwnTextForms() throws {
        let source = try Harness()
        try source.answer(try source.service.startEndless(.fixed(4)), 6)
        let json = mapRows(try exportJSON(source), "attempts") { _, row in
            // Valid JSON that the app itself never writes: other enum casing and UTC times with an offset.
            let at = try! DbText.parseUTC(try! row.string("answeredAtUtc")!)
            let shifted = DbText.utc(at.addingTimeInterval(7_200)).replacingOccurrences(of: "+00:00", with: "+02:00")
            return setting(setting(row, "kind", .string("Multiply")), "answeredAtUtc", .string(shifted))
        }

        let target = try Harness()
        #expect(try ProgressPorter.import(data(json), store: target.store, settings: target.settings, now: target.clock.utcNow).isValid)
        #expect(try target.store.getLevelAttempts(4, beforeUtc: nil, max: 30).count == 6)
        let newest = try #require(try target.store.getRecentAttempts(1).first)
        #expect(newest.problem.kind == .multiply)
        #expect(newest.answeredAtUtc == source.clock.utcNow.addingTimeInterval(-5))
    }

    @Test(arguments: ["daily-config", "index-past-items", "attempt-mode", "null-row", "bad-guid", "duplicate-daily", "missing-section"])
    func inconsistentFileIsRejected(change: String) throws {
        let source = try Harness()
        try source.answer(try source.service.startOrResumeDaily(), 3)
        var json = try exportJSON(source)
        switch change {
        case "daily-config":
            json = mapRows(json, "sessions") { i, row in i == 0 ? setting(row, "configJson", .string("{}")) : row }
        case "index-past-items":
            json = mapRows(json, "sessions") { i, row in i == 0 ? setting(row, "currentIndex", .int(99)) : row }
        case "attempt-mode":
            json = mapRows(json, "attempts") { i, row in i == 0 ? setting(row, "mode", .string("endless")) : row }
        case "null-row":
            json = mapRows(json, "attempts") { i, row in i == 0 ? .null : row }
        case "bad-guid":
            json = mapRows(json, "sessionItems") { i, row in i == 0 ? setting(row, "sessionId", .string("nope")) : row }
        case "duplicate-daily":
            guard case let .array(rows)? = try json.member("sessions"), let first = rows.first else {
                throw TestFailure("No sessions.")
            }

            json = setting(json, "sessions", .array(rows + [setting(first, "id", .string(DbText.id(UUID())))]))
        default:
            json = setting(json, "attempts", .null)
        }

        let target = try Harness()
        let result = try ProgressPorter.import(data(json), store: target.store, settings: target.settings, now: target.clock.utcNow)
        #expect(!result.isValid)
        #expect(try target.store.getAttemptsSince(nil).isEmpty)
    }

    @Test func resetKeepsSettingsAndSeedsLevelOne() throws {
        let h = try Harness()
        h.settings.current.dailyQuestionCount = 40
        try h.answer(try h.service.startEndless(.fixed(2)), 3)

        try ProgressPorter.resetProgress(store: h.store, now: h.clock.utcNow)
        #expect(try h.store.getAttemptsSince(nil).isEmpty)
        #expect(try h.store.getLevelProgress().map(\.level) == [1])
        #expect(try h.settings.load().dailyQuestionCount == 40)
    }

    @Test func importsAWindowsExport() throws {
        let windowsFile = #"""
        {
          "format": "mentalmather-progress",
          "version": 1,
          "exportedAtUtc": "2026-03-02T10:00:00.1234567+00:00",
          "appVersion": "1.2.0",
          "settings": {"theme":"dark","accent":"teal","motion":"system","dailyQuestionCount":30,"autoSubmitCorrect":true,"showNumberPad":false,"autoShowSolution":false,"showResponseTime":true,"soundEnabled":false,"reminderEnabled":true,"reminderTime":"07:30:00","shortcuts":{"StartDaily":"Ctrl\u002BShift\u002BD"},"window":{"x":10,"y":20,"width":1180,"height":800,"isMaximized":false},"lastEndlessConfig":{"adaptive":false,"startLevel":7,"drill":"shortcut","shortcutFilter":"nearRound, powerOfFive"}},
          "levelProgress": [
            {"level": 1, "unlockedAtUtc": "2026-03-01T08:00:00.0000000+00:00", "masteredAtUtc": "2026-03-02T09:00:05.1234567+00:00"},
            {"level": 2, "unlockedAtUtc": "2026-03-02T09:00:05.1234567+00:00", "masteredAtUtc": null}
          ],
          "sessions": [
            {"id": "0F8FAD5B-D9CB-469F-A165-70867728950E", "mode": "endless", "localDate": "2026-03-02", "status": "ended", "startedAtUtc": "2026-03-02T09:00:00.0000000+00:00", "endedAtUtc": "2026-03-02T09:00:05.1234567+00:00", "configJson": "{\"adaptive\":true,\"startLevel\":1,\"drill\":null,\"shortcutFilter\":\"none\"}", "currentIndex": 1, "activeMs": 4000}
          ],
          "sessionItems": [
            {"sessionId": "0f8fad5b-d9cb-469f-a165-70867728950e", "position": 0, "slot": "endless", "problemJson": "{\"kind\":\"multiply\",\"operands\":[40,7],\"level\":1,\"drill\":null,\"shortcuts\":0}"}
          ],
          "attempts": [
            {"sessionId": "0f8fad5b-d9cb-469f-a165-70867728950e", "position": 0, "mode": "endless", "slot": "endless", "kind": "multiply", "operands": "40,7", "problemKey": "M:7x40", "level": 1, "drill": null, "shortcuts": 0, "expected": 280, "given": 280, "givenText": "280", "isCorrect": true, "responseMs": 4000, "errorKind": null, "answeredAtUtc": "2026-03-02T09:00:05.1234567+00:00", "localDate": "2026-03-02"}
          ]
        }
        """#
        let h = try Harness()
        let result = try ProgressPorter.import(Data(windowsFile.utf8), store: h.store, settings: h.settings, now: h.clock.utcNow)
        #expect(result == .ok(sessions: 1, attempts: 1))
        let settings = try h.settings.load()
        #expect(settings.theme == .dark)
        #expect(settings.dailyQuestionCount == 30)
        #expect(settings.reminderTime == TimeOnly(hour: 7, minute: 30))
        #expect(settings.shortcuts["StartDaily"] == "Ctrl+Shift+D")
        #expect(settings.window == nil, "The window placement stays the device's own.")
        #expect(settings.lastEndlessConfig == EndlessConfig(adaptive: false, startLevel: 7, drill: .shortcut, shortcutFilter: [.nearRound, .powerOfFive]))

        let service = try h.restarted().service
        #expect(service.progressionLevel == 2)
        let id = try #require(DbText.parseId("0f8fad5b-d9cb-469f-a165-70867728950e"))
        let summary = try service.getSummary(id)
        #expect(summary.levelUps == [2])
        #expect(summary.endlessConfig == .adaptiveAt(1))
        #expect(DbText.utc(try #require(try h.store.getAttempts(id).first).answeredAtUtc) == "2026-03-02T09:00:05.1234567+00:00")
    }
}

@Suite struct DbTextTests {
    @Test func utcRoundTripsEveryDateExactly() throws {
        let rng = SeededRandomSource(seed: 77)
        for _ in 0..<20_000 {
            let t = 8.0e8 + Double(rng.next(0, 1_000_000_000)) + rng.nextDouble()
            let date = Date(timeIntervalSinceReferenceDate: t)
            #expect(try DbText.parseUTC(DbText.utc(date)) == date)
        }

        let clockNow = SystemClock().utcNow
        #expect(try DbText.parseUTC(DbText.utc(clockNow)) == clockNow)
    }

    @Test func utcUsesTheDotNetRoundTripForm() throws {
        #expect(DbText.utc(utc(2026, 3, 2, 9, 0, 0)) == "2026-03-02T09:00:00.0000000+00:00")
        #expect(DbText.utc(utc(1999, 12, 31, 23, 59, 59)) == "1999-12-31T23:59:59.0000000+00:00")
        #expect(try DbText.parseUTC("2026-03-02T11:00:00+02:00") == utc(2026, 3, 2, 9, 0, 0))
        #expect(try DbText.parseUTC("2026-03-02T09:00:00Z") == utc(2026, 3, 2, 9, 0, 0))
        #expect(try DbText.parseUTC("2026-03-02T09:00:00") == utc(2026, 3, 2, 9, 0, 0))
        #expect(throws: DbFormatError.self) { try DbText.parseUTC("2026-02-30T09:00:00Z") }
    }

    @Test func enumsIdsDatesAndProblemsUseTheStoredText() throws {
        #expect(DbText.enumText(DrillKind.carryAddition) == "carryAddition")
        #expect(try DbText.parseEnum("SumOfProducts", as: ProblemKind.self) == .sumOfProducts)
        #expect(try DbText.parseEnum("1", as: SessionMode.self) == .endless)
        #expect(throws: DbFormatError.self) { try DbText.parseEnum("weekly", as: SessionMode.self) }
        let id = UUID()
        #expect(DbText.id(id) == id.uuidString.lowercased())
        #expect(DbText.parseId(DbText.id(id).replacingOccurrences(of: "-", with: "")) == id)
        #expect(DbText.parseId("{\(DbText.id(id))}") == id)
        #expect(try DbText.parseDate("2026-03-02") == DateOnly(year: 2026, month: 3, day: 2))
        #expect(throws: DbFormatError.self) { try DbText.parseDate("2026-3-2") }
        #expect(try DbText.parseOperands("47,36") == [47, 36])
        #expect(throws: DbFormatError.self) { try DbText.parseOperands("47,-36") }

        let problem = Problem.multiply(47, 36, level: 9)
        let json = DbText.problemJSON(problem)
        #expect(json == #"{"kind":"multiply","operands":[47,36],"level":9,"drill":null,"shortcuts":0}"#)
        #expect(try DbText.parseProblemJSON(json) == problem)
        #expect(throws: DbFormatError.self) { try DbText.parseProblemJSON(#"{"kind":"multiply","operands":[47],"level":9}"#) }
        #expect(throws: DbFormatError.self) { try DbText.parseProblemJSON(#"{"kind":"add","operands":[1,2],"level":21}"#) }
    }

    @Test func dateOnlyMatchesDotNetDayNumbers() {
        #expect(DateOnly(year: 1, month: 1, day: 1).dayNumber == 0)
        #expect(DateOnly(year: 1970, month: 1, day: 1).dayNumber == 719_162)
        #expect(DateOnly(year: 2001, month: 1, day: 1).dayNumber == 730_485)
        #expect(DateOnly(dayNumber: DateOnly(year: 2024, month: 2, day: 29).dayNumber) == DateOnly(year: 2024, month: 2, day: 29))
        #expect(DateOnly(year: 2026, month: 3, day: 16).dayOfWeek == 1)
        #expect(DateOnly(year: 2026, month: 3, day: 2).addingDays(30).iso == "2026-04-01")
    }
}

@Suite struct SettingsJsonTests {
    @Test func settingsRoundTripAndBadJsonGivesNil() throws {
        #expect(AppSettings().dailyQuestionCount == 20)
        var custom = AppSettings()
        custom.theme = .dark
        custom.accent = .teal
        custom.dailyQuestionCount = 30
        custom.reminderTime = TimeOnly(hour: 7, minute: 30)
        custom.shortcuts = ["StartDaily": "Ctrl+Shift+D"]
        custom.window = WindowPlacement(x: 10, y: 20, width: 1180, height: 800, isMaximized: false)
        custom.lastEndlessConfig = EndlessConfig(adaptive: false, startLevel: 7, drill: .shortcut, shortcutFilter: .nearRound)

        let loaded = try #require(AppSettings.parse(json: custom.json()))
        #expect(loaded == custom)
        #expect(AppSettings.parse(json: "{not json") == nil)
        #expect(AppSettings.parse(json: "null") == AppSettings())
    }

    @Test func settingsJsonMatchesTheWindowsApp() {
        #expect(AppSettings().json() == #"{"theme":"system","accent":"indigo","motion":"system","dailyQuestionCount":20,"autoSubmitCorrect":true,"showNumberPad":true,"autoShowSolution":false,"showResponseTime":false,"soundEnabled":false,"reminderEnabled":false,"reminderTime":"19:00:00","shortcuts":{},"window":null,"lastEndlessConfig":null}"#)
        #expect(SessionConfigJson.endless(.adaptiveAt(3)) == #"{"adaptive":true,"startLevel":3,"drill":null,"shortcutFilter":"none"}"#)
        #expect(SessionConfigJson.endless(EndlessConfig(adaptive: false, startLevel: 7, drill: .shortcut, shortcutFilter: [.eleven, .nearRound]))
            == #"{"adaptive":false,"startLevel":7,"drill":"shortcut","shortcutFilter":"eleven, nearRound"}"#)
        #expect(SessionConfigJson.daily(5) == #"{"progressionLevel":5}"#)
    }

    @Test func normalizationRepairsOutOfRangeValues() throws {
        let json = #"{"theme":7,"dailyQuestionCount":17,"lastEndlessConfig":{"adaptive":true,"startLevel":40,"drill":9,"shortcutFilter":96}}"#
        let settings = try #require(AppSettings.parse(json: json))
        #expect(settings.theme == .system)
        #expect(settings.dailyQuestionCount == 20)
        #expect(settings.lastEndlessConfig == EndlessConfig(adaptive: true, startLevel: 20, drill: nil, shortcutFilter: .nearRound))
        #expect(settings.showNumberPad, "Missing members keep their defaults.")
    }

    @Test func sessionConfigReadsAreLenientAboutJunk() {
        #expect(SessionConfigJson.readProgressionLevel(#"{"progressionLevel":5}"#) == 5)
        #expect(SessionConfigJson.readProgressionLevel("{}") == nil)
        #expect(SessionConfigJson.readProgressionLevel(#"{"progressionLevel":21}"#) == nil)
        #expect(SessionConfigJson.readProgressionLevel("garbage") == nil)
        #expect(SessionConfigJson.readProgressionLevel(nil) == nil)
        #expect(SessionConfigJson.readEndless(#"{"Adaptive":true,"StartLevel":"4","shortcutFilter":"NearRound"}"#)
            == EndlessConfig(adaptive: true, startLevel: 4, drill: nil, shortcutFilter: .nearRound))
        #expect(SessionConfigJson.readEndless(" ") == nil)
    }
}
