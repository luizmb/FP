# ``Printer``

Turn a value into output by appending to it, failing with a typed error when the value can't be
printed.

## Overview

A `Printer<Output, E, U, V>` is the dual of a ``Parser``. Where a parser reads from the front of an
input, a printer appends to the end of an output. It never reads or rewrites what's already there.

It has two value types:

- **`U`, what it prints.** Adapt it with `contramap` (a plain function) or `comap` (a function that
  may refuse, for values the format can't represent).
- **`V`, what it produces**, usually the value it just printed. `map`, `pure` and `flatMap` act on
  it, so a printed value can decide what is printed next.

When you only need one direction, a printer works on its own. Build one from a function that returns
`write` (append something and produce a value) or `failing`:

```swift
import CoreFP
import DataStructure

enum PrintError: Error, Equatable { case negative(Int), odd(Int) }
typealias Pr<U: Sendable, V: Sendable> = Printer<String, PrintError, U, V>

let decimal = Pr<Int, Int> { value in
    value >= 0
        ? Pr<Int, Int>.write(value) { $0 += "\(value)" }
        : Pr<Int, Int>.failing(.negative(value))
}

decimal.run(42, appendingTo: "n=")   // (result: .success(42), output: "n=42")
decimal.run(-1, appendingTo: "n=")   // (result: .failure(.negative(-1)), output: "n=")
```

A failed print appends nothing: the output is only written when every piece succeeded. `print(_:into:)`
appends to an `inout` output instead.

### Deciding what comes next

`flatMap` hands the produced value to the next printer, which prints the same `U`. Here the stars
depend on the number printed first:

```swift
func stars(_ count: Int) -> Pr<Int, Int> {
    Pr<Int, Int>(const(Pr<Int, Int>.write(count) { $0 += String(repeating: "*", count: count) }))
}

decimal.flatMap(stars).run(3, appendingTo: "")   // (result: .success(3), output: "3***")
```

`comap` narrows what the printer accepts and can refuse a value:

```swift
let evenOnly = decimal.comap { (value: Int) in value.isMultiple(of: 2) ? .success(value) : .failure(.odd(value)) }

evenOnly.run(4, appendingTo: "").output   // "4"
evenOnly.run(3, appendingTo: "").result   // .failure(.odd(3))
```

`alt` / `oneOf` try printers in order and keep the first that succeeds; a branch that failed half way
leaves no trace in the output.

### The classic printer

``ClassicPrinter`` is the case `V == Void`: a printer that produces nothing, only output (Rendel
and Ostermann's `a -> Maybe String`). It is exactly a ``Convert`` from the value to the appends it
makes, and `classic` / `init(_:)` move between the two forms. As a `Convert`, it gets three ways to
combine printers for free:

| | Prints | Combinator |
|---|---|---|
| Both, same value | `A` with the first printer, then with the second | `Convert.combine` (`<>`) |
| A pair | `(A, B)`, each part with its own printer | `product` (Haskell's `divided`) |
| One of two | `Either<A, B>`, with the printer for the side it holds | `sum` (Haskell's `chosen`) |

```swift
typealias Classic<U: Sendable> = ClassicPrinter<String, PrintError, U>

let natural = Convert<Int, String, PrintError> { $0 < 0 ? .failure(.negative($0)) : .success("\($0)") }
let binary = Convert<Int, String, PrintError> { .success(String($0, radix: 2)) }

func appending(_ convert: Convert<Int, String, PrintError>) -> Convert<Int, EndoMut<String>, PrintError> {
    convert.map { piece in EndoMut<String> { $0 += piece } }
}

let pair = Classic<(Int, Int)>(appending(natural).product(appending(binary)))
pair.run((3, 5), appendingTo: "").output   // "3101"

let either = Classic<Either<Int, Int>>(appending(natural).sum(appending(binary)))
either.run(.right(5), appendingTo: "").output   // "101"
```

### Under the hood

A printer is a `Reader<U, ResultTWriter<E, EndoMut<Output>, V>>`: it reads the value, may fail, and
writes a log. The log is `EndoMut`: each piece is an in-place append, combining two pieces composes
them, and the output is built once, in place, when the printer runs. `Output` only needs to be
something you can append to, not a `Monoid`.

To get a parser and a printer for the same format from one description, use a ``Codec`` (see
``Biparser`` and <doc:Parsing>). Every combinator a printer has is listed in <doc:ParserCombinators>.

## See Also

- ``ClassicPrinter``
- ``Convert``
- <doc:Parsing>
- <doc:ParserCombinators>
