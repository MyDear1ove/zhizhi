import Foundation
import zlib

public enum ZipError: Error, LocalizedError {
    case invalidArchive
    case encrypted
    case entryNotFound(String)
    case unsupportedCompression(Int)
    case corruptEntry(String)
    case tooLarge

    public var errorDescription: String? {
        switch self {
        case .invalidArchive: return "压缩包结构不完整或已损坏。"
        case .encrypted: return "压缩包带有密码保护。"
        case .entryNotFound(let name): return "压缩包中缺少 \(name)。"
        case .unsupportedCompression(let method): return "压缩包使用了不支持的压缩方式（\(method)）。"
        case .corruptEntry(let name): return "压缩包中的 \(name) 无法解开。"
        case .tooLarge: return "压缩包内容过大。"
        }
    }
}

public struct ZipEntry {
    public let name: String
    public let method: UInt16
    public let flags: UInt16
    public let crc32: UInt32
    public let compressedSize: Int
    public let uncompressedSize: Int
    public let localHeaderOffset: Int
}

/// A compact ZIP reader supporting stored and raw-deflate entries. EPUB and
/// DOCX files are ZIP archives, so this keeps the reader self-contained and
/// independent of external command-line tools.
public final class ZipArchive {
    private let bytes: [UInt8]
    private let order: [ZipEntry]
    private var lookup: [String: Int] = [:]
    private var lowerLookup: [String: Int] = [:]

    public init(data: Data) throws {
        self.bytes = [UInt8](data)
        guard bytes.count >= 22 else { throw ZipError.invalidArchive }

        // End of central directory: scan backwards because a ZIP comment may
        // contain arbitrary bytes, including the signature itself.
        var eocd = -1
        let lowest = max(0, bytes.count - 22 - 65535)
        var p = bytes.count - 22
        while p >= lowest {
            if Self.u32(bytes, p) == 0x06054b50 {
                let commentLength = Int(Self.u16(bytes, p + 20))
                if p + 22 + commentLength <= bytes.count {
                    eocd = p
                    break
                }
            }
            p -= 1
        }
        guard eocd >= 0 else { throw ZipError.invalidArchive }

        var entryCount = Int(Self.u16(bytes, eocd + 10))
        var centralSize = Int(Self.u32(bytes, eocd + 12))
        var centralOffset = Int(Self.u32(bytes, eocd + 16))

        if entryCount == 0xFFFF || centralSize == 0xFFFFFFFF || centralOffset == 0xFFFFFFFF {
            // ZIP64 locator sits immediately before the classic EOCD record.
            let loc = eocd - 20
            if loc >= 0, Self.u32(bytes, loc) == 0x07064b50 {
                let z64 = Int(Self.u64(bytes, loc + 8))
                if z64 >= 0, z64 + 56 <= bytes.count, Self.u32(bytes, z64) == 0x06064b50 {
                    entryCount = Int(Self.u64(bytes, z64 + 32))
                    centralSize = Int(Self.u64(bytes, z64 + 40))
                    centralOffset = Int(Self.u64(bytes, z64 + 48))
                }
            }
        }

        guard entryCount >= 0, centralOffset >= 0, centralSize >= 0,
              centralOffset <= bytes.count, centralOffset + centralSize <= bytes.count else {
            throw ZipError.invalidArchive
        }

        var entries: [ZipEntry] = []
        entries.reserveCapacity(entryCount)
        var cursor = centralOffset
        for _ in 0..<entryCount {
            guard cursor + 46 <= bytes.count, Self.u32(bytes, cursor) == 0x02014b50 else {
                throw ZipError.invalidArchive
            }
            let flags = Self.u16(bytes, cursor + 8)
            let method = Self.u16(bytes, cursor + 10)
            let crc = Self.u32(bytes, cursor + 16)
            var compressed = Int(Self.u32(bytes, cursor + 20))
            var uncompressed = Int(Self.u32(bytes, cursor + 24))
            let nameLength = Int(Self.u16(bytes, cursor + 28))
            let extraLength = Int(Self.u16(bytes, cursor + 30))
            let commentLength = Int(Self.u16(bytes, cursor + 32))
            var localOffset = Int(Self.u32(bytes, cursor + 42))
            let headerEnd = cursor + 46 + nameLength + extraLength + commentLength
            guard cursor + 46 + nameLength <= bytes.count, headerEnd <= bytes.count else {
                throw ZipError.invalidArchive
            }
            let nameBytes = Array(bytes[(cursor + 46)..<(cursor + 46 + nameLength)])
            var name = Self.decodeName(nameBytes, utf8Flag: flags & 0x0800 != 0)
            name = Self.normalize(name)

            if compressed == 0xFFFFFFFF || uncompressed == 0xFFFFFFFF || localOffset == 0xFFFFFFFF {
                let extraStart = cursor + 46 + nameLength
                let extraEnd = extraStart + extraLength
                guard extraEnd <= bytes.count, let z = Self.parseZip64Extra(bytes, extraStart, extraEnd, compressed, uncompressed, localOffset) else {
                    throw ZipError.invalidArchive
                }
                compressed = z.compressed
                uncompressed = z.uncompressed
                localOffset = z.localOffset
            }
            guard compressed >= 0, uncompressed >= 0, compressed <= bytes.count, uncompressed <= 512 * 1024 * 1024 else {
                throw ZipError.tooLarge
            }
            entries.append(ZipEntry(
                name: name,
                method: method,
                flags: flags,
                crc32: crc,
                compressedSize: compressed,
                uncompressedSize: uncompressed,
                localHeaderOffset: localOffset
            ))
            cursor = headerEnd
        }

        self.order = entries
        for (idx, entry) in entries.enumerated() {
            if lookup[entry.name] == nil { lookup[entry.name] = idx }
            let lower = entry.name.lowercased()
            if lowerLookup[lower] == nil { lowerLookup[lower] = idx }
        }
    }

