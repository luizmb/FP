// SPDX-License-Identifier: Apache-2.0
import CoreFP

/// StatefulTValidation: outer = Stateful, inner = Validation
/// Type: Stateful<S, Validation<E, A>>
/// Threads state sequentially; accumulates Validation errors across both branches.

func applyStatefulValidation<S, E: Semigroup, A, B>(
    _ sf: Stateful<S, Validation<E, @Sendable (A) -> B>>,
    _ sa: Stateful<S, Validation<E, A>>
) -> Stateful<S, Validation<E, B>> {
    Stateful<S, Validation<E, B>> { s in
        Validation.apply(sf.runInPlace(&s), sa.runInPlace(&s))
    }
}

/// `liftA2StatefulValidation`.
func liftA2StatefulValidation<S, E: Semigroup, A, B, C>(
    _ fn: @escaping @Sendable (A, B) -> C
) -> (Stateful<S, Validation<E, A>>, Stateful<S, Validation<E, B>>) -> Stateful<S, Validation<E, C>> {
    { sa, sb in
        Stateful<S, Validation<E, C>> { s in
            Validation.liftA2(fn)(sa.runInPlace(&s), sb.runInPlace(&s))
        }
    }
}

/// `seqRightStatefulValidation`.
func seqRightStatefulValidation<S, E: Semigroup, A, B>(
    _ lhs: Stateful<S, Validation<E, A>>,
    _ rhs: Stateful<S, Validation<E, B>>
) -> Stateful<S, Validation<E, B>> {
    Stateful<S, Validation<E, B>> { s in lhs.runInPlace(&s).seqRight(rhs.runInPlace(&s)) }
}

/// `seqLeftStatefulValidation`.
func seqLeftStatefulValidation<S, E: Semigroup, A, B>(
    _ lhs: Stateful<S, Validation<E, A>>,
    _ rhs: Stateful<S, Validation<E, B>>
) -> Stateful<S, Validation<E, A>> {
    Stateful<S, Validation<E, A>> { s in lhs.runInPlace(&s).seqLeft(rhs.runInPlace(&s)) }
}
