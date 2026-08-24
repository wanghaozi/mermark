import SwiftUI

struct SettingsView: View {
    @AppStorage("previewDebounceMilliseconds") private var previewDebounceMilliseconds = 150.0
    @EnvironmentObject private var fontManager: FontManager

    var body: some View {
        Form {
            Section("字体") {
                HStack {
                    Text("字号")
                    Slider(value: $fontManager.editorFontSize, in: 8...32, step: 1)
                    Text("\(Int(fontManager.editorFontSize)) pt")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 58, alignment: .trailing)
                }
                HStack(spacing: 8) {
                    Button("放大") { fontManager.increaseFontSize() }
                        .keyboardShortcut("+", modifiers: .command)
                    Button("缩小") { fontManager.decreaseFontSize() }
                        .keyboardShortcut("-", modifiers: .command)
                    Button("重置") { fontManager.resetFontSize() }
                        .keyboardShortcut("0", modifiers: .command)
                    Spacer()
                }
            }

            Section("预览") {
                HStack {
                    Text("刷新延迟")
                    Slider(value: $previewDebounceMilliseconds, in: 80...600, step: 10)
                    Text("\(Int(previewDebounceMilliseconds)) ms")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 58, alignment: .trailing)
                }
            }

            Section("兼容组件") {
                LabeledContent("Markdown", value: "markdown-it 14.1.0")
                LabeledContent("Mermaid", value: "11.17.0")
                LabeledContent("GitHub CSS", value: "5.9.0")
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 340)
        .padding()
    }
}
