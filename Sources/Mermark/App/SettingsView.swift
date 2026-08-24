import SwiftUI

struct SettingsView: View {
    @AppStorage("previewDebounceMilliseconds") private var previewDebounceMilliseconds = 150.0

    var body: some View {
        Form {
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
        .frame(width: 480, height: 260)
        .padding()
    }
}
