-- SPDX-License-Identifier: MPL-2.0
--
-- Copyright (c) 2026 Jonathan D.A. Jewell (hyperpolymath) <jonathan.jewell@open.ac.uk>
--

module ProvenLawsTests.ModelLawsTests

import ProvenTests.AffineScript.Affinity
import ProvenTests.AffineScript.Borrow
import ProvenTests.HigherOrder.Projection
import ProvenTests.HigherOrder.Transfer
import ProvenTests.SetTheory.Advanced
import ProvenTests.Proven.ModelLaws
import ProvenTests.Framework
import ProvenTests.Types
import Data.List
import Data.List.Elem
import Data.List1
import Data.Nat

%default total

-- Each test cites one theorem of ProvenTests.Proven.ModelLaws with `rung`, which
-- checks the theorem against the full statement written here. The example tests
-- of the same properties stay in their own suites, because they run the code.

private
modelLawsTestId : Nat -> TestId
modelLawsTestId n = MkTestId "ProvenTests.Proven.ModelLawsTests" ("test_" ++ show n) n

private
modelLawsFile : Maybe String
modelLawsFile = Just "src/ProvenTests/Proven/ModelLaws.idr"

private
discharged : String -> IO TestResult
discharged thm = assertTrue True ("discharged at compile time by " ++ thm ++ " in ModelLaws.idr")

--/ Actually-Proven: map and reverse commute, for ALL lists. Discharged at compile time; the rung cites the theorem.
public export
testMapReverse : ActuallyProvenTest
testMapReverse =
  provenTest (modelLawsTestId 1)
    "map and reverse commute, for ALL lists"
    (discharged "mapReverseProof")
    (singleton (rung "Induction, generalised over the accumulator"
                     modelLawsFile (Just 39) `{mapReverseProof}
                     ({0 a, b : Type} -> (f : a -> b) -> (xs : List a) -> map f (reverse xs) = reverse (map f xs))))

--/ Actually-Proven: map gives an empty list exactly for an empty list. Discharged at compile time; the rung cites the theorem.
public export
testMapPreservesEmpty : ActuallyProvenTest
testMapPreservesEmpty =
  provenTest (modelLawsTestId 2)
    "map gives an empty list exactly for an empty list"
    (discharged "mapPreservesEmptyProof")
    (singleton (rung "Case split"
                     modelLawsFile (Just 44) `{mapPreservesEmptyProof}
                     ({0 a, b : Type} -> (f : a -> b) -> (xs : List a) -> isNil (map f xs) = isNil xs)))

--/ Actually-Proven: Lens law get-put, for ALL points. Discharged at compile time; the rung cites the theorem.
public export
testXLensGetPut : ActuallyProvenTest
testXLensGetPut =
  provenTest (modelLawsTestId 3)
    "Lens law get-put, for ALL points"
    (discharged "xLensGetPutProof")
    (singleton (rung "Definitional once the point is taken apart"
                     modelLawsFile (Just 52) `{xLensGetPutProof}
                     ((p : Point) -> Projection.xLens.put (Projection.xLens.get p) p = p)))

--/ Actually-Proven: Lens law put-get, for ALL points and values. Discharged at compile time; the rung cites the theorem.
public export
testXLensPutGet : ActuallyProvenTest
testXLensPutGet =
  provenTest (modelLawsTestId 4)
    "Lens law put-get, for ALL points and values"
    (discharged "xLensPutGetProof")
    (singleton (rung "Definitional"
                     modelLawsFile (Just 57) `{xLensPutGetProof}
                     ((v : Int) -> (p : Point) -> Projection.xLens.get (Projection.xLens.put v p) = v)))

