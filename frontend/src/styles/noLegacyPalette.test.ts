import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { describe, expect, it } from "vitest";

// The Humus & Prune migration (#361 to #373) moved every screen off the legacy
// Tailwind ramps. This guard keeps them from coming back: a new screen must use
// the design tokens (DESIGN.md), not loam-500 or brand-600.
const SRC = join(__dirname, "..");
const LEGACY = /(?<![\w-])(?:[a-z-]+:)*(?:bg|text|border|ring|divide|outline|decoration|fill|stroke|from|to|via|accent|placeholder)(?:-[lrtbxy])?-(?:loam|brand|humus|danger|feuille|lichen|success|red|amber|green|emerald)-\d{2,3}\b/;

function sources(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return sources(path);
    return /\.tsx?$/.test(name) && !/\.test\.tsx?$/.test(name) ? [path] : [];
  });
}

describe("legacy colour palette", () => {
  it("is not used by any screen or component", () => {
    const offenders = sources(SRC).flatMap((file) =>
      readFileSync(file, "utf8")
        .split("\n")
        .map((line, i) => ({ line, i }))
        .filter(({ line }) => !line.trimStart().startsWith("//") && LEGACY.test(line))
        .map(({ line, i }) => `${relative(SRC, file)}:${i + 1}: ${line.match(LEGACY)![0]}`),
    );
    expect(offenders).toEqual([]);
  });
});
