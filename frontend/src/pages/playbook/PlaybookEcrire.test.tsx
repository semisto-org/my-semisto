import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { AccueilPlaybook, ChapitrePlaybook, Corbeille, EditionChapitre, EditionPage, NouvellePage } from "../../api/playbook";
import { attendreFocus } from "../../test/attentes";
import { repondreSommaireVide } from "../../test/sommaireVide";

// Écrire le Playbook (v2) : chapitres, co-auteurs, ordre, pages et leurs
// réglages, corbeille. Personnes fictives.

const ME = {
  me: {
    id: 2, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "admin", default: true }],
    grants: [],
  },
};

const SOMMAIRE = { chapitres: [], gestion: true };
const ACCUEIL: AccueilPlaybook = { sommaire: SOMMAIRE, a_lire: [], a_lire_titre: null, gestion: true };

const CHAPITRE: ChapitrePlaybook = {
  sommaire: SOMMAIRE, id: 10, titre: "Notre gouvernance", description_html: null, coauteurs: [], pages: [],
  gestes: { ecrire: true, modifier: true },
};

const MEMBRES = [{ id: 2, nom: "Léa Martin" }, { id: 3, nom: "Noé Lambert" }, { id: 4, nom: "Iris Dubois" }];

const EDITION_CHAPITRE: EditionChapitre = {
  id: 10, titre: "Notre gouvernance", lien: "/app/playbook/chapitres/10",
  description: { editable: true, source_html: "<p>Comment nous décidons.</p>" }, v1: "/playbook/chapters/10/edit",
  coauteurs: [{ id: 3, nom: "Noé Lambert" }], candidats: [{ id: 4, nom: "Iris Dubois" }],
  rang: { position: 1, total: 3 },
};

const STATUTS = [
  { cle: "draft" as const, libelle: "Brouillon" },
  { cle: "review" as const, libelle: "En relecture" },
  { cle: "published" as const, libelle: "Publiée" },
];

const NOUVELLE: NouvellePage = { chapitre: { id: 10, titre: "Notre gouvernance", lien: "/app/playbook/chapitres/10" }, statuts: STATUTS, membres: MEMBRES, auteurs: [2] };

const EDITION_PAGE: EditionPage = {
  id: 12, titre: "Nos valeurs", lien: "/app/playbook/pages/12", chapitre: NOUVELLE.chapitre,
  corps: { editable: true, source_html: "<p>Le vivant d'abord.</p>" }, v1: "/playbook/pages/12/edit",
  statut: "published", page_cle: false, revision_le: null, auteurs: [2], statuts: STATUTS, membres: MEMBRES,
};

const CORBEILLE: Corbeille = {
  intro: "Ce qui a été supprimé du Playbook. Rien n'est jamais purgé.",
  vide: "La corbeille est vide.",
  elements: [
    { id: 20, titre: "Ancienne charte", genre: "Page", chapitre: "Notre gouvernance", supprime_le: "supprimée le 2 décembre 2026" },
    { id: 21, titre: "Outils", genre: "Chapitre", chapitre: null, supprime_le: "supprimé le 1 décembre 2026" },
  ],
};

type Reponse = { status: number; body: unknown };
type Appel = { url: string; method: string; body: Record<string, unknown> | null };

function stub(route: (url: string, method: string, body: Record<string, unknown> | null) => Reponse | undefined) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const body = typeof init.body === "string" ? (JSON.parse(init.body) as Record<string, unknown>) : null;
      appels.push({ url, method, body });
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const r = route(url, method, body) ?? { status: 404, body: { error: { code: "not_found" } } };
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

