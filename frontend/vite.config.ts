/// <reference types="vitest/config" />
import { mkdirSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { defineConfig, type Plugin } from "vite";
import react from "@vitejs/plugin-react";
import tailwindcss from "@tailwindcss/vite";

// L'app React est servie par Rails sous /app, sur la même origine que l'API :
// le cookie de session suffit, pas de CORS. En développement, Vite relaie
// /api et la connexion vers Rails (bin/dev, port 3000).
// Le HTML de l'app sort HORS de public/ (build/spa/spa.html, ou SPA_HTML_DIR) :
// tout fichier de public/ est servi tel quel par Rails, sans connexion. C'est
// SpaController qui le sert, derrière la session. Les JS, CSS et polices, eux,
// restent dans public/app : ils ne portent aucune donnée.
const htmlDir = process.env.SPA_HTML_DIR ?? fileURLToPath(new URL("../build/spa", import.meta.url));
let spaSource = "";
const spaHtml: Plugin = {
  name: "spa-html",
  enforce: "post",
  generateBundle(_, bundle) {
    const html = bundle["index.html"];
    if (html?.type === "asset") {
      spaSource = String(html.source);
      delete bundle["index.html"];
    }
  },
  closeBundle() {
    if (!spaSource) return;
    mkdirSync(htmlDir, { recursive: true });
    writeFileSync(resolve(htmlDir, "spa.html"), spaSource);
  },
};

export default defineConfig({
  base: "/app/",
  plugins: [react(), tailwindcss(), spaHtml],
  build: { outDir: "../public/app", emptyOutDir: true },
  server: {
    port: 5173,
    // The self-hosted fonts live in the Rails app (app/assets/fonts), outside this folder:
    // without this, dev refuses the EB Garamond file that app.css imports.
    // The emoji names table is shared with the Slack import (config/emoji_shortcodes.json).
    fs: {
      allow: [
        ".",
        resolve(fileURLToPath(new URL(".", import.meta.url)), "../app/assets/fonts"),
        resolve(fileURLToPath(new URL(".", import.meta.url)), "../config/emoji_shortcodes.json"),
        resolve(fileURLToPath(new URL(".", import.meta.url)), "../config/legacy_screen_paths.json"),
        resolve(fileURLToPath(new URL(".", import.meta.url)), "../config/legacy_query_params.json"),
      ],
    },
    proxy: {
      // Keep the browser Host (localhost:5173): the API refuses cookie writes whose
      // Origin differs from the request base URL (#375). The string shorthand would
      // set changeOrigin and rewrite Host to localhost:3000.
      "/api": { target: "http://localhost:3000", changeOrigin: false },
      "/session": { target: "http://localhost:3000", changeOrigin: false },
      "/rails": { target: "http://localhost:3000", changeOrigin: false },
      // Door that sets the session hub then redirects into /app/… (My Bar, Accueil, Signets…).
      // Without it Vite answers 404 under base `/app/` (« did you mean /app/ouvrir/…? »).
      "/ouvrir": { target: "http://localhost:3000", changeOrigin: false },
      // The sign-in page is Rails HTML on this origin. Its stylesheets are
      // Propshaft files under /assets; without this proxy the page is unstyled.
      "/assets": { target: "http://localhost:3000", changeOrigin: false },
      "/my-semisto": { target: "http://localhost:3000", changeOrigin: false },
      "/cable": { target: "ws://localhost:3000", ws: true, changeOrigin: false },
    },
  },
  test: {
    environment: "jsdom",
    globals: true,
    setupFiles: ["./src/test-setup.ts"],
    // Un test doit pouvoir attendre jusqu'au seuil partagé (ATTENTE_TESTS,
    // src/test-setup.ts) plusieurs fois sans être coupé par vitest (5 s par défaut).
    testTimeout: 20000,
  },
});
