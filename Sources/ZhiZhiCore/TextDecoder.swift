import Foundation

/// Detects the encoding of plain text without asking the reader.
public enum TextDecoder {
    public static let gb18030: String.Encoding = String.Encoding(
        rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
    )
    public static let big5: String.Encoding = String.Encoding(
        rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.big5.rawValue))
    )
    public static let eucKR: String.Encoding = String.Encoding(
        rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.EUC_KR.rawValue))
    )

    public static func decode(_ data: Data) -> String {
        let bytes = [UInt8](data)
        guard !bytes.isEmpty else { return "" }

        // Marked byte-order marks are authoritative.
        if bytes.count >= 4, bytes[0] == 0xFF, bytes[1] == 0xFE, bytes[2] == 0x00, bytes[3] == 0x00 {
            if let s = String(data: Data(bytes.dropFirst(4)), encoding: .utf32LittleEndian) { return cleaned(s) }
        }
        if bytes.count >= 4, bytes[0] == 0x00, bytes[1] == 0x00, bytes[2] == 0xFE, bytes[3] == 0xFF {
            if let s = String(data: Data(bytes.dropFirst(4)), encoding: .utf32BigEndian) { return cleaned(s) }
        }
        if bytes.count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF {
            if let s = String(data: Data(bytes.dropFirst(3)), encoding: .utf8) { return cleaned(s) }
        }
        if bytes.count >= 2, bytes[0] == 0xFF, bytes[1] == 0xFE {
            if let s = String(data: Data(bytes.dropFirst(2)), encoding: .utf16LittleEndian) { return cleaned(s) }
        }
        if bytes.count >= 2, bytes[0] == 0xFE, bytes[1] == 0xFF {
            if let s = String(data: Data(bytes.dropFirst(2)), encoding: .utf16BigEndian) { return cleaned(s) }
        }

        let payload = Data(bytes)
        // UTF-8 is by far the most common encoding, and strict decoding rejects
        // malformed sequences, so test it before the heavier detectors.
        if let utf8 = String(data: payload, encoding: .utf8), !utf8.contains("\0") {
            return cleaned(utf8)
        }

        // Let Foundation try its statistical detector first.
        var converted: NSString?
        var lossy = ObjCBool(false)
        let detectedRaw = NSString.stringEncoding(
            for: payload,
            encodingOptions: nil,
            convertedString: &converted,
            usedLossyConversion: &lossy
        )
        if detectedRaw != 0, let converted = converted {
            let detected = converted as String
            if !lossy.boolValue, acceptable(detected) {
                return cleaned(detected)
            }
        }

        // Fall back to scoring a short list of encodings common in Chinese,
        // Japanese and Korean books. Scores favour coherent, frequent Han
        // characters and penalise control bytes and replacement characters.
        let candidates: [String.Encoding] = [
            gb18030, big5, .shiftJIS, .japaneseEUC, eucKR,
            .windowsCP1251,
            .utf16LittleEndian, .utf16BigEndian,
            .windowsCP1252, .isoLatin1, .macOSRoman,
        ]
        var bestText: String?
        var bestScore = Int.min
        for encoding in candidates {
            guard let text = String(data: payload, encoding: encoding), !text.isEmpty else { continue }
            if encoding == .utf16LittleEndian || encoding == .utf16BigEndian {
                guard looksUTF16(bytes, littleEndian: encoding == .utf16LittleEndian) else { continue }
            }
            let score = qualityScore(text)
            if score > bestScore {
                bestScore = score
                bestText = text
            }
        }
        if let bestText = bestText, bestScore > -5000 {
            return cleaned(bestText)
        }

        // Last resort: keep the file readable instead of failing completely.
        return cleaned(String(decoding: bytes, as: UTF8.self))
    }

    public static func decode(_ data: Data, mobileEncoding code: UInt32) -> String {
        let encoding: String.Encoding?
        switch code {
        case 65001: encoding = .utf8
        case 1252: encoding = .windowsCP1252
        case 1251: encoding = .windowsCP1251
        case 1250: encoding = .windowsCP1250
        case 1253: encoding = .windowsCP1253
        case 1254: encoding = .windowsCP1254
        case 936: encoding = gb18030
        case 950: encoding = big5
        case 932: encoding = .shiftJIS
        case 949: encoding = eucKR
        case 1200: encoding = .utf16LittleEndian
        case 1201: encoding = .utf16BigEndian
        case 28591: encoding = .isoLatin1
        default: encoding = nil
        }
        if let encoding = encoding, let text = String(data: data, encoding: encoding) {
            return text
        }
        // Some MOBI makers declare CP1252 while actually writing UTF-8.
        if let text = String(data: data, encoding: .utf8), !text.contains("\u{FFFD}") {
            return text
        }
        return decode(data)
    }

    private static func cleaned(_ text: String) -> String {
        var s = text.replacingOccurrences(of: "\u{FEFF}", with: "")
        s = s.replacingOccurrences(of: "\0", with: "")
        return s
    }

    private static func acceptable(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        let sample = text.prefix(20000)
        var bad = 0
        for scalar in sample.unicodeScalars {
            if scalar.value == 0xFFFD { bad += 1 }
            else if scalar.value == 0 || (scalar.value < 0x20 && scalar.value != 9 && scalar.value != 10 && scalar.value != 13) {
                bad += 1
            }
        }
        return bad <= max(2, sample.unicodeScalars.count / 100)
    }

    private static func looksUTF16(_ bytes: [UInt8], littleEndian: Bool) -> Bool {
        guard bytes.count >= 4, bytes.count % 2 == 0 else { return false }
        let sample = Array(bytes.prefix(800))
        var pairs = 0
        var nullHigh = 0
        var nullLow = 0
        var plausible = 0
        var k = 0
        while k + 1 < sample.count {
            let lo = Int(sample[k])
            let hi = Int(sample[k + 1])
            let code = littleEndian ? (lo | (hi << 8)) : ((lo << 8) | hi)
            if lo == 0 { nullLow += 1 }
            if hi == 0 { nullHigh += 1 }
            if code == 9 || code == 10 || code == 13 || (code >= 0x20 && code <= 0x7E) ||
                (code >= 0x4E00 && code <= 0x9FFF) || (code >= 0x3000 && code <= 0x303F) ||
                (code >= 0xFF00 && code <= 0xFFEF) {
                plausible += 1
            }
            pairs += 1
            k += 2
        }
        guard pairs > 0 else { return false }
        let nullContrast = abs(nullLow - nullHigh)
        return plausible * 10 >= pairs * 8 && (nullContrast * 3 >= pairs || plausible == pairs)
    }

    private static let frequentHan: Set<Unicode.Scalar> = Set(
        "的一是了我不人在他有这个上们来到时大地为子中你说生国年着就那和要她出也得里后自以会家可下而过天去能对小多然于心学么之都好看起发当没成只如事把还用第样道想作种开美总从无情己面最女但现前些所同日手又行意动方期它头经长儿回位分爱老因很给名法间斯知世什两次使身者被高已亲其进此话常与活正感這們來時為國會過對發當沒還進種開與無從經動頭長兒愛給間說話點樣實體裡麼學見讓覺關聽寫處義樂書氣問風東門馬鳥魚龍雲電萬歲歷史書記點灣臺灣體現開頭邊緣聲廣場報紙張開關閉讀書寫字畫圖書館)".unicodeScalars
    )

    private static func qualityScore(_ text: String) -> Int {
        guard !text.isEmpty else { return Int.min }
        let sample = text.prefix(12000)
        let scalars = Array(sample.unicodeScalars)
        guard !scalars.isEmpty else { return Int.min }
        var bad = 0
        var cjk = 0
        var common = 0
        var punct = 0
        var ascii = 0
        var latinExt = 0
        var privateUse = 0
        var replacement = 0
        var kana = 0
        var hangul = 0
        for scalar in scalars {
            let v = scalar.value
            switch v {
            case 0xFFFD: replacement += 1
            case 0x00...0x08, 0x0B, 0x0C, 0x0E...0x1F, 0x7F: bad += 1
            case 0x09, 0x0A, 0x0D, 0x20...0x7E: ascii += 1
            case 0x4E00...0x9FFF:
                cjk += 1
                if frequentHan.contains(scalar) { common += 1 }
            case 0x3000...0x303F, 0xFF01...0xFF0C:
                punct += 1
            case 0x3040...0x30FF: kana += 1
            case 0xAC00...0xD7AF: hangul += 1
            case 0xE000...0xF8FF: privateUse += 1
            case 0xA0...0x024F: latinExt += 1
            default: break
            }
        }
        if replacement > 0 { return -20000 - replacement * 100 }
        if bad > max(2, scalars.count / 100) { return -100000 + bad }

        let total = Double(scalars.count)
        let normalizedCJK = Double(cjk) / total
        let normalizedCommon = Double(common) / total
        let normalizedPunct = Double(punct) / total
        let normalizedOtherExt = Double(latinExt + privateUse) / total
        let normalizedKana = Double(kana + hangul) / total
        var score = 0.0
        score += normalizedCJK * 65.0
        score += normalizedCommon * 45.0
        score += normalizedPunct * 55.0
        score += normalizedKana * 35.0
        score -= Double(privateUse) / total * 180.0
        score -= normalizedOtherExt * 16.0
        // A believable encoding decodes Han text into coherent punctuation too.
        if cjk > 20, punct == 0 { score -= 12.0 }
        // Penalise a handful of extremely obscure characters being the only output.
        if cjk > 30, normalizedCommon < 0.06, normalizedKana < 0.05 { score -= 20.0 }
        return Int(score * 1000.0)
    }
}
