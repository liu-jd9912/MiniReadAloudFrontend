import SwiftUI

@main
struct MiniReadAloudApp: App {
    @StateObject private var tts = TTSService()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(tts)
                .onOpenURL { url in
                    guard url.scheme == "minimax-tts",
                          url.host == "read" else {
                        return
                    }

                    let comps  = URLComponents(url: url, resolvingAgainstBaseURL: false)
                    let items  = comps?.queryItems ?? []

                    // 1) token 方式（App Group 文件）
                    if let token = items.first(where: { $0.name == "token" })?.value {
                        tts.loadFromAppGroup(token: token)
                        return
                    }

                    // 2) 剪贴板方式（例如 minimax-tts://read?pb=general）
                    if let pb = items.first(where: { $0.name == "pb" })?.value,
                       pb == "general" {
                        tts.importFromPasteboardIfNeeded()
                    }
                }
        }
        .onChange(of: scenePhase) { newPhase in
            if newPhase == .active {
                // 就算没有 URL 跳转，只要用户把 App 点到前台，也补尝试从剪贴板自动导入一次
                tts.importFromPasteboardIfNeeded()
            }
        }
    }
}
