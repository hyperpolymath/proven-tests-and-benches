-- SPDX-License-Identifier: MPL-2.0
-- SPDX-FileCopyrightText: 2026 Jonathan D.A. Jewell
module SpecimenTests.Controls

import ProvenTests.Types
import ProvenTests.Framework
import ProvenTests.Classification
import ProvenTests.Tropical
import ProvenTests.Mutate
import Data.List
import Data.String

%default total

-- These are the controls of the generated-fixture machinery itself (ProvenTests.Mutate):
-- each plants one known fault in a Specimens value and requires runSpecimens to say
-- exactly the right thing. A gate is trusted only after it has shown it can fail, for
-- the right reason, and that it can tell its three outcomes apart (docs/TEST-DOCTRINE.adoc).
-- Unproven: exercising Idris2 functions on committed examples is not a soundness proof.

-- The independent reference and the whole mutation family, as in the cells.
ref : BinOp
ref = \a, b => case (a, b) of
                 (PosInf, y)    => y
                 (x, PosInf)    => x
                 (Fin x, Fin y) => if x <= y then Fin x else Fin y

family : List String
family = [ mutantName m | m <- binOpMutators ref, not (sameBinOp ref (mutantValue m)) ]

spec : (BinOp -> Bool) -> List String -> Specimens BinOp
spec p cls = MkSpecimens p ref sameBinOp binOpMutators cls "independent min"

-- The OLD smoke payload (one equation) and its strengthened form (both sides).
weakIdentity : BinOp -> Bool
weakIdentity op = op PosInf (Fin 1) == Fin 1

strongIdentity : BinOp -> Bool
strongIdentity op = op PosInf (Fin 1) == Fin 1 && op (Fin 1) PosInf == Fin 1

-- Run a control: the observed TestResult must satisfy the predicate on its message.
expect : String -> (TestResult -> Bool) -> TestResult -> IO TestResult
expect what ok r = pure (if ok r then Passed else Failed (what ++ ": got " ++ show r))

failedWith : String -> TestResult -> Bool
failedWith needle (Failed m) = isInfixOf needle m
failedWith _ _ = False

errorWith : String -> TestResult -> Bool
errorWith needle (Error m) = isInfixOf needle m
errorWith _ _ = False

isPassed : TestResult -> Bool
isPassed Passed = True
isPassed _ = False

-- SILENCE: a sound declaration passes.
silencePasses : IO TestResult
silencePasses =
  let silent = runSpecimens (spec strongIdentity family) oplus
      firing = runSpecimens (spec weakIdentity family) oplus
  in pure (case (silent, firing) of
             (Passed, Failed m) => if isInfixOf "right-projection" m then Passed
                                   else Failed ("firing specimen failed for the wrong reason: " ++ m)
             (Passed, r) => Failed ("firing specimen (weak payload) did not fire: " ++ show r)
             (r, _) => Failed ("a sound declaration must pass: got " ++ show r))

-- FIRING 1: the old one-equation payload misses right-projection. Declared against the
-- whole family it MUST be reported as a payload fault naming that survivor. (This is
-- the finding that motivated strengthening the cell.)
weakPayloadCaught : IO TestResult
weakPayloadCaught = expect "a payload silent on a declared defect must fail naming it"
                      (failedWith "right-projection")
                      (runSpecimens (spec weakIdentity family) oplus)

-- FIRING 2: the reference itself violates the payload -> harness fault, not a pass.
harnessFault : IO TestResult
harnessFault =
  expect "a payload that fires on the silence fixture is a harness fault"
    (failedWith "harness fault")
    (runSpecimens (MkSpecimens strongIdentity (\_, b => b) sameBinOp binOpMutators ["left-projection"] "broken reference") oplus)

-- FIRING 3: the SUBJECT violates the payload while the fixtures are fine -> a subject
-- failure, distinguishable from the two faults above (no misbinding).
subjectFailure : IO TestResult
subjectFailure =
  expect "a subject defect must read as a subject failure"
    (failedWith "subject violates")
    (runSpecimens (spec strongIdentity family) (\a, b => a))

-- VOID 1: an empty fault model checks nothing -> Error (no check performed), not Passed.
vacuousClass : IO TestResult
vacuousClass = expect "an empty fault model must be 'no check performed'"
                 (errorWith "vacuous") (runSpecimens (spec strongIdentity []) oplus)

