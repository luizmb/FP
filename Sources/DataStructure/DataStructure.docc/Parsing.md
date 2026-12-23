# Parsing and Printing

Describe a format once, as a ``Codec``, and get a parser and a printer that undo each other.

## Overview

A ``Parser`` reads a value from the front of its input and keeps the rest. A ``Printer`` writes a
value at the end of its output. A ``Biparser`` pairs the two, and a ``Codec`` is the common case
where the printer takes the same type the parser produces: one description of a format for that
type.

Each type has its own article: ``Parser``, ``Printer`` (with ``ClassicPrinter``) and ``Biparser``
(with ``Codec``). Every combinator, and which of the three has it, is listed in
<doc:ParserCombinators>.

Everything here is a building block: sequencing, choice, repetition, recursion, and the round-trip
laws. Concrete encodings (numbers, byte orders, URLs) belong to the libraries that own those
formats, built from these pieces.

### Where the pieces come from

- **Parser** is the Parsec design (Leijen and Meijer, *Parsec: Direct Style Monadic Parser
  Combinators For The Real World*, 2001): a state monad over the remaining input, failing with a
  typed ``ParseError``. Choice is *committed*: the right side of `alt` only runs when the left one
  failed without consuming input, and `attempt()` backtracks explicitly. Errors from the branches
  merge, so a failure lists everything that was expected at the furthest position.
- **Partial isomorphisms** and the idea of one description for both directions come from Rendel
  and Ostermann, *Invertible Syntax Descriptions: Unifying Parsing and Pretty Printing*, 2010.
  Their printer, `a -> Maybe String`, is ``ClassicPrinter`` here.
- **Biparser** follows Xia, Orchard and Wang, *Composing Bidirectional Programs Monadically*,
  2019. Its printer also returns the value it printed, which makes `flatMap` work in both
  directions: a length can be printed and then decide how the rest is printed.

The duality shows in the types. A parser is `StatefulTResult` over the input it consumes. A
printer is a `Reader` of the value it prints, over a `ResultTWriter` whose log is
`EndoMut<Output>`: each piece is an in-place append, and pieces compose without copying (the printer
stores that log already applied, so running it allocates nothing per piece).

### A format, in small named pieces

```swift
import CoreFP
import DataStructure

typealias TextCodec<A: Sendable> = Codec<Substring, ParseError<String.Index>, A>

struct NotANumber: Error {}

struct Entry: Equatable, Sendable {
    let key: String
    let value: Int
}

let digitsIso = PartialIso<[Character], Int, NotANumber>(
    apply: { chars in Int(String(chars)).map(Result.success) ?? .failure(NotANumber()) },
    unapply: { number in number >= 0 ? .success(Array(String(number))) : .failure(NotANumber()) }
)
let entryIso = PartialIso<(String, Int), Entry, Never>(
    apply: { .success(Entry(key: $0.0, value: $0.1)) },
    unapply: { .success(($0.key, $0.value)) }
)

let number = TextCodec<Character>.digit.some().map(digitsIso, expecting: "number")
let key = TextCodec<String>.string(while: get(\.isLetter))
let entry = key.seqLeft(TextCodec<Void>.literal("=")).zip(number).map(entryIso, expecting: "entry")
let entries = entry.sepBy(TextCodec<Void>.literal(";"))

let parsed = entries.parseAll("a=1;bc=22")                                   // .success([a=1, bc=22])
let printed = entries.print([Entry(key: "a", value: 1), Entry(key: "bc", value: 22)])   // .success("a=1;bc=22")
```

Name each piece. A long description written as one expression can take the compiler a long time
to type-check; the same description as a few named `let`s builds quickly and reads better.

Enum cases come in through prisms: `prism.partial()` (or what `@Prisms` generates) is a
``PartialIso`` that builds the case when parsing and fails with a `CaseMismatch` when printing any
other case, so `oneOf` moves on to the next branch.

### Both halves on their own

`decoder` and `encoder` are a codec's two halves as one-way arrows (``Convert``): the decoder
fails unless it reads the whole input. `exactly(_:)` is Rendel and Ostermann's `pure`: it reads and
prints nothing, and refuses to print any value but its own. `pure(_:)` is the monadic one, which
prints nothing whatever it's given.

```swift
let decodeEntries = entries.decoder      // Convert<Substring, [Entry], ParseError<String.Index>>
let encodeEntries = entries.encoder      // Convert<[Entry], Substring, ParseError<String.Index>>
let noEntries = encodeEntries([])        // .success("")
```

Role aliases name the common inputs: ``ByteParser``, ``ByteCodec``, ``StringParser``,
``StringCodec``, and for one-way arrows ``ByteDecoder``, ``ByteEncoder``, ``DataDecoder`` and
``DataEncoder`` (with ``DataDecoderFactory`` / ``DataEncoderFactory`` for `Codable` formats:
`JSONDecoder` and `JSONEncoder` conform, and other formats conform in the libraries that use them).

### Recursion

A format that contains itself refers to itself through `lazy`, which defers building the codec
until it runs:

```swift
indirect enum Tree: Equatable, Sendable {
    case leaf(Int)
    case node([Tree])
}

let leafPrism = Prism<Tree, Int>(
    preview: { if case let .leaf(value) = $0 { value } else { nil } },
    review: Tree.leaf
)
let nodePrism = Prism<Tree, [Tree]>(
    preview: { if case let .node(children) = $0 { children } else { nil } },
    review: Tree.node
)

@Sendable func tree() -> TextCodec<Tree> {
    TextCodec<Tree>.oneOf(
        number.map(leafPrism.partial(), expecting: "number"),
        TextCodec<Void>.literal("[")
            .seqRight(TextCodec<Tree>.lazy(tree).sepBy(TextCodec<Void>.literal(",")))
            .seqLeft(TextCodec<Void>.literal("]"))
            .map(nodePrism.partial(), expecting: "list")
    )
}

let nested = tree().parseAll("[1,[2,3],[]]")
```

### The round-trip laws

A codec should obey two laws, and the library checks both:

- **print, then parse:** what a value prints to parses back to that value, using all of it.
  Every codec should obey this one.
- **parse, then print:** what an input parses to prints back to the part that was read. Only
  canonical formats obey it: one that accepts `007` for `7`, or skips any amount of whitespace,
  reprints those inputs differently.

`printParseViolation` and `parsePrintViolation` check one value or input, or as many as a ``Gen``
draws from a seeded generator, and return the first ``RoundTripViolation`` they find:

```swift
let values = Gen<SplitMix64, Int>.int(in: 0 ... 9_999)
    .map { Entry(key: "k", value: $0) }
    .array(ofCount: Gen<SplitMix64, Int>.int(in: 0 ... 5))

let lawful = entries.printParseViolation(forAll: values, using: SplitMix64(seed: 42))   // nil
let leadingZero = entries.parsePrintViolation("a=07")   // .reprinted(input: "a=07", parsed: [a=7], printed: "a=7")
```

## Topics

### Parsing and printing
- <doc:ParserCombinators>
- ``Parser``
- ``Printer``
- ``ClassicPrinter``
- ``Biparser``
- ``Codec``
- ``ParseError``
- ``RoundTripViolation``

### Role aliases
- ``ByteParser``
- ``ByteCodec``
- ``StringParser``
- ``StringCodec``
- ``ByteDecoder``
- ``ByteEncoder``
- ``DataDecoder``
- ``DataEncoder``
- ``DataDecoderFactory``
- ``DataEncoderFactory``
- ``HasDataDecoderFactory``
- ``HasDataEncoderFactory``
