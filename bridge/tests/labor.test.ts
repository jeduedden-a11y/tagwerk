import { test } from "node:test";
import assert from "node:assert/strict";
import { applyEvent, DEFAULT_FITNESS_FOLDERS, type ApplyContext } from "../src/apply";
import { experimentFileName, findExperimentBlock, parseExperiment, type Experiment } from "../src/labor";
import { findGymBlock, type Workout } from "../src/gym";
import { splitFrontmatter } from "../src/markdown";
import { buildSnapshot } from "../src/snapshot";
import { DEFAULT_HABITS, validateEvent } from "../src/protocol";
import { FakeVault } from "./fakes";
import yaml from "js-yaml";

const E = DEFAULT_FITNESS_FOLDERS.experimentsFolder;
const GYM = DEFAULT_FITNESS_FOLDERS.gymFolder;
const NOW = new Date(2026, 11, 12, 20, 0, 0);

function ctxWith(files: Record<string, string> = {}): { ctx: ApplyContext; vault: FakeVault } {
  const vault = new FakeVault(files);
  return {
    vault,
    ctx: { vault, folders: { dailyFolder: "01 Leben/Daily Notes", tasksFolder: "01 Leben/Tasks", appointmentsFolder: "01 Leben/Termine", ...DEFAULT_FITNESS_FOLDERS, habits: DEFAULT_HABITS }, now: () => NOW },
  };
}

const fm = (content: string) => yaml.load(splitFrontmatter(content).yaml ?? "", { schema: yaml.CORE_SCHEMA }) as Record<string, unknown>;

const experiment: Experiment = {
  experimentId: "exp-0001-aaaa",
  title: "Lauf vor 17 Uhr und Protein ab 120 g",
  name: "Experiment Lauf und Protein",
  created: "2026-12-12",
  start: "2026-12-13",
  end: "2026-12-26",
  status: "geplant",
  seed: 20261212,
  factors: [
    { key: "lauf", label: "Lauf vor 17 Uhr", hypothesis: "Ein Lauf vor 17 Uhr hebt die Abendnote.", rule: "Lauf vor 17 Uhr", control: "Kein Lauf", lag: 0, check: "manual", ruleDays: ["2026-12-14", "2026-12-15"], kept: {} },
    { key: "protein", label: "Protein ab 120 g", hypothesis: "Protein hebt die Note am Folgetag.", rule: "Mindestens 120 g", control: "Höchstens 90 g", lag: 1, check: "protein:120:90", ruleDays: ["2026-12-13"], kept: {} },
  ],
  results: [],
};

test("experiment.set creates a note without digits in the name, with flat properties and the plan", async () => {
  const { ctx, vault } = ctxWith();
  await applyEvent(ctx, { id: "ev-0001-aaaa", ts: "1", type: "experiment.set", experimentId: experiment.experimentId!, experiment });
  const path = `${E}/Experiment Lauf und Protein.md`;
  const content = vault.files.get(path)!;
  assert.ok(content, "note exists");
  const f = fm(content);
  assert.equal(f.type, "experiment");
  assert.equal(f.tagwerk_id, "exp-0001-aaaa");
  assert.deepEqual(f.faktoren, ["lauf", "protein"]);
  assert.equal(f.protein_versatz, 1);
  assert.equal(f.protein_pruefung, "protein:120:90");
  assert.deepEqual(f.lauf_regeltage, ["2026-12-14", "2026-12-15"]);
  assert.equal(f.los_seed, "20261212");
  assert.ok(findExperimentBlock(splitFrontmatter(content).body));
  assert.match(content, /\| 14\.12\. \| Mo \| Regel \| Kontrolle \|/);

  // Compliance and the result rewrite the same note, found by tagwerk_id.
  const done: Experiment = {
    ...experiment,
    status: "ausgewertet",
    factors: [{ ...experiment.factors[0], kept: { "2026-12-14": true, "2026-12-13": false } }, experiment.factors[1]],
    results: [{ key: "lauf", diff: 0.94, lo: 0.41, hi: 1.38, nRule: 7, nControl: 7, verdict: "bestaetigt" }],
  };
  await applyEvent(ctx, { id: "ev-0002-aaaa", ts: "2", type: "experiment.set", experimentId: experiment.experimentId!, experiment: done });
  assert.equal([...vault.files.keys()].filter((k) => k.startsWith(E)).length, 1);
  const after = vault.files.get(path)!;
  const g = fm(after);
  assert.equal(g.status, "ausgewertet");
  assert.deepEqual(g.lauf_eingehalten, ["2026-12-14"]);
  assert.deepEqual(g.lauf_nicht_eingehalten, ["2026-12-13"]);
  assert.equal(g.lauf_ergebnis, "+0,9 (+0,4 bis +1,4), bestätigt");
  assert.match(after, /Regel, eingehalten/);
  assert.match(after, /\[!success\] Ergebnis/);
});

