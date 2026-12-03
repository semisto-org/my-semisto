import { readdirSync, readFileSync } from "node:fs";
import { join, relative } from "node:path";
import { describe, expect, it } from "vitest";

// The repository rule: never an em dash, in what the screens show or in the
// code that builds them. One scan of every source file replaces the per-screen
// assertions on `document.body.textContent`: it also covers the screens no
// test renders, and it names the file and the line.
//
// The character is built from its code point, and so are its escapes, so that
// this file passes its own scan.
const EM_DASH = String.fromCharCode(0x2014);
const BACKSLASH = String.fromCharCode(0x5c);
const AMP = String.fromCharCode(0x26);
const FORMS = [EM_DASH, `${BACKSLASH}u2014`, `${BACKSLASH}u{2014}`, `${AMP}mdash;`, `${AMP}#8212;`, `${AMP}#x2014;`];

const ROOT = join(__dirname, "..");
const SKIPPED_DIRS = new Set(["node_modules", "generated"]);

function sourceFiles(dir: string): string[] {
  return readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) return SKIPPED_DIRS.has(entry.name) ? [] : sourceFiles(path);
    return /\.tsx?$/.test(entry.name) && !entry.name.endsWith(".d.ts") ? [path] : [];
  });
}

function emDashLines(files: string[]): string[] {
  return files.flatMap((file) =>
    readFileSync(file, "utf8")
      .split("\n")
      .flatMap((line, i) => (FORMS.some((form) => line.toLowerCase().includes(form.toLowerCase())) ? [`src/${relative(ROOT, file)}:${i + 1}`] : [])),
  );
}

describe("no em dash", () => {
  it("no source file under frontend/src carries an em dash, nor its escapes", () => {
    const files = sourceFiles(ROOT);
    expect(files.length).toBeGreaterThan(100);
    expect(emDashLines(files)).toEqual([]);
  });
});
