import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { PageType } from "../../api/academyTypes";
import { repondreSommaireVide } from "../../test/sommaireVide";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const onglet = (cle: string, libelle: string, url: string) => ({ cle, libelle, url });

const PAGE: PageType = {
  onglets: [onglet("activities", "Activités", "/app/academy"), onglet("tasks", "Tâches", "/app/academy/tasks")],
  sous_onglets: [onglet("activities", "Prochainement", "/app/academy"), onglet("types", "Types d'activité", "/app/academy/types")],
  type: {
    id: 4, nom: "Concevoir sa forêt comestible", couleur: "#22C55E", description: "Trois jours pour dessiner sa forêt comestible.",
    site_web: "https://exemple.org/foret-comestible", notes_html: "<h3>Matériel</h3><p>Prévoir les <strong>bottes</strong>.</p>", etapes: 9,
  },
  modele_couts: { prix_cents: 31000 },
  liens: {
    catalogue: "/app/academy/types", fiche: "/app/academy/types/4", workflow: "/app/academy/types/4/workflow",
    modele_couts: "/app/academy/types/4/costs", organiser: "/app/academy/sessions/new?type=4",
  },
  a_venir: [
    {
      id: 10, nom: "Forêt comestible, printemps", url: "/app/academy/sessions/3", type: { id: 4, nom: "Concevoir sa forêt comestible" }, couleur: "#22C55E",
      du: "2027-03-15", au: "2027-03-17", statut: "confirmed", annulee: false, lieu: "Les 4 Sources", inscrits: 14, capacite: 16,
      workflow: { etat: "en_cours", phase: "before", phase_libelle: "Avant", prochaine: { titre: "Envoyer le programme", echeance: "2027-03-08" }, a_traiter: 1 },
    },
  ],
  passees: [
    {
      id: 9, nom: "Forêt comestible, automne", url: "/app/academy/sessions/2", type: { id: 4, nom: "Concevoir sa forêt comestible" }, couleur: "#22C55E",
      du: "2026-10-03", au: "2026-10-05", statut: "done", annulee: false, lieu: "Erpent", inscrits: 20, capacite: 20, workflow: null,
    },
    {
      id: 8, nom: "Forêt comestible, été", url: "/app/academy/sessions/1", type: { id: 4, nom: "Concevoir sa forêt comestible" }, couleur: "#22C55E",
      du: "2026-07-03", au: "2026-07-03", statut: "cancelled", annulee: true, lieu: null, inscrits: 0, capacite: null, workflow: null,
    },
  ],
  prochaines_seances: [
    { id: 31, titre: "Jour 1, lecture du terrain", session: "Forêt comestible, printemps", url: "/app/academy/sessions/3", debut: "2027-03-15T08:30:00Z", journee: false },
    { id: 32, titre: "Jour 2, plantation", session: "Forêt comestible, printemps", url: "/app/academy/sessions/3", debut: "2027-03-16T00:00:00+01:00", journee: true },
  ],
};

type Appel = { url: string; method: string };

function stub({ grants = ["academio"], statut = 200, page = PAGE }: { grants?: string[]; statut?: number; page?: PageType } = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      appels.push({ url, method: init?.method ?? "GET" });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (statut !== 200) return ok({ error: { code: statut === 403 ? "insufficient_scope" : "not_found" } }, statut);
      if (url.endsWith("/my/academy/types/4/sessions")) return ok({ academy_type_sessions: page });
      return ok({});
    }),
  );
  return appels;
}

