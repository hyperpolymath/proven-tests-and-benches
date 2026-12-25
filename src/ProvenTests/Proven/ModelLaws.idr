-- SPDX-License-Identifier: MPL-2.0
--
-- Copyright (c) 2026 Jonathan D.A. Jewell (hyperpolymath) <jonathan.jewell@open.ac.uk>
--

module ProvenTests.Proven.ModelLaws

import ProvenTests.AffineScript.Affinity
import ProvenTests.AffineScript.Borrow
import ProvenTests.HigherOrder.Projection
import ProvenTests.HigherOrder.Transfer
import ProvenTests.SetTheory.Advanced
import Data.List
import Data.List.Elem
import Data.List.Quantifiers
import Data.Nat

%default total

-- =============================================================================
-- LAWS THE EXAMPLE SUITES ONLY SAMPLED
-- =============================================================================
-- Each theorem here covers every input of a property that another suite checks
-- on chosen examples. The example tests stay: they run the code.
--
-- Laws that need `x == x` for an arbitrary `Eq a`, or for String, are not here.
-- The interface does not promise it, and String equality is a primitive.

-- --- Traversal ----------------------------------------------------------------


mapReverseOnto : (f : a -> b) -> (acc, xs : List a) ->
                 map f (reverseOnto acc xs) = reverseOnto (map f acc) (map f xs)
mapReverseOnto f acc [] = Refl
mapReverseOnto f acc (x :: xs) = mapReverseOnto f (x :: acc) xs

--/ THEOREM: mapping and reversing can be done in either order.
export
mapReverseProof : (f : a -> b) -> (xs : List a) -> map f (reverse xs) = reverse (map f xs)
mapReverseProof f xs = mapReverseOnto f [] xs

--/ THEOREM: a map gives an empty list exactly when it is given one.
export
mapPreservesEmptyProof : (f : a -> b) -> (xs : List a) -> isNil (map f xs) = isNil xs
mapPreservesEmptyProof f [] = Refl
mapPreservesEmptyProof f (x :: xs) = Refl

-- --- Lenses -------------------------------------------------------------------

--/ THEOREM: putting back what you read from a point changes nothing.
export
xLensGetPutProof : (p : Point) -> Projection.xLens.put (Projection.xLens.get p) p = p
xLensGetPutProof (MkPoint x y) = Refl

--/ THEOREM: you read what you put.
export
xLensPutGetProof : (v : Int) -> (p : Point) -> Projection.xLens.get (Projection.xLens.put v p) = v
xLensPutGetProof v p = Refl

--/ THEOREM: only the last put counts.
export
xLensPutPutProof : (v, w : Int) -> (p : Point) -> Projection.xLens.put w (Projection.xLens.put v p) = Projection.xLens.put w p
xLensPutPutProof v w p = Refl

--/ THEOREM: projecting onto the axis twice is the same as once.
export
ontoXAxisIdempotentProof : (p : Point) -> ontoXAxis (ontoXAxis p) = ontoXAxis p
ontoXAxisIdempotentProof (MkPoint x y) = Refl

-- --- Transfers ----------------------------------------------------------------

--/ THEOREM: a round trip through two transfers comes back, if each one does.
export
composeRoundTripProof : (t : Transfer a b) -> (u : Transfer b c) ->
                        ((x : a) -> t.backward (t.forward x) = x) ->
                        ((y : b) -> u.backward (u.forward y) = y) ->
                        (x : a) -> (composeTransfer t u).backward ((composeTransfer t u).forward x) = x
composeRoundTripProof t u tBack uBack x =
  trans (cong t.backward (uBack (t.forward x))) (tBack x)

--/ THEOREM: the identity transfer is a unit on both sides, in both directions.
export
composeIdentityProof : (t : Transfer a b) ->
                       (composeTransfer Transfer.identityTransfer t = t, composeTransfer t Transfer.identityTransfer = t)
composeIdentityProof (MkTransfer f g) = (Refl, Refl)

--/ THEOREM: it does not matter how three transfers are grouped.
export
composeAssociativeProof : (t : Transfer a b) -> (u : Transfer b c) -> (v : Transfer c d) ->
                          composeTransfer t (composeTransfer u v) = composeTransfer (composeTransfer t u) v
composeAssociativeProof t u v = Refl

-- --- Power sets ---------------------------------------------------------------

lengthAppend : (xs, ys : List a) -> length (xs ++ ys) = length xs + length ys
lengthAppend [] ys = Refl
lengthAppend (x :: xs) ys = cong S (lengthAppend xs ys)

lengthMapped : (f : a -> b) -> (xs : List a) -> length (map f xs) = length xs
lengthMapped f [] = Refl
lengthMapped f (x :: xs) = cong S (lengthMapped f xs)

inLeft : (xs, ys : List a) -> Elem x xs -> Elem x (xs ++ ys)
inLeft (x :: xs) ys Here = Here
inLeft (y :: xs) ys (There el) = There (inLeft xs ys el)

inRight : (xs, ys : List a) -> Elem y ys -> Elem y (xs ++ ys)
inRight [] ys el = el
inRight (x :: xs) ys el = There (inRight xs ys el)

