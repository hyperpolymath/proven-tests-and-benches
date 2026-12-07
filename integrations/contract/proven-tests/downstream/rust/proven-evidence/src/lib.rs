// SPDX-License-Identifier: MPL-2.0
//
// Copyright (c) 2026 Jonathan D.A. Jewell (hyperpolymath) <jonathan.jewell@open.ac.uk>
//
// Rust twin of the downstream Proven-Tests integration contract.
//
// It reads and validates the SAME schema_version-2 run report that
// integrations/contract check-contract (src/bin/check_contract.rs) validates (and that
// emit-report (src/bin/emit_report.rs) writes), so the
// contract's four rules hold in two independent implementations:
//
//   * every entry carries a test id, a provenance, a result outcome and a
//     fixture obligation;
//   * coverage is DERIVED from the entries whose outcome is `passed`;
//   * a tier may not be carried by evidence it does not have (ActuallyProven
//     needs a theorem-and-statement on every ladder rung; ProvisionallyProven
//     needs both certificates);
//   * the summary is a derived view — a summary that disagrees with the entries
//     is refused, never trusted.
//
// Deliberately mirrors the Python checker field-for-field, including one
// non-obvious counting rule: FixtureDebt entries are excluded from the test
// ledger (total / passed / failed / error / skipped / covered cells) but still
// contribute to the tier tally, because the report states what the test's
// intended tier IS even while it is not counted as a test.

pub mod emit;
pub mod execution_truth;
pub mod gate;
pub mod parser_contract;
pub mod runner;

use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::BTreeSet;
use std::sync::OnceLock;

pub const TIERS: [&str; 3] = ["ActuallyProven", "ProvisionallyProven", "Unproven"];
pub const OUTCOMES: [&str; 4] = ["passed", "failed", "error", "skipped"];
pub const FIXTURE_OBLIGATIONS: [&str; 3] = ["Fixtures", "CannotFailByDesign", "FixtureDebt"];
/// The taxonomy's full (category, aspect) lattice, as pinned in
/// integrations/contract/contract-version.json.
pub const LATTICE_CELLS: i64 = 238;

/// Schema v2 remains pinned to the historic 17 x 14 lattice.  This file is
/// shared with the legacy checker and emitter, not sourced from moving main.
#[derive(Debug, Deserialize)]
struct TaxonomyV2 {
    schema_version: i64,
    categories: Vec<String>,
    aspects: Vec<String>,
}

fn taxonomy_v2() -> &'static TaxonomyV2 {
    static TAXONOMY: OnceLock<TaxonomyV2> = OnceLock::new();
    TAXONOMY.get_or_init(|| {
        let axes: TaxonomyV2 =
            serde_json::from_str(include_str!("../../../../taxonomy-v2.json"))
                .expect("version-pinned schema-v2 taxonomy must parse");
        assert_eq!(axes.schema_version, 2, "taxonomy contract version drift");
        assert_eq!(axes.categories.len(), 17, "v2 has exactly 17 categories");
        assert_eq!(axes.aspects.len(), 14, "v2 has exactly 14 aspects");
        assert_eq!(axes.categories.len() * axes.aspects.len(), LATTICE_CELLS as usize);
        assert_eq!(axes.categories.iter().collect::<BTreeSet<_>>().len(), 17);
        assert_eq!(axes.aspects.iter().collect::<BTreeSet<_>>().len(), 14);
        axes
    })
}

fn valid_v2_cell(category: &str, aspect: &str) -> bool {
    let taxonomy = taxonomy_v2();
    taxonomy.categories.iter().any(|c| c == category)
        && taxonomy.aspects.iter().any(|a| a == aspect)
}

/// Python truthiness for JSON values, used by the normative checker.
pub(crate) fn is_truthy(value: &Value) -> bool {
    match value {
        Value::Null => false,
        Value::Bool(value) => *value,
        Value::Number(value) => value.as_f64() != Some(0.0),
        Value::String(value) => !value.is_empty(),
        Value::Array(value) => !value.is_empty(),
        Value::Object(value) => !value.is_empty(),
    }
}

