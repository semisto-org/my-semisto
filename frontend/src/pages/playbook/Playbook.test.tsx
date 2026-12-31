import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { PlaybookHome, PlaybookChapter, PlaybookHistory, PagePlaybook, TableOfContents } from "../../api/playbook";
import { waitFocus } from "../../test/waitFor";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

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

const TABLE_OF_CONTENTS: TableOfContents = {
  chapters: [
    {
      id: 10, title: "Notre gouvernance", link: "/app/playbook/chapters/10",
      pages: [
        { id: 11, title: "Prise de décision", link: "/app/playbook/pages/11", status: null },
        { id: 12, title: "Nos valeurs", link: "/app/playbook/pages/12", status: null },
      ],
    },
  ],
  management: false,
};

const HOME: PlaybookHome = {
  toc: TABLE_OF_CONTENTS,
  to_read: [{ id: 12, title: "Nos valeurs", link: "/app/playbook/pages/12" }],
  to_read_title: "Une page clé à lire",
  management: false,
};

const CHAPTER: PlaybookChapter = {
  toc: { ...TABLE_OF_CONTENTS, management: true },
  id: 10,
  title: "Notre gouvernance",
  description_html: "<p>Comment nous décidons.</p>",
  coauthors: [{ id: 3, name: "Noé Lambert", avatar_url: null }],
  pages: [
    { id: 11, title: "Prise de décision", link: "/app/playbook/pages/11", status: null, key: false, authors: "Léa Martin" },
    { id: 13, title: "Rôles en chantier", link: "/app/playbook/pages/13", status: { key: "draft", label: "Brouillon" }, key: false, authors: "" },
  ],
  gestures: { write: true, edit: true },
};

const PAGE: PagePlaybook = {
  toc: TABLE_OF_CONTENTS,
  id: 12,
  title: "Nos valeurs",
  chapter: { id: 10, title: "Notre gouvernance", link: "/app/playbook/chapters/10" },
  authors: [{ id: 1, name: "Noé Lambert", avatar_url: null }],
  updated: "Mis à jour le 3 décembre 2026",
  history: { label: "une version précédente", link: "/app/playbook/pages/12/history" },
  status: null,
  revision: null,
  body_html: "<p>Le vivant d'abord.</p>",
  page_key: { read: null, invitee: "C'est une page clé : confirme que tu l'as lue.", readers: null },
  previous: { title: "Prise de décision", link: "/app/playbook/pages/11" },
  following: null,
  comment_prompt: "Tu vois quelque chose à améliorer ? Propose ta modification en commentaire.",
  hub_id: 1,
  thread: { comments: [], boosts: [], subscribers: [], subscriber: false },
  open_thread: true,
  gestures: { edit: false },
};

const HISTORY: PlaybookHistory = {
  toc: TABLE_OF_CONTENTS,
  id: 12,
  title: "Nos valeurs",
  link: "/app/playbook/pages/12",
  intro: "Chaque modification, qui l'a faite et ce qui a changé.",
  empty: "Cette page n'a pas encore été modifiée.",
  versions: [
    {
      author: { id: 1, name: "Noé Lambert", avatar_url: null },
      label: "Noé Lambert a modifié la page le 3 décembre 2026",
      title: { before: "Valeurs", after: "Nos valeurs" },
      chunks: [{ kind: "egal", text: "Le vivant " }, { kind: "retire", text: "avant tout" }, { kind: "ajoute", text: "d'abord" }],
    },
  ],
};

type Answer = { status: number; body: unknown };

