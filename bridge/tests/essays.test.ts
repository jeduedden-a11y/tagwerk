import { test } from "node:test";
import assert from "node:assert/strict";
import yaml from "js-yaml";
import { applyEvent, DEFAULT_FITNESS_FOLDERS, type ApplyContext } from "../src/apply";
import { Bridge, emptyState } from "../src/bridge";
import { seal } from "../src/crypto";
import { essayNotePath, essayPagePath, MAX_PAGE_CHARS } from "../src/essays";
import { GitHubRepo } from "../src/github";
import { splitFrontmatter } from "../src/markdown";
import { DEFAULT_HABITS, FEATURES, validateEvent, type EssayPageEvent, type EssaySubmitEvent } from "../src/protocol";
import { emptyWikiState, exportWiki } from "../src/wiki";
import { FakeGitHub, FakeVault } from "./fakes";

const NOW = new Date(2026, 11, 31, 18, 0, 0);
const JPEG = new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3, 4]);
const ID = "3f2a9c10-1111-4222-8333-444455556666";

function ctxWith(files: Record<string, string> = {}): { ctx: ApplyContext; vault: FakeVault } {
  const vault = new FakeVault(files);
  return { vault, ctx: { vault, folders: { dailyFolder: "D", tasksFolder: "T", appointmentsFolder: "A", ...DEFAULT_FITNESS_FOLDERS, habits: DEFAULT_HABITS }, now: () => NOW } };
}

let counter = 0;
const id = () => `evt-essay-${String(++counter).padStart(4, "0")}`;
const page = (extra: Partial<EssayPageEvent> = {}): EssayPageEvent => ({
  id: id(), ts: "2026-12-31T17:00:00.000Z", type: "essay.page", essayId: ID, page: 1, image: Buffer.from(JPEG).toString("base64"), ...extra,
});
const submit = (extra: Partial<EssaySubmitEvent> = {}): EssaySubmitEvent => ({
  id: id(), ts: "2026-12-31T17:00:01.000Z", type: "essay.submit", essayId: ID, date: "2026-12-31",
  title: "Borders: \"arbitrary\" or not?", prompt: "“National borders are morally arbitrary.”\n\nExplain, argue against, discuss.",
  promptId: "ppe-borders", format: "tara", part: "ganz", lang: "en", minutes: 38, pages: 2, note: null, ...extra,
});

test("essays are announced and validated", () => {
  assert.ok((FEATURES as readonly string[]).includes("essays"));
  assert.doesNotThrow(() => validateEvent(page()));
  assert.doesNotThrow(() => validateEvent(submit()));
  assert.doesNotThrow(() => validateEvent(submit({ promptId: null, minutes: null, note: "Bitte auf den Schluss achten." })));
  assert.throws(() => validateEvent(page({ essayId: "../../boese" })), /essayId/);
  assert.throws(() => validateEvent(page({ page: 0 })), /page/);
  assert.throws(() => validateEvent(page({ image: "bm8ganBlZw==" })), /image/);
  assert.throws(() => validateEvent(page({ image: `/9j/${"A".repeat(MAX_PAGE_CHARS)}` })), /image/);
  assert.throws(() => validateEvent(submit({ format: "a/b" })), /format/);
  assert.throws(() => validateEvent(submit({ lang: "fr" as never })), /lang/);
  assert.throws(() => validateEvent(submit({ pages: 0 })), /pages/);
});

