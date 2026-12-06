import CommonCrypto
import CryptoKit
import Foundation

/// 汽水加密音频的解密器 —— `android/app/src/main/java/top/izuna/foliamajor/QishuiAudioDecryptor.java`
/// 的 Swift 直译（Java 版又是 `electron/qishui/qishui-audio-decryptor/` 的移植）。
/// spade_a 两种形态都认：纯 hex 直接当密钥；base64 走 `decryptSpade` 还原。
/// 逐样本偏移、enca→mp4a、flac 剥壳的逻辑与 Java 版逐行对齐，方便对表。
enum QishuiAudioDecryptor {
    struct Result {
        let buffer: [UInt8]
        let flac: Bool
        let sampleCount: Int
    }

    enum DecryptError: Error, LocalizedError {
        case invalid(String)

        var errorDescription: String? {
            if case .invalid(let message) = self { return message }
            return nil
        }
    }

    // MARK: - 密钥

    static func resolveKey(_ spadeA: String) throws -> [UInt8] {
        if spadeA.isEmpty { throw DecryptError.invalid("spade_a is required for decryption.") }
        let isHex = spadeA.range(of: "^[0-9a-fA-F]+$", options: .regularExpression) != nil
        let keyHex = isHex ? spadeA : decryptSpadeA(spadeA)
        if keyHex.isEmpty { throw DecryptError.invalid("Failed to resolve decryption key from spade_a.") }
        return try hexToBytes(keyHex)
    }

    private static func bitCount(_ value: Int) -> Int {
        var current = value
        current = current - ((current >> 1) & 0x55555555)
        current = (current & 0x33333333) + ((current >> 2) & 0x33333333)
        return (((current + (current >> 4)) & 0x0f0f0f0f) * 0x01010101) >> 24
    }

    private static func decodeBase36(_ charCode: UInt8) -> Int {
        if charCode >= 48 && charCode <= 57 { return Int(charCode) - 48 }
        if charCode >= 97 && charCode <= 122 { return Int(charCode) - 97 + 10 }
        return 0xff
    }

    private static func decryptSpadeInner(_ spadeKey: [UInt8]) -> [UInt8] {
        var working = [UInt8(0xfa), UInt8(0x55)]
        working.append(contentsOf: spadeKey)
        var result = [UInt8](repeating: 0, count: spadeKey.count)
        for index in 0 ..< spadeKey.count {
            var value = Int(spadeKey[index] ^ working[index]) - bitCount(index) - 21
            while value < 0 { value += 0xff }
            result[index] = UInt8(value & 0xff)
        }
        return result
    }

    private static func decryptSpade(_ spadeKeyBytes: [UInt8]) -> String {
        if spadeKeyBytes.count < 3 { return "" }
        var padding = Int(spadeKeyBytes[0] ^ spadeKeyBytes[1] ^ spadeKeyBytes[2]) - 48
        if padding < 0 { padding += 256 }
        if spadeKeyBytes.count < padding + 2 { return "" }

        let innerInput = Array(spadeKeyBytes[1 ..< spadeKeyBytes.count - padding])
        let tempBuffer = decryptSpadeInner(innerInput)
        if tempBuffer.isEmpty { return "" }

        let skipBytes = decodeBase36(tempBuffer[0])
        let decodedMessageLength = spadeKeyBytes.count - padding - 2
        let endIndex = 1 + decodedMessageLength - skipBytes
        if endIndex > tempBuffer.count || endIndex < 1 { return "" }
        return String(decoding: tempBuffer[1 ..< endIndex], as: UTF8.self)
    }

    private static func decryptSpadeA(_ spadeA: String) -> String {
        guard let decoded = Data(base64Encoded: spadeA) else { return "" }
        return decryptSpade([UInt8](decoded))
    }

