# VCardReader

A Swift reader and writer for vCards: .vcf files, and the `text/vcard` and `text/x-vcard` parts of email. It reads vCard 2.1, which Outlook writes, vCard 3.0 ([RFC 2426](https://www.rfc-editor.org/rfc/rfc2426)), which Apple's Contacts writes, and vCard 4.0 ([RFC 6350](https://www.rfc-editor.org/rfc/rfc6350)).

It reads every property as written, and gives typed values for the parts of a contact that a mail or address book program shows. It builds on Apple platforms and Linux, and depends only on Foundation and [CodePages](https://github.com/hughbe/CodePages).

## Installation

```swift
.package(url: "https://github.com/hughbe/VCardReader", from: "1.0.0")
```

## Usage

```swift
import VCardReader

let card = try VCard(contentsOf: url)   // or VCard(data:) or VCard(string:)
card.displayName                        // "Bob Okafor": FN, or else the name, organization or email address
card.name?.givenName                    // "Bob"
card.organization?.name                 // "Contoso"
card.title                              // "Head of Payables"
card.emails.map(\.address)              // ["bob@contoso.example"]
card.telephones.map(\.types)            // [["WORK", "VOICE"], ["CELL", "VOICE"]]
card.addresses.first?.lines             // ["1 Market Street", "London EC1A 1BB", "United Kingdom"]
card.birthday?.dateComponents           // month: 4, day: 15
card.photo?.data                        // The JPEG or PNG in the card
card.note
card.issues                             // What the reader worked around
```

`VCard.cards(in:)` returns every card when a file has more than one, as an exported address book does.

### Properties

Each typed value reads the properties it came from. `properties` has every property as written, including those this package has no typed value for, such as Outlook's `X-MS-` properties:

```swift
card["X-MS-OL-DEFAULT-POSTAL-ADDRESS"]?.value
card.properties(named: "TEL").map { $0.parameter("TYPE") }
```

`VCardProperty.text` undoes quoted-printable encoding and the escaping vCard gives text values. `components` splits a structured value such as `N` or `ADR` at its semicolons, and `data` decodes a base64 value or a `data:` URL. Parameter values have their quotes removed and RFC 6868's `^n`, `^'` and `^^` escapes undone.

### Writing

`VCard.data()` writes a card as a .vcf file, and `VCard.data(of:)` writes several as one file. Every property is written, so a card that was read can be changed and written back in its own version. A new card is written as vCard 3.0, which Outlook, Apple's Contacts and Google Contacts all read. The typed values can be made into properties, which does the escaping:

```swift
let card = VCard(formattedName: "Bob Okafor", name: VCardName(familyName: "Okafor", givenName: "Bob"), properties: [
    VCardProperty(VCardOrganization(name: "Contoso", units: ["Finance"])),
    VCardProperty(VCardEmail(address: "bob@contoso.example", types: ["INTERNET"])),
    VCardProperty(VCardTelephone(number: "+44 20 7946 0000", types: ["WORK", "VOICE"])),
    VCardProperty(name: "NOTE", text: "Prefers email."),
    VCardProperty(name: "PHOTO", data: photo, type: "JPEG"),
])
let data = card.data()
```

### Differences between versions

- vCard 2.1 writes some parameters as a value alone, such as `TEL;WORK;VOICE:`. These are read as `TYPE=WORK` and `TYPE=VOICE`, and `QUOTED-PRINTABLE`, `BASE64`, `8BIT` and `7BIT` as `ENCODING`.
- vCard 2.1 values can be quoted-printable with soft line breaks, in the character set the `CHARSET` parameter names. A base64 value continues on the lines after it until a blank line. In a vCard 2.1, a backslash escapes only a semicolon.
- vCard 3.0 and 4.0 remove the space or tab that begins a folded line. vCard 2.1 keeps it, because it folds lines at spaces in the value.
- `types` splits vCard 3.0's `TYPE=WORK,VOICE` and vCard 4.0's `TYPE="work,voice"`, and gives the types in upper case. `preference` reads vCard 4.0's `PREF=1` and the `TYPE=PREF` of earlier versions.
- `VCardDate` reads the partial dates vCard 4.0 allows, such as `--0415` for a birthday with no year. Apple's Contacts writes such a birthday as `1604-04-15` with `X-APPLE-OMIT-YEAR=1604`, and the year is left out.
- Apple's Contacts gives a property a custom label with an `X-ABLabel` property in the same group, such as `item1.EMAIL` and `item1.X-ABLabel`. Emails, numbers and addresses have that label in `label`.

### Character sets

Each property is read in the character set its `CHARSET` parameter names, using [CodePages](https://github.com/hughbe/CodePages), so it gives the same text on every platform. A property without one is read as UTF-8, or as Windows-1252 if it isn't valid UTF-8, because that's what Outlook writes without saying so. Data that starts with a UTF-16 byte order mark is read as UTF-16, and a UTF-8 byte order mark is skipped.

### Damaged data

The reader reads what it can. Lines may end with CRLF or LF alone. A card with no `END:` line is ended at the end of the data, lines that aren't properties are skipped, and a card inside another, which vCard 2.1 writes for an `AGENT`, is skipped. Each of these is recorded in `issues`. Only data with no `BEGIN:VCARD` line throws.

## Speed

The reader works on the bytes of the data and makes strings only for the names, parameters and values it keeps. On an Apple M4, a 134 MB address book of 50,000 Outlook contacts, each with a photo, is read in about 0.23 seconds, and reading the name, email address, telephone numbers, note and photo of every contact takes another 0.3 seconds. To measure it on your own machine, run:

```sh
VCARD_BENCHMARK=1 swift test -c release --filter BenchmarkTests
```

## What it doesn't do

- It doesn't read the card of a vCard 2.1 `AGENT` written inside another card.
- It doesn't format addresses for each country. `VCardAddress.lines` puts the parts in one common order, and the parts are there for a program that formats them.