test("a hand-written experiment note keeps its text; the app only updates the properties", async () => {
  const hand = "---\ntitle: Experiment Lauf und Protein\ntype: experiment\nstart: 2026-12-13\nende: 2026-12-26\nlauf_messung: rating am selben Tag\nlauf_regeltage:\n  - \"2026-12-14\"\nprotein_messung: rating am Folgetag\nprotein_regeltage:\n  - \"2026-12-13\"\n---\n# Mein Text\n\nBleibt stehen.\n";
  const path = `${E}/Experiment Lauf und Protein.md`;
  const { ctx, vault } = ctxWith({ [path]: hand });
  const parsed = parseExperiment(path, fm(hand) as never)!;
  assert.equal(parsed.experimentId, null);
  assert.deepEqual(parsed.factors.map((f) => [f.key, f.lag, f.check]), [["lauf", 0, "manual"], ["protein", 1, "manual"]]);
  const changed: Experiment = { ...parsed, factors: [{ ...parsed.factors[0], kept: { "2026-12-14": true } }, parsed.factors[1]] };
  await applyEvent(ctx, { id: "ev-0003-aaaa", ts: "3", type: "experiment.set", path, experiment: changed });
  const after = vault.files.get(path)!;
  assert.match(after, /# Mein Text\n\nBleibt stehen\./);
  assert.ok(!findExperimentBlock(splitFrontmatter(after).body), "no block added to a hand-written note");
  assert.deepEqual(fm(after).lauf_eingehalten, ["2026-12-14"]);
});

test("experiment validation and file names", () => {
  assert.throws(() => validateEvent({ id: "ev-0004-aaaa", ts: "4", type: "experiment.set", experiment: { ...experiment, factors: [] } } as never), /factors/);
  assert.throws(() => validateEvent({ id: "ev-0005-aaaa", ts: "5", type: "experiment.set", experiment: { ...experiment, end: "2026-12-01" } } as never), /start\/end/);
  assert.throws(() => validateEvent({ id: "ev-0006-aaaa", ts: "6", type: "experiment.set", experiment: { ...experiment, factors: [{ ...experiment.factors[0], check: "rm -rf" }] } } as never), /check/);
  validateEvent({ id: "ev-0007-aaaa", ts: "7", type: "experiment.set", experiment } as never);
  assert.equal(experimentFileName({ ...experiment, name: null, factors: [{ ...experiment.factors[0], key: "lauf17" }, experiment.factors[1]] }), "Experiment Lauf und Protein");
  assert.equal(experimentFileName({ ...experiment, name: "Handy ab 22 Uhr" }), "Handy ab Uhr");
});

const workout: Workout = {
  workoutId: "wo-0001-aaaa",
  date: "2026-12-12",
  start: "17:30",
  minutes: 65,
  lead: "bankdruecken",
  exercises: [
    { id: "x1", exerciseId: "bankdruecken", name: "Bankdrücken", equipment: "langhantel", primary: ["brust"], secondary: ["schulterVorne", "trizeps"],
      sets: [{ kg: 40, reps: 10, warmup: true }, { kg: 62.5, reps: 7, warmup: false }, { kg: 62.5, reps: 6, warmup: false }] },
    { id: "x2", exerciseId: "butterfly", name: "Butterfly", equipment: "maschine", machine: "Gym80", setting: "Sitz 4", primary: ["brust"], secondary: ["schulterVorne"],
      sets: [{ kg: 45, reps: 12, warmup: false }] },
  ],
};

test("workout.set writes the gym note with sums, a second training gets -2, delete goes to the trash", async () => {
  const { ctx, vault } = ctxWith();
  await applyEvent(ctx, { id: "wo-ev-0001-a", ts: "1", type: "workout.set", workoutId: workout.workoutId, date: workout.date, workout });
  const path = `${GYM}/2026-12-12.md`;
  const content = vault.files.get(path)!;
  const f = fm(content);
  assert.equal(f.saetze, 3);
  assert.equal(f.volumen, "1353");
  assert.equal(f.leituebung, "Bankdrücken 62,5 × 7");
  assert.equal(f.e1rm, "77.1");
  assert.deepEqual(f.muskeln, ["Brust", "Vordere Schulter", "Trizeps"]);
  assert.match(content, /\| Bankdrücken \(Leitübung\) \| – \| \(40 × 10\), 62,5 × 7, 62,5 × 6 \| 62,5 × 7 \| 77,1 kg \|/);
  assert.match(content, /\| Butterfly \| Gym80, Sitz 4 \|/);
  assert.equal(findGymBlock(splitFrontmatter(content).body)?.workout?.exercises.length, 2);

  const second: Workout = { ...workout, workoutId: "wo-0002-aaaa", start: "19:00", lead: null, exercises: [workout.exercises[1]] };
  await applyEvent(ctx, { id: "wo-ev-0002-a", ts: "2", type: "workout.set", workoutId: second.workoutId, date: second.date, workout: second });
  assert.ok(vault.files.has(`${GYM}/2026-12-12-2.md`));

  const changed: Workout = { ...workout, exercises: [workout.exercises[0]] };
  await applyEvent(ctx, { id: "wo-ev-0003-a", ts: "3", type: "workout.set", workoutId: workout.workoutId, date: workout.date, workout: changed });
  assert.deepEqual(fm(vault.files.get(path)!).uebungen, ["Bankdrücken"]);

  const snap = await buildSnapshot(ctx, { snapshotDays: 10, textDays: 10, pluginVersion: "1.5.0", applied: [], errors: [], lastIngestAt: null });
  assert.equal(snap.workouts.length, 2);
  assert.equal(snap.workouts[0].path, path);
  assert.ok(snap.features.includes("gym") && snap.features.includes("labor"));

  await applyEvent(ctx, { id: "wo-ev-0004-a", ts: "4", type: "workout.set", workoutId: workout.workoutId, date: workout.date, deleted: true });
  assert.ok(!vault.files.has(path));
  assert.deepEqual(vault.trashed, [path]);
});

test("workout validation", () => {
  assert.throws(() => validateEvent({ id: "wo-ev-0005-a", ts: "5", type: "workout.set", workoutId: "wo-0003-aaaa", date: "2026-12-12", workout: { ...workout, exercises: [{ ...workout.exercises[0], primary: ["herz"] }] } } as never), /muscle/);
  assert.throws(() => validateEvent({ id: "wo-ev-0006-a", ts: "6", type: "workout.set", workoutId: "wo-0003-aaaa", date: "2026-12-12", workout: { ...workout, exercises: [{ ...workout.exercises[0], sets: [{ kg: -5, reps: 3, warmup: false }] }] } } as never), /kg/);
  validateEvent({ id: "wo-ev-0007-a", ts: "7", type: "workout.set", workoutId: "wo-0003-aaaa", date: "2026-12-12", deleted: true } as never);
});

test("the snapshot lists experiments, newest first", async () => {
  const { ctx } = ctxWith();
  await applyEvent(ctx, { id: "ev-0010-aaaa", ts: "1", type: "experiment.set", experimentId: experiment.experimentId!, experiment });
  await applyEvent(ctx, { id: "ev-0011-aaaa", ts: "2", type: "experiment.set", experimentId: "exp-0002-aaaa", experiment: { ...experiment, experimentId: "exp-0002-aaaa", name: "Experiment Gym", start: "2027-01-04", end: "2027-01-17" } });
  const snap = await buildSnapshot(ctx, { snapshotDays: 10, textDays: 10, pluginVersion: "1.5.0", applied: [], errors: [], lastIngestAt: null });
  assert.deepEqual(snap.experiments.map((e) => e.experimentId), ["exp-0002-aaaa", "exp-0001-aaaa"]);
  assert.equal(snap.experiments[1].factors[1].lag, 1);
});
