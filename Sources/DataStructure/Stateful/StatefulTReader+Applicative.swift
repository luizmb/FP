// SPDX-License-Identifier: Apache-2.0
import Foundation

// StatefulT + Reader — free functions for Stateful<S, Reader<Env, A>>

/// apply for Stateful<S, Reader>
func applyStatefulReader<S, Env, A, B>(
    _ sf: Stateful<S, Reader<Env, @Sendable (A) -> B>>,
    _ sa: Stateful<S, Reader<Env, A>>
) -> Stateful<S, Reader<Env, B>> {
    Stateful<S, Reader<Env, B>> { s in
        let readerF = sf.runInPlace(&s)
        let readerA = sa.runInPlace(&s)
        return Reader { env in readerF(env)(readerA(env)) }
    }
}

/// liftA2 for Stateful<S, Reader>
func liftA2StatefulReader<S, Env, A, B, C>(
    _ fn: @escaping @Sendable (A, B) -> C
) -> (Stateful<S, Reader<Env, A>>, Stateful<S, Reader<Env, B>>) -> Stateful<S, Reader<Env, C>> {
    { sa, sb in
        Stateful<S, Reader<Env, C>> { s in
            Reader.liftA2(fn)(sa.runInPlace(&s), sb.runInPlace(&s))
        }
    }
}

/// seqRight for Stateful<S, Reader>
func seqRightStatefulReader<S, Env, A, B>(
    _ lhs: Stateful<S, Reader<Env, A>>,
    _ rhs: Stateful<S, Reader<Env, B>>
) -> Stateful<S, Reader<Env, B>> {
    Stateful<S, Reader<Env, B>> { s in lhs.runInPlace(&s).seqRight(rhs.runInPlace(&s)) }
}

/// seqLeft for Stateful<S, Reader>
func seqLeftStatefulReader<S, Env, A, B>(
    _ lhs: Stateful<S, Reader<Env, A>>,
    _ rhs: Stateful<S, Reader<Env, B>>
) -> Stateful<S, Reader<Env, A>> {
    Stateful<S, Reader<Env, A>> { s in lhs.runInPlace(&s).seqLeft(rhs.runInPlace(&s)) }
}
