import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Conversation, FichierDeConversation, Sommaire } from "../../api/messagerie";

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
const COUV = "/rails/active_storage/representations/x/couverture.png";

const sommaire = (couverture: string | null): Sommaire => ({
  hub: { id: 1, name: "Semisto Wallonie" },
  non_lus: [],
  favoris: [],
  qg: null,
  sections: [],
  directs: [
    { lieu: "direct", id: 9, nom: "Julie Exemple", groupe: false, participants: [JULIE], couverture: null, non_lus: 0, sourdine: false },
    { lieu: "direct", id: 10, nom: "Équipe verger", groupe: true, participants: [JULIE, MARC], couverture, non_lus: 0, sourdine: false },
  ],
  aucun_canal: false,
  aucun_direct: false,
  gardes_a_traiter: 0,
  fils_non_lus: null,
});

const entete = (couverture: string | null): Conversation => ({
  lieu: "direct", id: 10, nom: "Équipe verger", projet: null, archive: false, lecture_seule: false, sourdine: false,
  groupe: true, nom_du_groupe: "Équipe verger", participants: [JULIE, MARC], couverture,
});

const fichier = (id: number, nom: string, extra: Partial<FichierDeConversation> = {}): FichierDeConversation => ({
  id, nom, type: "application/pdf", taille: 2048, genre: "pdf", url: `/f/${id}?disposition=inline`, telechargement: `/f/${id}?disposition=attachment`,
  created_at: "2026-12-01T10:00:00Z", message_id: 50 + id, fil_racine_id: null, dans_le_flux: true, auteur: JULIE, ...extra,
});

class FauxXHR {
  static tous: FauxXHR[] = [];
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
    FauxXHR.tous.push(this);
    this.status = 204;
    queueMicrotask(() => this.onload?.());
  }
  abort() {}
}

type Appel = { url: string; method: string; body: Record<string, unknown> | undefined };

function stub({ fichiers = [] as FichierDeConversation[], couverture = null as string | null, refusImage = false } = {}) {
  const appels: Appel[] = [];
  const etat = { couverture };
  vi.stubGlobal("XMLHttpRequest", FauxXHR);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      appels.push({ url, method, body });
      const ok = (corps: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status }));
      if (url.endsWith("/me")) return ok(ME);
      if (url.endsWith("/my/messaging")) return ok({ messagerie: sommaire(etat.couverture) });
      if (url.endsWith("/read") || url.endsWith("/presence") || url.endsWith("/mentionables")) return ok({ en_ligne: [], mentionnables: [] });
      if (url.endsWith("/direct_uploads")) return ok({ signed_id: "signe-1", upload_url: "https://stockage.exemple.org/put", headers: {} }, 201);
      if (url.endsWith("/pings/10/cover") && method === "PATCH") {
        if (refusImage) return ok({ error: { code: "not_an_image" } }, 422);
        etat.couverture = COUV;
        return ok({ ping: { cover: true } });
      }
      if (url.endsWith("/pings/10/cover") && method === "DELETE") {
        etat.couverture = null;
        return ok({ ping: { cover: false } });
      }
      if (url.endsWith("/archive")) return ok({ ping: { archived: true } });
      if (url.includes("/pings/10/threads/40")) {
        const racine = { id: 40, corps: "Racine", corps_html: "<p>Racine</p>", corps_edition: null, auteur: JULIE, mien: false, created_at: "2026-12-01T09:00:00Z", reponses: 1, fil_de: null, fil_racine_id: null, derniers_repondants: [], derniere_reponse_at: null, garde_id: null, fichiers: [], note_vocale: null, boosts: [], reponse_a: null, editable: false, destroyable: false, apercus: [], apercu_masquable: false };
        return ok({ conversation: entete(etat.couverture), racine, reponses: [], suivi: true, concerne: true });
      }
      if (url.endsWith("/pings/10/files")) return ok({ conversation: entete(etat.couverture), fichiers });
      if (url.includes("/my/messaging/pings/10")) return ok({ conversation: entete(etat.couverture), messages: [], plus_anciens: false, frontiere_id: null });
      return ok({ conversation: { ...entete(null), id: 9, nom: "Julie Exemple", groupe: false, participants: [JULIE] }, messages: [], plus_anciens: false, frontiere_id: null });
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

