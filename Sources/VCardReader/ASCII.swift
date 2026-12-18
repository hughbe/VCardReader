//
//  ASCII.swift
//  VCardReader
//

import Foundation

/// Helpers for the ASCII names and keywords of vCard, which work on UTF-8 bytes and don't allocate memory when there's
/// nothing to change.
enum ASCII {
    static func isLowercaseLetter(_ byte: UInt8) -> Bool {
        return byte >= 0x61 && byte <= 0x7A
    }

    static func isSpace(_ byte: UInt8) -> Bool {
        return byte == 0x20 || byte == 0x09
    }

    /// Whether the byte is a space, a tab or a line break.
    static func isWhitespace(_ byte: UInt8) -> Bool {
        return byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D
    }

    /// The string with ASCII letters in upper case, or the string itself if it has no lower-case ASCII letters.
    static func uppercased<S: StringProtocol>(_ string: S) -> String {
        guard string.utf8.contains(where: isLowercaseLetter) else {
            return String(string)
        }
        return String(decoding: string.utf8.map { isLowercaseLetter($0) ? $0 - 0x20 : $0 }, as: UTF8.self)
    }

    /// The bytes as a string, with ASCII letters in upper case. Names in vCard are ASCII.
    static func uppercasedString(_ bytes: UnsafeBufferPointer<UInt8>) -> String {
        if !bytes.contains(where: isLowercaseLetter) {
            return String(decoding: bytes, as: UTF8.self)
        }
        return String(decoding: bytes.map { isLowercaseLetter($0) ? $0 - 0x20 : $0 }, as: UTF8.self)
    }

    /// The bytes as UTF-8, or as ISO Latin-1 if they aren't valid UTF-8.
    static func string(_ bytes: UnsafeBufferPointer<UInt8>) -> String {
        if isValidUTF8(bytes) {
            return String(decoding: bytes, as: UTF8.self)
        }
        return String(decoding: bytes.lazy.map { UInt16($0) }, as: UTF16.self)
    }

    /// The text without spaces and tabs at either end.
    static func trimmed(_ text: String) -> Substring {
        let utf8 = text.utf8
        var start = utf8.startIndex
        var end = utf8.endIndex
        while start < end, isSpace(utf8[start]) {
            start = utf8.index(after: start)
        }
        while end > start, isSpace(utf8[utf8.index(before: end)]) {
            end = utf8.index(before: end)
        }
        return text[start..<end]
    }

    /// The bytes without spaces and tabs at either end.
    static func trimmed(_ bytes: UnsafeBufferPointer<UInt8>) -> UnsafeBufferPointer<UInt8> {
        var bytes = bytes
        while let first = bytes.first, isSpace(first) {
            bytes = UnsafeBufferPointer(rebasing: bytes.dropFirst())
        }
        while let last = bytes.last, isSpace(last) {
            bytes = UnsafeBufferPointer(rebasing: bytes.dropLast())
        }
        return bytes
    }

    /// Whether the bytes start with a prefix of upper-case ASCII letters and punctuation, ignoring the case of the bytes.
    static func hasPrefix(_ bytes: UnsafeBufferPointer<UInt8>, uppercased prefix: StaticString) -> Bool {
        let prefixBytes = UnsafeBufferPointer(start: prefix.utf8Start, count: prefix.utf8CodeUnitCount)
        guard bytes.count >= prefixBytes.count else {
            return false
        }
        for index in 0..<prefixBytes.count {
            var byte = bytes[index]
            if isLowercaseLetter(byte) {
                byte -= 0x20
            }
            if byte != prefixBytes[index] {
                return false
            }
        }
        return true
    }

    /// Whether the bytes contain a word of upper-case ASCII letters and punctuation, ignoring the case of the bytes.
    static func contains(_ bytes: UnsafeBufferPointer<UInt8>, uppercased word: StaticString) -> Bool {
        let count = word.utf8CodeUnitCount
        guard bytes.count >= count else {
            return false
        }
        for start in 0...(bytes.count - count) where hasPrefix(UnsafeBufferPointer(rebasing: bytes[start...]), uppercased: word) {
            return true
        }
        return false
    }

    /// Whether every byte is a base64 character, a space or a tab.
    static func isBase64(_ bytes: UnsafeBufferPointer<UInt8>) -> Bool {
        return bytes.allSatisfy { byte in
            (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A) || (byte >= 0x30 && byte <= 0x39)
                || byte == 0x2B || byte == 0x2F || byte == 0x3D || isSpace(byte)
        }
    }

    /// Whether the bytes are valid UTF-8. Data that is all ASCII, as most vCards are, is checked 8 bytes at a time.
    static func isValidUTF8(_ bytes: UnsafeBufferPointer<UInt8>) -> Bool {
        guard let base = bytes.baseAddress else {
            return true
        }
        var index = 0
        while index + 8 <= bytes.count {
            if UnsafeRawPointer(base + index).loadUnaligned(as: UInt64.self) & 0x8080_8080_8080_8080 != 0 {
                break
            }
            index += 8
        }
        let rest = UnsafeBufferPointer(rebasing: bytes[index...])
        if !rest.contains(where: { $0 >= 0x80 }) {
            return true
        }
        return String(bytes: rest, encoding: .utf8) != nil
    }

    /// Calls `body` with the UTF-8 bytes of the text, copying them only if the text doesn't store them contiguously.
    static func withUTF8<S: StringProtocol, R>(_ text: S, _ body: (UnsafeBufferPointer<UInt8>) -> R) -> R {
        if let result = text.utf8.withContiguousStorageIfAvailable(body) {
            return result
        }
        return Array(text.utf8).withUnsafeBufferPointer(body)
    }
}
