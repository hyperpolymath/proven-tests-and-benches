-- SPDX-License-Identifier: MPL-2.0
--
-- Copyright (c) 2026 Jonathan D.A. Jewell (hyperpolymath) <jonathan.jewell@open.ac.uk>
--

module ProvenTests.Cells

import ProvenTests.Types
import ProvenTests.Classification
import ProvenTests.Taxonomy
import ProvenTests.Zigzag
import ProvenTests.Tropical
import ProvenTests.Mutate
import ProvenTests.Baton
import ProvenTests.E2E
import ProvenTests.Coverage
import ProvenTests.Report
import ProvenTests.TypeSafe.Tropical
import ProvenTests.TypeSafe.Epistemic
import ProvenTests.TypeSafe.Choreographic
import ProvenTests.TypeSafe.Dependent
import ProvenTests.TypeSafe.Effects
import ProvenTests.TypeSafe.Decorative
import ProvenTests.TypeSafe.Ceremonial
import ProvenTests.TypeSafe.Dyadic
import ProvenTests.TypeSafe.Bridge
import ProvenTests.Meta
import Data.List1
import Data.List
import System.Clock

%default total

-- =============================================================================
-- LATTICE CELLS — self-deriving coverage
-- =============================================================================
-- Each CellTest binds a real test to a typed ZigzagCoord. Coverage is DERIVED
-- from running these: a cell counts as covered only if its test actually runs
-- and passes (see ProvenTests.Coverage + the runner). So a `#` on the map can
-- never be a hand-written claim — it requires a real, executed, passing test.

public export
record CellTest where
  constructor MkCellTest
  coord : ZigzagCoord
  meta  : TestMetadata
  run   : IO TestResult

toRes : Bool -> TestResult
toRes True  = Passed
toRes False = Failed "cell assertion was false"

-- Record the coordinate on the metadata so each result prints its {cat/aspect}.
withCoord : ZigzagCoord -> TestMetadata -> TestMetadata
withCoord (MkCoord _ _ cat asp) m =
  { category := Just cat, aspect := Just asp } m

mkId : String -> TestId
mkId name = MkTestId "ProvenTests.Cells" name 0

cert : String -> TypeSafetyCertificate
cert name = typeSafetyCert 6 "Idris2" "ProvenTests.Cells" [name]

-- Cell helpers construct pre-doctrine tests: no silence/firing fixture pair
-- exists, and the debt is declared rather than hidden (DEBT.adoc
-- B2-LEGACY-SUITE; this register may only shrink).
cellDebt : FixtureObligation
cellDebt = FixtureDebt "B2-LEGACY-SUITE: pre-doctrine cell helper, no fixture pair"

-- Obligation for classification specimens: metadata constructed as reflexive
-- test DATA (fed to isUnproven & co.), never run as a test itself, so no
-- runtime firing fixture can exist for it.
specimen : FixtureObligation
specimen = CannotFailByDesign "classification specimen: reflexive test data exercising the classifiers, never executed as a test"

-- A cell with REAL fixtures (docs/TEST-DOCTRINE.adoc). The silence fixture is an
-- independent reference implementation; the firing fixtures are the generated
-- mutants of that reference (ProvenTests.Mutate). Both are EXECUTED on every run, so
-- there is no way to claim a pair without running it, and the cell fails with a
-- named fault if the harness fires in silence or the payload is silent on a mutant
-- of its declared class. FixtureDebt is not available to these helpers.
fixturesOf : Specimens a -> FixtureObligation
fixturesOf s =
  Fixtures (MkFixturePair
    (MkSilenceFixture (RuntimeConstructed "independent reference implementation") (referenceNote s))
    (MkFiringFixture  (RuntimeConstructed "generated mutants of the reference") (classText s)))

-- Provisionally-Proven cell with real, generated fixtures.
pcf : ZigzagCoord -> String -> Specimens a -> a -> CellTest
pcf co name s subject =
  MkCellTest co
    (withCoord co (classifyProvisionallyProven (mkId name) name provenTestsFrameworkProof (cert name) (fixturesOf s)))
    (pure (runSpecimens s subject))

-- Unproven cell driven by an IO action, with explicitly stated real fixtures.
uioc : ZigzagCoord -> String -> FixtureObligation -> IO TestResult -> CellTest
uioc co name fx act =
  MkCellTest co (withCoord co (classifyUnproven (mkId name) name fx)) act

-- Unproven (smoke-strength) cell with real, generated fixtures.
ucf : ZigzagCoord -> String -> Specimens a -> a -> CellTest
ucf co name s subject =
  MkCellTest co (withCoord co (classifyUnproven (mkId name) name (fixturesOf s)))
    (pure (runSpecimens s subject))

-- Independent reference implementations (silence fixtures). Each is written from the
-- specification, not from the subject's definition, so a subject defect cannot
-- hide in the reference.
refOplus : BinOp
refOplus = \a, b => case (a, b) of
                      (PosInf, y)    => y
                      (x, PosInf)    => x
                      (Fin x, Fin y) => if x <= y then Fin x else Fin y

refOtimes : BinOp
refOtimes = \a, b => case (a, b) of
                       (Fin x, Fin y) => Fin (x + y)
                       _              => PosInf