-- VOID 2: naming a mutation that does not exist.
unknownMutation : IO TestResult
unknownMutation = expect "an unknown mutation in the class must be 'no check performed'"
                    (errorWith "do not exist")
                    (runSpecimens (spec strongIdentity ["no-such-mutation"]) oplus)

-- VOID 3: naming an EQUIVALENT mutation (swap-arguments of a commutative min is the same
-- function) would be a class that can never fail -> Error, not Passed.
equivalentMutation : IO TestResult
equivalentMutation = expect "an equivalent mutation in the class must be 'no check performed'"
                       (errorWith "equivalent")
                       (runSpecimens (spec strongIdentity ["swap-arguments"]) oplus)

-- RESIDUE: the mutations outside a narrow class are listed, not hidden, and the class is
-- not double counted.
residueListed : IO TestResult
residueListed =
  let s = spec (\op => op (Fin 2) (Fin 5) == op (Fin 5) (Fin 2)) ["left-projection", "right-projection"]
      ok = elem "constant-PosInf" (residue s) && not (elem "left-projection" (residue s))
           && isInfixOf "residue" (classText s)
  in pure (if ok then Passed else Failed ("residue wrong: " ++ show (residue s)))

-- KILL RATE: the measurement used by the Mutation cell can pass AND fail.
killRateDiscriminates : IO TestResult
killRateDiscriminates =
  let strong = score (spec (\op => strongIdentity op && op (Fin 2) (Fin 5) == Fin 2 && op (Fin 5) (Fin 2) == Fin 2
                                  && op (Fin 10) PosInf == Fin 10 && op PosInf (Fin 10) == Fin 10) family)
      weak = score (spec (\op => op (Fin 5) (Fin 2) /= Fin 5) family)
  in pure (if killRateOver 80 strong && not (killRateOver 80 weak) then Passed
           else Failed ("kill-rate measurement did not discriminate: strong " ++ show (killed strong, survived strong)
                        ++ " weak " ++ show (killed weak, survived weak)))

-- FIRING 3 (batch 2 families): a bare length check on an enumeration cannot see an item
-- overwritten by another; declared against the list family it MUST be reported.
bareLengthCaught : IO TestResult
bareLengthCaught =
  let ref = [Fin 1, Fin 2, Fin 3]
      s = MkSpecimens (\xs => length xs == 3) ref (==) listMutators
            (map mutantName (filter (\m => mutantValue m /= ref) (listMutators ref))) "literal three-element list"
  in expect "a bare length payload must be caught naming the overwrite"
       (failedWith "overwrite-last-with-first") (runSpecimens s ref)

-- Each control carries its own real fixture pair: silence is a sound declaration, firing is
-- the planted fault, both executed above.
makeControl : String -> String -> IO TestResult -> UnprovenTest
makeControl name defect act =
  let source = OnDisk "tests/SpecimenTests/Controls.idr"
      pair = MkFixturePair
               (MkSilenceFixture source "a sound Specimens declaration (silencePasses)")
               (MkFiringFixture source defect)
      meta = classifyUnproven (MkTestId "SpecimenTests.Controls" name 0)
               ("Generated-fixture machinery: " ++ name) (Fixtures pair)
      located = { category := Just ReflexiveTest, aspect := Just Dependability } meta
  in MkUnprovenTest located act

public export
allSpecimenTests : List UnprovenTest
allSpecimenTests =
  [ makeControl "specimens-sound-declaration-passes"        "weak payload (silent on right-projection), run alongside the sound declaration" silencePasses
  , makeControl "specimens-weak-payload-caught"             "payload silent on a declared mutation" weakPayloadCaught
  , makeControl "specimens-harness-fault-detected"          "reference violates the payload" harnessFault
  , makeControl "specimens-subject-failure-distinguished"   "subject violates the payload" subjectFailure
  , makeControl "specimens-vacuous-class-is-void"           "empty fault model" vacuousClass
  , makeControl "specimens-unknown-mutation-is-void"        "class names a missing mutation" unknownMutation
  , makeControl "specimens-equivalent-mutation-is-void"     "class names an equivalent mutation" equivalentMutation
  , makeControl "specimens-residue-is-listed"               "narrow class leaves residue" residueListed
  , makeControl "specimens-kill-rate-discriminates"         "weak battery under 80%" killRateDiscriminates
  , makeControl "specimens-bare-length-payload-caught"      "payload checks length only; an item is overwritten" bareLengthCaught
  ]
