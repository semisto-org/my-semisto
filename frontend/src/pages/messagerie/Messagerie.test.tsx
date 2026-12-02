import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Fenetre, Message, Sommaire } from "../../api/messagerie";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const SOMMAIRE: Sommaire = {
  hub: { id: 1, name: "Semisto Wallonie" },
  non_lus: [{ lieu: "canal", id: 40, nom: "Verger d'Erpent", projet_id: 4, non_lus: 3, sourdine: false }],
  favoris: [{ lieu: "canal", id: 41, nom: "Forêt comestible de Namur", projet_id: 5, non_lus: 0, sourdine: false }],
  qg: { titre: "Semisto HQ", canaux: [{ lieu: "canal", id: 42, nom: "général", projet_id: 6, non_lus: 0, sourdine: false }] },
  sections: [{ cle: "sans_dossier", titre: null, couleur: null, canaux: [{ lieu: "canal", id: 43, nom: "Compta", projet_id: 7, non_lus: 0, sourdine: true }] }],
  directs: [{ lieu: "direct", id: 9, nom: "Julie", groupe: false, participants: [{ id: 2, name: "Julie Exemple" }], non_lus: 0, sourdine: false }],
  aucun_canal: false,
  aucun_direct: false,
  gardes_a_traiter: 2,
  fils_non_lus: null,
};

const msg = (id: number, corps: string, extra: Partial<Message> = {}): Message => ({
  id, corps, auteur: { id: 2, name: "Julie Exemple" }, mien: false, created_at: `2026-12-01T10:${String(id % 60).padStart(2, "0")}:00Z`,
  reponses: 0, fil_de: null, pieces: false, ...extra,
});

const FIL: Fenetre = {
  conversation: { lieu: "canal", id: 40, nom: "Verger d'Erpent", projet: { id: 4, name: "Verger d'Erpent" }, archive: false, lecture_seule: false, v1: "/messaging/channels/40" },
  messages: [msg(11, "On plante samedi ?"), msg(12, "Oui, à 9 h.", { reponses: 2 }), msg(13, "J'apporte les tuteurs.", { pieces: true })],
  plus_anciens: true,
  frontiere_id: 12,
};

const ANCIENS: Fenetre = { ...FIL, messages: [msg(5, "Premier message")], plus_anciens: false, frontiere_id: null };

type Appel = { url: string; method: string; body: unknown };

function stub({ fil = FIL, filStatus = 200 }: { fil?: Fenetre; filStatus?: number } = {}) {
  const appels: Appel[] = [];
  const donnees = structuredClone(fil);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      appels.push({ url, method, body: init.body ? JSON.parse(String(init.body)) : undefined });
      const ok = (corps: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status }));
      if (url.endsWith("/me")) return ok(ME);
      if (url.endsWith("/my/messaging")) return ok({ messagerie: structuredClone(SOMMAIRE) });
      if (url.endsWith("/read")) return Promise.resolve(new Response(null, { status: 204 }));
      if (url.endsWith("/messages") && method === "POST") {
        const corps = (JSON.parse(String(init.body)) as { body: string }).body;
        const nouveau = msg(14, corps, { mien: true, auteur: { id: 1, name: "Léa Martin" } });
        donnees.messages.push(nouveau);
        return ok({ message: nouveau }, 201);
      }
      if (url.includes("before=")) return ok(structuredClone(ANCIENS));
      if (filStatus !== 200) return ok({ error: { code: filStatus === 404 ? "not_found" : "x" } }, filStatus);
      return ok(structuredClone(donnees));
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