/// Map a provenance tier to its summary key, defaulting to `unproven`.
fn summary_key(tier: &str) -> &'static str {
    match tier {
        "ActuallyProven" => "actually_proven",
        "ProvisionallyProven" => "provisionally_proven",
        _ => "unproven",
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TestId {
    pub module_path: String,
    pub test_name: String,
    #[serde(default)]
    pub line_number: Option<i64>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Rung {
    pub statement: String,
    #[serde(default)]
    pub theorem: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TestResult {
    pub outcome: String,
    #[serde(default)]
    pub message: Option<String>,
}

/// One entry of a schema_version-2 run report.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Entry {
    pub test_id: TestId,
    #[serde(default, deserialize_with = "null_as_default")]
    pub category: String,
    #[serde(default, deserialize_with = "null_as_default")]
    pub aspect: String,
    #[serde(default)]
    pub typesafe_category: Option<String>,
    pub provenance: String,
    #[serde(default)]
    pub evidence: Value,
    #[serde(default, deserialize_with = "null_as_default")]
    pub proof_ladder: Vec<Rung>,
    pub result: TestResult,
    pub fixture_obligation: String,
    #[serde(default)]
    pub fixtures: Option<Value>,
    #[serde(default)]
    pub duration_ms: Option<i64>,
    #[serde(default)]
    pub fixture_debt_ref: Option<String>,
}

/// A JSON null (as the normative checker accepts) reads as the type's default.
fn null_as_default<'de, D, T>(d: D) -> Result<T, D::Error>
where
    D: serde::Deserializer<'de>,
    T: Default + Deserialize<'de>,
{
    Ok(Option::<T>::deserialize(d)?.unwrap_or_default())
}

impl Entry {
    /// The (category, aspect) cell this entry maps onto, or None when either
    /// value is empty: such an entry covers no cell.
    pub fn cell(&self) -> Option<(String, String)> {
        if self.category.is_empty() || self.aspect.is_empty() {
            None
        } else {
            Some((self.category.clone(), self.aspect.clone()))
        }
    }

    /// The cell this entry may *cover*. A `CannotFailByDesign` entry covers none:
    /// it passed, but it cannot fail by construction, so it is no evidence about
    /// the (category, aspect) cell it sits in. It still counts as a test that ran
    /// (`passed`, `total`); only coverage is withheld, which is the line
    /// `FixtureDebt` crosses further (debt counts as nothing at all).
    pub fn covered_cell(&self) -> Option<(String, String)> {
        if self.fixture_obligation == "CannotFailByDesign" {
            None
        } else {
            self.cell()
        }
    }
}

/// The summary a repository submits alongside its entries.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct Summary {
    pub passed: i64,
    pub failed: i64,
    pub errors: i64,
    pub skipped: i64,
    pub total: i64,
    pub actually_proven: i64,
    pub provisionally_proven: i64,
    pub unproven: i64,
    pub covered_cells: i64,
    pub cat_aspect_cells: i64,
    pub lattice_covered: i64,
}

/// The full report document.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Report {
    pub schema_version: i64,
    #[serde(default)]
    pub suite: String,
    pub summary: Summary,
    pub entries: Vec<Entry>,
}

/// Parse the whole report. A structural problem (no `entries`, a malformed
/// entry) is an Err — no check could be performed on it.
/// A schema version other than 2 also returns Err. Successful parsing does
/// not validate evidence or check that the summary agrees with the entries.
pub fn parse(doc: &Value) -> Result<Report, String> {
    let report: Report = serde_json::from_value(doc.clone())
        .map_err(|e| format!("report is malformed: {e}"))?;
    if report.schema_version != 2 {
        return Err(format!(
            "schema_version must be 2, got {}",
            report.schema_version
        ));
    }
    Ok(report)
}

