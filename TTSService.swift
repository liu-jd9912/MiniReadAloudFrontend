import Foundation
import AVFoundation
import UIKit  // 用 UIPasteboard

final class TTSService: NSObject, ObservableObject, AVAudioPlayerDelegate {

    private let appGroupId = "group.com.example.miniread.tts"
    private let defaultProxy = URL(string: "https://fd2512084ed9.ngrok-free.app/tts")!

    @Published var text: String = ""
    @Published var selectedVoice: String = "female-yujie"

    @Published var isPlaying: Bool = false      // 是否正在播放
    @Published var isLoading: Bool = false      // 是否正在向后端请求 TTS
    @Published var lastError: String? = nil     // 最近一次错误提示（可选显示在 UI 上）

    private var player: AVAudioPlayer?
    private var lastImportedFromPasteboard: String?  // 记住上次导入的内容，避免重复

    var proxyURL: URL {
        if let s = UserDefaults(suiteName: appGroupId)?.string(forKey: "TTSProxyURL"),
           let u = URL(string: s) {
            return u
        }
        return defaultProxy
    }

    // MARK: - 从 App Group 读取扩展写入的文本

    /// 扩展写入的 token -> 读 App Group 文件拿文本
    func loadFromAppGroup(token: String) {
        guard let url = FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroupId)?
            .appendingPathComponent("\(token).txt") else {
            return
        }

        if let str = try? String(contentsOf: url, encoding: .utf8) {
            DispatchQueue.main.async {
                self.text = str
            }
        }

        // 读完删掉
        try? FileManager.default.removeItem(at: url)
    }

    // MARK: - 剪贴板导入

    /// 从系统剪贴板导入文本（微信之类用）
    func importFromPasteboardIfNeeded() {
        guard let s = UIPasteboard.general.string,
              !s.isEmpty else {
            return
        }

        // 避免同一段文字重复导入
        guard s != lastImportedFromPasteboard else {
            return
        }

        lastImportedFromPasteboard = s
        DispatchQueue.main.async {
            self.text = s
        }
    }

    // MARK: - 播放 / 停止

    func play() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else {
            DispatchQueue.main.async {
                self.lastError = "没有可朗读的文本"
            }
            return
        }

        // 正在请求时不重复触发
        guard !isLoading else { return }

        lastError = nil
        isLoading = true

        try? AVAudioSession.sharedInstance().setCategory(
            .playback,
            mode: .spokenAudio,
            options: [.duckOthers]
        )
        try? AVAudioSession.sharedInstance().setActive(true)

        var req = URLRequest(url: proxyURL)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: Any] = [
            "text": t,
            "voice_id": selectedVoice,
            "format": "mp3",
            "sample_rate": 32000
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        URLSession.shared.dataTask(with: req) { data, resp, err in
            defer {
                // 不管成功失败，网络请求结束就关掉 loading
                DispatchQueue.main.async {
                    self.isLoading = false
                }
            }

            if let err = err {
                DispatchQueue.main.async {
                    self.lastError = "网络错误：\(err.localizedDescription)"
                }
                return
            }

            if let http = resp as? HTTPURLResponse,
               http.statusCode != 200 {
                DispatchQueue.main.async {
                    self.lastError = "TTS 返回错误（\(http.statusCode)）"
                }
                return
            }

            guard let data = data else {
                DispatchQueue.main.async {
                    self.lastError = "未收到音频数据"
                }
                return
            }

            DispatchQueue.main.async {
                do {
                    let p = try AVAudioPlayer(data: data)
                    self.player = p
                    p.delegate = self
                    p.prepareToPlay()
                    self.isPlaying = true
                    p.play()
                } catch {
                    self.lastError = "播放器错误：\(error.localizedDescription)"
                }
            }
        }.resume()
    }

    func stop() {
        player?.stop()
        isPlaying = false
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async {
            self.isPlaying = false
        }
    }
}

// 常用音色（你可以再调优）
let kVoices: [String] = [
    // 女声
    "female-yujie",
    "female-shaonv",
    "female-chengshu",
    "female-tianmei",

    // 男声
    "male-qn-qingse",
    "male-qn-jingying",
    "male-qn-badao",
    "male-qn-daxuesheng",

    // 主持 / 有声书
    "presenter_male",
    "presenter_female",
    "audiobook_male_1",
    "audiobook_female_1"
]