const menu = async () => {
  fireEvent.click(await screen.findByRole("button", { name: "Options de la conversation" }));
  return screen.getByRole("menu", { name: "Options de la conversation" });
};

describe("Messagerie : archiver, couverture, fichiers d'un message direct", () => {
  beforeEach(() => {
    window.localStorage.clear();
    FauxXHR.tous = [];
  });
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it("archiver : la confirmation de la v1, puis la conversation quitte l'écran et la Messagerie l'annonce", async () => {
    const appels = stub();
    const confirmer = vi.spyOn(window, "confirm").mockReturnValueOnce(false).mockReturnValueOnce(true);
    const router = renderPage("/messagerie/direct/10");
    await screen.findByRole("heading", { level: 2, name: /Équipe verger/ });

    fireEvent.click(within(await menu()).getByRole("menuitem", { name: "Archiver" }));
    expect(confirmer).toHaveBeenCalledWith("Archiver cette conversation ? Elle sera retirée pour tout le monde et c'est irréversible.");
    expect(appels.some((a) => a.url.endsWith("/archive"))).toBe(false);

    fireEvent.click(within(await menu()).getByRole("menuitem", { name: "Archiver" }));
    await waitFor(() => expect(appels.find((a) => a.url.endsWith("/api/v1/pings/10/archive"))?.method).toBe("POST"));
    await waitFor(() => expect(router.state.location.pathname).toBe("/messagerie"));
    expect(await screen.findByText("Conversation archivée.")).toBeInTheDocument();
  });

  it("l'image de couverture : choisir l'applique aussitôt (envoi direct), puis l'en-tête et la colonne la montrent", async () => {
    const appels = stub();
    renderPage("/messagerie/direct/10");
    await screen.findByRole("heading", { level: 2, name: /Équipe verger/ });
    fireEvent.click(within(await menu()).getByRole("menuitem", { name: "Image de couverture" }));
    const dialogue = screen.getByRole("dialog", { name: "Image de couverture" });
    expect(within(dialogue).getByText("Ce groupe n'a pas encore d'image.")).toBeInTheDocument();
    expect(within(dialogue).queryByRole("button", { name: "Retirer la couverture" })).toBeNull();

    const champ = within(dialogue).getByLabelText("Choisir une image");
    fireEvent.change(champ, { target: { files: [new File(["png"], "verger.png", { type: "image/png" })] } });
    await waitFor(() => expect(appels.find((a) => a.url.endsWith("/api/v1/pings/10/cover"))).toMatchObject({ method: "PATCH", body: { cover: "signe-1" } }));
    expect(appels.find((a) => a.url.endsWith("/direct_uploads"))?.body).toMatchObject({ filename: "verger.png", content_type: "image/png" });
    expect(FauxXHR.tous).toHaveLength(1);
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
    expect(await screen.findByText("Image de couverture posée.")).toBeInTheDocument();
    await waitFor(() => expect(document.querySelector(`header img[src="${COUV}"]`)).not.toBeNull());
    const nav = screen.getByRole("navigation", { name: "Conversations" });
    await waitFor(() => expect(within(nav).getByRole("link", { name: /Équipe verger/ }).querySelector("img")).toHaveAttribute("src", COUV));
  });

  it("l'image de couverture : un fichier qui n'est pas une image est refusé sans rien envoyer ; le refus du serveur se dit", async () => {
    const appels = stub({ refusImage: true });
    renderPage("/messagerie/direct/10");
    await screen.findByRole("heading", { level: 2, name: /Équipe verger/ });
    fireEvent.click(within(await menu()).getByRole("menuitem", { name: "Image de couverture" }));
    const dialogue = screen.getByRole("dialog", { name: "Image de couverture" });
    const champ = within(dialogue).getByLabelText("Choisir une image");
    fireEvent.change(champ, { target: { files: [new File(["%PDF"], "plan.pdf", { type: "application/pdf" })] } });
    expect(within(dialogue).getByRole("alert")).toHaveTextContent("Choisis une image JPEG, PNG, GIF ou WebP.");
    expect(appels.some((a) => a.url.endsWith("/direct_uploads"))).toBe(false);

    fireEvent.change(champ, { target: { files: [new File(["png"], "verger.png", { type: "image/png" })] } });
    await waitFor(() => expect(within(dialogue).getByRole("alert")).toHaveTextContent("Choisis une image JPEG, PNG, GIF ou WebP."));
    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/pings/10/cover"))).toBe(true));
    expect(screen.getByRole("dialog", { name: "Image de couverture" })).toBeInTheDocument();
  });

  it("retirer la couverture : après la confirmation de la v1", async () => {
    const appels = stub({ couverture: COUV });
    const confirmer = vi.spyOn(window, "confirm").mockReturnValue(true);
    renderPage("/messagerie/direct/10");
    await screen.findByRole("heading", { level: 2, name: /Équipe verger/ });
    fireEvent.click(within(await menu()).getByRole("menuitem", { name: "Image de couverture" }));
    const dialogue = screen.getByRole("dialog", { name: "Image de couverture" });
    expect(within(dialogue).getByRole("img", { name: "Image de couverture actuelle" })).toHaveAttribute("src", COUV);
    expect(within(dialogue).getByLabelText("Choisir une autre image")).toBeInTheDocument();
    fireEvent.click(within(dialogue).getByRole("button", { name: "Retirer la couverture" }));
    expect(confirmer).toHaveBeenCalledWith("Retirer l'image de couverture de cette conversation ?");
    await waitFor(() => expect(appels.find((a) => a.url.endsWith("/api/v1/pings/10/cover"))?.method).toBe("DELETE"));
    expect(await screen.findByText("Image de couverture retirée.")).toBeInTheDocument();
  });

  it("une conversation à deux n'offre pas d'image de couverture", async () => {
    stub();
    renderPage("/messagerie/direct/9");
    await screen.findByRole("heading", { level: 2, name: /Julie Exemple/ });
    expect(within(await menu()).queryByRole("menuitem", { name: "Image de couverture" })).toBeNull();
  });

  it("voir tous les fichiers : le plus récent d'abord, à télécharger, et « Voir le message » mène au message ou à son fil", async () => {
    stub({
      fichiers: [
        fichier(2, "photo.jpg", { genre: "image", type: "image/jpeg", auteur: MARC, fil_racine_id: 40, dans_le_flux: false }),
        fichier(1, "plan.pdf"),
      ],
    });
    const router = renderPage("/messagerie/direct/10");
    await screen.findByRole("heading", { level: 2, name: /Équipe verger/ });
    fireEvent.click(within(await menu()).getByRole("menuitem", { name: "Voir tous les fichiers" }));
    const dialogue = screen.getByRole("dialog", { name: "Fichiers de la conversation" });
    expect(await within(dialogue).findByText("2 fichiers, le plus récent d'abord.")).toBeInTheDocument();
    const liens = within(dialogue).getAllByRole("link");
    expect(liens.map((l) => l.textContent)).toEqual(["photo.jpg, télécharger", "plan.pdf, télécharger"]);
    expect(liens[1]).toHaveAttribute("href", "/f/1?disposition=attachment");
    expect(within(dialogue).getByText(/Marc Exemple · .* · 2 Ko/)).toBeInTheDocument();

    fireEvent.click(within(dialogue).getByRole("button", { name: "Voir le message de photo.jpg" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/messagerie/direct/10/fil/40"));
    expect(router.state.location.search).toBe("?message=52");
    expect(screen.queryByRole("dialog")).toBeNull();

    await router.navigate("/messagerie/direct/10");
    fireEvent.click(within(await menu()).getByRole("menuitem", { name: "Voir tous les fichiers" }));
    fireEvent.click(await within(screen.getByRole("dialog")).findByRole("button", { name: "Voir le message de plan.pdf" }));
    await waitFor(() => expect(router.state.location.search).toBe("?message=51"));
    expect(router.state.location.pathname).toBe("/messagerie/direct/10");
  });

  it("voir tous les fichiers : aucun fichier", async () => {
    stub();
    renderPage("/messagerie/direct/10");
    await screen.findByRole("heading", { level: 2, name: /Équipe verger/ });
    fireEvent.click(within(await menu()).getByRole("menuitem", { name: "Voir tous les fichiers" }));
    expect(await within(screen.getByRole("dialog")).findByText("Aucun fichier posté ici.")).toBeInTheDocument();
  });

  it("plus de lien vers l'ancienne version", async () => {
    stub();
    renderPage("/messagerie/direct/10");
    await screen.findByRole("heading", { level: 2, name: /Équipe verger/ });
    expect(screen.queryByRole("link", { name: /ancienne version/i })).toBeNull();
  });
});