refLte : LeOp
refLte = \a, b => case (a, b) of
                     (_, PosInf)    => True
                     (PosInf, Fin _) => False
                     (Fin x, Fin y) => x <= y

refCheapest : CostPick
refCheapest = \(x ::: xs) => foldr (\a, acc => case (a, acc) of
                                              (PosInf, y)    => y
                                              (x', PosInf)   => x'
                                              (Fin p, Fin q) => if p <= q then Fin p else Fin q) x xs

refMinN : NatOp
refMinN = \a, b => if a <= b then a else b

-- Every non-equivalent mutation: the declared class "the whole family".
wholeFamily : Mutators a -> (a -> a -> Bool) -> a -> List String
wholeFamily ms eqv r = [ mutantName m | m <- ms r, not (eqv r (mutantValue m)) ]

-- Provisionally-Proven cell from a pure boolean check.
pc : ZigzagCoord -> String -> Bool -> CellTest
pc co name b =
  MkCellTest co
    (withCoord co (classifyProvisionallyProven (mkId name) name provenTestsFrameworkProof (cert name) cellDebt))
    (pure (toRes b))

-- Unproven (smoke-strength) cell from a pure boolean check.
uc : ZigzagCoord -> String -> Bool -> CellTest
uc co name b =
  MkCellTest co (withCoord co (classifyUnproven (mkId name) name cellDebt)) (pure (toRes b))

-- Provisionally-Proven cell driven by an IO action (e.g. an end-to-end run).
ioc : ZigzagCoord -> String -> IO TestResult -> CellTest
ioc co name act =
  MkCellTest co
    (withCoord co (classifyProvisionallyProven (mkId name) name provenTestsFrameworkProof (cert name) cellDebt))
    act

-- Actually-Proven cell: a machine-checked proof ladder + a runtime spot-check.
ac : ZigzagCoord -> String -> List1 Witnessed -> Bool -> CellTest
ac co name ladder b =
  MkCellTest co
    (withCoord co (classifyActuallyProven (mkId name) name ladder
       (designProof name "total, machine-checked Idris2 proofs" [] [])
       (cert name) cellDebt))
    (pure (toRes b))

-- coordinate sugar
K : CoPhase -> Actor -> TestCategory -> TestAspect -> ZigzagCoord
K = MkCoord

-- proof ladder for the tropical laws (cited from ProvenTests.Tropical)
tropFile : Maybe String
tropFile = Just "src/ProvenTests/Tropical.idr"

--/ The rungs citing four min-plus laws, each checked against its full statement.
tropLadder : List1 Witnessed
tropLadder =
  rung "min-plus (+) commutative" tropFile Nothing `{oplusComm}
    ((a, b : ExtNat) -> oplus a b = oplus b a)
    ::: [ rung "(+) associative" tropFile Nothing `{oplusAssoc}
            ((a, b, c : ExtNat) -> oplus a (oplus b c) = oplus (oplus a b) c)
        , rung "(+) idempotent" tropFile Nothing `{oplusIdem}
            ((a : ExtNat) -> oplus a a = a)
        , rung "(*) commutative" tropFile Nothing `{otimesComm}
            ((a, b : ExtNat) -> otimes a b = otimes b a) ]

-- proof ladder for the framework's own meta-theorems (cited from ProvenTests.Meta)
metaFile : Maybe String
metaFile = Just "src/ProvenTests/Meta.idr"

--/ The rungs citing the framework's own meta-theorems in ProvenTests.Meta.
metaLadder : List1 Witnessed
metaLadder =
  rung "statusOf reports Actually-Proven evidence as Actually-Proven" metaFile Nothing `{statusOfActual}
    ((e : ActualEvidence) -> statusOf (PActuallyProven e) = ActuallyProven)
    ::: [ rung "a failed cell contributes no coverage" metaFile Nothing `{coveredFromExcludesFailure}
            ((co : ZigzagCoord) -> (m : TestMetadata) -> (msg : String) -> coveredFrom [(co, m, Failed msg)] = [])
        , rung "a passed cell contributes exactly its coord" metaFile Nothing `{coveredFromIncludesPass}
            ((co : ZigzagCoord) -> (m : TestMetadata) -> coveredFrom [(co, m, Passed)] = [co])
        , rung "empty coverage covers no cell" metaFile Nothing `{emptyCoverageIsEmpty}
            ((c : TestCategory) -> (a : TestAspect) -> cellCoveredBy [] c a = False) ]

-- A timed reproducibility/performance workload: fold ⊕/⊗ over a range, twice.
tropWorkload : Nat -> ExtNat
tropWorkload n = foldl (\acc, k => oplus acc (otimes (Fin k) (Fin 1))) PosInf [1 .. n]

-- Performance cell: measure a workload and assert it completes with the
-- expected result. The aspect is "was it measured", not a flaky wall-clock
-- threshold. Emits the elapsed nanoseconds for observability.
perfCell : IO TestResult
perfCell = do
  start <- clockTime Monotonic
  let r = tropWorkload 2000
  end   <- clockTime Monotonic
  let elapsed = (seconds end * 1000000000 + nanoseconds end)
              - (seconds start * 1000000000 + nanoseconds start)
  putStrLn ("  [perf] tropWorkload 2000 = " ++ show r ++ " in " ++ show elapsed ++ " ns")
  -- ⊕ is min and ⊗(Fin k)(Fin 1) = Fin (k+1), so the fold's minimum is at k=1.
  pure (if r == Fin 2 then Passed
        else Failed "perf workload produced the wrong result")

