-- SPDX-License-Identifier: MPL-2.0
--
-- Copyright (c) 2026 Jonathan D.A. Jewell (hyperpolymath) <jonathan.jewell@open.ac.uk>
--

module ProvenLawsTests.TypeSafeLawsTests

import ProvenTests.TypeSafe.Ceremonial
import ProvenTests.TypeSafe.Choreographic
import ProvenTests.TypeSafe.Decorative
import ProvenTests.TypeSafe.Dependent
import ProvenTests.TypeSafe.Dyadic
import ProvenTests.Proven.TypeSafeLaws
import ProvenTests.Framework
import ProvenTests.Types
import Data.List1

%default total

-- Each test cites one theorem of ProvenTests.Proven.TypeSafeLaws with `rung`,
-- which checks the theorem against the full statement written here. The three
-- `...CannotFail` theorems have no test here on purpose: they show that a check
-- accepts everything, and that must not be counted as a property that passes.

private
typeSafeLawsTestId : Nat -> TestId
typeSafeLawsTestId n = MkTestId "ProvenTests.Proven.TypeSafeLawsTests" ("test_" ++ show n) n

private
typeSafeLawsFile : Maybe String
typeSafeLawsFile = Just "src/ProvenTests/Proven/TypeSafeLaws.idr"

private
discharged : String -> IO TestResult
discharged thm = assertTrue True ("discharged at compile time by " ++ thm ++ " in TypeSafeLaws.idr")

--/ Actually-Proven: The equality relation is reflexive at EVERY number. Discharged at compile time; the rung cites the theorem.
public export
testEqualityReflexive : ActuallyProvenTest
testEqualityReflexive =
  provenTest (typeSafeLawsTestId 1)
    "The equality relation is reflexive at EVERY number"
    (discharged "equalityReflexiveProof")
    (singleton (rung "Induction"
                     typeSafeLawsFile (Just 46) `{equalityReflexiveProof}
                     ((x : Nat) -> relationReflexive Dyadic.equalityRelation x = True)))

--/ Actually-Proven: The equality relation is symmetric at EVERY pair. Discharged at compile time; the rung cites the theorem.
public export
testEqualitySymmetric : ActuallyProvenTest
testEqualitySymmetric =
  provenTest (typeSafeLawsTestId 2)
    "The equality relation is symmetric at EVERY pair"
    (discharged "equalitySymmetricProof")
    (singleton (rung "Induction on both"
                     typeSafeLawsFile (Just 51) `{equalitySymmetricProof}
                     ((x, y : Nat) -> relationSymmetric Dyadic.equalityRelation x y = True)))

--/ Actually-Proven: The equality relation is transitive at EVERY triple. Discharged at compile time; the rung cites the theorem.
public export
testEqualityTransitive : ActuallyProvenTest
testEqualityTransitive =
  provenTest (typeSafeLawsTestId 3)
    "The equality relation is transitive at EVERY triple"
    (discharged "equalityTransitiveProof")
    (singleton (rung "Induction on all three"
                     typeSafeLawsFile (Just 56) `{equalityTransitiveProof}
                     ((x, y, z : Nat) -> relationTransitive Dyadic.equalityRelation x y z = True)))

--/ Actually-Proven: "Less than" is reflexive at NO number, though its flag says so. Discharged at compile time; the rung cites the theorem.
public export
testLessThanNeverReflexive : ActuallyProvenTest
testLessThanNeverReflexive =
  provenTest (typeSafeLawsTestId 4)
    "\"Less than\" is reflexive at NO number, though its flag says so"
    (discharged "lessThanNeverReflexiveProof")
    (singleton (rung "Induction"
                     typeSafeLawsFile (Just 70) `{lessThanNeverReflexiveProof}
                     ((x : Nat) -> relationReflexive Dyadic.lessThanRelation x = False)))

