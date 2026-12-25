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
    @EnvironmentObject private var router: Router

    var body: some View {
        let now = Date()
        let today = Calendar.current.startOfDay(for: now)
        let tomorrow = today.addingDays(1)
        let overdue = store.open.filter { ($0.dueDate ?? tomorrow) < today }
        let tasks = store.tasks(on: today)
        let later = store.open.filter { ($0.dueDate ?? .distantPast) >= tomorrow }
        let undated = store.open.filter { $0.dueDate == nil }
        let events = store.events.filter { $0.startDate < tomorrow }
        let entries = (events.map(Entry.event) + tasks.map(Entry.task)).sorted { $0.sortDate < $1.sortDate }
        let next = entries.first { ($0.time ?? .distantPast) > now }

        NavigationStack {
            List {
                if !store.canReminders && store.loaded {
                    AccessRow(text: "Sổ Việc cần quyền dùng Lời nhắc để lưu checklist.")
                }
                if store.loaded && store.canReminders {
                    Section { Summary(left: overdue.count + tasks.count, done: store.doneToday.count,
                                      events: events.count, overdue: overdue.count, next: next) }
                }
                section("Quá hạn", overdue, showDay: true, late: true)
                ForEach(DayPart.allCases, id: \.self) { part in
                    let rows = entries.filter { $0.part(today) == part }
                    if !rows.isEmpty {
                        Section(part.rawValue) {
                            ForEach(rows) { entry in
                                if entry.id == next?.id { NowLine(now: now) }
                                row(entry, now: now)
                            }
                        }
                    }
                }
                section("Sắp tới", later, showDay: true, hidden: $hideLater)
                section("Chưa có ngày", undated, hidden: $hideUndated)
                section("Đã xong hôm nay", store.doneToday, hidden: $hideDone)
                if store.loaded && store.canReminders && store.open.isEmpty && events.isEmpty && store.doneToday.isEmpty {
                    Section("Bấm micro rồi nói thử") {
                        ForEach(TypeView.examples, id: \.self) { Text($0) }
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
    private func row(_ entry: Entry, now: Date) -> some View {
        switch entry {
        case .task(let r): taskRow(r, showDay: false, late: r.isTimed && (r.dueDate ?? now) < now)
        case .event(let e): EventRow(event: e).opacity(!e.isAllDay && e.endDate < now ? 0.5 : 1)
        }
    }

    private func taskRow(_ r: EKReminder, showDay: Bool, late: Bool) -> some View {
        TaskRow(reminder: r, showDay: showDay, late: late) { toggle(r) }
            .swipeActions {
                Button("Xóa", role: .destructive) { report { try store.delete(r) } }
                if !r.isCompleted && r.canMove {
                    Button("Mai") { move([r], days: 1, "Đã dời sang ngày mai: \(r.title ?? "")") }.tint(.orange)
                }
            }
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                Button(r.isCompleted ? "Chưa xong" : "Xong") { toggle(r) }.tint(.green)
            }
    }

    private func move(_ list: [EKReminder], days: Int, _ message: String) {
        report {
            let undo = try store.move(list, to: Date().addingDays(days))
            withAnimation { router.toast = Toast(text: message, undo: undo) }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ rows: [EKReminder], showDay: Bool = false, late: Bool = false,
                         hidden: Binding<Bool>? = nil) -> some View {
        if !rows.isEmpty {
            Section {
                if hidden?.wrappedValue != true {
                    ForEach(rows, id: \.calendarItemIdentifier) { r in
                        taskRow(r, showDay: showDay, late: late)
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
                    HStack {
                        Text("\(title) (\(rows.count))")
                        Spacer()
                        let movable = rows.filter(\.canMove)
                        if late && !movable.isEmpty {
                            Button("Dời sang hôm nay") {
                                move(movable, days: 0, "Đã dời \(movable.count) việc sang hôm nay")
                            }
                            .font(.subheadline.weight(.semibold))
                            .textCase(nil)
                        }
                    }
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
    let next: Entry?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            if left + done > 0 { ProgressView(value: Double(done), total: Double(left + done)) }
            if let next, let time = next.time {
                Label("Tiếp theo \(time.timeText): \(next.title)", systemImage: "clock")
                    .font(.subheadline).lineLimit(2)
            }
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

/// Một dòng trong ngày: việc và lịch hẹn xếp chung theo giờ.
private enum Entry: Identifiable {
    case event(EKEvent)
    case task(EKReminder)

    var id: String {
        switch self {
        case .event(let e): return e.rowID
        case .task(let r): return r.calendarItemIdentifier
        }
    }

    var title: String {
        switch self {
        case .event(let e): return e.title ?? ""
        case .task(let r): return r.title ?? ""
        }
    }

    /// nil khi không có giờ.
    var time: Date? {
        switch self {
        case .event(let e): return e.isAllDay ? nil : e.startDate
        case .task(let r): return r.isTimed ? r.dueDate : nil
        }
    }

    var sortDate: Date { time ?? .distantPast }

    func part(_ today: Date) -> DayPart {
        // Lịch kéo dài từ hôm trước sang thì coi như cả ngày.
        guard let time, time >= today else { return .anytime }
        let hour = Calendar.current.component(.hour, from: time)
        return hour < 12 ? .morning : hour < 18 ? .afternoon : .evening
    }
}

private enum DayPart: String, CaseIterable {
    case anytime = "Trong ngày", morning = "Sáng", afternoon = "Chiều", evening = "Tối"
}

/// Vạch giờ hiện tại, nằm ngay trên mục sắp tới.
private struct NowLine: View {
    let now: Date

    var body: some View {
        HStack(spacing: 8) {
            Text("Bây giờ \(now.timeText)").font(.caption.weight(.semibold).monospacedDigit())
            Rectangle().frame(height: 1)
        }
        .foregroundStyle(Color.accentColor)
        .listRowSeparator(.hidden)
        .accessibilityElement(children: .combine)
    }
}

/// Bấm vòng tròn để đánh dấu xong, bấm chữ để mở ra sửa.
struct TaskRow: View {
    @EnvironmentObject private var router: Router
    let reminder: EKReminder
    let showDay: Bool
    var late = false
    let toggle: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: toggle) {
                Image(systemName: reminder.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(reminder.isCompleted ? Color.accentColor : Color.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(reminder.isCompleted ? "Bỏ đánh dấu xong" : "Đánh dấu xong")
            .accessibilityValue(reminder.title ?? "")
            Button { router.editing = .task(reminder) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(reminder.title ?? "")
                            .strikethrough(reminder.isCompleted)
                            .foregroundStyle(reminder.isCompleted ? Color.secondary : Color.primary)
                            .lineLimit(3)
                        if let detail {
                            Text(detail).font(.subheadline).foregroundStyle(late ? Color.red : Color.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    if let time {
                        Text(time).font(.subheadline.monospacedDigit()).foregroundStyle(late ? Color.red : Color.secondary)
                    }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Bấm để sửa")
        }
        .listRowInsets(EdgeInsets(top: 2, leading: 8, bottom: 2, trailing: 16))
    }

    private var time: String? { reminder.isTimed ? reminder.dueDate?.timeText : nil }

    private var detail: String? {
        let parts = [showDay ? reminder.dueDate?.relativeDayText : nil,
                     reminder.hasRecurrenceRules ? "Lặp lại" : nil].compactMap { $0 }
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
                    Section(day.relativeDayText) {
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

struct EventRow: View {
    @EnvironmentObject private var router: Router
    let event: EKEvent

    var body: some View {
        Button { router.editing = .event(event) } label: {
            HStack(spacing: 4) {
                // Vạch màu của lịch, giống trong ứng dụng Lịch, để phân biệt Outlook với iCloud.
                Capsule().fill(event.calendar.map { Color(cgColor: $0.cgColor) } ?? Color.accentColor)
                    .frame(width: 4)
                    .padding(.vertical, 6)
                    .frame(width: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(event.title ?? "").foregroundStyle(.primary).lineLimit(3)
                    if let c = event.calendar {
                        Text("\(c.title), \(c.source?.title ?? "")").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(event.isAllDay ? "Cả ngày" : event.startDate.timeText).foregroundStyle(.primary)
                    if !event.isAllDay { Text(event.endDate.timeText).foregroundStyle(.secondary) }
                }
                .font(.subheadline.monospacedDigit())
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Bấm để xem và sửa")
        .listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 16))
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
