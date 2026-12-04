import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { LigneSemos, MesSemos, PageReleve } from "../../api/mySemos";
import { attendreFocus } from "../../test/attentes";

// Personnes et montants fictifs.
const ME = {
  me: {
    id: 1, name: "Camille Essai", first_name: "Camille", last_name: "Essai", email: "camille.essai@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const PORTEFEUILLE: MesSemos = {
  etat: "portefeuille",
  aujourdhui: "2026-10-20",
  activation: null,
  portefeuille: {
    status: "active",
    balance_cents: 123450,
    floor_cents: -500,
    pending_hours_cents: 250,
    held_hours_cents: 0,
    pending_client_share_cents: 0,
    next_demurrage: { on: "2026-11-01", amount_cents: 3704 },
    historique_reconnu: null,
    nouvelle_charte: null,
  },
};

const ligne = (id: number, extra: Partial<LigneSemos> = {}): LigneSemos => ({
  id, occurred_on: "2026-10-15", kind: "transfer", label: "Transfert", detail: "à Noé Fictif · Greffe de pommiers",
  amount_cents: -250, balance_after_cents: 123450, ...extra,
});

const RELEVE: PageReleve = {
  lignes: [ligne(2), ligne(1, { kind: "initial_grant", label: "Crédit d'activation", detail: null, amount_cents: 500, balance_after_cents: 500, occurred_on: "2026-10-01" })],
  total: 2, limit: 200, offset: 0,
};

type Reponse = { status: number; body: unknown };
function stub(semos: Reponse | (() => Reponse), releve: (offset: number) => Reponse = () => ({ status: 200, body: { my_semos_entries: structuredClone(RELEVE) } })) {
  const appels: { url: string; method: string }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      appels.push({ url, method: init.method ?? "GET" });
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const r = url.includes("/my/semos/wallet/entries") ? releve(Number(new URL(url, "http://x").searchParams.get("offset"))) : typeof semos === "function" ? semos() : semos;
      return Promise.resolve(new Response(JSON.stringify(r.body), { status: r.status }));
    }),
  );
  return appels;
}

const ok = (d: MesSemos): Reponse => ({ status: 200, body: { my_semos: structuredClone(d) } });