/// Validate tier evidence, fixture obligations and derived summary counts.
///
/// Returns detected violations, including malformed entries and an absent
/// summary. Coverage counts distinct cells from passed entries whose
/// fixture obligation is `Fixtures` (not `FixtureDebt`, not `CannotFailByDesign`),
/// only if coordinates are recognised schema-v2 axes. This checks `covered_cells`,
/// both lattice counters, outcome counts, `total` and tier tallies. The eleven
/// recognised summary counters must be non-negative integers representable as
/// `i64`. Passing these checks
/// does not authenticate proof citations or execution.
///
/// # Errors
/// Returns Err if the report is not an object or has no `entries` array.
pub fn validate(doc: &Value) -> Result<Vec<String>, String> {
    validate_with_cells(doc).map(|(v, _)| v)
}

/// Like [`validate`], also returning the cell count derived from the entries.
pub fn validate_with_cells(doc: &Value) -> Result<(Vec<String>, i64), String> {
    let mut v: Vec<String> = Vec::new();
    if !doc.is_object() {
        return Err("report is not a JSON object".to_string());
    }
    if doc.get("schema_version").and_then(Value::as_i64) != Some(2) {
        v.push("schema_version must be 2".to_string());
    }
    let entries = doc
        .get("entries")
        .and_then(Value::as_array)
        .ok_or_else(|| "report has no 'entries' array".to_string())?;
    let mut counts = ValidationCounts::default();
    for (i, value) in entries.iter().enumerate() {
        counts.inspect(value, &format!("entries[{i}]"), &mut v)?;
    }
    let derived = counts.cells.len() as i64;
    if let Some(summary) = doc.get("summary").filter(|s| s.is_object()) {
        counts.check_summary(summary, entries.len() as i64, &mut v);
    } else {
        v.push("report has no summary object".to_string());
    }
    Ok((v, derived))
}

#[derive(Default)]
struct ValidationCounts {
    seen_test_ids: BTreeSet<(String, String, Option<i64>)>,
    cells: BTreeSet<(String, String)>,
    tiers: [i64; 3],
    passed: i64,
    failed: i64,
    errored: i64,
    skipped: i64,
    debt: i64,
}

fn validate_field_types(value: &Value, location: &str) -> Result<(), String> {
    for (field, want, ok) in [
        ("evidence", "dict", Value::is_object as fn(&Value) -> bool),
        ("proof_ladder", "list", Value::is_array),
        ("category", "str", Value::is_string),
        ("aspect", "str", Value::is_string),
    ] {
        if value.get(field).is_some_and(|v| !v.is_null() && !ok(v)) {
            return Err(format!("{location}.{field} must be {want} or null"));
        }
    }
    Ok(())
}

fn check_tier_evidence(entry: &Entry, where_: &str, v: &mut Vec<String>) {
    match entry.provenance.as_str() {
        "ActuallyProven" => {
            if entry.proof_ladder.is_empty() {
                v.push(format!("{where_} claims ActuallyProven with an empty proof ladder"));
            }
            for (j, rung) in entry.proof_ladder.iter().enumerate() {
                if rung.theorem.as_deref().unwrap_or("").trim().is_empty() {
                    v.push(format!("{where_}.proof_ladder[{j}] has no cited theorem"));
                }
                if rung.statement.trim().is_empty() {
                    v.push(format!(
                        "{where_}.proof_ladder[{j}] has no stated proposition"
                    ));
                }
            }
        }
        "ProvisionallyProven" => {
            if !is_truthy(&entry.evidence["framework_safety"]) {
                v.push(format!(
                    "{where_} claims ProvisionallyProven without framework_safety"
                ));
            }
            if !is_truthy(&entry.evidence["test_safety"]) {
                v.push(format!(
                    "{where_} claims ProvisionallyProven without test_safety"
                ));
            }
        }
        "Unproven"
            if !entry.proof_ladder.is_empty() => {
                v.push(format!(
                    "{where_} is Unproven but carries a non-empty proof ladder"
                ));
            }
        _ => {}
    }
}

