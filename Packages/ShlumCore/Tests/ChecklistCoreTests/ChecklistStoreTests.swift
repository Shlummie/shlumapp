import Foundation
import Testing
@testable import ChecklistCore

struct ChecklistStoreTests {
    private let calendar = Zones.honolulu

    private func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("checklist-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func sample() throws -> Checklist {
        var list = Checklist()
        // Fractional seconds must survive the round trip.
        let created = Date(timeIntervalSinceReferenceDate: 783_000_000.123_456)
        let vitamins = try list.add(ChecklistDraft(title: "Vitamins", notes: "With food", due: due(2026, 10, 28, 8), priority: .high, timeFrame: .morning, repeatRule: .daily), now: created)
        // An explicit Whenever on an 18:30 task must survive; it is not re-derived as Night.
        try list.add(ChecklistDraft(title: "Gym", due: due(2026, 10, 28, 18, 30), repeatRule: .weekly([.monday, .wednesday, .friday])), now: created)
        try list.add(ChecklistDraft(title: "Read", due: due(2026, 10, 28), timeFrame: .night, repeatRule: .daily), now: created)
        let plants = try list.add(ChecklistDraft(title: "Plants", due: due(2026, 10, 29), priority: .low, repeatRule: .everyDays(3)), now: created)
        try list.add(ChecklistDraft(title: "Renew passport \u{1F6C2} \"quoted\"", remindersEnabled: false), now: created)
        let once = try list.add(ChecklistDraft(title: "Reply to Sam"), now: created)
        try list.snooze(plants.id, until: created.addingTimeInterval(600.5), now: created)
        try list.complete(vitamins.id, now: created.addingTimeInterval(3600.25), calendar: calendar)
        try list.complete(once.id, now: created.addingTimeInterval(7200), calendar: calendar)
        list.settings = ChecklistSettings(reminderTime: ChecklistTime(hour: 7, minute: 15), remindersEnabled: false, showCompleted: true)
        return list
    }

    @Test func jsonRoundTripIsExact() throws {
        let list = try sample()
        let data = try ChecklistFileStore.encode(list)
        #expect(try ChecklistFileStore.decode(data) == list)
        let text = try #require(String(data: data, encoding: .utf8))
        #expect(text.contains("\"schemaVersion\" : 1"))
        #expect(text.contains("\"kind\" : \"weekly\""))
        #expect(text.contains("\"day\" : \"2026-10-28\""))
        #expect(text.contains("\"reminderTime\" : \"07:15\""))
        #expect(text.contains("\"remindersEnabled\" : false"))
        #expect(text.contains("\"remindersEnabled\" : true"))
        #expect(text.contains("\"showCompleted\" : true"))
        #expect(!text.contains("badgeEnabled"))
        #expect(!text.contains("followUpsEnabled"))
        #expect(text.contains("\"timeFrame\" : \"morning\""))
        #expect(text.contains("\"timeFrame\" : \"whenever\""))
        #expect(text.contains("\"timeFrame\" : \"night\""))
        let decoded = try ChecklistFileStore.decode(data)
        let gym = decoded.tasks.first(where: { $0.title == "Gym" })
        #expect(gym?.timeFrame == .whenever)
    }

    /// A task as written before time frames existed, optionally with an explicit frame.
    private func olderTask(due: String?, timeFrame: String? = nil) -> String {
        let dueJSON = due.map { text -> String in
            let parts = text.split(separator: "T")
            return parts.count == 2 ? "\"due\": {\"day\": \"\(parts[0])\", \"time\": \"\(parts[1])\"}," : "\"due\": {\"day\": \"\(text)\"},"
        } ?? ""
        let frameJSON = timeFrame.map { "\"timeFrame\": \"\($0)\"," } ?? ""
        return """
        {"id": "\(UUID().uuidString)", "title": "A", "notes": "", \(dueJSON) \(frameJSON)
        "priority": "normal", "repeatRule": {"kind": "never"}, "createdAt": 0, "updatedAt": 0}
        """
    }

    @Test func olderTasksGetATimeFrameFromTheirDueTime() throws {
        let cases: [(task: String, frame: ChecklistTimeFrame)] = [
            (olderTask(due: "2026-10-28T08:00"), .morning),
            (olderTask(due: "2026-10-28T10:59"), .morning),
            (olderTask(due: "2026-10-28T11:00"), .midday),
            (olderTask(due: "2026-10-28T16:59"), .midday),
            (olderTask(due: "2026-10-28T17:00"), .night),
            (olderTask(due: "2026-10-28T23:00"), .night),
            (olderTask(due: "2026-10-28"), .whenever),
            (olderTask(due: nil), .whenever),
            // An explicit key always wins.
            (olderTask(due: "2026-10-28T08:00", timeFrame: "night"), .night),
            (olderTask(due: "2026-10-28", timeFrame: "midday"), .midday),
        ]
        let json = "{\"schemaVersion\": 1, \"tasks\": [\(cases.map { $0.task }.joined(separator: ","))]}"
        let list = try ChecklistFileStore.decode(Data(json.utf8))
        let expected = cases.map { $0.frame }
        #expect(list.tasks.map(\.timeFrame) == expected)
        #expect(ChecklistTimeFrame.suggested(for: nil) == .whenever)
    }

