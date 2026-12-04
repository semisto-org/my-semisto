import { QueryClientProvider } from "@tanstack/react-query";
import { act, cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Carnets, Liseuse } from "../../api/notebooks";
import { attendreFocus } from "../../test/attentes";
import { repondreSommaireVide } from "../../test/sommaireVide";

// L'envoi direct (PUT des octets) n'a pas de serveur dans jsdom : le signed_id suffit.
vi.mock("../../api/envoiDirect", async (original) => ({
  ...(await original<typeof import("../../api/envoiDirect")>()),
  envoyerFichier: vi.fn((file: File, { progres }: { progres?: (f: number) => void }) => {
    progres?.(0.5);
    return Promise.resolve(`signed-${file.name}`);
  }),
}));

// PDF.js n'a rien à dessiner dans jsdom : la liseuse est éprouvée par la sonde Playwright.
const pdf = vi.hoisted(() => ({ ouvrir: () => new Promise<never>(() => {}) as Promise<unknown> }));
vi.mock("../../../../vendor/javascript/pdfjs.js", () => ({
  GlobalWorkerOptions: { workerSrc: "" },
  getDocument: () => ({ promise: pdf.ouvrir() }),
}));
vi.mock("../../../../vendor/javascript/pdfjs.worker.js?url", () => ({ default: "/worker.js" }));