    private static func hexToBytes(_ hex: String) throws -> [UInt8] {
        if hex.count % 2 != 0 { throw DecryptError.invalid("Hex string length must be even.") }
        var out = [UInt8]()
        out.reserveCapacity(hex.count / 2)
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index ..< next], radix: 16) else {
                throw DecryptError.invalid("Invalid hex key.")
            }
            out.append(byte)
            index = next
        }
        return out
    }

    /// AES-128-CTR，无填充。CryptoKit 没有裸 CTR，用 CommonCrypto 的 CTR 模式。
    private static func aesCtrDecrypt(key: [UInt8], iv: [UInt8], encrypted: [UInt8]) throws -> [UInt8] {
        var cryptor: CCCryptorRef?
        let status = key.withUnsafeBytes { keyBytes in
            iv.withUnsafeBytes { ivBytes in
                CCCryptorCreateWithMode(
                    CCOperation(kCCDecrypt),
                    CCMode(kCCModeCTR),
                    CCAlgorithm(kCCAlgorithmAES),
                    CCPadding(ccNoPadding),
                    ivBytes.baseAddress,
                    keyBytes.baseAddress,
                    key.count,
                    nil, 0, 0, 0,
                    &cryptor
                )
            }
        }
        guard status == kCCSuccess, let cryptor = cryptor else {
            throw DecryptError.invalid("AES-CTR init failed (\(status)).")
        }
        defer { CCCryptorRelease(cryptor) }
        var out = [UInt8](repeating: 0, count: encrypted.count + kCCBlockSizeAES128)
        var moved = 0
        let inputLength = encrypted.count
        let outputCapacity = out.count
        let updateStatus = encrypted.withUnsafeBytes { source in
            out.withUnsafeMutableBytes { destination in
                CCCryptorUpdate(cryptor, source.baseAddress, inputLength, destination.baseAddress, outputCapacity, &moved)
            }
        }
        guard updateStatus == kCCSuccess else { throw DecryptError.invalid("AES-CTR update failed (\(updateStatus)).") }
        return Array(out[0 ..< moved])
    }

    // MARK: - mp4 box

    private struct Box {
        let size: UInt32
        let type: String
        let offset: Int
        let end: Int

        var isEmpty: Bool { size == 0 }
        var contentStart: Int { offset + 8 }
    }

    private static let emptyBox = Box(size: 0, type: "", offset: 0, end: 0)

    private static func uint32be(_ data: [UInt8], _ offset: Int) -> UInt32 {
        (UInt32(data[offset]) << 24) | (UInt32(data[offset + 1]) << 16) | (UInt32(data[offset + 2]) << 8) | UInt32(data[offset + 3])
    }

    private static func boxType(_ data: [UInt8], _ offset: Int) -> String {
        String(decoding: data[offset + 4 ..< offset + 8], as: UTF8.self)
    }

    private static func findBox(_ buffer: [UInt8], _ type: String, _ start: Int, _ end: Int) -> Box {
        var position = start
        while position < end {
            if position + 8 > end { break }
            let size = uint32be(buffer, position)
            if size < 8 || position + Int(size) > end { break }
            if boxType(buffer, position) == type {
                return Box(size: size, type: type, offset: position, end: position + Int(size))
            }
            position += Int(size)
        }
        return emptyBox
    }

    // MARK: - stbl 表

    private static func parseStsz(_ data: [UInt8]) -> [Int] {
        let sampleSize = Int(uint32be(data, 4))
        let count = Int(uint32be(data, 8))
        if sampleSize != 0 { return [Int](repeating: sampleSize, count: count) }
        return (0 ..< count).map { Int(uint32be(data, 12 + $0 * 4)) }
    }

    private struct StscEntry {
        let firstChunk: Int
        let samplesPerChunk: Int
    }

    private static func parseStsc(_ data: [UInt8]) -> [StscEntry] {
        let entryCount = Int(uint32be(data, 4))
        return (0 ..< entryCount).map { index in
            let base = 8 + index * 12
            return StscEntry(firstChunk: Int(uint32be(data, base)), samplesPerChunk: Int(uint32be(data, base + 4)))
        }
    }

    private static func parseStco(_ data: [UInt8]) -> [Int] {
        let entryCount = Int(uint32be(data, 4))
        return (0 ..< entryCount).map { Int(uint32be(data, 8 + $0 * 4)) }
    }

    private static func parseCo64(_ data: [UInt8]) -> [Int] {
        let entryCount = Int(uint32be(data, 4))
        return (0 ..< entryCount).map { index in
            var value: UInt64 = 0
            for byteIndex in 0 ..< 8 {
                value = (value << 8) | UInt64(data[8 + index * 8 + byteIndex])
            }
            return Int(value)
        }
    }

    /// 按 ISO/IEC 14496-12 的 stsc + stco + stsz 展开每个样本的真实文件偏移。
    private static func computeSampleOffsets(_ sampleSizes: [Int], _ stscEntries: [StscEntry], _ chunkOffsets: [Int]) -> [Int] {
        if sampleSizes.isEmpty || chunkOffsets.isEmpty { return [] }
        let entries = stscEntries.sorted { $0.firstChunk < $1.firstChunk }
        var offsets = [Int](repeating: 0, count: sampleSizes.count)
        var sampleIndex = 0
        for chunkIndex in 0 ..< chunkOffsets.count where sampleIndex < sampleSizes.count {
            var samplesPerChunk = entries.first?.samplesPerChunk ?? 0
            for entry in entries where entry.firstChunk <= chunkIndex + 1 {
                samplesPerChunk = entry.samplesPerChunk
            }
            if samplesPerChunk <= 0 { return [] }
            var offset = chunkOffsets[chunkIndex]
            for _ in 0 ..< samplesPerChunk where sampleIndex < sampleSizes.count {
                offsets[sampleIndex] = offset
                offset += sampleSizes[sampleIndex]
                sampleIndex += 1
            }
        }
        return offsets.count == sampleSizes.count ? offsets : []
    }

    /// senc：version/flags 后 count 个 8 字节 IV（高 8 字节，低 8 字节补零）。
    private static func parseSenc(_ data: [UInt8]) -> [[UInt8]] {
        let count = Int(uint32be(data, 4))
        var ivs = [[UInt8]]()
        ivs.reserveCapacity(count)
        var position = 8
        for _ in 0 ..< count {
            var iv = [UInt8](repeating: 0, count: 16)
            for index in 0 ..< 8 { iv[index] = data[position + index] }
            ivs.append(iv)
            position += 8
        }
        return ivs
    }

    private static let flacMarker: [UInt8] = [0x64, 0x66, 0x4c, 0x61] // 'dfLa'

    private static func scanForFlacMetadata(_ stsdData: [UInt8]) -> [UInt8] {
        guard let index = indexOf(stsdData, flacMarker, 0), index >= 4 else { return [] }
        let boxSize = Int(uint32be(stsdData, index - 4))
        let contentStart = index + 4
        let contentEnd = min(index - 4 + boxSize, stsdData.count)
        if contentEnd <= contentStart { return [] }
        return Array(stsdData[contentStart ..< contentEnd])
    }

    private static func indexOf(_ haystack: [UInt8], _ needle: [UInt8], _ from: Int) -> Int? {
        guard !needle.isEmpty else { return nil }
        var i = max(from, 0)
        while i + needle.count <= haystack.count {
            if Array(haystack[i ..< i + needle.count]) == needle { return i }
            i += 1
        }
        return nil
    }

    private static func replaceEncaWithMp4a(_ buffer: inout [UInt8], _ searchStart: Int, _ searchEnd: Int) {
        let target: [UInt8] = [0x65, 0x6e, 0x63, 0x61] // 'enca'
        var index = searchStart
        while index + 4 <= searchEnd {
            if Array(buffer[index ..< index + 4]) == target {
                buffer[index] = 0x6d // 'm'
                buffer[index + 1] = 0x70 // 'p'
                buffer[index + 2] = 0x34 // '4'
                buffer[index + 3] = 0x61 // 'a'
                return
            }
            index += 1
        }
    }

    // MARK: - 主入口

    static func decrypt(_ encrypted: [UInt8], spadeA: String) throws -> Result {
        if encrypted.isEmpty { throw DecryptError.invalid("encryptedBuffer must be non-empty.") }
        let key = try resolveKey(spadeA)

        let moov = findBox(encrypted, "moov", 0, encrypted.count)
        if moov.isEmpty { throw DecryptError.invalid("Decrypt failed: 'moov' atom not found.") }
        let trak = findBox(encrypted, "trak", moov.offset + 8, moov.end)
        let mdia = findBox(encrypted, "mdia", trak.offset + 8, trak.end)
        let minf = findBox(encrypted, "minf", mdia.offset + 8, mdia.end)
        let stbl = findBox(encrypted, "stbl", minf.offset + 8, minf.end)
        let stsd = findBox(encrypted, "stsd", stbl.offset + 8, stbl.end)
        let stsz = findBox(encrypted, "stsz", stbl.offset + 8, stbl.end)
        let stsc = findBox(encrypted, "stsc", stbl.offset + 8, stbl.end)
        let stco = findBox(encrypted, "stco", stbl.offset + 8, stbl.end)
        let co64 = findBox(encrypted, "co64", stbl.offset + 8, stbl.end)

        var senc = findBox(encrypted, "senc", moov.offset + 8, moov.end)
        if senc.isEmpty { senc = findBox(encrypted, "senc", stbl.offset + 8, stbl.end) }
        if senc.isEmpty { throw DecryptError.invalid("Decrypt failed: 'senc' atom not found.") }

        let mdat = findBox(encrypted, "mdat", 0, encrypted.count)
        if mdat.isEmpty { throw DecryptError.invalid("Decrypt failed: 'mdat' atom not found.") }

        let flacMetadata = scanForFlacMetadata(Array(encrypted[stsd.contentStart ..< stsd.end]))
        let flac = !flacMetadata.isEmpty

        let sampleSizes = parseStsz(Array(encrypted[stsz.contentStart ..< stsz.end]))
        let stscEntries = parseStsc(Array(encrypted[stsc.contentStart ..< stsc.end]))
        let ivs = parseSenc(Array(encrypted[senc.contentStart ..< senc.end]))

        var chunkOffsets: [Int] = []
        if !stco.isEmpty {
            chunkOffsets = parseStco(Array(encrypted[stco.contentStart ..< stco.end]))
        } else if !co64.isEmpty {
            chunkOffsets = parseCo64(Array(encrypted[co64.contentStart ..< co64.end]))
        }

        // mdat 里可能还夹着别的轨的样本，顺序读会整体错位；能算出真实偏移且自洽才用。
        let computed = computeSampleOffsets(sampleSizes, stscEntries, chunkOffsets)
        let useRealOffsets = computed.count == sampleSizes.count && areOffsetsUsable(computed, sampleSizes, mdat)

        if sampleSizes.count != ivs.count {
            throw DecryptError.invalid("Decrypt failed: sample count \(sampleSizes.count) does not match iv count \(ivs.count).")
        }

        var decryptedSamples = [[UInt8]]()
        decryptedSamples.reserveCapacity(sampleSizes.count)
        var sequentialOffset = mdat.contentStart
        for index in 0 ..< sampleSizes.count {
            let size = sampleSizes[index]
            let iv = ivs[index]
            let sampleOffset = useRealOffsets ? computed[index] : sequentialOffset
            if sampleOffset < 0 || sampleOffset + size > encrypted.count {
                throw DecryptError.invalid("Sample \(index) out of bounds.")
            }
            decryptedSamples.append(try aesCtrDecrypt(key: key, iv: iv, encrypted: Array(encrypted[sampleOffset ..< sampleOffset + size])))
            sequentialOffset += size
        }

        if flac {
            return Result(buffer: buildFlacFile(flacMetadata, decryptedSamples), flac: true, sampleCount: sampleSizes.count)
        }
        let output = buildM4aFile(encrypted, decryptedSamples, mdat, stsd, useRealOffsets ? computed : nil)
        return Result(buffer: output, flac: false, sampleCount: sampleSizes.count)
    }

    private static func areOffsetsUsable(_ sampleOffsets: [Int], _ sampleSizes: [Int], _ mdat: Box) -> Bool {
        let start = mdat.contentStart
        let end = mdat.end
        for index in 0 ..< sampleOffsets.count {
            let offset = sampleOffsets[index]
            let size = sampleSizes[index]
            if offset < start || offset + size > end { return false }
            if index > 0 && offset < sampleOffsets[index - 1] + sampleSizes[index - 1] { return false }
        }
        return true
    }

    private static func buildFlacFile(_ flacMetadata: [UInt8], _ decryptedSamples: [[UInt8]]) -> [UInt8] {
        var out: [UInt8] = [0x66, 0x4c, 0x61, 0x43] // 'fLaC'
        out.append(contentsOf: flacMetadata.count > 4 ? Array(flacMetadata[4...]) : flacMetadata)
        for sample in decryptedSamples { out.append(contentsOf: sample) }
        return out
    }

    private static func buildM4aFile(_ fileBuffer: [UInt8], _ decryptedSamples: [[UInt8]], _ mdat: Box, _ stsd: Box, _ sampleOffsets: [Int]?) -> [UInt8] {
        var output = fileBuffer
        let useRealOffsets = sampleOffsets != nil && sampleOffsets!.count == decryptedSamples.count
        var sequentialOffset = mdat.contentStart
        for index in 0 ..< decryptedSamples.count {
            let sample = decryptedSamples[index]
            let writeOffset = useRealOffsets ? sampleOffsets![index] : sequentialOffset
            output.replaceSubrange(writeOffset ..< writeOffset + sample.count, with: sample)
            sequentialOffset += sample.count
        }
        replaceEncaWithMp4a(&output, stsd.offset, stsd.end)
        return output
    }

    /// 与上游桥一致的缓存键：sha1(cleanUrl + "\n" + auth)。
    static func cacheKey(_ cleanUrl: String, _ auth: String) -> String {
        let digest = Insecure.SHA1.hash(data: Data((cleanUrl + "\n" + auth).utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
