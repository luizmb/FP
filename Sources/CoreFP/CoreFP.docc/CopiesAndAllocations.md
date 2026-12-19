# Copies and Allocations

Where everyday Swift quietly copies a large value to change a small part of it, the optics in this
library update in place. This article shows where the copies come from, what each optic costs, and
how to write updates that stay in place.

## Overview

The copies come from copy-on-write. `Array`, `Dictionary`, `Set` and `String` keep their contents in a shared buffer and copy all of it the moment they're written while another value still points at it. Three everyday patterns hit this, and the optics avoid it in each:

| Everyday Swift | What it costs | With optics |
|---|---|---|
| A `let` property: rebuild the struct with its init | the field's array is copied while the old struct still holds it | a `@Lenses` lens writes the `let` in place |
| An enum payload: `if case var .x(v)`, change `v`, assign `.x(v)` back | the payload is copied (in optimised builds too, unless the enum is the whole state) | a prism (`@Prisms`) changes it in place |
| Find by id: `firstIndex(where:)` on an array | O(n) per lookup | `IdentifiedArray.ix(id:)` is O(1) |

Every claim on this page is checked by comparing the array's buffer address before and after the update, in debug and in optimised (`-O`) builds. Written by hand, both patterns copy in debug. With `-O`, whether the copy survives depends on the surrounding code: a `let` field or an enum one level down in the state (`state.screen`, `state.session`) is still copied, while a simple local variable, or an enum that is the whole state, can be optimised into an in-place write. The optic versions are in place in every case, in both builds.

In a reducer shaped like SwiftRex's, `(Action) -> EndoMut<State>`, appending one element to an array of 10 000 measured, with `-O`:

| State shape | By hand | With optics |
|---|---|---|
| `let` array field, rebuilt with the init | copies, 1.57 µs | in place, 0.19 µs |
| enum in a struct field (`if case var` on `state.screen`) | copies, 1.55 µs | in place, 0.69 µs |
| struct → enum → `let [Team]` → `[Member]` (100 × 1 000) | copies both arrays, 12.7 µs | in place, 0.54 µs |
| `var` array field (`state.items.append`) | in place, 0.07 µs | in place, 0.24 µs |
| enum that is the whole state | in place, 0.07 µs | in place, 0.23 µs |

The copy grows with the array, the optic's cost doesn't. Where the hand-written code is already in place (a `var` field, or a simple enum the optimiser can see through), the optic adds a fixed fraction of a microsecond for building and calling its closures.

**A `let` property, updated in place.** Swift gives a `let` property only a read-only `KeyPath`, never a `WritableKeyPath`, so neither `x[keyPath:]` nor `lens(\.prop)` can write it, and the usual way out is calling the init again with the new value. A `@Lenses` lens recovers write access to the `let`, and gives up the old value before writing, so the array is changed in its own buffer:

```swift
@Lenses
struct Invoice: Sendable {
    let id: Int
    let lines: [Int]
}

var invoice = Invoice(id: 1, lines: Array(0 ..< 10_000))

// By hand: `invoice` still holds `lines`, so appending copies all 10 000 elements
// (always in a debug build or an `inout` reducer; for a local like this one, -O may avoid it)
var lines = invoice.lines
lines.append(42)
invoice = Invoice(id: invoice.id, lines: lines)

// Through the lens: no copy, the append goes into the existing buffer
Invoice.lens.lines.lift(EndoMut { $0.append(42) })(&invoice)
```

**An enum payload, updated in place.** Swift has no way to mutate an associated value where it sits: `if case var` binds a copy, and while the enum still holds the original, changing that copy copies the whole payload. The hand-written fix is to overwrite the enum with a placeholder case before mutating, which few people remember to do. A prism does it for you: it takes the payload out, drops the old value, mutates the payload and puts it back:

```swift
@Prisms
enum Feed: Sendable {
    case idle
    case loaded([Int])
}

var feed = Feed.loaded(Array(0 ..< 10_000))

// By hand: `feed` still holds the array, so appending copies all 10 000 elements
if case var .loaded(items) = feed {
    items.append(42)
    feed = .loaded(items)
}

// By hand, done right: clear `feed` first so `items` is the only owner
if case var .loaded(items) = feed {
    feed = .idle
    items.append(42)
    feed = .loaded(items)
}

// Through the prism: the second version, written once for you (and a no-op on `.idle`)
Feed.prism.loaded.lift(EndoMut { $0.append(42) })(&feed)
```