function renderPage() {
  const router = createMemoryRouter(routes, { initialEntries: ["/semos"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

describe("Mes Semos", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le solde comme la v1, ce qui l'attend, les liens vers les écrans v2 et le relevé signé", async () => {
    const appels = stub(ok(PORTEFEUILLE));
    renderPage();
    const solde = await screen.findByRole("region", { name: "Ton solde" });
    // L'espace fine insécable des milliers (U+202F) est vérifiée telle quelle : getByText la ramènerait à une espace.
    expect(solde.textContent).toContain("1\u202f234,5 Semos");
    expect(within(solde).getByText("Tu peux descendre jusqu'à \u22125 Semos pour dépenser avant d'avoir donné.")).toBeInTheDocument();
    expect(within(solde).getByText("+2,5 Semos de tes heures données arrivent cette nuit.")).toBeInTheDocument();
    expect(within(solde).getByText("Prochaine fonte le 1er novembre : environ 37,04 Semos, à ton solde d'aujourd'hui.")).toBeInTheDocument();
    expect(within(solde).queryByText(/gelé/)).toBeNull();

    expect(screen.getByRole("link", { name: "Dépenser mes Semos" })).toHaveAttribute("href", "/marketplace?filter=semisto");
    expect(screen.getByRole("link", { name: "Envoyer des Semos" })).toHaveAttribute("href", "/semos/send");
    expect(screen.getByRole("link", { name: "Lire le guide des Semos" })).toHaveAttribute("href", "/semos/guide");
    expect(screen.getByRole("link", { name: "Relire la charte des Semos" })).toHaveAttribute("href", "/semos/charter");
    // Comme la v1 : espace insécable avant « : ».
    expect(solde.textContent).toContain("1er novembre\u00a0: environ");

    const historique = screen.getByRole("region", { name: "Historique" });
    const lignes = await within(historique).findAllByTestId("semos-ligne");
    expect(lignes).toHaveLength(2);
    expect(within(lignes[0]!).getByText("15 octobre 2026 · à Noé Fictif · Greffe de pommiers")).toBeInTheDocument();
    expect(within(lignes[0]!).getByText("\u22122,5")).toBeInTheDocument();
    expect(lignes[0]!.textContent).toContain("solde 1\u202f234,5");
    expect(within(lignes[1]!).getByText("Crédit d'activation")).toBeInTheDocument();
    expect(within(lignes[1]!).getByText("1 octobre 2026")).toBeInTheDocument();
    expect(within(lignes[1]!).getByText("+5")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Voir plus" })).toBeNull();

    // Lecture seule : aucun appel autre que GET, aucun hub imposé.
    expect(appels.every((a) => a.method === "GET")).toBe(true);
    expect(appels.some((a) => a.url.endsWith("/my/semos/wallet/entries?limit=200&offset=0"))).toBe(true);
  });

  it("un historique vide le dit", async () => {
    stub(ok(PORTEFEUILLE), () => ({ status: 200, body: { my_semos_entries: { lignes: [], total: 0, limit: 200, offset: 0 } } }));
    renderPage();
    expect(await screen.findByText("Aucun mouvement pour l'instant.")).toBeInTheDocument();
  });

  it("« Voir plus » charge la page suivante du relevé", async () => {
    const appels = stub(ok(PORTEFEUILLE), (offset) => ({
      status: 200,
      body: { my_semos_entries: offset === 0 ? { ...structuredClone(RELEVE), total: 3 } : { lignes: [ligne(9, { label: "Fonte", kind: "demurrage", detail: null })], total: 3, limit: 200, offset } },
    }));
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Voir plus" }));
    expect(await screen.findByText("Fonte")).toBeInTheDocument();
    expect(screen.getAllByTestId("semos-ligne")).toHaveLength(3);
    expect(appels.some((a) => a.url.endsWith("offset=2"))).toBe(true);
    await waitFor(() => expect(screen.queryByRole("button", { name: "Voir plus" })).toBeNull());
  });

  it("l'historique reconnu, une nouvelle charte à accepter et un portefeuille gelé", async () => {
    const d = structuredClone(PORTEFEUILLE);
    d.portefeuille!.status = "frozen";
    d.portefeuille!.nouvelle_charte = 2;
    d.portefeuille!.historique_reconnu = {
      cutoff_on: "2026-09-30", hours_cents: 12000, total_cents: 12000, granted_cents: 1000, left_cents: 11000,
      spread_months: 12, spread_text: "1 an", months_elapsed: 1, next_on: "2026-10-21", next_cents: 1000,
    };
    stub(ok(d));
    renderPage();
    const charte = await screen.findByRole("region", { name: "Une nouvelle version de la charte (version 2)" });
    expect(within(charte).getByRole("link", { name: "Relire et accepter la charte" })).toHaveAttribute("href", "/semos/charter");
    expect(screen.getByText("Ton portefeuille est gelé : il ne peut plus dépenser.")).toBeInTheDocument();
    const reconnu = screen.getByRole("region", { name: "Tes heures d'avant les Semos" });
    expect(within(reconnu).getByText("Tu as donné 120 h avant le 30 septembre 2026. Elles valent 120 Semos, reconnus un peu chaque mois pendant 1 an.")).toBeInTheDocument();
    expect(within(reconnu).getByText("10 Semos reçus sur 120")).toBeInTheDocument();
    expect(within(reconnu).getByText("mois 1 sur 12")).toBeInTheDocument();
    expect(within(reconnu).getByText("Prochain crédit cette nuit : +10 Semos.")).toBeInTheDocument();
  });

  it("pas encore activé : la charte et l'activation s'ouvrent en v2", async () => {
    stub(ok({ etat: "activation", aujourdhui: "2026-10-20", portefeuille: null, activation: { charter_version: 1, initial_credit_cents: 500 } }));
    renderPage();
    expect(await screen.findByRole("heading", { level: 1, name: "Activer mon portefeuille" })).toBeInTheDocument();
    expect(screen.getByText("À l'activation, tu reçois 5 Semos pour commencer.")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Lire la charte et activer mon portefeuille" })).toHaveAttribute("href", "/semos/charter");
    expect(screen.getByRole("link", { name: "Lire le guide des Semos" })).toHaveAttribute("href", "/semos/guide");
    expect(screen.queryByRole("region", { name: "Ton solde" })).toBeNull();
    expect(screen.queryByRole("region", { name: "Historique" })).toBeNull();
  });

  it("Semos pas encore ouverts", async () => {
    stub(ok({ etat: "pas_ouvert", aujourdhui: "2026-10-20", portefeuille: null, activation: null }));
    renderPage();
    expect(await screen.findByText(/Les Semos ne sont pas encore ouverts/)).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: /activer/i })).toBeNull();
  });

  it("réservé aux membres de l'association, sans « Réessayer »", async () => {
    stub({ status: 403, body: { error: { code: "asbl_members_only" } } });
    renderPage();
    expect(await screen.findByText("Cet espace est réservé aux membres de l'association.")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Réessayer" })).toBeNull();
  });

  it("une erreur se rattrape avec « Réessayer », le focus revient au titre", async () => {
    let echoue = true;
    stub(() => (echoue ? { status: 500, body: { error: { code: "boom" } } } : ok(PORTEFEUILLE)));
    renderPage();
    const reessayer = await screen.findByRole("button", { name: "Réessayer" }, { timeout: 5000 });
    echoue = false;
    fireEvent.click(reessayer);
    expect(await screen.findByRole("region", { name: "Ton solde" })).toBeInTheDocument();
    await attendreFocus("heading", { level: 1, name: "Mes Semos" });
  });
});
