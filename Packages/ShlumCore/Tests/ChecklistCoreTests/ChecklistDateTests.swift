import Foundation
import Testing
@testable import ChecklistCore

struct ChecklistDayTests {
    @Test func dayNumbersRoundTripAcrossCenturies() {
        for number in stride(from: -800_000, through: 800_000, by: 997) {
            #expect(ChecklistDay(dayNumber: number).dayNumber == number)
        }
        #expect(ChecklistDay(dayNumber: 0) == day(1970, 1, 1))
    }

    @Test func weekdaysMatchTheCalendar() {
        #expect(day(2026, 10, 28).weekday == .wednesday)
        #expect(day(1970, 1, 1).weekday == .thursday)
        #expect(day(2000, 2, 29).weekday == .tuesday)
        for offset in 0..<400 {
            let checked = day(2026, 1, 1).adding(days: offset)
            let date = checked.date(at: ChecklistTime(hour: 12, minute: 0), in: Zones.honolulu)
            #expect(checked.weekday.rawValue == Zones.honolulu.component(.weekday, from: date))
        }
    }

    @Test func addingDaysCrossesMonthAndYearBoundaries() {
        #expect(day(2026, 10, 31).adding(days: 1) == day(2026, 11, 1))
        #expect(day(2026, 12, 31).adding(days: 1) == day(2027, 1, 1))
        #expect(day(2028, 2, 28).adding(days: 1) == day(2028, 2, 29))
        #expect(day(2027, 2, 28).adding(days: 1) == day(2027, 3, 1))
        #expect(day(2027, 1, 1).adding(days: -1) == day(2026, 12, 31))
        #expect(day(2026, 1, 1).days(until: day(2027, 1, 1)) == 365)
        #expect(day(2028, 1, 1).days(until: day(2029, 1, 1)) == 366)
    }

    @Test func outOfRangeComponentsNormalize() {
        #expect(day(2026, 2, 30) == day(2026, 3, 2))
        #expect(day(2026, 13, 1) == day(2027, 1, 1))
        #expect(day(2026, 0, 1) == day(2025, 12, 1))
    }

    @Test func textFormRoundTripsAndRejectsImpossibleDates() {
        #expect(day(2026, 3, 8).description == "2026-03-08")
        #expect(ChecklistDay("2026-03-08") == day(2026, 3, 8))
        #expect(ChecklistDay("2026-02-30") == nil)
        #expect(ChecklistDay("2026-13-01") == nil)
        #expect(ChecklistDay("yesterday") == nil)
        #expect(ChecklistTime(hour: 7, minute: 5).description == "07:05")
        #expect(ChecklistTime("18:30") == ChecklistTime(hour: 18, minute: 30))
        #expect(ChecklistTime("24:00") == nil)
        #expect(ChecklistTime(hour: 30, minute: -4) == ChecklistTime(hour: 23, minute: 0))
    }

    @Test func dayFromDateUsesTheCalendarsTimeZone() {
        // 2026-10-29 03:00 UTC is still October 28 in Honolulu.
        let instant = at(2026, 10, 29, 3, in: Zones.utc)
        #expect(ChecklistDay(instant, calendar: Zones.utc) == day(2026, 10, 29))
        #expect(ChecklistDay(instant, calendar: Zones.honolulu) == day(2026, 10, 28))
    }
}

struct ChecklistDaylightSavingTests {
    @Test func dailyEightAMStaysAtEightAcrossSpringForward() {
        let eight = ChecklistTime(hour: 8, minute: 0)
        // US daylight saving starts Sunday 2026-03-08. Honolulu does not observe it.
        let nySaturday = day(2026, 3, 7).date(at: eight, in: Zones.newYork)
        let nySunday = day(2026, 3, 8).date(at: eight, in: Zones.newYork)
        let hawaiiSaturday = day(2026, 3, 7).date(at: eight, in: Zones.honolulu)
        let hawaiiSunday = day(2026, 3, 8).date(at: eight, in: Zones.honolulu)
        #expect(nySunday.timeIntervalSince(nySaturday) == 23 * 3600)
        #expect(hawaiiSunday.timeIntervalSince(hawaiiSaturday) == 24 * 3600)
        #expect(nySunday == at(2026, 3, 8, 12, in: Zones.utc))
        #expect(nySaturday == at(2026, 3, 7, 13, in: Zones.utc))
        #expect(hawaiiSunday == at(2026, 3, 8, 18, in: Zones.utc))
    }

    @Test func dailyEightAMStaysAtEightAcrossFallBack() {
        let eight = ChecklistTime(hour: 8, minute: 0)
        let ny = day(2026, 11, 1).date(at: eight, in: Zones.newYork).timeIntervalSince(day(2026, 10, 31).date(at: eight, in: Zones.newYork))
        let hawaii = day(2026, 11, 1).date(at: eight, in: Zones.honolulu).timeIntervalSince(day(2026, 10, 31).date(at: eight, in: Zones.honolulu))
        #expect(ny == 25 * 3600)
        #expect(hawaii == 24 * 3600)
    }

