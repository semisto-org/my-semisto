import { generatePath, matchPath } from "react-router";
import query from "../../../config/legacy_query_params.json";
import table from "../../../config/legacy_screen_paths.json";

// The French addresses the screens had until 2026-12-30, and where they moved.
// Rails answers them with a 301 (app/middleware/legacy_path_redirect.rb reads the
// same table); this covers the links followed inside the app, such as an old
// address pasted in a message. The table is closed: a new screen is born English.
const staticSegments = (pattern: string) => pattern.split("/").filter((s) => s && !s.startsWith(":")).length;
export const LEGACY_PATHS = [...(table as [string, string][])].sort((a, b) => staticSegments(b[0]) - staticSegments(a[0]));

export function currentPathFor(pathname: string): string | null {
  for (const [old, current] of LEGACY_PATHS) {
    const match = matchPath({ path: old, caseSensitive: true }, pathname);
    if (match) return generatePath(current, match.params);
  }
  return null;
}

const NAMES = query.names as Record<string, string>;
const VALUES = query.values as Record<string, Record<string, string>>;

// The former names of the query parameters (`?piece=nouvelle`), and some of their
// values. A current name already there wins over its former one. An address with
// nothing old in it comes back untouched, encoding included.
export function currentSearchFor(search: string): string {
  const before = new URLSearchParams(search);
  const after = new URLSearchParams();
  let moved = false;
  for (const [name, value] of before) {
    // `roles[]=…`: a list keeps its brackets.
    const list = name.endsWith("[]") ? "[]" : "";
    const word = list ? name.slice(0, -2) : name;
    const current = Object.hasOwn(NAMES, word) ? NAMES[word]! : word;
    const renamed = current + list;
    if (renamed !== name) moved = true;
    if (renamed !== name && before.has(renamed)) continue;
    const translated = (Object.hasOwn(VALUES, current) && VALUES[current]![value]) || value;
    if (translated !== value) moved = true;
    after.append(renamed, translated);
  }
  const kept = after.toString();
  return moved ? (kept ? `?${kept}` : "") : search;
}

// The same for a whole address, its anchor kept.
export function currentAddressFor(address: string): string {
  const [, pathname, search, hash] = /^([^?#]*)(\?[^#]*)?(#.*)?$/s.exec(address)!;
  return (currentPathFor(pathname!) ?? pathname!) + currentSearchFor(search ?? "") + (hash ?? "");
}
