import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";
import tailwindcss from "@tailwindcss/vite";

// L'app React est servie par Rails sous /app, sur la même origine que l'API :
// le cookie de session suffit, pas de CORS. En développement, Vite relaie
// /api et la connexion vers Rails (bin/dev, port 3000).
// Le HTML de l'app sort sous le nom `spa.html` et non `index.html` : le serveur
// de fichiers statiques de Rails servirait un `index.html` pour /app/ SANS
// passer par la connexion. C'est SpaController qui le sert, derrière la session.
const spaHtml = {
  name: "spa-html",
  enforce: "post" as const,
  generateBundle(_: unknown, bundle: Record<string, { fileName: string }>) {
    const html = bundle["index.html"];
    if (html) {
      html.fileName = "spa.html";
      bundle["spa.html"] = html;
      delete bundle["index.html"];
    }
  },
};

export default defineConfig({
  base: "/app/",
  plugins: [react(), tailwindcss(), spaHtml],
  build: { outDir: "../public/app", emptyOutDir: true },
  server: {
    port: 5173,
    proxy: {
      "/api": "http://localhost:3000",
      "/session": "http://localhost:3000",
      "/rails": "http://localhost:3000",
    },
  },
  test: {
    environment: "jsdom",
    globals: true,
    setupFiles: ["./src/test-setup.ts"],
  },
});
