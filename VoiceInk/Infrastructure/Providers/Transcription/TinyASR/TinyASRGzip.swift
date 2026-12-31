import Compression
import Foundation

/// Decompresses the gzip archives TinyASR models are published in. Apple's Compression framework inflates the raw
/// DEFLATE body only, so the gzip header is skipped here and the size and CRC-32 in its trailer are checked.
enum GzipDecoder {
    enum DecodeError: LocalizedError {
        case notGzip
        case damaged
        case sizeMismatch
        case checksumMismatch

        var errorDescription: String? {
            switch self {
            case .notGzip:
                return String(localized: "The file is not a gzip archive.")
            case .damaged:
                return String(localized: "The gzip archive is damaged.")
            case .sizeMismatch, .checksumMismatch:
                return String(localized: "The gzip archive did not decompress to the contents its trailer describes.")
            }
        }
    }

    static func gunzip(fileAt source: URL, to destination: URL) throws {
        let archive = try Data(contentsOf: source, options: .mappedIfSafe)
        let layout = try layout(of: archive)

        guard FileManager.default.createFile(atPath: destination.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }

        let bufferCapacity = 1 << 20
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferCapacity)
        defer { buffer.deallocate() }

        var checksum = CRC32()
        var decompressedByteCount: UInt64 = 0

        try archive.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { throw DecodeError.notGzip }
            var stream = compression_stream(dst_ptr: buffer, dst_size: 0, src_ptr: buffer, src_size: 0, state: nil)
            guard compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK
            else { throw DecodeError.damaged }
            defer { compression_stream_destroy(&stream) }
            // Initialization clears the buffers, so they are attached afterwards.
            stream.src_ptr = base.advanced(by: layout.deflateOffset)
            stream.src_size = layout.deflateByteCount
            stream.dst_ptr = buffer
            stream.dst_size = bufferCapacity

            while true {
                let status = compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                guard status != COMPRESSION_STATUS_ERROR else { throw DecodeError.damaged }

                let producedByteCount = bufferCapacity - stream.dst_size
                if producedByteCount > 0 {
                    checksum.update(UnsafeRawBufferPointer(start: buffer, count: producedByteCount))
                    decompressedByteCount += UInt64(producedByteCount)
                    try output.write(contentsOf: UnsafeRawBufferPointer(start: buffer, count: producedByteCount))
                    stream.dst_ptr = buffer
                    stream.dst_size = bufferCapacity
                }
                if status == COMPRESSION_STATUS_END { break }
                // The whole body is handed over at once, so running dry with nothing produced means truncation.
                guard stream.src_size > 0 || producedByteCount > 0 else { throw DecodeError.damaged }
            }
        }

        guard decompressedByteCount == UInt64(layout.expectedByteCount) else { throw DecodeError.sizeMismatch }
        guard checksum.value == layout.expectedChecksum else { throw DecodeError.checksumMismatch }
    }

    private struct Layout {
        let deflateOffset: Int
        let deflateByteCount: Int
        let expectedByteCount: UInt32
        let expectedChecksum: UInt32
    }

    /// gzip (RFC 1952): a 10-byte header, optional fields, the DEFLATE body, then CRC-32 and the size mod 2^32.
    private static func layout(of archive: Data) throws -> Layout {
        guard archive.count >= 18 else { throw DecodeError.notGzip }
        let byte = { (offset: Int) -> UInt8 in archive[archive.startIndex + offset] }
        guard byte(0) == 0x1F, byte(1) == 0x8B, byte(2) == 8 else { throw DecodeError.notGzip }
        let flags = byte(3)

        var offset = 10
        if flags & 0x04 != 0 {
            guard archive.count >= offset + 2 else { throw DecodeError.damaged }
            offset += 2 + (Int(byte(offset)) | Int(byte(offset + 1)) << 8)
        }
        for flag in [UInt8(0x08), UInt8(0x10)] where flags & flag != 0 {
            while offset < archive.count, byte(offset) != 0 { offset += 1 }
            guard offset < archive.count else { throw DecodeError.damaged }
            offset += 1
        }
        if flags & 0x02 != 0 { offset += 2 }

        let trailerOffset = archive.count - 8
        guard trailerOffset >= offset else { throw DecodeError.damaged }
        func littleEndian32(_ at: Int) -> UInt32 {
            (0..<4).reduce(UInt32(0)) { $0 | UInt32(byte(at + $1)) << (8 * UInt32($1)) }
        }
        return Layout(
            deflateOffset: offset,
            deflateByteCount: trailerOffset - offset,
            expectedByteCount: littleEndian32(trailerOffset + 4),
            expectedChecksum: littleEndian32(trailerOffset)
        )
    }
}

/// CRC-32 as gzip uses it (IEEE 802.3, reflected).
private struct CRC32 {
    private static let table: [UInt32] = (0..<256).map { index in
        var value = UInt32(index)
        for _ in 0..<8 { value = value & 1 == 1 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1 }
        return value
    }

    private var state: UInt32 = 0xFFFF_FFFF

    var value: UInt32 { state ^ 0xFFFF_FFFF }

    mutating func update(_ bytes: UnsafeRawBufferPointer) {
        for byte in bytes {
            state = Self.table[Int((state ^ UInt32(byte)) & 0xFF)] ^ (state >> 8)
        }
    }
}
