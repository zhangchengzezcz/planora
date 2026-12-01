import SwiftUI

/// Supporting interfaces. Shared morph objects are drawn separately, never in these page layers.
struct EntranceInterfaceScenes: View {
    let time: Double
    var dark: Double { EntranceTimeline.smooth(time, 1.8, 2.65) * (1 - EntranceTimeline.smooth(time, 7.25, 7.95)) }

    var body: some View {
        ZStack {
            if time < 1.12 { phoneHome.opacity(1 - EntranceTimeline.smooth(time, 0.95, 1.12)) }
            if (0.95..<2.55).contains(time) { courses.opacity(EntranceTimeline.visibility(time, 0.95, 2.55, ramp: 0.19)) }
            if (2.1..<7.6).contains(time) { macChrome.opacity(EntranceTimeline.visibility(time, 2.1, 7.6, ramp: 0.3)) }
            if (2.3..<3.78).contains(time) { messages.opacity(EntranceTimeline.visibility(time, 2.3, 3.78, ramp: 0.22)) }
            if (3.85..<4.9).contains(time) { EntranceCalendar(time: time).opacity(EntranceTimeline.visibility(time, 3.85, 4.9, ramp: 0.2)) }
            if (4.68..<6.1).contains(time) { taskTable.opacity(EntranceTimeline.visibility(time, 4.68, 6.1, ramp: 0.2)) }
            if (5.05..<6.2).contains(time) { inspector.opacity(EntranceTimeline.visibility(time, 5.05, 6.2, ramp: 0.2)) }
            if (6..<6.85).contains(time) { courseContext.opacity(EntranceTimeline.visibility(time, 6, 6.85)) }
            if (6.48..<8.45).contains(time) { syncSupport.opacity(EntranceTimeline.visibility(time, 6.48, 8.45)) }
            if (8.08..<8.7).contains(time) { phoneTasks.opacity(EntranceTimeline.visibility(time, 8.08, 8.7)) }
            if (8.55..<9.6).contains(time) { phoneTask.opacity(EntranceTimeline.visibility(time, 8.55, 9.6, ramp: 0.12)) }
        }
        .foregroundStyle(EntrancePalette.text(dark))
    }