fn check_fixtures(entry: &Entry, e: &Value, where_: &str, v: &mut Vec<String>) {
    let ob = entry.fixture_obligation.as_str();
    if !FIXTURE_OBLIGATIONS.contains(&ob) {
        v.push(format!(
            "{where_}.fixture_obligation {ob:?} is not one of {FIXTURE_OBLIGATIONS:?}"
        ));
    }
    if ob == "FixtureDebt" && !is_truthy(&e["fixture_debt_ref"]) {
        v.push(format!("{where_} is FixtureDebt without a fixture_debt_ref"));
    }
    if ob == "Fixtures" {
        let has_silence = is_truthy(&e["fixtures"]["silence"]);
        let has_firing = is_truthy(&e["fixtures"]["firing"]);
        if !has_silence || !has_firing {
            v.push(format!("{where_} is Fixtures without a silence/firing pair"));
        }
    }
}

impl ValidationCounts {
    fn inspect(&mut self, e: &Value, where_: &str, v: &mut Vec<String>) -> Result<(), String> {
        validate_field_types(e, where_)?;
        let entry: Entry = match serde_json::from_value(e.clone()) {
            Ok(entry) => entry,
            Err(err) => {
                v.push(format!("{where_} is malformed: {err}"));
                return Ok(());
            }
        };

        // A fabricated label, a current-v3-only label, or duplicate identity
        // is never a schema-v2 test and cannot mint a covered cell.
        if entry.test_id.module_path.trim().is_empty()
            || entry.test_id.test_name.trim().is_empty()
        {
            v.push(format!("{where_}.test_id must have a module_path and test_name"));
            return Ok(());
        }
        let id = (entry.test_id.module_path.clone(), entry.test_id.test_name.clone(),
            entry.test_id.line_number);
        if !self.seen_test_ids.insert(id) {
            v.push(format!("{where_}.test_id duplicates an earlier entry"));
            return Ok(());
        }
        let taxonomy = taxonomy_v2();
        if !taxonomy.categories.iter().any(|c| c == &entry.category) {
            v.push(format!("{where_}.category {} is not a schema-v2 category", e["category"]));
            return Ok(());
        }
        if !taxonomy.aspects.iter().any(|a| a == &entry.aspect) {
            v.push(format!("{where_}.aspect {} is not a schema-v2 aspect", e["aspect"]));
            return Ok(());
        }

        let tier = entry.provenance.as_str();
        if let Some(pos) = TIERS.iter().position(|t| *t == tier) {
            self.tiers[pos] += 1;
        } else {
            v.push(format!("{where_}.provenance {tier:?} is not one of {TIERS:?}"));
        }

        let outcome = entry.result.outcome.as_str();
        if !OUTCOMES.contains(&outcome) {
            v.push(format!(
                "{where_}.result.outcome {outcome:?} is not one of {OUTCOMES:?}"
            ));
            return Ok(());
        }

        check_tier_evidence(&entry, where_, v);
        check_fixtures(&entry, e, where_, v);

        // Counting: debt-marked entries are not tests in any ledger.
        if entry.fixture_obligation == "FixtureDebt" {
            self.debt += 1;
            return Ok(());
        }
        match outcome {
            "passed" => {
                self.passed += 1;
                if let Some(c) = entry.covered_cell() {
                    self.cells.insert(c);
                }
            }
            "failed" => self.failed += 1,
            "error" => self.errored += 1,
            _ => self.skipped += 1,
        }
        Ok(())
    }