-- The deterministic battery, parameterised by workload size. Every predicate
-- here is INVARIANT in `n` for n >= 1: ⊕ is min and ⊗ (Fin k) (Fin 1) =
-- Fin (k+1), so the fold's minimum sits at k = 1 whatever the upper bound.
batteryAt : Nat -> List Bool
batteryAt n =
  [ runTropicalTests
  , runDyadicTests
  , tropWorkload n == Fin 2
  , oplus (Fin 3) (Fin 7) == Fin 3
  ]

-- Force a Bool through IO by matching on it, so a run cannot be left as an
-- unevaluated thunk and silently shared with the other run.
forceBool : Bool -> IO Bool
forceBool True  = pure True
forceBool False = pure False

-- Reproducibility cell: two genuinely independent executions of the battery,
-- asserting their result vectors agree.
--
-- NOTE (2026-08-07): the previous version bound `run1 = battery` and
-- `run2 = battery` — two names for ONE pure `List Bool`. `run1 == run2` was
-- therefore reflexivity, true by construction in a pure language, and the
-- `Failed` branch was unreachable. This is the sole cell covering the
-- Reproducibility aspect, so STATE.a2ml's `aspect-columns-nonempty = "14 / 14"`
-- rested entirely on a cell that could not fail; TEST-NEEDS.md recorded the
-- true figure as 13 / 14.
--
-- The two runs now differ in workload size. Because every predicate is
-- invariant in that size, agreement is a real property rather than an identity
-- — and because the expressions differ, the two executions cannot be collapsed
-- into a single shared thunk. Verified to fail on injected non-determinism.
reproCell : IO TestResult
reproCell = do
  run1 <- traverse forceBool (batteryAt 500)
  run2 <- traverse forceBool (batteryAt 977)
  pure (if run1 == run2 then Passed
        else Failed "reproducibility: two independent runs of the battery disagreed")

-- sample inputs for the property / fuzz cells
extPairs : List (ExtNat, ExtNat)
extPairs = [(Fin 0, Fin 3), (Fin 5, Fin 5), (Fin 2, PosInf), (PosInf, Fin 7), (Fin 9, Fin 1)]

extVals : List ExtNat
extVals = [Fin 0, Fin 3, Fin 7, PosInf]

natPairs : List (Nat, Nat)
natPairs = [(0,3),(5,5),(2,8),(9,1),(4,4)]

finPairs : List (ExtNat, ExtNat)
finPairs = [(Fin 1, Fin 4), (Fin 6, Fin 2), (Fin 3, Fin 3)]

-- The whole battery of ⊕ assertions the cells above make, as one payload.
batteryOplus : BinOp -> Bool
batteryOplus op =
     op PosInf (Fin 1) == Fin 1 && op (Fin 1) PosInf == Fin 1
  && op (Fin 10) PosInf == Fin 10 && op PosInf (Fin 10) == Fin 10
  && op (Fin 2) (Fin 5) == Fin 2 && op (Fin 5) (Fin 2) == Fin 2
  && all (\(a,b) => refLte a b == (op a b == a)) finPairs
  && all (\(a,b) => op a b == op b a) extPairs
  && all (\a => op a a == a) extVals

-- The old "mutation" cell's single hand-written assertion: the weak battery.
weakBatteryOplus : BinOp -> Bool
weakBatteryOplus op = op (Fin 5) (Fin 2) /= Fin 5

mutationSpec : (BinOp -> Bool) -> Specimens BinOp
mutationSpec p =
  MkSpecimens p refOplus sameBinOp binOpMutators (wholeFamily binOpMutators sameBinOp refOplus)
              "the battery of min assertions"

-- A real MUTATION test (taxonomy: generated mutants and a kill rate over 80%). The
-- payload is the battery; the subject is its kill rate against every non-equivalent
-- generated mutant of the reference. The firing fixture is a battery that is too
-- weak: it must score under 80%, which proves the measurement can fail.
mutationCell : IO TestResult
mutationCell =
  let strong = score (mutationSpec batteryOplus)
      weak   = score (mutationSpec weakBatteryOplus)
  in pure $
       if not (batteryOplus refOplus) then Failed "harness fault: the battery fires on the reference"
       else if not (batteryOplus oplus) then Failed "subject violates the battery"
       else if not (killRateOver 80 strong)
         then Failed ("kill rate under 80%; survivors " ++ show (survived strong))
       else if killRateOver 80 weak
         then Failed "the measurement cannot fail: a one-assertion battery reached 80%"
       else Passed

mutationFixtures : FixtureObligation
mutationFixtures =
  Fixtures (MkFixturePair
    (MkSilenceFixture (RuntimeConstructed "the full battery on the independent reference")
                      "kills every non-equivalent generated mutant of min")
    (MkFiringFixture  (RuntimeConstructed "a one-assertion battery")
                      "a battery killing at most one mutant of five must score under 80%"))

