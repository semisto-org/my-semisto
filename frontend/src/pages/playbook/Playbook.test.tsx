import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { AccueilPlaybook, ChapitrePlaybook, HistoriquePlaybook, PagePlaybook, Sommaire } from "../../api/playbook";
import { attendreFocus } from "../../test/attentes";
import { repondreSommaireVide } from "../../test/sommaireVide";

// Le Playbook (v2) : l'accueil, un chapitre, une page et son « J'ai lu »,
// l'historique. Personnes fictives.

const ME = {
  me: {
    id: 2, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const SOMMAIRE: Sommaire = {
  chapitres: [
    {
      id: 10, titre: "Notre gouvernance", lien: "/app/playbook/chapitres/10",
      pages: [
        { id: 11, titre: "Prise de décision", lien: "/app/playbook/pages/11", statut: null },
        { id: 12, titre: "Nos valeurs", lien: "/app/playbook/pages/12", statut: null },
      ],
    },
  ],
  gestion: false,
};

const ACCUEIL: AccueilPlaybook = {
  sommaire: SOMMAIRE,
  a_lire: [{ id: 12, titre: "Nos valeurs", lien: "/app/playbook/pages/12" }],
  a_lire_titre: "Une page clé à lire",
  gestion: false,
};

const CHAPITRE: ChapitrePlaybook = {
  sommaire: { ...SOMMAIRE, gestion: true },
  id: 10,
  titre: "Notre gouvernance",
  description_html: "<p>Comment nous décidons.</p>",
  coauteurs: [{ id: 3, nom: "Noé Lambert", avatar_url: null }],
  pages: [
    { id: 11, titre: "Prise de décision", lien: "/app/playbook/pages/11", statut: null, cle: false, auteurs: "Léa Martin" },
    { id: 13, titre: "Rôles en chantier", lien: "/app/playbook/pages/13", statut: { cle: "draft", libelle: "Brouillon" }, cle: false, auteurs: "" },
  ],
  gestes: { ecrire: true, modifier: true },
};

const PAGE: PagePlaybook = {
  sommaire: SOMMAIRE,
  id: 12,
  titre: "Nos valeurs",
  chapitre: { id: 10, titre: "Notre gouvernance", lien: "/app/playbook/chapitres/10" },
  auteurs: [{ id: 1, nom: "Noé Lambert", avatar_url: null }],
  mis_a_jour: "Mis à jour le 3 décembre 2026",
  historique: { libelle: "une version précédente", lien: "/app/playbook/pages/12/historique" },
  statut: null,
  revision: null,
  corps_html: "<p>Le vivant d'abord.</p>",
  page_cle: { lue: null, invite: "C'est une page clé : confirme que tu l'as lue.", lecteurs: null },
  precedente: { titre: "Prise de décision", lien: "/app/playbook/pages/11" },
  suivante: null,
  invite_commentaire: "Tu vois quelque chose à améliorer ? Propose ta modification en commentaire.",
  hub_id: 1,
  fil: { commentaires: [], commentaires_clos: false, boosts: [], abonnes: [], abonne: false },
  fil_ouvert: true,
  gestes: { modifier: false },
};

const HISTORIQUE: HistoriquePlaybook = {
  sommaire: SOMMAIRE,
  id: 12,
  titre: "Nos valeurs",
  lien: "/app/playbook/pages/12",
  intro: "Chaque modification, qui l'a faite et ce qui a changé.",
  vide: "Cette page n'a pas encore été modifiée.",
  versions: [
    {
      auteur: { id: 1, nom: "Noé Lambert", avatar_url: null },
      libelle: "Noé Lambert a modifié la page le 3 décembre 2026",
      titre: { avant: "Valeurs", apres: "Nos valeurs" },
      morceaux: [{ genre: "egal", texte: "Le vivant " }, { genre: "retire", texte: "avant tout" }, { genre: "ajoute", texte: "d'abord" }],
    },
  ],
};

type Reponse = { status: number; body: unknown };

function stub(route: (url: string, method: string) => Reponse | undefined) {
  const appels: { url: string; method: string }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      appels.push({ url, method });
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const r = route(url, method) ?? { status: 404, body: { error: { code: "not_found" } } };
      return Promise.resolve(new Response(JSON.stringify(r.body), { status: r.status }));
    }),
  );
  return appels;
}

