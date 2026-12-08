import Foundation
import ScheduleKit

public extension WidgetCourse {
    static func make(
        name: String, room: String = "", teacher: String = "", startsAt: Date, endsAt: Date,
        index: String = "1-2", calendar: Calendar = .current
    ) -> WidgetCourse {
        func hm(_ d: Date) -> String {
            let c = calendar.dateComponents([.hour, .minute], from: d)
            return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
        }
        let day = calendar.dateComponents([.year, .month, .day], from: startsAt)
        return WidgetCourse(
            name: name, beginTime: hm(startsAt), endTime: hm(endsAt), index: index, teacher: teacher, room: room,
            date: String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0),
            startsAt: startsAt, endsAt: endsAt
        )
    }
}

public extension NextCourses {
    static func make(
        today: [WidgetCourse], tomorrow: [WidgetCourse] = [], next: WidgetCourse? = nil,
        refreshedAt: Date, state: ScheduleDataState = .ready
    ) -> NextCourses {
        NextCourses(state: state, today: today, tomorrow: tomorrow, next: next, nextRefreshAt: nil, refreshedAt: refreshedAt)
    }
}
