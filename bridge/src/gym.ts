// Gym trainings: one note per training in the gym folder, YYYY-MM-DD.md like the run notes.
// Frontmatter with the sums for Dataview, a managed block with the sets, the app's data as a comment. Mirror of Strength.swift.
import type { Frontmatter } from "./vault";

export const GYM_START = "%% tagwerk:gym %%";
export const GYM_END = "%% /tagwerk:gym %%";
const DATA_OPEN = "%% tagwerk:gym-data";

export interface WorkoutSet {
  kg: number;
  reps: number;
  rir?: number | null;
  warmup: boolean;
}

export interface WorkoutExercise {
  id: string;
  exerciseId: string;
  name: string;
  equipment: string;
  machine?: string | null;
  setting?: string | null;
  primary: string[];
  secondary: string[];
  sets: WorkoutSet[];
  note?: string | null;
}

export interface Workout {
  workoutId: string;
  path?: string | null;
  date: string;
  start?: string | null;
  minutes?: number | null;
  exercises: WorkoutExercise[];
  notes?: string | null;
  lead?: string | null;
}

export const MUSCLE_LABEL: Record<string, string> = {
  brust: "Brust",
  schulterVorne: "Vordere Schulter",
  schulterSeite: "Seitliche Schulter",
  schulterHinten: "Hintere Schulter",
  bizeps: "Bizeps",
  trizeps: "Trizeps",
  unterarme: "Unterarme",
  bauch: "Bauch",
  seitlicherBauch: "Seitlicher Bauch",
  obererRuecken: "Oberer Rücken",
  latissimus: "Latissimus",
  untererRuecken: "Unterer Rücken",
  gesaess: "Gesäß",
  quadrizeps: "Quadrizeps",
  beinbeuger: "Beinbeuger",
  adduktoren: "Adduktoren",
  waden: "Waden",
};

const EQUIPMENT = new Set(["langhantel", "kurzhantel", "maschine", "kabel", "koerpergewicht", "sonstiges"]);
const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;
const line = (s: unknown, max: number) => s == null || (typeof s === "string" && s.length <= max && !/[\r\n]/.test(s));

export function workoutProblem(w: unknown): string | null {
  if (!w || typeof w !== "object") return "kein Objekt";
  const x = w as Workout;
  if (typeof x.workoutId !== "string" || !/^[A-Za-z0-9-]{8,64}$/.test(x.workoutId)) return "workoutId";
  if (typeof x.date !== "string" || !DATE_RE.test(x.date)) return "date";
  if (x.start != null && (typeof x.start !== "string" || !/^\d{2}:\d{2}$/.test(x.start))) return "start";
  if (x.minutes != null && (!Number.isInteger(x.minutes) || x.minutes < 0 || x.minutes > 600)) return "minutes";
  if (!line(x.notes, 2000)) return "notes";
  if (!Array.isArray(x.exercises) || x.exercises.length > 40) return "exercises";
  for (const e of x.exercises) {
    if (!e || typeof e !== "object") return "exercise";
    if (typeof e.name !== "string" || !e.name.trim() || !line(e.name, 100)) return "exercise.name";
    if (typeof e.exerciseId !== "string" || !/^[A-Za-z0-9_-]{1,60}$/.test(e.exerciseId)) return "exercise.exerciseId";
    if (!EQUIPMENT.has(e.equipment)) return "exercise.equipment";
    if (!line(e.machine, 100) || !line(e.setting, 100) || !line(e.note, 300)) return "exercise.text";
    for (const m of [...(e.primary ?? []), ...(e.secondary ?? [])]) if (!(m in MUSCLE_LABEL)) return "exercise.muscle";
    if (!Array.isArray(e.sets) || e.sets.length > 30) return "exercise.sets";
    for (const s of e.sets) {
      if (!s || typeof s.kg !== "number" || !Number.isFinite(s.kg) || s.kg < 0 || s.kg > 1000) return "set.kg";
      if (!Number.isInteger(s.reps) || s.reps < 0 || s.reps > 200) return "set.reps";
      if (s.rir != null && (!Number.isInteger(s.rir) || s.rir < 0 || s.rir > 10)) return "set.rir";
      if (typeof s.warmup !== "boolean") return "set.warmup";
    }
  }
  return null;
}

const de = (x: number, digits = 1) => {
  const r = Math.round(x * 10 ** digits) / 10 ** digits;
  return (Number.isInteger(r) ? String(r) : r.toFixed(digits)).replace(".", ",");
};
const working = (e: WorkoutExercise) => e.sets.filter((s) => !s.warmup && s.reps > 0);
const e1rm = (s: WorkoutSet) => (s.kg > 0 && s.reps >= 1 && s.reps <= 12 ? (s.reps === 1 ? s.kg : s.kg * (1 + s.reps / 30)) : null);
const topSet = (e: WorkoutExercise) => working(e).reduce<WorkoutSet | null>((best, s) => ((e1rm(s) ?? 0) > (best ? e1rm(best) ?? 0 : -1) ? s : best), null);
// Up to two decimals, so 1,25-kg plates stay exact: "61,25", "62,5", "60".
const kgText = (x: number) => String(Math.round(x * 100) / 100).replace(".", ",");
const setText = (s: WorkoutSet) => (s.kg > 0 ? `${kgText(s.kg)} × ${s.reps}` : `${s.reps} Wdh.`);

