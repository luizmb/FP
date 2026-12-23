# Parser Combinators

Every building block for ``Parser``, ``Printer`` and ``Codec``, in one place.

## Overview

A format is built from a few primitives (one element, a literal, the rest of the input) joined by
combinators (in a row, one of, many of). The three types share the same vocabulary: when a
combinator exists for more than one of them, it has the same name and the same meaning, so a parser
written first can become a codec later without renaming anything.

In the tables, ✓ means the type has it. Primitives fail with ``ParseError``, so the ones marked "with
`ParseError`" need `E == ParseError<Index>`. A ``Codec`` is a ``Biparser`` whose printer takes the
type its parser produces; the combinators marked "codec" need that alignment, the others work on any
`Biparser`.

The examples share these definitions:

```swift
import CoreFP
import DataStructure

typealias P<A: Sendable> = Parser<Substring, ParseError<String.Index>, A>
typealias C<A: Sendable> = Codec<Substring, ParseError<String.Index>, A>

let digit = P<Character>.satisfy("digit", \.isNumber)
let number = digit.some().map { Int(String($0)) ?? 0 }.expecting("number")
let comma = P<Void>.literal(",")
```

### Running

| Member | Parser | Printer | Biparser | What it does |
|---|:-:|:-:|:-:|---|
| `run(_:)` | ✓ | | | Parses, returning the value and the rest of the input |
| `parse(_:)` | ✓ (`inout`) | | ✓ | Parses from the start (a parser advances its `inout` input) |
| `parseAll(_:)` | ✓ | | ✓ | Parses and requires that the whole input was consumed |
| `run(_:appendingTo:)` | | ✓ | | Prints after an existing output, returning the produced value and the output |
| `print(_:into:)` | | ✓ | | Prints into an `inout` output |
| `print(_:)` | | | ✓ | Prints into a new output |
| `decoder` / `encoder` | | | ✓ | The two directions as one-way ``Convert`` arrows |
| `classic` | | ✓ (`V == Void`) | | The printer as a ``Convert`` into its log |

### Primitives

| Member | Parser | Printer | Codec | Parses | Prints |
|---|:-:|:-:|:-:|---|---|
| `token` | ✓ | ✓ | ✓ | Any one element | The element |
| `satisfy(_:_:)` | ✓ | ✓ | ✓ | One element matching a predicate | The element, if it matches |
| `literal(_:)` | ✓ | ✓ | ✓ | Exactly these elements, producing `Void` | The elements |
| `prefix(while:)` | ✓ | ✓ | ✓ | The longest prefix matching a predicate (possibly empty) | The value, if every element matches |
| `prefix(_:)` | ✓ | ✓ | ✓ | Exactly `n` elements | The value, if it has `n` elements |
| `rest` | ✓ | ✓ | ✓ | Everything that's left | The value |
| `end` | ✓ | ✓ | ✓ | Only at the end of the input | Nothing |
| `empty` | ✓ | ✓ | ✓ | Always fails (the identity of `alt`) | Always fails |
| `fail(expected:)` | ✓ | | | Fails with an expectation | |
| `pure(_:)` | ✓ | ✓ | ✓ | Nothing, producing the value | Nothing |
| `exactly(_:)` | | | ✓ | Nothing, producing the value | Nothing, and only that value |
| `notFollowedBy(_:)` | ✓ | | | Nothing, succeeding only if the parser fails here | |

Text codecs (`Character` input): `digit`, `letter`, `space`, `spaces` (zero or more, prints nothing),
`spaces1` (one or more, prints one space), `newline` (any line break, prints `\n`) and
`string(while:)` (a run of matching characters, as a `String`).

```swift
let keyword = P<Void>.literal("let").seqLeft(P<Void>.notFollowedBy(P<Character>.satisfy("letter", \.isLetter)))

keyword.parseAll("let")       // .success(())
keyword.run("letter").result  // .failure: "let" followed by a letter is an identifier
```

### Transforming values

| Member | Parser | Printer | Biparser | What it does |
|---|:-:|:-:|:-:|---|
| `map(_:)` with a function | ✓ | ✓ | ✓ | Transforms the produced value |
| `map(_:)` with a `PartialIso` | | ✓ (codec) | ✓ (codec) | Both directions: `apply` when parsing, `unapply` when printing |
| `map(_:expecting:)` | | ✓ (codec) | ✓ (codec) | The same, for an iso with its own error type, failing with a label |
| `contramap(_:)` | | ✓ | | Adapts what the printer takes, with a plain function |
| `comap(_:)` | | ✓ | ✓ | Adapts what the printer takes, with a function that may refuse |
| `flatMap(_:)` | ✓ | ✓ | ✓ | The next step depends on the value just produced |
| `apply` / `liftA2` / `zipWith(_:_:)` | ✓ | | | Applicative combination of parsed values |

### Sequencing

| Member | Parser | Printer | Codec | What it does |
|---|:-:|:-:|:-:|---|
| `zip(_:)` | ✓ | ✓ | ✓ | Both in a row, keeping the pair |
| `zip(_:_:_:...)` (static, variadic) | ✓ | | | Several in a row, keeping a tuple |
| `seqRight(_:)` | ✓ | ✓ (`Void` left) | ✓ (`Void` left) | Both in a row, keeping the right value |
| `seqLeft(_:)` | ✓ | ✓ (`Void` right) | ✓ (`Void` right) | Both in a row, keeping the left value |
| `between(_:_:)` | ✓ | | | Between an opening and a closing parser |

```swift
let date = P.zip(number, P<Void>.literal("-").seqRight(number), P<Void>.literal("-").seqRight(number))
date.parseAll("2026-12-19")                                 // .success((2026, 12, 19))

let parenthesised = number.between(P<Void>.literal("("), P<Void>.literal(")"))
parenthesised.parseAll("(7)")                               // .success(7)
```

