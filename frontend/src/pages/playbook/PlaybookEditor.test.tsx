import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { PlaybookHome, PlaybookChapter, Trash, ChapterEditing, PageEditing, NewPage } from "../../api/playbook";
import { waitFocus } from "../../test/waitFor";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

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

const TABLE_OF_CONTENTS = { chapters: [], gestion: true };
const HOME: PlaybookHome = { sommaire: TABLE_OF_CONTENTS, to_read: [], to_read_title: null, gestion: true };

const CHAPTER: PlaybookChapter = {
  sommaire: TABLE_OF_CONTENTS, id: 10, titre: "Notre gouvernance", description_html: null, coauthors: [], pages: [],
  gestes: { write: true, modifier: true },
};

const MEMBERS = [{ id: 2, nom: "Léa Martin" }, { id: 3, nom: "Noé Lambert" }, { id: 4, nom: "Iris Dubois" }];

const CHAPTER_EDITING: ChapterEditing = {
  id: 10, titre: "Notre gouvernance", lien: "/app/playbook/chapters/10",
  description: { editable: true, source_html: "<p>Comment nous décidons.</p>" }, v1: "/playbook/chapters/10/edit",
  coauthors: [{ id: 3, nom: "Noé Lambert" }], candidates: [{ id: 4, nom: "Iris Dubois" }],
  rang: { position: 1, total: 3 },
};

const STATUSES = [
  { cle: "draft" as const, libelle: "Brouillon" },
  { cle: "review" as const, libelle: "En relecture" },
  { cle: "published" as const, libelle: "Publiée" },
];

const NEW: NewPage = { chapitre: { id: 10, titre: "Notre gouvernance", lien: "/app/playbook/chapters/10" }, statuses: STATUSES, membres: MEMBERS, authors: [2] };

const PAGE_EDITING: PageEditing = {
  id: 12, titre: "Nos valeurs", lien: "/app/playbook/pages/12", chapitre: NEW.chapitre,
  corps: { editable: true, source_html: "<p>Le vivant d'abord.</p>" }, v1: "/playbook/pages/12/edit",
  statut: "published", page_key: false, reviewed_on: null, authors: [2], statuses: STATUSES, membres: MEMBERS,
};

const TRASH: Trash = {
  intro: "Ce qui a été supprimé du Playbook. Rien n'est jamais purgé.",
  vide: "La corbeille est vide.",
  elements: [
    { id: 20, titre: "Ancienne charte", genre: "Page", chapitre: "Notre gouvernance", deleted_on: "supprimée le 2 décembre 2026" },
    { id: 21, titre: "Outils", genre: "Chapitre", chapitre: null, deleted_on: "supprimé le 1 décembre 2026" },
  ],
};

type Answer = { status: number; body: unknown };
type Call = { url: string; method: string; body: Record<string, unknown> | null };

function stub(route: (url: string, method: string, body: Record<string, unknown> | null) => Answer | undefined) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const body = typeof init.body === "string" ? (JSON.parse(init.body) as Record<string, unknown>) : null;
      calls.push({ url, method, body });
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      const r = route(url, method, body) ?? { status: 404, body: { error: { code: "not_found" } } };
      return Promise.resolve(new Response(JSON.stringify(r.body), { status: r.status }));
    }),
  );
  return calls;
}

