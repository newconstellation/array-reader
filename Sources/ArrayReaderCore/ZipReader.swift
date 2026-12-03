import Foundation
#if canImport(Compression)
import Compression
#endif

/// Minimal reader for one entry of a ZIP (or ZIP64) archive, enough to pull an
/// XML file out of a design-software project without unpacking the rest
/// (MAPP 3D projects can carry 100+ MB of embedded drawings).
public enum ZipReader {
    public enum ZipError: LocalizedError {
        case notAZip, entryNotFound(String), unsupportedCompression(Int), corrupt, inflateUnavailable

        public var errorDescription: String? {
            switch self {
            case .notAZip: return "The file isn't a ZIP archive."
            case .entryNotFound(let n): return "The file has no \(n) inside it."
            case .unsupportedCompression(let m): return "Unsupported compression method \(m)."
            case .corrupt: return "The file looks damaged."
            case .inflateUnavailable: return "Decompression isn't available on this platform."
            }
        }
    }

    public struct Entry: Sendable {
        public var name: String
        var method: Int
        var compressedSize: Int
        var uncompressedSize: Int
        var localHeaderOffset: Int
    }

    /// Lists entries from the central directory.
    public static func entries(in data: Data) throws -> [Entry] {
        let b = Bytes(data)
        guard b.count >= 22 else { throw ZipError.notAZip }

        // End of central directory record, searched backwards past any comment.
        var eocd = -1
        var i = b.count - 22
        let lowest = max(0, b.count - 22 - 65_535)
        while i >= lowest {
            if b.u32(i) == 0x0605_4b50 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw ZipError.notAZip }

        var count = b.u16(eocd + 10)
        var cdOffset = b.u32(eocd + 16)
        if count == 0xFFFF || cdOffset == 0xFFFF_FFFF {
            // ZIP64: locator sits just before the EOCD record.
            let locator = eocd - 20
            guard locator >= 0, b.u32(locator) == 0x0706_4b50 else { throw ZipError.corrupt }
            let z = b.u64(locator + 8)
            guard z + 56 <= b.count, b.u32(z) == 0x0606_4b50 else { throw ZipError.corrupt }
            count = b.u64(z + 32)
            cdOffset = b.u64(z + 48)
        }

        var entries: [Entry] = []
        var p = cdOffset
        for _ in 0..<count {
            guard p + 46 <= b.count, b.u32(p) == 0x0201_4b50 else { throw ZipError.corrupt }
            let method = b.u16(p + 10)
            var compressed = b.u32(p + 20), uncompressed = b.u32(p + 24)
            let nameLen = b.u16(p + 28), extraLen = b.u16(p + 30), commentLen = b.u16(p + 32)
            var offset = b.u32(p + 42)
            guard p + 46 + nameLen + extraLen <= b.count else { throw ZipError.corrupt }
            let name = String(decoding: data[(data.startIndex + p + 46)..<(data.startIndex + p + 46 + nameLen)], as: UTF8.self)

            // ZIP64 extra field (id 1) holds whichever sizes overflowed, in this order.
            var e = p + 46 + nameLen
            let extraEnd = e + extraLen
            while e + 4 <= extraEnd {
                let id = b.u16(e), size = b.u16(e + 2)
                if id == 1 {
                    var q = e + 4
                    if uncompressed == 0xFFFF_FFFF { uncompressed = b.u64(q); q += 8 }
                    if compressed == 0xFFFF_FFFF { compressed = b.u64(q); q += 8 }
                    if offset == 0xFFFF_FFFF { offset = b.u64(q) }
                }
                e += 4 + size
            }
            entries.append(Entry(name: name, method: method, compressedSize: compressed,
                                 uncompressedSize: uncompressed, localHeaderOffset: offset))
            p += 46 + nameLen + extraLen + commentLen
        }
        return entries
    }

    public static func extract(_ name: String, from data: Data) throws -> Data {
        guard let entry = try entries(in: data).first(where: { $0.name == name }) else {
            throw ZipError.entryNotFound(name)
        }
        let b = Bytes(data)
        let lh = entry.localHeaderOffset
        guard lh + 30 <= b.count, b.u32(lh) == 0x0403_4b50 else { throw ZipError.corrupt }
        let start = lh + 30 + b.u16(lh + 26) + b.u16(lh + 28)
        guard start + entry.compressedSize <= b.count else { throw ZipError.corrupt }
        let payload = data[(data.startIndex + start)..<(data.startIndex + start + entry.compressedSize)]

        switch entry.method {
        case 0: return Data(payload)
        case 8: return try inflate(Data(payload), size: entry.uncompressedSize)
        default: throw ZipError.unsupportedCompression(entry.method)
        }
    }

    /// Raw DEFLATE (no zlib header), as stored in ZIP entries.
    static func inflate(_ input: Data, size: Int) throws -> Data {
        #if canImport(Compression)
        guard size > 0 else { return Data() }
        var output = Data(count: size)
        let written = output.withUnsafeMutableBytes { (dst: UnsafeMutableRawBufferPointer) -> Int in
            input.withUnsafeBytes { (src: UnsafeRawBufferPointer) -> Int in
                compression_decode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, size,
                                          src.bindMemory(to: UInt8.self).baseAddress!, input.count,
                                          nil, COMPRESSION_ZLIB)
            }
        }
        guard written == size else { throw ZipError.corrupt }
        return output
        #else
        throw ZipError.inflateUnavailable
        #endif
    }

    /// Little-endian reads by absolute offset from the start of the data.
    struct Bytes {
        let data: Data
        init(_ data: Data) { self.data = data }
        var count: Int { data.count }
        func u8(_ o: Int) -> Int { Int(data[data.startIndex + o]) }
        func u16(_ o: Int) -> Int { u8(o) | u8(o + 1) << 8 }
        func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 }
        func u64(_ o: Int) -> Int { u32(o) | u32(o + 4) << 32 }
    }
}
