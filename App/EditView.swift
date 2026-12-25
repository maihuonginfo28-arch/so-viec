import EventKit
import SwiftUI

/// Việc hoặc lịch hẹn đang mở để sửa.
enum Editing: Identifiable {
    case task(EKReminder)
    case event(EKEvent)

    var id: String {
        switch self {
        case .task(let r): return r.calendarItemIdentifier
        case .event(let e): return e.rowID
        }
    }
}

struct EditView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var router: Router
    @Environment(\.dismiss) private var dismiss
    let item: Editing
    @State private var title: String
    @State private var hasDate: Bool
    @State private var hasTime: Bool
    @State private var date: Date
    @State private var minutes: Int
    @State private var problem: String?
    @State private var asking = false

    init(item: Editing) {
        self.item = item
        switch item {
        case .task(let r):
            _title = State(initialValue: r.title ?? "")
            _hasDate = State(initialValue: r.dueDate != nil)
            _hasTime = State(initialValue: r.isTimed)
            _date = State(initialValue: r.dueDate ?? Date())
            _minutes = State(initialValue: 0)
        case .event(let e):
            _title = State(initialValue: e.title ?? "")
            _hasDate = State(initialValue: true)
            _hasTime = State(initialValue: !e.isAllDay)
            _date = State(initialValue: e.startDate)
            _minutes = State(initialValue: e.isAllDay ? 60 : max(5, Int(e.endDate.timeIntervalSince(e.startDate) / 60)))
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nội dung", text: $title, axis: .vertical).font(.title3)
                } footer: {
                    if !canEdit { Text("Lịch này có mời người khác hoặc chỉ cho xem. Hãy sửa trong ứng dụng Lịch hoặc Outlook.") }
                }
                .disabled(!canEdit)
                Section {
                    DayChips(date: $date, hasDate: $hasDate)
                    if isTask && !repeats { Toggle("Có ngày", isOn: $hasDate) }
                    if hasDate {
                        Toggle("Có giờ", isOn: $hasTime)
                        DatePicker("Thời gian", selection: $date,
                                   displayedComponents: hasTime ? [.date, .hourAndMinute] : [.date])
                        if !isTask && hasTime {
                            Stepper("Kéo dài \(minutes) phút", value: $minutes, in: 5...1440, step: 5)
                        }
                    }
                } footer: {
                    if repeats {
                        Text(isTask ? "Việc này lặp lại. Đổi ngày sẽ đổi cả các lần sau."
                                    : "Lịch này lặp lại. Thay đổi chỉ áp dụng cho lần này.")
                    }
                }
                .disabled(!canEdit)
                if let problem { Text(problem).foregroundStyle(.red) }
                if canEdit {
                    Button(isTask ? "Xóa việc này" : "Xóa lịch hẹn này", role: .destructive) { asking = true }
                }
            }
            .navigationTitle(isTask ? "Sửa việc" : "Sửa lịch hẹn")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(canEdit ? "Hủy" : "Đóng") { dismiss() } }
                if canEdit {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Lưu", action: save).disabled(cleanTitle.isEmpty)
                    }
                }
            }
            .confirmationDialog("Xóa hẳn mục này?", isPresented: $asking, titleVisibility: .visible) {
                Button("Xóa", role: .destructive, action: delete)
            }
        }
    }

    private var cleanTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var isTask: Bool { if case .task = item { return true } else { return false } }

    private var repeats: Bool {
        switch item {
        case .task(let r): return r.hasRecurrenceRules
        case .event(let e): return e.hasRecurrenceRules
        }
    }

    private var canEdit: Bool {
        switch item {
        case .task(let r): return r.calendar?.allowsContentModifications == true
        case .event(let e): return e.calendar?.allowsContentModifications == true && !e.hasAttendees
        }
    }

    private func save() {
        attempt("Đã lưu thay đổi") {
            switch item {
            case .task(let r): try store.update(r, title: cleanTitle, date: hasDate ? date : nil, hasTime: hasTime)
            case .event(let e): try store.update(e, title: cleanTitle, date: date, hasTime: hasTime, minutes: minutes)
            }
        }
    }

    private func delete() {
        attempt("Đã xóa: \(cleanTitle)") {
            switch item {
            case .task(let r): try store.delete(r)
            case .event(let e): try store.delete(e)
            }
        }
    }

    private func attempt(_ message: String, _ work: () throws -> Void) {
        do {
            try work()
            router.toast = Toast(text: message)
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
        Task { await store.reload() }
    }
}

/// Ba ngày hay chọn nhất, bấm một lần thay vì mở bảng chọn ngày. Giữ nguyên giờ.
struct DayChips: View {
    @Binding var date: Date
    @Binding var hasDate: Bool

    var body: some View {
        HStack(spacing: 8) {
            chip("Hôm nay", 0)
            chip("Ngày mai", 1)
            chip("Tuần sau", 7)
        }
    }

    private func chip(_ name: String, _ days: Int) -> some View {
        let day = Date().addingDays(days)
        let on = hasDate && Calendar.current.isDate(date, inSameDayAs: day)
        return Button {
            date = date.moved(to: day)
            hasDate = true
        } label: {
            Text(name)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(on ? Color.accentColor : Color(.tertiarySystemFill), in: Capsule())
                .foregroundStyle(on ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

extension Date {
    /// Cùng giờ phút, ở một ngày khác.
    func moved(to day: Date) -> Date {
        let cal = Calendar.current
        let c = cal.dateComponents([.hour, .minute], from: self)
        return cal.date(bySettingHour: c.hour ?? 0, minute: c.minute ?? 0, second: 0, of: day) ?? day
    }
}
