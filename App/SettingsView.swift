import EventKit
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: Store
    @AppStorage(Store.Key.eventCalendar) private var eventCalendar = ""
    @AppStorage(Store.Key.copyCalendar) private var copyCalendar = ""
    @AppStorage(Store.Key.reminderList) private var reminderList = ""
    @AppStorage(Store.Key.alertMinutes) private var alertMinutes = 30
    @AppStorage(Store.Key.briefOn) private var briefOn = false
    @AppStorage(Store.Key.briefMinutes) private var briefMinutes = 7 * 60 + 30
    @State private var briefDenied = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Lịch hẹn lưu vào", selection: calendarChoice) {
                        ForEach(store.writableCalendars, id: \.calendarIdentifier) { Text(name($0)).tag($0.calendarIdentifier) }
                    }
                    Picker("Lưu thêm vào", selection: copyChoice) {
                        Text("Không").tag("")
                        ForEach(store.writableCalendars.filter { $0.calendarIdentifier != calendarChoice.wrappedValue },
                                id: \.calendarIdentifier) { Text(name($0)).tag($0.calendarIdentifier) }
                    }
                    Picker("Báo trước", selection: $alertMinutes) {
                        Text("Đúng giờ").tag(0)
                        Text("10 phút").tag(10)
                        Text("30 phút").tag(30)
                        Text("1 giờ").tag(60)
                        Text("1 ngày").tag(1440)
                    }
                    Picker("Việc lưu vào", selection: listChoice) {
                        ForEach(store.reminderLists, id: \.calendarIdentifier) { Text(name($0)).tag($0.calendarIdentifier) }
                    }
                } header: {
                    Text("Nơi lưu")
                } footer: {
                    Text("Việc và lịch hẹn nằm trong Lời nhắc và Lịch của iPhone, hai ứng dụng này sẽ báo cho bạn. Muốn có lịch hẹn ở cả iCloud và Outlook thì chọn thêm nơi lưu bản sao. Bản sao không báo giờ, để iPhone không báo hai lần.")
                }

                Section {
                    Toggle("Nhắc xem việc mỗi sáng", isOn: $briefOn)
                    if briefOn { DatePicker("Lúc", selection: briefTime, displayedComponents: .hourAndMinute) }
                    if briefDenied {
                        Text("Sổ Việc chưa được phép gửi thông báo. Hãy bật trong Cài đặt > Thông báo > Sổ Việc.")
                            .foregroundStyle(.red)
                    }
                }

                Section("Hướng dẫn") {
                    NavigationLink("Nối lịch Outlook") {
                        Guide(title: "Nối lịch Outlook", steps: [
                            "Mở Cài đặt của iPhone > Ứng dụng > Lịch > Tài khoản Lịch > Thêm tài khoản.",
                            "Chọn Microsoft Exchange cho email công ty, hoặc Outlook.com cho email cá nhân.",
                            "Đăng nhập và bật Lịch.",
                            "Quay lại Sổ Việc, chọn lịch Outlook ở mục Lịch hẹn lưu vào, hoặc ở mục Lưu thêm vào nếu muốn có ở cả hai nơi.",
                        ])
                    }
                    NavigationLink("Gõ mặt sau iPhone để ghi") {
                        Guide(title: "Gõ mặt sau để ghi", steps: [
                            "Mở app Phím tắt, bấm +, thêm tác vụ Mở micro Sổ Việc rồi lưu.",
                            "Mở Cài đặt của iPhone > Trợ năng > Cảm ứng > Chạm vào mặt sau > Chạm hai lần.",
                            "Kéo xuống cuối danh sách, chọn phím tắt vừa tạo. Từ đó, gõ hai lần vào mặt sau iPhone là app nghe ngay.",
                        ])
                    }
                    NavigationLink("Dùng với Siri") {
                        Guide(title: "Dùng với Siri", steps: [
                            "Nói \"Hey Siri, ghi vào Sổ Việc\", rồi đọc việc hoặc lịch hẹn.",
                            "Nói \"Hey Siri, đọc Sổ Việc\" để nghe việc và lịch hẹn hôm nay.",
                        ])
                    }
                }
            }
            .navigationTitle("Cài đặt")
            .onChange(of: copyCalendar) { Task { await store.reload() } }
            .onChange(of: eventCalendar) { Task { await store.reload() } }
            .onChange(of: briefOn) { updateBrief() }
            .onChange(of: briefMinutes) { updateBrief() }
        }
    }

    private func name(_ c: EKCalendar) -> String { "\(c.title) (\(c.source?.title ?? ""))" }

    private var calendarChoice: Binding<String> {
        Binding(get: { eventCalendar.isEmpty ? store.eventCalendar?.calendarIdentifier ?? "" : eventCalendar },
                set: {
                    eventCalendar = $0
                    if copyCalendar == $0 { copyCalendar = "" }
                })
    }

    /// Lịch đã chọn có thể bị gỡ khỏi iPhone, khi đó hiện là Không.
    private var copyChoice: Binding<String> {
        Binding(get: { store.copyCalendar?.calendarIdentifier ?? "" }, set: { copyCalendar = $0 })
    }

    private var listChoice: Binding<String> {
        Binding(get: { reminderList.isEmpty ? store.reminderList?.calendarIdentifier ?? "" : reminderList },
                set: { reminderList = $0 })
    }

    private var briefTime: Binding<Date> {
        Binding(get: { Calendar.current.startOfDay(for: Date()).addingTimeInterval(Double(briefMinutes) * 60) },
                set: {
                    let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
                    briefMinutes = (c.hour ?? 7) * 60 + (c.minute ?? 30)
                })
    }

    private func updateBrief() {
        Task { briefDenied = !(await store.updateMorningBrief()) }
    }
}

private struct Guide: View {
    let title: String
    let steps: [String]

    var body: some View {
        List(Array(steps.enumerated()), id: \.offset) { index, step in
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("\(index + 1)").font(.headline.monospacedDigit()).foregroundStyle(Color.accentColor)
                Text(step)
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