On a codec, `seqLeft` and `seqRight` only drop `Void` sides (a literal, a separator): a value that
was parsed and then thrown away couldn't be printed back.

### Choice

| Member | Parser | Printer | Biparser | What it does |
|---|:-:|:-:|:-:|---|
| `alt(_:_:)` | ✓ | ✓ | ✓ | The first, or the second if the first failed without consuming input |
| `oneOf(_:_:...)` | ✓ | ✓ | ✓ | The first that succeeds, in order |
| `attempt()` | ✓ | | ✓ | On failure, restores the input, so a surrounding choice can try its next branch |
| `lookAhead()` | ✓ | | | Parses without consuming |
| `optional()` | ✓ | ✓ (codec) | ✓ (codec) | The value, or `nil` when it isn't there |

Choice is committed (Parsec's rule): a branch that consumed input and then failed ends the choice.
With a `Semigroup` error such as ``ParseError``, failures from branches that consumed nothing are
merged, so the error lists everything expected at that point.

```swift
let sign = P<Void>.literal("-").map(const(-1)).optional().map { $0 ?? 1 }
let signed = P.zip(sign, number).map { $0 * $1 }

signed.parseAll("-12")   // .success(-12)
signed.parseAll("12")    // .success(12)
```

### Repetition

| Member | Parser | Printer | Codec | What it does |
|---|:-:|:-:|:-:|---|
| `many()` | ✓ | ✓ | ✓ | Zero or more |
| `some()` | ✓ | | ✓ | One or more |
| `count(_:)` | ✓ | ✓ | ✓ | Exactly `n` |
| `sepBy(_:)` | ✓ | ✓ | ✓ | Zero or more, with a separator between them |
| `sepBy1(_:)` | ✓ | | | One or more, with a separator between them |
| `chainl1(_:)` | ✓ | | | One or more joined by left-associative operators |
| `chainr1(_:)` | ✓ | | | One or more joined by right-associative operators |

```swift
number.sepBy(comma).parseAll("1,2,3")   // .success([1, 2, 3])

let subtract: @Sendable (Int, Int) -> Int = { $0 - $1 }
let minus = P<Void>.literal("-").map(const(subtract))
number.chainl1(minus).parseAll("10-3-2")   // .success(5): (10 - 3) - 2
```

### Size and framing

| Member | Parser | Biparser | What it does |
|---|:-:|:-:|---|
| `isolate(_:)` | ✓ | ✓ | Runs on exactly the next `n` elements and requires all of them consumed |
| `lengthPrefixed(by:)` | | ✓ | A length in elements, then content of that length |
| `countPrefixed(by:)` | | ✓ (codec) | A number of items, then that many items |
| `measured(_:)` | | ✓ | A printer that prints into a fresh output first, then decides from its length |

### Errors and labels

| Member | Parser | Printer | Biparser | What it does |
|---|:-:|:-:|:-:|---|
| `expecting(_:)` | ✓ | ✓ | ✓ | Names what's expected, replacing the inner labels in errors |
| `mapError(_:)` | ✓ | ✓ | ✓ | Converts the failure to your own error type |
| `throwError(_:)` | ✓ | ✓ | ✓ | Fails with this error |
| `catchError(_:)` | ✓ | ✓ | | Recovers from a failure |

### Recursion

| Member | Parser | Printer | Biparser | What it does |
|---|:-:|:-:|:-:|---|
| `lazy(_:)` | ✓ | ✓ | ✓ | Builds the value only when it runs, so a format can refer to itself |

### Printer building blocks

| Member | What it does |
|---|---|
| `Printer.init(_:)` | A printer from a function that appends to an `inout` output |
| `write(_:_:)` | A stack that produces a value and appends to the output |
| `failing(_:)` | A stack that refuses to print |
| `ClassicPrinter.init(_:)` | A printer from a ``Convert`` into its log |
| `product(_:)` / `sum(_:)` / `combine` on ``ClassicPrinter`` | Print a pair, an `Either`, or the same value twice (see ``Printer``) |

### Laws

| Member | What it checks |
|---|---|
| `printParseViolation(_:)` | Printing this value and parsing the result gives it back, using all of the input |
| `parsePrintViolation(_:)` | Parsing this input and printing the result gives back the part that was read |
| `printParseViolation(forAll:count:using:)` | The same, for values drawn from a ``Gen`` |
| `parsePrintViolation(forAll:count:using:)` | The same, for inputs drawn from a ``Gen`` |

Each returns the first ``RoundTripViolation`` found, or `nil`.

### Operators

With `DataStructureOperators` imported, the usual operators spell the same combinators:

| Operator | Named function | Parser | Printer | Biparser |
|---|---|:-:|:-:|:-:|
| `<£>` / `<&>` | `map` (function, or a `PartialIso` on codecs) | ✓ | ✓ | ✓ |
| `£>` / `<£` | `map(const(_:))` | ✓ | | |
| `<*>` | `apply` | ✓ | | |
| `*>` / `<*` | `seqRight` / `seqLeft` | ✓ | ✓ | ✓ |
| `>>-` / `-<<` | `flatMap` | ✓ | ✓ | ✓ |
| `>=>` / `<=<` | `kleisli` / `kleisliBack` | ✓ | ✓ | |
| `<>` | `combine` | | ✓ (`V == Void`) | |
| `<\|>` | `alt` | ✓ | ✓ | ✓ |

## See Also

- ``Parser``
- ``Printer``
- ``ClassicPrinter``
- ``Biparser``
- ``Codec``
- ``ParseError``
- ``RoundTripViolation``
