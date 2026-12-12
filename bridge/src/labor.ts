// Experiments of the Labor: one note per experiment, frontmatter for Obsidian and the app,
// a managed block with plan and result for reading. Mirror of Labor.swift.
import type { Frontmatter } from "./vault";

export const EXPERIMENT_START = "%% tagwerk:experiment %%";
export const EXPERIMENT_END = "%% /tagwerk:experiment %%";

export interface ExperimentFactor {
  key: string;
  label: string;
  hypothesis: string;
  rule: string;
  control: string;
  /** 0: rating of the same day, 1: of the next day */
  lag: number;
  /** "manual", "habit:<key>", "protein:<min>:<max>" */
  check: string;
  ruleDays: string[];
  kept: Record<string, boolean>;
}

export interface FactorResult {
  key: string;
  diff: number;
  lo: number;
  hi: number;
  nRule: number;
  nControl: number;
  /** "bestaetigt", "widerlegt", "unklar", "keinHinweis" */
  verdict: string;
}

export interface Experiment {
  experimentId: string | null;
  path?: string | null;
  title: string;
  created: string;
  start: string;
  end: string;
  status: string;
  seed?: number | string | null;
  factors: ExperimentFactor[];
  results?: FactorResult[];
  origin?: string | null;
  /** File name without digits, chosen by the app: "Experiment Lauf und Protein". */
  name?: string | null;
}

const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;
const KEY_RE = /^[a-z][a-z0-9_]{0,30}$/;
const isDate = (s: unknown): s is string => typeof s === "string" && DATE_RE.test(s);

const VERDICT_LABEL: Record<string, string> = {
  bestaetigt: "bestätigt",
  widerlegt: "widerlegt",
  unklar: "unklar, wird verlängert",
  keinHinweis: "kein Hinweis auf Wirkung",
};

const WEEKDAYS = ["So", "Mo", "Di", "Mi", "Do", "Fr", "Sa"];

function addDays(date: string, n: number): string {
  const d = new Date(`${date}T12:00:00Z`);
  d.setUTCDate(d.getUTCDate() + n);
  return d.toISOString().slice(0, 10);
}

export function experimentDays(e: Pick<Experiment, "start" | "end">): string[] {
  const out: string[] = [];
  for (let d = e.start; d <= e.end && out.length < 400; d = addDays(d, 1)) out.push(d);
  return out;
}

const de = (x: number, digits = 1) => x.toFixed(digits).replace(".", ",").replace("-", "−");
const signed = (x: number) => {
  const r = Math.round(x * 10) / 10;
  if (r === 0) return "±0,0";
  return (r > 0 ? "+" : "−") + de(Math.abs(r));
};
const deDate = (d: string) => `${Number(d.slice(8, 10))}.${Number(d.slice(5, 7))}.`;

/** Problem with an experiment from the app, or null. */
export function experimentProblem(e: unknown): string | null {
  if (!e || typeof e !== "object") return "kein Objekt";
  const x = e as Experiment;
  if (typeof x.title !== "string" || !x.title.trim() || x.title.length > 200 || /[\r\n]/.test(x.title)) return "title";
  if (!isDate(x.start) || !isDate(x.end) || x.end < x.start) return "start/end";
  if (experimentDays(x).length > 120) return "zu lang";
  if (x.experimentId != null && (typeof x.experimentId !== "string" || !/^[A-Za-z0-9-]{8,64}$/.test(x.experimentId))) return "experimentId";
  if (typeof x.status !== "string" || !/^[a-z]{1,20}$/.test(x.status)) return "status";
  if (x.name != null && (typeof x.name !== "string" || x.name.length > 100 || /[\r\n/\\]/.test(x.name))) return "name";
  if (!Array.isArray(x.factors) || x.factors.length < 1 || x.factors.length > 4) return "factors";
  const keys = new Set<string>();
  for (const f of x.factors) {
    if (!f || typeof f !== "object" || typeof f.key !== "string" || !KEY_RE.test(f.key) || keys.has(f.key)) return "factor.key";
    keys.add(f.key);
    for (const k of ["label", "hypothesis", "rule", "control"] as const) {
      const v = f[k];
      if (typeof v !== "string" || v.length > 300 || /[\r\n]/.test(v)) return `factor.${k}`;
    }
    if (f.lag !== 0 && f.lag !== 1) return "factor.lag";
    if (typeof f.check !== "string" || !/^(manual|habit:[A-Za-z0-9_-]{1,40}|protein:\d{1,3}(\.\d+)?:\d{1,3}(\.\d+)?)$/.test(f.check)) return "factor.check";
    if (!Array.isArray(f.ruleDays) || !f.ruleDays.every(isDate)) return "factor.ruleDays";
    if (f.kept == null || typeof f.kept !== "object" || !Object.entries(f.kept).every(([d, v]) => isDate(d) && typeof v === "boolean")) return "factor.kept";
  }
  for (const r of x.results ?? []) {
    if (!r || typeof r !== "object" || !keys.has(r.key)) return "results";
    for (const k of ["diff", "lo", "hi"] as const) if (typeof r[k] !== "number" || !Number.isFinite(r[k])) return `results.${k}`;
    if (!(r.verdict in VERDICT_LABEL)) return "results.verdict";
  }
  return null;
}

