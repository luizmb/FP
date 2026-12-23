# FP

FP is a Swift library for building programs out of small, predictable pieces. It adds useful operations to the types you already use (`Optional`, `Result`, `Array`, functions, Combine's `Publisher`) and brings new ones for things Swift doesn't model directly: errors you want to collect instead of stopping at the first, data that is still loading, dependencies you want to inject, deep updates to nested structs, and formats you want to parse and print from one description.

You don't need any background in functional programming. This README is a guided tour: it starts with code that looks like everyday Swift, adds one idea at a time, and for each one shows a short example and links to the article that covers it in depth. Everything is a plain named function; the symbolic operators (`>>-`, `<£>`, …) are an optional extra, covered in their own part at the end.

[![Tests](https://github.com/luizmb/FP/actions/workflows/ci.yml/badge.svg)](https://github.com/luizmb/FP/actions)
[![Documentation](https://img.shields.io/badge/docs-online-blue)](https://ios.lu/FP)
[![Swift 6.3+](https://img.shields.io/badge/swift-6.3%2B-orange)](https://swift.org)

**[→ Full API Documentation](https://ios.lu/FP)** · [Installation](#installation) · [Quick Start](#quick-start)

## Contents

- [Installation](#installation)
- [Quick Start](#quick-start)
- [1. More from the types you already use](#1-more-from-the-types-you-already-use)
- [2. New types for your domain](#2-new-types-for-your-domain)
- [3. Combining values (Semigroup and Monoid)](#3-combining-values-semigroup-and-monoid)
- [4. Updating nested data (optics)](#4-updating-nested-data-optics)
- [5. Effects as values](#5-effects-as-values)
- [6. Parsing and printing](#6-parsing-and-printing)
- [7. Building functions from functions](#7-building-functions-from-functions)
- [8. Generating code with macros](#8-generating-code-with-macros)
- [9. Operators (optional)](#9-operators-optional)
- [Reference](#reference)
- [Learning more](#learning-more)
- [Contributing](#contributing)
- [Testing](#testing)
- [Platform Support](#platform-support)
- [License](#license)

## Installation

Add the package with Swift Package Manager:

```swift-sketch
// Package.swift
dependencies: [
    .package(url: "https://github.com/luizmb/FP.git", from: "4.1.0")
]
```

```swift-sketch
.target(
    name: "MyTarget",
    dependencies: [
        .product(name: "FP", package: "FP")
    ]
)
```

Then import it:

```swift
import FP
```

`FP` brings in everything except the macros (`FPMacros`, a separate product). The library is split into smaller modules if you'd rather start small or leave the operators out; see [Modules](#modules).

## Quick Start

A first taste: turn a raw string from a form into a greeting, where any step can fail. These are ordinary Swift functions returning `Result`.

```swift
import FP

enum SignUpError: Error, Sendable { case notANumber, underage, emptyName }

func parseAge(_ raw: String) -> Result<Int, SignUpError> {
    Int(raw).fold(onNone: .failure(.notANumber), onSome: Result.success)
}

func validateAdult(_ age: Int) -> Result<Int, SignUpError> {
    age >= 18 ? .success(age) : .failure(.underage)
}

func greet(_ age: Int) -> String { "Welcome! You are \(age)." }

func onboard(_ raw: String) -> Result<String, SignUpError> {
    parseAge(raw).flatMap(validateAdult).map(greet)
    // with operators: parseAge(raw) >>- validateAdult <&> greet
}

onboard("25")   // .success("Welcome! You are 25.")
onboard("12")   // .failure(.underage)
onboard("abc")  // .failure(.notANumber)
```

`fold` (added by FP to `Optional`) says what to do in each case, nothing and something, in one expression. `flatMap` runs the next step only if the previous one succeeded, and `map` transforms the final value. If something fails, the error travels to the end untouched.

`Result` stops at the first failure. For a form you usually want to report every problem at once, and that's what `Validation` (one of the types FP adds) is for:

```swift
func checkName(_ name: String) -> Validation<[SignUpError], String> {
    name.isEmpty ? .failure([.emptyName]) : .success(name)
}

func checkAge(_ age: Int) -> Validation<[SignUpError], Int> {
    age >= 18 ? .success(age) : .failure([.underage])
}

func signUp(name: String, age: Int) -> Validation<[SignUpError], Person> {
    Validation.zip(checkName(name), checkAge(age)).map(Person.init)
}

signUp(name: "Ana", age: 30)  // .success(Person(name: "Ana", age: 30))
signUp(name: "", age: 12)     // .failure([.emptyName, .underage])
```

That's the whole idea of the library: small functions, joined by a handful of well-known combinators (`map`, `flatMap`, `zip`, `fold`, …) that behave the same way on every type. The rest of this README introduces them one at a time.

<details>
<summary>Types shared by the examples below</summary>

Every `swift` block in this README compiles when the blocks are concatenated from top to bottom (illustrative fragments use `swift-sketch` fences). The examples share these small types:

```swift
struct Item: Identifiable, Sendable { let id: Int; var name: String; var views = 0 }
struct User: Identifiable, Sendable { let id: Int; var name: String }
struct Person: Sendable { var name: String; var age: Int }
struct Address: Sendable { var city: String }
enum Shape: Sendable { case circle(Double); case rectangle(Double, Double) }
struct Account: Sendable { var address: Address; var name: String; var avatar: Shape = .circle(1) }
enum App: Sendable { case loggedIn(Account); case guest }
struct Config: Sendable { var baseURL = "https://example.com" }

// Errors used by the Result examples
enum AppError: Error, Sendable, Equatable { case notFound, offline, invalidInput }

// An error that can be combined with another one (a Monoid, see "Combining values")
struct Problems: Error, Monoid, Equatable {
    var messages: [String]
    static let identity = Problems(messages: [])
    static func combine(_ lhs: Problems, _ rhs: Problems) -> Problems { Problems(messages: lhs.messages + rhs.messages) }
}
```

</details>

## 1. More from the types you already use

Everything in this part works on Swift's own types. Most of it builds on `map` and `flatMap`, which you probably use already.

### Handling a missing value (`fold`)

An optional has two cases, so handling it means saying what to do in each. `fold` does that in one expression, and `withDefault` covers "use this if it's missing" as a function you can pass to `map`:

```swift
Optional(5).fold(onNone: 0, onSome: { $0 * 2 })   // 10
(nil as Int?).fold(onNone: 0, onSome: { $0 * 2 }) // 0
[Optional(1), nil].map(withDefault(0))            // [1, 0]
```

Collapsing a structure into one value is called *folding*, and types that support it are *Foldable*. Arrays get curried folds too (`Array.foldLeft(0, +)`).

### Transforming what's inside (`map`)

`map` changes the value inside a container and leaves the container alone: an array stays the same length, an empty optional stays empty, a failure stays a failure.

```swift
[1, 2, 3].map { $0 * 2 }                         // [2, 4, 6]
Optional(5).map { $0 * 2 }                       // Optional(10)
Result<Int, AppError>.success(5).map { $0 * 2 }  // .success(10)
```

FP gives the same `map` to every type it adds, so once you know it on `Optional` you know it everywhere. A type with a lawful `map` is a *Functor*. Two-sided types also get `bimap`, which maps both sides at once (`result.bimap(onSuccess, onFailure)`).

### Chaining steps that can fail (`flatMap`)

When the function you `map` with returns a container itself, `flatMap` maps and then flattens, so the next step only runs if the previous one produced a value:

```swift
Optional("42").flatMap { Int($0) }   // Optional(42)
Optional("xx").flatMap { Int($0) }   // nil
[1, 2, 3].flatMap { [$0, $0 * 10] }  // [1, 10, 2, 20, 3, 30]: every result of every step
```

Optional chaining (`user?.address?.city`) is the same idea. Types with a lawful `flatMap` are *Monads*. On `Publisher`, FP adds `concatMap`, which runs each inner publisher to completion, in order (Combine's own `flatMap` runs them concurrently). `kleisli` joins two container-returning functions into one:

```swift
func parseInt(_ raw: String) -> Int? { Int(raw) }
func doubleIt(_ n: Int) -> Int? { .some(n * 2) }

let parseAndDouble = Optional.kleisli(parseInt, doubleIt)
parseAndDouble("21")   // Optional(42)
// with operators: parseInt >=> doubleIt
```

### Combining independent values (`zip` and `apply`)

`flatMap` is for steps that depend on each other. When two values are independent, `zip` pairs them, and you get the pair only if both are there:

```swift
Optional.zip(Optional(1), Optional(2))          // Optional((1, 2))
Optional.zip(Optional(1), Optional<Int>.none)   // nil
Result.zip(Result<Int, AppError>.success(1), Result<Int, AppError>.failure(.offline)) // .failure(.offline)
```

`apply` is the same idea when the function itself is inside a container (`Optional<Int>.apply({ $0 * 2 }, Optional(3))` is `Optional(6)`). Types that support it are *Applicatives*.

### All or nothing (`traverse` and `sequence`)

`traverse` maps with a function that may fail and flips the nesting, so `[String]` with a parser gives "all of them parsed, or nothing". `sequence` only flips:

```swift
["1", "2", "3"].traverse { Int($0) }     // Optional([1, 2, 3])
["1", "x", "3"].traverse { Int($0) }     // nil
[Result<Int, AppError>.success(1), .failure(.notFound)].sequence()   // .failure(.notFound)
```

### Falling back to another value (`alt`)

`alt` tries the first value and, if it is empty (`nil`, a failure), falls back to the second, which is only evaluated when needed:

```swift
Optional.alt(nil, Optional(3))                                       // Optional(3)
Result.alt(Result<Int, AppError>.failure(.notFound), .success(3))   // .success(3)
```

### Per-type reference

Every operation on each type, with examples:

| Type | What FP adds |
|------|--------------|
| [Optional](Sources/CoreFP/CoreFP.docc/Optional.md) | `fold`, `zip`, `alt`, `traverse`, `toList`, … |
| [Result](Sources/CoreFP/CoreFP.docc/Result.md) | `zip`, `bimap`, `alt`, `fold`, and four ways to combine results |
| [Array](Sources/CoreFP/CoreFP.docc/Array.md) | `traverse`, `cartesian`, curried folds, … |
| [Publisher](Sources/CoreFP/CoreFP.docc/Publisher.md) | Ordered `concatMap`, `zip`, … _(Apple platforms only)_ |
| [AsyncSequence](Sources/CoreFP/CoreFP.docc/AsyncSequence.md) | `map`, `flatMap`, `zip`, … on Swift Concurrency sequences |
| [Binding](Sources/CoreFP/CoreFP.docc/Binding.md) | SwiftUI `Binding` through any optic (`$model[optic: lens]`) _(Apple platforms only)_ |

### Everyday helpers

A few small additions that need no FP background: a bounds-checked `[safe:]` subscript, an `[id:]` subscript for `Identifiable` elements (with add and remove), `mutate` for copy-with-changes, `clamped(to:)`, `Array.cartesian`, and curried casts.

```swift
[10, 20, 30][safe: 9]                               // nil instead of a crash
[User(id: 1, name: "Ada")][id: 1]?.name             // "Ada"
42.clamped(to: 0...10)                              // 10
[42, "text", 7].compactMap(castOptionally(Int.self)) // [42, 7]
```

→ [Everyday Helpers](Sources/CoreFP/CoreFP.docc/EverydayHelpers.md)

## 2. New types for your domain

Swift gives you `Optional` and `Result`. These types, in the `DataStructure` module, cover other situations that come up in almost every app. All of them support the `map` / `flatMap` / `zip` from part 1 where it makes sense.

### Either: one thing or another

`Either<Left, Right>` holds one of two values. Like `Result`, but neither side has to be an error. `map` and `flatMap` act on `.right`.

```swift
let refs: [Either<Int, String>] = [.left(42), .right("ada")]   // an id or a username
refs.map { $0.match(caseLeft: { "id \($0)" }, caseRight: { "@\($0)" }) }   // ["id 42", "@ada"]
```

→ [Either](Sources/DataStructure/DataStructure.docc/Either.md)

### Validation: collect every error

`Validation<E, A>` is like `Result`, but `zip` keeps going and combines the failures, so a form reports every problem at once (you saw it in the Quick Start). It has no `flatMap` on purpose: a step that depends on a previous value would have to stop.

```swift
Validation<[String], Person>.liftA2({ Person(name: $0, age: $1) })(.failure(["name is empty"]), .failure(["age is negative"]))
// .failure(["name is empty", "age is negative"])
```

→ [Validation](Sources/DataStructure/DataStructure.docc/Validation.md)

### These: this, that, or both

`These<A, B>` adds a third case to `Either`: both values at once, for a result that comes with warnings, or for aligning two lists of different lengths.

```swift
let parsedWithWarnings: These<[String], Int> = .both(["field `age` is deprecated"], 42)
```

→ [These](Sources/DataStructure/DataStructure.docc/These.md)

### Loading: data that takes time

`Loading<Success, Failure>` models the states every screen that fetches data goes through: `idle`, `loading`, `loaded`, `failed`. `loading` and `failed` keep the previous value, so a refresh doesn't blank the screen.

```swift
let feed: Loading<[Item], String> = .failed(error: "offline", previous: [Item(id: 1, name: "A")])
feed.loadedOrPrevious   // Optional([Item(id: 1, name: "A", views: 0)]): still something to show
```

→ [Loading](Sources/DataStructure/DataStructure.docc/Loading.md)

### NonEmpty: at least one element, by type

`NonEmpty<A>` is a collection that can't be empty, so `head`, `first`, `max` and `reduce` without a starting value never need an optional.

```swift
let scores = NonEmpty(head: 3, tail: [9, 4])
scores.head   // 3, not Optional(3)
nonEmpty([Int]())   // nil: the only place emptiness is checked
```

→ [NonEmpty](Sources/DataStructure/DataStructure.docc/NonEmpty.md)

### Zipper: a list with a cursor

`Zipper<A>` is a sequence with a focused element you can move left and right in O(1), for carousels, undo history, or a selected item in a list.

```swift
let pages = Zipper(["intro", "setup", "done"])   // focus on "intro"
pages?.moveRight()?.focus                        // Optional("setup")
```

→ [Zipper](Sources/DataStructure/DataStructure.docc/Zipper.md)

### IdentifiedArray: ordered, with fast lookup by id

`IdentifiedArray` keeps your order like an `Array` and finds, updates and removes by id in O(1). It comes with its own optics.

```swift
var users: IdentifiedArrayOf<User> = IdentifiedArray([User(id: 1, name: "Alice"), User(id: 2, name: "Bob")])
users[id: 2] = User(id: 2, name: "Robert")   // O(1), stays in place
users.ids                                    // [1, 2]
```

→ [IdentifiedArray](Sources/DataStructure/DataStructure.docc/IdentifiedArray.md)

### Newtype: an `Int` that isn't just an `Int`

`Newtype<Tag, RawValue>` gives a value its own type, so a user id can't be passed where an order id is expected. It inherits `Equatable`, `Codable`, the numeric protocols, literals and more from the raw value, and costs nothing at runtime.

```swift
enum UserTag {}
enum OrderTag {}
typealias UserID = Newtype<UserTag, Int>
typealias OrderID = Newtype<OrderTag, Int>

func fetch(_ id: UserID) { /* ... */ }
fetch(UserID(42))       // ✓
// fetch(OrderID(42))   // ✗ compile error: a different type, even though both wrap Int
```

→ [Newtype](Sources/DataStructure/DataStructure.docc/Newtype.md)

### Converting between types

Related types convert with `to…()` going out and `init(_:)` coming in:

```swift
let either: Either<Problems, Int> = .right(1)
either.toResult()                  // Result<Int, Problems>.success(1)
Validation(either).toEither()      // Either<Problems, Int>.right(1)
Loading<Int, AppError>(Result<Int, AppError>.success(1))   // .loaded(1)
```

`Either`, `Result` and other two-case types share one interface through the `SumType2` protocol (`match`, `.a`, `.b`, `from`); see [SumType2](Sources/CoreFP/CoreFP.docc/SumType2.md).

## 3. Combining values (Semigroup and Monoid)

Adding numbers, concatenating strings and arrays, merging dictionaries: they're all "take two values, get one". A **Semigroup** is a type with such a `combine` (associative: grouping doesn't matter, only order). A **Monoid** also has an `identity` that changes nothing (`""`, `[]`, `0` for addition). The same functions then work on all of them, and on your own types:

```swift
String.combine("Hello, ", "World!")     // "Hello, World!"
mconcat([[1, 2], [3], [4, 5]])          // [1, 2, 3, 4, 5], starting from []
mconcat([1, 2, 3] as [Int.Monoids.Sum]).rawValue   // 6
```

Numbers and `Bool` can be combined in more than one way, so they get named wrappers (`Int.Monoids.Sum` / `Product` / `Min` / `Max`, `Bool.Monoids.And` / `Or` / `Xor`, element-wise ones for SIMD vectors). `Result` gets four (`Result.Monoids.Optimistic`, `Pessimistic`, …) depending on whether a success or a failure should win. `Ordering` combines comparators into "by last name, then first name". `foldMap` turns each element into a monoid and combines them all.

Curiosity: lasagna is a semigroup, because putting one lasagna on top of another gives you lasagna. An empty tray would be the identity, making it a monoid.

![Lasagna + Lasagna = Lasagna](docs/lasagna.jpg)

Functions are monoids too: `Endo<A>` wraps `(A) -> A` and combines by running one after the other, and `EndoMut<A>` does the same with `(inout A) -> Void`, changing large values in place instead of copying them.

```swift
let trim = Endo<String> { $0.trimmingCharacters(in: .whitespaces) }
let lower = Endo<String> { $0.lowercased() }
mconcat([trim, lower])("  HeLLo ")   // "hello"
```

→ [Semigroup and Monoid](Sources/CoreFP/CoreFP.docc/SemigroupMonoid.md) · [Endo](Sources/CoreFP/CoreFP.docc/Endo.md) · [EndoMut](Sources/CoreFP/CoreFP.docc/EndoMut.md) · `@DeriveMonoid` in [Macros](Sources/FP/FP.docc/Articles/Macros.md) derives a monoid for a struct, field by field

## 4. Updating nested data (optics)

Swift structs and enums are values, which is great until you need to change a field three levels deep. *Optics* are small values that point at one part of a bigger value, so you can read or update that part without unpacking everything around it. They compose: a path to `address`, then to `city`, is a path to the city.

| Optic | Focuses on | Example |
|---|---|---|
| `Lens` | A field that's always there (structs) | `lens(\Account.address)` |
| `Prism` | One case of an enum | `App.loggedIn` |
| `AffineTraversal` | Something that may not be there (a lens, then a prism; an array index; a dictionary key) | `[Int].ix(2)` |
| `Traversal` | Any number of things (every element, every value) | `[Item].each` |
| `Iso` | The whole value, converted losslessly both ways | meters ↔ feet |
| `PartialIso` | A conversion both ways where either direction may fail | `String` ↔ `Int` |

```swift
let cityLens = lens(\Account.address).compose(lens(\Address.city))   // Lens<Account, String>
// with operators: ^\Account.address >>> ^\Address.city

let ann = Account(address: Address(city: "Paris"), name: "Ann")
cityLens.get(ann)              // "Paris"
cityLens.set(ann, "London")    // Account(address: Address(city: "London"), name: "Ann")

let loggedIn = prism(
    preview: { (app: App) in if case .loggedIn(let account) = app { account } else { nil } },
    review: App.loggedIn
)
let cityIfLoggedIn = loggedIn.compose(cityLens)   // AffineTraversal<App, String>
cityIfLoggedIn.preview(.guest)                    // nil
cityIfLoggedIn.over { $0.uppercased() }(.loggedIn(ann))   // .loggedIn(... city: "PARIS" ...)
```

Composing two optics gives the strongest optic the pair allows (a lens and a prism give an affine traversal; an iso and a lens give a lens). Every optic can `lift` an `EndoMut` into an in-place update of the whole value, which avoids the copy-on-write copies that hand-written updates of `let` fields and enum payloads make. The macros in part 8 (`@Lenses`, `@Prisms`) generate optics for your types.

→ [Optics](Sources/CoreFP/CoreFP.docc/Optics.md) · [Copies and Allocations](Sources/CoreFP/CoreFP.docc/CopiesAndAllocations.md) · [Binding](Sources/CoreFP/CoreFP.docc/Binding.md) (SwiftUI)

## 5. Effects as values

Reading configuration, keeping a counter, writing a log: these usually hide inside functions as globals or captured variables. The types in this part make them visible in the function's type instead, so the function stays easy to test. Nothing runs until you call `run` at the edge of your program.

### Reader: dependencies, supplied later

`Reader<Environment, Output>` is a function waiting for its dependencies. Describe the computation assuming the environment is there, then supply the real one (or a fake one in a test). `contramap` adapts a reader written against a small part to the full environment.

```swift
struct Settings: Sendable { var language: String }

let hello = Reader<Settings, String> { $0.language == "pt" ? "Olá" : "Hello" }
hello.map { "\($0), welcome!" }.run(Settings(language: "pt"))   // "Olá, welcome!"
```

→ [Reader](Sources/DataStructure/DataStructure.docc/Reader.md)

### Stateful: state passed from step to step

`Stateful<S, A>` reads and updates a piece of state while producing a value, so the same computation can run from any starting state. It's named so it doesn't clash with SwiftUI's `@State`.

```swift
let nextTicket = Stateful<Int, String> { counter in
    counter += 1
    return "Ticket #\(counter)"
}

nextTicket.flatMap { first in nextTicket.map { [first, $0] } }.run(10)   // (["Ticket #11", "Ticket #12"], 12)
```

→ [Stateful](Sources/DataStructure/DataStructure.docc/Stateful.md)

### Writer: a value and a log

`Writer<Log, A>` produces a value together with a log; `flatMap` joins the logs for you. Any monoid works as a log.

```swift
func halve(_ n: Int) -> Writer<[String], Int> { Writer(n / 2, ["halved \(n)"]) }

halve(40).flatMap(halve).log   // ["halved 40", "halved 20"]
```

→ [Writer](Sources/DataStructure/DataStructure.docc/Writer.md)

### Gen: random test data

`Gen<R, Value>` describes how to build random values for property-based tests. It's a `Stateful` over a random-number generator that you inject, so a seeded `SplitMix64` replays a failing case exactly.

```swift
typealias G<V> = Gen<SplitMix64, V>

let twoDice = G.zip(G<Int>.int(in: 1...6), G<Int>.int(in: 1...6)).map { $0 + $1 }
var rng = SplitMix64(seed: 42)
twoDice.runInPlace(&rng)   // the same value for the same seed, every time
```

→ [Gen](Sources/DataStructure/DataStructure.docc/Gen.md)

### Convert: a fallible conversion as a value

`Convert<A, B, E>` is a function `A -> Result<B, E>` you can compose (`andThen`), adapt with `contramap`, and combine. It's the shape of decoders and encoders, and of the printers in part 6.

```swift
let parseNumber = Convert<String, Int, AppError> { Int($0).map(Result.success) ?? .failure(.invalidInput) }
parseNumber.contramap(get(\Person.name)).run(Person(name: "42", age: 0))   // .success(42)
```

### Combining effects (transformer stacks)

A `Reader` whose result is an array, a `Stateful` step that can fail: wrap the nested value in its transformer stack and `map` / `flatMap` reach the inner value while keeping both effects. Every combination is its own struct named `OuterTInner` (`ReaderTArray`, `StatefulTEither`, `PublisherTOptional`, … 74 of them).

```swift
let loadPeople: Reader<Config, [Person]> = Reader { _ in [Person(name: "Ada", age: 36)] }

let names = loadPeople.readerT.map(get(\Person.name))   // ReaderTArray<Config, String>: maps each person
names.rawValue                                          // back to Reader<Config, [String]>
```

→ [Monad Transformers](Sources/FP/FP.docc/Articles/MonadTransformers.md) · [coverage of every stack](docs/transformer-coverage.md)

## 6. Parsing and printing

Text and binary formats are values too. A **parser** reads a value from the front of its input and keeps the rest; a **printer** appends a value to an output; a **codec** describes a format once and gives you both, guaranteed to agree. All three fail with a typed error (`ParseError` by default: what was expected, and where).

### Parser

```swift
typealias TextParser<A: Sendable> = Parser<Substring, ParseError<String.Index>, A>

let digit = TextParser<Character>.satisfy("digit", \.isNumber)
let integer = digit.some().map { Int(String($0)) ?? 0 }.expecting("number")
let integers = integer.sepBy(TextParser<Void>.literal(","))

integers.parseAll("1,22,333")   // .success([1, 22, 333])
integer.run("42 apples")        // (result: .success(42), rest: " apples")
```

Choice follows Parsec: `oneOf` / `alt` only try the next branch when the previous one failed without consuming input, and `attempt()` backtracks explicitly. Errors from the branches merge, so a failure lists everything that was expected.

→ [Parser](Sources/DataStructure/DataStructure.docc/Parser.md)

### Printer and ClassicPrinter

A `Printer` only appends, and a failed print leaves the output untouched. It can produce a value as it prints, so what's printed first can decide what comes next. A `ClassicPrinter` produces nothing (just `value -> output`) and combines with `product` (print a pair), `sum` (print an `Either`) and `<>` (print the same value twice).

```swift
enum PrintError: Error { case negative(Int) }

typealias IntPrinter = Printer<String, PrintError, Int, Int>

let decimal = IntPrinter { value, output in
    guard value >= 0 else { return .failure(.negative(value)) }
    output += "\(value)"
    return .success(value)
}
decimal.run(42, appendingTo: "n=")   // (result: .success(42), output: "n=42")
```

→ [Printer](Sources/DataStructure/DataStructure.docc/Printer.md)

### Codec: one description, both directions

A `Codec` is a parser and a printer built together. Values are mapped through `PartialIso`s (conversions that work both ways and may fail either way), so the printer is never written by hand:

```swift
typealias TextCodec<A: Sendable> = Codec<Substring, ParseError<String.Index>, A>

struct NotANumber: Error {}
struct Dimensions: Equatable, Sendable { let width: Int; let height: Int }

let digitsIso = PartialIso<[Character], Int, NotANumber>(
    apply: { Int(String($0)).map(Result.success) ?? .failure(NotANumber()) },
    unapply: { $0 >= 0 ? .success(Array(String($0))) : .failure(NotANumber()) }
)
let dimensionsIso = PartialIso<(Int, Int), Dimensions, Never>(
    apply: { .success(Dimensions(width: $0.0, height: $0.1)) },
    unapply: { .success(($0.width, $0.height)) }
)

let side = TextCodec<Character>.digit.some().map(digitsIso, expecting: "number")
let dimensions = side.seqLeft(TextCodec<Void>.literal("x")).zip(side).map(dimensionsIso, expecting: "dimensions")

dimensions.parseAll("1920x1080")                       // .success(Dimensions(width: 1920, height: 1080))
dimensions.print(Dimensions(width: 800, height: 600))  // .success("800x600")
```

Enum cases come in through prisms (`prism.partial()`), recursive formats through `lazy`, and `printParseViolation` / `parsePrintViolation` check the round-trip laws against values from a `Gen`. A `Biparser` (the general form of a codec) lets the printed and produced types differ, for formats where a printed length decides what follows.

→ [Parsing and Printing](Sources/DataStructure/DataStructure.docc/Parsing.md) · [Biparser and Codec](Sources/DataStructure/DataStructure.docc/Biparser.md)

### Combinators

Formats are built from a few primitives joined by combinators, and the three types share one vocabulary:

| Kind | Combinators |
|---|---|
| Primitives | `token`, `satisfy`, `literal`, `prefix(while:)`, `prefix(_:)`, `rest`, `end`, `empty`, `pure`, `exactly`, `notFollowedBy` |
| Text | `digit`, `letter`, `space`, `spaces`, `spaces1`, `newline`, `string(while:)` |
| Values | `map` (a function, or a `PartialIso` for codecs), `comap`, `contramap`, `flatMap` |
| Sequence | `zip`, `seqLeft`, `seqRight`, `between` |
| Choice | `alt`, `oneOf`, `attempt`, `lookAhead`, `optional` |
| Repetition | `many`, `some`, `count`, `sepBy`, `sepBy1`, `chainl1`, `chainr1` |
| Framing | `isolate`, `lengthPrefixed(by:)`, `countPrefixed(by:)` |
| Errors | `expecting`, `mapError`, `throwError`, `catchError` |
| Recursion | `lazy` |
| Laws | `printParseViolation`, `parsePrintViolation` |

→ [Parser Combinators](Sources/DataStructure/DataStructure.docc/ParserCombinators.md): every combinator, which of the three types has it, and its operator

## 7. Building functions from functions

FP has helpers for making new functions out of existing ones, so a step is named once and reused instead of written as a closure each time. `compose(f, g)` runs `f`, then `g`; `get(\.path)` turns a key path into a function; `id`, `const`, `flip`, `curry`, `partialApply` adapt shapes; `fanout` applies several functions to one input; `equals`, `not`, `and`, `or` build predicates.

```swift
func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespaces) }
func shouted(_ s: String) -> String { s.uppercased() + "!" }

let shout = compose(trimmed, shouted)
["  hi ", "yo"].map(shout)   // ["HI!", "YO!"]
// with operators: trimmed >>> shouted

let people = [Person(name: "Ada", age: 36), Person(name: "Bob", age: 17)]
people.filter(compose(get(\Person.name), equals("Ada")))   // only Ada
people.map(fanout(get(\Person.name), get(\Person.age)))    // [("Ada", 36), ("Bob", 17)]
```

→ [Point-Free Style](Sources/CoreFP/CoreFP.docc/PointFreeStyle.md): every helper, with its signature and an example

## 8. Generating code with macros

`import FPMacros` (a separate product) to generate boilerplate from your declarations:

| Macro | On | Generates |
|---|---|---|
| `@Lenses` | struct | A `Lens` per stored property (`let` ones too, written in place), a memberwise `init`, `with(...)` |
| `@Prisms` | enum | A `Prism` per case, per-case properties (`action.updateName`), `is(.case)`, an exhaustive `match` |
| `@ApplyOptics` | struct or enum | `@Lenses` / `@Prisms` for a whole nested tree (`@NoOptics` opts a node out) |
| `@Iso` | struct | A lossless `Iso` to a tuple of its fields (or to another type) |
| `@DeriveMonoid` | struct | `Semigroup` and `Monoid`, field by field |
| `@Mock` | protocol | A test double whose every requirement is a closure you can override |
| `@Witness` | protocol | The requirements as a `Sendable` struct of closures, for dependency injection |

```swift
import FPMacros

@Lenses
struct Profile { var nickname: String; let joined: Int }

@Prisms
enum Screen { case home; case detail(id: Int) }

Profile.lens.nickname.set(Profile(nickname: "ace", joined: 2020), "pro")   // Profile(nickname: "pro", joined: 2020)
Screen.detail(id: 7).detail                                                // Optional(7)
Screen.home.is(.detail)                                                    // false
```

→ [Macros](Sources/FP/FP.docc/Articles/Macros.md)

## 9. Operators (optional)

Every operator is a shorter spelling of a named function you've already met. They are opt-in (`CoreFPOperators` and `DataStructureOperators`, both included in `FP`), and nothing in the library requires them. Some people find `parseAge(raw) >>- validateAdult <&> greet` easier to read than the chain of method calls; if you don't, skip this part.

```swift
let doubledIfPresent = Optional(5) <&> { $0 * 2 }        // map: Optional(10)
let chained = Optional("42") >>- { Int($0) }             // flatMap: Optional(42)
let firstPresent = (nil as Int?) <|> Optional(3)         // alt: Optional(3)
let joined = "Hello, " <> "World!"                       // combine
let pipeline = "  hello  " |> trimmed |> shouted         // "HELLO!"
let ageLens: Lens<Person, Int> = ^\Person.age            // a key path as a lens
```

| Operator | Flipped | Named function |
|---|---|---|
| `<£>` | `<&>` | `map` (function left / container left) |
| `£>` | `<£` | replace the contents with a constant |
| `<*>` | | `apply` |
| `*>` | `<*` | `seqRight` / `seqLeft` |
| `>>-` | `-<<` | `flatMap` (container left / function left) |
| `>=>` | `<=<` | `kleisli` (left to right / right to left) |
| `->>` | `<<-` | `extend` (comonads) |
| `>>>` | `<<<` | `compose`, for functions and optics |
| `<\|` | `\|>` | function application (function left / value left) |
| `<\|>` | | `alt` |
| `<>` | | `combine` |
| `^` (prefix) | | key path to `Lens` or `@Sendable` getter |
| `±`, `≅` | | range around a value, flipped range match |

> Before adding the operator modules to an existing project, check for symbols you already define. Some (like `<>`, `>>>`, `|>`, or prefix `^`) also appear in other libraries and can cause ambiguity errors.

→ [Operator Vocabulary](Sources/FP/FP.docc/Articles/OperatorVocabulary.md): every operator, which types have it, and the full precedence table

## Reference

### Modules

FP is split into modules so you can import only what you need:

| Module | Contents |
|---|---|
| `CoreFP` | Operations on Swift's own types, optics, Semigroup / Monoid, function helpers, the stacks made only of standard types |
| `CoreFPOperators` _(optional)_ | Operators for `CoreFP` |
| `DataStructure` _(optional)_ | `Either`, `Validation`, `These`, `Loading`, `NonEmpty`, `Zipper`, `IdentifiedArray`, `Newtype`, `Reader`, `Stateful`, `Writer`, `Gen`, `Convert`, `Parser`, `Printer`, `Biparser` / `Codec`, and the other transformer stacks |
| `DataStructureOperators` _(optional)_ | Operators for `DataStructure` |
| `FP` | Re-exports the four above |
| `FPMacros` _(separate product)_ | `@Lenses`, `@Prisms`, `@ApplyOptics`, `@Iso`, `@DeriveMonoid`, `@Mock`, `@Witness`. Pulls in swift-syntax at build time |

```swift-sketch
import CoreFP
import CoreFPOperators
import DataStructure
import DataStructureOperators
```

### Concurrency: Sendable-first

Composition (`map`, `flatMap`, `apply`, `compose`, optics, …) takes and returns `@Sendable` closures everywhere, every type is `Sendable` when its contents are, and side effects stay at the boundary. Swift's implicit key-path-to-function conversion isn't `@Sendable`, so lift key paths with `get(\.path)` (or `^\.path`) when composing.

→ [Sendable-First Composition](Sources/FP/FP.docc/Articles/SendableFirst.md)

### Coming from Haskell

The [Coming from Haskell](Sources/FP/FP.docc/Articles/ComingFromHaskell.md) article maps Haskell's types and operators to this library and explains which semantics FP follows (Haskell is the source of truth: `<*>` is `ap` wherever there is a monad, and a stack only gets `flatMap` where `transformers` defines a lawful monad).

## Learning more

New to functional programming? These are some of the best starting points:

- [Functors, Applicatives, and Monads in Pictures](https://mokacoding.com/blog/functor-applicative-monads-in-pictures/), a visual, intuition-first introduction to the core concepts
- [Learn You a Haskell for Great Good!](https://learnyouahaskell.github.io/), a beginner-friendly free book that explains the ideas behind this library

For a hands-on walkthrough, see the "Modeling Failures" tutorial and the full article catalogue at **[ios.lu/FP](https://ios.lu/FP)**.

Using Claude Code (or another AI assistant) with this library? [`docs/claude-skills`](docs/claude-skills/README.md) has task-oriented prompt templates for both using the library and extending it.

## Contributing

Contributions are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) for the setup, the branch naming and the architecture rules (every operator delegates to a named function and has a flipped counterpart; core modules and their tests never use operators; transformer stacks are generated by `Scripts/GenerateTransformers.swift`, never edited by hand). [CHANGELOG.md](CHANGELOG.md) has the history of released versions.

## Testing

The test suite checks the Functor, Applicative and Monad laws, the round-trip laws of the codecs, and every operator, across all types and transformer stacks. Every `swift` block in this README and in the DocC articles is type-checked by `Scripts/CheckDocSnippets.swift`.

```bash
swift test                                        # everything
swift test --filter "EitherFunctorTests/flatMap"  # one test (Swift Testing uses / as separator)
```

## Platform Support

| Platform | Minimum Version      |
|----------|----------------------|
| macOS    | 10.15+               |
| iOS      | 13.0+                |
| tvOS     | 13.0+                |
| watchOS  | 6.0+                 |
| visionOS | 1.0+                 |
| Linux    | Swift 6.3+ toolchain |
| Windows  | Swift 6.3+ toolchain |
| Android  | Swift 6.3+ toolchain |

Combine-based features (`Publisher` extensions, `PublisherT*` stacks) and the SwiftUI `Binding` bridge are Apple-only (`#if canImport(Combine)` / `canImport(SwiftUI)`). The `ReaderTPublisher`, `StatefulTPublisher` and `WriterTPublisher` stacks require macOS 13 / iOS 16 / tvOS 16 / watchOS 9. Everything else builds and is tested on Linux, Windows, and Android.

## License

Apache-2.0
