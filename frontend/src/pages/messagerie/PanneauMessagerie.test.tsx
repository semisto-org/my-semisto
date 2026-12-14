import { QueryClientProvider } from "@tanstack/react-query";
import { act, cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Fenetre, Message, Sommaire } from "../../api/messagerie";
import { remplacerConsommateur, type Rappels } from "../../lib/cable";
import { compterNonLus, etiquetteEntree } from "./PanneauMessagerie";
import { oublierEcritures } from "./TempsReel";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const VERGER = { lieu: "canal" as const, id: 40, nom: "Verger d'Erpent", projet_id: 4, non_lus: 3, sourdine: false };
const JULIE = { lieu: "direct" as const, id: 9, nom: "Julie", groupe: false, participants: [{ id: 2, name: "Julie Exemple" }], non_lus: 2, sourdine: false };

const SOMMAIRE: Sommaire = {
  hub: { id: 1, name: "Semisto Wallonie" },
  non_lus: [VERGER, JULIE],
  favoris: [{ ...VERGER }],
  qg: { titre: "Semisto HQ", canaux: [{ lieu: "canal", id: 42, nom: "général", projet_id: 6, non_lus: 0, sourdine: false }] },
  sections: [{ cle: "sans_dossier", titre: null, couleur: null, canaux: [{ lieu: "canal", id: 43, nom: "Compta", projet_id: 7, non_lus: 5, sourdine: true }] }],
  directs: [{ ...JULIE }],
  aucun_canal: false,
  aucun_direct: false,
  gardes_a_traiter: 0,
  fils_non_lus: null,
};

const msg = (id: number, corps: string): Message => ({
  id, corps, corps_html: `<p>${corps}</p>`, corps_edition: null, auteur: { id: 2, name: "Julie Exemple" }, mien: false, created_at: `2026-12-01T10:${String(id).padStart(2, "0")}:00Z`,
  reponses: 0, fil_de: null, fil_racine_id: null, derniers_repondants: [], derniere_reponse_at: null, garde_id: null, fichiers: [], note_vocale: null,
  boosts: [], reponse_a: null, editable: false, destroyable: false, apercus: [], apercu_masquable: false,
});

const FIL: Fenetre = {
  conversation: { lieu: "canal", id: 40, nom: "Verger d'Erpent", projet: { id: 4, name: "Verger d'Erpent" }, archive: false, lecture_seule: false, sourdine: false },
  messages: [msg(11, "On plante samedi ?")],
  plus_anciens: false,
  frontiere_id: null,
};

function stub(sommaire: Sommaire = SOMMAIRE) {
  const appels: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      appels.push(url);
      const ok = (corps: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status }));
      if (url.endsWith("/me")) return ok(ME);
      if (url.endsWith("/my/messaging")) return ok({ messagerie: structuredClone(sommaire) });
      if (url.endsWith("/read")) return Promise.resolve(new Response(null, { status: 204 }));
      if (url.includes("/my/messaging/channels/40")) return ok(structuredClone(FIL));
      return ok({});
    }),
  );
  return appels;
}

