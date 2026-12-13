import { QueryClientProvider } from "@tanstack/react-query";
import { fireEvent, render, screen, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import type { Home } from "../api/home";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const VIDE: Home = { date: "2026-11-30", hubs: [{ id: 1, name: "Semisto Wallonie" }], agir: null, semaine: null, projets: null, hub: null, toi: null };

const PLEIN: Home = {
  date: "2026-11-30",
  hubs: [{ id: 1, name: "Semisto Wallonie" }, { id: 2, name: "Semisto Catalunya" }],
  agir: {
    messages_non_lus: 3,
    messages_directs: 1,
    taches_du_jour: [
      { id: 11, title: "Confirmer les outils", type: "Todo", due_on: "2026-11-29", project: "Chantier participatif", project_id: 5, hub_id: 1, prioritaire: false },
      { id: 12, title: "Relire l'article", type: "Todo", due_on: "2026-11-30", project: "Newsletter", project_id: 6, hub_id: 2, prioritaire: false },
      { id: 13, title: "Appeler la pépinière", type: "Todo", due_on: null, project: null, project_id: null, hub_id: 1, prioritaire: true },
    ],
    taches_pour_aujourdhui: 2,
    taches_en_retard: 1,
    taches_ouvertes: 40,
    autres_taches: 37,
    mentions: [{ id: 7, actor: "Julie Collin", recording_id: 99, title: "Remorque", created_at: "2026-11-30T09:42:00Z", hub_id: 1 }],
    mentions_non_lues: 1,
  },
  semaine: [
    { id: 21, title: "Réunion des bénévoles", starts_at: "2026-12-02T17:00:00Z", ends_at: null, all_day: false, cancelled: false, location: "Les 4 Sources", project: null, project_id: null, hub_id: 1 },
  ],
  projets: { a_bouge: [{ id: 5, name: "Chantier participatif", hub_id: 1, evenements: 4, dernier: "2026-11-30T08:00:00Z" }], total: 3 },
  hub: { recording_id: 50, titre: "Nouvelles de novembre", auteur: "Michael", publie_le: "2026-11-27T10:00:00Z", hub_id: 1 },
  toi: { semos_cents: 2750 },
};

function stub(home: Home) {
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) =>
      Promise.resolve(new Response(JSON.stringify(url.endsWith("/home") ? { home } : ME), { status: 200 })),
    ),
  );
}