function renderPage(entree: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Academy › la page d'un type d'activité", () => {
  it("dit le type, ses liens et « Organiser une session », comme la v1", async () => {
    stub();
    renderPage("/academy/types/4/sessions");
    expect(await screen.findByRole("heading", { level: 1, name: "Concevoir sa forêt comestible" })).toBeInTheDocument();
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: "Academy" })).toHaveAttribute("href", "/academy");
    expect(within(ariane).getByRole("link", { name: "Types d'activité" })).toHaveAttribute("href", "/academy/types");
    expect(within(ariane).getByText("Concevoir sa forêt comestible")).toHaveAttribute("aria-current", "page");
    expect(screen.getByText("Trois jours pour dessiner sa forêt comestible.")).toBeInTheDocument();

    const autour = screen.getByRole("list", { name: "Autour du type d'activité" });
    const site = within(autour).getByRole("link", { name: "Page sur le site (nouvel onglet)" });
    expect(site).toHaveAttribute("href", "https://exemple.org/foret-comestible");
    expect(site).toHaveAttribute("target", "_blank");
    expect(within(autour).getByRole("link", { name: "Modifier la fiche" })).toHaveAttribute("href", "/academy/types/4?return_to=activite");
    expect(within(autour).getByRole("link", { name: "Workflow, 9 étapes" })).toHaveAttribute("href", "/academy/types/4/workflow");
    const couts = within(autour).getByRole("link", { name: /Modèle de coûts/ });
    expect(couts).toHaveAttribute("href", "/academy/types/4/costs");
    expect(couts.textContent).toMatch(/^Modèle de coûts, 310\s€ TVAC$/);
    expect(couts.children).toHaveLength(1);

    const organiser = screen.getByRole("link", { name: "Organiser une session" });
    expect(organiser).toHaveAttribute("href", "/academy/sessions/new?type=4");
    expect(organiser).toHaveClass("bg-vert-action", "rounded-icone");
    expect(organiser).not.toHaveClass("bg-encre");

    // Les onglets de la lentille : « Activités › Types d'activité ».
    const sous = screen.getByRole("navigation", { name: "Activités" });
    expect(within(sous).getByRole("link", { name: "Types d'activité" })).toHaveAttribute("aria-current", "page");
  });

  it("liste les sessions à venir, replie les passées", async () => {
    stub();
    renderPage("/academy/types/4/sessions");
    const sessions = await screen.findByRole("region", { name: /Sessions/ });
    const lignes = within(sessions).getAllByTestId("session");
    expect(lignes[0]).toHaveTextContent("Forêt comestible, printemps");
    expect(lignes[0]).toHaveAttribute("href", "/academy/sessions/3");
    expect(lignes[0]).toHaveTextContent("Les 4 Sources");
    expect(lignes[0]).toHaveTextContent("1 à traiter");

    const passees = screen.getByTestId("sessions-passees");
    expect(passees).not.toHaveAttribute("open");
    expect(within(passees).getByText("Voir les 2 sessions passées")).toBeInTheDocument();
    expect(within(passees).getByText("Annulée")).toBeInTheDocument();
    fireEvent.click(within(passees).getByText("Voir les 2 sessions passées"));
    expect(passees).toHaveAttribute("open");
  });

  it("montre les prochaines séances et les notes de l'équipe", async () => {
    stub();
    renderPage("/academy/types/4/sessions");
    const prochaines = await screen.findByRole("region", { name: "Prochaines sessions" });
    const [premiere, seconde] = within(prochaines).getAllByTestId("prochaine");
    expect(premiere).toHaveAttribute("href", "/academy/sessions/3");
    expect(premiere).toHaveTextContent("Jour 1, lecture du terrain");
    expect(premiere).toHaveTextContent("Forêt comestible, printemps");
    expect(premiere).toHaveTextContent("15 mars");
    expect(premiere).toHaveTextContent("09:30");
    // Une séance d'une journée entière ne dit pas d'heure (v1).
    expect(seconde).toHaveTextContent("16 mars");
    expect(seconde!.textContent).not.toMatch(/\d\d:\d\d/);

    const notes = screen.getByRole("region", { name: "Notes" });
    expect(within(notes).getByRole("heading", { level: 3, name: "Matériel" })).toBeInTheDocument();
    expect(notes).toHaveTextContent("Prévoir les bottes.");
  });

  it("sans session : l'état vide propose d'organiser la première", async () => {
    stub({ page: { ...PAGE, a_venir: [], passees: [], prochaines_seances: [], type: { ...PAGE.type, site_web: null, notes_html: null, etapes: 0 }, modele_couts: { prix_cents: null } } });
    renderPage("/academy/types/4/sessions");
    expect(await screen.findByRole("heading", { level: 2, name: "Aucune session pour l'instant" })).toBeInTheDocument();
    const organisers = screen.getAllByRole("link", { name: "Organiser une session" });
    expect(organisers).toHaveLength(2);
    for (const lien of organisers) {
      expect(lien).toHaveClass("bg-vert-action", "rounded-icone");
      expect(lien).not.toHaveClass("bg-encre");
    }
    expect(screen.queryByRole("link", { name: /Page sur le site/ })).not.toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Workflow à définir" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Modèle de coûts" })).toBeInTheDocument();
    expect(screen.queryByRole("region", { name: "Prochaines sessions" })).not.toBeInTheDocument();
    expect(screen.queryByRole("region", { name: "Notes" })).not.toBeInTheDocument();
  });

  it("un type d'un autre hub est introuvable", async () => {
    stub({ statut: 404 });
    renderPage("/academy/types/4/sessions");
    expect(await screen.findByRole("heading", { name: "Type d'activité introuvable" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Revenir aux types d'activité" })).toHaveAttribute("href", "/academy/types");
  });

  it("sans la lentille : accès réservé, aucune requête", async () => {
    const appels = stub({ grants: [] });
    renderPage("/academy/types/4/sessions");
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
    expect(appels.some((a) => a.url.includes("/my/academy/types"))).toBe(false);
  });

  it("un refus du serveur (403) dit l'accès réservé", async () => {
    stub({ statut: 403 });
    renderPage("/academy/types/4/sessions");
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
  });
});
