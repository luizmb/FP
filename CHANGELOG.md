# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Breaking
- **`Printer`'s `Output` must be a `RangeReplaceableCollection`** (it was any `Sendable` type), as
  `Biparser`'s input already is. Printers now write straight to the output, and a failed one is undone
  by cutting the output back to its previous end. A printer's function must only append. (#146)
- **`DataDecoderFactory` and `DataEncoderFactory` take `SendableMetatype` types**: conformances and
  generic callers write `Decodable & SendableMetatype` / `Encodable & SendableMetatype`. A conformance
  can now capture the type in its `@Sendable` closure without a warning. Values needn't be `Sendable`.
  (#147)
- **`JSONDecoder` and `JSONEncoder` conform to the factories in FP**: remove `@retroactive`
  conformances declared elsewhere, which now clash with these. (#147)
- **One `run` across the naming standard** (#127): `Reader.runReader` is now `run`,
  `Stateful.runStateful(_:)` is now `run(_:)` (returning `(value:, state:)`, as the `Stateful`-outer
  stacks do), and `Writer.runWriter()` is now `run()` (returning `(value:, log:)`). `Stateful`'s
  stored `inout` function, which was `run`, is now `runInPlace` (`callAsFunction(&state)` still
  calls it). `--check` rejects the old names.
- **`Parser.next`, `Printer.next` and `Biparser.next` are now `token`** (Parsec's `anyToken`, the
  name #124 lists). (#124)
- **`Semigroup.sconcat` takes the tail as `ArraySlice<Self>`** (was `[Self]`), so the default
  `Monoid.mconcat` hands `values.dropFirst()` to `sconcat` without copying the tail. The free
  `sconcat(_:_:)` still takes an array. A conformer that overrides `sconcat` must change its
  signature: an override still written with `[Self]` compiles, but becomes an unrelated static
  method, and the default left fold silently takes its place. (#123)
- **`Reader.contramapEnvironment` is now `contramap`** (method and curried static form), the same
  name the `ReaderT` stacks use. (#124)
- **One name per operation across the sum types** (#127 naming standard): `map` maps the value side,
  `mapError` the failure side (`mapLeft` stays on `Either`, whose left isn't necessarily an error).
  Removed: `Either.mapRight` and `Validation.mapSuccess` (use `map`), `Validation.mapFailure` (use
  `mapError`), `Result.mapLeft` / `mapRight` and `Publisher.mapLeft` / `mapRight` (use the standard
  library's `map` / `mapError`). The generator's `--check` now rejects them. (#127)

### Added
- **`Convert` composes end to end** (#147): `andThen(_:)`, and `>>>` / `<<<`, chain a
  `Convert<A, B, E>` and a `Convert<B, C, E>` into a `Convert<A, C, E>`. `Convert(Result.success)` is
  the identity.
- **`JSONDecoder: DataDecoderFactory` and `JSONEncoder: DataEncoderFactory`** (#147), moved from
  NetworkTools. An error that isn't a `DecodingError` / `EncodingError` is kept as the
  `underlyingError`.
- **Printers in place** (#146): `Printer` has an initialiser from a `(U, inout Output) -> Result<V, E>`
  function, and `ClassicPrinter` its own `product`, `sum`, `combine` / `<>`, `identity` and `mconcat`.
  Composed printers no longer allocate per field or per join. A printer built from a stack (`write`)
  or combined through `classic` still allocates its log on every run.
- **The naming standard on the base types** (#127): `Stateful.state`, and `throwError` /
  `catchError` on `Result`, `Optional` and `Either` (the names their stacks already use). Every
  traversable base type (`Array`, `Optional`, `Result`, `Either`, `NonEmpty`, `Validation`,
  `Writer`) now traverses into all five targets (`Optional`, `Array`, `Result`, `Either`,
  `Validation`); the twelve missing pairs are added, and the stacks gain the matching overloads
  (CoreFP stacks get their `Either` / `Validation` ones in DataStructure). `--check` now also
  requires the standard names on each base type.
- **`hoistInner` on every stack** (#127 step 6, Haskell's `hoist`). It changes the inner layer
  with a natural transformation and keeps the outer one, returning the nested value; the lifting
  property (`.readerT`, `.arrayT`, …) wraps it into the stack the new layers make. One generic
  overload per stack, no per-target overloads. The coverage report has no gaps left outside the
  stream stacks, which belong to ReactiveConcurrency.
- **Traversable and Foldable on the stacks** (#127 step 5). The 31 stacks whose two layers are
  both traversable get `traverse` and `sequence`, outer layer first, into every applicative both
  layers' own `traverse` supports (`Optional`, `Array`, `Result`, `Either`, `Validation`), plus
  `foldMap`. Generated from the capability table; the coverage report shows no Traversable gaps.
  The Monad Transformers article gains a section on every capability past the monad, and now
  documents `liftOuter` / `liftInner`.
- **Codec completion** (#124): `decoder` / `encoder` project a codec onto its one-way halves
  (`Convert`; the decoder reads the whole input); `exactly(_:)` reads and prints nothing and
  refuses to print any value but its own (Rendel and Ostermann's `pure`). `Biparser`'s functor,
  monad and `comap` laws are property-tested. Role aliases over the building-block inputs:
  `ByteParser`, `ByteCodec`, `StringParser`, `StringCodec`, `ByteDecoder`, `ByteEncoder`, and the
  `Codable` ones moved from NetworkTools: `DataDecoder`, `DataEncoder`, `DataDecoderFactory`,
  `DataEncoderFactory`, `HasDataDecoderFactory`, `HasDataEncoderFactory`.
- **Round-trip laws for codecs, examples, docs and benchmarks** (#124 step 7).
  `printParseViolation` and `parsePrintViolation` check a `Codec`'s two round-trip laws on one
  value or input, or on `count` draws from a `Gen` with a caller-seeded generator, and return the
  first `RoundTripViolation` (`unprintable`, `unparseable`, `leftover`, `changed`,
  `unreprintable`, `reprinted`). A new DocC article, *Parsing and Printing*, credits Parsec,
  Rendel and Ostermann, and Xia, Orchard and Wang, and walks through a key/value list, recursion
  through `lazy` and the laws. Tests check both laws on three generic formats (a key/value list,
  arithmetic with precedence and parentheses, nested lists). `BenchmarkSuite` gains
  `ParserBenchmarks`: sequencing, choice, recursion and single-character appends.
- **Codec prefixes and character primitives** (#124 step 6). Structural: `isolate(_:)`,
  `lengthPrefixed(by:)` (the length is parsed first and the body must consume exactly that many
  elements; printing measures the body), `countPrefixed(by:)`, each with any length codec.
  Characters: `digit`, `letter`, `space`, `spaces` (zero or more, prints nothing), `spaces1` (one
  or more, prints one space), `newline` (any line break, prints `\n`), `string(while:)`. Every
  primitive prints only what it could parse back. Encodings (endianness, number syntax) belong to
  the libraries that define formats, built on these.
- **`Printer<Output, E, U, V>`, `Biparser<Input, E, U, V>` and `Codec<Input, E, A>`** (#124 step
  5). `Printer` is `Parser`'s dual, built from existing pieces: `Parser` is State over the text it
  consumes (`StatefulTResult`); `Printer` reads the value and only appends, so it's
  `Reader<U, ResultTWriter<E, EndoMut<Output>, V>>`. The log is `EndoMut<Output>`: each piece is an
  in-place append, composing two copies nothing, and the output is built once when the printer
  runs, so `Output` only needs to be appendable. Two value types (Xia, Orchard and Wang): it's
  contravariant in what it prints (`comap`, `contramap`) and a functor and monad in what it
  produces (`map`, `pure`, `flatMap`, Kleisli), so a printed value can decide what's printed next.
  `printer(value)` is its `ResultTWriter`, with `tell` / `listen` / `censor`. The classic printer
  (`a -> output`) is `V == Void`, named `ClassicPrinter<Output, E, A>`, which is a `Convert<U, EndoMut<Output>, E>` (`.classic`,
  `init(_:)`): its `product`, `sum` and `<>` are `ReaderTResult`'s. `Biparser` is a `Parser` and a
  `Printer` side by side; every operation pairs theirs. `Codec` (`U == V`, Rendel and Ostermann's
  invertible syntax) maps through `PartialIso`s (`map(_:)`, `map(_:expecting:)`), pairs with `zip`,
  sequences `Void` codecs with `seqRight` / `seqLeft`, and repeats with `many`, `some`, `sepBy`
  (one flat log, not n compositions), `count`, `optional`. Choice parses with Parsec semantics and
  prints the first branch that accepts the value. `lazy` for recursive formats. Primitives on all
  three: `literal`, `satisfy`, `next`, `prefix(while:)`, `prefix(_:)`, `rest`, `end`, `empty`,
  `expecting`. Operators for `Printer` and `Biparser`: `<£>` / `<&>` (functions and partial isos),
  `>>-`, `-<<`, `>=>`, `<=<` (Printer), `*>`, `<*`, `<|>`. Laws and round trips property-tested.
  - `ParseError.position` is now optional: a printer fails on a value, not at a place in the output
    (`ParseError(expected:)`). A positioned failure wins over one without.
  - **Breaking against #131:** the `Printer<A, E, Output>` alias of `Convert` is gone; `Printer` is
    now this struct.
- **`Parser<Input, E, A>`** (#124 step 3): a struct wrapping `StatefulTResult<Input, E, A>` (the
  state is the unconsumed input), over any collection that is its own slice (`Substring`,
  `ArraySlice<UInt8>`, …). Functor / applicative / monad (`map`, `pure`, `apply`, `flatMap`,
  Kleisli, variadic `zip`, `zipWith`), `throwError` / `catchError` / `mapError`, and `lazy` for
  recursive grammars. Parsec choice: `alt` / `<|>` / `oneOf` try the right side only when the left
  failed without consuming input; `attempt()` backtracks; `lookAhead()`, `optional()`.
  Repetition: `many()`, `some()`, `count(_:)`, `sepBy(_:)`, `sepBy1(_:)`, `between(_:_:)`,
  `chainl1(_:)`, `chainr1(_:)`. `ParseError<Position>` (position and expected alternatives, a
  `Semigroup` so choice merges expectations, furthest failure wins) and the primitives that use
  it: `satisfy`, `next`, `literal`, `prefix(while:)`, `prefix(_:)`, `rest`, `end`, `empty`,
  `fail(expected:)`, `notFollowedBy`, `isolate(_:)`, `expecting(_:)`, `parseAll(_:)`. Operators
  `<£>`, `<&>`, `£>`, `<£`, `<*>`, `*>`, `<*`, `>>-`, `-<<`, `>=>`, `<=<`, `<|>`. Laws tested.
- **Alternative, Bifunctor and Zip on transformer stacks** (#127 step 4), generated from the
  capability table, laws tested. `alt(_:_:)` / `<|>` on 44 stacks: through the inner layer
  (`MaybeT` / `ExceptT` style: run the left side, fall back to the right where its inner value
  failed, combining with the inner type's `alt`) on monad stacks and Reader / Stateful outers,
  otherwise through the outer layer. The right side is an `@autoclosure`, built only when needed.
  `empty` where the chosen layer is Optional or Array. `bimap` where the inner layer is Result,
  Either or Validation, in that type's own argument order. `zip(_:)` / `zipWith(_:_:)` on every
  applicative stack. Stateful-outer stacks thread state through a failed left side (Haskell's
  `ExceptT e (State s)`); there's no backtracking.
- **mtl operations on transformer stacks**, generated from the capability table. Reader-outer:
  `ask`, `asks(_:)`, `local(_:)`. Stateful-outer: `get`, `gets(_:)`, `put(_:)`, `modify(_:)`,
  `state(_:)`. A Writer layer: `tell(_:)`, `listen()`, `censor(_:)`. A Result, Either or Optional
  inner layer on a monad stack: `throwError(_:)`, `catchError(_:)`. Every non-stream stack with a
  Result / Validation inner gets `mapError(_:)`, with an Either inner `mapLeft(_:)`
  (`ReaderTResult.mapError` moved into the generator). Laws tested. (#127)
- **Running and lifting on transformer stacks.** Stateful-outer stacks get a closure `init(_:)`,
  `run(_:)` (value and final state), `eval(_:)` and `exec(_:)`; Writer-outer stacks get
  `init(_:log:)` and `run()`. Every stack without a stream layer gets `liftOuter(_:)` and
  `liftInner(_:)` (Haskell's `lift`, named by the layer it takes), with the MonadTrans laws tested.
  (#127)
- **Transformer capability table** in the generator: per-layer facts and one composition rule per
  capability (Running, MonadTrans, MFunctor, MonadReader / State / Writer / Error, Bifunctor,
  Alternative, Traversable, Zip) derive what each stack should have. `docs/transformer-coverage.md`
  lists every stack's coverage, and CI checks that the generated output is current and that the
  table and naming standard match the base types. No new members yet. (#127)
- **`@Prisms` generates `match(caseA:caseB:…)`**, an exhaustive fold with one closure per case,
  labelled by the case name and taking the case's payload. Leaving a case out is a "missing
  argument" compile error, the same guarantee as `switch`. New `PrismsOptions.match` slice, part of
  `.all`.
- **`ReaderTResult.product` / `sum`** (Haskell's `divided` / `chosen`): run a pair, each part with
  its own stack, combining the results; run an `Either` with the stack of its side. (#131)
- **`Convert<A, B, E>`**, a fallible conversion `A -> Result<B, E>`, is a typealias of
  `ReaderTResult<A, E, B>`, so it has the whole `ReaderTResult` surface. It replaces NetworkTools'
  own `Convert` struct. (#124)
- **Every `ReaderT` stack** gets a closure `init(_:)`, `run(_:)`, `callAsFunction(_:)` and
  `contramap(_:)` (with a curried static form), so it can be built from and run as a function
  without going through `rawValue`. (#124)
- **`ReaderTResult`** gets `mapError(_:)`, `embed(_:)` (lift the failure into a larger error type
  through a `Prism`), and `Semigroup`/`Monoid` instances when its value is one: both sides run
  against the same environment, their values append left first, and the first failure wins. (#124)
- **`PartialIso<A, B, E>`**, a pair of fallible conversions that undo each other where they
  succeed (Rendel and Ostermann, 2010), with typed failures in both directions: `inverted`,
  `compose` (`>>>` / `<<<`, also with `Iso` on either side), `product`, `sum`, `mapError` and
  `identity`. It lives in CoreFP next to `Iso` and `Prism`; each direction is a plain
  `(A) -> Result<B, E>` (`Convert(iso.apply)` makes it an arrow). `Iso.partial()` and
  `Prism.partial(mismatch:)` lift the optics into it, and `Prism.partial()` fails with the new
  `CaseMismatch<S>`, which carries the value that wasn't the prism's case. The partial-iso laws are
  property-tested. (#124)

### Performance
- **Parsers, printers and codecs run 2–9× faster, with no API change.** The parser and printer
  hot paths are `@inlinable`, so they specialise in the caller's module instead of going through
  witness tables; `Parser`'s and `Printer`'s functor / monad / applicative / error combinators run
  as one closure over the input instead of through the `StatefulTResult` / `ResultTWriter` layers;
  `ParseError` stores one expectation without an array; and `oneOf` (on `Parser`, `Printer` and
  `Biparser`) is one loop that merges failures only when every branch fails, by running the
  branches again (they're pure, so the merged error is the same as before). On `ParserBenchmarks`
  (10k items): choice among 10 literals 125 → 14 ms (64k → 12 allocations), key=value parse
  149 → 32 ms, nested-list parse 314 → 107 ms, 100k single-character appends 170 → 51 ms,
  key=value print 239 → 95 ms, nested-list print 394 → 146 ms.
- **Traversal reads build no intermediate arrays.** Every `Traversal` and `IndexedTraversal`
  carries a fold primitive, `forEach`, which composition nests, so a chain visits its leaves in one
  pass. A composed `getAll` collects into a single array instead of one array per focus per link
  (`[Team].each >>> \.members >>> [Member].each >>> \.name` used to allocate a one-element array for
  every member). `lens >>> each` returns the inner collection's own array. On a 7-link chain over
  10k foci, `getAll` is 57% faster with 39% fewer allocations.
- **`each` reads and writes contiguous collections through their buffer.** Called from code that
  isn't specialised (any app calling into FP), `Collection`'s subscript went through protocol
  witnesses that heap-allocate their accessor frame, a malloc per element read or written. `each`
  on `Array`, `ContiguousArray` and `ArraySlice` now uses `withContiguous(Mutable)StorageIfAvailable`,
  and falls back to indices for other collections. `modifyMut` through a 7-link chain over 10k
  elements went from 11,100 mallocs to 0 (84% faster); `getAll` from 22K mallocs to 14.
- **`eachIndexed`, `ix` and `IdentifiedArray.traversed` go through the buffer too.** On
  collections indexed by `Range<Int>` (`Array`, `ContiguousArray`, `ArraySlice`), `eachIndexed`
  and `ix(_:)` read and write contiguous storage at offset `index - startIndex`; other collections,
  and generic code that only knows `MutableCollection`, keep walking indices. `ix(id:)`,
  `ix(id:by:)` (key path and closure) search contiguous storage through its buffer, read-only, so a
  miss never makes shared storage unique. Over 10k elements: `eachIndexed` folds 98% faster (30,000
  mallocs to 1) and mutates 97% faster (10,000 to 1); `ix(id:)` matching halfway is 83–87% faster
  (10,002 mallocs to 0); `ix(_:)` no longer allocates; `IdentifiedArray.traversed` folds 46% faster
  and mutates 81% faster with no per-element retain/release.
- **`Dictionary.eachValue` and `eachValueIndexed` mutate through one `values` access** instead of
  re-entering `dict.values` per value: `eachValue` 53% faster, `eachValueIndexed` 49% faster,
  75–80% fewer retains/releases. `eachValueIndexed` copies the keys into one array first (one
  allocation), because they can't be read while `values` is held for writing.
- **`Iso.traversal` mutates in place** through `Iso.modifyMut` instead of copying the focus.
- **`IdentifiedArray` tail operations are O(1)**: removing the last element (`remove(at:)` /
  `remove(id:)`) no longer scans the whole hash table to reindex positions (nothing follows it),
  and `insert(_:at: count)` is now an `append`. Stack-like use (push and pop at the end) is
  constant-time; inserting or removing elsewhere stays O(n).
- **`Zipper` moves are O(1)** (they were O(n), despite the docs): a zipper is now one shared
  `elements` array plus `focusedIndex`. `moveLeft()`/`moveRight()` stay non-mutating and return a
  new zipper over the same buffer, so old zippers remain valid and copy-on-write never triggers.
  `toArray()` is O(1), `duplicate()`/`extend` are O(n) instead of O(n²). New
  `Zipper(_:focusedAt:)`. Codable keeps the `left`/`focus`/`right` format.
- **Linear-time folds and traversals**: `Array.traverse` (Optional / Result), `OptionalTArray`
  bind, NonEmpty `traverse` (Validation), the NonEmpty transformer binds and Writer log folds no
  longer rebuild a growing array per element (O(n²) → O(n)).
- **`sconcat` overrides** for `NonEmpty`, `Set` and `Dictionary` fold into one accumulator in
  place, so `mconcat`/`sconcat` of many values is linear.
- **In-place optics**: `Lens.traversal`, `Prism.traversal`, `Dictionary.eachValue(Indexed)` and
  `Stateful` `zoom` (Lens, Prism, AffineTraversal) now go through the optic's own
  `modifyMut`/`tryModifyMut`, so key-path optics mutate the focused buffer without copying it.
- **Prism and Iso mutate their payload in place.** A `Prism` (every `@Prisms` prism and the
  hand-written ones on `Optional`, `Result`, `Either`, `Validation`, `Loading`) and an `Iso`
  (`lift`, `asLens`, `asPrism`, `asAffineTraversal`) take the focus out and rebuild the whole with
  `review` / `reverseGet`. They now `consume` the old whole first, so a CoW payload (`case
  list([Item])`) is no longer copied on the first write. That was always the case in debug builds,
  and in release builds whenever the optimiser didn't happen to remove it. `Prism.lift`,
  `Prism.zoom` and every composed chain with a prism link benefit.
- **`ix(key:)` on `Dictionary` and `affineTraversal(\.optionalProperty)`** mutate in place (through
  `dict.values[index]` and `Optional.take()`) instead of copying the value out and back.
- **Pure optic writes can run in place.** `Lens.set`, `AffineTraversal.set`, `Prism.set`,
  `Traversal.setAll` and every optic's `over` take the whole as `consuming`, and the composed
  `set`s write through the in-place path (`outer.modifyMut` + `inner.set`). Handing the value over
  (`model = optic.set(consume model, x)`, a temporary, or a last use the optimiser sees) writes in
  place; a caller that keeps using the original still gets a copy, so value semantics are unchanged.
  Before, `[Int].ix(3).set(xs, 42)` and `(\.items >>> ix(0)).over(f)(model)` copied the whole
  buffer on every call, even in release builds.
- **`Mutable.mutate` and `NonEmpty.append(_:)` / `append(contentsOf:)` are `consuming`**:
  `x.mutate { … }` and `list.append(e)` on a value handed over mutate / grow the existing buffer.
- **`@Lenses` lenses on `let` properties mutate in place.** Their `modifyMut` (and so `lift`,
  `zoom` and composed chains) used to rebuild the struct while the old value still held the
  focused field, so a CoW field (`let items: [Item]`) was copied on every write, in debug and
  release. The macro now emits a private `__fieldsIso` (the struct as a tuple of its init
  parameters, rebuilt through the same init `with(...)` uses) and each `let` lens writes through
  `Iso.modifyMut`, which gives up the old struct first. `@ApplyOptics` gets the same lenses.

- **`@Lenses` / `@Prisms` namespaces build only the optic you read.** The `Lenses` and `Prisms`
  structs held every optic as a stored field, and `static var lens` / `prism` is computed (a
  `static let` isn't allowed in generic contexts), so `Board.lens.items` built every lens of
  `Board`, and a case accessor (`feed.posts`, which reads `Self.prism.posts`) built every prism of
  the enum. The members are now get-only computed properties: same call syntax and key paths
  (`\Lenses.items`, the `@dynamicMemberLookup` subscript), and `Lenses()` / `Prisms()` are empty.
  About 6× faster per access on a 10-field struct in release builds. The hand-written `Prisms` of
  `Optional`, `Result`, `Either`, `Validation` and `Loading` follow the same shape.

### Added
- **Traversal folds**: `forEach` on `Traversal` (and `IndexedTraversal`), plus `reduce(_:into:_:)`,
  `foldMap(_:_:)` (Haskell's `foldMapOf`) and `count(_:)` (`lengthOf`) built on it. None of them
  builds an array: summing a field over a 7-link chain is 90% faster than `getAll(...).reduce`
  was. New inits: `Traversal(forEach:modifyMut:)` derives `getAll`, and
  `Traversal(getAll:forEach:modifyMut:)` takes all three; `Traversal(getAll:modifyMut:)` still
  works and derives `forEach` from the array. Same for `IndexedTraversal`.
- **Transformer stacks are their own types** (Haskell's `newtype` per transformer). Every stack is
  now a concrete struct named `OuterTInner` wrapping the whole nested value, 74 in total:
  `ReaderTArray<Env, A>` around `Reader<Env, [A]>`, `StatefulTEither<S, L, A>` around
  `Stateful<S, Either<L, A>>`, `PublisherTOptional<Failure, A>` around `AnyPublisher<A?, Failure>`,
  `AsyncStreamTResult<E, A>` around `AsyncStream<Result<A, E>>`, and so on (the full matrix is in the
  Monad Transformers article). Each one has:
  - `rawValue`, `init(rawValue:)` and the unlabelled `init(_:)`, a conditional `Sendable`;
  - functor / applicative surface with plain names, `map`, static `fmap`, static `pure`, static
    `apply`, static `liftA2`, `seqRight`, `seqLeft`, and on lawful monads `flatMap`, static `bind`,
    static `kleisli` / `kleisliBack` (no `T` suffixes);
  - the base operators, `<£>`, `<&>`, `£>`, `<£`, `<*>`, `*>`, `<*`, plus `>>-`, `-<<`, `>=>`, `<=<`
    on lawful monads (no new operators);
  - a Haskell-named escape hatch `(O) -> O2` to reach the whole API of the underlying types:
    `mapReaderT`, `mapStateT`, `mapPublisherT`, `mapAsyncStreamT` (by the outer layer),
    `mapMaybeT`, `mapExceptT`, `mapWriterT` (by the inner layer), and `mapArrayT`, `mapOptionalT`,
    `mapEitherT`, `mapResultT`, `mapValidationT` for Compose-like stacks (rule in CONTRIBUTING);
  - a lifting property on the outer type, named after it: `reader.readerT`, `stateful.statefulT`,
    `writer.writerT`, `publisher.publisherT`, `asyncStream.asyncStreamT`, `array.arrayT`,
    `optional.optionalT`, `result.resultT`, `either.eitherT`, `validation.validationT`,
    `nonEmpty.nonEmptyT` (key-path friendly).
- **`TransformerStack<O, I>` and `MonadT<O, I>` protocols** (`O` the nested value, `I` its inner
  layer). Lawful monad stacks conform to `MonadT`; applicative-only ones (every `ValidationT*`, a
  list inside a non-commutative effect, `Writer` outside another monad, …) and the functor-only
  `AsyncStreamTStateful` conform to `TransformerStack`. `TransformerStack` mirrors
  `RawRepresentable` without refining it (Swift 6.3 breaks inference for generic `RawRepresentable`
  structs whose `RawValue` is an `Optional`).
- **Inner-shape protocols** `ArrayLike`, `OptionalLike`, `ResultLike`, `AsyncStreamLike`,
  `EitherLike`, `NonEmptyLike`, `WriterLike`, `ValidationLike`, `ReaderLike`, `StatefulLike`: one
  conformer each, identity requirements only, so the lifting properties are O(1) and never copy.
- **`Scripts/GenerateTransformers.swift`**, a dependency-free dev-time generator that writes the
  stacks into `Sources/*/Transformer/Generated/` from a table (one `Stack(.outer, .inner, kind)`
  line per stack). Library consumers never run it and nothing is added to their build.
- **`@Prisms` now generates one plain per-case property per case** (`shape.circle: Double?`,
  `loading.loaded: Success?`, etc.), typed `Payload?` and delegating to the `Prism` the macro
  already generates. Restores the ergonomics an earlier `@dynamicMemberLookup`-based design
  offered before it was removed (2026-06-17) for consistency between hand-written and
  macro-generated Prisms — but without reintroducing `@dynamicMemberLookup`: the macro can
  name every case explicitly at expansion time, so a named property per case is both simpler
  and more discoverable (autocomplete, no indirection through `PrismFocus`) than the
  dynamic-member subscript it replaces. Applied identically to the 5 hand-written Prism types
  (`Either`, `Loading`, `Validation`, `Optional`, `Result`) so macro and manual output stay in
  lockstep.
- Wired the previously-orphaned `ExpandOptic` executable target (and its `FPMacrosExpander`
  dependency) into `Package.swift` — both existed on disk and were referenced by
  `.swiftlint.yml`, but were never buildable via `swift build`/`swift run`. `swift run
  ExpandOptic <file.swift>` prints what `@Lenses`/`@Prisms` would generate for a
  shape-matching scratch declaration, for verifying the 5 hand-written Prism types stay in
  sync with the macro. See `CONTRIBUTING.md`.

- **`@Lenses` adds `Sendable` conformance** (new `extension` role): `CoreFP.lens` needs a
  `Sendable` host and a `public` struct never gets one implicitly, so `@Lenses` on a `public`
  struct (including the `Macros.md` / README headline `Config` example) didn't compile.
  `extension Host: Sendable {}` is emitted only when lenses are and the struct doesn't already
  declare `Sendable`; generic hosts get `where T: Sendable` for the parameters their stored
  properties use. `@ApplyOptics` does the same for the structs it generates lenses for.
- **`@Mock` adapts to the protocol**: a class-bound (`AnyObject`) protocol gets a `final class`
  mock, a `Sendable` protocol gets `@Sendable` closures (immutable ones in a class mock). Defaults
  are now closure literals calling `fail(...)`, which also fit non-escaping, `@autoclosure` and
  `inout` parameter types.

- **`map` on `Either` and `Validation`**: the functor map of the right / success side (same as
  `mapRight` / `mapSuccess`, which stay, as do `mapLeft`, `mapFailure` and `bimap`). `fmap` now
  delegates to it.
- **`pure` for `Validation` and `Loading`** (`.success` / `.loaded`).
- **`join` / `void` siblings**: `Loading.join`, `Loading.void()`, `These.void()`, and the free
  `join` / `void` functions for `NonEmpty`, `These` and `Loading` (next to the Either / Reader /
  Stateful / Writer ones).
- **Named functions behind operators that had inline logic**: `seqRight` / `seqLeft` for functions
  (`*>` / `<*` on `(R) -> A`), a variadic `compose` (`compose(fanout(\.a, \.b), Make.init)`, behind
  the variadic `>>>` / `<<<`). `>>>` / `<<<` now call `compose`, `<|` calls `call`, `|>` calls
  `apply`, `Iso >>> Iso` calls `Iso.compose`, AsyncSequence `>=>` calls `kleisli`, and Either /
  These `£>` call `map(const(value))`.
- **Conversions**: `Either.toValidation()` (when the left side is a `Semigroup`).

### Changed
- **Ownership in optic signatures** (source-compatible, ABI-changing): `Lens.set`,
  `AffineTraversal.set` and their init parameters are `@Sendable (consuming S, A) -> S`; every
  `over` returns `@Sendable (consuming S) -> S`; `Prism.set` and `Traversal.setAll` take
  `consuming S`; `Mutable.mutate` and `NonEmpty.append` are `consuming func`. Existing closures
  convert both ways, so call sites and hand-written optics compile unchanged. New
  `Iso.modifyMut(_:_:)`, the in-place mutation `lift` and the `as…` views share.
- **The transformer API is the stack structs.** Wrap a nested value (`.readerT`, `Stack(x)`), work
  with `map` / `flatMap` / the operators, leave with `.rawValue`. The other transformer entries in
  this section (and in Removed) describe semantics using the nested-type names (`mapT`,
  `flatMapT`, `apply<Outer><Inner>`, …) that were current while this release was being built; that
  behaviour is what the structs expose now. Migration for the common cases:

  | Before | After |
  |---|---|
  | `x.mapT(f)`, `f <£^> x`, `x <&^> f`, `mapTEitherArray(f, x)` | `x.eitherT.map(f).rawValue` (or `(f <£> x.eitherT).rawValue`) |
  | `Either<L, [A]>.fmapT(f)` | `EitherTArray<L, A>.fmap(f)` (works on the stack, not the nested value) |
  | `x.flatMapT(f)`, `flatMapTPublisherOptional(x, f)`, `x >>- f` on a nested value | `x.publisherT.flatMap(f)` / `x.publisherT >>- f`, with `f` returning the stack (`{ g($0).publisherT }`) |
  | `bindT(f)`, `kleisliT(f, g)`, `f >=> g` over nested-returning functions | `Stack.bind(f)`, `Stack.kleisli(f, g)`, `f >=> g` with `f` / `g` returning the stack |
  | `applyReaderEither(ff, fa)`, `ff <*> fa` on nested values | `ReaderTEither.apply(ff.readerT, fa.readerT)` / `ff.readerT <*> fa.readerT` |
  | `liftA2ReaderEither(f)(a, b)` | `ReaderTEither<Env, L, C>.liftA2(f)(a.readerT, b.readerT)` |
  | `seqRightStatefulEither(a, b)`, `a *> b` / `a <* b` on nested values | `a.statefulT.seqRight(b.statefulT)` / `a.statefulT *> b.statefulT` |
  | inner replace `x.mapT(const(v))` | `x.readerT £> v` |
  | reaching the outer type (`r.mapReader { … }`, Combine operators on the nested publisher) | `stack.mapReaderT { … }`, `stack.mapPublisherT { $0.receive(on: q).eraseToAnyPublisher() }` |
  | `AsyncSequenceTOptional` / `Result` / `Either` / `Array`, `ReaderTAsyncSequence` | `AsyncStreamTOptional` / `Result` / `Either` / `Array`, `ReaderTAsyncStream` |

  **Watch out when upgrading:** the operator overloads on nested shapes are gone, and a nested value
  is now just its outer type, so some old call sites still compile with a different meaning
  instead of failing. `*>` on a `Stateful<S, Either<L, A>>` now resolves to `Stateful`'s `*>`
  (it no longer skips the right side on `.left`), `<£>` / `>>-` on a `Reader<E, [A]>` act on the
  whole array, and so on. Search downstream code for
  operators (`<£>`, `<&>`, `£>`, `<£`, `<*>`, `*>`, `<*`, `>>-`, `-<<`, `>=>`, `<=<`) applied to
  nested values and wrap them in their stack, rather than relying on compile errors.
- **`M<Writer>` bind is WriterT's bind** (`WriterT w M`) for `ArrayTWriter`, `OptionalTWriter`,
  `ResultTWriter` and `EitherTWriter`: the continuation of `flatMapT`, `bindT`, `kleisliT`, `>>-`,
  `-<<`, `>=>` and `<=<` now returns the full stack (`(A) -> [Writer<W, B>]`, `(A) -> Writer<W, B>?`,
  `(A) -> Result<Writer<W, B>, E>`, `(A) -> Either<L, Writer<W, B>>`), so it can fail, prune or
  branch as well as log; logs combine left to right. The old inner-only continuation
  `(A) -> Writer<W, B>` is removed: write `outer.map { $0.flatMap(f) }` instead (`mapRight` for
  `Either`).
- **`Publisher` follows Haskell stream semantics** (pipes/conduit/fs2). Bind (`bind`, `kleisli`,
  `kleisliBack`, `>>-`, `-<<`, `>=>`, `<=<`) is now **ordered concat**: each inner publisher runs to
  completion, in upstream order, and no upstream value is dropped, even from sources that ignore
  demand such as `PassthroughSubject` (new `concatMap(_:)`: an unbounded `buffer` before
  `flatMap(maxPublishers: .max(1))`). It used to be Combine's merging `flatMap`. `apply`/`<*>`,
  `liftA2`, `seqRight`/`*>` and `seqLeft`/`<*` are now `ap` derived from that bind, cartesian like
  the list applicative (`[f, g] <*> [1, 2]` emits `f 1, f 2, g 1, g 2`); they used to be `zip`.
  `zip` stays as a named function with pairwise semantics. `apply`/`<*>` take `@Sendable` inner
  functions.
- **Publisher stacks use the concat bind and `<*> == ap`**: `PublisherTEither`, `PublisherTOptional`
  and `PublisherTResult` (`ExceptT`/`MaybeT` over the stream) bind with ordered concat, and their
  `liftA2`/`*>`/`<*` are derived from `flatMapT` + `mapT` instead of zipping. New `apply`/`<*>`
  (`applyPublisherEither`, `applyPublisherOptional`, `applyPublisherResult`) and `kleisliT`/`>=>`/`<=<`
  for the three. `ReaderTPublisher` binds through the base concat, and its `apply`/`liftA2`/`*>`/`<*`
  are derived from its `flatMapT` (`apply` now takes `@Sendable` inner functions).
- **`PublisherTWriter` gets the full-stack `WriterT` bind**: `flatMapT`/`bindT`/`>>-`/`-<<` take
  `(A) -> AnyPublisher<Writer<W, B>, E>` (concatenated in order, each log `w1 <> w2`) instead of the
  inner-only `(A) -> Writer<W, B>`, which is removed. New `kleisliT`/`>=>`/`<=<` and
  `applyPublisherWriter`/`<*>`; `liftA2`/`*>`/`<*` are derived from the bind.
- **Upgrade note (Publisher)**: code that used `<*>` (or `liftA2`/`*>`/`<*`) on publishers to pair
  values must call `zip` (`AnyPublisher.zip`, `Publishers.Zip` or Combine's `.zip`). `>>-` is now
  ordered concat: use Combine's `flatMap` for merge, or `map(_:).switchToLatest()` for latest. An
  inner-only `PublisherTWriter` continuation `{ a in Writer(b, w) }` becomes
  `{ a in Just(Writer(b, w)).eraseToAnyPublisher() }` (with `setFailureType(to:)` as needed).
- **`AsyncStream` applicative is `ap`, not zip** (Haskell stream semantics, like `pipes`/`conduit`):
  bind (`>>-`, `>=>`) is ordered concat, and `apply`/`<*>`, `liftA2`, `seqRight`/`*>` and
  `seqLeft`/`<*` are now derived from it. For each left element, in order, the whole right stream
  runs: `[f, g] <*> [1, 2]` yields `f(1), f(2), g(1), g(2)` (was `f(1), g(2)`), `[1, 2] *> [a, b]`
  yields `a, b, a, b` and `[1, 2] <* [a, b]` yields `1, 1, 2, 2`. The right stream is single-pass,
  so it is drained once into a buffer and replayed for each left element (new public
  `AsyncStream.replayable(_:)`); it must be finite. Same for `ReaderTAsyncSequence` `liftA2`/`*>`/`<*`
  (now returning `Reader<Env, AsyncStream<_>>`). **Upgrade:** to pair elements positionally, use
  `AsyncStream.zip(a, b)` (unchanged, still zip) and `map` over the pairs.
- **Stream transformers are lawful `MaybeT`/`ExceptT`/`WriterT`**: `AsyncSequenceTOptional`,
  `AsyncSequenceTResult` and `AsyncSequenceTEither` `liftA2`/`*>`/`<*` are derived from `flatMapT`
  + `mapT` (concat, a failure on the left never touches the right) instead of zipping; new
  `apply*`/`<*>` and `kleisliT*`/`>=>`/`<=<` for all three. `AsyncStreamTWriter.flatMapT`/`bindT`/`>>-`/`-<<`
  take the full-stack continuation `(A) -> AsyncStream<Writer<W, B>>` (concat, logs `w1 <> w2`) and
  return `AsyncStream<Writer<W, B>>`; the inner-only `(A) -> Writer<W, B>` version is removed (lift
  with a one-element stream). New `kleisliT`/`>=>`/`<=<` and bind-derived
  `applyAsyncStreamWriter`/`liftA2…`/`seqRight…`/`seqLeft…` (`<*>`/`*>`/`<*`).
- **Transformer applicatives follow bind** (`<*> == ap`, Haskell's `ExceptT`/`MaybeT` semantics) for
  ArrayT, NonEmptyT, EitherT, OptionalT, StatefulT and WriterT over `Either`/`Optional`/`Result`:
  `apply`, `liftA2`, `*>` and `<*` now short-circuit like `>>-`. A failed function no longer
  duplicates per argument (`[.left(e)] <*> [.right(1), .right(2)]` is `[.left(e)]`), the right-hand
  state effect / log is skipped once the left failed (`StatefulT`/`WriterT`), and `StatefulTOptional`
  `*>`/`<*` no longer disagree with its `apply`.
- **Transformer bind takes the full stack** (`a -> t m b`, Haskell's `>>=`) for `ReaderTWriter`
  (`ReaderT r (Writer w)`), `ReaderTStateful` (`ReaderT r (State s)`), `StatefulTWriter`
  (`StateT s (Writer w)`) and `ReaderTNonEmpty` (`ReaderT r NonEmpty`). `flatMapT`, `bindT`,
  `kleisliT`, `>>-`, `-<<`, `>=>` and `<=<` now take `(A) -> Reader<E, Writer<W, B>>`,
  `(A) -> Reader<E, Stateful<S, B>>`, `(A) -> Stateful<S, Writer<W, B>>` and
  `(A) -> Reader<E, NonEmpty<B>>`, so the continuation can read the environment, touch the state
  and emit its own log (logs append left to right, state threads left to right, the environment is
  shared). The old inner-only bind (really `fmap` of the inner bind) is removed, not renamed:
  write `r.mapReader { $0.flatMap(f) }` / `s.mapStateful { $0.flatMap(f) }` instead.
  `ReaderTNonEmpty` returns `Reader<E, NonEmpty<B>>` (no more `NonEmpty<B>?`), so it chains.
  `ReaderTStateful` bind requires `Environment: Sendable`; `StatefulTWriter` gains `kleisliT`,
  `>=>` and `<=<`. Their applicatives already equal `ap` of the new bind (now tested).
- **`Gen` is generic over the RNG**: `Gen<R: RandomNumberGenerator & Sendable, Value> = Stateful<R, Value>`.
  Run it with an explicitly injected generator, `gen.run(&rng)` (`SplitMix64(seed:)`,
  `SystemRandomNumberGenerator`, or `AnyRandomNumberGenerator`).
- **`NonEmpty` and `IdentifiedArray` require `Sendable` elements** (`NonEmpty<A: Sendable>`,
  `IdentifiedArray<ID: Hashable & Sendable, Element: Sendable>`). Their unconditional `Semigroup`
  conformance (which refines `Sendable`) let non-Sendable contents cross isolation unchecked.
- **`Loading` no longer requires `Failure: Error`** (any `Sendable` failure, e.g. a `String` or a
  title/subtitle struct for the UI); only the `Result` bridges are `where Failure: Error`. New
  `mapError(_:)` and `bimap(_:_:)`.
- **`Loading` `zip`/`apply`/`liftA2`/`*>`/`<*` follow bind** (`<*> == ap`, left-biased like
  PureScript's `RemoteData`). The previous "failed beats idle beats loading" rule is now
  `pessimisticCombine(_:_:)` (2-, 3- and 4-ary), a UI combinator that is not the applicative.
- **`Loading.catch`** receives `(Failure, Success?)` so stale data survives, and may change the
  failure type (Haskell's `catchE`).
- **`Validation` `<|>` accumulates** both failures (`e1 <> e2`) instead of dropping the left one.
- **`Zipper.left` / `Zipper.right` are lazy views** instead of copied arrays:
  `ReversedCollection<ArraySlice<A>>` and `ArraySlice<A>`, still closest-to-focus first. Source
  break for code that expects `[A]`; wrap in `Array(...)` where an array is needed.
- **One `mapT` shape for every transformer stack**: an instance method `.mapT(_:)` plus a static
  curried `fmapT(_:)`, the same shape as base `map` / `fmap`. The free functions are gone (migrate
  `mapTEitherArray(f, x)` → `x.mapT(f)`, `fmapTEitherArray(f)` → `Either<L, [A]>.fmapT(f)`):
  `mapTEither{Array,Optional,NonEmpty,Result}`, `fmapTEither{Array,Optional,NonEmpty,Result}`,
  both `fmapTEitherValidation` overloads, `fmapTStatefulValidation` (both overloads),
  `mapTValidation{Array,Optional,NonEmpty,Result,Either,Reader,Stateful,Writer}` (these returned
  `(V) -> V`; now `v.mapT(f)` / `Validation<E, [A]>.fmapT(f)`),
  `mapTPublisher{Array,Optional,Result,Either}` / `fmapTPublisher…` (now methods on `Publisher`,
  returning `AnyPublisher`) and `mapTAsyncStream{Array,Optional,Result,Either}` /
  `fmapTAsyncStream…` (now methods on `AsyncStream`). ReaderT's curried statics were named `fmap`,
  overloading `Reader.fmap`; they are now `fmapT` (`ReaderTArray`, `ReaderTOptional`,
  `ReaderTResult`, `ReaderTEither`, `ReaderTReader`, `ReaderTPublisher`, `ReaderTAsyncSequence`).

- **Conversion naming**: outgoing conversions are `to…()` methods, incoming ones are `init(_:)`.
  Migration: `either.result()` → `either.toResult()`; `validationFromEither(e)` → `Validation(e)`;
  `validationFromResult(r)` → `Validation(r)`; `These.fromEither(e)` → `These(e)`;
  `Loading.from(result)` → `Loading(result)`; `Zipper.fromNonEmpty(ne)` → `Zipper(ne)`.
- **`SumType2.bifoldMap` drops its labels**: `bifoldMap(leftBy:rightBy:)` → `bifoldMap(_:_:)`,
  matching `Validation.bifoldMap` and the free `bifoldMap`.
- **Sendable constraints aligned**: `Result.mapRight` / `bimap` take plain non-escaping closures
  like `mapLeft` (and stdlib `map` / `mapError`); Publisher `<£>` drops the extra `Sendable`
  requirements that `<&>` never had (`<&>` now delegates to `<£>`); function `kleisli` /
  `kleisliReverse` / `>=>` / `<=<` no longer require `A: Sendable`.
- Either and These `£>` / `<£` now require the replacement value to be `Sendable` (they go through
  `map`).
- **`Stateful.zip` and `Writer.zip` are variadic** (two or more arguments), like `Reader.zip`.
  Migration: `zip3(a, b, c)` / `zip4(a, b, c, d)` → `zip(a, b, c)` / `zip(a, b, c, d)` (also for
  `Gen`, which is a `Stateful`).

### Removed
- **The nested-type transformer surface is internal**: `mapT` / `fmapT` / `flatMapT` / `bindT` /
  `kleisliT` on nested values and the free `apply<Outer><Inner>`, `liftA2<Outer><Inner>`,
  `seqRight<Outer><Inner>`, `seqLeft<Outer><Inner>`, `flatMapT<Outer><Inner>` functions are no
  longer public (the stacks delegate to them). Every operator overload on a nested shape
  (`<£>`, `<*>`, `>>-`, … on `Reader<E, [A]>`, `Stateful<S, Either<L, A>>`, `[A?]`, …) is deleted.
  `AsyncSequenceT*` stacks are now `AsyncStreamT*` and `ReaderTAsyncSequence` is
  `ReaderTAsyncStream`. See the migration table in Changed.
- **Monad surface of transformer stacks that have no lawful monad** (Haskell's `transformers`
  defines none for these shapes). `flatMapT`, `bindT`, `kleisliT`, the free `flatMapT…`/`bindT…`
  functions and the `>>-`, `-<<`, `>=>`, `<=<` overloads are gone; `mapT`,
  `apply`/`<*>`, `liftA2`, `*>` and `<*` stay.
  - List inside a non-commutative outer layer (`ListT` done wrong, associativity fails):
    `EitherTArray`, `EitherTNonEmpty`, `StatefulTArray`, `StatefulTNonEmpty`, `WriterTArray`,
    `WriterTNonEmpty`, `PublisherTArray`, `AsyncSequenceTArray`.
  - `Writer` outside another monad (no distributive law; the inner log was dropped, so left
    identity failed): `WriterTReader`, `WriterTStateful`, `WriterTPublisher`, `WriterTAsyncStream`.
    Use `M<Writer<W, A>>` (Haskell's `WriterT`).
  - A monad outside `Stateful` (the continuation can't reach the outer layer; `flatMapT` was
    `fmap(Stateful.flatMap)`): `ArrayTStateful`, `OptionalTStateful`, `ResultTStateful`,
    `EitherTStateful`, `PublisherTStateful`, `AsyncStreamTStateful`. Use
    `Stateful<S, Optional|Either|Result|Writer>`.
  - `Stateful` outside `Reader`/streams (comment-only `+Monad.swift` stubs deleted):
    `StatefulTReader`, `StatefulTPublisher`, `StatefulTAsyncStream`.
  - **Watch out when upgrading:** some former transformer `>>-` call sites still compile, because
    the base type's bind now matches instead (e.g. `opt >>- { Stateful.pure(...) }` on
    `Stateful<S, A>?` now resolves to `Optional`'s `>>-`, with the `Stateful` promoted to an
    Optional). Search for `>>-` / `flatMapT` on these shapes rather than relying on compile errors.
- **`<£^>` and `<&^>`** (transformer functor map), every overload and both `infix operator`
  declarations. Wrap the value in its stack and use `<£>`: `f <£^> x` / `x <&^> f` → `f <£> x.readerT` (or `.map(f)`), see the migration table in Changed.
- **Transformer overloads of `£>` / `<£`** (`ReaderTArray`, `ReaderTOptional`, `ReaderTResult`,
  `ReaderTEither`, `ReaderTReader`, `ReaderTPublisher`, `ReaderTAsyncSequence`, `OptionalTArray`).
  They hijacked the base operator (`Reader<Int, [Int]> £> "x"` replaced the inner elements while
  `Stateful<Int, [Int]> £> "x"` replaced the whole output). `£>` / `<£` on a stack now always
  resolve to the outer type's base replace (whole output); inner replace is `£>` on the stack
  struct (`reader.readerT £> x`). **Watch out when upgrading:** old call sites still compile with the new
  meaning, so search for `£>` / `<£` on `Reader<_, [A]>`, `Reader<_, A?>`, `Reader<_, Either>`,
  `Reader<_, Result>`, `Reader<_, Reader>`, `Reader<_, Publisher>`, `Reader<_, AsyncStream>` and
  `[A]?`. The `replaceOutputT(_:)` methods on `ReaderTOptional`, `ReaderTResult` and
  `ReaderTPublisher`, which only backed those operators, are removed too.
- **`Gen` runners `generate()`, `generate(seed:)` and `samples(seed:count:)`**: `generate()` read
  `SystemRandomNumberGenerator` behind a pure-looking signature. Inject the RNG and call `run(&rng)`.
- **Infix `^` (floating-point power)**: Swift's stdlib declares `^` in `AdditionPrecedence`, so it
  bound like `+` (`2.0 * 3.0 ^ 2 == 36`). Use `power(_:_:)`.
- **`ExpandOptic` and `FPMacrosExpander`**: the expander was a hand-copied fork of the macro
  plugin that had already drifted (no `Prismatic` extension, an `init` that redeclared the
  memberwise one, nested types printed as `extension Inner`, `@ApplyOptics` ignored). Xcode's
  "Expand Macro" shows the real output; `CONTRIBUTING.md` describes the test-side `expand(_:)`
  helper for diffing hand-written optics against it.

- **`++`** (operator, `AppendToList` precedence group, Array overload). Migration: `a ++ b` →
  `a <> b`.
- **Infix `£`** (function application). Migration: `f £ x` → `f <| x` (same precedence group,
  `LowPrecedenceFunctionCallRight`); `|>` stays as its flip. Operators that only contain the
  character (`<£>`, `£>`, `<£`) are unchanged.
- **`Stateful.zip3` / `zip4` and `Writer.zip3` / `zip4`**: use the variadic `zip`.
- **Old conversion names** `Either.result()`, `validationFromEither`, `validationFromResult`,
  `These.fromEither`, `Loading.from(_:)`, `Zipper.fromNonEmpty` (see Changed for the new
  spellings).

### Fixed
- **Stream stack applicatives are `ap`, not zip**: `PublisherTArray`, `AsyncStreamTArray`,
  `PublisherTStateful`, `StatefulTAsyncStream`, `StatefulTPublisher`, `WriterTAsyncStream` and
  `WriterTPublisher` `apply` / `liftA2` / `*>` / `<*` zipped the two streams positionally; they now
  run each left element over the whole right stream (replayed from a buffer, so it must be finite),
  like every other stream applicative. Pair positionally with `zip` on the raw streams.
- **`pure` on `ReaderTAsyncStream` and `StatefulTAsyncStream` builds a fresh stream per run**: it
  used to create one single-element `AsyncStream` up front, so running the stack a second time got
  an already-consumed stream.
- **Affine optics `set` is a no-op when the focus is absent**: `Lens ∘ Prism`,
  `AffineTraversal ∘ Prism` and `affineTraversal(_: WritableKeyPath<S, A?>)` used to write the
  value anyway, disagreeing with their own `over`/`lift` and the affine laws. `Prism.set` no
  longer builds `review(a)` on a miss.
- **`IdentifiedArray` keeps ids unique when optics change them**: `traversed`,
  `traversed(where:)`, `ix(id:)` and `ix(_:)` mutations that made two ids collide corrupted the
  index (a later lookup trapped). Collisions now resolve last-wins, like `append`; a traversal
  that changes no id skips the table rebuild.
- **`power(_:_:)`** returned `1` for every negative exponent and multiplied O(exp) times. It now
  squares, returns the reciprocal for floating point and truncates like integer division for
  `SignedInteger`.
- **Floating-point `Min`/`Max` monoid identities** are `±infinity` (were
  `±greatestFiniteMagnitude`, not an identity at the infinities).
- **`AsyncThrowingStream` ↔ `Result`/`Either` bridges cancel their inner task** when the consumer
  stops, instead of draining the upstream forever.
- **`<*` for `Publisher` / `AsyncStream` runs the left side first** (was `rhs *> lhs`); new
  `AsyncStream.seqLeft`. `altPublisher` / `<|>` builds its fallback only when the left fails.
- **Kleisli composition chains**: `kleisli`/`kleisliBack`/`kleisliT`/`bind`/`bindT` and every
  `>=>`/`<=<` now return `@Sendable` functions, so `f >=> g >=> h` compiles in Swift 6.
- **`castOptionally`** is `<From, T>(T.Type) -> (From) -> T?`; it was `(T) -> T?` and could never
  fail.
- **`Mutable.mutate`** is no longer `@discardableResult`: it returns a copy, so ignoring the
  result was a silent no-op.
- **`liftA2ReaderWriter`** ran each reader twice.
- **Macros, stored properties** (`@Lenses`, `@Iso`, `@DeriveMonoid`): `willSet`/`didSet`-only
  properties count as stored (they were treated as computed and dropped); `var a, b: Int` keeps
  `a`; `T!` is spelled `T?` in generated types; initialised `let` constants are no longer passed
  to the memberwise init by `@Iso`/`@DeriveMonoid` ("extra argument"); a stored property without
  a written type is an error in `@Iso`/`@DeriveMonoid` instead of being silently skipped (which
  broke the round trip / the identity law).
- **`@Lenses` restricted setters**: `private(set)` was read as `private`, so the property lost its
  lens, while `public private(set)` produced a public *writable* lens. The lens now exists, capped
  to the setter's access (`private(set)` → `fileprivate`), and the property is left out of a
  `with(...)` more visible than its setter.
- **Optics nested in a generic type**: `@Lenses`/`@Prisms` (and `@ApplyOptics(recursively:)` on a
  generic root) emitted `static let lens`/`prism`, which Swift rejects in any generic context.
  Both are now always computed `static var`.
- **`private` hosts** of `@Iso`, `@DeriveMonoid`, `@Witness` and `@Mock` produced broken code; they
  are now diagnosed like `@Lenses`/`@Prisms` ("use `fileprivate`").
- **`@Witness`**: inherited `A & B` compositions are split and marker/stdlib parents (`Sendable`,
  `AnyObject`, `Equatable`, `Hashable`, `Codable`, …) are no longer composed as `…Witness` fields;
  generic parents and stdlib protocols with associated types are diagnosed; a class-bound child
  of a parent with `{ get set }` requirements works. Typed `throws(E)` is preserved (was erased to
  `throws`); `{ get async throws }` properties forward with `try await`; a top-level `some P`
  parameter is erased to `any P`; generic erasure only happens when the parameter is the whole
  type of exactly one parameter (the unsound `[T]` / `(T, T)` cases are diagnosed, as the docs
  promised); `Self`, variadic and `rethrows` requirements are diagnosed; same-label overloads fall
  back to type-based names (`findWithIdInt`) instead of colliding; class-bound protocols no longer
  trigger a "`var target` was never mutated" warning.
- **`@Mock`**: non-escaping closure, `inout`, variadic (received as an array), unnamed `_:` and
  `@autoclosure` parameters; typed `throws(E)`; `rethrows` requirements (a `throws` closure);
  `{ get async throws }` properties; same-label overloads (type-based names, or a diagnostic);
  non-erasable generics are diagnosed.
- `Either`/`Validation`/`Loading`'s doc comments, and a whole README `@Prisms` section, still
  described the removed `@dynamicMemberLookup` per-case-accessor design (and a `.properties`
  `PrismsOptions` case that was never actually implemented) — both now describe the real,
  current per-case-property behavior.

## [2.0.0] - 2026-07-08

A comprehensive gap-and-consistency audit of the whole library: every type family now has
symmetric operator coverage, the transformer matrix is complete, the `Validation` Monad
instances that violated the Applicative/Monad consistency law are gone, and the DocC catalog
gained 10 new articles, a Haskell-mapping section on every article, and its first interactive
tutorial. See the migration notes below for the breaking changes.

### Breaking Changes
- Removed the four `Validation`-as-inner Monad instances — `EitherTValidation`,
  `ReaderTValidation`, `StatefulTValidation`, `WriterTValidation` no longer expose
  `flatMapT`/`bindT` or the `>>-`/`-<<`/`>=>`/`<=<` operators. Each combo's `flatMapT`
  short-circuited on the first `Validation` failure while its `liftA2T` accumulated errors,
  violating the Monad/Applicative consistency law. `Validation` is now Applicative-only in
  both directions (as it already was when Validation is the outer type). Convert via
  `.toEither()` first if you need short-circuit sequencing.
- Renamed 10 `fmapTValidationX` free functions to `mapTValidationX` (`Array`, `Either`,
  `NonEmpty`, `Optional`, `Reader`, `Result`, `Stateful`, `Writer`), matching the `mapT`
  naming convention used by every other transformer combo.
- Removed the undocumented `<<=` Reader comonad-extend operator (an alias for `extend` that
  overloaded the standard library's compound-assignment operator). Use `->>`/`<<-`, which
  already cover comonad extend in both directions.
- Removed 6 stray `<&>` overloads on `ReaderT*+MonadOperators` (Array/Either/Optional/
  Publisher/Reader/Result) that duplicated `<&^>` from the sibling `+FunctorOperators` files.

### Added
- **New types**: `These<A, B>` (Haskell's inclusive-or sum type — `.this`/`.that`/`.both`,
  with a real Applicative *and* Monad instance requiring `A: Semigroup`) and `Zipper<A>`
  (the classic focused list zipper, with a lawful Comonad instance requiring no constraint).
- **`Result`**: `traverse`/`sequence` into `Array`/`Optional`/`Either`/`Validation`, and
  `fold(onSuccess:onFailure:)` — closing the biggest single-type gap the audit found.
- **`NonEmpty`**: a full Comonad instance (`extract`/`extend`/`duplicate`), and a complete
  Applicative + Monad-operator surface across all 8 transformer combos (`EitherTNonEmpty`,
  `NonEmptyTEither`, `NonEmptyTOptional`, `OptionalTNonEmpty`, `NonEmptyTResult`,
  `ReaderTNonEmpty`, `StatefulTNonEmpty`, `WriterTNonEmpty`) plus `ValidationTNonEmpty`
  — previously only Functor + Monad (or Functor only) existed, with no Applicative anywhere
  and, for `OptionalTNonEmpty`, no operators at all.
- **Monoid wrappers**: `Min`/`Max`/`First`/`Last` (Semigroup-only — no identity exists for
  an arbitrary type), `Dual` (Semigroup always, Monoid when the wrapped type is), and
  `Ordering` (wraps `ComparisonResult` for composable lexicographic comparators via
  `mconcat`, plus a `comparing(_:)` key-extractor helper).
- **`Writer`** gains Semigroup/Monoid conformance (combines `value` and `log` pointwise).
- **`Loading`** gains a full Applicative (`apply`/`liftA2`/`seqRight`/`seqLeft`) plus
  `zip3`/`zip4`, built from the existing `zip` and preserving its
  `.failed > .idle > .loading > .loaded` precedence.
- **`zip3`/`zip4`** for `Array`. (`Optional`/`Result`/`Either` already had fully-variadic
  `zip` via parameter packs, which subsumes arbitrary arities — no change needed there.)
- **`pure`** named function on `Optional`/`Result`/`Array`/`Either`, matching the existing
  `Reader`/`NonEmpty` precedent, for point-free parity.
- Named `kleisliT` free functions everywhere `>=>`/`<=<` previously inlined
  `{ a in fn1(a).flatMapT(fn2) }`, so every Kleisli operator now delegates to a named
  function per the library's operator-delegation rule.
- The 4 missing `<=<` overloads for `ArrayTOptional`/`ArrayTResult`/`OptionalTArray`/
  `OptionalTResult`.
- Test coverage for every transformer stack that had none in either the core or operator
  target: the Reader-outer combos, the Validation-outer combos, the Combine/Publisher
  stacks, and the 4 CoreFP combos above.
- **10 new DocC articles**: Optics, Semigroup & Monoid, Monad Transformers, Operator
  Vocabulary & Precedence, Point-Free Style, Newtype, Gen, Macros, SumType2, Endo/EndoMut.
- A "For Haskell developers" section — with a type/operator mapping table and curated
  external references — added to all 14 pre-existing DocC articles.
- The library's first DocC Tutorial: "Modeling Failures: Optional → Result → Either →
  Validation," a 4-section interactive walkthrough.
- README: a Quick Start section, an operator precedence table, a "Coming from Haskell"
  migration table, documentation for all 6 macros (previously 2 of 6), and new Newtype/Gen
  sections.

### Fixed
- The `SumType2` protocol's doc comment (and the README) had an inverted left/right case
  table for `Result`/`Optional` — `Result.success`/`Optional.some` are the *left*/`A` case,
  not the right/`B` case as previously documented — and both wrongly listed `Validation` as
  conforming to `SumType2`, which it doesn't.
- A pre-existing unterminated code fence in the README that broke its GitHub rendering from
  partway through the file onward.
- `StatefulTNonEmpty`'s `>=>`/`<=<`/`kleisliT` had an asymmetric signature (a non-optional
  first arrow where its `EitherTNonEmpty`/`ReaderTNonEmpty`/`WriterTNonEmpty` siblings all
  use a symmetric optional-returning shape), which would have silently broken on any
  3-arrow Kleisli chain. Fixed to match its siblings.
- Inline `///` documentation raised on the primary type-definition files for `Either`,
  `Validation`, `Reader`, `Writer`, `Stateful`, `Loading`, and `NonEmpty`.

### Removed
- `IMPLEMENTATION_SUMMARY.md` and `PRECEDENCE_CORRECTIONS.md` — internal, stale working
  documents whose accurate content (operator vocabulary, precedence tables, the transformer
  coverage matrix) has been rescued into the new `OperatorVocabulary` and `MonadTransformers`
  DocC articles, re-verified against the current source rather than copied as-is.

## [1.13.0] - 2026-07-03

### Added
- `IdentifiedArray` — ordered, O(1) by-id collection with optics (`ix(id:)`, `traversed`, dedup prism) (#71).
- `@Lenses`-generated initialisers now default optional parameters to `nil`.

### Changed
- Performance: `IdentifiedArray` construction is `@inlinable` with `reserveCapacity` + unsafe-buffer reindex, fixing O(n) build allocations.
- Whole codebase reformatted under SwiftFormat and brought to SwiftLint strict — 0 violations.

## [1.12.0] - 2026-06-17

### Added
- `Monoid` `mconcat` / `sconcat` are now customization points.
- Windows build + test CI job; RC stage now also tests Android and Windows.

### Changed
- Performance: `Monoid` `Array`/`String` folds are pre-sized single passes.

## [1.11.0] - 2026-06-17

### Added
- Android build + emulator test CI job.

### Changed
- `@Prisms` no longer emits the per-case `.properties` output; manual `Prism` types aligned with macro output.

### Fixed
- Guarded `Float80` conformance against Windows and Android.

## [1.10.0] - 2026-06-15

- See the [GitHub release notes](https://github.com/luizmb/FP/releases) for details on 1.10.0 and earlier.

[Unreleased]: https://github.com/luizmb/FP/compare/v1.13.0...main
[1.13.0]: https://github.com/luizmb/FP/compare/v1.12.0...v1.13.0
[1.12.0]: https://github.com/luizmb/FP/compare/v1.11.0...v1.12.0
[1.11.0]: https://github.com/luizmb/FP/compare/v1.10.0...v1.11.0
[1.10.0]: https://github.com/luizmb/FP/releases/tag/v1.10.0
