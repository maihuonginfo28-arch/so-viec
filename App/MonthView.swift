import EventKit
import SwiftUI

/// Bảng lịch theo tháng: nhìn một lượt biết ngày nào có lịch hẹn, ngày nào có việc.
/// Bấm vào một ngày để xem chi tiết ngay bên dưới.
struct MonthView<Bar: View>: View {
    @EnvironmentObject private var store: Store
    let report: Report
    let toggle: (EKReminder) -> Void
    @ViewBuilder let bar: Bar
    @State private var month = MonthView.firstDay(of: Date())
    @State private var selected = Calendar.current.startOfDay(for: Date())

    private static var calendar: Calendar { Calendar.current }
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
    private let weekdays = ["T2", "T3", "T4", "T5", "T6", "T7", "CN"]

    private static func firstDay(of date: Date) -> Date {
        let parts = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: parts) ?? calendar.startOfDay(for: date)
    }

    var body: some View {
        let cal = MonthView.calendar
        let next = cal.date(byAdding: .month, value: 1, to: month) ?? month
        let events = Dictionary(grouping: store.eventsBetween(month, next)) { cal.startOfDay(for: $0.startDate) }
        let tasks = Dictionary(grouping: store.open.filter { $0.dueDate != nil }) { cal.startOfDay(for: $0.dueDate ?? month) }
        // Việc và lịch hẹn xếp chung theo giờ, giống tab Hôm nay.
        let entries = ((events[selected] ?? []).map(DayEntry.event) + (tasks[selected] ?? []).map(DayEntry.task))
            .sorted { $0.sortDate < $1.sortDate }

        NavigationStack {
            List {
                Section {
                    header
                    grid(events: events, tasks: tasks)
                        .listRowInsets(EdgeInsets(top: 4, leading: 6, bottom: 8, trailing: 6))
                }
                Section(selected.dayText) {
                    ForEach(entries) { entry in
                        switch entry {
                        case .event(let e):
                            EventRow(event: e)
                                .swipeActions {
                                    if e.calendar?.allowsContentModifications == true {
                                        Button("Xóa", role: .destructive) { report { try store.delete(e) } }
                                    }
                                }
                        case .task(let r):
                            TaskRow(reminder: r, showDay: false, late: selected < cal.startOfDay(for: Date())) { toggle(r) }
                                .swipeActions {
                                    Button("Xóa", role: .destructive) { report { try store.delete(r) } }
                                }
                        }
                    }
                    if entries.isEmpty {
                        Text("Ngày này chưa có lịch hẹn hay việc nào.").foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Tổng quan")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom, spacing: 0) { bar }
            .refreshable { await store.reload() }
        }
    }

    private var header: some View {
        HStack(spacing: 4) {
            Text(title).font(.title3.weight(.semibold))
            Spacer()
            Button("Hôm nay") { show(Date()) }
                .font(.subheadline)
                .buttonStyle(.borderless)
                .padding(.trailing, 4)
            Button { move(-1) } label: { Image(systemName: "chevron.left").frame(width: 40, height: 40) }
                .buttonStyle(.borderless)
                .accessibilityLabel("Tháng trước")
            Button { move(1) } label: { Image(systemName: "chevron.right").frame(width: 40, height: 40) }
                .buttonStyle(.borderless)
                .accessibilityLabel("Tháng sau")
        }
    }

    private var title: String {
        let c = MonthView.calendar.dateComponents([.year, .month], from: month)
        return "Tháng \(c.month ?? 1), \(String(c.year ?? 2026))"
    }

    private func grid(events: [Date: [EKEvent]], tasks: [Date: [EKReminder]]) -> some View {
        let cal = MonthView.calendar
        // Tuần bắt đầu từ thứ Hai. Chủ nhật là 1 trong lịch của iPhone.
        let lead = (cal.component(.weekday, from: month) + 5) % 7
        let count = cal.range(of: .day, in: .month, for: month)?.count ?? 30
        let today = cal.startOfDay(for: Date())
        return LazyVGrid(columns: columns, spacing: 2) {
            ForEach(weekdays, id: \.self) {
                Text($0).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            }
            ForEach(0..<(lead + count), id: \.self) { index in
                if index < lead {
                    Color.clear.frame(height: 1)
                } else {
                    let day = cal.date(byAdding: .day, value: index - lead, to: month) ?? month
                    DayCell(number: index - lead + 1, isToday: day == today, isSelected: day == selected,
                            events: events[day] ?? [], taskCount: (tasks[day] ?? []).count,
                            label: label(day, events[day]?.count ?? 0, tasks[day]?.count ?? 0)) { selected = day }
                }
            }
        }
    }

    private func label(_ day: Date, _ events: Int, _ tasks: Int) -> String {
        let c = MonthView.calendar.dateComponents([.day, .month], from: day)
        var parts = ["Ngày \(c.day ?? 1)/\(c.month ?? 1)"]
        if events > 0 { parts.append("\(events) lịch hẹn") }
        if tasks > 0 { parts.append("\(tasks) việc") }
        return parts.joined(separator: ", ")
    }

    private func move(_ months: Int) {
        let cal = MonthView.calendar
        guard let target = cal.date(byAdding: .month, value: months, to: month) else { return }
        month = target
        // Sang tháng khác thì chọn ngày 1, riêng tháng này thì chọn hôm nay.
        let today = cal.startOfDay(for: Date())
        selected = MonthView.firstDay(of: today) == target ? today : target
    }

    private func show(_ date: Date) {
        month = MonthView.firstDay(of: date)
        selected = MonthView.calendar.startOfDay(for: date)
    }
}

private struct DayCell: View {
    let number: Int
    let isToday: Bool
    let isSelected: Bool
    let events: [EKEvent]
    let taskCount: Int
    let label: String
    let tap: () -> Void

    var body: some View {
        Button(action: tap) {
            VStack(spacing: 3) {
                Text("\(number)")
                    .font(.body.weight(isToday ? .bold : .regular))
                    .foregroundStyle(isSelected ? Color.white : (isToday ? Color.accentColor : Color.primary))
                    .frame(width: 34, height: 34)
                    .background(isSelected ? Color.accentColor : Color.clear, in: Circle())
                    .overlay(Circle().stroke(isToday && !isSelected ? Color.accentColor : Color.clear, lineWidth: 1.5))
                // Chấm màu là lịch hẹn, theo màu của từng lịch. Tối đa ba chấm cho gọn.
                HStack(spacing: 3) {
                    ForEach(Array(events.prefix(3).enumerated()), id: \.offset) { item in
                        Circle().fill(item.element.calendar.map { Color(cgColor: $0.cgColor) } ?? Color.accentColor)
                            .frame(width: 6, height: 6)
                    }
                }
                .frame(height: 6)
                Text(taskCount > 0 ? "\(taskCount) việc" : " ")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}