// Le téléphone : `(min-width: 1024px)` faux. Le bureau : jsdom n'a pas de matchMedia.
function auTelephone() {
  vi.stubGlobal("matchMedia", (q: string) => ({ matches: q.includes("max-width") || q.includes("coarse"), media: q, addEventListener: () => {}, removeEventListener: () => {} }));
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

// La première entrée : celle de la barre mobile du bas (jsdom ignore `md:hidden`) ; la seconde est le bouton rond flottant.
const entree = async (nom: string | RegExp = /^Messagerie/) => (await screen.findAllByRole("link", { name: nom }))[0]!;
import { trouverDialogue } from "../../test/attentes";

describe("Panneau Messagerie de la barre de navigation", () => {
  beforeEach(() => window.localStorage.clear());
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    oublierEcritures();
    remplacerConsommateur({ abonner: () => ({ fermer: () => {} }) });
  });

  it("le compte : chaque conversation une fois, sans celles en sourdine", () => {
    expect(compterNonLus(SOMMAIRE).total).toBe(5);
    expect(compterNonLus(undefined).total).toBe(0);
    expect(etiquetteEntree(0)).toBe("Messagerie");
    expect(etiquetteEntree(1)).toBe("Messagerie, 1 non lu");
    expect(etiquetteEntree(5)).toBe("Messagerie, 5 non lus");
  });

  it("l'entrée dit le nombre de non-lus ; elle ouvre le panneau sur place, Échap le referme et rend le focus", async () => {
    stub();
    const router = renderPage("/nulle-part");
    const lien = await entree("Messagerie, 5 non lus");
    expect(lien.getAttribute("href")).toBe("/messagerie");
    expect(lien).toHaveAttribute("aria-expanded", "false");
    expect(screen.getAllByTestId("entree-non-lus")[0]).toHaveTextContent("5");

    fireEvent.click(lien);
    const panneau = await trouverDialogue("Messagerie");
    expect(router.state.location.pathname).toBe("/nulle-part");
    expect(lien).toHaveAttribute("aria-expanded", "true");
    expect(lien).toHaveAttribute("aria-controls", "panneau-messagerie");
    // Au bureau, sur le côté : pas modal, la page reste vivante.
    expect(panneau).not.toHaveAttribute("aria-modal");
    expect(document.getElementById("contenu")).not.toHaveAttribute("inert");
    expect(within(panneau).getByRole("heading", { level: 2, name: "Messagerie" })).toHaveFocus();
    expect(within(panneau).getByRole("link", { name: "Ouvrir en grand" }).getAttribute("href")).toBe("/messagerie");
    await within(panneau).findByRole("navigation", { name: "Conversations" });

    fireEvent.keyDown(within(panneau).getByRole("searchbox"), { key: "Escape" });
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
    await waitFor(() => expect(lien).toHaveFocus());
    expect(lien).toHaveAttribute("aria-expanded", "false");
  });

  it("le bouton rond flottant : hors de la barre latérale ; panneau ouvert, il est inerte et invisible", async () => {
    stub();
    renderPage("/nulle-part");
    const liens = await screen.findAllByRole("link", { name: "Messagerie, 5 non lus" });
    const bouton = liens.find((l) => l.closest("[data-shell-fond]:not(nav)"))!;
    expect(bouton).toBeDefined();
    const rail = screen.getAllByRole("navigation", { name: "Navigation principale" })[0]!;
    expect(within(rail).queryByRole("link", { name: /^Messagerie/ })).toBeNull();
    fireEvent.click(bouton);
    await trouverDialogue("Messagerie");
    const conteneur = bouton.closest("div")!;
    expect(conteneur).toHaveAttribute("inert");
    expect(conteneur).toHaveClass("invisible");
  });

  it("une conversation s'ouvre dans le panneau, avec son champ ; « Conversations » rend la colonne et le focus à sa ligne", async () => {
    stub();
    renderPage("/nulle-part");
    fireEvent.click(await entree());
    const panneau = await trouverDialogue("Messagerie");
    const ligne = (await within(panneau).findAllByRole("link", { name: /Verger d'Erpent/ }))[0]!;
    expect(ligne.getAttribute("href")).toBe("/messagerie/canal/40");
    fireEvent.click(ligne);

    const titre = await within(panneau).findByRole("heading", { level: 2, name: /Verger d'Erpent/ });
    await within(panneau).findByText("On plante samedi ?");
    await waitFor(() => expect(titre).toHaveFocus());
    expect(within(panneau).getByRole("textbox", { name: "Message à Verger d'Erpent" })).toBeInTheDocument();
    expect(within(panneau).getByRole("link", { name: "Ouvrir en grand" }).getAttribute("href")).toBe("/messagerie/canal/40");

    fireEvent.click(within(panneau).getByRole("button", { name: /Conversations/ }));
    await waitFor(() => expect(within(panneau).getAllByRole("link", { name: /Verger d'Erpent/ })[0]).toHaveFocus());
  });

  it("du nouveau à un seul endroit : le panneau s'y ouvre tout droit", async () => {
    stub({ ...SOMMAIRE, non_lus: [VERGER], directs: [{ ...JULIE, non_lus: 0 }] });
    renderPage("/nulle-part");
    fireEvent.click(await entree("Messagerie, 3 non lus"));
    const panneau = await trouverDialogue("Messagerie");
    expect(await within(panneau).findByText("On plante samedi ?")).toBeInTheDocument();
  });

  it("au téléphone : plein écran modal, le reste inerte, le focus piégé, Échap rend le focus", async () => {
    auTelephone();
    stub();
    renderPage("/nulle-part");
    const lien = await entree();
    fireEvent.click(lien);
    const panneau = await trouverDialogue("Messagerie");
    expect(panneau).toHaveAttribute("aria-modal", "true");
    expect(panneau.dataset.mode).toBe("plein-ecran");
    expect(document.getElementById("contenu")).toHaveAttribute("inert");
    await within(panneau).findByRole("navigation", { name: "Conversations" });

    const fermer = within(panneau).getByRole("button", { name: "Fermer la Messagerie" });
    const pris = [...panneau.querySelectorAll<HTMLElement>("a[href], button, input")];
    const dernier = pris[pris.length - 1]!;
    // Les éléments du test n'ont pas de boîte dans jsdom : on la leur prête.
    for (const e of pris) e.getClientRects = () => [{}] as unknown as DOMRectList;
    dernier.focus();
    fireEvent.keyDown(dernier, { key: "Tab" });
    expect(pris[0]).toHaveFocus();
    fireEvent.keyDown(pris[0]!, { key: "Tab", shiftKey: true });
    expect(dernier).toHaveFocus();

    fireEvent.click(fermer);
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
    expect(document.getElementById("contenu")).not.toHaveAttribute("inert");
  });

  it("sur /messagerie, l'entrée reste un lien : pas de panneau en doublon", async () => {
    stub();
    renderPage("/messagerie");
    const lien = await entree("Messagerie, 5 non lus");
    expect(lien).not.toHaveAttribute("aria-expanded");
    fireEvent.click(lien);
    expect(screen.queryByRole("dialog")).toBeNull();
  });

  it("aller sur /messagerie referme le panneau", async () => {
    stub();
    const router = renderPage("/nulle-part");
    fireEvent.click(await entree());
    await trouverDialogue("Messagerie");
    await act(() => router.navigate("/messagerie"));
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
  });

  it("quelqu'un écrit : un point sur l'entrée, et la phrase dite une fois", async () => {
    let rappels: Rappels | null = null;
    remplacerConsommateur({
      abonner: (_id, r) => {
        rappels = r;
        return { fermer: () => {} };
      },
    });
    stub();
    renderPage("/nulle-part");
    await entree("Messagerie, 5 non lus");
    await waitFor(() => expect(rappels).not.toBeNull());
    expect(screen.queryByTestId("entree-ecrit")).toBeNull();
    act(() => rappels!.recu({ type: "ecrit", lieu: "direct", id: 9, qui: { id: 2, name: "Julie Exemple" } }));
    expect(screen.getAllByTestId("entree-ecrit")).toHaveLength(2);
    expect((await entree("Messagerie, 5 non lus")).getAttribute("data-tip")).toBe("Messagerie, 5 non lus (Julie Exemple écrit…)");
    await waitFor(() => expect(screen.getByTestId("annonce-ecrit-entree")).toHaveTextContent("Julie Exemple écrit un message."));
  });
});