--/ Actually-Proven: Lens law put-put, for ALL points and values. Discharged at compile time; the rung cites the theorem.
public export
testXLensPutPut : ActuallyProvenTest
testXLensPutPut =
  provenTest (modelLawsTestId 5)
    "Lens law put-put, for ALL points and values"
    (discharged "xLensPutPutProof")
    (singleton (rung "Definitional"
                     modelLawsFile (Just 62) `{xLensPutPutProof}
                     ((v, w : Int) -> (p : Point) -> Projection.xLens.put w (Projection.xLens.put v p) = Projection.xLens.put w p)))

--/ Actually-Proven: Projecting twice is projecting once, for ALL points. Discharged at compile time; the rung cites the theorem.
public export
testOntoXAxisIdempotent : ActuallyProvenTest
testOntoXAxisIdempotent =
  provenTest (modelLawsTestId 6)
    "Projecting twice is projecting once, for ALL points"
    (discharged "ontoXAxisIdempotentProof")
    (singleton (rung "Definitional once the point is taken apart"
                     modelLawsFile (Just 67) `{ontoXAxisIdempotentProof}
                     ((p : Point) -> ontoXAxis (ontoXAxis p) = ontoXAxis p)))

--/ Actually-Proven: Round trips compose, for ALL transfers that each come back. Discharged at compile time; the rung cites the theorem.
public export
testComposeRoundTrip : ActuallyProvenTest
testComposeRoundTrip =
  provenTest (modelLawsTestId 7)
    "Round trips compose, for ALL transfers that each come back"
    (discharged "composeRoundTripProof")
    (singleton (rung "The outer round trip follows from the inner one"
                     modelLawsFile (Just 74) `{composeRoundTripProof}
                     ({0 a, b, c : Type} -> (t : Transfer a b) -> (u : Transfer b c) -> ((x : a) -> t.backward (t.forward x) = x) -> ((y : b) -> u.backward (u.forward y) = y) -> (x : a) -> (composeTransfer t u).backward ((composeTransfer t u).forward x) = x)))

--/ Actually-Proven: The identity transfer is a unit on both sides. Discharged at compile time; the rung cites the theorem.
public export
testComposeIdentity : ActuallyProvenTest
testComposeIdentity =
  provenTest (modelLawsTestId 8)
    "The identity transfer is a unit on both sides"
    (discharged "composeIdentityProof")
    (singleton (rung "Definitional"
                     modelLawsFile (Just 83) `{composeIdentityProof}
                     ({0 a, b : Type} -> (t : Transfer a b) -> (composeTransfer Transfer.identityTransfer t = t, composeTransfer t Transfer.identityTransfer = t))))

--/ Actually-Proven: Composing transfers is associative. Discharged at compile time; the rung cites the theorem.
public export
testComposeAssociative : ActuallyProvenTest
testComposeAssociative =
  provenTest (modelLawsTestId 9)
    "Composing transfers is associative"
    (discharged "composeAssociativeProof")
    (singleton (rung "Definitional"
                     modelLawsFile (Just 89) `{composeAssociativeProof}
                     ({0 a, b, c, d : Type} -> (t : Transfer a b) -> (u : Transfer b c) -> (v : Transfer c d) -> composeTransfer t (composeTransfer u v) = composeTransfer (composeTransfer t u) v)))

--/ Actually-Proven: A list of n items has 2^n sublists, for ALL lists. Discharged at compile time; the rung cites the theorem.
public export
testPowerSetLength : ActuallyProvenTest
testPowerSetLength =
  provenTest (modelLawsTestId 10)
    "A list of n items has 2^n sublists, for ALL lists"
    (discharged "powerSetLengthProof")
    (singleton (rung "Induction on the list"
                     modelLawsFile (Just 113) `{powerSetLengthProof}
                     ({0 a : Type} -> (xs : List a) -> length (powerSet xs) = power 2 (length xs))))

--/ Actually-Proven: The empty list is in every power set. Discharged at compile time; the rung cites the theorem.
public export
testPowerSetHasEmpty : ActuallyProvenTest
testPowerSetHasEmpty =
  provenTest (modelLawsTestId 11)
    "The empty list is in every power set"
    (discharged "powerSetHasEmptyProof")
    (singleton (rung "Induction on the list"
                     modelLawsFile (Just 123) `{powerSetHasEmptyProof}
                     ({0 a : Type} -> (xs : List a) -> Elem [] (powerSet xs))))

--/ Actually-Proven: Every list is in its own power set. Discharged at compile time; the rung cites the theorem.
public export
testPowerSetHasWhole : ActuallyProvenTest
testPowerSetHasWhole =
  provenTest (modelLawsTestId 12)
    "Every list is in its own power set"
    (discharged "powerSetHasWholeProof")
    (singleton (rung "Induction on the list"
                     modelLawsFile (Just 129) `{powerSetHasWholeProof}
                     ({0 a : Type} -> (xs : List a) -> Elem xs (powerSet xs))))

