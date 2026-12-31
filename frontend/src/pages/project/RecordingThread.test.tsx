import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ProjectMessage } from "../../api/projectMessage";

// Le fil d'un message : le menu ••• de chaque commentaire (modifier, réagir,
// signet, lien, corbeille) et « Vu par ». Le focus ne tombe jamais sur BODY.

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }, { id: 3, name: "Semisto Catalunya", role: "member", default: false }],
    grants: [],
  },
};
const LEA = { id: 1, name: "Léa Martin" };
const JULIE = { id: 2, name: "Julie Exemple" };

const MENU = { boosts: [], can_boost: true, bookmarked: false, notified: ["Julie Exemple"] };

const DATA: ProjectMessage = {
  projet: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 3, archived: false, writable: true },
  tableau: { id: 72, title: "Tableau de messages", premier: true },
  message: {
    id: 101, title: "Plantation samedi", status: "active", category: null, author: JULIE,
    created_at: "2026-11-20T10:00:00Z", body_html: "<p>On commence à 9 h.</p>", pinned: false, voice_note: null,
  },
  commentaires: [
    {
      id: 201, author: LEA, created_at: "2026-11-21T08:30:00Z", body_html: "<p>J'apporte les bêches.</p>", nature: "internal", voice_note: null,
      ...MENU, can_edit: true, can_trash: true, source_html: "<p>J'apporte les bêches.</p>",
    },
    {
      id: 202, author: JULIE, created_at: "2026-11-21T08:40:00Z", body_html: "<p>Moi, les gants.</p>", nature: "internal", voice_note: null,
      ...MENU, can_edit: false, can_trash: false, source_html: null,
    },
  ],
  boosts: [],
  subscribers: [],
  abonne: false,
  lecteurs: {
    seen: [{ id: 1, name: "Léa Martin", first_seen_at: "2026-11-20T11:00:00Z" }],
    not_seen: [{ id: 3, name: "Tom Exemple" }],
  },
  edit: null,
};

type Call = { url: string; method: string; body?: string };

function stub(state: ProjectMessage, refusal: Record<string, { status: number; code: string }> = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      calls.push({ url, method, body: init.body as string | undefined });
      const json = (body: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(body), { status }));
      if (url.endsWith("/me")) return json(ME);
      if (url.endsWith("/read")) return Promise.resolve(new Response(null, { status: 204 }));
      const r = refusal[`${method} ${new URL(url, "http://x").pathname.replace("/api/v1", "")}`];
      if (r) return json({ error: { code: r.code } }, r.status);
      const m = new URL(url, "http://x").pathname.match(/\/recordings\/(\d+)$/);
      if (m && method === "DELETE") {
        state.commentaires = state.commentaires.filter((c) => c.id !== Number(m[1]));
        return Promise.resolve(new Response(null, { status: 204 }));
      }
      if (m && method === "PATCH") {
        const c = state.commentaires.find((x) => x.id === Number(m[1]))!;
        c.body_html = JSON.parse(init.body as string).body;
        return json({ id: c.id });
      }
      if (/\/recordings\/\d+\/boost$/.test(url) && method === "POST") {
        state.commentaires[0]!.boosts = [{ id: 9, content: "👍", author: "Léa Martin", mine: true }];
        return json({ id: 201 }, 201);
      }
      return json({ project_message: structuredClone(state) });
    }),
  );
  return calls;
}