/** Writes the experiment into the frontmatter; flat keys, so Obsidian's properties panel shows them. */
export function experimentFrontmatter(fm: Frontmatter, e: Experiment, today: string): void {
  fm.title = e.title;
  const tags = Array.isArray(fm.tags) ? (fm.tags as unknown[]).map(String) : [];
  if (!tags.includes("experiment")) tags.push("experiment");
  fm.tags = tags;
  fm.type = "experiment";
  if (!fm.created) fm.created = e.created || today;
  fm.updated = today;
  fm.status = e.status;
  if (e.experimentId) fm.tagwerk_id = e.experimentId;
  fm.start = e.start;
  fm.ende = e.end;
  fm.tage = "alle";
  fm.zielgroesse = "rating";
  if (e.seed != null && e.seed !== "") fm.los_seed = String(e.seed);
  fm.faktoren = e.factors.map((f) => f.key);
  for (const f of e.factors) {
    const k = f.key;
    fm[`${k}_name`] = f.label;
    fm[`${k}_hypothese`] = f.hypothesis;
    fm[`${k}_regel`] = f.rule;
    fm[`${k}_kontrolle`] = f.control;
    fm[`${k}_messung`] = f.lag === 1 ? "rating am Folgetag" : "rating am selben Tag";
    fm[`${k}_versatz`] = f.lag;
    fm[`${k}_pruefung`] = f.check;
    fm[`${k}_regeltage`] = [...f.ruleDays].sort();
    const kept = Object.entries(f.kept ?? {}).sort(([a], [b]) => a.localeCompare(b));
    fm[`${k}_eingehalten`] = kept.filter(([, v]) => v).map(([d]) => d);
    fm[`${k}_nicht_eingehalten`] = kept.filter(([, v]) => !v).map(([d]) => d);
    const r = (e.results ?? []).find((x) => x.key === k);
    if (r) {
      fm[`${k}_unterschied`] = Number(r.diff.toFixed(2));
      fm[`${k}_intervall`] = [Number(r.lo.toFixed(2)), Number(r.hi.toFixed(2))];
      fm[`${k}_urteil`] = r.verdict;
      fm[`${k}_ergebnis`] = `${signed(r.diff)} (${signed(r.lo)} bis ${signed(r.hi)}), ${VERDICT_LABEL[r.verdict] ?? r.verdict}`;
    } else {
      for (const s of ["unterschied", "intervall", "urteil", "ergebnis"]) delete fm[`${k}_${s}`];
    }
  }
}

const str = (v: unknown): string | null => {
  if (v === null || v === undefined) return null;
  if (typeof v === "string") return v.trim() || null;
  if (typeof v === "number" || typeof v === "boolean") return String(v);
  if (v instanceof Date && !isNaN(v.getTime())) return v.toISOString().slice(0, 10);
  return null;
};
const dateList = (v: unknown): string[] => (Array.isArray(v) ? v.map((x) => str(x)?.slice(0, 10) ?? "").filter(isDate).sort() : []);

/** Reads an experiment note, also one written by hand (factors are then found by their "_regeltage" lists). */
export function parseExperiment(path: string, fm: Frontmatter): Experiment | null {
  if (str(fm.type) !== "experiment" && !(Array.isArray(fm.tags) && (fm.tags as unknown[]).map(String).includes("experiment"))) return null;
  const start = str(fm.start)?.slice(0, 10);
  const end = (str(fm.ende) ?? str(fm.end))?.slice(0, 10);
  if (!isDate(start) || !isDate(end) || end < start) return null;
  let keys = Array.isArray(fm.faktoren) ? (fm.faktoren as unknown[]).map((k) => str(k) ?? "").filter((k) => KEY_RE.test(k)) : [];
  if (!keys.length) keys = Object.keys(fm).filter((k) => k.endsWith("_regeltage")).map((k) => k.slice(0, -"_regeltage".length)).filter((k) => KEY_RE.test(k));
  const factors: ExperimentFactor[] = [];
  const results: FactorResult[] = [];
  for (const k of keys) {
    const measure = str(fm[`${k}_messung`]) ?? "";
    const lagRaw = fm[`${k}_versatz`];
    const lag = lagRaw === 1 || lagRaw === "1" || (lagRaw == null && /folgetag/i.test(measure)) ? 1 : 0;
    const kept: Record<string, boolean> = {};
    for (const d of dateList(fm[`${k}_eingehalten`])) kept[d] = true;
    for (const d of dateList(fm[`${k}_nicht_eingehalten`])) kept[d] = false;
    const check = str(fm[`${k}_pruefung`]) ?? "manual";
    factors.push({
      key: k,
      label: str(fm[`${k}_name`]) ?? k.charAt(0).toUpperCase() + k.slice(1),
      hypothesis: str(fm[`${k}_hypothese`]) ?? "",
      rule: str(fm[`${k}_regel`]) ?? "",
      control: str(fm[`${k}_kontrolle`]) ?? "",
      lag,
      check,
      ruleDays: dateList(fm[`${k}_regeltage`]),
      kept,
    });
    const verdict = str(fm[`${k}_urteil`]);
    const diff = Number(fm[`${k}_unterschied`]);
    const iv = fm[`${k}_intervall`];
    if (verdict && verdict in VERDICT_LABEL && Number.isFinite(diff) && Array.isArray(iv) && iv.length === 2) {
      results.push({ key: k, diff, lo: Number(iv[0]), hi: Number(iv[1]), nRule: 0, nControl: 0, verdict });
    }
  }
  if (!factors.length) return null;
  const name = path.slice(path.lastIndexOf("/") + 1).replace(/\.md$/i, "");
  return {
    experimentId: str(fm.tagwerk_id),
    path,
    title: str(fm.title) ?? name,
    created: str(fm.created)?.slice(0, 10) ?? start,
    start,
    end,
    status: str(fm.status) ?? "geplant",
    seed: str(fm.los_seed),
    factors,
    results,
    origin: str(fm.tagwerk_id) ? "app" : "vault",
    name,
  };
}