The same holds through a composed chain (`lens >>> prism >>> lens` and so on): each link is in place, so the whole update is.

| You write | Cost |
|---|---|
| `optic.lift(EndoMut { … })(&x)` or `optic.modifyMut(&x) { … }` | in place, no copy, for every optic kind |
| `x = optic.set(consume x, v)` | the whole isn't copied: the old value is handed over and `v` replaces the focus |
| `x = optic.over(f)(consume x)` | the whole isn't copied, but `f` returns a new focus: a pure function can't change an array in place, so use `lift` for that |
| `let y = optic.set(x, v)`, then keep using `x` | one copy, because both values must exist |
| `lens(\.letProp, set: …)` (hand-written setter) | the focus is copied on its first write; `@Lenses` avoids this |

**Points worth knowing**

- **Isos write in place too**, the same way prisms do.
- **Fold instead of `getAll` when you want one answer.** `count`, `reduce`, `foldMap` and `forEach` visit the foci without building an array. `getAll` builds exactly one array for the whole chain, never one per level.
- **Arrays are walked through their storage.** `each`, `eachIndexed`, `ix(_:)` and `ix(id:)` on `Array`, `ContiguousArray` and `ArraySlice` read and write the buffer directly: no allocation per element. Other collections (and code that is generic over `MutableCollection`) go through the collection's subscript, which allocates once per element visited.
- **`ix(id:)` on an array is a linear search.** For lookups by id in a hot path, use `IdentifiedArray`, whose `ix(id:)` is O(1).
- **Dictionaries are updated in place, without re-hashing.** `ix(key:)` and `eachValue` write straight into the stored value. `eachValueIndexed` copies the keys into one array first, so it costs one allocation.
- **Build an optic once, use it many times.** Creating or composing an optic allocates a few small closures. Keep a composed chain in a `let` (or a static property) instead of composing it inside a loop. `@Lenses` / `@Prisms` namespaces build only the optic you read.

## Lifting `EndoMut` through optics

Every optic (`Lens`, `Prism`, `AffineTraversal`, `Iso`, `Traversal`) has a `lift` method that turns an
``EndoMut`` on the part (an in-place change) into an `EndoMut` on the whole. This is the way to write
reducers over a large state without copy-on-write copies.

```swift
struct Item: Identifiable, Sendable { let id: Int; var name: String; var views = 0 }
struct AppState: Sendable { var feed: [Item] }

// A reducer over a sub-state
let itemReducer = EndoMut<Item> { item in item.views += 1 }
let selectedId = 2
var appState = AppState(feed: [Item(id: 2, name: "b")])

// Lift it to the full AppState using a composed optic chain
let appReducer: EndoMut<AppState> =
    lens(\AppState.feed)
        .compose([Item].ix(id: selectedId))
        .lift(itemReducer)

appReducer(&appState)
// ✓ AppState is not copied
// ✓ [Item] buffer is not copied (direct inout subscript)
// ✓ Only the one Item is mutated in place
```

### Copy cost at each link

The cost of a composed chain is the sum of its links:

| Optic | `lift` copy cost |
|---|---|
| `lens(\.varProp)` (a `WritableKeyPath`) | zero-copy (Swift modify coroutine) |
| `@Lenses` on a `let` property | zero-copy (through a private fields `Iso`) |
| `lens(\.letProp, set: …)` (a hand-written setter) | the first write to a CoW focus copies it (`get` runs while `S` still holds it) |
| `ix` on `MutableCollection` | zero-copy (storage buffer, or inout subscript) |
| `ix` on `Dictionary` | zero-copy (through `dict.values[index]`) |
| `Prism` (enum case) | zero-copy (the old `S` is consumed before the payload is mutated) |
| `Iso` | zero-copy (same reason as `Prism`) |
| Composition chain | propagates per link; the outer `S` is always `inout` |

The outer `S` is **always** kept as `inout` throughout the chain. A `Prism` can't reach into an enum payload in place (Swift has no modify coroutine for enum cases), so it takes the payload out and writes it back with `review`. Because `review` needs nothing from the old value, the old value is dropped first (`consume`), and the payload is never shared while it's being mutated. It's the same as writing `self = .none` before re-assigning the case by hand.

The pure forms (`set`, `over`, `setAll`, and `mutate` on `Mutable`) take the whole as `consuming`. If you still use the original afterwards, Swift copies it, because the result is a new value. If you hand it over (`model = optic.set(consume model, x)`, or a temporary), the write happens in place.

## See Also

- <doc:Optics>
- <doc:EndoMut>