    fn check_summary(&self, summary: &Value, entry_count: i64, v: &mut Vec<String>) {
        let get = |key: &str| summary.get(key).and_then(Value::as_i64);
        let shown = |key: &str| match summary.get(key) {
            None | Some(Value::Null) => "None".to_string(),
            Some(Value::Bool(b)) => (if *b { "True" } else { "False" }).to_string(),
            Some(Value::String(s)) => format!("'{s}'"),
            Some(other) => other.to_string(),
        };

        for key in ["covered_cells", "passed", "failed", "errors", "skipped",
                    "total", "lattice_covered", "cat_aspect_cells", "actually_proven",
                    "provisionally_proven", "unproven"] {
            if !get(key).is_some_and(|value| value >= 0) {
                v.push(format!("summary.{key} must be a non-negative integer"));
            }
        }

        let derived = self.cells.len() as i64;
        if get("cat_aspect_cells") != Some(LATTICE_CELLS) {
            v.push(format!("summary.cat_aspect_cells must be {LATTICE_CELLS} for schema-v2, got {:?}",
                get("cat_aspect_cells")));
        }
        if get("covered_cells") != Some(derived) {
            v.push(format!(
                "summary.covered_cells={} but only {derived} (category x aspect) cell(s) are \
                 backed by an entry that ran and passed",
                shown("covered_cells")
            ));
        }
        for (key, count, description) in [
            ("passed", self.passed, "passed"),
            ("failed", self.failed, "failed"),
            ("errors", self.errored, "errored"),
            ("skipped", self.skipped, "skipped"),
        ] {
            if get(key) != Some(count) {
                v.push(format!("summary.{key}={} but {count} {description}", shown(key)));
            }
        }
        if get("total") != Some(entry_count - self.debt) {
            v.push(format!(
                "summary.total={} but {} non-debt entries (debt-marked entries are not counted)",
                shown("total"),
                entry_count - self.debt
            ));
        }
        for (pos, tier) in TIERS.iter().enumerate() {
            if get(summary_key(tier)) != Some(self.tiers[pos]) {
                v.push(format!(
                    "summary.{}={} but {}",
                    summary_key(tier),
                    shown(summary_key(tier)),
                    self.tiers[pos]
                ));
            }
        }

        if get("lattice_covered") != Some(derived) {
            v.push(format!(
                "summary.lattice_covered={} but only {derived} cell(s) are backed by an entry that ran and passed",
                shown("lattice_covered")
            ));
        }
    }
}

/// Derive the summary from the entries alone. Nothing is read out of the
/// report's own summary: `covered_cells` and `lattice_covered` are the distinct
/// (category, aspect) cells of the entries that ran and passed.
/// A `CannotFailByDesign` entry ran and passed but covers no cell.
///
/// `FixtureDebt` entries contribute only to recognised tier tallies. The
/// The old lattice_cells parameter is retained for API compatibility but is
/// NEVER trusted: schema-v2's denominator is always 238. An empty slice
/// produces zero counts; invalid labels cannot contribute covered cells.
pub fn summarise(entries: &[Entry], _lattice_cells: i64) -> Summary {
    let mut passed = 0i64;
    let mut failed = 0i64;
    let mut errored = 0i64;
    let mut skipped = 0i64;
    let mut debt = 0i64;
    let mut tier_counts = [0i64; 3];
    let mut cells: BTreeSet<(String, String)> = BTreeSet::new();

    for e in entries {
        if let Some(pos) = TIERS.iter().position(|t| *t == e.provenance.as_str()) {
            tier_counts[pos] += 1;
        }
        if e.fixture_obligation == "FixtureDebt" {
            debt += 1;
            continue;
        }
        match e.result.outcome.as_str() {
            "passed" => {
                passed += 1;
                if let Some(c) = e.covered_cell().filter(|(cat, asp)| valid_v2_cell(cat, asp)) {
                    cells.insert(c);
                }
            }
            "failed" => failed += 1,
            "error" => errored += 1,
            _ => skipped += 1,
        }
    }

    let covered = cells.len() as i64;
    Summary {
        passed,
        failed,
        errors: errored,
        skipped,
        total: entries.len() as i64 - debt,
        actually_proven: tier_counts[0],
        provisionally_proven: tier_counts[1],
        unproven: tier_counts[2],
        covered_cells: covered,
        cat_aspect_cells: LATTICE_CELLS,
        lattice_covered: covered,
    }
}

/// Recompute the summary and compare it against the submitted one. The summary
/// is a derived view; if it disagrees with the entries, the report is malformed.
/// The schema-v2 lattice denominator is independently pinned and checked.
///
/// # Errors
/// Returns Err describing the computed and submitted summaries if they differ.
pub fn assert_summary_matches(
    entries: &[Entry],
    submitted: &Summary,
) -> Result<(), String> {
    if entries.iter().any(|e| !valid_v2_cell(&e.category, &e.aspect)) {
        return Err("one or more entries have an unknown schema-v2 coordinate".to_string());
    }
    let mut ids = BTreeSet::new();
    if entries.iter().any(|e| !ids.insert((&e.test_id.module_path, &e.test_id.test_name,
                                               e.test_id.line_number))) {
        return Err("duplicate test_id in schema-v2 report".to_string());
    }
    let computed = summarise(entries, LATTICE_CELLS);
    if computed != *submitted {
        return Err(format!(
            "summary does not match the entries: computed {computed:?}, submitted {submitted:?}"
        ));
    }
    Ok(())
}

