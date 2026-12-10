import Foundation
import Testing

import MWGraph

@Suite struct GraphRangeTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()

    private func date(_ iso: String) -> Date {
        try! Date(iso, strategy: .iso8601)
    }

    @Test func rawValuesAreAllTwelveMonthsAndNinetyDays() {
        #expect(GraphRange.all.rawValue == "all")
        #expect(GraphRange.last12Months.rawValue == "12m")
        #expect(GraphRange.last90Days.rawValue == "90d")
        #expect(GraphRange(rawValue: "30d") == nil)
    }

    @Test func allTimeHasNoStart() {
        #expect(GraphRange.all.start(now: date("2027-05-15T13:30:00Z"), calendar: calendar) == nil)
    }

    @Test func ninetyDaysStartsAtLocalMidnightEightyNineDaysBeforeToday() {
        // 15 May (BST) back across the March clock change to 15 February (GMT).
        let start = GraphRange.last90Days.start(now: date("2027-05-15T13:30:00Z"), calendar: calendar)

        #expect(start == date("2027-02-15T00:00:00Z"))
    }

    @Test func ninetyDaysCountsFromTheLocalDayNotTheUTCDay() {
        // 00:30 BST on 10 July is still 9 July in UTC.
        let start = GraphRange.last90Days.start(now: date("2027-07-09T23:30:00Z"), calendar: calendar)

        #expect(start == date("2027-04-11T23:00:00Z"))
    }

    @Test func twelveMonthsStartsAtLocalMidnightTwelveCalendarMonthsBefore() {
        let start = GraphRange.last12Months.start(now: date("2027-07-10T08:00:00Z"), calendar: calendar)

        #expect(start == date("2026-07-09T23:00:00Z"))
    }

    @Test func twelveMonthsFromTheThirtyFirstOfMarchIsTheThirtyFirstOfMarch() {
        let start = GraphRange.last12Months.start(now: date("2027-03-31T09:00:00Z"), calendar: calendar)

        #expect(start == date("2026-03-30T23:00:00Z"))
    }

    @Test func twelveMonthsFromALeapDayIsTheTwentyEighthOfFebruary() {
        let start = GraphRange.last12Months.start(now: date("2028-02-29T12:00:00Z"), calendar: calendar)

        #expect(start == date("2027-02-28T00:00:00Z"))
    }

    @Test func theRecentWindowIsTodayAndTheTwentyNineDaysBefore() {
        let window = GraphRange.recentWindow(now: date("2027-04-10T11:00:00Z"), calendar: calendar)

        #expect(window.lowerBound == date("2027-03-12T00:00:00Z"))
        #expect(window.upperBound == date("2027-04-10T23:00:00Z"))
        #expect(window.contains(date("2027-03-12T00:00:00Z")))
        #expect(!window.contains(date("2027-03-11T23:59:59Z")))
        #expect(window.contains(date("2027-04-10T22:59:59Z")))
        #expect(!window.contains(date("2027-04-10T23:00:00Z")))
    }

    @Test func theEarlierWindowIsTheThirtyDaysBeforeTheRecentOne() {
        let now = date("2027-04-10T11:00:00Z")
        let earlier = GraphRange.earlierWindow(now: now, calendar: calendar)

        #expect(earlier.lowerBound == date("2027-02-10T00:00:00Z"))
        #expect(earlier.upperBound == GraphRange.recentWindow(now: now, calendar: calendar).lowerBound)
        #expect(earlier.contains(date("2027-03-11T23:59:59Z")))
        #expect(!earlier.contains(date("2027-03-12T00:00:00Z")))
        #expect(!earlier.contains(date("2027-02-09T23:59:59Z")))
    }
}
