import Compression
import Foundation

// ZIP minimale senza dipendenze: scrive voci "store" o "deflate" (Compression di sistema, DEFLATE grezzo)
// e legge gli ZIP fatti da java.util.zip di Android (anche con il descrittore dei dati dopo la voce),
// usando la directory centrale. Niente ZIP64 né cifratura: non servono per i backup di Tratto.

enum ZipError: LocalizedError {
    case notZip, unsupported(String), corrupt(String), io
    var errorDescription: String? {
        switch self {
        case .notZip: return "Il file non è un archivio ZIP"
        case .unsupported(let s): return "Archivio non supportato: \(s)"
        case .corrupt(let s): return "Archivio danneggiato: \(s)"
        case .io: return "Errore di scrittura"
        }
    }
}

enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = c & 1 != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func checksum(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFFFFFF
        data.withUnsafeBytes { (p: UnsafeRawBufferPointer) in
            for b in p { c = table[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
        }
        return c ^ 0xFFFFFFFF
    }
}

enum Deflate {
    /// DEFLATE grezzo (RFC 1951); nil se non conviene o non riesce.
    static func compress(_ src: Data) -> Data? {
        guard src.count > 64 else { return nil }
        let cap = src.count + src.count / 8 + 1024
        var dst = Data(count: cap)
        let n = dst.withUnsafeMutableBytes { (d: UnsafeMutableRawBufferPointer) -> Int in
            src.withUnsafeBytes { (s: UnsafeRawBufferPointer) -> Int in
                compression_encode_buffer(d.bindMemory(to: UInt8.self).baseAddress!, cap,
                                          s.bindMemory(to: UInt8.self).baseAddress!, src.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard n > 0, n < src.count else { return nil }
        dst.count = n
        return dst
    }

    static func decompress(_ src: Data, size: Int) throws -> Data {
        if size == 0 { return Data() }
        var dst = Data(count: size)
        let n = dst.withUnsafeMutableBytes { (d: UnsafeMutableRawBufferPointer) -> Int in
            src.withUnsafeBytes { (s: UnsafeRawBufferPointer) -> Int in
                guard let sb = s.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(d.bindMemory(to: UInt8.self).baseAddress!, size, sb, src.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard n == size else { throw ZipError.corrupt("dati compressi non validi") }
        return dst
    }
}

/// Scrive un archivio ZIP su file, una voce alla volta.
final class ZipWriter {
    private struct Entry { var name: Data; var method: UInt16; var time: UInt16; var date: UInt16
        var crc: UInt32; var csize: UInt32; var usize: UInt32; var offset: UInt32 }

    private let h: FileHandle
    private var entries: [Entry] = []
    private var offset: UInt64 = 0

    init(url: URL) throws {
        FileManager.default.createFile(atPath: url.path, contents: nil)
        guard let h = FileHandle(forWritingAtPath: url.path) else { throw ZipError.io }
        h.truncateFile(atOffset: 0)
        self.h = h
    }

    private func put(_ d: Data) { h.write(d); offset += UInt64(d.count) }

    /// Aggiunge una voce; `date` = data di modifica da salvare nell'archivio.
    func add(_ name: String, data: Data, date: Date = Date()) throws {
        let packed = Deflate.compress(data)
        let method: UInt16 = packed == nil ? 0 : 8
        let body = packed ?? data
        guard offset < 0xFFFF_FFFF, data.count < 0xFFFF_FFFF else { throw ZipError.unsupported("archivio troppo grande") }
        let (t, d) = ZipWriter.dosTime(date)
        let e = Entry(name: Data(name.utf8), method: method, time: t, date: d, crc: CRC32.checksum(data),
                      csize: UInt32(body.count), usize: UInt32(data.count), offset: UInt32(offset))
        var w = LE()
        w.u32(0x04034b50); w.u16(20); w.u16(0x0800); w.u16(e.method); w.u16(e.time); w.u16(e.date)
        w.u32(e.crc); w.u32(e.csize); w.u32(e.usize); w.u16(UInt16(e.name.count)); w.u16(0)
        w.d.append(e.name)
        put(w.d)
        put(body)
        entries.append(e)
    }

    func addFile(_ name: String, url: URL) throws {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
        try add(name, data: data, date: date)
    }

    func finish() throws {
        let cdStart = offset
        for e in entries {
            var w = LE()
            w.u32(0x02014b50); w.u16(20); w.u16(20); w.u16(0x0800); w.u16(e.method); w.u16(e.time); w.u16(e.date)
            w.u32(e.crc); w.u32(e.csize); w.u32(e.usize); w.u16(UInt16(e.name.count)); w.u16(0); w.u16(0)
            w.u16(0); w.u16(0); w.u32(0); w.u32(e.offset)
            w.d.append(e.name)
            put(w.d)
        }
        let cdSize = offset - cdStart
        var w = LE()
        w.u32(0x06054b50); w.u16(0); w.u16(0); w.u16(UInt16(min(entries.count, 0xFFFF)))
        w.u16(UInt16(min(entries.count, 0xFFFF))); w.u32(UInt32(cdSize)); w.u32(UInt32(cdStart)); w.u16(0)
        put(w.d)
        h.synchronizeFile()
        h.closeFile()
    }

    static func dosTime(_ date: Date) -> (UInt16, UInt16) {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let y = max(1980, c.year ?? 1980)
        let hh: Int = c.hour ?? 0, mi: Int = c.minute ?? 0, ss: Int = c.second ?? 0
        let mo: Int = c.month ?? 1, dd: Int = c.day ?? 1
        let t = UInt16(truncatingIfNeeded: (hh << 11) | (mi << 5) | (ss / 2))
        let d = UInt16(truncatingIfNeeded: ((y - 1980) << 9) | (mo << 5) | dd)
        return (t, d)
    }

    private struct LE {
        var d = Data()
        mutating func u16(_ v: UInt16) { d.append(UInt8(v & 0xFF)); d.append(UInt8(v >> 8)) }
        mutating func u32(_ v: UInt32) { u16(UInt16(v & 0xFFFF)); u16(UInt16(v >> 16)) }
    }
}

/// Legge un archivio ZIP dalla directory centrale.
final class ZipReader {
    struct Entry {
        let name: String
        let method: UInt16
        let flags: UInt16
        let csize: Int
        let usize: Int
        let localOffset: Int
        var isDirectory: Bool { name.hasSuffix("/") }
    }

    private let data: Data
    private(set) var entries: [Entry] = []

    init(url: URL) throws {
        data = try Data(contentsOf: url, options: .mappedIfSafe)
        try parse()
    }

    init(data: Data) throws {
        self.data = data
        try parse()
    }

    private func u16(_ i: Int) -> Int { Int(data[data.startIndex + i]) | Int(data[data.startIndex + i + 1]) << 8 }
    private func u32(_ i: Int) -> Int { u16(i) | u16(i + 2) << 16 }

    private func parse() throws {
        let n = data.count
        guard n >= 22 else { throw ZipError.notZip }
        // fine della directory centrale: cercata dalla fine (il commento è lungo al massimo 65535 byte)
        var eocd = -1
        var i = n - 22
        let stop = max(0, n - 22 - 65535)
        while i >= stop {
            if u32(i) == 0x06054b50 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw ZipError.notZip }
        let count = u16(eocd + 10)
        var p = u32(eocd + 16)
        if count == 0xFFFF || p == 0xFFFF_FFFF { throw ZipError.unsupported("ZIP64") }
        for _ in 0..<count {
            guard p + 46 <= n, u32(p) == 0x02014b50 else { throw ZipError.corrupt("directory centrale") }
            let flags = u16(p + 8), method = u16(p + 10)
            let csize = u32(p + 20), usize = u32(p + 24)
            let nl = u16(p + 28), el = u16(p + 30), cl = u16(p + 32)
            let off = u32(p + 42)
            guard p + 46 + nl <= n else { throw ZipError.corrupt("nome") }
            let nameData = data.subdata(in: data.startIndex + p + 46 ..< data.startIndex + p + 46 + nl)
            let name = String(data: nameData, encoding: .utf8) ?? String(decoding: nameData, as: UTF8.self)
            entries.append(Entry(name: name, method: UInt16(method), flags: UInt16(flags), csize: csize, usize: usize, localOffset: off))
            p += 46 + nl + el + cl
        }
    }

    func read(_ e: Entry) throws -> Data {
        if e.flags & 1 != 0 { throw ZipError.unsupported("voce cifrata") }
        let p = e.localOffset
        guard p + 30 <= data.count, u32(p) == 0x04034b50 else { throw ZipError.corrupt("intestazione locale") }
        let start = p + 30 + u16(p + 26) + u16(p + 28)
        guard start + e.csize <= data.count else { throw ZipError.corrupt("voce troncata") }
        let body = data.subdata(in: data.startIndex + start ..< data.startIndex + start + e.csize)
        switch e.method {
        case 0: return body
        case 8: return try Deflate.decompress(body, size: e.usize)
        default: throw ZipError.unsupported("compressione \(e.method)")
        }
    }
}
