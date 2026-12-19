# ``Biparser``

One description of a format that both parses and prints.

## Overview

A `Biparser<Input, E, U, V>` is a ``Parser`` and a ``Printer`` side by side, built together so they
describe the same format. Every combinator acts on both directions at once: `zip` parses two things
in a row and prints a pair in the same order, `oneOf` tries the same branches when parsing and when
printing, `many` reads and writes a list.

Most formats use the aligned case, ``Codec``, where the printer takes the same type the parser
produces (`U == V == A`). A codec is one description of a format for `A`:

```swift
import CoreFP
import DataStructure

typealias C<A: Sendable> = Codec<Substring, ParseError<String.Index>, A>

struct NotANumber: Error {}

let digits = PartialIso<[Character], Int, NotANumber>(
    apply: { chars in Int(String(chars)).map(Result.success) ?? .failure(NotANumber()) },
    unapply: { number in number >= 0 ? .success(Array(String(number))) : .failure(NotANumber()) }
)
let number = C<Character>.digit.some().map(digits, expecting: "number")
let point = C<Void>.literal("(")
    .seqRight(number)
    .seqLeft(C<Void>.literal(","))
    .zip(number)
    .seqLeft(C<Void>.literal(")"))

point.parseAll("(3,4)")   // .success((3, 4))
point.print((3, 4))       // .success("(3,4)")
```

### Mapping a codec: partial isomorphisms

A parser maps its value with a function, but a codec has to go both ways, so it maps through a
`PartialIso`: `apply` when parsing, `unapply` when printing, either of which may fail. That's what
turns `[Character]` into `Int` above, and a tuple into a struct:

```swift
struct Size: Equatable, Sendable { let width: Int; let height: Int }

let sizeIso = PartialIso<(Int, Int), Size, Never>(
    apply: { .success(Size(width: $0.0, height: $0.1)) },
    unapply: { .success(($0.width, $0.height)) }
)
let size = number.seqLeft(C<Void>.literal("x")).zip(number).map(sizeIso, expecting: "size")

size.parseAll("1920x1080")                   // .success(Size(width: 1920, height: 1080))
size.print(Size(width: 800, height: 600))    // .success("800x600")
```

Enum cases come in through prisms: `prism.partial()` (or what `@Prisms` generates) is a partial iso
that builds the case when parsing and refuses any other case when printing (with a `CaseMismatch`),
so `oneOf` moves on to the next branch. A struct's `Iso` (from `@Iso`) works through
`iso.partial()` the same way.

### When the printed value and the produced value differ

The general `Biparser` keeps the two types apart, following Xia, Orchard and Wang (*Composing
Bidirectional Programs Monadically*, 2019). That's what makes `flatMap` work in both directions: a
length is printed, and its value decides how the rest is read and written. `comap` says how to get
the length out of the value being printed:

```swift
typealias Bytes<A: Sendable> = Codec<ArraySlice<UInt8>, ParseError<Int>, A>

let blob = Bytes<UInt8>.token
    .comap { (bytes: ArraySlice<UInt8>) in
        UInt8(exactly: bytes.count).map(Result.success)
            ?? .failure(ParseError(expected: ["at most 255 bytes"]))
    }
    .flatMap { count in Bytes<ArraySlice<UInt8>>.prefix(Int(count)) }

blob.print([0xCA, 0xFE])          // .success([2, 0xCA, 0xFE])
blob.parse([2, 0xCA, 0xFE, 9])    // (result: .success([0xCA, 0xFE]), rest: [9])
```

This pattern is common enough to have names: `lengthPrefixed(by:)` (a length in elements, then the
content), `countPrefixed(by:)` (a number of items, then the items) and `isolate(_:)` (exactly the next
`n` elements):

```swift
let sameBlob = Bytes<ArraySlice<UInt8>>.rest.lengthPrefixed(by: Bytes<UInt8>.token)
sameBlob.print([0xCA, 0xFE])   // .success([2, 0xCA, 0xFE])
```

### One direction at a time

`parser` and `printer` are the two halves. As one-way arrows (``Convert``), `decoder` reads a whole
input and `encoder` prints a value into a new output:

```swift
let decodeSize = size.decoder   // Convert<Substring, Size, ParseError<String.Index>>
let encodeSize = size.encoder   // Convert<Size, Substring, ParseError<String.Index>>

decodeSize.run("3x4")                           // .success(Size(width: 3, height: 4))
encodeSize.run(Size(width: 3, height: 4))       // .success("3x4")
```

`exactly(_:)` reads and prints nothing and accepts only its own value (Rendel and Ostermann's `pure`),
while `pure(_:)` is the monadic one, which prints nothing whatever it's given.

### Laws

A codec should round-trip: what a value prints to parses back to that value. The library checks
this for one value or for many drawn from a ``Gen``; see "The round-trip laws" in <doc:Parsing>.

Every combinator is listed, for parsers, printers and codecs, in <doc:ParserCombinators>.

## See Also

- ``Codec``
- `PartialIso`
- ``RoundTripViolation``
- ``StringCodec``
- ``ByteCodec``
- <doc:Parsing>
- <doc:ParserCombinators>