describe("Messagerie", () => {
  beforeEach(() => window.localStorage.clear());
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la colonne : non lus en gras avec leur nombre, favoris, QG, autres canaux, messages directs, entrées v1", async () => {
    stub();
    renderPage("/messagerie");
    const nav = await screen.findByRole("navigation", { name: "Conversations" });
    const nonLus = within(nav).getByRole("region", { name: "Non lus" });
    const lien = within(nonLus).getByRole("link", { name: /Verger d'Erpent/ });
    expect(lien).toHaveAttribute("href", "/messagerie/canal/40");
    expect(lien).toHaveTextContent("3 messages non lus");
    expect(lien.className).toContain("font-bold");
    expect(within(nav).getByRole("region", { name: "Favoris" })).toHaveTextContent("Forêt comestible de Namur");
    expect(within(nav).getByRole("region", { name: "Semisto HQ" })).toHaveTextContent("général");
    expect(within(nav).getByRole("region", { name: "Autres canaux" })).toHaveTextContent("Compta (en sourdine)");
    expect(within(within(nav).getByRole("region", { name: "Messages directs" })).getByRole("link", { name: /Julie/ })).toHaveAttribute("href", "/messagerie/direct/9");
    expect(within(nav).getByRole("link", { name: /Gardés de côté/ })).toHaveAttribute("href", "/messaging/saved");
    expect(screen.getByRole("heading", { level: 2, name: "Choisis un canal ou une conversation" })).toBeInTheDocument();
  });

  it("« Aller à » filtre la colonne, accents ignorés", async () => {
    stub();
    renderPage("/messagerie");
    const nav = await screen.findByRole("navigation", { name: "Conversations" });
    fireEvent.change(within(nav).getByRole("searchbox", { name: "Rechercher un canal ou une personne" }), { target: { value: "foret" } });
    expect(within(nav).getByRole("link", { name: /Forêt comestible de Namur/ })).toBeInTheDocument();
    expect(within(nav).queryByRole("link", { name: /Compta/ })).toBeNull();
    fireEvent.change(within(nav).getByRole("searchbox"), { target: { value: "zzz" } });
    expect(await screen.findAllByText("Aucune conversation ne correspond à « zzz ».")).not.toHaveLength(0);
  });

  it("ouvrir un canal : les messages, le trait « Nouveaux messages », le fil et la pièce vers la v1, et le canal marqué lu", async () => {
    const appels = stub();
    renderPage("/messagerie/canal/40");
    const region = await screen.findByRole("region", { name: "Messages de Verger d'Erpent" });
    expect(within(region).getByText("On plante samedi ?")).toBeInTheDocument();
    const items = within(region).getAllByRole("listitem");
    expect(items[1]).toHaveTextContent("Nouveaux messages");
    expect(within(region).getByRole("link", { name: "2 réponses dans le fil" })).toHaveAttribute("href", "/messaging/channels/40/threads/12");
    expect(within(region).getByRole("link", { name: "à voir dans l'ancienne version" })).toHaveAttribute("href", "/messaging/channels/40");
    expect(screen.getByRole("link", { name: "Ouvrir dans l'ancienne version" })).toHaveAttribute("href", "/messaging/channels/40");
    expect(screen.getByRole("link", { name: /Verger d'Erpent/, current: "page" })).toBeInTheDocument();
    await waitFor(() => expect(appels.some((a) => a.method === "POST" && a.url.endsWith("/api/v1/my/messaging/channels/40/read"))).toBe(true));
  });

  it("remonter dans l'historique charge les messages plus anciens", async () => {
    const appels = stub();
    renderPage("/messagerie/canal/40");
    fireEvent.click(await screen.findByRole("button", { name: "Afficher les messages plus anciens" }));
    expect(await screen.findByText("Premier message")).toBeInTheDocument();
    expect(appels.some((a) => a.url.endsWith("/api/v1/my/messaging/channels/40?before=11"))).toBe(true);
    expect(screen.getByText("Début de la conversation.")).toBeInTheDocument();
  });

  it("envoyer : Entrée poste le texte, le champ se vide, le brouillon s'efface", async () => {
    const appels = stub();
    renderPage("/messagerie/canal/40");
    const champ = await screen.findByRole("textbox", { name: "Message à Verger d'Erpent" });
    fireEvent.change(champ, { target: { value: "Je viens aussi." } });
    expect(window.localStorage.getItem("messagerie:brouillon:session:canal:40")).toBe("Je viens aussi.");
    fireEvent.keyDown(champ, { key: "Enter" });
    await waitFor(() => expect(appels.some((a) => a.method === "POST" && a.url.endsWith("/channels/40/messages"))).toBe(true));
    expect(appels.find((a) => a.url.endsWith("/channels/40/messages"))?.body).toEqual({ body: "Je viens aussi." });
    expect(await screen.findByText("Message envoyé.")).toBeInTheDocument();
    expect(champ).toHaveValue("");
    expect(window.localStorage.getItem("messagerie:brouillon:session:canal:40")).toBeNull();
    expect(await screen.findByText("Je viens aussi.")).toBeInTheDocument();
  });

  it("le brouillon revient à la réouverture ; Maj + Entrée n'envoie pas", async () => {
    window.localStorage.setItem("messagerie:brouillon:session:direct:9", "À demain");
    const appels = stub({ fil: { ...FIL, conversation: { ...FIL.conversation, lieu: "direct", id: 9, nom: "Julie", projet: null, v1: "/messaging/pings/9" } } });
    renderPage("/messagerie/direct/9");
    const champ = await screen.findByRole("textbox", { name: "Message à Julie" });
    expect(champ).toHaveValue("À demain");
    fireEvent.keyDown(champ, { key: "Enter", shiftKey: true });
    expect(appels.some((a) => a.url.endsWith("/messages"))).toBe(false);
  });

  it("un canal en lecture seule n'offre pas d'écrire", async () => {
    stub({ fil: { ...FIL, conversation: { ...FIL.conversation, archive: true, lecture_seule: true } } });
    renderPage("/messagerie/canal/40");
    expect(await screen.findByText(/Ce projet est archivé, son canal est en lecture seule/)).toBeInTheDocument();
    expect(screen.queryByRole("textbox")).toBeNull();
    expect(screen.queryByRole("button", { name: "Envoyer" })).toBeNull();
  });

  it("une conversation inaccessible dit introuvable, sans marquer quoi que ce soit", async () => {
    const appels = stub({ filStatus: 404 });
    renderPage("/messagerie/canal/40");
    expect(await screen.findByRole("heading", { level: 2, name: "Conversation introuvable" })).toBeInTheDocument();
    expect(appels.some((a) => a.url.endsWith("/read"))).toBe(false);
  });
});
