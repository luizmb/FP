# ``Parser``

Read a value from the front of an input, keep the rest, and fail with a typed error that says what
was expected and where.

## Overview

A `Parser<Input, E, A>` is a function `(inout Input) -> Result<A, E>` as a value: it reads from the
start of `Input`, advances past what it consumed, and produces an `A` or fails with an `E`. `Input`
is any collection that is its own slice: `Substring`, `Substring.UTF8View`, `ArraySlice<UInt8>`,
`ArraySlice<String>` (URL path segments), and so on.

Parsers are small and named, and bigger ones are built from them with combinators: sequencing
(`zip`, `seqLeft`, `seqRight`, `flatMap`), choice (`alt`, `oneOf`), repetition (`many`, `some`,
`sepBy`, `count`), and a few more. The full list, side by side with the printer and codec versions,
is in <doc:ParserCombinators>.

```swift
import CoreFP
import DataStructure

typealias P<A: Sendable> = Parser<Substring, ParseError<String.Index>, A>

let digit = P<Character>.satisfy("digit", \.isNumber)
let number = digit.some().map { Int(String($0)) ?? 0 }.expecting("number")

number.run("42 apples")      // (result: .success(42), rest: " apples")
number.parseAll("42")        // .success(42)
number.parseAll("apples")    // .failure: expected number at offset 0
```

`run` returns the value and what's left of the input; `parseAll` also requires that nothing is left;
`parse(&input)` advances an `inout` input in place.

### Sequencing

`zip` runs parsers one after another and keeps every value. `seqRight` keeps only the right one and
`seqLeft` only the left one, which is how punctuation is skipped:

```swift
let dash = P<Void>.literal("-")
let date = P.zip(number, dash.seqRight(number), dash.seqRight(number))

date.parseAll("2026-12-19")   // .success((2026, 12, 19))
```

`flatMap` is for a step that depends on a value already parsed, such as a count that says how many
items follow:

```swift
let colon = P<Void>.literal(":")
let counted = number.seqLeft(colon).flatMap { digit.count($0) }

counted.parseAll("3:abc")   // .failure: expected digit
counted.parseAll("3:123")   // .success(["1", "2", "3"])
```

### Choice and backtracking

`alt` and `oneOf` try their branches in order. The choice is *committed*, as in Parsec: the next
branch runs only when the previous one failed **without consuming input**. A branch that read some
input and then failed is a real error, which keeps error messages precise and parsing linear. Call
`attempt()` on a branch to backtrack explicitly: on failure it puts the input back.

```swift
let letter = P<Void>.literal("let").seqRight(P<Void>.literal("ter")).map(const("letter"))
let lettuce = P<Void>.literal("let").seqRight(P<Void>.literal("tuce")).map(const("lettuce"))

P.oneOf(letter, lettuce).parseAll("lettuce")             // .failure: `letter` consumed "let", so `lettuce` never runs
P.oneOf(letter.attempt(), lettuce).parseAll("lettuce")   // .success("lettuce")
```

When both branches fail without consuming, their failures merge: a ``ParseError`` lists everything
that was expected at the furthest position reached.

### Errors

Primitives fail with ``ParseError``, which carries the position and the labels of what would have
been accepted. `expecting(_:)` replaces a parser's labels with one readable name ("expected number"
rather than a list of digits). Turn the failure into your own error type with `mapError`:

```swift
struct BadPort: Error { let message: String }

let port = P<Void>.literal("port: ").seqRight(number)
    .mapError { BadPort(message: "expected \($0.expected.joined(separator: " or "))") }
```

### Recursion

A grammar that refers to itself (an expression inside parentheses, a list of lists) goes through
`lazy`, which builds the parser only when it runs:

```swift
@Sendable func depth() -> P<Int> {
    P<Int>.oneOf(
        P<Int>.lazy(depth).between(P<Void>.literal("("), P<Void>.literal(")")).map { $0 + 1 },
        P<Int>.pure(0)
    )
}

depth().parseAll("((()))")   // .success(3)
```

### Operators and left-recursive grammars

`chainl1` and `chainr1` parse one or more values joined by operators, left- or right-associative.
Since a parser can't be left-recursive, `chainl1` is how `1 - 2 - 3` becomes `(1 - 2) - 3`:

```swift
typealias IntOperation = @Sendable (Int, Int) -> Int

let plus: IntOperation = { $0 + $1 }
let times: IntOperation = { $0 * $1 }

@Sendable func expression() -> P<Int> {
    let factor = P.alt(number, P<Int>.lazy(expression).between(P<Void>.literal("("), P<Void>.literal(")")))
    let term = factor.chainl1(P<Void>.literal("*").map(const(times)))
    return term.chainl1(P<Void>.literal("+").map(const(plus)))
}

expression().parseAll("2+3*4")     // .success(14)
expression().parseAll("(2+3)*4")   // .success(20)
```

### Under the hood

`Parser` wraps ``StatefulTResult``: the state is the input not yet consumed. `rawValue` reaches the
whole stack API (`get`, `put`, `catchError`, …). It is its own type rather than an alias because
its choice differs from the stack's: Parsec's committed `alt` instead of the stack's plain
"try the other one".

Most of the time you'll want a parser and a printer for the same format. Describe it once as a
``Codec`` (see <doc:Parsing> and ``Biparser``) and get both.

## See Also

- <doc:Parsing>
- <doc:ParserCombinators>
- ``ParseError``
- ``StringParser``
- ``ByteParser``
