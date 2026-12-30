import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Conversation, ConversationFile, TableOfContents } from "../../api/messaging";

// Les derniers gestes v1 d'un message direct : archiver pour tout le monde,
// l'image de couverture d'un groupe, « Voir tous les fichiers ».

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};
const JULIE = { id: 2, name: "Julie Exemple" };
const MARC = { id: 3, name: "Marc Exemple" };
const COVER = "/rails/active_storage/representations/x/couverture.png";

const tableOfContents = (cover: string | null): TableOfContents => ({
  hub: { id: 1, name: "Semisto Wallonie" },
  non_lus: [],
  favoris: [],
  qg: null,
  sections: [],
  directs: [
    { lieu: "direct", id: 9, nom: "Julie Exemple", groupe: false, participants: [JULIE], couverture: null, non_lus: 0, sourdine: false },
    { lieu: "direct", id: 10, nom: "Équipe verger", groupe: true, participants: [JULIE, MARC], couverture: cover, non_lus: 0, sourdine: false },
  ],
  aucun_canal: false,
  aucun_direct: false,
  gardes_a_traiter: 0,
  fils_non_lus: null,
});

const header = (cover: string | null): Conversation => ({
  lieu: "direct", id: 10, nom: "Équipe verger", projet: null, archive: false, lecture_seule: false, sourdine: false,
  groupe: true, nom_du_groupe: "Équipe verger", participants: [JULIE, MARC], couverture: cover,
});

const file = (id: number, name: string, extra: Partial<ConversationFile> = {}): ConversationFile => ({
  id, nom: name, type: "application/pdf", taille: 2048, genre: "pdf", url: `/f/${id}?disposition=inline`, telechargement: `/f/${id}?disposition=attachment`,
  created_at: "2026-12-01T10:00:00Z", message_id: 50 + id, fil_racine_id: null, dans_le_flux: true, auteur: JULIE, ...extra,
});

class FalseXHR {
  static all: FalseXHR[] = [];
  upload = { onprogress: null as null | ((e: unknown) => void) };
  onload: (() => void) | null = null;
  onerror: (() => void) | null = null;
  onabort: (() => void) | null = null;
  status = 0;
  url = "";
  open(_m: string, url: string) {
    this.url = url;
  }
  setRequestHeader() {}
  send() {
    FalseXHR.all.push(this);
    this.status = 204;
    queueMicrotask(() => this.onload?.());
  }
  abort() {}
}

type Call = { url: string; method: string; body: Record<string, unknown> | undefined };

function stub({ fichiers: files = [] as ConversationFile[], couverture: cover = null as string | null, refusImage: imageRefusal = false } = {}) {
  const calls: Call[] = [];
  const state = { couverture: cover };
  vi.stubGlobal("XMLHttpRequest", FalseXHR);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      calls.push({ url, method, body });
      const ok = (body: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(body), { status }));
      if (url.endsWith("/me")) return ok(ME);
      if (url.endsWith("/my/messaging")) return ok({ messagerie: tableOfContents(state.couverture) });
      if (url.endsWith("/read") || url.endsWith("/presence") || url.endsWith("/mentionables")) return ok({ en_ligne: [], mentionnables: [] });
      if (url.endsWith("/direct_uploads")) return ok({ signed_id: "signe-1", upload_url: "https://stockage.exemple.org/put", headers: {} }, 201);
      if (url.endsWith("/pings/10/cover") && method === "PATCH") {
        if (imageRefusal) return ok({ error: { code: "not_an_image" } }, 422);
        state.couverture = COVER;
        return ok({ ping: { cover: true } });
      }
      if (url.endsWith("/pings/10/cover") && method === "DELETE") {
        state.couverture = null;
        return ok({ ping: { cover: false } });
      }
      if (url.endsWith("/archive")) return ok({ ping: { archived: true } });
      if (url.includes("/pings/10/threads/40")) {
        const root = { id: 40, corps: "Racine", corps_html: "<p>Racine</p>", corps_edition: null, auteur: JULIE, mien: false, created_at: "2026-12-01T09:00:00Z", reponses: 1, fil_de: null, fil_racine_id: null, derniers_repondants: [], derniere_reponse_at: null, garde_id: null, fichiers: [], note_vocale: null, boosts: [], reponse_a: null, editable: false, destroyable: false, apercus: [], apercu_masquable: false };
        return ok({ conversation: header(state.couverture), racine: root, reponses: [], suivi: true, concerne: true });
      }
      if (url.endsWith("/pings/10/files")) return ok({ conversation: header(state.couverture), fichiers: files });
      if (url.includes("/my/messaging/pings/10")) return ok({ conversation: header(state.couverture), messages: [], plus_anciens: false, frontiere_id: null });
      return ok({ conversation: { ...header(null), id: 9, nom: "Julie Exemple", groupe: false, participants: [JULIE] }, messages: [], plus_anciens: false, frontiere_id: null });
    }),
  );
  return calls;
}

