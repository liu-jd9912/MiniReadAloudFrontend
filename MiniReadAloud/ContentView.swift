import SwiftUI

struct ContentView: View {
    @EnvironmentObject var tts: TTSService

    var body: some View {
        NavigationView {
            VStack(spacing: 16) {

                // 使用小提示
                VStack(alignment: .leading, spacing: 4) {
                    Text("使用方式")
                        .font(.headline)
                    Text("在 Safari / 微信 等 App 中复制文字后，打开 MiniReadAloud，本页面会自动填入剪贴板里的内容。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // 文本输入区域
                TextEditor(text: $tts.text)
                    .frame(minHeight: 200)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.secondary.opacity(0.3))
                    )

                // 字数 & 估计时长
                HStack {
                    let count = tts.text.count
                    Text("字数：\(count)")
                    Spacer()
                    if count > 0 {
                        // 粗略估算：每秒 5 字
                        let seconds = max(1, count / 5)
                        Text(String(format: "约 %.1f 秒", Double(seconds)))
                            .foregroundColor(.secondary)
                            .font(.footnote)
                    }
                }
                .font(.subheadline)

                // 声线选择
                Picker("声线", selection: $tts.selectedVoice) {
                    ForEach(kVoices, id: \.self) { id in
                        Text(humanReadableVoiceName(id))
                            .tag(id)
                    }
                }
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .leading)

                // 朗读按钮 + 加载状态
                VStack(spacing: 8) {
                    Button {
                        if tts.isPlaying {
                            tts.stop()
                        } else {
                            tts.play()
                        }
                    } label: {
                        HStack {
                            if tts.isLoading {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle())
                            }

                            Text(tts.isPlaying ? "停止朗读" : "开始朗读")
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(
                            tts.isLoading
                            ? Color.gray.opacity(0.3)
                            : Color.accentColor
                        )
                        .foregroundColor(tts.isLoading ? .primary : .white)
                        .cornerRadius(10)
                    }
                    .disabled(
                        tts.isLoading ||
                        tts.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    )

                    // 错误提示
                    if let err = tts.lastError {
                        Text(err)
                            .font(.footnote)
                            .foregroundColor(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                Spacer()
            }
            .padding()
            .navigationTitle("MiniReadAloud")
        }
    }

    /// 把内部的 voice_id 映射成对用户更友好的名字
    private func humanReadableVoiceName(_ id: String) -> String {
        switch id {
        // 女声
        case "female-yujie":
            return "女声 · 御姐"
        case "female-shaonv":
            return "女声 · 少女"
        case "female-chengshu":
            return "女声 · 成熟"
        case "female-tianmei":
            return "女声 · 甜美"

        // 男声
        case "male-qn-qingse":
            return "男声 · 清澈青年"
        case "male-qn-jingying":
            return "男声 · 商务青年"
        case "male-qn-badao":
            return "男声 · 霸道青年"
        case "male-qn-daxuesheng":
            return "男声 · 大学生"

        // 主持 / 有声书
        case "presenter_male":
            return "旁白 · 男声主持"
        case "presenter_female":
            return "旁白 · 女声主持"
        case "audiobook_male_1":
            return "有声书 · 男声"
        case "audiobook_female_1":
            return "有声书 · 女声"

        default:
            return id
        }
    }
}