const ecrits = (appels: Appel[]) => appels.filter((a) => a.method !== "GET");

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Écrire le Playbook", () => {
  it("nouveau chapitre : sans titre, le champ le dit et prend le focus ; créé, on arrive sur le chapitre avec l'annonce", async () => {
    const appels = stub((url, method) => {
      if (url.endsWith("/my/playbook") && method === "GET") return { status: 200, body: { playbook: ACCUEIL } };
      if (url.endsWith("/my/playbook/chapters") && method === "POST") return { status: 201, body: { playbook_chapter: CHAPITRE, notice: "Le chapitre est créé." } };
      if (url.endsWith("/my/playbook/chapters/10")) return { status: 200, body: { playbook_chapter: CHAPITRE } };
      return undefined;
    });
    const router = renderPage("/playbook/chapitres/nouveau");
    await attendreFocus("heading", { level: 1, name: "Nouveau chapitre" });
    fireEvent.click(screen.getByRole("button", { name: "Créer le chapitre" }));
    await waitFor(() => expect(screen.getByRole("textbox", { name: /Titre/ })).toHaveFocus());
    expect(screen.getByText("Donne un titre.")).toBeInTheDocument();
    expect(ecrits(appels)).toHaveLength(0);

    fireEvent.change(screen.getByRole("textbox", { name: /Titre/ }), { target: { value: "  Notre gouvernance " } });
    fireEvent.click(screen.getByRole("button", { name: "Créer le chapitre" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/playbook/chapitres/10"));
    expect(ecrits(appels)[0]!.body).toMatchObject({ title: "Notre gouvernance" });
    await waitFor(() => expect(screen.getByText("Le chapitre est créé.")).toBeInTheDocument());
  });

  it("nouveau chapitre : un membre qui n'est pas admin ne voit pas le formulaire", async () => {
    stub((url) => (url.endsWith("/my/playbook") ? { status: 200, body: { playbook: { ...ACCUEIL, gestion: false } } } : undefined));
    renderPage("/playbook/chapitres/nouveau");
    await attendreFocus("heading", { level: 1, name: "Nouveau chapitre" });
    expect(screen.getByText("Seuls les admins du hub gèrent les chapitres du Playbook.")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Créer le chapitre" })).toBeNull();
  });

  it("nouveau chapitre refusé en prise d'identité : l'alerte du serveur prend le focus", async () => {
    stub((url, method) => {
      if (url.endsWith("/my/playbook") && method === "GET") return { status: 200, body: { playbook: ACCUEIL } };
      if (method === "POST") return { status: 403, body: { error: { code: "impersonation_refused", message: "Écris le Playbook en ton nom propre." } } };
      return undefined;
    });
    renderPage("/playbook/chapitres/nouveau");
    await attendreFocus("heading", { level: 1, name: "Nouveau chapitre" });
    fireEvent.change(screen.getByRole("textbox", { name: /Titre/ }), { target: { value: "Outils" } });
    fireEvent.click(screen.getByRole("button", { name: "Créer le chapitre" }));
    await waitFor(() => expect(screen.getByRole("alert")).toHaveFocus());
    expect(screen.getByRole("alert")).toHaveTextContent("Écris le Playbook en ton nom propre.");
  });

  it("modifier un chapitre : ajouter et retirer un co-auteur, le focus revient au titre de la section", async () => {
    // Le serveur tient l'état : la relecture qui suit un geste le rend à jour.
    let etat = EDITION_CHAPITRE;
    const appels = stub((url, method) => {
      if (url.endsWith("/chapters/10/edit")) return { status: 200, body: { playbook_chapter_edit: etat } };
      if (url.endsWith("/chapters/10/coauthors") && method === "POST") {
        etat = { ...etat, coauteurs: [...etat.coauteurs, { id: 4, nom: "Iris Dubois" }], candidats: [] };
        return { status: 200, body: { playbook_chapter_edit: etat, notice: "Iris Dubois est co-autrice." } };
      }
      if (url.endsWith("/chapters/10/coauthors/3") && method === "DELETE") {
        etat = { ...etat, coauteurs: etat.coauteurs.filter((c) => c.id !== 3) };
        return { status: 200, body: { playbook_chapter_edit: etat, notice: "Co-auteur retiré." } };
      }
      return undefined;
    });
    renderPage("/playbook/chapitres/10/modifier");
    await attendreFocus("heading", { level: 1, name: "Modifier le chapitre" });
    const section = screen.getByTestId("playbook-coauteurs");
    fireEvent.click(within(section).getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(within(section).getByRole("alert")).toHaveFocus());
    expect(within(section).getByRole("alert")).toHaveTextContent("Choisis d'abord la personne à ajouter.");
    expect(ecrits(appels)).toHaveLength(0);
    fireEvent.change(within(section).getByRole("combobox", { name: "Ajouter un co-auteur" }), { target: { value: "4" } });
    fireEvent.click(within(section).getByRole("button", { name: "Ajouter" }));
    await attendreFocus("heading", { level: 2, name: "Co-auteurs" });
    expect(ecrits(appels).at(-1)).toMatchObject({ method: "POST", body: { user_id: 4 } });
    expect(await screen.findByText("Iris Dubois est co-autrice.")).toHaveAttribute("role", "status");
    expect(within(section).getByText("Iris Dubois")).toBeInTheDocument();

    fireEvent.click(within(section).getByRole("button", { name: "Retirer Noé Lambert" }));
    const question = within(section).getByRole("group", { name: "Retirer Noé Lambert des co-auteurs de ce chapitre ?" });
    fireEvent.click(within(question).getByRole("button", { name: "Retirer" }));
    await waitFor(() => expect(ecrits(appels).at(-1)).toMatchObject({ method: "DELETE" }));
    await attendreFocus("heading", { level: 2, name: "Co-auteurs" });
    await waitFor(() => expect(within(section).queryByText("Noé Lambert")).toBeNull());
  });

  it("modifier un chapitre : le descendre garde le focus sur « Descendre », le supprimer ramène au Playbook avec l'annonce", async () => {
    let etat = EDITION_CHAPITRE;
    const appels = stub((url, method) => {
      if (url.endsWith("/chapters/10/edit")) return { status: 200, body: { playbook_chapter_edit: etat } };
      if (url.endsWith("/chapters/10/move")) {
        etat = { ...etat, rang: { position: 2, total: 3 } };
        return { status: 200, body: { playbook_chapter_edit: etat, notice: "Ordre enregistré." } };
      }
      if (url.endsWith("/chapters/10") && method === "DELETE") return { status: 200, body: { notice: "Le chapitre est supprimé.", lien: "/app/playbook" } };
      if (url.endsWith("/my/playbook")) return { status: 200, body: { playbook: ACCUEIL } };
      return undefined;
    });
    const router = renderPage("/playbook/chapitres/10/modifier");
    await attendreFocus("heading", { level: 1, name: "Modifier le chapitre" });
    expect(screen.queryByRole("button", { name: "Monter" })).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: "Descendre" }));
    await waitFor(() => expect(screen.getByText("Chapitre 2 sur 3.")).toBeInTheDocument());
    await attendreFocus("button", { name: "Descendre" });
    expect(ecrits(appels).at(-1)).toMatchObject({ method: "PATCH", body: { direction: "down" } });
    expect(await screen.findByText("Ordre enregistré. Position 2 sur 3.")).toHaveAttribute("role", "status");

    fireEvent.click(screen.getByRole("button", { name: "Supprimer le chapitre" }));
    await waitFor(() => expect(document.activeElement).toHaveTextContent("Supprimer le chapitre"));
    fireEvent.click(document.activeElement!);
    await waitFor(() => expect(router.state.location.pathname).toBe("/playbook"));
    expect(router.state.location.state).toEqual({ annonce: "Le chapitre est supprimé." });
  });

  it("une présentation avec pièces jointes reste telle quelle, et n'est pas renvoyée", async () => {
    const appels = stub((url, method) => {
      if (url.endsWith("/chapters/10/edit"))
        return { status: 200, body: { playbook_chapter_edit: { ...EDITION_CHAPITRE, description: { editable: false, source_html: null }, v1: "/playbook/chapters/10/edit" } } };
      if (url.endsWith("/chapters/10") && method === "PATCH") return { status: 200, body: { playbook_chapter: CHAPITRE, notice: "Le chapitre est modifié." } };
      if (url.endsWith("/chapters/10")) return { status: 200, body: { playbook_chapter: CHAPITRE } };
      return undefined;
    });
    renderPage("/playbook/chapitres/10/modifier");
    await attendreFocus("heading", { level: 1, name: "Modifier le chapitre" });
    expect(screen.queryByRole("link", { name: /ancienne version/ })).toBeNull();
    expect(screen.getByText(/il reste tel quel/)).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(ecrits(appels)).toHaveLength(1));
    expect(ecrits(appels)[0]!.body).toEqual({ title: "Notre gouvernance" });
  });

  it("nouvelle page : ses réglages partent avec elle, et on arrive sur la page", async () => {
    const appels = stub((url, method) => {
      if (url.endsWith("/chapters/10/pages/new")) return { status: 200, body: { playbook_page_new: NOUVELLE } };
      if (url.endsWith("/chapters/10/pages") && method === "POST") return { status: 201, body: { lien: "/app/playbook/pages/30", notice: "La page est créée." } };
      return undefined;
    });
    const router = renderPage("/playbook/chapitres/10/pages/nouvelle");
    await attendreFocus("heading", { level: 1, name: "Nouvelle page" });
    fireEvent.change(screen.getByRole("textbox", { name: /Titre/ }), { target: { value: "Accueillir un stagiaire" } });
    fireEvent.change(screen.getByRole("combobox", { name: "Statut" }), { target: { value: "review" } });
    fireEvent.change(screen.getByLabelText("Date de révision"), { target: { value: "2027-03-01" } });
    fireEvent.click(within(screen.getByTestId("playbook-choix-auteurs")).getByRole("checkbox", { name: "Noé Lambert" }));
    fireEvent.click(screen.getByRole("checkbox", { name: /Page clé/ }));
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/playbook/pages/30"));
    expect(ecrits(appels)[0]!.body).toMatchObject({ title: "Accueillir un stagiaire", status: "review", key_page: true, review_on: "2027-03-01", author_ids: [2, 3] });
    expect(router.state.location.state).toEqual({ annonce: "La page est créée." });
  });

  it("modifier une page : une date refusée par le serveur se dit au champ, qui prend le focus", async () => {
    stub((url, method) => {
      if (url.endsWith("/pages/12/edit")) return { status: 200, body: { playbook_page_edit: EDITION_PAGE } };
      if (url.endsWith("/pages/12") && method === "PATCH")
        return { status: 422, body: { error: { code: "invalid", field: "review_on", message: "Cette date est illisible." } } };
      return undefined;
    });
    renderPage("/playbook/pages/12/modifier");
    await attendreFocus("heading", { level: 1, name: "Modifier la page" });
    expect(screen.queryByRole("link", { name: /ancienne version/ })).toBeNull();
    expect(screen.getByRole("button", { name: "Joindre un fichier" })).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(screen.getByLabelText("Date de révision")).toHaveFocus());
    expect(screen.getByLabelText("Date de révision")).toHaveAttribute("aria-invalid", "true");
    expect(screen.getByRole("alert")).toHaveTextContent("Cette date est illisible.");
  });

  it("modifier une page qu'on ne tient pas : le refus est dit, sans formulaire", async () => {
    stub((url) => (url.endsWith("/pages/12/edit") ? { status: 403, body: { error: { code: "forbidden" } } } : undefined));
    renderPage("/playbook/pages/12/modifier");
    await attendreFocus("heading", { level: 1, name: "Modifier la page" });
    expect(screen.getByText("Seuls les admins du hub et les co-auteurs du chapitre modifient ses pages.")).toBeInTheDocument();
    expect(screen.queryByTestId("playbook-page-form")).toBeNull();
  });

  it("la corbeille : restaurer annonce et passe le focus au « Restaurer » suivant", async () => {
    const appels = stub((url, method) => {
      if (url.endsWith("/my/playbook/trash")) return { status: 200, body: { playbook_trash: CORBEILLE } };
      if (url.endsWith("/trash/20/restore") && method === "POST")
        return { status: 200, body: { playbook_trash: { ...CORBEILLE, elements: CORBEILLE.elements.slice(1) }, notice: "« Ancienne charte » est restauré." } };
      return undefined;
    });
    renderPage("/playbook/corbeille");
    await attendreFocus("heading", { level: 1, name: "Corbeille du Playbook" });
    expect(screen.getByTestId("playbook-corbeille")).toHaveTextContent("Page · Notre gouvernance · supprimée le 2 décembre 2026");
    fireEvent.click(screen.getByRole("button", { name: "Restaurer « Ancienne charte »" }));
    await attendreFocus("button", { name: "Restaurer « Outils »" });
    expect(ecrits(appels)).toHaveLength(1);
    expect(await screen.findByText("« Ancienne charte » est restauré.")).toHaveAttribute("role", "status");
  });
});
