import EventKit
import SwiftUI
import VietParser

struct RootView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var router: Router
    @Environment(\.scenePhase) private var phase
    @StateObject private var listener = SpeechListener()

    @State private var drafts: DraftList?
    @State private var agenda: Agenda?
    @State private var choosing: DoneChoice?
    @State private var typing = false
    @State private var typed = ""
    @State private var notice: String?
    @State private var toast: Toast?
    @State private var ready = false

    var body: some View {
        TabView {
            TodayView(report: report, toggle: toggleDone) { micBar }
                .tabItem { Label("Hôm nay", systemImage: "checklist") }
            MonthView(report: report, toggle: toggleDone) { micBar }
                .tabItem { Label("Tổng quan", systemImage: "calendar") }
            AppointmentsView(report: report) { micBar }
                .tabItem { Label("Lịch hẹn", systemImage: "list.bullet.rectangle") }
            SettingsView()
                .tabItem { Label("Cài đặt", systemImage: "gearshape") }
        }
        .task {
            await store.requestAccess()
            ready = true
            openMicIfAsked()
        }
        .onChange(of: router.wantsMic) { openMicIfAsked() }
        .onChange(of: phase) {
            if phase == .active, ready { Task { await store.requestAccess() } }
            openMicIfAsked()
            if phase == .background { listener.cancel() }
        }
        .sheet(item: $drafts) { ConfirmView(drafts: $0.items) { notice = $0 } }
        .sheet(item: $agenda, onDismiss: { Speaker.stop() }) { AgendaView(text: $0.text) }
        .confirmationDialog("Việc nào đã xong?", isPresented: isChoosing, titleVisibility: .visible, presenting: choosing) { c in
            ForEach(c.options, id: \.calendarItemIdentifier) { r in
                Button(r.title ?? "") { markDone(r) }
            }
        }
        .alert("Gõ câu lệnh", isPresented: $typing) {
            TextField("Nhắc tôi gọi xưởng lúc 3 giờ chiều", text: $typed)
            Button("Ghi") { handle(typed); typed = "" }
            Button("Hủy", role: .cancel) { typed = "" }
        }
        .alert("Sổ Việc", isPresented: hasNotice, presenting: notice) { _ in Button("Đóng") {} } message: { Text($0) }
        .onChange(of: listener.problem) {
            if let p = listener.problem { notice = p; listener.problem = nil }
        }
    }

    private var isChoosing: Binding<Bool> { Binding(get: { choosing != nil }, set: { if !$0 { choosing = nil } }) }
    private var hasNotice: Binding<Bool> { Binding(get: { notice != nil }, set: { if !$0 { notice = nil } }) }

    private var micBar: some View {
        VStack(spacing: 8) {
            if listener.isListening {
                Text(listener.text.isEmpty ? "Đang nghe, mời bạn nói" : listener.text)
                    .font(.title3)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            } else if let toast {
                // Báo xong ngay trên thanh, tự ẩn, không bắt bấm Đóng. Lỡ tay thì bấm Hoàn tác.
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    Text(toast.text).font(.subheadline).lineLimit(2)
                    Spacer(minLength: 8)
                    Button("Hoàn tác") { undo(toast) }.font(.subheadline.weight(.semibold))
                }
                .task(id: toast.id) {
                    try? await Task.sleep(for: .seconds(5))
                    if !Task.isCancelled { withAnimation { self.toast = nil } }
                }
            }
            HStack(spacing: 24) {
                Button { typing = true } label: {
                    Image(systemName: "keyboard").font(.title2).frame(width: 48, height: 48)
                }
                .accessibilityLabel("Gõ câu lệnh")
                .disabled(listener.isListening)
                Button(action: toggleMic) {
                    Image(systemName: listener.isListening ? "stop.fill" : "mic.fill")
                        .font(.system(size: 26, weight: .semibold))
                        .symbolEffect(.pulse, isActive: listener.isListening)
                        .foregroundStyle(.white)
                        .frame(width: 64, height: 64)
                        .background(listener.isListening ? Color.red : Color.accentColor, in: Circle())
                }
                .accessibilityLabel(listener.isListening ? "Dừng nghe" : "Nói để ghi việc")
                Color.clear.frame(width: 48, height: 48)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .sensoryFeedback(.success, trigger: toast?.id)
    }

    private func toggleMic() {
        if listener.isListening { listener.finish() } else { startMic() }
    }

    private func startMic() {
        Speaker.stop()
        Task { await listener.start { handle($0) } }
    }

    private func openMicIfAsked() {
        // iOS không cho bật micro khi app chưa hiện hẳn, nên chờ tới lúc app hoạt động.
        guard ready, phase == .active, router.wantsMic else { return }
        router.wantsMic = false
        // Đang xem lại một mục chưa lưu thì giữ nguyên, không nghe đè lên.
        guard drafts == nil else { return }
        agenda = nil
        startMic()
    }

    private func handle(_ sentence: String) {
        switch VietParser().parse(sentence) {
        case .empty:
            notice = "Chưa có nội dung để ghi."
        case .add(let items):
            drafts = DraftList(items: items)
        case .agenda(let day):
            let text = store.agenda(for: day)
            agenda = Agenda(text: text)
            Speaker.say(text)
        case .complete(let name):
            let found = store.matches(for: name)
            if found.isEmpty {
                notice = "Không thấy việc \"\(name)\" trong danh sách."
            } else if found.count == 1 {
                markDone(found[0])
            } else {
                choosing = DoneChoice(options: Array(found.prefix(6)))
            }
        }
    }

    private func markDone(_ r: EKReminder) {
        report {
            try store.setDone(r, true)
            withAnimation { toast = Toast(text: "Đã đánh dấu xong: \(r.title ?? "")", reminder: r) }
        }
    }

    private func toggleDone(_ r: EKReminder) {
        if r.isCompleted {
            toast = nil
            report { try store.setDone(r, false) }
        } else {
            markDone(r)
        }
    }

    private func undo(_ t: Toast) {
        withAnimation { toast = nil }
        report { try store.setDone(t.reminder, false) }
    }

    private func report(_ work: () throws -> Void) {
        do {
            try work()
            Task { await store.reload() }
        } catch {
            notice = error.localizedDescription
        }
    }
}

private struct DraftList: Identifiable { let id = UUID(); let items: [ParsedItem] }
private struct Agenda: Identifiable { let id = UUID(); let text: String }
private struct Toast { let id = UUID(); let text: String; let reminder: EKReminder }
private struct DoneChoice { let options: [EKReminder] }

private struct AgendaView: View {
    let text: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(text).font(.title3).lineSpacing(6).frame(maxWidth: .infinity, alignment: .leading).padding()
            }
            .toolbar { Button("Đóng") { dismiss() } }
        }
        .presentationDetents([.medium, .large])
    }
}