-- =============================================================================
-- BATCH 2: the pure checks (enumerations, labels, predicates, classifiers, counts)
-- =============================================================================
-- Every definition here is a reference (an independent restatement, written from the
-- specification) or a sample domain. A domain is part of the declared fault model: a
-- mutation that no sampled input can tell from the reference is excluded as
-- equivalent, so the domains are chosen to contain the inputs the defects live at.

refCats : List TestCategory
refCats = [ UnitTest, PointToPoint, EndToEnd, BuildTest, ExecutionRuntime, ReflexiveTest
          , LifecycleTest, SmokeTest, PropertyBasedTest, MutationTest, FuzzTest
          , ContractInvariantTest, RegressionTest, ChaosResilienceTest, CompatibilityTest
          , ProofRegressionTest, TypeSafeTest ]

refAspects : List TestAspect
refAspects = [ Dependability, Security, Usability, Interoperability, Safety, Performance
             , Functionality, Versability, Accessibility, Maintainability, Privacy
             , Observability, Reproducibility, Portability ]

refLevels : List KategoriaLevel
refLevels = [L1, L2, L3, L4, L5, L6, L7, L8, L9, L10, L11, L12]

-- build-taxonomy-cardinality: 17 categories and 14 aspects, each exactly once. A bare
-- length check cannot see an item overwritten by another (same length), so the payload
-- also demands distinctness.
sameTax : (List TestCategory, List TestAspect) -> (List TestCategory, List TestAspect) -> Bool
sameTax (c, a) (c', a') = c == c' && a == a'

taxPair : Specimens (List TestCategory, List TestAspect)
taxPair =
  let same = sameTax
      ref  = (refCats, refAspects)
      ms   = pairMutators listMutators listMutators
  in MkSpecimens
       (\(c, a) => length c == 17 && length a == 14 && distinctBy id c && distinctBy id a)
       ref same ms (wholeFamily ms same ref)
       "literal list of the 17 categories and the 14 aspects"

-- build-aspect-labels-nonempty / smoke-show-nonempty: every label is non-empty AND
-- distinct (a constant non-empty label would otherwise pass).
aspectLabels : Specimens (TestAspect -> String)
aspectLabels =
  let ref = \a => show (length (takeWhile (/= a) refAspects))
      same = sameLabelsOn refAspects
      ms = labelMutators (==) refAspects
  in MkSpecimens (\f => all (\a => f a /= "") refAspects && distinctBy f refAspects)
       ref same ms (filter (/= "garble-first") (wholeFamily ms same ref))
       "label = position in the literal aspect list (independent of Show); garbled-but-non-empty content is residue: the cell claims non-empty and distinct only"

categoryLabels : Specimens (TestCategory -> String)
categoryLabels =
  let ref = \c => show (length (takeWhile (/= c) refCats))
      same = sameLabelsOn refCats
      ms = labelMutators (==) refCats
  in MkSpecimens (\f => all (\c => f c /= "") refCats && distinctBy f refCats)
       ref same ms (filter (/= "garble-first") (wholeFamily ms same ref))
       "label = position in the literal category list (independent of Show); garbled-but-non-empty content is residue: the cell claims non-empty and distinct only"

-- compat-show-roundtrip: decimal digits for finite values, "inf" for infinity.
showDom : List ExtNat
showDom = [Fin 0, Fin 7, Fin 42, PosInf]

refExtLabel : ExtNat -> String
refExtLabel PosInf = "inf"
refExtLabel (Fin 0) = "0"
refExtLabel (Fin 7) = "7"
refExtLabel (Fin 42) = "42"
refExtLabel (Fin _) = "other"

extShow : Specimens (ExtNat -> String)
extShow =
  let ref = refExtLabel
      same = sameLabelsOn showDom
      ms = labelMutators (==) showDom
  in MkSpecimens
       (\f => f (Fin 0) == "0" && f (Fin 7) == "7" && f (Fin 42) == "42" && f PosInf == "inf")
       ref same ms (wholeFamily ms same ref)
       "table of the four sampled values (independent of Show); garbled-but-non-empty content is residue: the cell claims non-empty and distinct only"


-- compat-kategoria-levels: twelve distinct levels.
levelList : Specimens (List KategoriaLevel)
levelList =
  let same = sameListBy show
  in MkSpecimens (\ls => length ls == 12 && distinctBy show ls)
       refLevels same listMutators (wholeFamily listMutators same refLevels)
       "literal L1..L12"

-- Ceremony predicates over a sample domain chosen to contain each failure position.
stepKey : CeremonyStep -> String
stepKey (Initiate s)     = "I:" ++ s
stepKey (Authenticate s) = "A:" ++ s
stepKey (Validate s)     = "V:" ++ s
stepKey (Confirm s)      = "C:" ++ s
stepKey (Complete s)     = "D:" ++ s

eqCeremony : Ceremony -> Ceremony -> Bool
eqCeremony (MkCeremony a) (MkCeremony b) = map stepKey a == map stepKey b

ceremonyDom : List Ceremony
ceremonyDom =
  [ validCeremony
  , invalidCeremony
  , MkCeremony []
  , MkCeremony [Complete "a", Initiate "b"]
  , MkCeremony [Initiate "a", Complete "b"]
  , MkCeremony [Initiate "a", Authenticate "b", Validate "c", Confirm "d"]
  , MkCeremony [Initiate "a", Validate "c", Authenticate "b", Confirm "d", Complete "e"]
  ]

