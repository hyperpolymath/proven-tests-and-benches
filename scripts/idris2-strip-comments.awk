# SPDX-License-Identifier: MPL-2.0
#
# Copyright (c) 2026 Jonathan D.A. Jewell (hyperpolymath) <jonathan.jewell@open.ac.uk>
#
# idris2-strip-comments.awk — strip Idris2 comments from stdin (or file args),
# string-aware, so that lints can distinguish a banned token QUOTED in a
# comment from one actually USED in code (ptb#59).
#
# Rules implemented (matching the Idris2 lexer closely enough for a lint):
#   * `--` outside a string starts a line comment (Idris2 reserves `--`;
#     operators may not begin with it), so the rest of the line is dropped.
#   * A line whose first non-whitespace is `|||` is a doc comment: dropped.
#   * `{- ... -}` block comments nest and may span lines: dropped.
#   * `"..."` strings (with `\"` escapes) are kept verbatim; comment markers
#     inside a string do not start a comment. A string ending in a line-
#     continuation backslash stays open across the line break.
#
# Output preserves line numbers: every input line yields exactly one output
# line (possibly emptied), so `grep -n` line numbers stay valid.

BEGIN {
  state = "code"   # code | block | string
  depth = 0        # block-comment nesting depth
}

{
  line = $0
  out = ""
  i = 1
  n = length(line)
  while (i <= n) {
    if (state == "block-string") {
      c = substr(line, i, 1)
      if (c == "\\") { i += 2; continue }
      if (c == "\"") state = "block"
      i++
      continue
    }
    if (state == "block") {
      # Idris 0.7's toEndComment also recognises strings and line comments
      # within a block. Delimiters quoted in either do not alter its depth.
      if (substr(line, i, 1) == "'") {
        if (substr(line, i + 1, 1) == "\\" && substr(line, i + 3, 1) == "'") {
          i += 4
          continue
        }
        if (substr(line, i + 2, 1) == "'") { i += 3; continue }
      }
      if (substr(line, i, 1) == "\"") { state = "block-string"; i++; continue }
      if (substr(line, i, 2) == "--") {
        while (substr(line, i + 1, 1) == "-") i++
        if (substr(line, i + 1, 1) != "}") break
      }
      if (substr(line, i, 2) == "{-") {
        depth++
        i += 2
        while (substr(line, i, 1) == "-") i++
        # singleBrace in the Idris lexer accepts a nested empty block.
        if (substr(line, i, 1) == "}") { depth--; i++ }
      } else if (substr(line, i, 2) == "-}") {
        depth--
        i += 2
        if (depth == 0) state = "code"
      } else {
        i++
      }
      continue
    }
    if (state == "string") {
      c = substr(line, i, 1)
      out = out c
      if (c == "\\") {
        out = out substr(line, i + 1, 1)
        i += 2
        continue
      }
      if (c == "\"") state = "code"
      i++
      continue
    }
    # code state
    if (out ~ /^[[:space:]]*$/ && substr(line, i, 3) == "|||") break  # doc comment line
    two = substr(line, i, 2)
    if (two == "{-") {
      if (out ~ /[^[:space:]]$/) out = out " "
      state = "block"
      depth = 1
      i += 2
      while (substr(line, i, 1) == "-") i++
      continue
    }
    if (two == "--") break                                            # line comment
    c = substr(line, i, 1)
    if (c == "\"") { state = "string"; out = out c; i++; continue }
    # Character literal ('a', '\n', '\''): a quote inside it must not open
    # string state. Keep it verbatim.
    if (c == "'") {
      if (substr(line, i + 1, 1) == "\\" && substr(line, i + 3, 1) == "'") {
        out = out substr(line, i, 4)
        i += 4
        continue
      }
      if (substr(line, i + 2, 1) == "'") {
        out = out substr(line, i, 3)
        i += 3
        continue
      }
      out = out c
      i++
      continue
    }
    out = out c
    i++
  }
  # A string cannot span lines unless the line ends in a continuation backslash.
  if (state == "string" && line !~ /\\$/) state = "code"
  print out
}
