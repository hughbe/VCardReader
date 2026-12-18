//
//  Encodings.swift
//  VCardReader
//

import Foundation

enum QuotedPrintable {
    /// Undoes quoted-printable encoding ([RFC 2045] 6.7): "=" and two hexadecimal digits is the byte they give. An "="
    /// that isn't followed by two hexadecimal digits is kept.
    static func decode(_ text: String) -> [UInt8] {
        return ASCII.withUTF8(text) { utf8 in
            var result: [UInt8] = []
            result.reserveCapacity(utf8.count)
            var index = 0
            while index < utf8.count {
                let byte = utf8[index]
                if byte == UInt8(ascii: "="), index + 2 < utf8.count, let high = hex(utf8[index + 1]), let low = hex(utf8[index + 2]) {
                    result.append(high << 4 | low)
                    index += 3
                } else {
                    result.append(byte)
                    index += 1
                }
            }
            return result
        }
    }

    private static func hex(_ byte: UInt8) -> UInt8? {
        switch byte {
        case 0x30...0x39: return byte - 0x30
        case 0x41...0x46: return byte - 0x41 + 10
        case 0x61...0x66: return byte - 0x61 + 10
        default: return nil
        }
    }
}

enum Base64 {
    /// The value of each base64 character, and 0xFF for every other byte.
    private static let values: [UInt8] = {
        var values = [UInt8](repeating: 0xFF, count: 256)
        for (index, character) in "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/".utf8.enumerated() {
            values[Int(character)] = UInt8(index)
        }
        // The URL-safe alphabet's characters are read too.
        values[Int(UInt8(ascii: "-"))] = 62
        values[Int(UInt8(ascii: "_"))] = 63
        return values
    }()

    /// The data a base64 value gives. Spaces, tabs and line breaks are ignored, "=" padding is optional, and the value
    /// ends at the first "=". Returns nil if the value has any other character, or a single character left over at the
    /// end.
    static func decode(_ text: some StringProtocol) -> Data? {
        return ASCII.withUTF8(text) { bytes -> Data? in
            var result: [UInt8] = []
            result.reserveCapacity(bytes.count / 4 * 3 + 3)
            var accumulator: UInt32 = 0
            var count = 0
            for byte in bytes {
                let value = values[Int(byte)]
                if value == 0xFF {
                    if ASCII.isWhitespace(byte) {
                        continue
                    }
                    if byte == UInt8(ascii: "=") {
                        break
                    }
                    return nil
                }
                accumulator = accumulator << 6 | UInt32(value)
                count += 1
                if count == 4 {
                    result.append(UInt8(truncatingIfNeeded: accumulator >> 16))
                    result.append(UInt8(truncatingIfNeeded: accumulator >> 8))
                    result.append(UInt8(truncatingIfNeeded: accumulator))
                    accumulator = 0
                    count = 0
                }
            }
            switch count {
            case 0:
                break
            case 2:
                result.append(UInt8(truncatingIfNeeded: accumulator >> 4))
            case 3:
                result.append(UInt8(truncatingIfNeeded: accumulator >> 10))
                result.append(UInt8(truncatingIfNeeded: accumulator >> 2))
            default:
                return nil
            }
            return Data(result)
        }
    }
}

/// A `data:` URL ([RFC 2397]), which vCard 4.0 uses for a photo or a logo stored in the card.
struct DataURL {
    var mediaType: String?
    var data: Data

    init?(_ text: String) {
        let trimmed = ASCII.trimmed(text)
        guard trimmed.utf8.count > 5, ASCII.uppercased(trimmed.prefix(5)) == "DATA:", let comma = trimmed.firstIndex(of: ",") else {
            return nil
        }
        let header = trimmed[trimmed.index(trimmed.startIndex, offsetBy: 5)..<comma]
        let payload = trimmed[trimmed.index(after: comma)...]
        let parts = header.split(separator: ";", omittingEmptySubsequences: false)
        let isBase64 = parts.dropFirst().contains { ASCII.uppercased($0) == "BASE64" }
        let type = parts.first.map { String($0).trimmedWhitespace.lowercased() } ?? ""
        mediaType = type.isEmpty ? nil : type

        if isBase64 {
            guard let data = Base64.decode(payload.removingPercentEncoding ?? String(payload)) else {
                return nil
            }
            self.data = data
        } else {
            self.data = Data((payload.removingPercentEncoding ?? String(payload)).utf8)
        }
    }
}