function renderPage(entry: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const menu = async () => {
  fireEvent.click(await screen.findByRole("button", { name: "Options de la conversation" }));
  return screen.getByRole("menu", { name: "Options de la conversation" });
};

describe("Messagerie : archiver, couverture, fichiers d'un message direct", () => {
  beforeEach(() => {
    window.localStorage.clear();
    FalseXHR.all = [];
  });
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it("archiver : la confirmation de la v1, puis la conversation quitte l'écran et la Messagerie l'annonce", async () => {
    const calls = stub();
    const confirm = vi.spyOn(window, "confirm").mockReturnValueOnce(false).mockReturnValueOnce(true);
    const router = renderPage("/messaging/direct/10");
    await screen.findByRole("heading", { level: 2, name: /Équipe verger/ });

    fireEvent.click(within(await menu()).getByRole("menuitem", { name: "Archiver" }));
    expect(confirm).toHaveBeenCalledWith("Archiver cette conversation ? Elle sera retirée pour tout le monde et c'est irréversible.");
    expect(calls.some((a) => a.url.endsWith("/archive"))).toBe(false);

    fireEvent.click(within(await menu()).getByRole("menuitem", { name: "Archiver" }));
    await waitFor(() => expect(calls.find((a) => a.url.endsWith("/api/v1/pings/10/archive"))?.method).toBe("POST"));
    await waitFor(() => expect(router.state.location.pathname).toBe("/messaging"));
    expect(await screen.findByText("Conversation archivée.")).toBeInTheDocument();
  });

  it("l'image de couverture : choisir l'applique aussitôt (envoi direct), puis l'en-tête et la colonne la montrent", async () => {
    const calls = stub();
    renderPage("/messaging/direct/10");
    await screen.findByRole("heading", { level: 2, name: /Équipe verger/ });
    fireEvent.click(within(await menu()).getByRole("menuitem", { name: "Image de couverture" }));
    const dialog = screen.getByRole("dialog", { name: "Image de couverture" });
    expect(within(dialog).getByText("Ce groupe n'a pas encore d'image.")).toBeInTheDocument();
    expect(within(dialog).queryByRole("button", { name: "Retirer la couverture" })).toBeNull();

    const field = within(dialog).getByLabelText("Choisir une image");
    fireEvent.change(field, { target: { files: [new File(["png"], "verger.png", { type: "image/png" })] } });
    await waitFor(() => expect(calls.find((a) => a.url.endsWith("/api/v1/pings/10/cover"))).toMatchObject({ method: "PATCH", body: { cover: "signe-1" } }));
    expect(calls.find((a) => a.url.endsWith("/direct_uploads"))?.body).toMatchObject({ filename: "verger.png", content_type: "image/png" });
    expect(FalseXHR.all).toHaveLength(1);
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
    expect(await screen.findByText("Image de couverture posée.")).toBeInTheDocument();
    await waitFor(() => expect(document.querySelector(`header img[src="${COVER}"]`)).not.toBeNull());
    const nav = screen.getByRole("navigation", { name: "Conversations" });
    await waitFor(() => expect(within(nav).getByRole("link", { name: /Équipe verger/ }).querySelector("img")).toHaveAttribute("src", COVER));
  });

  it("l'image de couverture : un fichier qui n'est pas une image est refusé sans rien envoyer ; le refus du serveur se dit", async () => {
    const calls = stub({ refusImage: true });
    renderPage("/messaging/direct/10");
    await screen.findByRole("heading", { level: 2, name: /Équipe verger/ });
    fireEvent.click(within(await menu()).getByRole("menuitem", { name: "Image de couverture" }));
    const dialog = screen.getByRole("dialog", { name: "Image de couverture" });
    const field = within(dialog).getByLabelText("Choisir une image");
    fireEvent.change(field, { target: { files: [new File(["%PDF"], "plan.pdf", { type: "application/pdf" })] } });
    expect(within(dialog).getByRole("alert")).toHaveTextContent("Choisis une image JPEG, PNG, GIF ou WebP.");
    expect(calls.some((a) => a.url.endsWith("/direct_uploads"))).toBe(false);

    fireEvent.change(field, { target: { files: [new File(["png"], "verger.png", { type: "image/png" })] } });
    await waitFor(() => expect(within(dialog).getByRole("alert")).toHaveTextContent("Choisis une image JPEG, PNG, GIF ou WebP."));
    await waitFor(() => expect(calls.some((a) => a.url.endsWith("/pings/10/cover"))).toBe(true));
    expect(screen.getByRole("dialog", { name: "Image de couverture" })).toBeInTheDocument();
  });

  it("retirer la couverture : après la confirmation de la v1", async () => {
    const calls = stub({ couverture: COVER });
    const confirm = vi.spyOn(window, "confirm").mockReturnValue(true);
    renderPage("/messaging/direct/10");
    await screen.findByRole("heading", { level: 2, name: /Équipe verger/ });
    fireEvent.click(within(await menu()).getByRole("menuitem", { name: "Image de couverture" }));
    const dialog = screen.getByRole("dialog", { name: "Image de couverture" });
    expect(within(dialog).getByRole("img", { name: "Image de couverture actuelle" })).toHaveAttribute("src", COVER);
    expect(within(dialog).getByLabelText("Choisir une autre image")).toBeInTheDocument();
    fireEvent.click(within(dialog).getByRole("button", { name: "Retirer la couverture" }));
    expect(confirm).toHaveBeenCalledWith("Retirer l'image de couverture de cette conversation ?");
    await waitFor(() => expect(calls.find((a) => a.url.endsWith("/api/v1/pings/10/cover"))?.method).toBe("DELETE"));
    expect(await screen.findByText("Image de couverture retirée.")).toBeInTheDocument();
  });

  it("une conversation à deux n'offre pas d'image de couverture", async () => {
    stub();
    renderPage("/messaging/direct/9");
    await screen.findByRole("heading", { level: 2, name: /Julie Exemple/ });
    expect(within(await menu()).queryByRole("menuitem", { name: "Image de couverture" })).toBeNull();
  });

  it("voir tous les fichiers : le plus récent d'abord, à télécharger, et « Voir le message » mène au message ou à son fil", async () => {
    stub({
      fichiers: [
        file(2, "photo.jpg", { genre: "image", type: "image/jpeg", auteur: MARC, fil_racine_id: 40, dans_le_flux: false }),
        file(1, "plan.pdf"),
      ],
    });
    const router = renderPage("/messaging/direct/10");
    await screen.findByRole("heading", { level: 2, name: /Équipe verger/ });
    fireEvent.click(within(await menu()).getByRole("menuitem", { name: "Voir tous les fichiers" }));
    const dialog = screen.getByRole("dialog", { name: "Fichiers de la conversation" });
    expect(await within(dialog).findByText("2 fichiers, le plus récent d'abord.")).toBeInTheDocument();
    const links = within(dialog).getAllByRole("link");
    expect(links.map((l) => l.textContent)).toEqual(["photo.jpg, télécharger", "plan.pdf, télécharger"]);
    expect(links[1]).toHaveAttribute("href", "/f/1?disposition=attachment");
    expect(within(dialog).getByText(/Marc Exemple · .* · 2 Ko/)).toBeInTheDocument();

    fireEvent.click(within(dialog).getByRole("button", { name: "Voir le message de photo.jpg" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/messaging/direct/10/thread/40"));
    expect(router.state.location.search).toBe("?message=52");
    expect(screen.queryByRole("dialog")).toBeNull();

    await router.navigate("/messaging/direct/10");
    fireEvent.click(within(await menu()).getByRole("menuitem", { name: "Voir tous les fichiers" }));
    fireEvent.click(await within(screen.getByRole("dialog")).findByRole("button", { name: "Voir le message de plan.pdf" }));
    await waitFor(() => expect(router.state.location.search).toBe("?message=51"));
    expect(router.state.location.pathname).toBe("/messaging/direct/10");
  });

  it("voir tous les fichiers : aucun fichier", async () => {
    stub();
    renderPage("/messaging/direct/10");
    await screen.findByRole("heading", { level: 2, name: /Équipe verger/ });
    fireEvent.click(within(await menu()).getByRole("menuitem", { name: "Voir tous les fichiers" }));
    expect(await within(screen.getByRole("dialog")).findByText("Aucun fichier posté ici.")).toBeInTheDocument();
  });

  it("plus de lien vers l'ancienne version", async () => {
    stub();
    renderPage("/messaging/direct/10");
    await screen.findByRole("heading", { level: 2, name: /Équipe verger/ });
    expect(screen.queryByRole("link", { name: /ancienne version/i })).toBeNull();
  });
});
