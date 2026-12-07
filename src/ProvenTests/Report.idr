-- SPDX-License-Identifier: MPL-2.0
--
-- Copyright (c) 2026 Jonathan D.A. Jewell (hyperpolymath) <jonathan.jewell@open.ac.uk>
--

module ProvenTests.Report

import ProvenTests.Types
import ProvenTests.Classification
import ProvenTests.Taxonomy
import ProvenTests.Framework
import Data.List
import Data.List1
import Data.String

%default total

-- =============================================================================
-- REPORT DATA STRUCTURES
-- =============================================================================

--/ A test execution report
public export
record TestReport where
  constructor MkTestReport
  
  test_metadata : TestMetadata
  result        : TestResult
  timestamp     : String
  duration_ms   : Maybe Nat

--/ A full test suite report
public export
record SuiteReport where
  constructor MkSuiteReport
  
  suite_name  : String
  tests       : List TestReport
  start_time  : String
  end_time    : String
  total_tests : Nat
  passed       : Nat
  failed       : Nat
  errors       : Nat
  skipped      : Nat

--/ Classification summary
public export
record ClassificationSummary where
  constructor MkClassificationSummary
  
  actually_proven     : Nat
  provisionally_proven : Nat
  unproven           : Nat
  totalCount              : Nat

-- =============================================================================
-- REPORT GENERATION
-- =============================================================================

--/ Generate a test report from metadata and result
public export
generateTestReport : TestMetadata -> TestResult -> String -> Maybe Nat -> TestReport
generateTestReport meta result timestamp duration =
  MkTestReport meta result timestamp duration

--/ Count test results as (passed, failed, errors, skipped)
public export
countResults : List TestReport -> (Nat, Nat, Nat, Nat)
countResults reports = foldl countOne (0, 0, 0, 0) reports
  where
    countOne : (Nat, Nat, Nat, Nat) -> TestReport -> (Nat, Nat, Nat, Nat)
    countOne (p, f, e, s) r = case result r of
      Passed => (p + 1, f, e, s)
      Failed _ => (p, f + 1, e, s)
      Error _ => (p, f, e + 1, s)
      Skipped _ => (p, f, e, s + 1)

-- =============================================================================
-- CLASSIFICATION SUMMARY
-- =============================================================================

--/ Generate classification summary from list of reports
public export
generateClassificationSummary : List TestReport -> ClassificationSummary
generateClassificationSummary reports =
  let (act, prov, unprov) = foldl classifyOne (0, 0, 0) reports
  in MkClassificationSummary act prov unprov (act + prov + unprov)
  where
    classifyOne : (Nat, Nat, Nat) -> TestReport -> (Nat, Nat, Nat)
    classifyOne (a, p, u) r = case getProvenStatus (test_metadata r) of
      ActuallyProven => (a + 1, p, u)
      ProvisionallyProven => (a, p + 1, u)
      Unproven => (a, p, u + 1)

-- =============================================================================
-- JSON OUTPUT
-- =============================================================================

--/ Convert a TestReport to a JSON-like string (simplified)
public export
testReportToJSON : TestReport -> String
testReportToJSON (MkTestReport meta result timestamp duration) =
  "{" ++
  "\"test_id\":\"" ++ show (test_id meta) ++ "\"," ++
  "\"status\":\"" ++ show (getProvenStatus meta) ++ "\"," ++
  "\"result\":\"" ++ show result ++ "\"," ++
  "\"timestamp\":\"" ++ timestamp ++ "\"" ++
  (case duration of
     Just d => ",\"duration_ms\":" ++ show d
     Nothing => "") ++
  "}"

--/ Convert a ClassificationSummary to JSON-like string
public export
classificationSummaryToJSON : ClassificationSummary -> String
classificationSummaryToJSON (MkClassificationSummary act prov unprov totalCount) =
  "{" ++
  "\"actually_proven\":" ++ show act ++ "," ++
  "\"provisionally_proven\":" ++ show prov ++ "," ++
  "\"unproven\":" ++ show unprov ++ "," ++
  "\"total\":" ++ show totalCount ++
  "}"

-- =============================================================================
-- MAIN REPORT GENERATOR
-- =============================================================================

--/ Generate a full report from test results
public export
generateFullReport : List TestReport -> String -> String -> SuiteReport
generateFullReport reports start end =
  let (passed, failed, errors, skipped) = countResults reports
      totalCount = length reports
      class_summary = generateClassificationSummary reports
  in MkSuiteReport "Proven-Tests" reports start end totalCount passed failed errors skipped