--/ THEOREM: a list of n items has 2^n sublists.
export
powerSetLengthProof : (xs : List a) -> length (powerSet xs) = power 2 (length xs)
powerSetLengthProof [] = Refl
powerSetLengthProof (x :: xs) =
  trans (lengthAppend (powerSet xs) (map (x ::) (powerSet xs)))
    (trans (cong (length (powerSet xs) +) (lengthMapped (x ::) (powerSet xs)))
      (trans (cong2 (+) (powerSetLengthProof xs) (powerSetLengthProof xs))
        (cong (power 2 (length xs) +) (sym (plusZeroRightNeutral (power 2 (length xs)))))))

--/ THEOREM: the empty list is always one of them.
export
powerSetHasEmptyProof : (xs : List a) -> Elem [] (powerSet xs)
powerSetHasEmptyProof [] = Here
powerSetHasEmptyProof (x :: xs) = inLeft (powerSet xs) _ (powerSetHasEmptyProof xs)

--/ THEOREM: so is the whole list.
export
powerSetHasWholeProof : (xs : List a) -> Elem xs (powerSet xs)
powerSetHasWholeProof [] = Here
powerSetHasWholeProof (x :: xs) =
  inRight (powerSet xs) (map (x ::) (powerSet xs)) (elemMap (x ::) (powerSetHasWholeProof xs))

-- --- Affine use ---------------------------------------------------------------

--/ THEOREM: a variable that is never used is affine.
export
droppedIsAffineProof : (v : Affinity.Var) -> affine v [] = True
droppedIsAffineProof v = Refl

--/ THEOREM: in a trace of one use, every variable is affine.
export
oneUseIsAffineProof : (v, w : Affinity.Var) -> affine v [w] = True
oneUseIsAffineProof v w with (w == v)
  _ | True = Refl
  _ | False = Refl

-- --- Borrows ------------------------------------------------------------------

andCommutes : (a, b : Bool) -> (a && Delay b) = (b && Delay a)
andCommutes True True = Refl
andCommutes True False = Refl
andCommutes False True = Refl
andCommutes False False = Refl

andFalse : (a : Bool) -> (a && Delay False) = False
andFalse True = Refl
andFalse False = Refl

--/ THEOREM: overlapping is symmetric.
export
overlapsSymmetricProof : (a, b : Borrow) -> overlaps a b = overlaps b a
overlapsSymmetricProof a b = andCommutes (a.start < b.end) (b.start < a.end)

--/ THEOREM: two shared borrows never conflict, wherever and whenever they are.
export
sharedNeverConflictProof : (p, q : Borrow.Var) -> (s, e, t, f : Nat) ->
                           conflicts (MkBorrow p Shared s e) (MkBorrow q Shared t f) = False
sharedNeverConflictProof p q s e t f =
  rewrite andFalse (overlaps (MkBorrow p Shared s e) (MkBorrow q Shared t f)) in andFalse (p == q)

--/ Every borrow in the list is a shared one.
public export
AllShared : List Borrow -> Type
AllShared = All (\b => b.kind = Shared)

sharedPair : (x, y : Borrow) -> x.kind = Shared -> y.kind = Shared -> conflicts x y = False
sharedPair (MkBorrow p Shared s e) (MkBorrow q Shared t f) Refl Refl = sharedNeverConflictProof p q s e t f

pairWithShared : (x : Borrow) -> x.kind = Shared -> (ys : List Borrow) -> AllShared ys ->
                 All (\pair => conflicts (fst pair) (snd pair) = False) (map (\y => (x, y)) ys)
pairWithShared x shared [] [] = []
pairWithShared x shared (y :: ys) (other :: more) = sharedPair x y shared other :: pairWithShared x shared ys more

allAppend : {0 xs : List a} -> All p xs -> All p ys -> All p (xs ++ ys)
allAppend [] more = more
allAppend (px :: pxs) more = px :: allAppend pxs more

pairsShared : (bs : List Borrow) -> AllShared bs ->
              All (\pair => conflicts (fst pair) (snd pair) = False) (distinctPairs bs)
pairsShared [] [] = []
pairsShared (b :: bs) (shared :: more) = allAppend (pairWithShared b shared bs more) (pairsShared bs more)

noneConflict : (pairs : List (Borrow, Borrow)) ->
               All (\pair => conflicts (fst pair) (snd pair) = False) pairs ->
               all (\pair => not (conflicts (fst pair) (snd pair))) pairs = True
noneConflict [] [] = Refl
noneConflict (pair :: pairs) (ok :: more) = rewrite ok in noneConflict pairs more

--/ THEOREM: any number of shared borrows can live together.
export
sharedBorrowsCoexistProof : (bs : List Borrow) -> AllShared bs -> noConflicts bs = True
sharedBorrowsCoexistProof bs shared = noneConflict (distinctPairs bs) (pairsShared bs shared)

--/ THEOREM: a single borrow never conflicts with itself, exclusive or not.
export
oneBorrowIsFineProof : (b : Borrow) -> noConflicts [b] = True
oneBorrowIsFineProof b = Refl
