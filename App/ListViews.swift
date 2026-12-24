import EventKit
import SwiftUI

typealias Report = (() throws -> Void) -> Void

struct TodayView<Bar: View>: View {
    @EnvironmentObject private var store: Store
    let report: Report
    @ViewBuilder let bar: Bar

    var body: some View {
        let today = Calendar.current.startOfDay(for: Date())
        let tomorrow = today.addingDays(1)
        let overdue = store.open.filter { ($0.dueDate ?? tomorrow) < today }
        let now = store.tasks(on: today)
        let later = store.open.filter { ($0.dueDate ?? .distantPast) >= tomorrow }
        let undated = store.open.filter { $0.dueDate == nil }
        let events = store.events.filter { $0.startDate < tomorrow }

        NavigationStack {
            List {
                if !store.canReminders && store.loaded {
                    AccessRow(text: "Sổ Việc cần quyền dùng Lời nhắc để lưu checklist.")
                }
                if !events.isEmpty {
                    Section("Lịch hẹn hôm nay") { ForEach(events, id: \.rowID) { EventRow(event: $0) } }
                }
                section("Quá hạn", overdue, showDay: true)
                section("Việc hôm nay", now)
                section("Sắp tới", later, showDay: true)
                section("Chưa có ngày", undated)
                section("Đã xong hôm nay", store.doneToday)
                if store.loaded && store.canReminders && store.open.isEmpty && events.isEmpty && store.doneToday.isEmpty {
                    Section("Thử nói") {
                        Text("Nhắc tôi gửi báo giá lúc 9 giờ sáng mai")
                        Text("Đặt lịch họp với xưởng 2 giờ chiều thứ ba")
                        Text("Hôm nay tôi có việc gì?")
                    }
                }
            }
            .navigationTitle(today.dayText)
            // Phải gắn vào List: gắn ngoài NavigationStack thì iOS 18 không chừa chỗ, dòng cuối bị che.
            .safeAreaInset(edge: .bottom, spacing: 0) { bar }
            .refreshable { await store.reload() }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ rows: [EKReminder], showDay: Bool = false) -> some View {
        if !rows.isEmpty {
            Section(title) {
                ForEach(rows, id: \.calendarItemIdentifier) { r in
                    TaskRow(reminder: r, showDay: showDay) { report { try store.setDone(r, !r.isCompleted) } }
                        .swipeActions {
                            Button("Xóa", role: .destructive) { report { try store.delete(r) } }
                        }
                }
            }
        }
    }
}

private struct TaskRow: View {
    let reminder: EKReminder
    let showDay: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: reminder.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(reminder.isCompleted ? Color.accentColor : Color.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(reminder.title ?? "")
                        .strikethrough(reminder.isCompleted)
                        .foregroundStyle(reminder.isCompleted ? Color.secondary : Color.primary)
                    if let when { Text(when).font(.subheadline).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(reminder.isCompleted ? "Bấm để bỏ đánh dấu" : "Bấm để đánh dấu xong")
    }

    private var when: String? {
        guard let due = reminder.dueDate else { return nil }
        let time = reminder.dueDateComponents?.hour != nil ? due.timeText : nil
        let parts = [time, showDay ? due.dayText : nil, reminder.hasRecurrenceRules ? "lặp lại" : nil].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}

struct AppointmentsView<Bar: View>: View {
    @EnvironmentObject private var store: Store
    let report: Report
    @ViewBuilder let bar: Bar

    var body: some View {
        let byDay = Dictionary(grouping: store.events) { Calendar.current.startOfDay(for: $0.startDate) }
        NavigationStack {
            List {
                if !store.canCalendar && store.loaded {
                    AccessRow(text: "Sổ Việc cần quyền dùng Lịch để lưu và hiện lịch hẹn.")
                }
                ForEach(byDay.keys.sorted(), id: \.self) { day in
                    Section(day.dayText) {
                        ForEach(byDay[day] ?? [], id: \.rowID) { e in
                            EventRow(event: e)
                                .swipeActions {
                                    if e.calendar?.allowsContentModifications == true {
                                        Button("Xóa", role: .destructive) { report { try store.delete(e) } }
                                    }
                                }
                        }
                    }
                }
                if store.canCalendar && store.events.isEmpty {
                    Text("60 ngày tới chưa có lịch hẹn nào.").foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Lịch hẹn")
            // Phải gắn vào List: gắn ngoài NavigationStack thì iOS 18 không chừa chỗ, dòng cuối bị che.
            .safeAreaInset(edge: .bottom, spacing: 0) { bar }
            .refreshable { await store.reload() }
        }
    }
}

private struct EventRow: View {
    let event: EKEvent

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(event.isAllDay ? "Cả ngày" : event.startDate.timeText)
                .font(.body.monospacedDigit())
                .frame(width: 72, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title ?? "")
                if let c = event.calendar {
                    Text("\(c.title), \(c.source?.title ?? "")").font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct AccessRow: View {
    let text: String
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text)
            Button("Mở cài đặt quyền") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
        }
    }
}

extension EKEvent {
    /// Các lần lặp của cùng một lịch có chung mã, nên ghép thêm giờ bắt đầu.
    var rowID: String { "\(calendarItemIdentifier)-\(startDate.timeIntervalSince1970)" }
}
