/**
 * Handwritten essays from Lernwerk (essay.page and essay.submit, plugin 1.6, feature "essays").
 *
 * The photos of the pages come first, one event each, because a file of the data repo must stay below 1 MB. The
 * submission then writes the note that shows them:
 *   Essays/<date> <title>.md            the task, the photos, room for the transcript and the feedback
 *   Essays/_Fotos/<essay id>/Seite 1.jpg
 * The folder of the photos starts with "_", so the copy for the app leaves them out: the app keeps its own.
 * Claude writes the feedback into the note on the PC, and the copy of the folder brings it back to the app.
 * Pure text helpers, no Obsidian imports.
 */
import type { EssaySubmitEvent } from "./protocol";

export const DEFAULT_ESSAYS_FOLDER = "Essays";
export const ESSAY_PHOTOS = "_Fotos";
export const ESSAY_ID_RE = /^[a-z0-9-]{8,64}$/;
/** JPEG as base64: about 540 KB of image, so the sealed file stays below the 1 MB the GitHub contents API returns. */
export const MAX_PAGE_CHARS = 720_000;
export const MAX_PAGES = 30;

const clean = (folder: string) => folder.replace(/\/+$/, "") || DEFAULT_ESSAYS_FOLDER;

export const essayPagePath = (folder: string, essayId: string, page: number) =>
  `${clean(folder)}/${ESSAY_PHOTOS}/${essayId}/Seite ${page}.jpg`;

/** "Essays/2026-12-31 Freiheit und Gleichheit.md"; `n` above 1 for a second essay of that name on that day. */
export function essayNotePath(folder: string, ev: Pick<EssaySubmitEvent, "date" | "title">, n = 1): string {
  const name = ev.title
    .normalize("NFC")
    // eslint-disable-next-line no-control-regex
    .replace(/[\\/:*?"<>|#^[\]\u0000-\u001f]/g, " ")
    .replace(/\s+/g, " ")
    .slice(0, 90)
    .replace(/[. ]+$/, "")
    .trim();
  return `${clean(folder)}/${ev.date} ${name || "Essay"}${n > 1 ? ` ${n}` : ""}.md`;
}

/** Is this note (its first lines are enough) the one of the essay? */
export const isEssayNote = (head: string, essayId: string) => new RegExp(`^essay:\\s*["']?${essayId}["']?\\s*$`, "m").test(head);

const quoted = (s: string) => `"${s.replace(/\\/g, "\\\\").replace(/"/g, '\\"').replace(/\s*\r?\n\s*/g, " ")}"`;

export function renderEssayNote(folder: string, ev: EssaySubmitEvent): string {
  const lines = [
    "---",
    `title: ${quoted(ev.title.trim())}`,
    "tags:",
    "  - essay",
    `  - essay/${ev.format}`,
    "type: essay",
    `essay: ${quoted(ev.essayId)}`,
    `created: ${ev.date}`,
    `thema: ${ev.promptId ? quoted(ev.promptId) : '""'}`,
    `format: ${ev.format}`,
    `sprache: ${ev.lang}`,
    `teil: ${ev.part}`,
    `minuten: ${ev.minutes ?? ""}`.trimEnd(),
    `seiten: ${ev.pages}`,
    "status: eingereicht",
    "---",
    "",
    `# ${ev.title.replace(/\s+/g, " ").trim()}`,
    "",
    "## Aufgabe",
    ev.prompt.trim(),
    "",
  ];
  if (ev.note?.trim()) lines.push("## Bemerkung", ev.note.trim(), "");
  lines.push("## Fotos");
  for (let i = 1; i <= ev.pages; i++) lines.push(`![[${essayPagePath(folder, ev.essayId, i)}]]`);
  lines.push("", "## Abschrift", "", "## Feedback", "");
  return lines.join("\n");
}