function renderAccueil() {
  const router = createMemoryRouter(routes, { initialEntries: ["/"] });
  return render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

afterEach(() => vi.unstubAllGlobals());

describe("Accueil", () => {
  it("la fête d'arrivée piège Tab, puis « Commencer » rend le focus au titre « Bonjour Léa »", async () => {
    stub(VIDE);
    const router = createMemoryRouter(routes, { initialEntries: [{ pathname: "/", state: { fete: true } }] });
    render(
      <QueryClientProvider client={makeQueryClient()}>
        <RouterProvider router={router} />
      </QueryClientProvider>,
    );
    const titre = await screen.findByRole("heading", { level: 1, name: "Bonjour Léa" });
    const bouton = await screen.findByTestId("bienvenue-fete-fermer");
    expect(bouton.closest("[role=dialog]")?.parentElement?.parentElement).toBe(document.body);
    expect(bouton).toHaveFocus();
    // Un seul élément focusable : Tab et Maj+Tab restent sur lui.
    fireEvent.keyDown(bouton, { key: "Tab" });
    expect(bouton).toHaveFocus();
    fireEvent.keyDown(bouton, { key: "Tab", shiftKey: true });
    expect(bouton).toHaveFocus();
    fireEvent.click(bouton);
    expect(screen.queryByRole("dialog")).toBeNull();
    expect(titre).toHaveFocus();
    expect(router.state.location.state).toBeNull();
  });

  it("salue par le prénom et donne la date du jour", async () => {
    stub(VIDE);
    renderAccueil();
    expect(await screen.findByRole("heading", { level: 1, name: "Bonjour Léa" })).toBeInTheDocument();
    expect(screen.getByText("Lundi 30 novembre")).toBeInTheDocument();
  });

  it("n'affiche pas un bloc vide, et dit « rien d'urgent » quand il n'y a rien à faire", async () => {
    stub(VIDE);
    renderAccueil();
    expect(await screen.findByText(/Rien d'urgent/)).toBeInTheDocument();
    for (const titre of ["Agenda", "Ce qui a bougé", "La vie du hub", "Ton espace"]) {
      expect(screen.queryByRole("heading", { name: titre })).not.toBeInTheDocument();
    }
  });

  it("montre les cinq blocs dans l'ordre agir, semaine, projets, hub, toi", async () => {
    stub(PLEIN);
    renderAccueil();
    await screen.findByRole("heading", { name: "Ce qui t'attend" });
    const titres = screen.getAllByRole("heading", { level: 2 }).map((h) => h.textContent);
    expect(titres).toEqual(["Ce qui t'attend", "Agenda", "Ce qui a bougé", "La vie du hub", "Ton espace"]);
  });

  it("numbers the sections shown, without a gap when one is missing", async () => {
    stub({ ...PLEIN, semaine: null });
    renderAccueil();
    await screen.findByRole("heading", { name: "Ce qui t'attend" });
    for (const surtitre of ["1 · Agir", "2 · Tes projets", "3 · S'informer", "4 · Toi chez Semisto"]) {
      // The number is an aria-hidden span inside the eyebrow paragraph.
      expect(screen.getByText((_, el) => el?.tagName === "P" && el.textContent === surtitre)).toBeInTheDocument();
    }
    expect(screen.queryByText(/· Ta semaine/)).not.toBeInTheDocument();
  });

  it("ta journée : tuiles, tâches avec échéance, et le reste compté vers Mes tâches", async () => {
    stub(PLEIN);
    renderAccueil();
    const agir = (await screen.findByRole("heading", { name: "Ce qui t'attend" })).closest("section")!;
    expect(within(agir).getByRole("link", { name: /3 messages non lus dont 1 message direct/ })).toHaveAttribute("href", "/messagerie");
    expect(within(agir).getByRole("link", { name: /2 tâches pour aujourd'hui 1 en retard/ })).toHaveAttribute("href", "/taches");
    const tache = within(agir).getByRole("link", { name: /Confirmer les outils/ });
    expect(tache).toHaveAttribute("href", "/ouvrir/recording/11");
    expect(tache).toHaveTextContent("En retard : Hier");
    expect(within(agir).getByRole("link", { name: /Appeler la pépinière/ })).toHaveTextContent("À suivre");
    expect(within(agir).getByText(/Et 37 autres tâches ouvertes/)).toBeInTheDocument();
  });

  it("plusieurs hubs : chaque ligne nomme le sien", async () => {
    stub(PLEIN);
    renderAccueil();
    const ligne = await screen.findByRole("link", { name: /Relire l'article/ });
    expect(ligne).toHaveTextContent("Semisto Catalunya");
  });

  it("un seul hub : aucune étiquette de hub", async () => {
    stub({ ...PLEIN, hubs: [{ id: 1, name: "Semisto Wallonie" }] });
    renderAccueil();
    const ligne = await screen.findByRole("link", { name: /Relire l'article/ });
    expect(ligne).not.toHaveTextContent("Semisto");
  });

  it("les liens vers la v1 passent par la porte qui pose le bon hub", async () => {
    stub(PLEIN);
    renderAccueil();
    expect(await screen.findByRole("link", { name: /Chantier participatif.*A bougé/ })).toHaveAttribute("href", "/projets/5");
    expect(screen.getByRole("link", { name: /Réunion des bénévoles/ })).toHaveAttribute("href", "/ouvrir/recording/21");
    expect(screen.getByRole("link", { name: "Lire la suite : Nouvelles de novembre" })).toHaveAttribute("href", "/news/50");
    expect(screen.getByRole("link", { name: /Julie Collin t'a mentionné/ })).toHaveAttribute("href", "/ouvrir/notification/7");
    expect(screen.getByRole("link", { name: /Mes Semos.*27,5 Semos/ })).toHaveAttribute("href", "/semos");
  });

  it("un événement annulé reste visible, barré et nommé annulé", async () => {
    stub({ ...PLEIN, semaine: [{ ...PLEIN.semaine![0]!, cancelled: true }] });
    renderAccueil();
    expect(await screen.findByRole("link", { name: /Annulé : Réunion des bénévoles/ })).toBeInTheDocument();
  });

  it("dit quand l'accueil ne charge pas", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string) =>
        Promise.resolve(url.endsWith("/home") ? new Response(JSON.stringify({ error: { code: "forbidden" } }), { status: 403 }) : new Response(JSON.stringify(ME), { status: 200 })),
      ),
    );
    renderAccueil();
    expect(await screen.findByRole("alert")).toHaveTextContent("Impossible de charger ton accueil");
    expect(screen.getByRole("button", { name: "Réessayer" })).toBeInTheDocument();
  });
});
