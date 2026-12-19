// SPDX-License-Identifier: Apache-2.0
import CoreFP
import Foundation

// StatefulT + NonEmpty — free functions for Stateful<S, NonEmpty<A>>

/// apply for Stateful<S, NonEmpty>
func applyStatefulNonEmpty<S, A, B>(
    _ sf: Stateful<S, NonEmpty<@Sendable (A) -> B>>,
    _ sa: Stateful<S, NonEmpty<A>>
) -> Stateful<S, NonEmpty<B>> {
    Stateful<S, NonEmpty<B>> { s in
        NonEmpty.apply(sf.runInPlace(&s), sa.runInPlace(&s))
    }
}

/// liftA2 for Stateful<S, NonEmpty>
func liftA2StatefulNonEmpty<S, A, B, C>(
    _ fn: @escaping @Sendable (A, B) -> C
) -> (Stateful<S, NonEmpty<A>>, Stateful<S, NonEmpty<B>>) -> Stateful<S, NonEmpty<C>> where A: Sendable {
    { sa, sb in
        Stateful<S, NonEmpty<C>> { s in
            NonEmpty.liftA2(fn)(sa.runInPlace(&s), sb.runInPlace(&s))
        }
    }
}

/// seqRight for Stateful<S, NonEmpty>
func seqRightStatefulNonEmpty<S, A, B>(
    _ lhs: Stateful<S, NonEmpty<A>>,
    _ rhs: Stateful<S, NonEmpty<B>>
) -> Stateful<S, NonEmpty<B>> {
    Stateful<S, NonEmpty<B>> { s in lhs.runInPlace(&s).seqRight(rhs.runInPlace(&s)) }
}

/// seqLeft for Stateful<S, NonEmpty>
func seqLeftStatefulNonEmpty<S, A, B>(
    _ lhs: Stateful<S, NonEmpty<A>>,
    _ rhs: Stateful<S, NonEmpty<B>>
) -> Stateful<S, NonEmpty<A>> {
    Stateful<S, NonEmpty<A>> { s in lhs.runInPlace(&s).seqLeft(rhs.runInPlace(&s)) }
}