    private var phoneHome: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Hello, Mitty").font(.system(size: 30, weight: .bold))
            HStack {
                homeTile("Today", "sun.max.fill", .orange)
                homeTile("This Week", "calendar", .blue)
            }
            VStack(alignment: .leading, spacing: 18) {
                Text("CURRENT FOCUS").font(.system(size: 11, weight: .bold)).foregroundStyle(.blue)
                Text("Comparing Perspectives").font(.system(size: 22, weight: .bold))
                Text("Global Perspectives").font(.system(size: 14)).foregroundStyle(.secondary)
                Text("Your next milestone starts here.").font(.system(size: 13)).foregroundStyle(.secondary)
                Capsule().fill(.blue.opacity(0.12)).frame(height: 5)
            }.padding(20).background(EntranceSurface())
            Text("Upcoming Tasks").font(.system(size: 17, weight: .bold))
            Text("Motion Lab Report").font(.system(size: 16, weight: .semibold)).padding(20)
                .frame(maxWidth: .infinity, alignment: .leading).background(EntranceSurface())
            Spacer()
        }
        .frame(width: 350, height: 545).position(x: 600, y: 365)
    }

    private func homeTile(_ title: String, _ symbol: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: symbol).foregroundStyle(tint)
            Text(title).font(.system(size: 15, weight: .semibold))
            Text("Your learning, in motion").font(.system(size: 10)).foregroundStyle(.secondary)
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(EntranceSurface(radius: 20))
    }

    private var courses: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Courses").font(.system(size: 32, weight: .bold)).padding(.bottom, 4)
            HStack { Text("Courses").bold(); Spacer(); Text("Timetable").foregroundStyle(.secondary) }
                .font(.system(size: 13)).padding(12).background(.white.opacity(0.75), in: Capsule())
            HStack { Image(systemName: "checkmark.circle.fill").foregroundStyle(.teal); Text("ManageBac Connected") }
                .font(.system(size: 13)).padding(.vertical, 4)
            Color.clear.frame(height: 82)
            ForEach(EntranceContentModel.courses.dropFirst()) { EntranceCourseRow(course: $0) }
        }
        .frame(width: 350).position(x: 600, y: 386)
    }

    private var macChrome: some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(.white.opacity(0.035)).frame(width: 164, height: 650)
            VStack(alignment: .leading, spacing: 25) {
                Text("Planora").font(.system(size: 24, weight: .bold)).padding(.bottom, 12)
                Label("Home", systemImage: "house")
                Label("Tasks", systemImage: "checklist")
                Label("Courses", systemImage: "books.vertical")
                Label("Attendance", systemImage: "calendar.badge.checkmark")
                Label("Messages", systemImage: "envelope")
                Text("PLAN").font(.system(size: 10)).opacity(0.45).padding(.top, 20)
                Label("Today", systemImage: "sun.max")
                Label("This Week", systemImage: "calendar")
                Spacer()
                Label("Mitty", systemImage: "person.crop.circle")
            }
            .font(.system(size: 14, weight: .medium)).padding(22).frame(width: 164, height: 650, alignment: .leading)
            HStack {
                Image(systemName: "sidebar.left"); Image(systemName: "plus")
                Spacer(); Image(systemName: "bell"); Image(systemName: "person.crop.circle")
            }
            .font(.system(size: 16)).padding(.horizontal, 24).frame(width: 1060, height: 46).offset(y: -46)
        }
        .frame(width: 1060, height: 650).position(x: 600, y: 435)
    }

    private var messages: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Messages").font(.system(size: 28, weight: .bold)).padding(.bottom, 25)
            Color.clear.frame(height: 88 + 145 * EntranceTimeline.smooth(time, 3.08, 3.32))
            ForEach(EntranceContentModel.messages.dropFirst()) { EntranceMessageRow(message: $0) }
        }
        .frame(width: 784).position(x: 702, y: 467 - 18 * EntranceTimeline.out(time, 2.65, 2.88)
            + 72 * EntranceTimeline.smooth(time, 3.08, 3.32))
        .scaleEffect(1 - 0.08 * EntranceTimeline.smooth(time, 3.45, 3.95))
    }

    private var taskTable: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Tasks").font(.system(size: 27, weight: .bold)).padding(.bottom, 20)
            HStack(spacing: 22) { Text("In Progress").foregroundStyle(.blue); Text("Completed"); Text("Archived") }
                .font(.system(size: 13, weight: .semibold)).padding(.bottom, 18)
            HStack { Text("Task"); Spacer(); Text("Course"); Spacer(); Text("Deadline") }
                .font(.system(size: 11)).opacity(0.55).padding(.bottom, 10)
            Color.clear.frame(height: 60)
            ForEach(EntranceContentModel.tasks.dropFirst().prefix(6)) { task in
                HStack { Image(systemName: task.type.symbol).foregroundStyle(task.type.tint); Text(task.title); Spacer() }
                    .font(.system(size: 13)).padding(.vertical, 14)
                    .overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.08)).frame(height: 1) }
            }
            Spacer()
        }.frame(width: 490, height: 540).position(x: 510, y: 416)
    }

    private var inspector: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Task Details").font(.system(size: 13)).opacity(0.5).padding(.bottom, 26)
            Text("Comparing Perspectives").font(.system(size: 24, weight: .bold)).padding(.bottom, 12)
            Text("Global Perspectives").font(.system(size: 14)).opacity(0.6).padding(.bottom, 26)
            ForEach(Array([("Type", "Assignment"), ("ManageBac Course", "Global Perspectives"),
                ("Deadline", "Sep 24 · 7:30 AM"), ("Priority", "Medium"), ("Progress", "0%"),
                ("Source", "ManageBac"), ("Reminder", "Not Set")].enumerated()), id: \.offset) { _, item in
                VStack(alignment: .leading, spacing: 7) {
                    Text(item.0).font(.system(size: 11)).opacity(0.5)
                    Text(item.1).font(.system(size: 14, weight: .medium))
                    Rectangle().fill(.white.opacity(0.07)).frame(height: 1).padding(.top, 9)
                }.padding(.bottom, 13)
            }
        }
        .padding(24).frame(width: 320).background(EntranceSurface(darkness: 1, radius: 24))
        .offset(x: 80 * (1 - EntranceTimeline.out(time, 5.08, 5.45)))
        .position(x: 936, y: 433)
    }

    private var courseContext: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("COURSE").font(.system(size: 11, weight: .bold)).opacity(0.5)
            Color.clear.frame(height: 60)
            Text("Marce Steyn").font(.system(size: 17)).opacity(0.6)
            HStack(spacing: 20) { Text("Tasks"); Text("Units"); Text("Learning Progress") }.font(.system(size: 14))
            HStack(spacing: 10) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .rotationEffect(.degrees(max(0, time - 6.45) * 800))
                Text("Sync ManageBac")
            }
            .font(.system(size: 15, weight: .semibold)).padding(16)
            .background(.blue.opacity(0.25), in: Capsule())
            .scaleEffect(EntranceTimeline.press(time, 6.35, 6.48))
        }.frame(width: 620, alignment: .leading).position(x: 680, y: 400)
    }

    private var syncSupport: some View {
        let phone = EntranceTimeline.smooth(time, 7.25, 7.95)
        let rect = EntranceTimeline.mix(CGRect(x: 365, y: 220, width: 540, height: 380),
                                        CGRect(x: 412, y: 85, width: 376, height: 625), phone)
        return ZStack {
            EntranceSurface(darkness: dark, radius: 28 + phone * 12).entranceRect(rect)
            VStack(alignment: .leading, spacing: 18) {
                HStack { Image(systemName: time < 7.2 ? "arrow.triangle.2.circlepath" : "checkmark.circle.fill"); Text("ManageBac") }
                    .font(.system(size: 23, weight: .bold))
                Text(time < 7.2 ? "Syncing your learning space" : "Connected").font(.system(size: 14)).opacity(0.6)
            }.frame(width: rect.width - 64, alignment: .leading).position(x: rect.midX, y: rect.minY + 66)
            VStack(alignment: .leading, spacing: 16) {
                ForEach(Array(["Verify student account", "Read courses · Identify curriculum", "Read tasks · Read messages", "Finish Sync"].enumerated()), id: \.offset) { index, title in
                    HStack { Image(systemName: "checkmark.circle.fill").foregroundStyle(.teal); Text(title) }
                        .font(.system(size: 13))
                        .opacity(EntranceTimeline.out(time, 6.54 + Double(index) * 0.18, 6.66 + Double(index) * 0.18))
                }
            }.frame(width: 430, alignment: .leading).position(x: 630, y: 464)
                .opacity(1 - phone)
            VStack(spacing: 0) {
                ForEach(Array(EntranceContentModel.syncCounts.enumerated()), id: \.offset) { index, item in
                    HStack {
                        Text(item.0).font(.system(size: 15))
                        Spacer()
                        if index != 1 { Text(item.1).font(.system(size: 21, weight: .bold, design: .rounded)) }
                    }
                    .padding(.vertical, 17)
                    .overlay(alignment: .bottom) { Rectangle().fill(.gray.opacity(0.12)).frame(height: 1) }
                    .opacity(EntranceTimeline.out(time, 7.46 + Double(index) * 0.06, 7.58 + Double(index) * 0.06))
                }
            }.frame(width: 302).position(x: 600, y: 489).opacity(phone)
        }
    }

    private var phoneTasks: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Tasks").font(.system(size: 32, weight: .bold))
            HStack { Text("In Progress").foregroundStyle(.blue); Spacer(); Text("Completed").foregroundStyle(.secondary) }
                .font(.system(size: 13, weight: .semibold)).padding(.bottom, 16)
            Color.clear.frame(height: 145)
            ForEach([EntranceContentModel.tasks[3], EntranceContentModel.tasks[5]]) { task in
                HStack(spacing: 14) {
                    EntranceSymbol(name: task.type.symbol, tint: task.type.tint)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(task.title).font(.system(size: 15, weight: .semibold))
                        Text(task.course).font(.system(size: 12)).foregroundStyle(.secondary)
                        Text(task.deadline).font(.system(size: 11)).foregroundStyle(task.type.tint)
                    }
                    Spacer()
                }.padding(16).background(EntranceSurface(radius: 22))
                    .offset(x: 70 * (1 - EntranceTimeline.out(time, 8.16 + Double(task.id) * 0.015, 8.5)))
            }
        }.frame(width: 350).position(x: 600, y: 356)
    }

    private var phoneTask: some View {
        let scroll = 470 * EntranceTimeline.smooth(time, 8.58, 8.98)
        return ZStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("Task Details").font(.system(size: 18, weight: .semibold)).padding(.bottom, 16)
                Color.clear.frame(height: 118)
                ForEach(Array([("Type", "Assignment"), ("ManageBac Course", "Global Perspectives"),
                    ("Deadline", "Sep 24 · 7:30 AM"), ("Planned Date", "Not Set"), ("Priority", "Medium"),
                    ("Source", "ManageBac"), ("Learning Progress", "0%"), ("Subtasks", "Review two sources"),
                    ("Academic Planning", "Unit 1.10"), ("Links & Resources", "Source collection"), ("Notes", "Compare the perspectives")].enumerated()), id: \.offset) { _, item in
                    HStack {
                        Text(item.0).font(.system(size: 12)).foregroundStyle(.secondary)
                        Spacer(); Text(item.1).font(.system(size: 12, weight: .medium))
                    }.padding(.vertical, 16)
                        .overlay(alignment: .bottom) { Rectangle().fill(.gray.opacity(0.13)).frame(height: 1) }
                }
            }
            .padding(22).frame(width: 362).background(EntranceSurface())
            .offset(y: -scroll)
        }
        .frame(width: 380, height: 620, alignment: .top).clipped().position(x: 600, y: 399)
    }
}

