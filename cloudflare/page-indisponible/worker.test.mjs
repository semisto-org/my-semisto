// Tests du Worker « page indisponible » : `node --test cloudflare/page-indisponible/`.
import { test, beforeEach } from "node:test";
import assert from "node:assert/strict";
import worker, { CHEMIN_STATUT, estPanne, resumer, textes, page } from "./worker.js";

const NAV = { headers: { accept: "text/html,application/xhtml+xml" } };
const MAINTENANT = Date.parse("2026-10-21T20:10:00Z");
let appels;

function simuler(repondre) {
  appels = [];
  globalThis.fetch = async (cible, options) => {
    const url = cible instanceof Request ? cible.url : String(cible);
    appels.push({ url, options });
    return repondre(url, options);
  };
}

beforeEach(() => simuler(() => new Response("ok")));

test("une réponse de l'app passe telle quelle", async () => {
  simuler(() => new Response("<p>app</p>", { status: 200, headers: { "x-request-id": "abc" } }));
  const r = await worker.fetch(new Request("https://my.semisto.org/projects", NAV), {}, {});
  assert.equal(r.status, 200);
  assert.equal(await r.text(), "<p>app</p>");
});

test("un 503 de Rails (X-Request-Id) n'est pas remplacé", async () => {
  simuler(() => new Response("rails", { status: 503, headers: { "x-request-id": "abc" } }));
  const r = await worker.fetch(new Request("https://my.semisto.org/", NAV), {}, {});
  assert.equal(await r.text(), "rails");
});

test("un 502 du proxy devient la page à la marque, en 503 + Retry-After", async () => {
  simuler(() => new Response("Bad Gateway", { status: 502 }));
  const r = await worker.fetch(new Request("https://my.semisto.org/", NAV), {}, {});
  assert.equal(r.status, 503);
  assert.equal(r.headers.get("retry-after"), "120");
  const html = await r.text();
  assert.match(html, /My Semisto revient dans un instant/);
  assert.match(html, /peut-être une mise à jour en cours/);
});

test("origine injoignable : la page aussi", async () => {
  simuler(() => { throw new TypeError("network"); });
  const r = await worker.fetch(new Request("https://my.semisto.org/", NAV), {}, {});
  assert.equal(r.status, 503);
  assert.match(await r.text(), /<html lang="fr">/);
});

test("une requête non-HTML garde l'erreur d'origine", async () => {
  simuler(() => new Response("{}", { status: 502 }));
  const r = await worker.fetch(new Request("https://my.semisto.org/api/v1/projects", { headers: { accept: "application/json" } }), {}, {});
  assert.equal(r.status, 502);
});

test("estPanne : codes du proxy et de Cloudflare seulement", () => {
  assert.equal(estPanne(new Response("", { status: 522 })), true);
  assert.equal(estPanne(new Response("", { status: 500 })), false);
  assert.equal(estPanne(new Response("", { status: 504, headers: { "x-request-id": "1" } })), false);
});

test("un déploiement en cours est annoncé, avec son titre et la durée habituelle", async () => {
  simuler((url) => {
    if (url.includes("coolify.exemple.org")) {
      return Response.json([
        { status: "in_progress", created_at: new Date(Date.now() - 90_000).toISOString(), commit_message: "Page TVA : les pièces du trimestre (#1615)" },
        { status: "finished", created_at: "2026-10-21T10:00:00Z", updated_at: "2026-10-21T10:04:00Z" },
        { status: "finished", created_at: "2026-10-21T09:00:00Z", updated_at: "2026-10-21T09:04:00Z" },
      ]);
    }
    return new Response("", { status: 502 });
  });
  const r = await worker.fetch(new Request("https://my.semisto.org/", NAV), { COOLIFY_TOKEN: "t", COOLIFY_API: "https://coolify.exemple.org/api/v1", COOLIFY_APPLICATION: "app-test" }, {});
  const html = await r.text();
  assert.match(html, /My Semisto se met à jour/);
  assert.match(html, /depuis 2 minutes/);
  assert.match(html, /environ 4 minutes/);
  assert.match(html, /Page TVA : les pièces du trimestre</);
  const coolify = appels.find((a) => a.url.includes("coolify.exemple.org"));
  assert.equal(coolify.options.headers.authorization, "Bearer t");
});

test("Coolify muet : on retombe sur « peut-être une mise à jour »", async () => {
  simuler((url) => url.includes("coolify.exemple.org") ? new Response("", { status: 500 }) : new Response("", { status: 502 }));
  const r = await worker.fetch(new Request("https://my.semisto.org/", NAV), { COOLIFY_TOKEN: "t", COOLIFY_API: "https://coolify.exemple.org/api/v1", COOLIFY_APPLICATION: "app-test" }, {});
  assert.match(await r.text(), /peut-être une mise à jour/);
});

test("le statut dit si l'app est revenue", async () => {
  simuler((url) => url.endsWith("/up") ? new Response("ok", { status: 200 }) : new Response("", { status: 502 }));
  const r = await worker.fetch(new Request(`https://my.semisto.org${CHEMIN_STATUT}`), {}, {});
  const json = await r.json();
  assert.equal(json.application, "ok");
  assert.deepEqual(json.deploiement, { connu: false });
});

test("resumer : forme { deployments: [...] } acceptée, dernière fin récente = redémarrage", () => {
  const etat = resumer({ deployments: [{ status: "finished", created_at: "2026-10-21T20:05:00Z", updated_at: "2026-10-21T20:08:00Z" }] }, MAINTENANT);
  assert.equal(etat.en_cours, false);
  assert.equal(etat.fini_il_y_a_s, 120);
  assert.equal(textes(etat).titre, "My Semisto redémarre");
});

test("panne franche : aucun déploiement récent", () => {
  const etat = resumer([{ status: "finished", created_at: "2026-10-20T08:00:00Z", updated_at: "2026-10-20T08:04:00Z" }], MAINTENANT);
  const t = textes(etat);
  assert.equal(t.titre, "My Semisto ne répond pas");
  assert.match(t.corps, /aucun déploiement n'est en cours/);
});

test("le titre du commit est échappé", () => {
  const html = page({ connu: true, en_cours: true, depuis_s: 30, titre: "<script>x</script>", duree_habituelle_s: null });
  assert.doesNotMatch(html, /<script>x<\/script>/);
  assert.match(html, /&lt;script&gt;/);
});