--/ Actually-Proven: A variable that is never used is affine, for ALL variables. Discharged at compile time; the rung cites the theorem.
public export
testDroppedIsAffine : ActuallyProvenTest
testDroppedIsAffine =
  provenTest (modelLawsTestId 13)
    "A variable that is never used is affine, for ALL variables"
    (discharged "droppedIsAffineProof")
    (singleton (rung "Definitional"
                     modelLawsFile (Just 138) `{droppedIsAffineProof}
                     ((v : Affinity.Var) -> affine v [] = True)))

--/ Actually-Proven: One use is affine, for ALL variables. Discharged at compile time; the rung cites the theorem.
public export
testOneUseIsAffine : ActuallyProvenTest
testOneUseIsAffine =
  provenTest (modelLawsTestId 14)
    "One use is affine, for ALL variables"
    (discharged "oneUseIsAffineProof")
    (singleton (rung "Case split on the comparison"
                     modelLawsFile (Just 143) `{oneUseIsAffineProof}
                     ((v, w : Affinity.Var) -> affine v [w] = True)))

--/ Actually-Proven: Overlap is symmetric, for ALL borrows. Discharged at compile time; the rung cites the theorem.
public export
testOverlapsSymmetric : ActuallyProvenTest
testOverlapsSymmetric =
  provenTest (modelLawsTestId 15)
    "Overlap is symmetric, for ALL borrows"
    (discharged "overlapsSymmetricProof")
    (singleton (rung "Conjunction commutes"
                     modelLawsFile (Just 162) `{overlapsSymmetricProof}
                     ((a, b : Borrow) -> overlaps a b = overlaps b a)))

--/ Actually-Proven: Two shared borrows never conflict. Discharged at compile time; the rung cites the theorem.
public export
testSharedNeverConflict : ActuallyProvenTest
testSharedNeverConflict =
  provenTest (modelLawsTestId 16)
    "Two shared borrows never conflict"
    (discharged "sharedNeverConflictProof")
    (singleton (rung "Neither is exclusive, so the last conjunct is false"
                     modelLawsFile (Just 167) `{sharedNeverConflictProof}
                     ((p, q : Borrow.Var) -> (s, e, t, f : Nat) -> conflicts (MkBorrow p Shared s e) (MkBorrow q Shared t f) = False)))

--/ Actually-Proven: ANY number of shared borrows can live together. Discharged at compile time; the rung cites the theorem.
public export
testSharedBorrowsCoexist : ActuallyProvenTest
testSharedBorrowsCoexist =
  provenTest (modelLawsTestId 17)
    "ANY number of shared borrows can live together"
    (discharged "sharedBorrowsCoexistProof")
    (singleton (rung "Induction over the pairs"
                     modelLawsFile (Just 202) `{sharedBorrowsCoexistProof}
                     ((bs : List Borrow) -> AllShared bs -> noConflicts bs = True)))

--/ Actually-Proven: A single borrow never conflicts. Discharged at compile time; the rung cites the theorem.
public export
testOneBorrowIsFine : ActuallyProvenTest
testOneBorrowIsFine =
  provenTest (modelLawsTestId 18)
    "A single borrow never conflicts"
    (discharged "oneBorrowIsFineProof")
    (singleton (rung "Definitional: there are no pairs"
                     modelLawsFile (Just 207) `{oneBorrowIsFineProof}
                     ((b : Borrow) -> noConflicts [b] = True)))

public export
allModelLawsTests : List ActuallyProvenTest
allModelLawsTests = [
    testMapReverse,
    testMapPreservesEmpty,
    testXLensGetPut,
    testXLensPutGet,
    testXLensPutPut,
    testOntoXAxisIdempotent,
    testComposeRoundTrip,
    testComposeIdentity,
    testComposeAssociative,
    testPowerSetLength,
    testPowerSetHasEmpty,
    testPowerSetHasWhole,
    testDroppedIsAffine,
    testOneUseIsAffine,
    testOverlapsSymmetric,
    testSharedNeverConflict,
    testSharedBorrowsCoexist,
    testOneBorrowIsFine
  ]
