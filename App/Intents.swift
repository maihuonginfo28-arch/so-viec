import AppIntents
import VietParser

/// "Hey Siri, ghi vào Sổ Việc": Siri hỏi lại, người dùng đọc cả câu, không cần mở app.
struct AddBySiriIntent: AppIntent {
    static let title: LocalizedStringResource = "Ghi vào Sổ Việc"
    static let description = IntentDescription("Đọc một việc hoặc lịch hẹn để lưu vào Lời nhắc và Lịch.")
    static let openAppWhenRun = false

    @Parameter(title: "Nội dung", requestValueDialog: "Bạn cần ghi gì?")
    var content: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = Store.shared
        await store.requestAccess()
        switch VietParser().parse(content) {
        case .empty:
            return .result(dialog: "Tôi chưa hiểu câu này, bạn thử nói lại nhé.")
        case .agenda(let day):
            return .result(dialog: "\(store.agenda(for: day))")
        case .complete(let name):
            let found = store.matches(for: name)
            guard found.count == 1 else {
                let reply = found.isEmpty ? "Không thấy việc \(name)." : "Có \(found.count) việc giống tên này, bạn mở app để chọn nhé."
                return .result(dialog: "\(reply)")
            }
            try store.setDone(found[0], true)
            return .result(dialog: "Đã đánh dấu xong: \(found[0].title ?? name).")
        case .add(let items):
            for item in items { try store.save(item) }
            return .result(dialog: "\(items.map(\.spokenSummary).joined(separator: " "))")
        }
    }
}

struct OpenMicIntent: AppIntent {
    static let title: LocalizedStringResource = "Mở micro Sổ Việc"
    static let description = IntentDescription("Mở app và nghe ngay. Hợp để gắn vào nút Tác vụ hoặc Chạm vào mặt sau.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        Router.shared.wantsMic = true
        return .result()
    }
}

struct AgendaIntent: AppIntent {
    static let title: LocalizedStringResource = "Việc hôm nay"
    static let description = IntentDescription("Nghe lịch hẹn và việc của hôm nay.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        await Store.shared.requestAccess()
        return .result(dialog: "\(Store.shared.agenda(for: Date()))")
    }
}

struct SoViecShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddBySiriIntent(),
                    phrases: ["Ghi vào \(.applicationName)", "Thêm vào \(.applicationName)", "\(.applicationName)"],
                    shortTitle: "Ghi việc", systemImageName: "square.and.pencil")
        AppShortcut(intent: AgendaIntent(),
                    phrases: ["Hôm nay có gì trong \(.applicationName)", "Đọc \(.applicationName)"],
                    shortTitle: "Việc hôm nay", systemImageName: "list.bullet")
        AppShortcut(intent: OpenMicIntent(),
                    phrases: ["Mở micro \(.applicationName)"],
                    shortTitle: "Mở micro", systemImageName: "mic.fill")
    }
}

extension ParsedItem {
    var whenText: String {
        guard let date else { return "Chưa có ngày" }
        return (hasTime ? date.timeText + ", " : "") + date.dayText
    }

    var spokenSummary: String {
        let kindText = kind == .task ? "Đã ghi việc" : "Đã đặt lịch"
        let when = date == nil ? "" : ", " + whenText
        return "\(kindText): \(title)\(when)."
    }
}
