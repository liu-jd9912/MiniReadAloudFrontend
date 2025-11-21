import UIKit
import AVFoundation
import UniformTypeIdentifiers
import Vision
import PDFKit
import ObjectiveC

final class ShareViewController: UIViewController {

    // 1) 你的 App Group
    private let appGroupId = "group.com.example.miniread.tts"

    // 2) 默认代理地址（改成你的 ngrok 地址，包含 /tts）
    private let DEFAULT_PROXY_URL = "https://fd2512084ed9.ngrok-free.app/tts"

    private var player: AVAudioPlayer?
    private var sessionConfigured = false

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        configureAudioSessionIfNeeded()
        handleItems()
    }

    // 读取代理地址：优先从 App Group 的 UserDefaults 获取 TTSProxyURL
    private var ttsProxyURL: URL? {
        if let defaults = UserDefaults(suiteName: appGroupId),
           let s = defaults.string(forKey: "TTSProxyURL"),
           let u = URL(string: s) {
            return u
        }
        return URL(string: DEFAULT_PROXY_URL)
    }

    private func configureAudioSessionIfNeeded() {
        guard !sessionConfigured else { return }
        sessionConfigured = true
        do {
            try AVAudioSession.sharedInstance().setCategory(
                .playback,
                mode: .spokenAudio,
                options: [.duckOthers]
            )
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            // 不影响主流程
        }
    }

    private func handleItems() {
        guard let items = extensionContext?.inputItems as? [NSExtensionItem],
              let attachments = items.first?.attachments,
              !attachments.isEmpty else {
            toast("没有可处理的内容")
            done()
            return
        }

        // 1) 文本
        if let p = attachments.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) }) {
            p.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
                self.processText((item as? String) ?? "")
            }
            return
        }

        // 2) URL（把 URL 字符串读出来朗读）
        if let p = attachments.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.url.identifier) }) {
            p.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { item, _ in
                self.processText((item as? URL)?.absoluteString ?? "")
            }
            return
        }

        // 3) PDF（提取文字）
        if let p = attachments.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.pdf.identifier) }) {
            p.loadItem(forTypeIdentifier: UTType.pdf.identifier, options: nil) { item, _ in
                if let url = item as? URL,
                   let pdf = PDFDocument(url: url),
                   let s = pdf.string,
                   !s.isEmpty {
                    self.processText(s)
                } else {
                    self.toast("PDF 没有可识别文字")
                    self.done()
                }
            }
            return
        }

        // 4) 图片 → OCR
        if let p = attachments.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }) {
            p.loadItem(forTypeIdentifier: UTType.image.identifier, options: nil) { item, _ in
                guard let url = item as? URL,
                      let img = CIImage(contentsOf: url) else {
                    self.toast("图片加载失败")
                    self.done()
                    return
                }

                self.ocr(ciImage: img) { text in
                    guard let text = text, !text.isEmpty else {
                        self.toast("未识别到文字")
                        self.done()
                        return
                    }
                    self.processText(text)
                }
            }
            return
        }

        toast("不支持的内容类型")
        done()
    }

    private func ocr(ciImage: CIImage, completion: @escaping (String?) -> Void) {
        let req = VNRecognizeTextRequest { req, _ in
            let text = (req.results as? [VNRecognizedTextObservation])?
                .compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: "\n")
            completion(text)
        }
        req.recognitionLanguages = ["zh-Hans", "en-US"]
        req.recognitionLevel = .accurate

        let handler = VNImageRequestHandler(ciImage: ciImage)
        try? handler.perform([req])
    }

    private func processText(_ raw: String) {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else {
            toast("没有文字可朗读")
            done()
            return
        }
        handoffToHostApp(text: t)
    }

    // MARK: -（可选）播放队列（当前段播放 + 预取下一段）

    private func playQueue(chunks: [String], index: Int = 0, prefetched: Data? = nil) {
        guard index < chunks.count else {
            toast("播放完成")
            done()
            return
        }

        guard let proxy = ttsProxyURL else {
            toast("TTS 代理地址无效")
            done()
            return
        }

        func fetch(_ text: String, _ cb: @escaping (Data?) -> Void) {
            var req = URLRequest(url: proxy)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")

            // 与后端保持一致
            let body: [String: Any] = [
                "text": text,
                "voice_id": "female-yujie",
                "format": "mp3",
                "sample_rate": 32000
            ]
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)

            URLSession.shared.dataTask(with: req) { data, resp, err in
                if let http = resp as? HTTPURLResponse,
                   http.statusCode != 200 {
                    // 如果透传了 JSON 错误，取 message 提示
                    if let data = data,
                       let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let msg = obj["message"] as? String {
                        self.toast("TTS 错误：\(msg)")
                    } else {
                        self.toast("TTS 调用失败（\(http.statusCode)）")
                    }
                    cb(nil)
                    return
                }

                if let err = err {
                    self.toast("网络错误：\(err.localizedDescription)")
                    cb(nil)
                    return
                }

                cb(data)
            }.resume()
        }

        let playData: (Data, Data?) -> Void = { cur, nextPrefetch in
            DispatchQueue.main.async {
                do {
                    let p = try AVAudioPlayer(data: cur)
                    self.player = p
                    p.prepareToPlay()
                    p.play()
                    p.delegate = self.wrapDelegate(onEnd: {
                        self.playQueue(chunks: chunks, index: index + 1, prefetched: nextPrefetch)
                    })
                } catch {
                    self.toast("音频播放失败")
                    self.done()
                }
            }
        }

        if let prefetched = prefetched {
            // 有预取：先播当前（就是上次预取的），并预取下一段供再下次用
            if index + 1 < chunks.count {
                fetch(chunks[index + 1]) { next in
                    playData(prefetched, next)
                }
            } else {
                playData(prefetched, nil)
            }
            return
        }

        // 第一次：抓本段，同时预取下一段
        fetch(chunks[index]) { cur in
            guard let cur = cur else {
                self.done()
                return
            }
            if index + 1 < chunks.count {
                fetch(chunks[index + 1]) { next in
                    playData(cur, next)
                }
            } else {
                playData(cur, nil)
            }
        }
    }

    // MARK: - 把文本交给主 App：优先 App Group + token，其次剪贴板兜底

    private func handoffToHostApp(text: String) {
        let token = UUID().uuidString
        let schemeWithToken = URL(string: "minimax-tts://read?token=\(token)")
        let schemeWithPB    = URL(string: "minimax-tts://read?pb=general")

        // 1) 先尝试 App Group + token 方案
        if let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupId
        ) {
            let fileURL = container.appendingPathComponent("\(token).txt")
            do {
                try text.write(to: fileURL, atomically: true, encoding: .utf8)

                if let url = schemeWithToken {
                    openMainApp(url)
                    return
                }
            } catch {
                print("AppGroup 写入失败:", error.localizedDescription)
                // 写失败就继续走剪贴板兜底
            }
        } else {
            print("AppGroup containerURL 为 nil（多半是 entitlement 不一致）")
        }

        // 2) 兜底方案：写到剪贴板
        UIPasteboard.general.string = text

        if let url = schemeWithPB {
            openMainApp(url)
        } else {
            toast("已复制到剪贴板，切换到 MiniReadAloud 即可朗读")
            done()
        }
    }

    // MARK: - UI & 跳转辅助

    private func toast(_ message: String) {
        DispatchQueue.main.async {
            let ac = UIAlertController(title: "TTS", message: message, preferredStyle: .alert)
            self.present(ac, animated: true) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                    ac.dismiss(animated: true, completion: nil)
                }
            }
        }
    }

    private func done() {
        extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
    }

    private func openMainApp(_ url: URL) {
        DispatchQueue.main.async {
            var responder: UIResponder? = self
            while let r = responder {
                if let app = r as? UIApplication {
                    if #available(iOS 18.0, *) {
                        app.open(url, options: [:], completionHandler: nil)
                    } else {
                        _ = app.perform(#selector(UIApplication.openURL(_:)), with: url)
                    }
                    break
                }
                responder = r.next
            }
            // 不管成不成功，都结束 extension 的生命周期
            self.done()
        }
    }

    private func wrapDelegate(onEnd: @escaping () -> Void) -> AVAudioPlayerDelegateProxy {
        let proxy = AVAudioPlayerDelegateProxy(onEnd: onEnd)
        // 让代理对象存活到播放结束
        objc_setAssociatedObject(
            self,
            UUID().uuidString,
            proxy,
            .OBJC_ASSOCIATION_RETAIN_NONATOMIC
        )
        return proxy
    }
}

final class AVAudioPlayerDelegateProxy: NSObject, AVAudioPlayerDelegate {
    let onEnd: () -> Void

    init(onEnd: @escaping () -> Void) {
        self.onEnd = onEnd
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        onEnd()
    }
}
