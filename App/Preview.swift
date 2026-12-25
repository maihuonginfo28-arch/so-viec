import SwiftUI
import VietParser

/// Cho thấy app đang hiểu câu nói thế nào, cập nhật ngay trong lúc nói hoặc gõ.
struct CommandPreview: View {
    let sentence: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch VietParser().parse(sentence) {
            case .empty:
                EmptyView()
            case .add(let items):
                // Câu dài thì chỉ hiện các mục mới nhất, để thanh nghe không che hết màn hình.
                if items.count > 3 {
                    Text("và \(items.count - 3) mục trước đó").font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(Array(items.enumerated().suffix(3)), id: \.offset) { _, item in
                    line(icon: item.kind == .task ? "circle" : "calendar", title: item.title, detail: item.previewText)
                }
            case .complete(let name):
                line(icon: "checkmark.circle.fill", title: name, detail: "Đánh dấu xong")
            case .agenda(let day):
                line(icon: "list.bullet", title: "Xem việc và lịch hẹn", detail: day.relativeDayText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func line(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: icon).foregroundStyle(Color.accentColor).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium)).lineLimit(2)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Gõ câu lệnh khi không tiện nói. Thay cho hộp thoại nhỏ, để đọc được cả câu dài.
struct TypeView: View {
    let submit: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    static let examples = [
        "Nhắc tôi gửi báo giá lúc 9 giờ sáng mai",
        "Đặt lịch họp với xưởng 2 giờ chiều thứ ba",
        "Hôm nay tôi có việc gì?",
    ]

    private var clean: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Bạn cần ghi gì?", text: $text, axis: .vertical)
                        .font(.title3)
                        .lineLimit(1...5)
                        .focused($focused)
                }
                if clean.isEmpty {
                    Section("Ví dụ, bấm để dùng thử") {
                        ForEach(Self.examples, id: \.self) { example in
                            Button(example) { text = example }.foregroundStyle(.primary)
                        }
                    }
                } else {
                    Section("App hiểu là") { CommandPreview(sentence: clean) }
                }
            }
            .navigationTitle("Gõ để ghi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Hủy") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ghi") { submit(clean); dismiss() }.disabled(clean.isEmpty)
                }
            }
            .onAppear { focused = true }
        }
        .presentationDetents([.medium, .large])
    }
}

extension ParsedItem {
    /// "15:00, Ngày mai, Mỗi tuần"
    var previewText: String {
        guard let date else { return kind == .task ? "Chưa có ngày" : "Chưa có ngày, chọn ở bước sau" }
        return [hasTime ? date.timeText : nil, date.relativeDayText, recurrence?.label]
            .compactMap { $0 }.joined(separator: ", ")
    }
}

extension Date {
    /// Hôm nay, Ngày mai, Hôm qua, còn lại là "Thứ Hai, 28/12".
    var relativeDayText: String {
        let cal = Calendar.current
        if cal.isDateInToday(self) { return "Hôm nay" }
        if cal.isDateInTomorrow(self) { return "Ngày mai" }
        if cal.isDateInYesterday(self) { return "Hôm qua" }
        return dayText
    }
}