test("pages and submission become photos and a note", async () => {
  const { ctx, vault } = ctxWith();
  await applyEvent(ctx, page());
  await applyEvent(ctx, page({ page: 2 }));
  await applyEvent(ctx, submit());
  assert.deepEqual(vault.bins.get(`Essays/_Fotos/${ID}/Seite 2.jpg`), JPEG);
  const path = "Essays/2026-12-31 Borders arbitrary or not.md";
  const { yaml: head, body } = splitFrontmatter(await vault.read(path));
  const fm = yaml.load(head ?? "", { schema: yaml.CORE_SCHEMA }) as Record<string, unknown>;
  assert.equal(fm.title, 'Borders: "arbitrary" or not?');
  assert.equal(fm.essay, ID);
  assert.equal(fm.thema, "ppe-borders");
  assert.equal(fm.minuten, 38);
  assert.equal(fm.status, "eingereicht");
  assert.deepEqual(fm.tags, ["essay", "essay/tara"]);
  assert.match(body, /## Aufgabe\n“National borders/);
  assert.ok(body.includes(`![[Essays/_Fotos/${ID}/Seite 1.jpg]]\n![[Essays/_Fotos/${ID}/Seite 2.jpg]]`));
  assert.match(body, /## Abschrift\n\n## Feedback/);
});

test("sent twice changes nothing, a second essay of that name gets its own note", async () => {
  const { ctx, vault } = ctxWith();
  await applyEvent(ctx, page());
  await applyEvent(ctx, submit({ pages: 1 }));
  const path = essayNotePath("Essays", submit());
  await vault.process(path, (c) => c.replace("## Feedback\n", "## Feedback\nStarke These.\n"));
  await applyEvent(ctx, page({ image: Buffer.from([0xff, 0xd8, 0xff, 0xe0, 9]).toString("base64") }));
  await applyEvent(ctx, submit({ pages: 1 }));
  assert.match(await vault.read(path), /Starke These\./);
  assert.deepEqual(vault.bins.get(essayPagePath("Essays", ID, 1)), JPEG);
  await applyEvent(ctx, submit({ essayId: "aaaaaaaa-0000", minutes: null }));
  assert.ok(await vault.exists("Essays/2026-12-31 Borders arbitrary or not 2.md"));
});

test("the largest page still fits a file GitHub returns", async () => {
  const batch = JSON.stringify({ schema: 1, device: "Lernwerk", createdAt: NOW.toISOString(), events: [page({ image: `/9j/${"A".repeat(MAX_PAGE_CHARS - 4)}` })] });
  const sealed = await seal(batch, "geheim", "inbox", { salt: new Uint8Array(16), iterations: 100_000 });
  assert.ok(sealed.length < 1024 * 1024, String(sealed.length));
});

test("the whole way: inbox, vault, and the note without photos in the copy", async () => {
  const { ctx, vault } = ctxWith({ "02 Wiki/A.md": "a" });
  const gh = new FakeGitHub();
  const opts = { salt: new Uint8Array(16), iterations: 100_000 };
  const batches = [[page()], [submit({ pages: 1 })]];
  for (const [i, events] of batches.entries()) {
    const sealed = await seal(JSON.stringify({ schema: 1, device: "Lernwerk", createdAt: NOW.toISOString(), events }), "geheim", "inbox", opts);
    gh.put(`inbox/2026-12-31T17-00-0${i}.tw`, new TextEncoder().encode(sealed));
  }
  const bridge = new Bridge({
    ctx, http: gh.http, state: emptyState(), saveState: async () => {}, version: "1.6.0", retryDelayMs: 0,
    config: () => ({ owner: "o", repo: "r", branch: "main", token: "test-token", passphrase: "geheim", snapshotDays: 5, textDays: 5, iterations: 100_000 }),
  });
  const report = await bridge.sync();
  assert.equal(report.failedEvents, 0, report.message);
  assert.equal(report.appliedEvents, 2);
  assert.ok(vault.bins.has(essayPagePath("Essays", ID, 1)));
  const wiki = await exportWiki(vault, new GitHubRepo(gh.http, "o", "r", "test-token", "main", 0), emptyWikiState(), {
    folder: "02 Wiki", extraFolders: ["Bücher", "Essays"], passphrase: "geheim", seal: opts, now: NOW, force: true,
  });
  assert.equal(wiki.files, 2); // the wiki note and the essay, not its photo
});