const ME = {
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const CARNETS: Carnets = {
  gerer: false,
  atelier: null,
  demandes_ouvertes: 2,
  hubs: [{ id: 1, nom: "Semisto Wallonie" }],
  carnets: [
    {
      id: 7,
      titre: "La greffe pas à pas",
      auteurs: "Par Patrick Essai",
      en_ligne: "En ligne depuis le 23 octobre 2026",
      description_html: "<p>Au printemps.</p>",
      couverture: "/my/notebooks/7/cover",
    },
    { id: 8, titre: "Creuser une mare", auteurs: null, en_ligne: "En ligne depuis le 24 octobre 2026", description_html: "", couverture: null },
  ],
  propositions: [
    {
      id: 9,
      titre: "Les champignons",
      etape: "changes_requested",
      etat: "À retravailler (le 24 octobre 2026) : lis le mot du comité, puis envoie une nouvelle version.",
      etapes: ["Sujet", "Document", "Mise en forme", "En ligne"],
      atteinte: 1,
      mot: "Ajoute des photos.",
      retirer: true,
      envoi: { bouton: "Envoyer une nouvelle version", aide: "PDF, Word (.doc, .docx), 100 Mo maximum.", accept: ".pdf,.docx" },
    },
  ],
};

const liseuse = (merci: Liseuse["merci"]): Liseuse => ({ ...CARNETS.carnets[0]!, document_url: "/my/notebooks/7/read", merci });

type Reponse = { status: number; body: unknown };

function stub(routes: Record<string, Reponse | (() => Reponse)>) {
  const appels: { url: string; method: string }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      appels.push({ url, method: init?.method ?? "GET" });
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const cle = Object.keys(routes).find((k) => url.endsWith(k));
      if (!cle) return Promise.resolve(new Response("{}", { status: 404 }));
      const r = routes[cle]!;
      const { status, body } = typeof r === "function" ? r() : r;
      return Promise.resolve(new Response(JSON.stringify(body), { status }));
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

describe("Carnets de l'Espace Membre", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la liste : en-tête et ses liens, les carnets, mes propositions ; le titre prend le focus", async () => {
    stub({ "/my/notebooks": { status: 200, body: { notebooks: structuredClone(CARNETS) } } });
    renderPage("/member/notebooks");
    await attendreFocus("heading", { level: 1, name: "Carnets" });
    const actions = within(screen.getByTestId("carnets-actions"));
    expect(actions.queryByText("Gérer les carnets")).toBeNull();
    expect(actions.getByRole("link", { name: "Proposer un carnet" }).getAttribute("href")).toBe("/member/notebooks/propose");
    expect(actions.getByRole("link", { name: /Sujets demandés/ }).getAttribute("href")).toBe("/member/notebooks/requests");
    expect(actions.getByRole("link", { name: /Sujets demandés/ }).textContent).toBe("Sujets demandés2 ouverts");
    expect(screen.getByTestId("carnets-count").textContent).toBe("2 carnets");

    const [greffe, mare] = screen.getAllByTestId("carnet-card");
    expect(within(greffe!).getByRole("link", { name: "La greffe pas à pas" }).getAttribute("href")).toBe("/member/notebooks/7");
    expect(
      within(greffe!)
        .getByRole("link", { name: /^Lire\s*« La greffe pas à pas »$/ })
        .getAttribute("href"),
    ).toBe("/member/notebooks/7");
    expect(within(greffe!).getByTestId("carnet-cover-image").getAttribute("src")).toBe("/my/notebooks/7/cover");
    expect(within(greffe!).getByTestId("carnet-authors").textContent).toBe("Par Patrick Essai");
    expect(within(greffe!).getByTestId("carnet-description").textContent).toBe("Au printemps.");
    expect(within(mare!).queryByTestId("carnet-cover-image")).toBeNull();
    expect(within(mare!).queryByTestId("carnet-authors")).toBeNull();

    const p = within(screen.getByTestId("my-proposal"));
    expect(p.getByTestId("my-proposal-note").textContent).toBe("Le mot du comité : « Ajoute des photos. »");
    expect(p.getByTestId("my-proposal-steps").querySelector("[aria-current=step]")?.textContent).toBe("Document·");
    expect(p.getByLabelText(/^Mon document\s*pour « Les champignons »$/)).toHaveAttribute("accept", ".pdf,.docx");
    expect(p.getByRole("button", { name: "Envoyer une nouvelle version" })).toBeInTheDocument();
    expect(p.getByRole("button", { name: /^Retirer\s*la proposition « Les champignons »$/ })).toBeInTheDocument();
  });

  it("envoyer mon document : sans fichier, le champ le dit ; envoyé, la phrase de la v1 et l'étape suivante", async () => {
    const apres = structuredClone(CARNETS);
    apres.propositions[0] = { ...apres.propositions[0]!, etape: "manuscript_submitted", etat: "Version 2 envoyée le 25 octobre 2026 · en relecture." };
    const appels = stub({
      "/my/notebooks/proposals/9/manuscript": { status: 200, body: { notebooks: apres, message: "Document envoyé : le comité de relecture est prévenu." } },
      "/my/notebooks": { status: 200, body: { notebooks: structuredClone(CARNETS) } },
    });
    renderPage("/member/notebooks");
    const p = within(await screen.findByTestId("my-proposal"));
    const champ = p.getByLabelText(/^Mon document/);
    fireEvent.click(p.getByRole("button", { name: "Envoyer une nouvelle version" }));
    await waitFor(() => expect(champ).toHaveFocus());
    expect(champ).toHaveAttribute("aria-invalid", "true");
    expect(champ).toHaveAccessibleDescription(/Choisis d'abord le fichier de ton document\./);

    fireEvent.change(champ, { target: { files: [new File(["x"], "champignons-v2.docx")] } });
    fireEvent.click(p.getByRole("button", { name: "Envoyer une nouvelle version" }));
    expect(await p.findByTestId("my-proposal-manuscript-sent")).toHaveTextContent("Document envoyé : le comité de relecture est prévenu.");
    expect(p.getByTestId("my-proposal-state")).toHaveTextContent("Version 2 envoyée le 25 octobre 2026");
    expect(appels.find((a) => a.method === "PATCH")?.url).toBe("/api/v1/my/notebooks/proposals/9/manuscript");
    await waitFor(() => expect(screen.getByTestId("carnets-announce")).toHaveTextContent("Document envoyé"));
  });

  it("retirer ma proposition : confirmée dans la page, elle part et le focus revient au titre", async () => {
    const appels = stub({
      "/my/notebooks/proposals/9": { status: 200, body: { notebooks: { ...structuredClone(CARNETS), propositions: [] }, message: "Proposition retirée." } },
      "/my/notebooks": { status: 200, body: { notebooks: structuredClone(CARNETS) } },
    });
    renderPage("/member/notebooks");
    const p = within(await screen.findByTestId("my-proposal"));
    fireEvent.click(p.getByRole("button", { name: /^Retirer\s*la proposition/ }));
    const confirmer = p.getByRole("button", { name: "Retirer ma proposition" });
    await waitFor(() => expect(confirmer).toHaveFocus());
    fireEvent.click(p.getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(p.getByRole("button", { name: /^Retirer\s*la proposition/ })).toHaveFocus());
    expect(appels.some((a) => a.method === "DELETE")).toBe(false);

    fireEvent.click(p.getByRole("button", { name: /^Retirer\s*la proposition/ }));
    fireEvent.click(p.getByRole("button", { name: "Retirer ma proposition" }));
    await waitFor(() => expect(screen.queryByTestId("my-proposal")).toBeNull());
    await waitFor(() => expect(screen.getByRole("heading", { level: 1, name: "Carnets" })).toHaveFocus());
    expect(appels.find((a) => a.method === "DELETE")?.url).toBe("/api/v1/my/notebooks/proposals/9");
    await waitFor(() => expect(screen.getByTestId("carnets-announce")).toHaveTextContent("Proposition retirée."));
  });

  it("un titre d'un seul long mot passe à la ligne au lieu de déborder", async () => {
    const long = "Agroforesterietransfrontalièreetsylvopastoralismedesforêtscomestibles";
    stub({ "/my/notebooks": { status: 200, body: { notebooks: { ...CARNETS, carnets: [{ ...CARNETS.carnets[1]!, titre: long }], propositions: [] } } } });
    renderPage("/member/notebooks");
    const lien = await screen.findByRole("link", { name: long });
    expect(lien.className).toContain("min-w-0");
    expect(lien.className).toContain("max-w-full");
    expect(lien.firstElementChild?.className).toContain("[overflow-wrap:anywhere]");
    expect(screen.getByTestId("carnet-title").className).toContain("[overflow-wrap:anywhere]");
  });

  it("aucun carnet en ligne : la liste le dit ; un admin voit « Gérer les carnets »", async () => {
    stub({ "/my/notebooks": { status: 200, body: { notebooks: { ...CARNETS, gerer: true, atelier: 3, carnets: [], propositions: [] } } } });
    renderPage("/member/notebooks");
    expect((await screen.findByTestId("carnets-empty")).textContent).toContain("Aucun carnet n'est encore en ligne");
    expect(screen.getByRole("link", { name: "Gérer les carnets" }).getAttribute("href")).toBe("/hub/reglages/notebooks");
    expect(screen.getByTestId("carnets-workshop").textContent).toBe("Atelier des carnets3 en attente");
    expect(screen.queryByTestId("my-proposals")).toBeNull();
  });

  it("réservé aux membres de l'association", async () => {
    stub({ "/my/notebooks": { status: 403, body: { error: { code: "not_a_member" } } } });
    renderPage("/member/notebooks");
    expect((await screen.findByTestId("carnets-reserve")).textContent).toContain("réservés aux membres de l'association");
  });

  it("un échec garde « Réessayer » monté pendant le nouvel essai, et le focus dessus", async () => {
    let relacher: () => void = () => {};
    let essais = 0;
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation(async (url: string) => {
        if (url.endsWith("/me")) return new Response(JSON.stringify(ME), { status: 200 });
        const sommaire = repondreSommaireVide(url);
        if (sommaire) return sommaire;
        essais += 1;
        if (essais > 1) await new Promise<void>((r) => (relacher = r));
        return new Response(JSON.stringify({ error: { code: "boom" } }), { status: 422 });
      }),
    );
    renderPage("/member/notebooks");
    const bouton = await screen.findByRole("button", { name: "Réessayer" });
    bouton.focus();
    fireEvent.click(bouton);
    // Pendant l'essai : le même bouton, occupé, garde le focus ; pas de « Chargement ».
    await waitFor(() => expect(bouton.getAttribute("aria-disabled")).toBe("true"));
    expect(bouton.textContent).toBe("Nouvel essai…");
    expect(document.activeElement).toBe(bouton);
    expect(screen.queryByText("Chargement des carnets…")).toBeNull();
    await act(async () => relacher());
    await waitFor(() => expect(bouton.getAttribute("aria-disabled")).toBeNull());
    expect(bouton.isConnected).toBe(true);
    expect(document.activeElement).toBe(bouton);
    expect(screen.getByRole("alert").textContent).toContain("Impossible de charger les carnets.");
  });

  it("la liseuse : titre, retour, pied « Remercier » ; le merci part après confirmation", async () => {
    let merci: Liseuse["merci"] = {
      etat: "ouvert",
      compte: null,
      invite: "Ce carnet t'a été utile ?",
      bouton: "Remercier Patrick",
      confirmer: "Envoyer 0,1 Semos à Patrick pour ce carnet ?",
      aide: "0,1 Semos de ton portefeuille, partagés entre les auteurs. Une fois par carnet.",
    };
    const appels = stub({
      "/my/notebooks/7/thank": () => {
        merci = { etat: "fait", compte: "1 merci reçu", texte: "Tu as remercié Patrick (0,1 Semos). Merci !" };
        return { status: 200, body: { notebook: liseuse(merci), message: "Merci envoyé : les auteurs reçoivent tes Semos." } };
      },
      "/my/notebooks/7": () => ({ status: 200, body: { notebook: liseuse(merci) } }),
    });
    renderPage("/member/notebooks/7");
    await attendreFocus("heading", { level: 1, name: "La greffe pas à pas" });
    expect(screen.getByRole("link", { name: /Tous les carnets/ }).getAttribute("href")).toBe("/member/notebooks");
    expect(screen.getByTestId("carnet-reader-status").textContent).toBe("Ouverture du carnet…");

    fireEvent.click(screen.getByRole("button", { name: "Remercier Patrick" }));
    const confirmation = within(screen.getByTestId("carnet-thank-confirm"));
    expect(confirmation.getByText("Envoyer 0,1 Semos à Patrick pour ce carnet ?")).toBeTruthy();
    expect(appels.some((a) => a.method === "POST")).toBe(false);
    fireEvent.click(confirmation.getByRole("button", { name: "Envoyer les Semos" }));

    await waitFor(() => expect(document.activeElement).toBe(screen.getByTestId("carnet-thanked")));
    expect(screen.getByTestId("carnet-thanked").textContent).toBe("Tu as remercié Patrick (0,1 Semos). Merci !");
    expect(screen.getByTestId("carnet-thank-status").textContent).toBe("Merci envoyé : les auteurs reçoivent tes Semos.");
    expect(screen.getByTestId("carnet-thanks-count").textContent).toBe("1 merci reçu");
    expect(appels.filter((a) => a.method === "POST").map((a) => a.url)).toEqual(["/api/v1/my/notebooks/7/thank"]);
  });

  it("la liseuse : sans portefeuille, le pied mène aux Semos ; un refus du serveur se dit", async () => {
    stub({
      "/my/notebooks/7": {
        status: 200,
        body: {
          notebook: liseuse({
            etat: "sans_portefeuille",
            compte: null,
            texte: "Pour remercier Patrick en Semos, active d'abord ton portefeuille.",
            portefeuille: "Mon portefeuille Semos",
          }),
        },
      },
    });
    renderPage("/member/notebooks/7");
    expect((await screen.findByRole("link", { name: "Mon portefeuille Semos" })).getAttribute("href")).toBe("/semos");
    cleanup();
    vi.unstubAllGlobals();

    stub({
      "/my/notebooks/7/thank": { status: 422, body: { error: { code: "refused", message: "Tu as déjà remercié les auteurs de ce carnet." } } },
      "/my/notebooks/7": {
        status: 200,
        body: {
          notebook: liseuse({
            etat: "ouvert",
            compte: null,
            invite: "Ce carnet t'a été utile ?",
            bouton: "Remercier Patrick",
            confirmer: "Envoyer ?",
            aide: "…",
          }),
        },
      },
    });
    renderPage("/member/notebooks/7");
    fireEvent.click(await screen.findByRole("button", { name: "Remercier Patrick" }));
    fireEvent.click(screen.getByRole("button", { name: "Envoyer les Semos" }));
    expect((await screen.findByTestId("carnet-thank-error")).textContent).toBe("Tu as déjà remercié les auteurs de ce carnet.");
  });

  it("la liseuse de son propre carnet n'a pas de pied « Remercier »", async () => {
    stub({ "/my/notebooks/7": { status: 200, body: { notebook: liseuse({ etat: "sans_auteur", compte: null }) } } });
    renderPage("/member/notebooks/7");
    await attendreFocus("heading", { level: 1, name: "La greffe pas à pas" });
    expect(screen.queryByTestId("carnet-thanks")).toBeNull();
  });

  it("un PDF qui ne s'ouvre pas : « Réessayer » reste monté et garde le focus, puis le focus va aux pages", async () => {
    let issue: { echoue: boolean; relacher: () => void } = { echoue: true, relacher: () => {} };
    let tentatives = 0;
    pdf.ouvrir = () => {
      tentatives += 1;
      if (tentatives === 1) return Promise.reject(new Error("réseau"));
      return new Promise((ok, ko) => {
        issue.relacher = () => (issue.echoue ? ko(new Error("réseau")) : ok({ numPages: 0, getPage: async () => ({}), destroy: async () => {} }));
      });
    };
    vi.spyOn(console, "error").mockImplementation(() => {});
    vi.stubGlobal(
      "IntersectionObserver",
      class {
        observe() {}
        unobserve() {}
        disconnect() {}
      },
    );
    stub({ "/my/notebooks/7": { status: 200, body: { notebook: liseuse({ etat: "sans_auteur", compte: null }) } } });
    renderPage("/member/notebooks/7");
    const bouton = await screen.findByTestId("carnet-reader-retry");
    const premiere = screen.getByRole("alert");
    bouton.focus();

    // Nouvel essai qui échoue encore : le même bouton, occupé, puis libre ; le focus y reste ; l'alerte est redite.
    fireEvent.click(bouton);
    await waitFor(() => expect(bouton.getAttribute("aria-disabled")).toBe("true"));
    expect(bouton.textContent).toBe("Nouvel essai…");
    expect(document.activeElement).toBe(bouton);
    await act(async () => issue.relacher());
    await waitFor(() => expect(bouton.getAttribute("aria-disabled")).toBeNull());
    expect(bouton.isConnected).toBe(true);
    expect(document.activeElement).toBe(bouton);
    expect(screen.getByRole("alert")).not.toBe(premiere);
    expect(screen.getByRole("alert").textContent).toContain("Le carnet n'a pas pu s'ouvrir.");

    // Puis réussi : le bouton s'en va, le focus va au groupe des pages.
    issue = { echoue: false, relacher: () => {} };
    fireEvent.click(bouton);
    await waitFor(() => expect(bouton.getAttribute("aria-disabled")).toBe("true"));
    await act(async () => issue.relacher());
    await waitFor(() => expect(screen.queryByTestId("carnet-reader-retry")).toBeNull());
    const groupe = screen.getByRole("group", { name: "Pages du carnet" });
    await waitFor(() => expect(document.activeElement).toBe(groupe));
    expect(groupe.getAttribute("tabindex")).toBe("0");
    expect(screen.getByRole("button", { name: "Agrandir les pages" })).toBeTruthy();
    expect(tentatives).toBe(3);
    pdf.ouvrir = () => new Promise<never>(() => {});
  });

  it("un carnet hors de portée répond « introuvable »", async () => {
    stub({ "/my/notebooks/99": { status: 404, body: { error: { code: "not_found" } } } });
    renderPage("/member/notebooks/99");
    await attendreFocus("heading", { level: 1, name: "Carnet introuvable" });
    expect(screen.getByTestId("carnet-introuvable").textContent).toContain("pas (ou plus) en ligne");
  });
});