export function setsPerMuscle(w: Workout): Record<string, number> {
  const out: Record<string, number> = {};
  for (const e of w.exercises) {
    const n = working(e).length;
    if (!n) continue;
    for (const m of e.primary) out[m] = (out[m] ?? 0) + n;
    for (const m of e.secondary) if (!e.primary.includes(m)) out[m] = (out[m] ?? 0) + n / 2;
  }
  return out;
}

export function renderGymVisible(w: Workout): string {
  const lines: string[] = [];
  const total = w.exercises.reduce((a, e) => a + working(e).length, 0);
  const volume = w.exercises.reduce((a, e) => a + working(e).reduce((b, s) => b + s.kg * s.reps, 0), 0);
  lines.push(`${w.start ? `Beginn ${w.start}, ` : ""}${w.minutes ? `${w.minutes} Minuten, ` : ""}${total} Arbeitssätze, ${de(volume, 0)} kg bewegt.`);
  lines.push("");
  lines.push("| Übung | Maschine, Einstellung | Sätze | Bester Satz | e1RM |");
  lines.push("| --- | --- | --- | --- | --- |");
  for (const e of w.exercises) {
    const top = topSet(e);
    const est = top ? e1rm(top) : null;
    const where = [e.machine, e.setting].filter((x) => x && x.trim()).join(", ");
    const sets = e.sets.map((s) => (s.warmup ? `(${setText(s)})` : setText(s))).join(", ");
    const lead = w.lead && w.lead === e.exerciseId ? " (Leitübung)" : "";
    lines.push(`| ${e.name.replace(/\|/g, "/")}${lead} | ${where.replace(/\|/g, "/") || "–"} | ${sets || "–"} | ${top ? setText(top) : "–"} | ${est ? `${de(est)} kg` : "–"} |`);
  }
  const muscles = Object.entries(setsPerMuscle(w)).sort((a, b) => b[1] - a[1]);
  if (muscles.length) {
    lines.push("");
    lines.push(`Muskeln (Arbeitssätze, Nebenmuskeln halb): ${muscles.map(([m, n]) => `${MUSCLE_LABEL[m] ?? m} ${de(n)}`).join(", ")}`);
  }
  if (w.notes?.trim()) {
    lines.push("");
    lines.push(w.notes.trim());
  }
  return lines.join("\n");
}

export function renderGymBlock(w: Workout): string {
  const data = { v: 1, workout: { ...w, path: undefined } };
  return `${GYM_START}\n${renderGymVisible(w)}\n\n${DATA_OPEN}\n${JSON.stringify(data)}\n%%\n${GYM_END}`;
}

export function findGymBlock(body: string): { start: number; end: number; workout: Workout | null } | null {
  const s = body.indexOf(GYM_START);
  if (s < 0) return null;
  const e = body.indexOf(GYM_END, s + GYM_START.length);
  if (e < 0) return null;
  const inner = body.slice(s + GYM_START.length, e);
  const d = inner.indexOf(DATA_OPEN);
  let workout: Workout | null = null;
  if (d >= 0) {
    const after = inner.slice(d + DATA_OPEN.length);
    const close = after.lastIndexOf("%%");
    try {
      const parsed = JSON.parse((close >= 0 ? after.slice(0, close) : after).trim()) as { workout?: Workout };
      if (parsed?.workout && Array.isArray(parsed.workout.exercises)) workout = parsed.workout;
    } catch {
      workout = null;
    }
  }
  return { start: s, end: e + GYM_END.length, workout };
}

/** Sums for Dataview and the properties panel. */
export function gymFrontmatter(fm: Frontmatter, w: Workout): void {
  const total = w.exercises.reduce((a, e) => a + working(e).length, 0);
  const volume = w.exercises.reduce((a, e) => a + working(e).reduce((b, s) => b + s.kg * s.reps, 0), 0);
  fm.date = w.date;
  fm.type = "training";
  if (w.start) fm.start = w.start;
  else delete fm.start;
  if (w.minutes) fm.dauer = w.minutes;
  else delete fm.dauer;
  fm.saetze = total;
  fm.volumen = String(Math.round(volume));
  fm.uebungen = w.exercises.map((e) => e.name);
  fm.muskeln = Object.entries(setsPerMuscle(w)).sort((a, b) => b[1] - a[1]).map(([m]) => MUSCLE_LABEL[m] ?? m);
  const lead = w.lead ? w.exercises.find((e) => e.exerciseId === w.lead) : undefined;
  const top = lead ? topSet(lead) : null;
  const est = top ? e1rm(top) : null;
  if (lead && top) {
    fm.leituebung = `${lead.name} ${setText(top)}`;
    if (est) fm.e1rm = est.toFixed(1);
  } else {
    delete fm.leituebung;
    delete fm.e1rm;
  }
  fm.tagwerk_id = w.workoutId;
}

export function newGymNote(w: Workout): string {
  return `---\n---\n# Training am ${Number(w.date.slice(8, 10))}.${Number(w.date.slice(5, 7))}.\n\n${renderGymBlock(w)}\n`;
}
