import SwiftUI

@main
struct SoViecApp: App {
    @StateObject private var store = Store.shared
    @StateObject private var router = Router.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(router)
                .environment(\.locale, Locale(identifier: "vi_VN"))
        }
    }
}

/// Cầu nối để Siri hoặc nút Tác vụ mở app và bật micro ngay.
@MainActor
final class Router: ObservableObject {
    static let shared = Router()
    @Published var wantsMic = false
    /// Mục đang mở để sửa, dòng nào ở tab nào cũng dùng chung.
    @Published var editing: Editing?
    /// Dòng báo ngắn trên thanh micro.
    @Published var toast: Toast?
}

struct Toast: Identifiable {
    let id = UUID()
    let text: String
    var undo: (() throws -> Void)?
}
