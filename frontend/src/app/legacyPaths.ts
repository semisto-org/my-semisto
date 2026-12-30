import { generatePath, matchPath } from "react-router";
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

// The same for a whole address, its query and anchor kept.
export function currentAddressFor(address: string): string {
  const pathname = address.split(/[?#]/)[0]!;
  const moved = currentPathFor(pathname);
  return moved ? moved + address.slice(pathname.length) : address;
}