--/ Actually-Proven: Forgetting a vector's index keeps its length, for ALL vectors. Discharged at compile time; the rung cites the theorem.
public export
testVectToListLength : ActuallyProvenTest
testVectToListLength =
  provenTest (typeSafeLawsTestId 5)
    "Forgetting a vector's index keeps its length, for ALL vectors"
    (discharged "vectToListLengthProof")
    (singleton (rung "Induction on the vector"
                     typeSafeLawsFile (Just 78) `{vectToListLengthProof}
                     ({0 a : Type} -> {0 n : Nat} -> (v : Dependent.Vect a n) -> length (vectToList v) = n)))

--/ Actually-Proven: The length check holds for EVERY vector at its own index. Discharged at compile time; the rung cites the theorem.
public export
testVectLengthMatches : ActuallyProvenTest
testVectLengthMatches =
  provenTest (typeSafeLawsTestId 6)
    "The length check holds for EVERY vector at its own index"
    (discharged "vectLengthMatchesProof")
    (singleton (rung "From the length law"
                     typeSafeLawsFile (Just 84) `{vectLengthMatchesProof}
                     ((n : Nat) -> (v : Dependent.Vect Nat n) -> vectLengthMatchesIndex n v = True)))

--/ Actually-Proven: Changing the note on a value keeps the value, for ANY note. Discharged at compile time; the rung cites the theorem.
public export
testReDecorateKeepsValue : ActuallyProvenTest
testReDecorateKeepsValue =
  provenTest (typeSafeLawsTestId 7)
    "Changing the note on a value keeps the value, for ANY note"
    (discharged "reDecorateKeepsValueProof")
    (singleton (rung "Reflexivity of equality"
                     typeSafeLawsFile (Just 91) `{reDecorateKeepsValueProof}
                     ((d : Decorated Nat) -> (note : String) -> decorationEquality Nat d (reDecorate d note) = True)))

--/ Actually-Proven: NOTHING made by decorate for Nat passes the timestamp check. Discharged at compile time; the rung cites the theorem.
public export
testDecorateHasNoTimestamp : ActuallyProvenTest
testDecorateHasNoTimestamp =
  provenTest (typeSafeLawsTestId 8)
    "NOTHING made by decorate for Nat passes the timestamp check"
    (discharged "decorateHasNoTimestampProof")
    (singleton (rung "Definitional: the timestamp is zero"
                     typeSafeLawsFile (Just 97) `{decorateHasNoTimestampProof}
                     ((x : Nat) -> (note : String) -> decorationIsTimestamped (decorate x note) = False)))

--/ Actually-Proven: A send followed by a receive has no orphaned choice. Discharged at compile time; the rung cites the theorem.
public export
testSendRecvHasNoOrphan : ActuallyProvenTest
testSendRecvHasNoOrphan =
  provenTest (typeSafeLawsTestId 9)
    "A send followed by a receive has no orphaned choice"
    (discharged "sendRecvHasNoOrphanProof")
    (singleton (rung "Case split; every other shape is refuted"
                     typeSafeLawsFile (Just 105) `{sendRecvHasNoOrphanProof}
                     ((s : SessionType) -> choreographicSendRecvValid s = True -> choreographicNoOrphanedChoices s = True)))

--/ Actually-Proven: A ceremony in the required order starts properly. Discharged at compile time; the rung cites the theorem.
public export
testRequiredOrderStarts : ActuallyProvenTest
testRequiredOrderStarts =
  provenTest (typeSafeLawsTestId 10)
    "A ceremony in the required order starts properly"
    (discharged "requiredOrderStartsProof")
    (singleton (rung "Case split; every other first step is refuted"
                     typeSafeLawsFile (Just 113) `{requiredOrderStartsProof}
                     ((c : Ceremony) -> ceremonyHasRequiredOrder c = True -> ceremonyStartsProperly c = True)))

public export
allTypeSafeLawsTests : List ActuallyProvenTest
allTypeSafeLawsTests = [
    testEqualityReflexive,
    testEqualitySymmetric,
    testEqualityTransitive,
    testLessThanNeverReflexive,
    testVectToListLength,
    testVectLengthMatches,
    testReDecorateKeepsValue,
    testDecorateHasNoTimestamp,
    testSendRecvHasNoOrphan,
    testRequiredOrderStarts
  ]
