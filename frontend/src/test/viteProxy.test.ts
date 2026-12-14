// @vitest-environment node
import { describe, expect, it } from "vitest";
import config from "../../vite.config";

// #375: the dev proxy must keep the browser Host, or the API refuses every cookie
// write made from localhost:5173 (Origin and request base URL would differ).
// Vite's string shorthand implies changeOrigin: true, so each entry is an object.
describe("Vite dev proxy", () => {
  it("never rewrites the Host header", () => {
    const proxy = (config as { server?: { proxy?: Record<string, unknown> } }).server?.proxy ?? {};
    expect(Object.keys(proxy).length).toBeGreaterThan(0);
    for (const [path, entry] of Object.entries(proxy)) {
      expect(typeof entry, path).toBe("object");
      expect((entry as { changeOrigin?: boolean }).changeOrigin, path).toBe(false);
    }
  });
});