#[cfg(test)]
mod test {
    use super::*;
    use serde_json::json;

    fn entry(provenance: &str, outcome: &str, category: &str, aspect: &str) -> Value {
        json!({
            "test_id": {"module_path": "fixture.X", "test_name": "t", "line_number": 1},
            "category": category,
            "aspect": aspect,
            "typesafe_category": null,
            "provenance": provenance,
            "evidence": {},
            "proof_ladder": [],
            "result": {"outcome": outcome},
            "fixture_obligation": "Fixtures",
            "fixtures": {
                "silence": {"source": "RuntimeConstructed", "description": "clean"},
                "firing": {"source": "RuntimeConstructed", "defect_class": "declared"}
            },
            "duration_ms": 1
        })
    }

    fn conforming(mut entries: Vec<Value>) -> Value {
        // Entries in independent test rows must have distinct test identities.
        for (i, entry) in entries.iter_mut().enumerate() {
            entry["test_id"]["test_name"] = json!(format!("t_{i}"));
        }
        let parsed: Vec<Entry> = entries
            .iter()
            .map(|e| serde_json::from_value(e.clone()).unwrap())
            .collect();
        let summary = summarise(&parsed, LATTICE_CELLS);
        json!({
            "schema_version": 2,
            "suite": "proven-tests-contract-fixture",
            "summary": summary,
            "entries": entries
        })
    }

    fn entries_of(doc: &Value) -> Vec<Entry> {
        serde_json::from_value(doc.get("entries").cloned().unwrap())
            .expect("entries parse")
    }

    #[test]
    fn passed_entries_contribute_their_cell_once() {
        let doc = conforming(vec![
            entry("Unproven", "passed", "Unit", "Functionality"),
            entry("Unproven", "passed", "Unit", "Functionality"),
            entry("Unproven", "passed", "Unit", "Security"),
        ]);
        assert!(validate(&doc).unwrap().is_empty());
        let s = summarise(&entries_of(&doc), LATTICE_CELLS);
        assert_eq!(s.total, 3);
        assert_eq!(s.passed, 3);
        assert_eq!(s.covered_cells, 2, "duplicates must not inflate coverage");
        assert_eq!(s.lattice_covered, 2);
    }

    /// A `CannotFailByDesign` entry is a test that ran and passed, but it cannot
    /// fail by construction, so it is no evidence about its cell.
    fn cannot_fail(category: &str, aspect: &str) -> Value {
        let mut e = entry("Unproven", "passed", category, aspect);
        e["fixture_obligation"] = json!("CannotFailByDesign");
        e.as_object_mut().unwrap().remove("fixtures");
        e
    }

    #[test]
    fn cannot_fail_entry_counts_as_a_test_but_covers_no_cell() {
        let doc = conforming(vec![
            entry("Unproven", "passed", "Unit", "Functionality"),
            cannot_fail("Unit", "Security"),
        ]);
        assert!(validate(&doc).unwrap().is_empty(), "{:?}", validate(&doc));
        let s = summarise(&entries_of(&doc), LATTICE_CELLS);
        assert_eq!(s.total, 2, "it is still a test that ran");
        assert_eq!(s.passed, 2);
        assert_eq!(s.covered_cells, 1, "only the Fixtures entry covers a cell");
        assert_eq!(s.lattice_covered, 1);
    }

    #[test]
    fn cannot_fail_entry_alone_covers_nothing() {
        let doc = conforming(vec![cannot_fail("Reflexive", "Maintainability")]);
        assert!(validate(&doc).unwrap().is_empty(), "{:?}", validate(&doc));
        let s = summarise(&entries_of(&doc), LATTICE_CELLS);
        assert_eq!((s.passed, s.total), (1, 1));
        assert_eq!((s.covered_cells, s.lattice_covered), (0, 0));
    }

