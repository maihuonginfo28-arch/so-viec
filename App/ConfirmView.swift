import SwiftUI
import VietParser

/// Cho xem lại trước khi lưu, vì máy có thể nghe nhầm giờ hoặc tên khách.
struct ConfirmView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var items: [Draft]
    @State private var problem: String?
    let onProblem: (String) -> Void

    init(drafts: [ParsedItem], onProblem: @escaping (String) -> Void) {
        _items = State(initialValue: drafts.map { Draft($0) })
        self.onProblem = onProblem
    }

    var body: some View {
        NavigationStack {
            Form {
                ForEach($items) { $d in
                    Section {
                        TextField("Nội dung", text: $d.title, axis: .vertical).font(.title3)
                        Picker("Loại", selection: $d.kind) {
                            Text("Việc cần làm").tag(ItemKind.task)
                            Text("Lịch hẹn").tag(ItemKind.appointment)
                        }
                        .pickerStyle(.segmented)
                        if d.kind == .task { Toggle("Có ngày", isOn: $d.hasDate) }
                        if d.hasDate || d.kind == .appointment {
                            Toggle("Có giờ", isOn: $d.hasTime)
                            DatePicker("Thời gian", selection: $d.date,
                                       displayedComponents: d.hasTime ? [.date, .hourAndMinute] : [.date])
                            if d.kind == .appointment && d.hasTime {
                                Stepper("Kéo dài \(d.minutes) phút", value: $d.minutes, in: 15...720, step: 15)
                            }
                            Picker("Lặp lại", selection: $d.recurrence) {
                                Text("Không").tag(Recurrence?.none)
                                ForEach([Recurrence.daily, .weekdays, .weekly, .monthly], id: \.self) {
                                    Text($0.label).tag(Recurrence?.some($0))
                                }
                            }
                        }
                    } footer: {
                        Text(place(for: d.kind))
                    }
                }
                if let problem { Text(problem).foregroundStyle(.red) }
            }
            .navigationTitle(items.count > 1 ? "Lưu \(items.count) mục" : "Xem lại")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Hủy") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu", action: save).disabled(items.contains { $0.cleanTitle.isEmpty })
                }
            }
        }
        .interactiveDismissDisabled()
    }

    private func place(for kind: ItemKind) -> String {
        let c = kind == .task ? store.reminderList : store.eventCalendar
        guard let c else { return "" }
        return "Lưu vào \(c.title), \(c.source?.title ?? "")"
    }

    private func save() {
        for (index, d) in items.enumerated() {
            do {
                try store.save(d.parsed)
            } catch {
                // Mục đã lưu được bỏ khỏi danh sách, để bấm Lưu lại không tạo trùng.
                // Chỉ sửa danh sách một lần: bỏ từng mục khi đang lưu làm app thoát đột ngột.
                items = Array(items.dropFirst(index))
                problem = error.localizedDescription
                Task { await store.reload() }
                return
            }
        }
        Task { await store.reload() }
        dismiss()
    }
}

private struct Draft: Identifiable {
    let id = UUID()
    var title: String
    var kind: ItemKind
    var hasDate: Bool
    var hasTime: Bool
    var date: Date
    var minutes: Int
    var recurrence: Recurrence?

    init(_ p: ParsedItem) {
        title = p.title
        kind = p.kind
        hasDate = p.date != nil
        hasTime = p.hasTime
        date = p.date ?? Date()
        minutes = p.durationMinutes ?? 60
        recurrence = p.recurrence
    }

    var cleanTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var parsed: ParsedItem {
        let dated = hasDate || kind == .appointment
        return ParsedItem(kind: kind, title: cleanTitle,
                          date: dated ? (hasTime ? date : Calendar.current.startOfDay(for: date)) : nil,
                          hasTime: dated && hasTime, durationMinutes: minutes, recurrence: dated ? recurrence : nil)
    }
}
