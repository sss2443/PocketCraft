import Foundation
import Compression

// MARK: - 保留目录结构的 zip 解包（地图包需要这个，原来的 MiniZip 是拍平的）

enum ZipError: LocalizedError {
    case bad(String)

    var errorDescription: String? {
        switch self {
        case let .bad(what): return "解包失败：\(what)"
        }
    }
}

enum ZipArchive {
    static func extract(_ archive: URL, to destination: URL) throws {
        let data = try Data(contentsOf: archive, options: .mappedIfSafe)
        let bytes = [UInt8](data)
        guard bytes.count > 22 else { throw ZipError.bad("文件太小") }

        guard let eocd = findEOCD(bytes) else { throw ZipError.bad("找不到 zip 目录尾") }
        let count = Int(readU16(bytes, eocd + 10))
        let directoryOffset = Int(readU32(bytes, eocd + 16))
        guard directoryOffset > 0, directoryOffset < bytes.count else { throw ZipError.bad("目录偏移不合法") }

        let manager = FileManager.default
        try manager.createDirectory(at: destination, withIntermediateDirectories: true, attributes: nil)

        var cursor = directoryOffset
        for _ in 0..<count {
            guard cursor + 46 <= bytes.count, readU32(bytes, cursor) == 0x02014b50 else { break }
            let method = readU16(bytes, cursor + 10)
            let compressedSize = Int(readU32(bytes, cursor + 20))
            let uncompressedSize = Int(readU32(bytes, cursor + 24))
            let nameLength = Int(readU16(bytes, cursor + 28))
            let extraLength = Int(readU16(bytes, cursor + 30))
            let commentLength = Int(readU16(bytes, cursor + 32))
            let localOffset = Int(readU32(bytes, cursor + 42))

            guard cursor + 46 + nameLength <= bytes.count else { break }
            let nameBytes = Array(bytes[(cursor + 46)..<(cursor + 46 + nameLength)])
            let name = String(decoding: nameBytes, as: UTF8.self)
            cursor += 46 + nameLength + extraLength + commentLength

            guard !name.isEmpty, !name.hasPrefix("__MACOSX/") else { continue }
            let safeName = name.replacingOccurrences(of: "..", with: "_")
            let target = destination.appendingPathComponent(safeName, isDirectory: name.hasSuffix("/"))

            if name.hasSuffix("/") {
                try manager.createDirectory(at: target, withIntermediateDirectories: true, attributes: nil)
                continue
            }

            guard localOffset + 30 <= bytes.count, readU32(bytes, localOffset) == 0x04034b50 else { continue }
            let localNameLength = Int(readU16(bytes, localOffset + 26))
            let localExtraLength = Int(readU16(bytes, localOffset + 28))
            let dataStart = localOffset + 30 + localNameLength + localExtraLength
            guard dataStart + compressedSize <= bytes.count else { continue }

            let payload = Data(bytes[dataStart..<(dataStart + compressedSize)])
            let content: Data
            switch method {
            case 0:
                content = payload
            case 8:
                content = try inflate(payload, expected: uncompressedSize)
            default:
                continue
            }

            try manager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: nil)
            try content.write(to: target, options: .atomic)
        }
    }

    private static func findEOCD(_ bytes: [UInt8]) -> Int? {
        let lowerBound = max(0, bytes.count - 66000)
        var index = bytes.count - 22
        while index >= lowerBound {
            if readU32(bytes, index) == 0x06054b50 {
                return index
            }
            index -= 1
        }
        return nil
    }

    private static func readU16(_ bytes: [UInt8], _ offset: Int) -> UInt16 {
        guard offset + 2 <= bytes.count else { return 0 }
        return UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private static func readU32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        guard offset + 4 <= bytes.count else { return 0 }
        return UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }

    private static func inflate(_ input: Data, expected: Int) throws -> Data {
        guard input.count > 0, expected > 0, expected < 2000000000 else { return Data() }

        var stream = compression_stream(
            dst_ptr: UnsafeMutablePointer<UInt8>(bitPattern: 1)!,
            dst_size: 0,
            src_ptr: UnsafePointer<UInt8>(bitPattern: 1)!,
            src_size: 0,
            state: nil
        )
        guard compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
            throw ZipError.bad("初始化 zlib 失败")
        }
        defer { compression_stream_destroy(&stream) }

        let capacity = 64 * 1024
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
        defer { buffer.deallocate() }

        var output = Data()
        output.reserveCapacity(expected)

        try input.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            stream.src_ptr = base
            stream.src_size = input.count
            while true {
                stream.dst_ptr = buffer
                stream.dst_size = capacity
                let status = compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                if status == COMPRESSION_STATUS_ERROR {
                    throw ZipError.bad("数据损坏")
                }
                let produced = capacity - stream.dst_size
                if produced > 0 {
                    output.append(buffer, count: produced)
                }
                if status == COMPRESSION_STATUS_END { break }
            }
        }
        return output
    }
}

// MARK: - 地图（存档）安装

enum WorldInstaller {
    static func savesDirectory(for instance: GameInstance, paths: RuntimePaths) -> URL {
        paths.instanceDirectory(instance).appendingPathComponent("saves", isDirectory: true)
    }

    static func install(archive: URL, name: String, instance: GameInstance, paths: RuntimePaths) throws -> URL {
        let manager = FileManager.default
        let saves = savesDirectory(for: instance, paths: paths)
        try manager.createDirectory(at: saves, withIntermediateDirectories: true, attributes: nil)

        let working = manager.temporaryDirectory.appendingPathComponent("pc-world-\(UUID().uuidString)", isDirectory: true)
        try? manager.removeItem(at: working)
        try ZipArchive.extract(archive, to: working)
        defer { try? manager.removeItem(at: working) }

        // zip 里可能直接是存档根目录，也可能包了一层文件夹
        let entries = (try? manager.contentsOfDirectory(at: working, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        let hasLevel = manager.fileExists(atPath: working.appendingPathComponent("level.dat").path)
        var source = working
        if !hasLevel, let single = entries.first, entries.count == 1 {
            source = single
        }

        var folderName = sanitize(name.isEmpty ? source.lastPathComponent : name)
        if folderName.isEmpty { folderName = "世界" }
        var destination = saves.appendingPathComponent(folderName, isDirectory: true)
        var suffix = 2
        while manager.fileExists(atPath: destination.path) {
            destination = saves.appendingPathComponent("\(folderName)-\(suffix)", isDirectory: true)
            suffix += 1
        }
        try manager.moveItem(at: source, to: destination)
        return destination
    }

    private static func sanitize(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let banned = CharacterSet(charactersIn: "/\\:*?\"<>|")
        return trimmed.components(separatedBy: banned).joined(separator: "-")
    }
}