--/ Print a full report
public export
printReport : SuiteReport -> IO ()
printReport (MkSuiteReport name tests start end totalCount p f e s) = do
  putStrLn ""
  putStrLn "=== PROVEN-TESTS REPORT ==="
  putStrLn ""
  putStrLn ("Suite: " ++ name)
  putStrLn ("Start: " ++ start)
  putStrLn ("End: " ++ end)
  putStrLn ""
  putStrLn "--- Summary ---"
  putStrLn ("Total: " ++ show totalCount)
  putStrLn ("Passed: " ++ show p ++ " ")
  putStrLn ("Failed: " ++ show f ++ " ")
  putStrLn ("Errors: " ++ show e ++ " ")
  putStrLn ("Skipped: " ++ show s)
  
  -- Print classification summary
  let class_sum = generateClassificationSummary tests
  putStrLn ""
  putStrLn "--- Classification ---"
  putStrLn ("Actually-Proven: " ++ show (actually_proven class_sum))
  putStrLn ("Provisionally-Proven: " ++ show (provisionally_proven class_sum))
  putStrLn ("Unproven: " ++ show (unproven class_sum))
  
  putStrLn ""
  putStrLn "=== END REPORT ==="

-- =============================================================================
-- MACHINE-READABLE RUN REPORT (schema_version 2)
-- =============================================================================
-- A stable JSON document describing a run: per-test coordinates, provenance
-- (with proof ladders for Actually-Proven tests), fixture position and result,
-- plus a summary DERIVED from those entries by the same doctrine the downstream
-- validator (`proven-evidence`, integrations/contract/proven-tests) enforces:
--   * FixtureDebt entries are not tests in any ledger — they count toward the
--     provenance tallies only, never toward total/passed/failed/covered cells;
--   * a cell is covered only by a non-debt entry that ran and passed.
-- The framework's own report must be acceptable to that validator: see
-- scripts/test/report-v2-contract.test.sh. Entries are `PlacedTest`s, whose
-- category and aspect are non-optional, so a null coordinate (the schema-v1
-- shape that the v2 validator rejects) cannot be written.
-- Hand-rolled encoder; free-text values are escaped (jesc).

hexDigit : Int -> Char
hexDigit n = if n < 10 then chr (ord '0' + n) else chr (ord 'a' + (n - 10))

--/ JSON string escaping. Every character below U+0020 must be escaped (RFC 8259);
--/ the named short forms are kept, the rest become \u00XX.
export
jesc : String -> String
jesc s = pack (concatMap esc (unpack s))
  where
    esc : Char -> List Char
    esc '"'  = ['\\', '"']
    esc '\\' = ['\\', '\\']
    esc '\n' = ['\\', 'n']
    esc '\r' = ['\\', 'r']
    esc '\t' = ['\\', 't']
    esc c    = if ord c < 32
                 then ['\\', 'u', '0', '0', hexDigit (ord c `div` 16), hexDigit (ord c `mod` 16)]
                 else [c]

jstr : String -> String
jstr s = "\"" ++ jesc s ++ "\""

jnat : Nat -> String
jnat = show

jobj : List (String, String) -> String
jobj kvs = "{" ++ concat (intersperse "," (map (\(k, v) => jstr k ++ ":" ++ v) kvs)) ++ "}"

jarr : List String -> String
jarr xs = "[" ++ concat (intersperse "," xs) ++ "]"

--/ The proof ladder behind a provenance (empty unless Actually-Proven).
ladderOf : Provenance -> List ProofStep
ladderOf (PActuallyProven ev) = map step (forget (proof_ladder ev))
ladderOf _                    = []

--/ A ladder rung in the v2 shape: `statement` (required) and `theorem`.
proofStepJSON : ProofStep -> String
proofStepJSON (MkProofStep desc file line thm) =
  jobj [ ("statement", jstr desc)
       , ("theorem", maybe "null" jstr thm)
       , ("proof_file", maybe "null" jstr file)
       , ("line", maybe "null" jnat line) ]

--/ The v2 provenance tier name (no hyphens).
tierName : ProvenStatus -> String
tierName ActuallyProven       = "ActuallyProven"
tierName ProvisionallyProven  = "ProvisionallyProven"
tierName Unproven             = "Unproven"

certJSON : TypeSafetyCertificate -> String
certJSON c = jobj [ ("kategoria_level", jnat (kategoria_level c))
                  , ("type_system", jstr (type_system c))
                  , ("verified_by", jstr (verified_by c)) ]

--/ Evidence object (or null). Provisionally-Proven must carry both safety
--/ claims; Actually-Proven carries its ladder separately; Unproven has none.
evidenceJSON : Provenance -> String
evidenceJSON (PProvisionallyProven ev) =
  jobj [ ("framework_safety", jobj [ ("framework_name", jstr (framework_name (framework_safety ev)))
                                   , ("type_safety", certJSON (type_safety (framework_safety ev))) ])
       , ("test_safety", certJSON (test_safety ev)) ]
evidenceJSON _ = "null"

sourceJSON : FixtureSource -> String
sourceJSON (OnDisk p)             = jobj [("on_disk", jstr p)]
sourceJSON (RuntimeConstructed h) = jobj [("runtime_constructed", jstr h)]