ceremonyPred : Mutators (Ceremony -> Bool)
ceremonyPred = predMutators eqCeremony ceremonyDom

refStarts : Ceremony -> Bool
refStarts (MkCeremony (Initiate _ :: _)) = True
refStarts _                              = False

refEnds : Ceremony -> Bool
refEnds (MkCeremony ss) = case reverse ss of
                            (Complete _ :: _) => True
                            _                 => False

stepRank : CeremonyStep -> Nat
stepRank (Initiate _)     = 0
stepRank (Authenticate _) = 1
stepRank (Validate _)     = 2
stepRank (Confirm _)      = 3
stepRank (Complete _)     = 4

refOrder : Ceremony -> Bool
refOrder (MkCeremony ss) = map stepRank ss == [0, 1, 2, 3, 4]

sameBounds : (Ceremony -> Bool, Ceremony -> Bool) -> (Ceremony -> Bool, Ceremony -> Bool) -> Bool
sameBounds (s, e) (s', e') = agreeOn ceremonyDom s s' && agreeOn ceremonyDom e e'

ceremonyBounds : Specimens (Ceremony -> Bool, Ceremony -> Bool)
ceremonyBounds =
  let ms = pairMutators ceremonyPred ceremonyPred
      same = sameBounds
      ref = (refStarts, refEnds)
  in MkSpecimens
       (\(s, e) => map s ceremonyDom == [True, False, False, False, True, True, True]
                && map e ceremonyDom == [True, False, False, False, True, False, True])
       ref same ms (wholeFamily ms same ref)
       "independent starts/ends predicates; seven sampled ceremonies"

ceremonyOrder : Specimens (Ceremony -> Bool)
ceremonyOrder =
  let same = agreeOn ceremonyDom
  in MkSpecimens
       (\f => map f ceremonyDom == [True, False, False, False, False, False, False])
       refOrder same ceremonyPred (wholeFamily ceremonyPred same refOrder)
       "rank list [0,1,2,3,4]; seven sampled ceremonies"

-- contract-effect-state: State requires Read and Write.
effDom : List EffectStack
effDom = [ [], [Pure], [Read, Write], [State, Read, Write], [State], [State, Read]
         , [State, Write], [Read, State, Write], [State, Exception] ]

effectState : Specimens (EffectStack -> Bool)
effectState =
  let ms = predMutators (==) effDom
      same = agreeOn effDom
      ref = \xs => case (elem State xs, elem Read xs, elem Write xs) of
                     (True, False, _) => False
                     (True, _, False) => False
                     _                => True
  in MkSpecimens
       (\f => map f effDom == [True, True, True, True, False, False, False, True, False])
       ref same ms (wholeFamily ms same ref)
       "case split on (State, Read, Write) membership; nine sampled stacks"

-- contract-baton-routing: route by tropical cost, carrying the winner's provenance.
-- The provenances differ (Unproven vs Provisionally-Proven), so a router that picks the
-- right cost but carries the other Baton's evidence is observable.
batonCoord : ZigzagCoord
batonCoord = MkCoord CoEvaluation Collective EndToEnd Dependability

bCheap, bDear, bInf : BatonSpec
bCheap = MkBatonSpec batonCoord PUnproven (Fin 2)
bDear  = MkBatonSpec batonCoord (provenance provenTestsMetadata) (Fin 9)
bInf   = MkBatonSpec batonCoord PUnproven PosInf

batonSample : List BatonSpec
batonSample = [bCheap, bDear, bInf]

BatonRoute : Type
BatonRoute = BatonSpec -> BatonSpec -> BatonSpec

batonMutators : Mutators BatonRoute
batonMutators f =
  [ MkMutant "swap-arguments" (\x, y => f y x)
  , MkMutant "left-projection" (\x, _ => x)
  , MkMutant "right-projection" (\_, y => y)
  , MkMutant "pick-dearer" (\x, y => if lteEN (cost x) (cost y) then y else x)
  , MkMutant "cost-of-cheaper-provenance-of-other"
      (\x, y => let r = f x y
                    o = if cost r == cost x then y else x
                in { provenance := provenance o } r)
  ]

sameRoute : BatonRoute -> BatonRoute -> Bool
sameRoute f g = all (\(x, y) => cost (f x y) == cost (g x y)
                              && batonStatus (f x y) == batonStatus (g x y))
                    [ (x, y) | x <- batonSample, y <- batonSample ]

refRoute : BatonRoute
refRoute = \x, y => case (cost x, cost y) of
                      (PosInf, _)    => y
                      (_, PosInf)    => x
                      (Fin a, Fin b) => if a <= b then x else y

batonRouting : Specimens BatonRoute
batonRouting =
  MkSpecimens
    (\f => cost (f bCheap bDear) == Fin 2 && batonStatus (f bCheap bDear) == Unproven
        && cost (f bDear bCheap) == Fin 2 && batonStatus (f bDear bCheap) == Unproven
        && cost (f bInf bDear) == Fin 9 && batonStatus (f bInf bDear) == batonStatus bDear
        && cost (f bDear bInf) == Fin 9 && batonStatus (f bDear bInf) == batonStatus bDear)
    refRoute sameRoute batonMutators (wholeFamily batonMutators sameRoute refRoute)
    "case split on the two costs; three sampled Batons with two provenances"

