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

When you only need one direction, a printer works on its own. Build one from a function that appends to
the output and returns what it produced, or a failure:

```swift
import CoreFP
import DataStructure

enum PrintError: Error, Equatable { case negative(Int), odd(Int) }
typealias Pr<U: Sendable, V: Sendable> = Printer<String, PrintError, U, V>

let decimal = Pr<Int, Int> { value, output in
    guard value >= 0 else { return .failure(.negative(value)) }
    output += "\(value)"
    return .success(value)
}

decimal.run(42, appendingTo: "n=")   // (result: .success(42), output: "n=42")
decimal.run(-1, appendingTo: "n=")   // (result: .failure(.negative(-1)), output: "n=")
```

A failed print appends nothing: whatever the pieces before the failure wrote is cut off again.
`print(_:into:)` appends to an `inout` output instead.

### Deciding what comes next

`flatMap` hands the produced value to the next printer, which prints the same `U`. Here the stars
depend on the number printed first:

```swift
func stars(_ count: Int) -> Pr<Int, Int> {
    Pr<Int, Int> { _, output in
        output += String(repeating: "*", count: count)
        return .success(count)
    }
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
and Ostermann's `a -> Maybe String`). With nothing to produce, there are three ways to combine two of
them:

| | Prints | Combinator |
|---|---|---|
| Both, same value | `A` with the first printer, then with the second | `combine` (`<>`), and `mconcat` for a list |
| A pair | `(A, B)`, each part with its own printer | `product` (Haskell's `divided`) |
| One of two | `Either<A, B>`, with the printer for the side it holds | `sum` (Haskell's `chosen`) |

```swift
typealias Classic<U: Sendable> = ClassicPrinter<String, PrintError, U>

let natural: Classic<Int> = decimal.map(ignore)
let binary = Classic<Int> { value, output in
    output += String(value, radix: 2)
    return .success(())
}

let pair = natural.product(binary)
pair.run((3, 5), appendingTo: "").output   // "3101"

let either = natural.sum(binary)
either.run(.right(5), appendingTo: "").output   // "101"
```

It's also exactly a ``Convert`` from the value to the appends it makes: `classic` and `init(_:)` move
between the two forms.

### Under the hood

A printer is a `Reader<U, ResultTWriter<E, EndoMut<Output>, V>>`: it reads the value, may fail, and
writes a log of in-place appends. It's stored with the log already applied, as
`(U, inout Output) -> Result<V, E>`, so composed printers write straight to one output and joining two
of them allocates nothing. `rawValue`, calling the printer as a function, and `classic` build the
stack when you ask for it, by printing into a new output first. `write` and `failing` build a stack
for a printer made from a function that returns one; each run of such a printer allocates its log.

`Output` is any `RangeReplaceableCollection`: `String`, `Substring`, `[UInt8]`, `Data`.

To get a parser and a printer for the same format from one description, use a ``Codec`` (see
``Biparser`` and <doc:Parsing>). Every combinator a printer has is listed in <doc:ParserCombinators>.

## See Also

- ``ClassicPrinter``
- ``Convert``
- <doc:Parsing>
- <doc:ParserCombinators>