    #[test]
    fn claiming_a_cell_from_a_cannot_fail_entry_is_refused() {
        // NEGATIVE control: a producer that mints coverage from a CannotFailByDesign
        // entry (the old behaviour) is rejected, naming covered_cells.
        let mut doc = conforming(vec![cannot_fail("Reflexive", "Maintainability")]);
        doc["summary"]["covered_cells"] = json!(1);
        doc["summary"]["lattice_covered"] = json!(1);
        let violations = validate(&doc).unwrap();
        assert!(violations.iter().any(|x| x.contains("covered_cells")), "{violations:?}");
        assert!(violations.iter().any(|x| x.contains("lattice_covered")), "{violations:?}");
    }

    #[test]
    fn cannot_fail_entry_does_not_hide_a_real_entry_in_the_same_cell() {
        let doc = conforming(vec![
            cannot_fail("Unit", "Functionality"),
            entry("Unproven", "passed", "Unit", "Functionality"),
        ]);
        assert!(validate(&doc).unwrap().is_empty());
        assert_eq!(summarise(&entries_of(&doc), LATTICE_CELLS).covered_cells, 1);
    }

    #[test]
    fn failed_entries_contribute_nothing() {
        let doc = conforming(vec![entry("Unproven", "failed", "Unit", "Functionality")]);
        assert!(validate(&doc).unwrap().is_empty());
        let s = summarise(&entries_of(&doc), LATTICE_CELLS);
        assert_eq!(s.passed, 0);
        assert_eq!(s.covered_cells, 0);
        assert_eq!(s.failed, 1);
    }

    #[test]
    fn skipped_entries_contribute_nothing() {
        let doc = conforming(vec![
            entry("Unproven", "passed", "Unit", "Functionality"),
            entry("Unproven", "skipped", "Unit", "Security"),
        ]);
        assert!(validate(&doc).unwrap().is_empty());
        let s = summarise(&entries_of(&doc), LATTICE_CELLS);
        assert_eq!(s.covered_cells, 1);
        assert_eq!(s.skipped, 1);
    }

    #[test]
    fn actually_proven_needs_a_complete_ladder() {
        let mut doc = conforming(vec![entry("ActuallyProven", "passed", "Unit", "Functionality")]);
        let violations = validate(&doc).unwrap();
        assert!(violations.iter().any(|x| x.contains("empty proof ladder")));
        // A complete ladder makes it conformant.
        let mut e = entry("ActuallyProven", "passed", "Unit", "Functionality");
        e["proof_ladder"] = json!([{"statement": "boom", "theorem": "idris_proof"}]);
        doc = conforming(vec![e]);
        assert!(validate(&doc).unwrap().is_empty());
    }

    #[test]
    fn provisionally_proven_needs_both_certificates() {
        let mut e = entry("ProvisionallyProven", "passed", "Unit", "Functionality");
        assert!(validate(&conforming(vec![e.clone()]))
            .unwrap()
            .iter()
            .any(|x| x.contains("framework_safety")));
        e["evidence"] = json!({"framework_safety": {"x": 1}});
        assert!(validate(&conforming(vec![e.clone()]))
            .unwrap()
            .iter()
            .any(|x| x.contains("test_safety")));
        e["evidence"] = json!({"framework_safety": {"x": 1}, "test_safety": {"y": 2}});
        assert!(validate(&conforming(vec![e])).unwrap().is_empty());
    }

    #[test]
    fn unknown_provenance_is_refused_not_defaulted() {
        let doc = conforming(vec![entry("DefinitelyProven", "passed", "Unit", "Functionality")]);
        assert!(validate(&doc)
            .unwrap()
            .iter()
            .any(|x| x.contains("provenance")));
    }

    #[test]
    fn overclaimed_summary_is_refused() {
        let mut doc = conforming(vec![entry("Unproven", "passed", "Unit", "Functionality")]);
        assert!(validate(&doc).unwrap().is_empty());
        doc["summary"]["covered_cells"] = json!(40);
        doc["summary"]["lattice_covered"] = json!(40);
        let violations = validate(&doc).unwrap();
        assert!(violations.iter().any(|x| x.contains("covered_cells")));
    }