function renderPage(path: string) {
  const router = createMemoryRouter(routes, { initialEntries: [path] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const written = (calls: Call[]) => calls.filter((a) => a.method !== "GET");

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Écrire le Playbook", () => {
  it("nouveau chapitre : sans titre, le champ le dit et prend le focus ; créé, on arrive sur le chapitre avec l'annonce", async () => {
    const calls = stub((url, method) => {
      if (url.endsWith("/my/playbook") && method === "GET") return { status: 200, body: { playbook: HOME } };
      if (url.endsWith("/my/playbook/chapters") && method === "POST") return { status: 201, body: { playbook_chapter: CHAPTER, notice: "Le chapitre est créé." } };
      if (url.endsWith("/my/playbook/chapters/10")) return { status: 200, body: { playbook_chapter: CHAPTER } };
      return undefined;
    });
    const router = renderPage("/playbook/chapters/new");
    await waitFocus("heading", { level: 1, name: "Nouveau chapitre" });
    fireEvent.click(screen.getByRole("button", { name: "Créer le chapitre" }));
    await waitFor(() => expect(screen.getByRole("textbox", { name: /Titre/ })).toHaveFocus());
    expect(screen.getByText("Donne un titre.")).toBeInTheDocument();
    expect(written(calls)).toHaveLength(0);

    fireEvent.change(screen.getByRole("textbox", { name: /Titre/ }), { target: { value: "  Notre gouvernance " } });
    fireEvent.click(screen.getByRole("button", { name: "Créer le chapitre" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/playbook/chapters/10"));
    expect(written(calls)[0]!.body).toMatchObject({ title: "Notre gouvernance" });
    await waitFor(() => expect(screen.getByText("Le chapitre est créé.")).toBeInTheDocument());
  });

  it("nouveau chapitre : un membre qui n'est pas admin ne voit pas le formulaire", async () => {
    stub((url) => (url.endsWith("/my/playbook") ? { status: 200, body: { playbook: { ...HOME, gestion: false } } } : undefined));
    renderPage("/playbook/chapters/new");
    await waitFocus("heading", { level: 1, name: "Nouveau chapitre" });
    expect(screen.getByText("Seuls les admins du hub gèrent les chapitres du Playbook.")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Créer le chapitre" })).toBeNull();
  });

  it("nouveau chapitre refusé en prise d'identité : l'alerte du serveur prend le focus", async () => {
    stub((url, method) => {
      if (url.endsWith("/my/playbook") && method === "GET") return { status: 200, body: { playbook: HOME } };
      if (method === "POST") return { status: 403, body: { error: { code: "impersonation_refused", message: "Écris le Playbook en ton nom propre." } } };
      return undefined;
    });
    renderPage("/playbook/chapters/new");
    await waitFocus("heading", { level: 1, name: "Nouveau chapitre" });
    fireEvent.change(screen.getByRole("textbox", { name: /Titre/ }), { target: { value: "Outils" } });
    fireEvent.click(screen.getByRole("button", { name: "Créer le chapitre" }));
    await waitFor(() => expect(screen.getByRole("alert")).toHaveFocus());
    expect(screen.getByRole("alert")).toHaveTextContent("Écris le Playbook en ton nom propre.");
  });

  it("modifier un chapitre : ajouter et retirer un co-auteur, le focus revient au titre de la section", async () => {
    // Le serveur tient l'état : la relecture qui suit un geste le rend à jour.
    let state = CHAPTER_EDITING;
    const calls = stub((url, method) => {
      if (url.endsWith("/chapters/10/edit")) return { status: 200, body: { playbook_chapter_edit: state } };
      if (url.endsWith("/chapters/10/coauthors") && method === "POST") {
        state = { ...state, coauthors: [...state.coauthors, { id: 4, nom: "Iris Dubois" }], candidates: [] };
        return { status: 200, body: { playbook_chapter_edit: state, notice: "Iris Dubois est co-autrice." } };
      }
      if (url.endsWith("/chapters/10/coauthors/3") && method === "DELETE") {
        state = { ...state, coauthors: state.coauthors.filter((c) => c.id !== 3) };
        return { status: 200, body: { playbook_chapter_edit: state, notice: "Co-auteur retiré." } };
      }
      return undefined;
    });
    renderPage("/playbook/chapters/10/edit");
    await waitFocus("heading", { level: 1, name: "Modifier le chapitre" });
    const section = screen.getByTestId("playbook-coauteurs");
    fireEvent.click(within(section).getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(within(section).getByRole("alert")).toHaveFocus());
    expect(within(section).getByRole("alert")).toHaveTextContent("Choisis d'abord la personne à ajouter.");
    expect(written(calls)).toHaveLength(0);
    fireEvent.change(within(section).getByRole("combobox", { name: "Ajouter un co-auteur" }), { target: { value: "4" } });
    fireEvent.click(within(section).getByRole("button", { name: "Ajouter" }));
    await waitFocus("heading", { level: 2, name: "Co-auteurs" });
    expect(written(calls).at(-1)).toMatchObject({ method: "POST", body: { user_id: 4 } });
    expect(await screen.findByText("Iris Dubois est co-autrice.")).toHaveAttribute("role", "status");
    expect(within(section).getByText("Iris Dubois")).toBeInTheDocument();

    fireEvent.click(within(section).getByRole("button", { name: "Retirer Noé Lambert" }));
    const question = within(section).getByRole("group", { name: "Retirer Noé Lambert des co-auteurs de ce chapitre ?" });
    fireEvent.click(within(question).getByRole("button", { name: "Retirer" }));
    await waitFor(() => expect(written(calls).at(-1)).toMatchObject({ method: "DELETE" }));
    await waitFocus("heading", { level: 2, name: "Co-auteurs" });
    await waitFor(() => expect(within(section).queryByText("Noé Lambert")).toBeNull());
  });

  it("modifier un chapitre : le descendre garde le focus sur « Descendre », le supprimer ramène au Playbook avec l'annonce", async () => {
    let state = CHAPTER_EDITING;
    const calls = stub((url, method) => {
      if (url.endsWith("/chapters/10/edit")) return { status: 200, body: { playbook_chapter_edit: state } };
      if (url.endsWith("/chapters/10/move")) {
        state = { ...state, rang: { position: 2, total: 3 } };
        return { status: 200, body: { playbook_chapter_edit: state, notice: "Ordre enregistré." } };
      }
      if (url.endsWith("/chapters/10") && method === "DELETE") return { status: 200, body: { notice: "Le chapitre est supprimé.", lien: "/app/playbook" } };
      if (url.endsWith("/my/playbook")) return { status: 200, body: { playbook: HOME } };
      return undefined;
    });
    const router = renderPage("/playbook/chapters/10/edit");
    await waitFocus("heading", { level: 1, name: "Modifier le chapitre" });
    expect(screen.queryByRole("button", { name: "Monter" })).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: "Descendre" }));
    await waitFor(() => expect(screen.getByText("Chapitre 2 sur 3.")).toBeInTheDocument());
    await waitFocus("button", { name: "Descendre" });
    expect(written(calls).at(-1)).toMatchObject({ method: "PATCH", body: { direction: "down" } });
    expect(await screen.findByText("Ordre enregistré. Position 2 sur 3.")).toHaveAttribute("role", "status");

    fireEvent.click(screen.getByRole("button", { name: "Supprimer le chapitre" }));
    await waitFor(() => expect(document.activeElement).toHaveTextContent("Supprimer le chapitre"));
    fireEvent.click(document.activeElement!);
    await waitFor(() => expect(router.state.location.pathname).toBe("/playbook"));
    expect(router.state.location.state).toEqual({ annonce: "Le chapitre est supprimé." });
  });

  it("une présentation avec pièces jointes reste telle quelle, et n'est pas renvoyée", async () => {
    const calls = stub((url, method) => {
      if (url.endsWith("/chapters/10/edit"))
        return { status: 200, body: { playbook_chapter_edit: { ...CHAPTER_EDITING, description: { editable: false, source_html: null }, v1: "/playbook/chapters/10/edit" } } };
      if (url.endsWith("/chapters/10") && method === "PATCH") return { status: 200, body: { playbook_chapter: CHAPTER, notice: "Le chapitre est modifié." } };
      if (url.endsWith("/chapters/10")) return { status: 200, body: { playbook_chapter: CHAPTER } };
      return undefined;
    });
    renderPage("/playbook/chapters/10/edit");
    await waitFocus("heading", { level: 1, name: "Modifier le chapitre" });
    expect(screen.queryByRole("link", { name: /ancienne version/ })).toBeNull();
    expect(screen.getByText(/il reste tel quel/)).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(written(calls)).toHaveLength(1));
    expect(written(calls)[0]!.body).toEqual({ title: "Notre gouvernance" });
  });

  it("nouvelle page : ses réglages partent avec elle, et on arrive sur la page", async () => {
    const calls = stub((url, method) => {
      if (url.endsWith("/chapters/10/pages/new")) return { status: 200, body: { playbook_page_new: NEW } };
      if (url.endsWith("/chapters/10/pages") && method === "POST") return { status: 201, body: { lien: "/app/playbook/pages/30", notice: "La page est créée." } };
      return undefined;
    });
    const router = renderPage("/playbook/chapters/10/pages/new");
    await waitFocus("heading", { level: 1, name: "Nouvelle page" });
    fireEvent.change(screen.getByRole("textbox", { name: /Titre/ }), { target: { value: "Accueillir un stagiaire" } });
    fireEvent.change(screen.getByRole("combobox", { name: "Statut" }), { target: { value: "review" } });
    fireEvent.change(screen.getByLabelText("Date de révision"), { target: { value: "2027-03-01" } });
    fireEvent.click(within(screen.getByTestId("playbook-choix-auteurs")).getByRole("checkbox", { name: "Noé Lambert" }));
    fireEvent.click(screen.getByRole("checkbox", { name: /Page clé/ }));
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/playbook/pages/30"));
    expect(written(calls)[0]!.body).toMatchObject({ title: "Accueillir un stagiaire", status: "review", key_page: true, review_on: "2027-03-01", author_ids: [2, 3] });
    expect(router.state.location.state).toEqual({ annonce: "La page est créée." });
  });

  it("modifier une page : une date refusée par le serveur se dit au champ, qui prend le focus", async () => {
    stub((url, method) => {
      if (url.endsWith("/pages/12/edit")) return { status: 200, body: { playbook_page_edit: PAGE_EDITING } };
      if (url.endsWith("/pages/12") && method === "PATCH")
        return { status: 422, body: { error: { code: "invalid", field: "review_on", message: "Cette date est illisible." } } };
      return undefined;
    });
    renderPage("/playbook/pages/12/edit");
    await waitFocus("heading", { level: 1, name: "Modifier la page" });
    expect(screen.queryByRole("link", { name: /ancienne version/ })).toBeNull();
    expect(screen.getByRole("button", { name: "Joindre un fichier" })).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(screen.getByLabelText("Date de révision")).toHaveFocus());
    expect(screen.getByLabelText("Date de révision")).toHaveAttribute("aria-invalid", "true");
    expect(screen.getByRole("alert")).toHaveTextContent("Cette date est illisible.");
  });

  it("modifier une page qu'on ne tient pas : le refus est dit, sans formulaire", async () => {
    stub((url) => (url.endsWith("/pages/12/edit") ? { status: 403, body: { error: { code: "forbidden" } } } : undefined));
    renderPage("/playbook/pages/12/edit");
    await waitFocus("heading", { level: 1, name: "Modifier la page" });
    expect(screen.getByText("Seuls les admins du hub et les co-auteurs du chapitre modifient ses pages.")).toBeInTheDocument();
    expect(screen.queryByTestId("playbook-page-form")).toBeNull();
  });

  it("la corbeille : restaurer annonce et passe le focus au « Restaurer » suivant", async () => {
    const calls = stub((url, method) => {
      if (url.endsWith("/my/playbook/trash")) return { status: 200, body: { playbook_trash: TRASH } };
      if (url.endsWith("/trash/20/restore") && method === "POST")
        return { status: 200, body: { playbook_trash: { ...TRASH, elements: TRASH.elements.slice(1) }, notice: "« Ancienne charte » est restauré." } };
      return undefined;
    });
    renderPage("/playbook/trash");
    await waitFocus("heading", { level: 1, name: "Corbeille du Playbook" });
    expect(screen.getByTestId("playbook-corbeille")).toHaveTextContent("Page · Notre gouvernance · supprimée le 2 décembre 2026");
    fireEvent.click(screen.getByRole("button", { name: "Restaurer « Ancienne charte »" }));
    await waitFocus("button", { name: "Restaurer « Outils »" });
    expect(written(calls)).toHaveLength(1);
    expect(await screen.findByText("« Ancienne charte » est restauré.")).toHaveAttribute("role", "status");
  });
});
