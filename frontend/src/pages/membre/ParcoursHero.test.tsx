import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Parcours } from "../../api/memberMissions";
import { attendreFocus } from "../../test/attentes";
import { repondreSommaireVide } from "../../test/sommaireVide";

// « Mon parcours de Hero » (v2). Personnes et textes fictifs.

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const PARCOURS: Parcours = {
  niveau: { cle: "pousse", nom: "Pousse", texte: "Trois mois déjà : tes racines prennent." },
  niveaux: [
    { cle: "graine", nom: "Graine", atteint: true },
    { cle: "pousse", nom: "Pousse", atteint: true },
    { cle: "jeune_arbre", nom: "Jeune arbre", atteint: false },
    { cle: "arbre", nom: "Arbre", atteint: false },
    { cle: "foret", nom: "Forêt comestible", atteint: false },
  ],
  prochain: "Prochain niveau, Jeune arbre : encore 2 mois.",
  compteur: { nombre: 3, libelle: "mois où tu as semé", aide: "Une heure pointée ou une nouvelle donnée suffit. Ce compteur ne redescend jamais." },
  semaine: { intention: null, email_du_lundi: false },
  mercis: { total: 1, lignes: [{ texte: "Patrick Essai, pour « Grainothèque »", note: "Bravo" }] },
  badges: {
    gagnes: 1,
    total: 2,
    liste: [
      { cle: "premier_pas", nom: "Premier pas", comment: "Accepter ta première mission.", gagne: true, le: "Gagné le 18 novembre 2026" },
      { cle: "pilier", nom: "Pilier", comment: "Un an de présence chez les Food Forest Heroes.", gagne: false, le: null },
    ],
  },
  ecussons: [{ mission_id: 4, titre: "Grainothèque", alt: "Écusson de la mission Grainothèque", image: "/rails/active_storage/representations/x.png" }],
  missions: [{ id: 4, titre: "Grainothèque", periode: "depuis le 1 septembre 2026" }],
  prive: "Ton parcours n'est visible que par toi. Il n'apparaît pas dans l'annuaire.",
};

type Reponse = { status: number; body: unknown };

function stub(route: (url: string, method: string, body: unknown) => Reponse | Promise<Reponse> | undefined) {
  const appels: { url: string; method: string; body: unknown }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      appels.push({ url, method, body });
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      return Promise.resolve(route(url, method, body)).then(
        (r) => new Response(JSON.stringify((r ?? { body: { error: { code: "not_found" } } }).body), { status: r?.status ?? 404 }),
      );
    }),
  );
  return appels;
}