--/ (obligation tag, extra members) for a fixture obligation.
fixtureMembers : FixtureObligation -> List (String, String)
fixtureMembers (Fixtures (MkFixturePair (MkSilenceFixture ss sd) (MkFiringFixture fs fd))) =
  [ ("fixture_obligation", jstr "Fixtures")
  , ("fixtures", jobj [ ("silence", jobj [("source", sourceJSON ss), ("description", jstr sd)])
                      , ("firing",  jobj [("source", sourceJSON fs), ("defect_class", jstr fd)]) ]) ]
fixtureMembers (CannotFailByDesign r) =
  [ ("fixture_obligation", jstr "CannotFailByDesign"), ("cannot_fail_reason", jstr r) ]
fixtureMembers (FixtureDebt d) =
  [ ("fixture_obligation", jstr "FixtureDebt"), ("fixture_debt_ref", jstr d) ]

--/ A CannotFailByDesign entry ran and passed but cannot fail by construction, so it
--/ covers no cell (the validator, proven-evidence, refuses to count it).
cannotFail : PlacedTest -> Bool
cannotFail p = case fixtures (placed_meta p) of
  CannotFailByDesign _ => True
  _                    => False

isDebt : PlacedTest -> Bool
isDebt p = case fixtures (placed_meta p) of
  FixtureDebt _ => True
  _             => False

resultJSON : TestResult -> String
resultJSON Passed      = jobj [("outcome", jstr "passed")]
resultJSON (Failed m)  = jobj [("outcome", jstr "failed"),  ("message", jstr m)]
resultJSON (Error m)   = jobj [("outcome", jstr "error"),   ("message", jstr m)]
resultJSON (Skipped m) = jobj [("outcome", jstr "skipped"), ("message", jstr m)]

--/ One test entry (schema v2): identity object, REQUIRED coordinates, tier,
--/ ladder, evidence, result and fixture position.
entryJSON : (PlacedTest, TestResult) -> String
entryJSON (MkPlaced m c a, r) =
  let tid = test_id m in
  jobj ([ ("test_id", jobj [ ("module_path", jstr (module_path tid))
                           , ("test_name", jstr (test_name tid))
                           , ("line_number", jnat (line_number tid)) ])
        , ("category", jstr (categoryId c))
        , ("aspect", jstr (show a))
        , ("typesafe_category", maybe "null" (jstr . show) (typesafe_cat m))
        , ("provenance", jstr (tierName (getProvenStatus m)))
        , ("evidence", evidenceJSON (provenance m))
        , ("proof_ladder", jarr (map proofStepJSON (ladderOf (provenance m))))
        , ("result", resultJSON r) ]
        ++ fixtureMembers (fixtures m))

entryPassed : (PlacedTest, TestResult) -> Bool
entryPassed (_, Passed) = True
entryPassed _           = False

isFailed : (PlacedTest, TestResult) -> Bool
isFailed (_, Failed _) = True
isFailed _             = False

isErrored : (PlacedTest, TestResult) -> Bool
isErrored (_, Error _) = True
isErrored _            = False

isSkipped : (PlacedTest, TestResult) -> Bool
isSkipped (_, Skipped _) = True
isSkipped _              = False

tierIs : ProvenStatus -> (PlacedTest, TestResult) -> Bool
tierIs s (p, _) = getProvenStatus (placed_meta p) == s

--/ The distinct (category, aspect) cells covered by entries that passed and are
--/ neither FixtureDebt (not a test) nor CannotFailByDesign (no evidence about the cell).
coveredCellList : List (PlacedTest, TestResult) -> List (TestCategory, TestAspect)
coveredCellList es =
  nub [ (placed_category p, placed_aspect p) | (p, r) <- es, not (isDebt p), not (cannotFail p), entryPassed (p, r) ]

--/ The full run report (schema_version 2). Takes the run entries and the total
--/ number of category x aspect cells (the lattice denominator).
public export
runReportJSON : List (PlacedTest, TestResult) -> Nat -> String
runReportJSON entries totalCells =
  let real    = filter (\e => not (isDebt (fst e))) entries
      covered = length (coveredCellList entries)
  in jobj [ ("schema_version", "2")
          , ("suite", jstr "proven-tests")
          , ("summary", jobj
              [ ("passed", jnat (length (filter entryPassed real)))
              , ("failed", jnat (length (filter isFailed real)))
              , ("errors", jnat (length (filter isErrored real)))
              , ("skipped", jnat (length (filter isSkipped real)))
              , ("total", jnat (length real))
              , ("actually_proven", jnat (length (filter (tierIs ActuallyProven) entries)))
              , ("provisionally_proven", jnat (length (filter (tierIs ProvisionallyProven) entries)))
              , ("unproven", jnat (length (filter (tierIs Unproven) entries)))
              , ("covered_cells", jnat covered)
              , ("cat_aspect_cells", jnat totalCells)
              , ("lattice_covered", jnat covered) ])
          , ("entries", jarr (map entryJSON entries)) ] ++ "\n"
