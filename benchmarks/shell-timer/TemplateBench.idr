-- SPDX-License-Identifier: MPL-2.0
--
-- Copyright (c) 2026 Jonathan D.A. Jewell <j.d.a.jewell@open.ac.uk>
--
-- TemplateBench: proven-tests-and-benches style variant of ShellTimer.
-- Follows Benchmark.idr conventions: a frozen WORKLOADS list, REPS samples,
-- `--json <path>` writes the JSON v1 artifact, stdout keeps human lines, the
-- checksum is asserted (exit 1 after the JSON is written), exit 2 on setup
-- error. WORKLOADS ARE FROZEN: changing one needs a new baseline.
module TemplateBench

import Data.List
import ShellTimer
import System
import System.File

%default total

public export
REPS : Nat
REPS = 5

||| (name, command template). `ROOT` is replaced by the repo root.
public export
WORKLOADS : List (String, String)
WORKLOADS =
  [ ("escape_hatches", "bash ROOT/scripts/check-escape-hatches.sh ROOT/src ROOT/verification ROOT/.machine_readable/coaptation")
  , ("ijson_jcs", "env -u IJSON_JCS IJSON_JCS_FORCE_JS=1 bash ROOT/scripts/check-ijson-jcs.sh --enforce ROOT")
  , ("required_contexts", "bash ROOT/scripts/check-required-contexts.sh ROOT")
  , ("root_shape", "bash ROOT/scripts/check-root-shape.sh ROOT")
  ]

||| Single-quote for the shell; embedded apostrophes become '\''.
quote : String -> String
quote s = "'" ++ concatMap (\c => if c == '\'' then "'\\''" else pack [c]) (unpack s) ++ "'"

subst : String -> String -> String
subst root s = pack (go (unpack s))
  where
    r : List Char
    r = unpack (quote root)
    go : List Char -> List Char
    go ('R' :: 'O' :: 'O' :: 'T' :: rest) = r ++ go rest
    go (c :: rest) = c :: go rest
    go [] = []

human : Result -> String
human r = name r ++ ": " ++ show (medianNs r) ++ " ns median of " ++ show (samples r)
          ++ " samples [checksum=" ++ show (checksum r) ++ "]"

main : IO ()
main = do
  args <- getArgs
  let (jsonPath, rest) = case drop 1 args of
        ("--json" :: p :: more) => (Just p, more)
        more                    => (Nothing, more)
  case rest of
    [root, commit] => do
      rs <- traverse (\(k, c) => timeCommand k REPS (subst root c)) WORKLOADS
      traverse_ (putStrLn . human) rs
      case jsonPath of
        Nothing => pure ()
        Just p  => do
          Right () <- writeFile p (runJSON commit rs ++ "\n")
            | Left _ => do putStrLn "cannot write JSON"; exitWith (ExitFailure 2)
          pure ()
      if all checksum rs
        then putStrLn "bench: checksum OK"
        else do putStrLn "bench: checksum FAILED"; exitWith (ExitFailure 1)
    _ => do putStrLn "usage: template-bench [--json PATH] REPO_ROOT COMMIT"
            exitWith (ExitFailure 2)