/** The readable part: what is tested, the lot of every day, the result once evaluated. */
export function renderExperimentVisible(e: Experiment): string {
  const lines: string[] = [];
  const days = experimentDays(e);
  lines.push("> [!abstract] Worum es geht");
  lines.push(`> ${e.factors.length > 1 ? `${e.factors.length} Vermutungen laufen gleichzeitig` : "Eine Vermutung läuft"} über ${days.length} Tage, vom ${deDate(e.start)} bis ${deDate(e.end)}. Für jeden Tag ist ${e.factors.length > 1 ? "für jede Vermutung unabhängig " : ""}gelost, ob er ein Regel- oder ein Kontrolltag ist. Die App erinnert morgens daran und wertet am Ende aus.`);
  lines.push("");
  for (const f of e.factors) {
    lines.push(`> [!info] ${f.label}`);
    lines.push(`> **Vermutung:** ${f.hypothesis}`);
    lines.push(`> **Regeltag:** ${f.rule}`);
    lines.push(`> **Kontrolltag:** ${f.control}`);
    lines.push(`> **Gemessen:** \`rating\` ${f.lag === 1 ? "am Folgetag" : "am selben Tag"}`);
    lines.push("");
  }
  lines.push("| Datum | Tag | " + e.factors.map((f) => f.label).join(" | ") + " |");
  lines.push("| --- | --- | " + e.factors.map(() => "---").join(" | ") + " |");
  for (const d of days) {
    const wd = WEEKDAYS[new Date(`${d}T12:00:00Z`).getUTCDay()];
    const cells = e.factors.map((f) => {
      const lot = f.ruleDays.includes(d) ? "Regel" : "Kontrolle";
      const k = f.kept?.[d];
      return k === undefined ? lot : `${lot}, ${k ? "eingehalten" : "nicht eingehalten"}`;
    });
    lines.push(`| ${deDate(d)} | ${wd} | ${cells.join(" | ")} |`);
  }
  const results = e.results ?? [];
  if (results.length) {
    lines.push("");
    lines.push("> [!success] Ergebnis");
    for (const r of results) {
      const f = e.factors.find((x) => x.key === r.key);
      lines.push(`> **${f?.label ?? r.key}:** ${signed(r.diff)} (95-%-Intervall ${signed(r.lo)} bis ${signed(r.hi)}), ${r.nRule} gegen ${r.nControl} Tage: ${VERDICT_LABEL[r.verdict] ?? r.verdict}.`);
    }
  }
  lines.push("");
  lines.push("> [!important] Entscheidungsregel, vorab festgelegt");
  lines.push("> Gewertet wird nach Los, auch an Tagen, an denen die Regel nicht eingehalten wurde. Intervall über null: bestätigt, als Hebel für zwölf Wochen. Unter null: widerlegt. Enthält null und Unterschied ab +0,5: um 14 Tage verlängern. Sonst: kein Hinweis.");
  return lines.join("\n");
}

export function renderExperimentBlock(e: Experiment): string {
  return `${EXPERIMENT_START}\n${renderExperimentVisible(e)}\n${EXPERIMENT_END}`;
}

export function findExperimentBlock(body: string): { start: number; end: number } | null {
  const s = body.indexOf(EXPERIMENT_START);
  if (s < 0) return null;
  const e = body.indexOf(EXPERIMENT_END, s + EXPERIMENT_START.length);
  if (e < 0) return null;
  return { start: s, end: e + EXPERIMENT_END.length };
}

/** File name without digits (vault rule): "Experiment Lauf und Protein". */
export function experimentFileName(e: Experiment): string {
  const raw = (e.name ?? "").trim() || `Experiment ${e.factors.map((f) => f.key.replace(/[0-9_]+/g, " ").trim()).filter(Boolean).map((k) => k.charAt(0).toUpperCase() + k.slice(1)).join(" und ")}`;
  return raw.replace(/[0-9]+/g, " ").replace(/\s+/g, " ").trim() || "Experiment";
}