    public var entries: [ZipEntry] { order }
    public var names: [String] { order.map(\.name) }

    public func entry(named rawName: String) -> ZipEntry? {
        var candidates: [String] = []
        let normalized = Self.normalize(rawName)
        candidates.append(normalized)
        if let decoded = normalized.removingPercentEncoding, decoded != normalized {
            candidates.append(Self.normalize(decoded))
        }
        if let decoded = rawName.removingPercentEncoding, decoded != rawName {
            candidates.append(Self.normalize(decoded))
        }
        for candidate in candidates {
            if let idx = lookup[candidate] { return order[idx] }
            if let idx = lowerLookup[candidate.lowercased()] { return order[idx] }
        }
        return nil
    }

    public func contains(_ name: String) -> Bool {
        entry(named: name) != nil
    }

    public func data(for rawName: String) throws -> Data {
        guard let entry = entry(named: rawName) else {
            throw ZipError.entryNotFound(rawName)
        }
        if entry.flags & 0x0001 != 0 { throw ZipError.encrypted }
        let p = entry.localHeaderOffset
        guard p >= 0, p + 30 <= bytes.count, Self.u32(bytes, p) == 0x04034b50 else {
            throw ZipError.corruptEntry(entry.name)
        }
        let nameLength = Int(Self.u16(bytes, p + 26))
        let extraLength = Int(Self.u16(bytes, p + 28))
        let dataStart = p + 30 + nameLength + extraLength
        guard dataStart >= 0, dataStart <= bytes.count,
              entry.compressedSize <= bytes.count - dataStart else {
            throw ZipError.corruptEntry(entry.name)
        }
        let dataEnd = dataStart + entry.compressedSize
        let compressed = Data(bytes[dataStart..<dataEnd])

        let output: Data
        switch entry.method {
        case 0:
            output = compressed
        case 8:
            do {
                output = try Self.inflateRaw(compressed, expectedSize: entry.uncompressedSize)
            } catch {
                throw ZipError.corruptEntry(entry.name)
            }
        default:
            throw ZipError.unsupportedCompression(Int(entry.method))
        }
        guard output.count == entry.uncompressedSize else {
            throw ZipError.corruptEntry(entry.name)
        }
        if entry.crc32 != 0 {
            let actual = output.withUnsafeBytes { raw -> UInt32 in
                guard let base = raw.bindMemory(to: Bytef.self).baseAddress, output.count > 0 else { return 0 }
                return UInt32(crc32(0, base, uInt(output.count)))
            }
            if actual != entry.crc32 {
                throw ZipError.corruptEntry(entry.name)
            }
        }
        return output
    }

