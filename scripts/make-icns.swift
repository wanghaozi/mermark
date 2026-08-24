import Foundation

struct IconChunk {
    let type: String
    let fileName: String
}

let chunks = [
    IconChunk(type: "icp4", fileName: "icon_16x16.png"),
    IconChunk(type: "icp5", fileName: "icon_32x32.png"),
    IconChunk(type: "icp6", fileName: "icon_32x32@2x.png"),
    IconChunk(type: "ic07", fileName: "icon_128x128.png"),
    IconChunk(type: "ic08", fileName: "icon_256x256.png"),
    IconChunk(type: "ic09", fileName: "icon_512x512.png"),
    IconChunk(type: "ic10", fileName: "icon_512x512@2x.png")
]

guard CommandLine.arguments.count == 3 else {
    FileHandle.standardError.write(Data("Usage: make-icns <iconset-directory> <output.icns>\n".utf8))
    exit(2)
}

let inputDirectory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let outputURL = URL(fileURLWithPath: CommandLine.arguments[2])
var encodedChunks = Data()

func appendFourCC(_ value: String, to data: inout Data) throws {
    guard let bytes = value.data(using: .ascii), bytes.count == 4 else {
        throw NSError(domain: "MermarkIcon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid four-character code: \(value)"])
    }
    data.append(bytes)
}

func appendBigEndian(_ value: UInt32, to data: inout Data) {
    var bigEndian = value.bigEndian
    withUnsafeBytes(of: &bigEndian) { data.append(contentsOf: $0) }
}

for chunk in chunks {
    let fileURL = inputDirectory.appendingPathComponent(chunk.fileName)
    let imageData = try Data(contentsOf: fileURL)
    try appendFourCC(chunk.type, to: &encodedChunks)
    appendBigEndian(UInt32(imageData.count + 8), to: &encodedChunks)
    encodedChunks.append(imageData)
}

var output = Data()
try appendFourCC("icns", to: &output)
appendBigEndian(UInt32(encodedChunks.count + 8), to: &output)
output.append(encodedChunks)
try output.write(to: outputURL, options: .atomic)

print("Created \(outputURL.path) (\(output.count) bytes)")
