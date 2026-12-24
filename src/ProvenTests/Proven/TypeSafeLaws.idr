-- SPDX-License-Identifier: MPL-2.0
--
-- Copyright (c) 2026 Jonathan D.A. Jewell (hyperpolymath) <jonathan.jewell@open.ac.uk>
--

module ProvenTests.Proven.TypeSafeLaws

import ProvenTests.TypeSafe.Bridge
import ProvenTests.TypeSafe.Ceremonial
import ProvenTests.TypeSafe.Choreographic
import ProvenTests.TypeSafe.Decorative
import ProvenTests.TypeSafe.Dependent
import ProvenTests.TypeSafe.Dyadic
import ProvenTests.TypeSafe.Effects

%default total

-- =============================================================================
-- WHAT THE TYPE-SAFE SUITES SHOW, FOR EVERY INPUT
-- =============================================================================
-- Two groups. The first holds for every input a property that the TypeSafe suites
-- check on examples. The second shows that some of those checks are true of every
-- input whatsoever: such a check cannot fail, so passing it is no evidence.
--
-- Not here: laws over Double (its arithmetic is a primitive and does not reduce)
-- and laws that need String equality on arbitrary strings.

-- --- Relations ----------------------------------------------------------------

eqNatRefl : (x : Nat) -> (x == x) = True
eqNatRefl Z = Refl
eqNatRefl (S k) = eqNatRefl k

eqNatSym : (x, y : Nat) -> (x == y) = (y == x)
eqNatSym Z Z = Refl
eqNatSym Z (S j) = Refl
eqNatSym (S k) Z = Refl
eqNatSym (S k) (S j) = eqNatSym k j

eqBoolRefl : (b : Bool) -> (b == b) = True
eqBoolRefl True = Refl
eqBoolRefl False = Refl

--/ THEOREM: the equality relation relates every number to itself.
export
equalityReflexiveProof : (x : Nat) -> relationReflexive Dyadic.equalityRelation x = True
equalityReflexiveProof x = eqNatRefl x

--/ THEOREM: the equality relation is symmetric at every pair.
export
equalitySymmetricProof : (x, y : Nat) -> relationSymmetric Dyadic.equalityRelation x y = True
equalitySymmetricProof x y = rewrite eqNatSym x y in eqBoolRefl (y == x)

--/ THEOREM: the equality relation is transitive at every triple.
export
equalityTransitiveProof : (x, y, z : Nat) -> relationTransitive Dyadic.equalityRelation x y z = True
equalityTransitiveProof Z Z Z = Refl
equalityTransitiveProof Z Z (S _) = Refl
equalityTransitiveProof Z (S _) _ = Refl
equalityTransitiveProof (S _) Z _ = Refl
equalityTransitiveProof (S k) (S j) Z = rewrite andFalse (k == j) in Refl
  where
    andFalse : (b : Bool) -> (b && False) = False
    andFalse True = Refl
    andFalse False = Refl
equalityTransitiveProof (S k) (S j) (S i) = equalityTransitiveProof k j i

--/ THEOREM: "less than" claims to be reflexive and is so for no number at all.
export
lessThanNeverReflexiveProof : (x : Nat) -> relationReflexive Dyadic.lessThanRelation x = False
lessThanNeverReflexiveProof Z = Refl
lessThanNeverReflexiveProof (S k) = lessThanNeverReflexiveProof k

-- --- Vectors ------------------------------------------------------------------

--/ THEOREM: forgetting the index of a vector keeps its length.
export
vectToListLengthProof : (v : Dependent.Vect a n) -> length (vectToList v) = n
vectToListLengthProof [] = Refl
vectToListLengthProof (x :: xs) = cong S (vectToListLengthProof xs)

--/ THEOREM: so the length check holds for every vector at its own index.
export
vectLengthMatchesProof : (n : Nat) -> (v : Dependent.Vect Nat n) -> vectLengthMatchesIndex n v = True
vectLengthMatchesProof n v = rewrite vectToListLengthProof v in eqNatRefl n

-- --- Decoration ---------------------------------------------------------------

--/ THEOREM: changing the note on a value leaves the value as it was.
export
reDecorateKeepsValueProof : (d : Decorated Nat) -> (note : String) ->
                            decorationEquality Nat d (reDecorate d note) = True
reDecorateKeepsValueProof (MkDecorated v _ _ _) note = eqNatRefl v

--/ THEOREM: nothing made by `decorate` for Nat passes the timestamp check.
export
decorateHasNoTimestampProof : (x : Nat) -> (note : String) ->
                              decorationIsTimestamped (decorate x note) = False
decorateHasNoTimestampProof x note = Refl

-- --- Sessions -----------------------------------------------------------------

--/ THEOREM: a session that is one send and one receive has no orphaned choice.
export
sendRecvHasNoOrphanProof : (s : SessionType) -> choreographicSendRecvValid s = True ->
                           choreographicNoOrphanedChoices s = True
sendRecvHasNoOrphanProof (Send _ (Recv _ End)) _ = Refl

-- --- Ceremonies ---------------------------------------------------------------

--/ THEOREM: a ceremony in the required order also starts properly.
export
requiredOrderStartsProof : (c : Ceremony) -> ceremonyHasRequiredOrder c = True ->
                           ceremonyStartsProperly c = True
requiredOrderStartsProof (MkCeremony (Initiate _ :: _)) _ = Refl

-- =============================================================================
-- CHECKS THAT CANNOT FAIL
-- =============================================================================

--/ THEOREM: `effectStackValid` accepts every stack of effects.
export
effectStackValidCannotFail : (xs : EffectStack) -> effectStackValid xs = True
effectStackValidCannotFail [] = Refl
effectStackValidCannotFail (Pure :: xs) = effectStackValidCannotFail xs
effectStackValidCannotFail (Read :: xs) = effectStackValidCannotFail xs
effectStackValidCannotFail (Write :: xs) = effectStackValidCannotFail xs
effectStackValidCannotFail (State :: xs) = effectStackValidCannotFail xs
effectStackValidCannotFail (Exception :: xs) = effectStackValidCannotFail xs

--/ THEOREM: `dependentInvariant` accepts every vector its type admits.
export
dependentInvariantCannotFail : (n : Nat) -> (v : Dependent.Vect Nat n) -> dependentInvariant n v = True
dependentInvariantCannotFail Z [] = Refl
dependentInvariantCannotFail (S n) (x :: xs) = dependentInvariantCannotFail n xs

mutual
  --/ THEOREM: `choreographicEndsProperly` accepts every session.
  export
  endsProperlyCannotFail : (s : SessionType) -> choreographicEndsProperly s = True
  endsProperlyCannotFail End = Refl
  endsProperlyCannotFail (Send _ s) = endsProperlyCannotFail s
  endsProperlyCannotFail (Recv _ s) = endsProperlyCannotFail s
  endsProperlyCannotFail (Choice _ bs) = branchesCannotFail bs

  branchesCannotFail : (bs : List SessionType) -> allEndProperly bs = True
  branchesCannotFail [] = Refl
  branchesCannotFail (b :: bs) = rewrite endsProperlyCannotFail b in branchesCannotFail bs