function renderPage(chemin: string) {
  const router = createMemoryRouter(routes, { initialEntries: [chemin] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Playbook", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("l'accueil : les pages clés à lire, les chapitres, le sommaire ; aucun lien d'écriture pour un membre", async () => {
    stub((url) => (url.endsWith("/my/playbook") ? { status: 200, body: { playbook: ACCUEIL } } : undefined));
    renderPage("/playbook");
    await attendreFocus("heading", { level: 1, name: "Playbook" });
    const aLire = screen.getByTestId("playbook-a-lire");
    expect(within(aLire).getByRole("heading", { name: "Une page clé à lire" })).toBeInTheDocument();
    expect(within(aLire).getByRole("link", { name: "Nos valeurs" })).toHaveAttribute("href", "/playbook/pages/12");
    expect(screen.getByTestId("playbook-chapitre")).toHaveTextContent("Notre gouvernance");
    expect(screen.getByTestId("playbook-chapitre")).toHaveTextContent("2 pages");
    const sommaire = screen.getByRole("navigation", { name: "Sommaire du Playbook" });
    expect(within(sommaire).getByRole("link", { name: "Playbook" })).toHaveAttribute("aria-current", "page");
    expect(within(sommaire).getByRole("link", { name: "Prise de décision" })).toHaveAttribute("href", "/playbook/pages/11");
    expect(screen.queryByRole("link", { name: "Nouveau chapitre" })).toBeNull();
  });

  it("un chapitre : description, co-auteurs, pages et statut ; les gestes d'écriture", async () => {
    stub((url) => (url.endsWith("/my/playbook/chapters/10") ? { status: 200, body: { playbook_chapter: CHAPITRE } } : undefined));
    renderPage("/playbook/chapitres/10");
    await attendreFocus("heading", { level: 1, name: "Notre gouvernance" });
    expect(screen.getByText("Comment nous décidons.")).toBeInTheDocument();
    expect(screen.getByText("Noé Lambert")).toBeInTheDocument();
    const [decision, chantier] = screen.getAllByTestId("playbook-page");
    expect(within(decision!).getByRole("link", { name: "Prise de décision" })).toHaveAttribute("href", "/playbook/pages/11");
    expect(chantier).toHaveTextContent("Brouillon");
    expect(screen.getByRole("link", { name: "Nouvelle page" })).toHaveAttribute("href", "/playbook/chapitres/10/pages/nouvelle");
    expect(screen.getByRole("link", { name: "Modifier le chapitre" })).toHaveAttribute("href", "/playbook/chapitres/10/modifier");
    expect(screen.getByRole("link", { name: "Corbeille du Playbook" })).toHaveAttribute("href", "/playbook/corbeille");
    expect(screen.getByRole("link", { name: "Nouveau chapitre" })).toHaveAttribute("href", "/playbook/chapitres/nouveau");
  });

  it("une page : corps, auteurs, historique, voisine, discussion ; « J'ai lu » le dit et prend le focus", async () => {
    let lue = false;
    const appels = stub((url, method) => {
      if (url.endsWith("/my/playbook/pages/12/read") && method === "POST") {
        lue = true;
        return { status: 200, body: { playbook_page: { ...PAGE, page_cle: { ...PAGE.page_cle!, lue: "Tu as lu cette page le 4 décembre 2026." } }, notice: "Merci, c'est noté." } };
      }
      if (url.endsWith("/my/playbook/pages/12")) return { status: 200, body: { playbook_page: lue ? { ...PAGE, page_cle: { ...PAGE.page_cle!, lue: "Tu as lu cette page le 4 décembre 2026." } } : PAGE } };
      if (url.endsWith("/my/playbook")) return { status: 200, body: { playbook: ACCUEIL } };
    });
    renderPage("/playbook/pages/12");
    await attendreFocus("heading", { level: 1, name: "Nos valeurs" });
    expect(screen.getByText("Le vivant d'abord.")).toBeInTheDocument();
    expect(screen.getByTestId("playbook-auteurs")).toHaveTextContent("Noé Lambert");
    expect(screen.getByRole("link", { name: "une version précédente" })).toHaveAttribute("href", "/playbook/pages/12/historique");
    const pagination = screen.getByRole("navigation", { name: "Pages du chapitre" });
    expect(within(pagination).getByRole("link", { name: /Page précédente :\s*Prise de décision/ })).toHaveAttribute("href", "/playbook/pages/11");
    expect(screen.getByRole("heading", { level: 2, name: "Discussion" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Suivre cette page" })).toBeInTheDocument();
    const fil = screen.getByRole("region", { name: "Commentaires" });
    const champ = within(fil).getByRole("textbox", { name: "Ajouter un commentaire" });
    expect(champ).toHaveAttribute("contenteditable", "true");
    expect(within(fil).getByRole("toolbar", { name: "Mise en forme" })).toBeInTheDocument();
    expect(champ).toHaveAccessibleDescription(/Pour citer quelqu'un, écris @/);
    expect(screen.queryByRole("link", { name: "Modifier la page" })).toBeNull();

    fireEvent.click(screen.getByRole("button", { name: "J'ai lu" }));
    await waitFor(() => expect(screen.getByText("Tu as lu cette page le 4 décembre 2026.")).toHaveFocus());
    await waitFor(() => expect(screen.getByText("Merci, c'est noté.")).toBeInTheDocument());
    expect(screen.queryByRole("button", { name: "J'ai lu" })).toBeNull();
    expect(appels.some((a) => a.method === "POST" && a.url.endsWith("/my/playbook/pages/12/read"))).toBe(true);
  });

  it("« J'ai lu » refusé en prise d'identité : l'alerte le dit et prend le focus", async () => {
    stub((url, method) => {
      if (url.endsWith("/read") && method === "POST")
        return { status: 403, body: { error: { code: "impersonation_refused", message: "Tu regardes My Semisto à la place de quelqu'un : confirme ta lecture en ton nom propre." } } };
      if (url.endsWith("/my/playbook/pages/12")) return { status: 200, body: { playbook_page: PAGE } };
    });
    renderPage("/playbook/pages/12");
    fireEvent.click(await screen.findByRole("button", { name: "J'ai lu" }));
    const alerte = await within(screen.getByTestId("playbook-page-cle")).findByRole("alert");
    expect(alerte).toHaveTextContent("confirme ta lecture en ton nom propre");
    await waitFor(() => expect(alerte).toHaveFocus());
    expect(screen.getByRole("button", { name: "J'ai lu" })).toBeInTheDocument();
  });

  it("une page introuvable (brouillon d'un autre) : le titre le dit et prend le focus", async () => {
    stub(() => undefined);
    renderPage("/playbook/pages/13");
    await attendreFocus("heading", { level: 1, name: "Page introuvable" });
    expect(screen.getByRole("link", { name: "Revenir au Playbook" })).toHaveAttribute("href", "/playbook");
  });

  it("un chapitre qui ne se charge pas (500) : un titre neutre, pas « introuvable »", async () => {
    stub((url) => (url.endsWith("/my/playbook/chapters/10") ? { status: 500, body: { error: { code: "internal" } } } : undefined));
    renderPage("/playbook/chapitres/10");
    await attendreFocus("heading", { level: 1, name: "Playbook" });
    expect(screen.queryByText(/introuvable/)).toBeNull();
  });

  it("l'accueil : le titre d'un chapitre est une cible d'au moins 44 px", async () => {
    stub((url) => (url.endsWith("/my/playbook") ? { status: 200, body: { playbook: ACCUEIL } } : undefined));
    renderPage("/playbook");
    const lien = within(await screen.findByTestId("playbook-chapitre")).getByRole("link", { name: "Notre gouvernance" });
    expect(lien.className).toContain("min-h-11");
  });

  it("l'historique : ce qui a été retiré et ajouté, dit au lecteur d'écran", async () => {
    stub((url) => (url.endsWith("/my/playbook/pages/12/history") ? { status: 200, body: { playbook_history: HISTORIQUE } } : undefined));
    renderPage("/playbook/pages/12/historique");
    await attendreFocus("heading", { level: 1, name: "Historique des versions" });
    const version = screen.getByTestId("playbook-version");
    expect(within(version).getByRole("heading", { level: 2 })).toHaveTextContent("Noé Lambert a modifié la page le 3 décembre 2026");
    expect(version).toHaveTextContent("[retiré : avant tout]");
    expect(version).toHaveTextContent("[ajouté : d'abord]");
    expect(within(screen.getByRole("navigation", { name: "Fil d'Ariane" })).getByRole("link", { name: /Nos valeurs/ })).toHaveAttribute("href", "/playbook/pages/12");
  });
});
