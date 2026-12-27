import { readFileSync, writeFileSync } from "node:fs";
import { readdir, stat } from "node:fs/promises";
import { homedir } from "node:os";
import { join } from "node:path";

const skipped = new Set([
  "node_modules",
  "build",
  "dist",
  "target",
  "vendor",
  "Library",
  "Movies",
  "Music",
  "Pictures",
]);
const maxDepth = 4;
const maxFolders = 20_000;
const maxResults = 50;
const maxRecent = 20;
const scanTtl = 30_000;
// The phone gives up on a search after 10 s.
const scanBudget = 6_000;

/** A dead network mount never answers; give up on it rather than on the search. */
function within<T>(work: Promise<T>, fallback: T, ms = 2_000): Promise<T> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  const gaveUp = new Promise<T>((done) => (timer = setTimeout(done, ms, fallback)));
  return Promise.race([work.catch(() => fallback), gaveUp]).finally(() => clearTimeout(timer));
}

async function scan(root: string): Promise<string[]> {
  const found: string[] = [];
  let level = [root];
  const deadline = Date.now() + scanBudget;
  for (let depth = 0; depth < maxDepth && level.length > 0; depth++) {
    const next: string[] = [];
    for (const dir of level) {
      const left = deadline - Date.now();
      if (left <= 0) return found;
      const read = readdir(dir, { withFileTypes: true });
      const entries = await within(read, [], Math.min(2_000, left));
      for (const entry of entries) {
        if (!entry.isDirectory() || entry.name.startsWith(".") || skipped.has(entry.name)) continue;
        const path = join(dir, entry.name);
        next.push(path);
        if (found.push(path) >= maxFolders) return found;
      }
    }
    level = next;
  }
  return found;
}

function isSubsequence(term: string, text: string) {
  let at = 0;
  for (const char of text) if (char === term[at]) at++;
  return at === term.length;
}

function score(path: string, terms: string[]): number | null {
  const full = path.toLowerCase();
  const name = full.slice(full.lastIndexOf("/") + 1);
  let total = 0;
  for (const term of terms) {
    if (name.startsWith(term)) total += 5;
    else if (name.includes(term)) total += 4;
    else if (isSubsequence(term, name)) total += 3;
    else if (full.includes(term)) total += 2;
    else if (isSubsequence(term, full)) total += 1;
    else return null;
  }
  return total;
}

const isDirectory = (path: string) =>
  within(
    stat(path).then((found) => found.isDirectory()),
    false,
  );

export function createFolders({ stateDir, home = homedir() }: { stateDir: string; home?: string }) {
  const recentFile = join(stateDir, "recent-folders.json");
  let recent: string[] = [];
  try {
    const stored: unknown = JSON.parse(readFileSync(recentFile, "utf8"));
    if (Array.isArray(stored)) recent = stored.filter((path) => typeof path === "string");
  } catch {
    // No history yet.
  }
  let cached: { at: number; folders: Promise<string[]> } | undefined;

  const expand = (path: string) =>
    path === "~" ? home : path.startsWith("~/") ? join(home, path.slice(2)) : path;
  const shorten = (path: string) =>
    path === home || path.startsWith(`${home}/`) ? `~${path.slice(home.length)}` : path;

  return {
    expand,
    remember(cwd: string) {
      if (recent[0] === cwd) return;
      recent = [cwd, ...recent.filter((path) => path !== cwd)].slice(0, maxRecent);
      try {
        writeFileSync(recentFile, JSON.stringify(recent), { mode: 0o600 });
      } catch {
        console.error("could not save recent folders");
      }
    },
    async search(query: string): Promise<string[]> {
      const typed = query.trim().replace(/(?<=.)\/+$/, "");
      // Asked first, so that reads stalled in the scan don't queue ahead of it.
      const typedExists = /^[~/]/.test(typed) ? isDirectory(expand(typed)) : undefined;
      if (!cached || Date.now() - cached.at > scanTtl) {
        cached = { at: Date.now(), folders: scan(home) };
      }
      const present = await Promise.all(recent.map(isDirectory));
      const all = new Set([...recent.filter((_, i) => present[i]), ...(await cached.folders)]);
      const terms = query.toLowerCase().split(/\s+/).filter(Boolean);
      const matches = [...all]
        .map((path) => ({ path: shorten(path), score: score(shorten(path), terms) }))
        .filter((match) => match.score !== null);
      // The sort is stable, so recent folders and then shallow ones lead among equal scores.
      matches.sort((a, b) => (b.score ?? 0) - (a.score ?? 0));
      const paths = matches.map((match) => match.path);
      if (await typedExists) {
        return [...new Set([shorten(expand(typed)), ...paths])].slice(0, maxResults);
      }
      return paths.slice(0, maxResults);
    },
  };
}
