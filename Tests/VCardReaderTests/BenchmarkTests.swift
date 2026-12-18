import Foundation
import XCTest
@testable import VCardReader

/// Measures how fast a large address book is read. Set VCARD_BENCHMARK to run it, and build in release. Set it to a
/// number to run that many rounds instead of 5:
/// VCARD_BENCHMARK=1 swift test -c release --filter BenchmarkTests
final class BenchmarkTests: XCTestCase {
    /// An address book like an Outlook export: vCard 2.1 cards with quoted-printable notes and a small photo each.
    static func largeAddressBook(cards: Int) -> Data {
        let photo = Data((0..<1500).map { UInt8($0 % 251) }).base64EncodedString(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed])
            .split(separator: "\r\n").map { " " + $0 }.joined(separator: "\r\n")
        var text = ""
        for index in 0..<cards {
            text += """
            BEGIN:VCARD\r
            VERSION:2.1\r
            N;LANGUAGE=en-gb:Person\(index);Contact\r
            FN:Contact Person\(index)\r
            ORG:Contoso;Finance\r
            TITLE:Accounts manager\r
            TEL;WORK;VOICE:+44 20 7946 \(String(format: "%04d", index % 10000))\r
            TEL;CELL;VOICE:+44 7700 9\(String(format: "%05d", index % 100000))\r
            ADR;WORK;PREF:;;\(index) Market Street;London;;EC1A 1BB;United Kingdom\r
            LABEL;WORK;PREF;ENCODING=QUOTED-PRINTABLE:\(index) Market Street=0D=0ALondon EC1A 1BB\r
            NOTE;ENCODING=QUOTED-PRINTABLE;CHARSET=Windows-1252:Met at the conference in Z=FCrich in 2026, an=\r
            d asked for the price list.\r
            EMAIL;PREF;INTERNET:contact\(index)@contoso.example\r
            PHOTO;TYPE=JPEG;ENCODING=BASE64:\r
            \(photo)\r
            \r
            REV:20261216T100000Z\r
            END:VCARD\r

            """
        }
        return Data(text.utf8)
    }

    func testReadLargeAddressBook() throws {
        guard let setting = ProcessInfo.processInfo.environment["VCARD_BENCHMARK"] else {
            throw XCTSkip("Set VCARD_BENCHMARK to run the benchmark.")
        }
        let rounds = max(Int(setting) ?? 5, 1)
        let data = Self.largeAddressBook(cards: 50_000)

        var readTimes: [Double] = []
        var valueTimes: [Double] = []
        for _ in 0..<rounds {
            var start = Date()
            let cards = try VCard.cards(in: data)
            readTimes.append(Date().timeIntervalSince(start))
            XCTAssertEqual(cards.count, 50_000)

            start = Date()
            var count = 0
            for card in cards {
                count += (card.displayName?.count ?? 0) + card.emails.count + card.telephones.count + (card.note?.count ?? 0)
                count += card.photo?.data?.count ?? 0
            }
            valueTimes.append(Date().timeIntervalSince(start))
            XCTAssertGreaterThan(count, 0)
        }
        print(String(format: "Read %.1f MB of vCards in %.3f s (best of %d); reading the names, addresses, numbers, notes and photos took %.3f s",
                     Double(data.count) / 1_000_000, readTimes.min()!, rounds, valueTimes.min()!))
    }
}