function renderPage() {
  const router = createMemoryRouter(routes, { initialEntries: ["/member/missions/journey"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Mon parcours de Hero", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le niveau et sa frise, le compteur, les mercis, les badges, les écussons et les missions", async () => {
    stub((url) => (url.endsWith("/my/missions/journey") ? { status: 200, body: { member_journey: PARCOURS } } : undefined));
    renderPage();
    await attendreFocus("heading", { level: 1, name: "Mon parcours de Hero" });
    expect(await screen.findByTestId("journey-level-name")).toHaveTextContent("Pousse");
    const frise = screen.getByRole("list", { name: "Les niveaux" });
    expect(within(frise).getAllByRole("listitem")).toHaveLength(5);
    expect(frise.querySelector("[aria-current=step]")).toHaveTextContent("Pousse");
    expect(screen.getByTestId("journey-next")).toHaveTextContent("Prochain niveau, Jeune arbre : encore 2 mois.");
    expect(screen.getByTestId("journey-counter")).toHaveTextContent("3");
    expect(screen.getByRole("heading", { level: 2, name: "Les mercis reçus · 1" })).toBeInTheDocument();
    expect(screen.getByText("« Bravo »")).toBeInTheDocument();
    expect(screen.getByRole("heading", { level: 2, name: "Mes badges · 1 / 2" })).toBeInTheDocument();
    const [premier, pilier] = screen.getAllByTestId("journey-badge");
    expect(premier).toHaveAttribute("data-earned", "true");
    expect(premier).toHaveTextContent("Gagné le 18 novembre 2026");
    expect(pilier).toHaveTextContent("Pilier (pas encore gagné)");
    expect(within(screen.getByTestId("journey-crests")).getByRole("link", { name: /Écusson de la mission Grainothèque/ })).toHaveAttribute("href", "/member/missions/4");
    expect(within(screen.getByTestId("journey-missions")).getByRole("link", { name: "Grainothèque" })).toHaveAttribute("href", "/member/missions/4");
    expect(screen.getByRole("link", { name: /Toutes les missions/ })).toHaveAttribute("href", "/member/missions");
  });

  it("ma semaine : l'intention et l'e-mail du lundi partent, « C'est noté. » se dit", async () => {
    const appels = stub((url, method) => {
      if (url.endsWith("/my/missions/week") && method === "PATCH")
        return { status: 200, body: { member_journey: { ...PARCOURS, semaine: { intention: "Trier les graines", email_du_lundi: true } }, notice: "C'est noté." } };
      if (url.endsWith("/my/missions/journey")) return { status: 200, body: { member_journey: PARCOURS } };
    });
    renderPage();
    const semaine = within(await screen.findByTestId("journey-week"));
    fireEvent.change(semaine.getByRole("textbox", { name: "Mon intention pour la semaine" }), { target: { value: "Trier les graines" } });
    fireEvent.click(semaine.getByRole("checkbox", { name: "Recevoir l'e-mail du lundi (le fil de la semaine)" }));
    fireEvent.click(semaine.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(screen.getByTestId("journey-week-saved")).toHaveTextContent("C'est noté."));
    expect(appels.find((a) => a.method === "PATCH")?.body).toEqual({ week_intention: "Trier les graines", heroes_weekly_email: true });
  });

  it("ma semaine refusée (prise d'identité) : le champ est marqué, l'alerte le décrit, il prend le focus à chaque refus", async () => {
    stub((url, method) => {
      if (url.endsWith("/my/missions/week") && method === "PATCH")
        return { status: 403, body: { error: { code: "impersonation_refused", message: "Tu regardes My Semisto à la place d'un membre : fais ce geste en ton nom propre." } } };
      if (url.endsWith("/my/missions/journey")) return { status: 200, body: { member_journey: PARCOURS } };
    });
    renderPage();
    const semaine = within(await screen.findByTestId("journey-week"));
    fireEvent.click(semaine.getByRole("button", { name: "Enregistrer" }));
    const alerte = await semaine.findByRole("alert");
    expect(alerte).toHaveTextContent("fais ce geste en ton nom propre");
    const champ = semaine.getByRole("textbox", { name: "Mon intention pour la semaine" });
    await waitFor(() => expect(champ).toHaveFocus());
    expect(champ).toHaveAttribute("aria-invalid", "true");
    expect(champ).toHaveAccessibleDescription(/fais ce geste en ton nom propre/);

    // Un second refus : le focus revient au champ.
    champ.blur();
    fireEvent.click(semaine.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(champ).toHaveFocus());
  });

  it("sans mission : le lien vers les missions à pourvoir ; « Réessayer » reste monté pendant le nouvel essai", async () => {
    let relacher: () => void = () => {};
    const retenue = new Promise<void>((r) => (relacher = r));
    let essais = 0;
    stub((url) => {
      if (!url.endsWith("/my/missions/journey")) return undefined;
      essais += 1;
      return essais === 1
        ? { status: 422, body: { error: { code: "boom" } } }
        : retenue.then(() => ({ status: 200, body: { member_journey: { ...PARCOURS, missions: [], ecussons: [], mercis: { total: 0, lignes: [] } } } }));
    });
    renderPage();
    const bouton = await screen.findByRole("button", { name: "Réessayer" });
    bouton.focus();
    fireEvent.click(bouton);
    await waitFor(() => expect(bouton).toHaveAttribute("aria-disabled", "true"));
    expect(document.activeElement).toBe(bouton);
    relacher();
    await attendreFocus("heading", { level: 1, name: "Mon parcours de Hero" });
    expect(within(screen.getByTestId("journey-missions")).getByRole("link", { name: "Voir les missions à pourvoir" })).toHaveAttribute("href", "/member/missions");
    expect(screen.queryByTestId("journey-thanks")).toBeNull();
  });

  it("réservé aux membres de l'association", async () => {
    stub((url) => (url.endsWith("/my/missions/journey") ? { status: 403, body: { error: { code: "not_a_member" } } } : undefined));
    renderPage();
    expect(await screen.findByTestId("journey-reserve")).toHaveTextContent("réservés aux membres de l'association");
  });
});