    @Test func fileRoundTrip() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ChecklistFileStore(directory: folder)
        #expect(!store.fileExists)
        #expect(try store.load() == Checklist())
        let list = try sample()
        try store.save(list)
        #expect(try store.load() == list)
        var changed = list
        changed.settings.showCompleted = false
        try store.save(changed)
        #expect(try store.load() == changed)
        // Atomic writes leave only the one file behind.
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == [ChecklistFileStore.fileName])
    }

    @Test(arguments: ["", "{ not json", "{\"schemaVersion\": 1, \"tasks\": [{\"title\": 4}]}", "{\"tasks\": []}", "[1, 2, 3]"])
    func corruptFilesRaiseAnErrorAndAreLeftUntouched(contents: String) throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ChecklistFileStore(directory: folder)
        let bytes = Data(contents.utf8)
        try bytes.write(to: store.fileURL)
        #expect {
            try store.load()
        } throws: { error in
            guard case ChecklistStoreError.corrupt(let file, _) = error else { return false }
            return file == ChecklistFileStore.fileName
        }
        #expect(try Data(contentsOf: store.fileURL) == bytes)
    }

    @Test func aTruncatedFileIsCorrupt() throws {
        let data = try ChecklistFileStore.encode(try sample())
        #expect {
            try ChecklistFileStore.decode(data.prefix(data.count / 2))
        } throws: { error in
            if case ChecklistStoreError.corrupt = error { return true }
            return false
        }
    }

    @Test func anImpossibleDayIsCorrupt() throws {
        let json = """
        {"schemaVersion": 1, "tasks": [{"id": "6F9619FF-8B86-D011-B42D-00C04FC964FF", "title": "A", "notes": "",
        "due": {"day": "2026-02-30"}, "priority": "normal", "repeatRule": {"kind": "never"}, "createdAt": 0, "updatedAt": 0}]}
        """
        #expect(throws: ChecklistStoreError.self) { try ChecklistFileStore.decode(Data(json.utf8)) }
    }

    @Test func aNewerFormatIsRefusedWithoutTouchingIt() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ChecklistFileStore(directory: folder)
        let bytes = Data("{\"schemaVersion\": 2, \"tasks\": [], \"future\": true}".utf8)
        try bytes.write(to: store.fileURL)
        #expect(throws: ChecklistStoreError.newerVersion(found: 2, supported: 1)) { try store.load() }
        #expect(try Data(contentsOf: store.fileURL) == bytes)
    }

    @Test func olderFilesWithoutOptionalSectionsLoadWithDefaults() throws {
        let list = try ChecklistFileStore.decode(Data("{\"schemaVersion\": 1, \"tasks\": [], \"settings\": {}}".utf8))
        #expect(list.history.isEmpty)
        #expect(list.settings == ChecklistSettings())
        #expect(list.settings.remindersEnabled)
        #expect(!list.settings.showCompleted)

        // Written by earlier versions: no per-task switch, no showCompleted, and the retired
        // badgeEnabled/followUpsEnabled keys, which are ignored and dropped on the next save.
        let json = """
        {"schemaVersion": 1, "settings": {"reminderTime": "07:15", "badgeEnabled": false, "remindersEnabled": false, "followUpsEnabled": false},
        "tasks": [{"id": "6F9619FF-8B86-D011-B42D-00C04FC964FF", "title": "A", "notes": "",
        "due": {"day": "2026-10-28"}, "priority": "normal", "repeatRule": {"kind": "never"}, "createdAt": 0, "updatedAt": 0}]}
        """
        let older = try ChecklistFileStore.decode(Data(json.utf8))
        #expect(older.settings == ChecklistSettings(reminderTime: ChecklistTime(hour: 7, minute: 15), remindersEnabled: false, showCompleted: false))
        #expect(older.tasks.map(\.remindersEnabled) == [true])
        #expect(older.tasks.first?.due == ChecklistDue(day: ChecklistDay(year: 2026, month: 10, day: 28)))
        let savedData = try ChecklistFileStore.encode(older)
        let saved = try #require(String(data: savedData, encoding: .utf8))
        #expect(!saved.contains("badgeEnabled"))
        #expect(!saved.contains("followUpsEnabled"))
    }

    @Test func movingAnUnreadableFileAsideKeepsItsBytes() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ChecklistFileStore(directory: folder)
        let bytes = Data("garbage".utf8)
        try bytes.write(to: store.fileURL)
        let now = at(2026, 10, 28, 12)
        let moved = try store.moveAside(now: now)
        #expect(moved.lastPathComponent.hasPrefix("checklist.unreadable-"))
        #expect(try Data(contentsOf: moved) == bytes)
        #expect(!store.fileExists)
        #expect(try store.load() == Checklist())
        // A second unreadable file in the same second gets its own name.
        try bytes.write(to: store.fileURL)
        let second = try store.moveAside(now: now)
        #expect(second != moved)
        #expect(FileManager.default.fileExists(atPath: moved.path))
    }

    @Test func errorsExplainThemselves() {
        let corrupt = ChecklistStoreError.corrupt(file: "checklist.json", reason: "not valid JSON")
        #expect(corrupt.localizedDescription.contains("left as it is"))
        #expect(ChecklistError.repeatNeedsDate.localizedDescription == "A repeating task needs a date.")
    }
}
