-- SPDX-License-Identifier: MPL-2.0
--
-- Copyright (c) 2026 Jonathan D.A. Jewell <j.d.a.jewell@open.ac.uk>
--
-- ShellTimer: time shell commands with the monotonic clock and emit
-- proven-bench JSON v1. Pure parts are total; only `timeCommand` and `main`
-- do IO. Exit contract (proven-tests-and-benches 3 outcome convention):
--   0 every workload succeeded (checksum true everywhere)
--   1 a workload failed (a failing command is never timed as clean)
--   2 setup error (bad arguments)
module ShellTimer

import Data.List
import Data.String
import System
import System.Clock
import System.File

%default total

||| Median of a list. Empty gives 0 (callers never pass empty). For even
||| lengths this takes the upper middle, as Benchmark.idr does.
export
median : List Integer -> Integer
median xs =
  let sorted = sort xs
  in case drop (cast {to = Nat} (natToInteger (length sorted) `div` 2)) sorted of
       (m :: _) => m
       []       => 0

public export
record Result where
  constructor MkResult
  name     : String
  samples  : Nat
  timesNs  : List Integer
  checksum : Bool

export
medianNs : Result -> Integer
medianNs r = median (timesNs r)

jstr : String -> String
jstr s = "\"" ++ concatMap esc (unpack s) ++ "\""
  where
    esc : Char -> String
    esc '"'  = "\\\""
    esc '\\' = "\\\\"
    esc '\n' = "\\n"
    esc c    = if ord c < 32 then "\\u00" ++ hex2 (ord c) else singleton c
      where
        hexd : Int -> Char
        hexd d = if d < 10 then chr (48 + d) else chr (87 + d)
        hex2 : Int -> String
        hex2 n = pack [hexd (n `div` 16), hexd (n `mod` 16)]

||| Same field names and key order the template bench emits, so
||| check-bench-regression.sh reads it unchanged.
export
resultJSON : Result -> String
resultJSON r = concat
  [ "{\"checksum\":", if checksum r then "true" else "false"
  , ",\"iterations\":", show (samples r)
  , ",\"median_ns\":", show (medianNs r)
  , ",\"name\":", jstr (name r), "}" ]

export
runJSON : String -> List Result -> String
runJSON commit rs = concat
  [ "{\"commit\":", jstr commit
  , ",\"results\":[", concat (intersperse "," (map resultJSON rs))
  , "],\"schema_version\":1,\"suite\":\"proven-bench\"}" ]

toNanos : Clock type -> Integer
toNanos c = seconds c * 1000000000 + nanoseconds c

||| Run a command once; return (succeeded, elapsed ns). Output is discarded.
timeOnce : String -> IO (Bool, Integer)
timeOnce cmd = do
  start <- clockTime Monotonic
  code  <- system ("( " ++ cmd ++ "\n) >/dev/null 2>&1")
  end   <- clockTime Monotonic
  pure (code == 0, toNanos end - toNanos start)

||| One warm-up run, then n timed samples. Any failure makes the checksum
||| false but sampling continues, as the bash bench does.
export
timeCommand : String -> Nat -> String -> IO Result
timeCommand nm n cmd = do
  (okWarm, _) <- timeOnce cmd
  rs <- traverse (\_ => timeOnce cmd) (replicate n ())
  pure (MkResult nm n (map snd rs) (okWarm && all fst rs))

-- name=command specs
splitSpec : String -> Maybe (String, String)
splitSpec s = case break (== '=') (unpack s) of
  (k, '=' :: v) => if null k || null v then Nothing else Just (pack k, pack v)
  _             => Nothing

usage : String
usage = "usage: shell-timer SAMPLES COMMIT name=command [name=command ...]"

main : IO ()
main = do
  args <- getArgs
  case args of
    (_ :: nStr :: commit :: specs@(_ :: _)) =>
      case (parsePositive nStr, traverse splitSpec specs) of
        (Just n, Just kvs) => if n < 1 then do putStrLn usage; exitWith (ExitFailure 2) else do
          rs <- traverse (\(k, c) => timeCommand k (cast {from = Integer} n) c) kvs
          putStrLn (runJSON commit rs)
          exitWith (if all checksum rs then ExitSuccess else ExitFailure 1)
        _ => do putStrLn usage; exitWith (ExitFailure 2)
    _ => do putStrLn usage; exitWith (ExitFailure 2)