    public func string(for name: String) throws -> String {
        let data = try data(for: name)
        if let s = String(data: data, encoding: .utf8) { return s }
        return TextDecoder.decode(data)
    }

    // MARK: - Helpers

    private static func normalize(_ name: String) -> String {
        var s = name.replacingOccurrences(of: "\\", with: "/")
        while s.hasPrefix("./") { s.removeFirst(2) }
        while s.hasPrefix("/") { s.removeFirst() }
        return s
    }

    private static func decodeName(_ bytes: [UInt8], utf8Flag: Bool) -> String {
        let data = Data(bytes)
        if let s = String(data: data, encoding: .utf8) { return s }
        if utf8Flag { return String(decoding: bytes, as: UTF8.self) }
        return TextDecoder.decode(data)
    }

    private static func parseZip64Extra(
        _ bytes: [UInt8],
        _ start: Int,
        _ end: Int,
        _ compressed: Int,
        _ uncompressed: Int,
        _ localOffset: Int
    ) -> (compressed: Int, uncompressed: Int, localOffset: Int)? {
        var p = start
        while p + 4 <= end {
            let tag = u16(bytes, p)
            let size = Int(u16(bytes, p + 2))
            let body = p + 4
            guard body + size <= end else { return nil }
            if tag == 0x0001 {
                var q = body
                let bodyEnd = body + size
                var comp = compressed
                var uncomp = uncompressed
                var offset = localOffset
                if uncompressed == 0xFFFFFFFF {
                    guard q + 8 <= bodyEnd else { return nil }
                    uncomp = Int(u64(bytes, q)); q += 8
                }
                if compressed == 0xFFFFFFFF {
                    guard q + 8 <= bodyEnd else { return nil }
                    comp = Int(u64(bytes, q)); q += 8
                }
                if localOffset == 0xFFFFFFFF {
                    guard q + 8 <= bodyEnd else { return nil }
                    offset = Int(u64(bytes, q)); q += 8
                }
                return (comp, uncomp, offset)
            }
            p = body + size
        }
        return nil
    }

    private static func inflateRaw(_ input: Data, expectedSize: Int) throws -> Data {
        var stream = z_stream()
        let initResult = inflateInit2_(
            &stream,
            -MAX_WBITS,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard initResult == Z_OK else { throw ZipError.corruptEntry("deflate") }
        defer { inflateEnd(&stream) }

        let inputBytes = [UInt8](input)
        let capacity = max(expectedSize + 64, 1024)
        var output = [UInt8](repeating: 0, count: capacity)
        var status: Int32 = Z_OK

        inputBytes.withUnsafeBufferPointer { inPtr in
            output.withUnsafeMutableBufferPointer { outPtr in
                stream.next_in = UnsafeMutablePointer(mutating: inPtr.baseAddress)
                stream.avail_in = uInt(inPtr.count)
                stream.next_out = outPtr.baseAddress
                stream.avail_out = uInt(outPtr.count)
                status = inflate(&stream, Z_FINISH)
            }
        }
        guard status == Z_STREAM_END else { throw ZipError.corruptEntry("deflate") }
        let produced = Int(stream.total_out)
        guard produced <= capacity else { throw ZipError.corruptEntry("deflate") }
        return Data(output.prefix(produced))
    }

    private static func u16(_ b: [UInt8], _ offset: Int) -> UInt16 {
        guard offset >= 0, offset + 2 <= b.count else { return 0 }
        return UInt16(b[offset]) | (UInt16(b[offset + 1]) << 8)
    }

    private static func u32(_ b: [UInt8], _ offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= b.count else { return 0 }
        return UInt32(b[offset])
            | (UInt32(b[offset + 1]) << 8)
            | (UInt32(b[offset + 2]) << 16)
            | (UInt32(b[offset + 3]) << 24)
    }

    private static func u64(_ b: [UInt8], _ offset: Int) -> UInt64 {
        guard offset >= 0, offset + 8 <= b.count else { return 0 }
        var value: UInt64 = 0
        for i in 0..<8 {
            value |= UInt64(b[offset + i]) << UInt64(i * 8)
        }
        return value
    }
}