    @Test func completingADailyTaskOverTheJumpKeepsTheWallClockTime() throws {
        var (list, id) = try checklist(with: ChecklistDraft(title: "Vitamins", due: due(2026, 3, 7, 8), repeatRule: .daily))
        try list.complete(id, now: at(2026, 3, 7, 9, in: Zones.newYork), calendar: Zones.newYork)
        let next = try #require(list.task(id)?.due)
        #expect(next == due(2026, 3, 8, 8))
        #expect(next.date(in: Zones.newYork) == at(2026, 3, 8, 12, in: Zones.utc))
        #expect(next.date(in: Zones.honolulu) == at(2026, 3, 8, 18, in: Zones.utc))
    }

    @Test func aTimeSkippedBySpringForwardResolvesInsideThatDay() {
        // 02:30 does not exist in New York on 2026-03-08.
        let resolved = day(2026, 3, 8).date(at: ChecklistTime(hour: 2, minute: 30), in: Zones.newYork)
        #expect(ChecklistDay(resolved, calendar: Zones.newYork) == day(2026, 3, 8))
        #expect(Zones.newYork.component(.hour, from: resolved) == 3)
        // Honolulu has no gap.
        let honolulu = day(2026, 3, 8).date(at: ChecklistTime(hour: 2, minute: 30), in: Zones.honolulu)
        #expect(ChecklistTime(honolulu, calendar: Zones.honolulu) == ChecklistTime(hour: 2, minute: 30))
    }
}

struct ChecklistRepeatRuleTests {
    private let mwf: ChecklistRepeat = .weekly([.monday, .wednesday, .friday])

    @Test func weeklyRuleWalksChosenWeekdays() {
        // 2026-10-26 is a Monday.
        #expect(mwf.nextDay(after: day(2026, 10, 26)) == day(2026, 10, 28))
        #expect(mwf.nextDay(after: day(2026, 10, 28)) == day(2026, 10, 30))
        #expect(mwf.nextDay(after: day(2026, 10, 30)) == day(2026, 11, 2))
        #expect(mwf.nextDay(after: day(2026, 10, 27)) == day(2026, 10, 28))
        #expect(ChecklistRepeat.weekly([.sunday]).nextDay(after: day(2026, 12, 27)) == day(2027, 1, 3))
        #expect(ChecklistRepeat.weekly([.tuesday]).nextDay(after: day(2026, 10, 27)) == day(2026, 11, 3))
        #expect(ChecklistRepeat.weekly([]).nextDay(after: day(2026, 10, 27)) == nil)
    }

    @Test func everyNDaysCrossesMonthYearAndLeapBoundaries() {
        #expect(ChecklistRepeat.everyDays(3).nextDay(after: day(2026, 10, 30)) == day(2026, 11, 2))
        #expect(ChecklistRepeat.everyDays(3).nextDay(after: day(2026, 12, 30)) == day(2027, 1, 2))
        #expect(ChecklistRepeat.everyDays(2).nextDay(after: day(2028, 2, 27)) == day(2028, 2, 29))
        #expect(ChecklistRepeat.everyDays(2).nextDay(after: day(2027, 2, 27)) == day(2027, 3, 1))
        #expect(ChecklistRepeat.daily.nextDay(after: day(2026, 12, 31)) == day(2027, 1, 1))
        #expect(ChecklistRepeat.everyDays(0).nextDay(after: day(2026, 1, 1)) == nil)
        #expect(ChecklistRepeat.never.nextDay(after: day(2026, 1, 1)) == nil)
    }

    @Test func longUnopenedEveryNDaysStaysOnItsCycle() throws {
        let now = at(2026, 10, 28, 10)
        let next = try #require(Checklist.nextOccurrence(after: due(2020, 1, 1), rule: .everyDays(5), now: now, calendar: Zones.honolulu))
        let today = day(2026, 10, 28)
        #expect(next.day >= today)
        #expect(next.day.days(until: today) > -5)
        #expect(day(2020, 1, 1).days(until: next.day) % 5 == 0)
    }

    @Test func longUnopenedWeeklyLandsOnTheFirstChosenDayFromToday() throws {
        // Wednesday 2026-10-28 at 19:00, after the 18:30 occurrence: next is Friday.
        let next = try #require(Checklist.nextOccurrence(after: due(2023, 6, 5, 18, 30), rule: mwf, now: at(2026, 10, 28, 19), calendar: Zones.honolulu))
        #expect(next == due(2026, 10, 30, 18, 30))
        let earlier = try #require(Checklist.nextOccurrence(after: due(2023, 6, 5, 18, 30), rule: mwf, now: at(2026, 10, 28, 18), calendar: Zones.honolulu))
        #expect(earlier == due(2026, 10, 28, 18, 30))
    }
}
