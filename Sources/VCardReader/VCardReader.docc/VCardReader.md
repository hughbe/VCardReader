# ``VCardReader``

Read and write vCards: .vcf files and the contacts sent by email.

## Overview

``VCard`` reads vCard 2.1, 3.0 ([RFC 2426](https://www.rfc-editor.org/rfc/rfc2426)) and 4.0 ([RFC 6350](https://www.rfc-editor.org/rfc/rfc6350)), keeping every property as written. Its typed values give the parts of a contact that a mail or address book program shows.

```swift
let card = try VCard(contentsOf: url)
print(card.displayName ?? "", card.emails.map(\.address), card.telephones.map(\.number))
```

Outlook's vCard 2.1, with its quoted-printable values in other character sets and its parameters written without names, reads the same way as the vCard 3.0 that Apple's Contacts writes.

``VCard/data()`` writes a card, either one that was read or one made with ``VCard/init(formattedName:name:productID:properties:)``.

## Topics

### Reading

- ``VCard``
- ``VCardError``

### Values

- ``VCardName``
- ``VCardOrganization``
- ``VCardEmail``
- ``VCardTelephone``
- ``VCardAddress``
- ``VCardDate``
- ``VCardMedia``

### Properties

- ``VCardProperty``
- ``VCardParameter``