struct EntranceCalendar: View {
    let time: Double
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text("Calendar Preview").font(.system(size: 25, weight: .bold))
                Spacer(); Image(systemName: "chevron.left"); Text("Sep 21 – 27"); Image(systemName: "chevron.right")
            }
            HStack(alignment: .top, spacing: 8) {
                ForEach(21...27, id: \.self) { day in
                    VStack(alignment: .leading, spacing: 12) {
                        Text(["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"][day - 21])
                            .font(.system(size: 10, weight: .semibold)).opacity(0.5)
                        if day == 24 { Color.clear.frame(height: 34) }
                        else { Text("\(day)").font(.system(size: 28, weight: .semibold)).frame(height: 34) }
                        ForEach(EntranceContentModel.tasks.filter { $0.day == day && $0.id != 8 }) { task in
                            if task.id == 0 { Color.clear.frame(height: 130) }
                            else {
                                VStack(alignment: .leading, spacing: 9) {
                                    Text(task.title).font(.system(size: 13, weight: .semibold)).lineLimit(3)
                                    Text(task.course).font(.system(size: 10)).opacity(0.6)
                                    Text(task.deadline.components(separatedBy: " · ").last ?? "")
                                        .font(.system(size: 11, weight: .medium)).foregroundStyle(task.type.tint)
                                }.padding(12).frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading)
                                    .background(task.type.tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
                            }
                        }
                        Spacer()
                    }.frame(width: 112)
                }
            }
        }.frame(width: 832, height: 465).position(x: 690, y: 417)
    }
}
