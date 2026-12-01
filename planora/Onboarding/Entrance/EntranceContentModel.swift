import SwiftUI

// These value types deliberately have no SwiftData, Codable, storage, or network dependency.
struct EntranceTaskModel: Identifiable {
    let id: Int
    let title: String
    let course: String
    let type: TaskType
    let deadline: String
    let day: Int
    let markIndex: Int
}

struct EntranceCourseModel: Identifiable {
    let id: Int
    let title: String
    let teacher: String
    let progress: Int
}

struct EntranceMessageModel: Identifiable {
    let id: Int
    let title: String
    let sender: String
    let detail: String
}

enum EntranceContentModel {
    static let tasks: [EntranceTaskModel] = [
        .init(id: 0, title: "Comparing Perspectives", course: "Global Perspectives", type: .assignment, deadline: "Sep 24 · 7:30 AM", day: 24, markIndex: 5),
        .init(id: 1, title: "Evaluating Evidence", course: "Global Perspectives", type: .assignment, deadline: "Sep 24 · 9:25 AM", day: 24, markIndex: 2),
        .init(id: 2, title: "Logical Fallacies", course: "Global Perspectives", type: .revision, deadline: "Sep 22 · 3:05 PM", day: 22, markIndex: 1),
        .init(id: 3, title: "Motion Lab Report", course: "Physics", type: .practical, deadline: "Sep 23 · 7:30 AM", day: 23, markIndex: 6),
        .init(id: 4, title: "Measurement & Safety", course: "Chemistry", type: .practical, deadline: "Sep 25 · 10:00 AM", day: 25, markIndex: 3),
        .init(id: 5, title: "Functions Quiz", course: "Mathematics", type: .exam, deadline: "Sep 26 · 1:20 PM", day: 26, markIndex: 0),
        .init(id: 6, title: "描写训练：《雨巷》", course: "Chinese", type: .assignment, deadline: "Sep 21 · 1:00 PM", day: 21, markIndex: 7),
        .init(id: 7, title: "Digital Life · Exam Practice", course: "English", type: .exam, deadline: "Sep 27 · 10:30 AM", day: 27, markIndex: 4),
        .init(id: 8, title: "术语阅读练习", course: "Chinese", type: .revision, deadline: "Sep 25 · 9:25 AM", day: 25, markIndex: 7)
    ]
    static let courses: [EntranceCourseModel] = [
        .init(id: 0, title: "Global Perspectives", teacher: "Marce Steyn", progress: 82),
        .init(id: 1, title: "Physics", teacher: "Raymond Tang", progress: 60),
        .init(id: 2, title: "Chemistry", teacher: "Rehman Naseer", progress: 83),
        .init(id: 3, title: "Mathematics", teacher: "Dr. Bonsu", progress: 100),
        .init(id: 4, title: "English", teacher: "Adam Ridler", progress: 100),
        .init(id: 5, title: "Chinese", teacher: "Avivi Pan", progress: 70)
    ]
    static let messages: [EntranceMessageModel] = [
        .init(id: 0, title: "New Task · Comparing Perspectives", sender: "Marce Steyn", detail: "Due Sep 24 · 7:30 AM"),
        .init(id: 1, title: "Task Updated · Motion Lab Report", sender: "Raymond Tang", detail: "Room changed · Lab 204"),
        .init(id: 2, title: "Feedback · Digital Life", sender: "Adam Ridler", detail: "New feedback is available"),
        .init(id: 3, title: "Discussion · Water and Communities", sender: "Yiqing Wang", detail: "2 new replies"),
        .init(id: 4, title: "Reminder · Functions Quiz", sender: "Dr. Bonsu", detail: "Tomorrow · 1:20 PM"),
        .init(id: 5, title: "New Task · 描写训练：《雨巷》", sender: "Avivi Pan", detail: "Due Friday"),
        .init(id: 6, title: "New Task · Measurement & Safety", sender: "Chemistry", detail: "Due Sep 26")
    ]
    static let progressOrder = [2, 5, 4, 0, 3, 1]
    static let syncCounts: [(String, String)] = [("Courses", "12"), ("New Tasks", "1"),
        ("Updated Tasks", "2"), ("Messages", "1"), ("Timetable", "44"), ("Needs Review", "0")]
}
