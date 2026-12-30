import { vi } from "vitest";
import { answerEmptyTableOfContents } from "./emptyTableOfContents";

// Le banc des écrans Semos v2 : une personne fictive, et un `fetch` qui répond
// selon l'adresse et la méthode. Chaque requête est notée (adresse, méthode,
// corps, clé d'idempotence).

export const ME_SEMOS = {
  me: {
    id: 1, name: "Camille Essai", first_name: "Camille", last_name: "Essai", email: "camille.essai@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

export type Answer = { status: number; body: unknown };
export type Call = { url: string; method: string; body: unknown; key: string | null };
// Une réponse peut se faire attendre (une promesse) : le banc voit l'écran pendant la requête.
type Route = (url: string, method: string, body: unknown) => Answer | undefined | Promise<Answer | undefined>;

export function stubSemos(route: Route): Call[] {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      calls.push({ url, method, body, key: (init.headers as Record<string, string> | undefined)?.["Idempotency-Key"] ?? null });
      const reply = (r: Answer) => Promise.resolve(new Response(JSON.stringify(r.body), { status: r.status }));
      if (url.endsWith("/me")) return reply({ status: 200, body: ME_SEMOS });
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.includes("/my/semos/wallet/entries")) return reply({ status: 200, body: { my_semos_entries: { lignes: [], total: 0, limit: 200, offset: 0 } } });
      return Promise.resolve(route(url, method, body)).then((r) => reply(r ?? { status: 404, body: { error: { code: "not_found" } } }));
    }),
  );
  return calls;
}
