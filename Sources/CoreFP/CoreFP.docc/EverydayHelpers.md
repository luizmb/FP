# Everyday Helpers

Small additions to the standard library: safe subscripts, copy-with-changes, clamping, Cartesian
products and curried casts.

## Overview

None of these need any functional programming background. They remove a guard, a closure or a crash
from code you'd write anyway, and they're curried where that lets them go straight into `map` or
`filter`.

```swift
import CoreFP

struct User: Identifiable, Sendable { let id: Int; var name: String }
```

## `[safe:]`: a bounds-checked subscript

Collections gain a `[safe:]` subscript that returns `Element?` instead of crashing on an
out-of-bounds index. On a `MutableCollection` the setter is a no-op when the index is out of bounds
or the new value is `nil`:

```swift
let xs = [10, 20, 30]
xs[safe: 1]          // Optional(20)
xs[safe: 9]          // nil

var ys = [10, 20, 30]
ys[safe: 1] = 99     // [10, 99, 30]
ys[safe: 9] = 99     // no-op: out of bounds
ys[safe: 1] = nil    // no-op: nil is ignored
```

## `[id:]`: lookup by identity

Collections of `Identifiable` elements gain an `[id:]` subscript that returns the first element with
that `id`, or `nil`. On a `RangeReplaceableCollection` (`Array`, `ArraySlice`, `ContiguousArray`) the
setter adds and removes like a `Dictionary` does:

```swift
let users = [User(id: 1, name: "Alice"), User(id: 2, name: "Bob")]
users[id: 2]   // Optional(User(id: 2, name: "Bob"))
users[id: 9]   // nil

var roster = users
roster[id: 2] = User(id: 2, name: "Robert")  // replace in place
roster[id: 3] = User(id: 3, name: "Carol")   // append to end (id not found)
roster[id: 1] = nil                          // remove
roster[id: 9] = nil                          // no-op (not present)
roster[id: 2] = User(id: 99, name: "X")      // no-op (the ids don't match)
```

| `newValue` | existing match | result |
|---|:-:|---|
| `nil` | yes | remove |
| `nil` | no | no-op |
| `v` where `v.id == id` | yes | replace in place |
| `v` where `v.id == id` | no | append to end |
| `v` where `v.id != id` | | no-op |

The last row guards against accidental swaps: assigning an element whose `id` doesn't match the key
is almost always a bug. The setter needs `RangeReplaceableCollection` because adding and removing
change the count, which `MutableCollection` alone can't do.

Lookup is linear (`first(where:)`). For lookups by id in a hot path, use `IdentifiedArray` (in
`DataStructure`), which keeps the order and finds an element by id in O(1). The composable versions
of both subscripts are the optics `ix(_:)` and `ix(id:)` (see <doc:Optics>).

## `Mutable`: copy with changes

Conform a value type to `Mutable` and `mutate` returns a changed copy, builder style:

```swift
struct Endpoint: Mutable { var host: String; var port: Int }

let base = Endpoint(host: "localhost", port: 8080)
let dev = base.mutate { $0.port = 3000 }     // Endpoint(host: "localhost", port: 3000)
let prod = base.mutate { $0.host = "prod.example.com" }
```

## `clamped(to:)` and `within(_:)`

`clamped(to:)` keeps a value inside a closed range, returning the nearest end when it falls outside.
`within(_:)` is `range.contains(value)` with the value first:

```swift
5.clamped(to: 0...10)       // 5
(-3).clamped(to: 0...10)    // 0
42.clamped(to: 0...10)      // 10

42.within(40...50)          // true
42.within(30...41)          // false
```

The operators module adds `±` (`42 ± 2` is `40...44`) and `≅` (`5 ≅ 1...10`, the same as
`(1...10) ~= 5`).

## `Array.cartesian`: every combination

Where `zip` pairs elements by position and stops at the shorter array, `cartesian` produces every
combination, as typed tuples. Overloads cover two, three and four arrays; any empty input gives `[]`:

```swift
Array.cartesian([1, 3, 5], ["a", "b"])
// [(1, "a"), (1, "b"), (3, "a"), (3, "b"), (5, "a"), (5, "b")]

Array.cartesian([1, 2], ["a"], [true, false])
// [(1, "a", true), (1, "a", false), (2, "a", true), (2, "a", false)]
```

## `withDefault`: a curried fallback

`withDefault(fallback)` is `?? fallback` as a function, so it can be passed to `map`:

```swift
[Optional(1), nil].map(withDefault(0))   // [1, 0]
```

## `cast` and `castOptionally`

Curried casts, for pipelines. `castOptionally` returns `nil` on a mismatch instead of crashing:

```swift
castOptionally(Int.self)("hello")  // nil
castOptionally(Int.self)(42)       // Optional(42)

let things: [Any] = [42, "text", 7]
things.compactMap(castOptionally(Int.self))   // [42, 7]
```

`cast(T.self)` is the identity cast, for when the value already has the target type and only the
compiler needs to be told.

## See Also

- <doc:PointFreeStyle>
- <doc:Optics>
