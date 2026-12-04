import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { MesBoosts } from "../api/myBoosts";
import { attendreFocus } from "../test/attentes";
import { renderPage } from "../test/hubSettings";
import { repondreSommaireVide } from "../test/sommaireVide";

const DONNEES: MesBoosts = {
  notify: false,
  days: [
    {
      date: "2026-12-03",
      label: "3 décembre 2026",
      cards: [
        {
          key: "Recording-7",
          type_label: "message",
          title: "Annonce du verger",
          excerpt: "Le verger est planté.",
          lien: { app: "/projets/4/messages/7" },
          boosts: [
            { id: 1, content: "🎉", booster: { id: 2, name: "Noé Dubois" }, created_at: "2026-12-03T10:00:00Z" },
            { id: 2, content: "Bravo", booster: { id: 3, name: "Ana Lima" }, created_at: "2026-12-03T09:00:00Z" },
          ],
        },
      ],
    },
    {
      date: "2026-11-30",
      label: "30 novembre 2026",
      cards: [
        { key: "CampfireLine-5", type_label: "ligne de chat", title: "Salon", excerpt: "On se voit à 14 h ?", lien: { v1: "/campfires/9#line_5" }, boosts: [{ id: 3, content: "👍", booster: { id: 2, name: "Noé Dubois" }, created_at: "2026-11-30T10:00:00Z" }] },
        { key: "Recording-8", type_label: "message", title: "Jeté", excerpt: null, lien: null, boosts: [{ id: 4, content: "🙌", booster: { id: 2, name: "Noé Dubois" }, created_at: "2026-11-30T09:00:00Z" }] },
      ],
    },
  ],
};

function stub(donnees: MesBoosts, { refus = false, lectureRefusee = false, retenir = null as Promise<void> | null } = {}) {
  const calls: { url: string; method: string; body?: unknown }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      calls.push({ url, method, body: init?.body ? JSON.parse(init.body as string) : undefined });
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) {
        return ok({ me: { id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [] } });
      }
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url === "/api/v1/my/boosts") {
        if (!lectureRefusee) return ok({ my_boosts: donnees });
        const reponse = () => ok({ error: { code: "invalid" } }, 422);
        return retenir && calls.filter((c) => c.url === url).length > 1 ? retenir.then(reponse) : reponse();
      }
      if (url === "/api/v1/my/boosts/notifications" && method === "PATCH") {
        if (refus) return ok({ error: { code: "internal" } }, 500);
        const enabled = (JSON.parse(init!.body as string) as { enabled: boolean }).enabled;
        return ok({ my_boosts_notifications: { enabled } });
      }
      return ok({});
    }),
  );
  return { calls };
}

describe("Mes boosts", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("une journée par date, une carte par élément avec ses pastilles, et le lien vers l'élément", async () => {
    stub(DONNEES);
    renderPage("/boosts");
    await attendreFocus("heading", { level: 1, name: "Mes boosts" });
    const jours = screen.getAllByRole("region");
    expect(jours.map((j) => within(j).getByRole("heading", { level: 2 }).textContent)).toEqual(["3 décembre 2026", "30 novembre 2026"]);
    expect(within(jours[0]!).getByRole("link", { name: "Annonce du verger" })).toHaveAttribute("href", "/projets/4/messages/7");
    const pastilles = within(jours[0]!).getByRole("list", { name: "Boosts sur « Annonce du verger »" });
    const items = within(pastilles).getAllByRole("listitem");
    expect(items).toHaveLength(2);
    expect(items[0]).toHaveTextContent("Noé Dubois :🎉");
    expect(items[1]).toHaveTextContent("Ana Lima :Bravo");
    expect(within(jours[1]!).getByRole("link", { name: "Salon" })).toHaveAttribute("href", "/campfires/9#line_5");
    expect(within(jours[1]!).getByText("Cet élément n'est plus accessible")).toBeInTheDocument();
    expect(within(jours[1]!).queryByRole("link", { name: "Jeté" })).toBeNull();
  });

  it("le réglage « toutes les 3 heures » se bascule, et l'annonce le dit", async () => {
    const { calls } = stub(DONNEES);
    renderPage("/boosts");
    const avis = await screen.findByRole("switch", { name: "Préviens-moi des nouveaux boosts toutes les 3 heures" });
    expect(avis).toHaveAttribute("aria-checked", "false");
    fireEvent.click(avis);
    await waitFor(() => expect(avis).toHaveAttribute("aria-checked", "true"));
    expect(calls).toContainEqual({ url: "/api/v1/my/boosts/notifications", method: "PATCH", body: { enabled: true } });
    await waitFor(() => expect(screen.getByTestId("boosts-annonce")).toHaveTextContent("Tu seras prévenu·e des nouveaux boosts toutes les 3 heures."));
    fireEvent.click(avis);
    await waitFor(() => expect(avis).toHaveAttribute("aria-checked", "false"));
    await waitFor(() => expect(screen.getByTestId("boosts-annonce")).toHaveTextContent("Tu ne seras plus prévenu·e des nouveaux boosts."));
  });

  it("un réglage refusé se dit dans une alerte, et l'interrupteur ne bouge pas", async () => {
    stub(DONNEES, { refus: true });
    renderPage("/boosts");
    const avis = await screen.findByRole("switch");
    fireEvent.click(avis);
    expect(await screen.findByRole("alert")).toHaveTextContent("Le réglage n'a pas pu être changé.");
    expect(avis).toHaveAttribute("aria-checked", "false");
  });

  it("sans boost, la page le dit", async () => {
    stub({ notify: true, days: [] });
    renderPage("/boosts");
    expect(await screen.findByTestId("boosts-vide")).toHaveTextContent("Personne ne t'a encore boosté. Ça viendra !");
    expect(screen.getByRole("switch")).toHaveAttribute("aria-checked", "true");
  });

  it("« Réessayer » reste monté pendant le nouvel essai, et garde le focus après un nouvel échec", async () => {
    let relacher: () => void = () => {};
    const retenir = new Promise<void>((r) => (relacher = r));
    stub(DONNEES, { lectureRefusee: true, retenir });
    renderPage("/boosts");
    const bouton = await screen.findByRole("button", { name: "Réessayer" });
    expect(screen.getByRole("alert")).toHaveTextContent("Impossible de charger tes boosts.");
    expect(within(screen.getByRole("alert")).queryByRole("button")).toBeNull();
    bouton.focus();
    fireEvent.click(bouton);
    await waitFor(() => expect(bouton).toHaveAttribute("aria-disabled", "true"));
    expect(bouton).toHaveTextContent("Nouvel essai…");
    expect(document.activeElement).toBe(bouton);
    expect(screen.queryByText("Chargement…")).toBeNull();
    relacher();
    await waitFor(() => expect(bouton).toHaveAttribute("aria-disabled", "false"));
    expect(bouton).toBeInTheDocument();
    expect(document.activeElement).toBe(bouton);
  });
});
