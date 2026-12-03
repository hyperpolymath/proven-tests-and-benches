-- SPDX-License-Identifier: MPL-2.0
-- Negative control for termination checking. The self-test plants a separate
-- postulate in a copy of the safe module so each defect is tested on its own.
{-# OPTIONS --cubical-compatible #-}
module Doubtful where

data Magic : Set where
  magic : Magic

{-# TERMINATING #-}
loop : Magic → Magic
loop x = loop x