-- Classifier cells. The subject is the metadata the classifier produces. The mutants are
-- the same test classified as each OTHER status, so the payload must say "exactly this
-- status", not merely "is this status".
unpM, provM, actM : TestMetadata
unpM  = classifyUnproven (mkId "x") "x" specimen
provM = classifyProvisionallyProven (mkId "x") "x" provenTestsFrameworkProof (cert "x") specimen
actM  = classifyActuallyProven (mkId "x") "x" metaLadder (designProof "x" "y" [] []) (cert "x") specimen

statusMutators : Mutators TestMetadata
statusMutators _ =
  [ MkMutant "classified-as-unproven" unpM
  , MkMutant "classified-as-provisional" provM
  , MkMutant "classified-as-actual" actM ]

sameStatus : TestMetadata -> TestMetadata -> Bool
sameStatus a b = getProvenStatus a == getProvenStatus b

exactlyUnproven, exactlyProvisional, exactlyActual : TestMetadata -> Bool
exactlyUnproven m    = isUnproven m && not (isProvisionallyProven m) && not (isActuallyProven m)
exactlyProvisional m = isProvisionallyProven m && not (isUnproven m) && not (isActuallyProven m)
exactlyActual m      = isActuallyProven m && not (isUnproven m) && not (isProvisionallyProven m)

refUnp, refProv, refAct : TestMetadata
refUnp  = MkTestMetadata (mkId "ref") "ref" Nothing Nothing Nothing specimen PUnproven
refProv = MkTestMetadata (mkId "ref") "ref" Nothing Nothing Nothing specimen
            (PProvisionallyProven (MkProvisionalEvidence provenTestsFrameworkProof (cert "ref")))
refAct  = MkTestMetadata (mkId "ref") "ref" Nothing Nothing Nothing specimen
            (PActuallyProven (MkActualEvidence metaLadder (designProof "ref" "y" [] []) (cert "ref")))

classifierSpec : (TestMetadata -> Bool) -> TestMetadata -> String -> Specimens TestMetadata
classifierSpec p ref note =
  MkSpecimens p ref sameStatus statusMutators (wholeFamily statusMutators sameStatus ref) note

-- Counts over lists. Domains contain a repeat (raw length != distinct count) and a
-- same-cell-different-phase pair (coverage is per category x aspect, not per coordinate).
cA, cA2, cB : ZigzagCoord
cA  = MkCoord CoEvaluation Thing UnitTest Safety
cA2 = MkCoord CoDesign Collective UnitTest Safety
cB  = MkCoord CoEvaluation Thing FuzzTest Privacy

coverageDom : List (List ZigzagCoord)
coverageDom = [[], [cA], [cA, cA], [cA, cA2], [cA, cB]]

coverageCount : Specimens (List ZigzagCoord -> Nat)
coverageCount =
  let same = sameMeasureOn coverageDom
      ref = \xs => length (nub (map (\(MkCoord _ _ c a) => (c, a)) xs))
  in MkSpecimens (\f => map f coverageDom == [0, 1, 1, 1, 2])
       ref same measureMutators (wholeFamily measureMutators same ref)
       "count of distinct (category, aspect) pairs"

reportOf : TestMetadata -> TestReport
reportOf m = MkTestReport m Passed "t" Nothing

reportDom : List (List TestReport)
reportDom = [[], [reportOf unpM], [reportOf unpM, reportOf provM, reportOf actM], [reportOf unpM, reportOf unpM]]

reportTotal : Specimens (List TestReport -> Nat)
reportTotal =
  let same = sameMeasureOn reportDom
  in MkSpecimens (\f => map f reportDom == [0, 1, 3, 2])
       length same measureMutators (wholeFamily measureMutators same length)
       "number of reports"

-- =============================================================================
-- THE CELLS
-- =============================================================================