    #[test]
    fn debt_entries_are_excluded_from_the_ledger() {
        let mut debt = entry("Unproven", "passed", "Unit", "Functionality");
        debt["fixture_obligation"] = json!("FixtureDebt");
        debt["fixture_debt_ref"] = json!("DEBT-B2-LEGACY-SUITE");
        debt.as_object_mut().unwrap().remove("fixtures");
        // The emitted summary counts it in the tier tally (the report states what
        // the intended tier IS) but not in `total`: one entry, zero tests.
        let mut doc = conforming(vec![entry("Unproven", "passed", "Unit", "Security"), debt]);
        assert!(validate(&doc).unwrap().is_empty());
        let s = summarise(&entries_of(&doc), LATTICE_CELLS);
        assert_eq!(s.total, 1, "the debt entry is not a test");
        assert_eq!(s.unproven, 2, "it still states its intended tier");
        doc["summary"]["total"] = json!(2);
        assert!(validate(&doc)
            .unwrap()
            .iter()
            .any(|x| x.contains("debt-marked entries are not counted")));
    }

    #[test]
    fn summary_is_recomputed_not_trusted() {
        let doc = conforming(vec![
            entry("Unproven", "passed", "Unit", "Functionality"),
            entry("Unproven", "passed", "Unit", "Security"),
        ]);
        let entries = entries_of(&doc);
        let computed = summarise(&entries, LATTICE_CELLS);
        assert!(assert_summary_matches(&entries, &computed).is_ok());
        let mut bogus = computed.clone();
        bogus.covered_cells = 40;
        assert!(assert_summary_matches(&entries, &bogus).is_err());
    }
    #[test]
    fn schema_v2_rejects_unknown_and_future_category_or_aspect() {
        for (category, aspect, needle) in [
            ("Invented", "Security", "category"),
            ("Coupling", "Security", "category"),
            ("Type-Safe", "UnknownAspect", "aspect"),
        ] {
            let doc = conforming(vec![entry("Unproven", "passed", category, aspect)]);
            let violations = validate(&doc).unwrap();
            assert!(violations.iter().any(|v| v.contains(needle)), "{violations:?}");
            assert_eq!(summarise(&entries_of(&doc), 252).covered_cells, 0);
        }
    }

    #[test]
    fn schema_v2_refuses_mutated_lattice_denominators_and_occupied_counts() {
        let mut doc = conforming(vec![entry("Unproven", "passed", "Unit", "Security")]);
        assert!(validate(&doc).unwrap().is_empty());
        doc["summary"]["cat_aspect_cells"] = json!(252);
        assert!(validate(&doc).unwrap().iter().any(|v| v.contains("cat_aspect_cells")));
        let entries = entries_of(&doc);
        assert_eq!(summarise(&entries, 252).cat_aspect_cells, 238);
        let mut submitted: Summary = serde_json::from_value(doc["summary"].clone()).unwrap();
        assert!(assert_summary_matches(&entries, &submitted).is_err());
        submitted.cat_aspect_cells = 238;
        submitted.lattice_covered = 2;
        assert!(assert_summary_matches(&entries, &submitted).is_err());
        doc["summary"]["cat_aspect_cells"] = json!(238);
        doc["summary"]["lattice_covered"] = json!(2);
        assert!(validate(&doc).unwrap().iter().any(|v| v.contains("lattice_covered")));
    }

    #[test]
    fn duplicate_identity_cannot_mint_a_second_cell() {
        let mut doc = conforming(vec![
            entry("Unproven", "passed", "Unit", "Security"),
            entry("Unproven", "passed", "Contract", "Safety"),
        ]);
        doc["entries"][1]["test_id"] = doc["entries"][0]["test_id"].clone();
        let violations = validate(&doc).unwrap();
        assert!(violations.iter().any(|v| v.contains("duplicates")), "{violations:?}");
        let entries = entries_of(&doc);
        assert!(assert_summary_matches(&entries, &summarise(&entries, 238)).is_err());
    }

}
