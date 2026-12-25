import SwiftUI
import VietParser

/// Cho xem lại trước khi lưu, vì máy có thể nghe nhầm giờ hoặc tên khách.
struct ConfirmView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var router: Router
    @Environment(\.dismiss) private var dismiss
    @State private var items: [Draft]
    @State private var problem: String?

    init(drafts: [ParsedItem]) {
        _items = State(initialValue: drafts.map { Draft($0) })
    }

    var body: some View {
        NavigationStack {
            Form {
                ForEach(items) { item in
                    DraftSection(draft: binding(item), place: place(for: item.kind),
                                 remove: items.count > 1 ? { items.removeAll { $0.id == item.id } } : nil)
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

    /// Tìm theo mã, không theo vị trí: bỏ một mục thì các ô còn lại không trỏ nhầm làm app thoát.
    private func binding(_ item: Draft) -> Binding<Draft> {
        Binding(get: { items.first { $0.id == item.id } ?? item },
                set: { new in if let i = items.firstIndex(where: { $0.id == new.id }) { items[i] = new } })
    }

    private func place(for kind: ItemKind) -> String {
        let c = kind == .task ? store.reminderList : store.eventCalendar
        guard let c else { return "" }
        return "Lưu vào \(c.title), \(c.source?.title ?? "")"
    }

    private func save() {
        let message = items.count == 1
            ? "Đã lưu: \(items[0].cleanTitle), \(items[0].summary)" : "Đã lưu \(items.count) mục"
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
        router.toast = Toast(text: message)
        dismiss()
    }
}

/// Mỗi mục chỉ hiện tên và một dòng ngày giờ, muốn chỉnh kỹ thì bấm mở ra.
private struct DraftSection: View {
    @Binding var draft: Draft
    let place: String
    let remove: (() -> Void)?
    @State private var open = false

    var body: some View {
        Section {
            TextField("Nội dung", text: $draft.title, axis: .vertical).font(.title3.weight(.semibold))
            Picker("Loại", selection: $draft.kind) {
                Text("Việc cần làm").tag(ItemKind.task)
                Text("Lịch hẹn").tag(ItemKind.appointment)
            }
            .pickerStyle(.segmented)
            if !draft.dated { DayChips(date: $draft.date, hasDate: $draft.hasDate) }
            DisclosureGroup(isExpanded: $open) {
                if draft.kind == .task { Toggle("Có ngày", isOn: $draft.hasDate) }
                if draft.dated {
                    DayChips(date: $draft.date, hasDate: $draft.hasDate)
                    Toggle("Có giờ", isOn: $draft.hasTime)
                    DatePicker("Thời gian", selection: $draft.date,
                               displayedComponents: draft.hasTime ? [.date, .hourAndMinute] : [.date])
                    if draft.kind == .appointment && draft.hasTime {
                        Stepper("Kéo dài \(draft.minutes) phút", value: $draft.minutes, in: 15...720, step: 15)
                    }
                    Picker("Lặp lại", selection: $draft.recurrence) {
                        Text("Không").tag(Recurrence?.none)
                        ForEach([Recurrence.daily, .weekdays, .weekly, .monthly], id: \.self) {
                            Text($0.label).tag(Recurrence?.some($0))
                        }
                    }
                }
            } label: {
                Label(draft.summary, systemImage: draft.hasTime && draft.dated ? "clock" : "calendar")
                    .foregroundStyle(.primary)
            }
            if let remove { Button("Bỏ mục này", role: .destructive, action: remove) }
        } footer: {
            Text(place)
        }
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

    var dated: Bool { hasDate || kind == .appointment }

    var summary: String { parsed.previewText }

    var parsed: ParsedItem {
        return ParsedItem(kind: kind, title: cleanTitle,
                          date: dated ? (hasTime ? date : Calendar.current.startOfDay(for: date)) : nil,
                          hasTime: dated && hasTime, durationMinutes: minutes, recurrence: dated ? recurrence : nil)
    }
}