function stub(route: (url: string, method: string) => Answer | undefined) {
  const calls: { url: string; method: string }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      calls.push({ url, method });
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      const r = route(url, method) ?? { status: 404, body: { error: { code: "not_found" } } };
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

describe("Playbook", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("l'accueil : les pages clés à lire, les chapitres, le sommaire ; aucun lien d'écriture pour un membre", async () => {
    stub((url) => (url.endsWith("/my/playbook") ? { status: 200, body: { playbook: HOME } } : undefined));
    renderPage("/playbook");
    await waitFocus("heading", { level: 1, name: "Playbook" });
    const toRead = screen.getByTestId("playbook-a-lire");
    expect(within(toRead).getByRole("heading", { name: "Une page clé à lire" })).toBeInTheDocument();
    expect(within(toRead).getByRole("link", { name: "Nos valeurs" })).toHaveAttribute("href", "/playbook/pages/12");
    expect(screen.getByTestId("playbook-chapitre")).toHaveTextContent("Notre gouvernance");
    expect(screen.getByTestId("playbook-chapitre")).toHaveTextContent("2 pages");
    const tableOfContents = screen.getByRole("navigation", { name: "Sommaire du Playbook" });
    expect(within(tableOfContents).getByRole("link", { name: "Playbook" })).toHaveAttribute("aria-current", "page");
    expect(within(tableOfContents).getByRole("link", { name: "Prise de décision" })).toHaveAttribute("href", "/playbook/pages/11");
    expect(screen.queryByRole("link", { name: "Nouveau chapitre" })).toBeNull();
  });

  it("un chapitre : description, co-auteurs, pages et statut ; les gestes d'écriture", async () => {
    stub((url) => (url.endsWith("/my/playbook/chapters/10") ? { status: 200, body: { playbook_chapter: CHAPTER } } : undefined));
    renderPage("/playbook/chapters/10");
    await waitFocus("heading", { level: 1, name: "Notre gouvernance" });
    expect(screen.getByText("Comment nous décidons.")).toBeInTheDocument();
    expect(screen.getByText("Noé Lambert")).toBeInTheDocument();
    const [decision, worksite] = screen.getAllByTestId("playbook-page");
    expect(within(decision!).getByRole("link", { name: "Prise de décision" })).toHaveAttribute("href", "/playbook/pages/11");
    expect(worksite).toHaveTextContent("Brouillon");
    expect(screen.getByRole("link", { name: "Nouvelle page" })).toHaveAttribute("href", "/playbook/chapters/10/pages/new");
    expect(screen.getByRole("link", { name: "Modifier le chapitre" })).toHaveAttribute("href", "/playbook/chapters/10/edit");
    expect(screen.getByRole("link", { name: "Corbeille du Playbook" })).toHaveAttribute("href", "/playbook/trash");
    expect(screen.getByRole("link", { name: "Nouveau chapitre" })).toHaveAttribute("href", "/playbook/chapters/new");
  });

  it("une page : corps, auteurs, historique, voisine, discussion ; « J'ai lu » le dit et prend le focus", async () => {
    let read = false;
    const calls = stub((url, method) => {
      if (url.endsWith("/my/playbook/pages/12/read") && method === "POST") {
        read = true;
        return { status: 200, body: { playbook_page: { ...PAGE, page_key: { ...PAGE.page_key!, read: "Tu as lu cette page le 4 décembre 2026." } }, notice: "Merci, c'est noté." } };
      }
      if (url.endsWith("/my/playbook/pages/12")) return { status: 200, body: { playbook_page: read ? { ...PAGE, page_key: { ...PAGE.page_key!, read: "Tu as lu cette page le 4 décembre 2026." } } : PAGE } };
      if (url.endsWith("/my/playbook")) return { status: 200, body: { playbook: HOME } };
    });
    renderPage("/playbook/pages/12");
    await waitFocus("heading", { level: 1, name: "Nos valeurs" });
    expect(screen.getByText("Le vivant d'abord.")).toBeInTheDocument();
    expect(screen.getByTestId("playbook-auteurs")).toHaveTextContent("Noé Lambert");
    expect(screen.getByRole("link", { name: "une version précédente" })).toHaveAttribute("href", "/playbook/pages/12/history");
    const pagination = screen.getByRole("navigation", { name: "Pages du chapitre" });
    expect(within(pagination).getByRole("link", { name: /Page précédente :\s*Prise de décision/ })).toHaveAttribute("href", "/playbook/pages/11");
    expect(screen.getByRole("heading", { level: 2, name: "Discussion" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Suivre cette page" })).toBeInTheDocument();
    const thread = screen.getByRole("region", { name: "Commentaires" });
    const field = within(thread).getByRole("textbox", { name: "Ajouter un commentaire" });
    expect(field).toHaveAttribute("contenteditable", "true");
    expect(within(thread).getByRole("toolbar", { name: "Mise en forme" })).toBeInTheDocument();
    expect(field).toHaveAccessibleDescription(/Pour citer quelqu'un, écris @/);
    expect(screen.queryByRole("link", { name: "Modifier la page" })).toBeNull();

    fireEvent.click(screen.getByRole("button", { name: "J'ai lu" }));
    await waitFor(() => expect(screen.getByText("Tu as lu cette page le 4 décembre 2026.")).toHaveFocus());
    await waitFor(() => expect(screen.getByText("Merci, c'est noté.")).toBeInTheDocument());
    expect(screen.queryByRole("button", { name: "J'ai lu" })).toBeNull();
    expect(calls.some((a) => a.method === "POST" && a.url.endsWith("/my/playbook/pages/12/read"))).toBe(true);
  });

  it("« J'ai lu » refusé en prise d'identité : l'alerte le dit et prend le focus", async () => {
    stub((url, method) => {
      if (url.endsWith("/read") && method === "POST")
        return { status: 403, body: { error: { code: "impersonation_refused", message: "Tu regardes My Semisto à la place de quelqu'un : confirme ta lecture en ton nom propre." } } };
      if (url.endsWith("/my/playbook/pages/12")) return { status: 200, body: { playbook_page: PAGE } };
    });
    renderPage("/playbook/pages/12");
    fireEvent.click(await screen.findByRole("button", { name: "J'ai lu" }));
    const alert = await within(screen.getByTestId("playbook-page-cle")).findByRole("alert");
    expect(alert).toHaveTextContent("confirme ta lecture en ton nom propre");
    await waitFor(() => expect(alert).toHaveFocus());
    expect(screen.getByRole("button", { name: "J'ai lu" })).toBeInTheDocument();
  });

  it("une page introuvable (brouillon d'un autre) : le titre le dit et prend le focus", async () => {
    stub(() => undefined);
    renderPage("/playbook/pages/13");
    await waitFocus("heading", { level: 1, name: "Page introuvable" });
    expect(screen.getByRole("link", { name: "Revenir au Playbook" })).toHaveAttribute("href", "/playbook");
  });

  it("un chapitre qui ne se charge pas (500) : un titre neutre, pas « introuvable »", async () => {
    stub((url) => (url.endsWith("/my/playbook/chapters/10") ? { status: 500, body: { error: { code: "internal" } } } : undefined));
    renderPage("/playbook/chapters/10");
    await waitFocus("heading", { level: 1, name: "Playbook" });
    expect(screen.queryByText(/introuvable/)).toBeNull();
  });

  it("l'accueil : le titre d'un chapitre est une cible d'au moins 44 px", async () => {
    stub((url) => (url.endsWith("/my/playbook") ? { status: 200, body: { playbook: HOME } } : undefined));
    renderPage("/playbook");
    const link = within(await screen.findByTestId("playbook-chapitre")).getByRole("link", { name: "Notre gouvernance" });
    expect(link.className).toContain("min-h-11");
  });

  it("l'historique : ce qui a été retiré et ajouté, dit au lecteur d'écran", async () => {
    stub((url) => (url.endsWith("/my/playbook/pages/12/history") ? { status: 200, body: { playbook_history: HISTORY } } : undefined));
    renderPage("/playbook/pages/12/history");
    await waitFocus("heading", { level: 1, name: "Historique des versions" });
    const version = screen.getByTestId("playbook-version");
    expect(within(version).getByRole("heading", { level: 2 })).toHaveTextContent("Noé Lambert a modifié la page le 3 décembre 2026");
    expect(version).toHaveTextContent("[retiré : avant tout]");
    expect(version).toHaveTextContent("[ajouté : d'abord]");
    expect(within(screen.getByRole("navigation", { name: "Fil d'Ariane" })).getByRole("link", { name: /Nos valeurs/ })).toHaveAttribute("href", "/playbook/pages/12");
  });
});