function renderPage(hash = "") {
  const router = createMemoryRouter(routes, { initialEntries: [`/projects/7/messages/101${hash}`] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

// Le panneau d'actions d'un commentaire (le message a ses propres boutons).
const panel = (author: string) => screen.getAllByRole("group", { name: `Actions sur le commentaire de ${author}` })[0]!;

const openMenu = async (author: string) => {
  const button = await screen.findByRole("button", { name: `Actions sur le commentaire de ${author}` });
  fireEvent.click(button);
  return button;
};

describe("Fil d'un message : menu d'un commentaire et « Vu par »", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it.each(["#comment-202", "#comment_202"])("lien direct %s : défile jusqu'au commentaire et lui donne le focus, une seule fois", async (hash) => {
    const scrolled = vi.fn();
    Element.prototype.scrollIntoView = scrolled;
    stub(structuredClone(DATA));
    renderPage(hash);
    await waitFor(() => expect(document.activeElement?.id).toBe("comment-202"));
    expect(scrolled).toHaveBeenCalledTimes(1);
    // Un nouveau rendu de la liste (relecture) ne revole pas le focus.
    (document.getElementById("comment-201") as HTMLElement).focus();
    fireEvent.click(await screen.findByRole("button", { name: "Actions sur le commentaire de Léa Martin" }));
    expect(scrolled).toHaveBeenCalledTimes(1);
    expect(document.activeElement?.id).not.toBe("comment-202");
  });

  it("lien direct vers un commentaire inconnu : le focus reste sur le titre de la page", async () => {
    stub(structuredClone(DATA));
    renderPage("#comment-999");
    await screen.findByText("Moi, les gants.");
    await waitFor(() => expect(document.activeElement?.tagName).toBe("H1"));
  });

  it("l'auteur voit modifier et corbeille, pas sur le commentaire d'un autre", async () => {
    stub(structuredClone(DATA));
    renderPage();
    await openMenu("Léa Martin");
    const group = panel("Léa Martin");
    expect(within(group).getByRole("button", { name: "Modifier" })).toBeInTheDocument();
    expect(within(group).getByRole("button", { name: "Mettre à la corbeille" })).toBeInTheDocument();
    await openMenu("Julie Exemple");
    const other = panel("Julie Exemple");
    expect(within(other).queryByRole("button", { name: "Modifier" })).toBeNull();
    expect(within(other).queryByRole("button", { name: "Mettre à la corbeille" })).toBeNull();
    expect(within(other).getByRole("button", { name: "Copier le lien" })).toBeInTheDocument();
  });

  it("corbeille : confirmation en ligne, DELETE sur le commentaire, le focus va au titre du fil", async () => {
    const calls = stub(structuredClone(DATA));
    renderPage();
    await openMenu("Léa Martin");
    fireEvent.click(within(panel("Léa Martin")).getByRole("button", { name: "Mettre à la corbeille" }));
    expect(screen.getByText(/Récupérable depuis la corbeille du projet/)).toBeInTheDocument();
    expect(calls.some((a) => a.method === "DELETE")).toBe(false);
    fireEvent.click(within(screen.getByRole("group", { name: /Envoyer à la corbeille/ })).getByRole("button", { name: "Mettre à la corbeille" }));
    await waitFor(() => expect(calls.some((a) => a.method === "DELETE" && a.url.endsWith("/recordings/201"))).toBe(true));
    await waitFor(() => expect(screen.queryByText("J'apporte les bêches.")).toBeNull());
    expect(document.activeElement).not.toBe(document.body);
    expect(document.activeElement).toBe(screen.getByRole("heading", { name: "Commentaires" }));
  });

  it("modifier : PATCH du corps, le focus revient sur le commentaire", async () => {
    const calls = stub(structuredClone(DATA));
    renderPage();
    await openMenu("Léa Martin");
    fireEvent.click(within(panel("Léa Martin")).getByRole("button", { name: "Modifier" }));
    const field = await screen.findByRole("textbox", { name: "Modifier le commentaire" });
    field.innerHTML = "<p>J'apporte les bêches et les gants.</p>";
    fireEvent.input(field);
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls.some((a) => a.method === "PATCH" && a.url.endsWith("/recordings/201"))).toBe(true));
    await screen.findByText("J'apporte les bêches et les gants.");
    expect(document.activeElement).not.toBe(document.body);
    expect(document.activeElement?.id).toBe("comment-201");
  });

  it("un projet lu en lecture seule : un refus du serveur est dit, le focus reste dans la page", async () => {
    stub(structuredClone(DATA), { "DELETE /recordings/201": { status: 403, code: "read_only_project" } });
    renderPage();
    await openMenu("Léa Martin");
    fireEvent.click(within(panel("Léa Martin")).getByRole("button", { name: "Mettre à la corbeille" }));
    fireEvent.click(within(screen.getByRole("group", { name: /Envoyer à la corbeille/ })).getByRole("button", { name: "Mettre à la corbeille" }));
    const alert = await screen.findByText(/Tu ne fais que lire ce projet/);
    expect(alert).toBeInTheDocument();
    await waitFor(() => expect(document.activeElement).not.toBe(document.body));
  });

  it("« Vu par » déplie qui a lu et qui n'a pas encore lu ; rien sans lecteurs", async () => {
    stub(structuredClone(DATA));
    renderPage();
    const summary = await screen.findByText("Vu par 1 · 1 pas encore vu");
    fireEvent.click(summary);
    expect(screen.getByRole("region", { name: "Vu par" })).toHaveTextContent("Léa Martin");
    expect(screen.getByRole("region", { name: "Pas encore vu" })).toHaveTextContent("Tom Exemple");
    cleanup();
    vi.unstubAllGlobals();
    stub({ ...structuredClone(DATA), lecteurs: { seen: [], not_seen: [] } });
    renderPage();
    await screen.findByRole("heading", { level: 1, name: "Plantation samedi" });
    expect(screen.queryByTestId("lecteurs")).toBeNull();
  });
});
