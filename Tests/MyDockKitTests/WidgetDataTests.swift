import Foundation
import Testing
@testable import MyDockKit

@Test func waterResetsEachDay() {
    var w = WaterLog()
    let day1 = Date(timeIntervalSince1970: 1_800_000_000)
    w.add(now: day1); w.add(now: day1)
    #expect(w.today(day1) == 2)
    let day2 = day1.addingTimeInterval(86_400)
    #expect(w.today(day2) == 0)
    w.add(now: day2)
    #expect(w.today(day2) == 1)
    w.add(-5, now: day2)
    #expect(w.today(day2) == 0)
}

@Test func pomodoroCycles() {
    var s = PomodoroSettings(); s.roundsBeforeLongBreak = 2
    var p = PomodoroState()
    let t0 = Date(timeIntervalSince1970: 0)
    p.start(now: t0, s)
    #expect(p.remaining(at: t0.addingTimeInterval(60), s) == 24 * 60)
    p.pause(now: t0.addingTimeInterval(120), s)
    #expect(p.remaining(at: t0.addingTimeInterval(999), s) == 23 * 60)
    p.start(now: t0.addingTimeInterval(1000), s)
    #expect(p.remaining(at: t0.addingTimeInterval(1000), s) == 23 * 60)
    p.advance(s); #expect(p.phase == .shortBreak)
    p.advance(s); #expect(p.phase == .work && p.round == 2)
    p.advance(s); #expect(p.phase == .longBreak)
}

@Test func timeProgressAtMidday() {
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
    let noon = cal.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 12))!
    #expect(abs(TimeProgress.day.fraction(at: noon, calendar: cal) - 0.5) < 0.0001)
    #expect(TimeProgress.year.fraction(at: noon, calendar: cal) < 0.01)
}

@Test func goalFractionIsClamped() {
    #expect(ProgressGoal(title: "a", current: 15, target: 10).fraction == 1)
    #expect(ProgressGoal(title: "a", current: 5, target: 0).fraction == 0)
}

@Test func currency() {
    let rates = ["USD": 1, "EUR": 0.5, "JPY": 100]
    #expect(CurrencyMath.convert(10, from: "USD", to: "EUR", rates: rates) == 5)
    #expect(CurrencyMath.convert(100, from: "JPY", to: "EUR", rates: rates) == 0.5)
    #expect(CurrencyMath.convert(1, from: "XXX", to: "EUR", rates: rates) == nil)
}

@Test func rememberKeepsNewestFirst() {
    var list = ["a", "b"]
    WidgetData.remember("b", in: &list)
    WidgetData.remember("c", in: &list, limit: 2)
    #expect(list == ["c", "b"])
}

@Test func widgetDataLoadsFromEmptyJSON() throws {
    let d = try JSONDecoder().decode(WidgetData.self, from: Data("{}".utf8))
    #expect(d.water.goal == 8 && d.clocks.count == 3)
}

@Test func weatherCodes() {
    #expect(WeatherCode.describe(0).symbol == "sun.max.fill")
    #expect(WeatherCode.describe(0, isDay: false).symbol == "moon.stars.fill")
    #expect(WeatherCode.describe(63).text == "Rain")
}
