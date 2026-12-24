import EventKit
import SwiftUI

typealias Report = (() throws -> Void) -> Void

struct TodayView<Bar: View>: View {
    @EnvironmentObject private var store: Store
    let report: Report
    let toggle: (EKReminder) -> Void
    @ViewBuilder let bar: Bar
    @AppStorage("hideLater") private var hideLater = false
    @AppStorage("hideUndated") private var hideUndated = false
    @AppStorage("hideDone") private var hideDone = false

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
                if store.loaded && store.canReminders {
                    Section { Summary(left: overdue.count + now.count, done: store.doneToday.count,
                                      events: events.count, overdue: overdue.count) }
                }
                if !events.isEmpty {
                    Section("Lịch hẹn hôm nay") { ForEach(events, id: \.rowID) { EventRow(event: $0) } }
                }
                section("Quá hạn", overdue, showDay: true, late: true)
                section("Việc hôm nay", now)
                section("Sắp tới", later, showDay: true, hidden: $hideLater)
                section("Chưa có ngày", undated, hidden: $hideUndated)
                section("Đã xong hôm nay", store.doneToday, hidden: $hideDone)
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
    private func section(_ title: String, _ rows: [EKReminder], showDay: Bool = false, late: Bool = false,
                         hidden: Binding<Bool>? = nil) -> some View {
        if !rows.isEmpty {
            Section {
                if hidden?.wrappedValue != true {
                    ForEach(rows, id: \.calendarItemIdentifier) { r in
                        TaskRow(reminder: r, showDay: showDay, late: late) { toggle(r) }
                            .swipeActions {
                                Button("Xóa", role: .destructive) { report { try store.delete(r) } }
                            }
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                Button(r.isCompleted ? "Chưa xong" : "Xong") { toggle(r) }.tint(.green)
                            }
                    }
                }
            } header: {
                if let hidden {
                    // Nhóm dài gập lại được, để việc hôm nay không bị đẩy xuống xa.
                    Button { withAnimation { hidden.wrappedValue.toggle() } } label: {
                        HStack {
                            Text("\(title) (\(rows.count))")
                            Spacer()
                            Image(systemName: hidden.wrappedValue ? "chevron.right" : "chevron.down")
                        }
                    }
                    .foregroundStyle(.secondary)
                    .accessibilityHint(hidden.wrappedValue ? "Bấm để mở nhóm" : "Bấm để gập nhóm")
                } else {
                    Text(late ? "\(title) (\(rows.count))" : title)
                }
            }
        }
    }
}

/// Một dòng tóm tắt ở đầu trang: còn bao nhiêu việc, đã xong được bao nhiêu.
private struct Summary: View {
    let left: Int
    let done: Int
    let events: Int
    let overdue: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            if left + done > 0 { ProgressView(value: Double(done), total: Double(left + done)) }
            if !detail.isEmpty { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        if left > 0 { return "Còn \(left) việc cần làm hôm nay" }
        return done > 0 ? "Đã xong hết việc đến hạn hôm nay" : "Hôm nay chưa có việc nào đến hạn"
    }

    private var detail: String {
        var parts: [String] = []
        if done > 0 { parts.append("Đã xong \(done)") }
        if overdue > 0 { parts.append("\(overdue) việc quá hạn") }
        if events > 0 { parts.append("\(events) lịch hẹn") }
        return parts.joined(separator: ", ")
    }
}

private struct TaskRow: View {
    let reminder: EKReminder
    let showDay: Bool
    var late = false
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
                        .lineLimit(3)
                    if let when { Text(when).font(.subheadline).foregroundStyle(late ? Color.red : Color.secondary) }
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
            // Chấm màu của lịch, giống trong ứng dụng Lịch, để phân biệt Outlook với iCloud.
            HStack(spacing: 6) {
                Circle().fill(event.calendar.map { Color(cgColor: $0.cgColor) } ?? Color.accentColor)
                    .frame(width: 9, height: 9)
                Text(event.isAllDay ? "Cả ngày" : event.startDate.timeText).font(.body.monospacedDigit())
            }
            .frame(width: 86, alignment: .leading)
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