public export
cellTests : List CellTest
cellTests =
  [ -- existing tests, now bound to coordinates
    ioc (K CoImplementation Collective EndToEnd Dependability) "e2e-framework-pipeline" runE2ETest
  , ac  (K CoDevelopment Thing ProofRegressionTest Dependability) "tropical-semiring-laws" tropLadder tropicalLawsHold
  , pcf (K CoEvaluation Collective ReflexiveTest Maintainability) "self-classification"
        (classifierSpec exactlyProvisional refProv "MkTestMetadata built directly with PProvisionallyProven")
        provenTestsMetadata
    -- the nine type-safe category suites, one aspect each
  , pc  (K CoDevelopment Thing TypeSafeTest Functionality)    "typesafe-tropical"      runTropicalTests
  , pc  (K CoDesign Collective TypeSafeTest Privacy)          "typesafe-epistemic"     runEpistemicTests
  , pc  (K CoDesign Collective TypeSafeTest Interoperability) "typesafe-choreographic" runChoreographicTests
  , pc  (K CoDevelopment Thing TypeSafeTest Safety)          "typesafe-dependent"     runDependentTests
  , pc  (K CoDevelopment Thing TypeSafeTest Security)        "typesafe-effects"       runEffectsTests
  , pc  (K CoDevelopment Human TypeSafeTest Maintainability) "typesafe-decorative"    runDecorativeTests
  , pc  (K CoImplementation Collective TypeSafeTest Observability) "typesafe-ceremonial" runCeremonialTests
  , pc  (K CoDevelopment Thing TypeSafeTest Dependability)   "typesafe-dyadic"        runDyadicTests
  , pc  (K CoDesign Collective TypeSafeTest Versability)     "typesafe-bridge"        allBridgeTestsPass
    -- new cells filling the other categories
  , pcf (K CoDevelopment Thing UnitTest Functionality) "unit-tropical-ops"
        (MkSpecimens
           (\(p, t) => p (Fin 2) (Fin 5) == Fin 2 && p (Fin 5) (Fin 2) == Fin 2
                    && t (Fin 2) (Fin 5) == Fin 7 && t PosInf (Fin 1) == PosInf)
           (refOplus, refOtimes) sameBinOpPair binOpPairMutators
           (wholeFamily binOpPairMutators sameBinOpPair (refOplus, refOtimes))
           "independent min-plus operations written from the specification")
        (oplus, otimes)
  , pcf (K CoImplementation Collective PointToPoint Interoperability) "p2p-lte-oplus-agree"
        (MkSpecimens
           (\(le, op) => all (\(a,b) => le a b == (op a b == a)) finPairs)
           (refLte, refOplus)
           (\(l1, o1), (l2, o2) => sameLeOp l1 l2 && sameBinOp o1 o2)
           (pairMutators leMutators binOpMutators)
           (wholeFamily (pairMutators leMutators binOpMutators)
                        (\(l1, o1), (l2, o2) => sameLeOp l1 l2 && sameBinOp o1 o2) (refLte, refOplus))
           "the order and min, each independently specified: they must agree")
        (lteEN, oplus)
  , pcf (K CoImplementation Thing BuildTest Maintainability) "build-taxonomy-cardinality"
        taxPair
        (allTestCategories, allTestAspects)
  , ucf (K CoImplementation Thing BuildTest Accessibility) "build-aspect-labels-nonempty"
        aspectLabels
        (the (TestAspect -> String) show)
  , pcf (K CoEvaluation Thing ExecutionRuntime Functionality) "exec-cheapest"
        (MkSpecimens
           (\pick => pick (Fin 9 ::: [Fin 4, Fin 1, Fin 7]) == Fin 1
                  && pick (Fin 1 ::: [Fin 4, Fin 9]) == Fin 1
                  && pick (Fin 9 ::: [Fin 4, Fin 1]) == Fin 1)
           refCheapest samePick pickMutators (wholeFamily pickMutators samePick refCheapest)
           "an independent cheapest-of-a-list; the subject is `cheapest` itself")
        cheapest
  , pcf (K CoEvaluation Collective LifecycleTest Observability) "lifecycle-ceremony-bounds"
        ceremonyBounds
        (ceremonyStartsProperly, ceremonyEndsProperly)
  , pcf (K CoEvaluation Collective LifecycleTest Functionality) "lifecycle-ceremony-order"
        ceremonyOrder
        ceremonyHasRequiredOrder
  , ucf (K CoEvaluation Human SmokeTest Functionality) "smoke-oplus-identity"
        (MkSpecimens
           (\op => op PosInf (Fin 1) == Fin 1 && op (Fin 1) PosInf == Fin 1)
           refOplus sameBinOp binOpMutators (wholeFamily binOpMutators sameBinOp refOplus)
           "independent min; PosInf is the identity on both sides")
        oplus
  , ucf (K CoEvaluation Human SmokeTest Usability) "smoke-show-nonempty"
        categoryLabels
        (the (TestCategory -> String) show)
    -- ── THIN CELLS ────────────────────────────────────────────────────────
    -- The five cells below are honest small assertions wearing category labels
    -- they do not satisfy. Until 2026-08-07 every one used `pc`, stamping it
    -- ProvisionallyProven with a TypeSafetyCertificate at Kategoria level 6 —
    -- an evidence claim a fixed five-element vector cannot support. They are
    -- now `uc` (Unproven), so the run report prints them as [Unproven] and the
    -- tier stops overstating them, and each name says what it actually does.
    --
    -- What the taxonomy requires, and none of these has:
    --   Property-based  generator + shrinker + committed regression corpus
    --   Mutation        generated mutants + a kill rate over 80%
    --   Fuzz            malformed/adversarial input + a crash oracle
    --   Chaos           fault injection: killed services, corrupted data
    --
    -- Building those four properly is scheduled work, not a rename; see
    -- ROADMAP.md item 1 and TEST-NEEDS.md Gap E. The taxonomy's own rule is
    -- that a placeholder is worse than an absence, because it is read as
    -- evidence — and this repository is copied from by the whole estate.
  , ucf (K CoDevelopment Thing PropertyBasedTest Functionality) "prop-fixed-vectors-oplus-comm"
        (MkSpecimens
           (\op => all (\(a,b) => op a b == op b a) extPairs)
           refOplus sameBinOp binOpMutators
           ["left-projection", "right-projection"]
           "independent min; commutative")
        oplus
  , ucf (K CoDevelopment Thing PropertyBasedTest Dependability) "prop-fixed-vectors-oplus-idem"
        (MkSpecimens
           (\op => all (\a => op a a == a) extVals)
           refOplus sameBinOp binOpMutators
           ["constant-PosInf", "constant-zero", "off-by-one"]
           "independent min; idempotent")
        oplus
  , uioc (K CoDevelopment Thing MutationTest Dependability) "mutation-min-battery-kill-rate"
        mutationFixtures mutationCell
  , ucf (K CoDevelopment Thing FuzzTest Safety) "fuzz-fixed-vectors-min-le-operand"
        (MkSpecimens
           (\op => all (\(a,b) => op a b <= a) natPairs)
           refMinN sameNatOp natOpMutators
           ["right-projection", "sum", "maximum"]
           "independent Nat min; never exceeds the first operand")
        minN
  , pcf (K CoDesign Collective ContractInvariantTest Interoperability) "contract-baton-routing"
        batonRouting
        cheaperBaton
  , pcf (K CoDesign Collective ContractInvariantTest Safety) "contract-effect-state"
        effectState
        effectStateImpliesReadWrite
  , pcf (K CoEvaluation Collective RegressionTest Maintainability) "regression-min-identity-is-inf"
        (MkSpecimens
           (\op => op (Fin 10) PosInf == Fin 10 && op PosInf (Fin 10) == Fin 10)
           refOplus sameBinOp binOpMutators (wholeFamily binOpMutators sameBinOp refOplus)
           "independent min; PosInf is the identity on both sides")
        oplus
    -- THIN: evaluates one expression containing PosInf. No fault injection, no
    -- killed process, no resource exhaustion, no partition. See the note above.
  , ucf (K CoEvaluation Thing ChaosResilienceTest Dependability) "chaos-inf-propagation-only"
        (MkSpecimens
           (\pick => pick (PosInf ::: [Fin 3, PosInf, Fin 1]) == Fin 1
                  && pick (Fin 1 ::: [PosInf, Fin 3, PosInf]) == Fin 1)
           refCheapest samePick pickMutators (wholeFamily pickMutators samePick refCheapest)
           "an independent cheapest-of-a-list, with PosInf in either position; the subject is `cheapest`")
        cheapest
  , pcf (K CoImplementation Thing CompatibilityTest Portability) "compat-show-roundtrip"
        extShow
        (the (ExtNat -> String) show)
  , pcf (K CoImplementation Thing CompatibilityTest Versability) "compat-kategoria-levels"
        levelList
        allKategoriaLevels
    -- meta: the framework's own claims, machine-checked + run
  , ac  (K CoEvaluation Thing ReflexiveTest Dependability) "meta-coverage-laws"
        metaLadder metaLemmasSpotCheck
  , ioc (K CoEvaluation Thing ReflexiveTest Observability) "meta-failing-test-detected"
        metaNegativeCell
    -- the two honestly-empty aspects, now filled with real cells
  , ioc (K CoEvaluation Thing ExecutionRuntime Performance) "perf-tropical-workload"
        perfCell
  , ioc (K CoEvaluation Collective RegressionTest Reproducibility) "repro-battery-determinism"
        reproCell
    -- Salvaged from the expand-coverage branch (2026-08-10), with two
    -- corrections recorded in DEBT/TEST-NEEDS: the branch's
    -- `prop-coverage-monotonicity` cell asserted `coveredCatAspect [...] >= 0`
    -- — a Nat is >= 0 BY TYPE, a vacuous cell of exactly the class PR #27
    -- removed — and is deliberately NOT salvaged. Its three `p2p-classify-*`
    -- cells were relabelled Reflexive: a classify->isX round-trip exercises
    -- the framework's own classification machinery (cf. the existing
    -- self-classification cell), not a point-to-point seam.
  , pcf (K CoEvaluation Thing UnitTest Observability) "unit-report-empty"
        reportTotal
        (\rs => totalCount (generateClassificationSummary rs))
  , pcf (K CoEvaluation Thing UnitTest Maintainability) "unit-coverage-empty"
        coverageCount
        coveredCatAspect
  , pcf (K CoEvaluation Thing ReflexiveTest Versability) "reflexive-classify-unproven"
        (classifierSpec exactlyUnproven refUnp "MkTestMetadata built directly with PUnproven")
        (classifyUnproven (mkId "x") "x" specimen)
  , pcf (K CoEvaluation Collective ReflexiveTest Security) "reflexive-classify-provisional"
        (classifierSpec exactlyProvisional refProv "MkTestMetadata built directly with PProvisionallyProven")
        provM
  , pcf (K CoEvaluation Collective ReflexiveTest Safety) "reflexive-classify-actual"
        (classifierSpec exactlyActual refAct "MkTestMetadata built directly with PActuallyProven")
        actM
  ]

--/ Run every cell, returning its coordinate, metadata, and result.
public export
runAllCells : IO (List (ZigzagCoord, TestMetadata, TestResult))
runAllCells = traverse step cellTests
  where
    step : CellTest -> IO (ZigzagCoord, TestMetadata, TestResult)
    step (MkCellTest co m act) = do r <- act; pure (co, m, r)
