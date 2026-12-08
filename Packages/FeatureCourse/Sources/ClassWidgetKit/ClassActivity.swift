import ActivityKit
import Foundation
import ScheduleKit

public struct ClassActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable, Sendable {
        public var courseId: String
        public var name: String
        public var room: String
        public var teacher: String
        public var beginText: String
        public var endText: String
        public var startsAt: Date
        public var endsAt: Date
        public var followingName: String?
        public var followingStartsAt: Date?

        public init(_ course: WidgetCourse, following: WidgetCourse?) {
            courseId = course.id
            name = course.name
            room = course.room
            teacher = course.teacher
            beginText = course.beginTime
            endText = course.endTime
            startsAt = course.startsAt
            endsAt = course.endsAt
            followingName = following?.name
            followingStartsAt = following?.startsAt
        }

        public func isInClass(at date: Date) -> Bool { startsAt <= date && date < endsAt }
    }

    public init() {}
}

public struct ClassActivityPlan: Equatable, Sendable {
    public var state: ClassActivityAttributes.ContentState
    public var staleDate: Date

    public static func make(
        snapshot: NextCourses, now: Date, leadTime: TimeInterval = 60 * 60, calendar: Calendar = .current
    ) -> ClassActivityPlan? {
        guard snapshot.state == .ready else { return nil }
        let today = snapshot.today.sorted { $0.startsAt < $1.startsAt }
        guard let target = today.first(where: { $0.startsAt <= now && now < $0.endsAt })
            ?? today.first(where: { $0.startsAt > now && $0.startsAt.timeIntervalSince(now) <= leadTime })
        else { return nil }
        let following = today.first { $0.startsAt >= target.endsAt }
        return ClassActivityPlan(
            state: .init(target, following: following),
            staleDate: target.startsAt <= now ? target.endsAt : target.startsAt
        )
    }
}

public struct ClassActivityController: Sendable {
    public static let shared = ClassActivityController()

    public func sync(snapshot: NextCourses, now: Date = .now) async {
        let activities = Activity<ClassActivityAttributes>.activities
        guard let plan = ClassActivityPlan.make(snapshot: snapshot, now: now) else {
            await end(activities)
            return
        }
        let content = ActivityContent(state: plan.state, staleDate: plan.staleDate)
        if let existing = activities.first(where: { $0.content.state.courseId == plan.state.courseId }) {
            await existing.update(content)
            await end(activities.filter { $0.id != existing.id })
            return
        }
        await end(activities)
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        _ = try? Activity.request(attributes: ClassActivityAttributes(), content: content)
    }

    public func endAll() async {
        await end(Activity<ClassActivityAttributes>.activities)
    }

    private func end(_ activities: [Activity<ClassActivityAttributes>]) async {
        for activity in activities { await activity.end(nil, dismissalPolicy: .immediate) }
    }
}
