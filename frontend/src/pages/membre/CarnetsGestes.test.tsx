import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Atelier, CarteAtelier, Carnets, Demandes } from "../../api/notebooks";
import { envoyerFichier } from "../../api/envoiDirect";
import { attendreFocus } from "../../test/attentes";
import { repondreSommaireVide } from "../../test/sommaireVide";

// Proposer un carnet, les sujets demandés et l'atelier (v2). Personnes et textes fictifs.

vi.mock("../../api/envoiDirect", async (original) => ({
  ...(await original<typeof import("../../api/envoiDirect")>()),
  envoyerFichier: vi.fn((file: File) => Promise.resolve(`signed-${file.name}`)),
}));

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const CARNETS: Carnets = { gerer: false, atelier: null, demandes_ouvertes: 0, hubs: [{ id: 1, nom: "Semisto Wallonie" }], carnets: [], propositions: [] };

type Reponse = { status: number; body: unknown };
type Appel = { url: string; method: string; body: unknown };

function stub(route: (url: string, method: string, body: unknown) => Reponse | Promise<Reponse> | undefined) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      appels.push({ url, method, body });
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      return Promise.resolve(route(url, method, body)).then(
        (r) => new Response(JSON.stringify((r ?? { body: { error: { code: "not_found" } } }).body), { status: r?.status ?? 404 }),
      );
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

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Proposer un carnet", () => {
  it("un sujet vide est dit sans aller-retour ; envoyé, retour aux carnets avec la phrase de la v1", async () => {
    const appels = stub((url, method) => {
      if (url.endsWith("/my/notebooks/proposals") && method === "POST")
        return { status: 201, body: { notebooks: CARNETS, proposal_id: 12, message: "Merci ! Ton sujet est envoyé au comité de relecture, qui te répond par email." } };
      if (url.endsWith("/my/notebooks")) return { status: 200, body: { notebooks: CARNETS } };
    });
    const router = renderPage("/member/notebooks/propose");
    await attendreFocus("heading", { level: 1, name: "Proposer un carnet" });
    const form = within(await screen.findByTestId("carnet-proposal-form"));
    expect(form.queryByRole("combobox", { name: "Pour" })).toBeNull();

    fireEvent.click(form.getByRole("button", { name: "Proposer ce sujet" }));
    const sujet = form.getByRole("textbox", { name: "Le sujet" });
    await waitFor(() => expect(sujet).toHaveFocus());
    expect(sujet).toHaveAccessibleDescription("Indique le sujet.");
    expect(appels.some((a) => a.method === "POST")).toBe(false);

    fireEvent.change(sujet, { target: { value: "Les champignons du jardin-forêt" } });
    fireEvent.click(form.getByRole("button", { name: "Proposer ce sujet" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/member/notebooks"));
    expect(appels.find((a) => a.method === "POST")?.body).toMatchObject({ hub_id: 1, title: "Les champignons du jardin-forêt" });
    await waitFor(() => expect(screen.getByTestId("message-navigation")).toHaveTextContent("Merci ! Ton sujet est envoyé au comité de relecture"));
  });

  it("avec deux hubs, le hub se choisit ; un refus du serveur sur un champ y met le focus", async () => {
    stub((url, method) => {
      if (url.endsWith("/my/notebooks/proposals") && method === "POST")
        return { status: 422, body: { error: { code: "invalid", message: "Titre est trop long", fields: { title: "Titre est trop long" } } } };
      if (url.endsWith("/my/notebooks"))
        return { status: 200, body: { notebooks: { ...CARNETS, hubs: [{ id: 1, nom: "Semisto Wallonie" }, { id: 2, nom: "Semisto Bruxelles" }] } } };
    });
    renderPage("/member/notebooks/propose");
    const form = within(await screen.findByTestId("carnet-proposal-form"));
    const hub = form.getByRole("combobox", { name: "Pour" });
    // Le premier hub est choisi d'avance, comme la v1.
    expect(hub).toHaveValue("1");
    fireEvent.change(form.getByRole("textbox", { name: "Le sujet" }), { target: { value: "Les mares" } });
    fireEvent.change(hub, { target: { value: "2" } });
    fireEvent.click(form.getByRole("button", { name: "Proposer ce sujet" }));
    const sujet = form.getByRole("textbox", { name: "Le sujet" });
    await waitFor(() => expect(sujet).toHaveFocus());
    expect(sujet).toHaveAccessibleDescription("Titre est trop long");
  });

  it("un refus sur le descriptif met le focus dans l'éditeur ; un refus sans champ, sur l'alerte", async () => {
    let essai = 0;
    stub((url, method) => {
      if (url.endsWith("/my/notebooks/proposals") && method === "POST") {
        essai += 1;
        return essai === 1
          ? { status: 422, body: { error: { code: "invalid", message: "Descriptif est trop long", fields: { description: "Descriptif est trop long" } } } }
          : { status: 409, body: { error: { code: "conflict", message: "Ce sujet est déjà proposé." } } };
      }
      if (url.endsWith("/my/notebooks")) return { status: 200, body: { notebooks: CARNETS } };
    });
    renderPage("/member/notebooks/propose");
    const form = within(await screen.findByTestId("carnet-proposal-form"));
    fireEvent.change(form.getByRole("textbox", { name: "Le sujet" }), { target: { value: "Les mares" } });
    fireEvent.click(form.getByRole("button", { name: "Proposer ce sujet" }));
    const editeur = form.getByRole("textbox", { name: "Descriptif" });
    expect(editeur).toHaveAttribute("contenteditable");
    await waitFor(() => expect(editeur).toHaveFocus());

    fireEvent.click(form.getByRole("button", { name: "Proposer ce sujet" }));
    const alerte = await form.findByRole("alert");
    expect(alerte).toHaveTextContent("Ce sujet est déjà proposé.");
    await waitFor(() => expect(alerte).toHaveFocus());
  });

  it("réservé aux membres de l'association", async () => {
    stub((url) => (url.endsWith("/my/notebooks") ? { status: 403, body: { error: { code: "not_a_member" } } } : undefined));
    renderPage("/member/notebooks/propose");
    expect(await screen.findByTestId("carnets-reserve")).toHaveTextContent("réservés aux membres de l'association");
    expect(screen.queryByTestId("carnet-proposal-form")).toBeNull();
  });
});

const DEMANDES: Demandes = {
  hubs: [{ id: 1, nom: "Semisto Wallonie" }],
  ouvertes: [
    { id: 3, titre: "Les mares", demandee: "Demandé par Patrick Essai le 2 octobre 2026", description_html: "<p>Creuser.</p>", votes: 2, vote: false, retirer: false },
    { id: 4, titre: "Tailler un fruitier", demandee: "Demandé par Léa Martin le 3 octobre 2026", description_html: "", votes: 1, vote: true, retirer: true },
  ],
  realisees: [{ id: 5, titre: "Greffer", carnet: { id: 7, titre: "La greffe pas à pas" } }],
};

describe("Sujets demandés", () => {
  it("la liste, voter (aria-pressed), retirer ma demande, et les sujets réalisés mènent au carnet", async () => {
    let etat = structuredClone(DEMANDES);
    const appels = stub((url, method) => {
      if (url.endsWith("/my/notebooks/requests/3/vote") && method === "POST") {
        etat.ouvertes[0] = { ...etat.ouvertes[0]!, votes: 3, vote: true };
        return { status: 200, body: { requests: etat } };
      }
      if (url.endsWith("/my/notebooks/requests/4") && method === "DELETE") {
        etat = { ...etat, ouvertes: [etat.ouvertes[0]!] };
        return { status: 200, body: { requests: etat, message: "Demande retirée." } };
      }
      if (url.endsWith("/my/notebooks/requests")) return { status: 200, body: { requests: etat } };
      if (url.endsWith("/my/notebooks")) return { status: 200, body: { notebooks: CARNETS } };
    });
    renderPage("/member/notebooks/requests");
    await attendreFocus("heading", { level: 1, name: "Sujets demandés" });
    const [mares, taille] = await screen.findAllByTestId("carnet-request");
    const voter = within(mares!).getByRole("button", { name: /Je veux le lire aussi : « Les mares », 2 votes/ });
    expect(voter).toHaveAttribute("aria-pressed", "false");
    expect(within(taille!).getByRole("button", { name: /« Tailler un fruitier », 1 vote$/ })).toHaveAttribute("aria-pressed", "true");
    expect(within(mares!).queryByTestId("carnet-request-withdraw")).toBeNull();

    fireEvent.click(voter);
    await waitFor(() => expect(voter).toHaveAttribute("aria-pressed", "true"));
    expect(voter).toHaveAccessibleName(/3 votes/);
    await waitFor(() => expect(screen.getByTestId("carnet-requests-announce")).toHaveTextContent("Ton vote est compté pour « Les mares »."));

    fireEvent.click(within(taille!).getByRole("button", { name: /^Retirer ma demande/ }));
    fireEvent.click(within(taille!).getByRole("button", { name: "Retirer ma demande" }));
    await waitFor(() => expect(screen.getAllByTestId("carnet-request")).toHaveLength(1));
    await waitFor(() => expect(screen.getByRole("heading", { level: 1, name: "Sujets demandés" })).toHaveFocus());
    expect(appels.filter((a) => a.method !== "GET").map((a) => `${a.method} ${a.url}`)).toEqual([
      "POST /api/v1/my/notebooks/requests/3/vote",
      "DELETE /api/v1/my/notebooks/requests/4",
    ]);

    const realises = within(screen.getByTestId("carnet-requests-fulfilled"));
    expect(realises.getByRole("link", { name: /La greffe pas à pas/ })).toHaveAttribute("href", "/member/notebooks/7");
  });

  it("retrait refusé : l'alerte le dit, « Retirer ma demande » revient et reprend le focus", async () => {
    stub((url, method) => {
      if (url.endsWith("/my/notebooks/requests/4") && method === "DELETE")
        return { status: 409, body: { error: { code: "cannot_withdraw", message: "Des membres ont déjà voté pour ce sujet." } } };
      if (url.endsWith("/my/notebooks/requests")) return { status: 200, body: { requests: DEMANDES } };
    });
    renderPage("/member/notebooks/requests");
    const [, taille] = await screen.findAllByTestId("carnet-request");
    fireEvent.click(within(taille!).getByRole("button", { name: /^Retirer ma demande/ }));
    fireEvent.click(within(taille!).getByRole("button", { name: "Retirer ma demande" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Des membres ont déjà voté pour ce sujet.");
    await waitFor(() => expect(within(taille!).getByTestId("carnet-request-withdraw")).toHaveFocus());
  });

  it("demander un sujet : le formulaire se replie, la phrase de la v1 s'affiche", async () => {
    const appels = stub((url, method) => {
      if (url.endsWith("/my/notebooks/requests") && method === "POST")
        return { status: 201, body: { requests: DEMANDES, request_id: 9, message: "Ta demande est posée. Les autres membres peuvent maintenant voter pour elle." } };
      if (url.endsWith("/my/notebooks/requests")) return { status: 200, body: { requests: { ...DEMANDES, ouvertes: [], realisees: [] } } };
    });
    renderPage("/member/notebooks/requests");
    expect(await screen.findByTestId("carnet-requests-empty")).toBeInTheDocument();
    const details = screen.getByTestId("carnet-request-new");
    fireEvent.click(within(details).getByText("Demander un sujet"));
    const form = within(screen.getByTestId("carnet-request-form"));
    fireEvent.change(form.getByRole("textbox", { name: "Le sujet" }), { target: { value: "Les haies fruitières" } });
    fireEvent.click(form.getByRole("button", { name: "Demander ce sujet" }));
    expect(await screen.findByTestId("carnet-request-sent")).toHaveTextContent("Ta demande est posée.");
    expect(details).not.toHaveAttribute("open");
    expect(appels.find((a) => a.method === "POST")?.body).toMatchObject({ hub_id: 1, title: "Les haies fruitières" });
  });
});

const carteAtelier = (c: Partial<CarteAtelier>): CarteAtelier => ({
  id: 20, titre: "Les haies", etape: "topic_proposed", etat: "Sujet à valider", propose: "Proposé par Inès Lambert le 2 octobre 2026",
  auteur: { email: "ines@exemple.org", telephone: "+32 470 00 00 00" }, description_html: "<p>Planter.</p>", manuscrit: null,
  dernier_mot: null, gestes: ["approve_topic", "decline"], attente: null, ...c,
});

const ATELIER: Atelier = {
  groupes: {
    review: [carteAtelier({})],
    design: [carteAtelier({ id: 21, titre: "Les mares", etape: "in_design", etat: "En mise en forme", gestes: ["publish"] })],
    author: [carteAtelier({ id: 22, titre: "Les champignons", etape: "topic_approved", etat: "Sujet validé, en écriture", gestes: [], attente: "L'auteur écrit son carnet : son document arrivera ici." })],
  },
  issues: [{ id: 7, titre: "La greffe", etape: "published", etat: "En ligne", en_ligne: true }],
};

describe("Atelier des carnets", () => {
  it("les trois groupes, les coordonnées de l'auteur ; valider le sujet avec un mot", async () => {
    const apres: Atelier = { ...ATELIER, groupes: { ...ATELIER.groupes, review: [], author: [...ATELIER.groupes.author, carteAtelier({ etape: "topic_approved", gestes: [] })] } };
    const appels = stub((url, method) => {
      if (url.endsWith("/my/notebooks/workshop/20/approve_topic") && method === "PATCH")
        return { status: 200, body: { workshop: apres, message: "Sujet validé : l'auteur est prévenu." } };
      if (url.endsWith("/my/notebooks/workshop")) return { status: 200, body: { workshop: ATELIER } };
      if (url.endsWith("/my/notebooks")) return { status: 200, body: { notebooks: CARNETS } };
    });
    renderPage("/member/notebooks/workshop");
    await attendreFocus("heading", { level: 1, name: "Atelier des carnets" });
    expect(await screen.findByRole("heading", { level: 2, name: "À relire · 1" })).toBeInTheDocument();
    const haies = within(screen.getByTestId("workshop-group-review")).getByTestId("workshop-item");
    expect(within(haies).getByRole("link", { name: "ines@exemple.org" })).toHaveAttribute("href", "mailto:ines@exemple.org");
    expect(within(haies).getByRole("link", { name: "+32 470 00 00 00" })).toHaveAttribute("href", "tel:+32470000000");
    expect(within(screen.getByTestId("workshop-group-author")).getByText("L'auteur écrit son carnet : son document arrivera ici.")).toBeInTheDocument();
    expect(within(screen.getByTestId("workshop-done")).getByRole("link", { name: /Lire\s*« La greffe »/ })).toHaveAttribute("href", "/member/notebooks/7");

    fireEvent.change(within(haies).getByRole("textbox", { name: "Un mot pour l'auteur, envoyé par email" }), { target: { value: "Belle idée." } });
    fireEvent.click(within(haies).getByRole("button", { name: /^Valider le sujet/ }));
    const fait = await screen.findByTestId("workshop-done-message");
    expect(fait).toHaveTextContent("Sujet validé : l'auteur est prévenu.");
    await waitFor(() => expect(fait).toHaveFocus());
    expect(appels.find((a) => a.method === "PATCH")?.body).toEqual({ note: "Belle idée." });
  });

  it("publier : sans PDF le champ le dit ; décliner se confirme dans la page", async () => {
    const appels = stub((url, method) => {
      if (url.endsWith("/my/notebooks/workshop/21/publish") && method === "PATCH")
        return { status: 422, body: { error: { code: "pdf_required", message: "Dépose le carnet mis en forme (PDF) pour le publier.", field: "pdf" } } };
      if (url.endsWith("/my/notebooks/workshop/20/decline") && method === "PATCH")
        return { status: 200, body: { workshop: { ...ATELIER, groupes: { ...ATELIER.groupes, review: [] } }, message: "Proposition déclinée : l'auteur est prévenu." } };
      if (url.endsWith("/my/notebooks/workshop")) return { status: 200, body: { workshop: ATELIER } };
    });
    renderPage("/member/notebooks/workshop");
    const mares = within(await screen.findByTestId("workshop-publish"));
    fireEvent.click(mares.getByRole("button", { name: /^Publier le carnet/ }));
    fireEvent.click(mares.getByRole("button", { name: "Publier le carnet" }));
    const pdf = mares.getByLabelText("Le carnet mis en forme (PDF)");
    await waitFor(() => expect(pdf).toHaveFocus());
    expect(pdf).toHaveAccessibleDescription(/Dépose le carnet mis en forme \(PDF\) pour le publier\./);

    const haies = within(within(screen.getByTestId("workshop-group-review")).getByTestId("workshop-item"));
    fireEvent.click(haies.getByRole("button", { name: /^Décliner\s*« Les haies »/ }));
    expect(haies.getByText("Décliner cette proposition ? L'auteur reçoit ton mot par email.")).toBeInTheDocument();
    fireEvent.click(haies.getByRole("button", { name: "Décliner" }));
    const fait = await screen.findByTestId("workshop-done-message");
    expect(fait).toHaveTextContent("Proposition déclinée");
    await waitFor(() => expect(fait).toHaveFocus());
    expect(appels.filter((a) => a.method === "PATCH").map((a) => a.url)).toEqual([
      "/api/v1/my/notebooks/workshop/21/publish",
      "/api/v1/my/notebooks/workshop/20/decline",
    ]);
  });

  it("publier avec un PDF : l'envoi se réserve pour l'usage « notebook_pdf », ouvert à la session du portail", async () => {
    const apres: Atelier = { ...ATELIER, groupes: { ...ATELIER.groupes, design: [] } };
    const appels = stub((url, method) => {
      if (url.endsWith("/my/notebooks/workshop/21/publish") && method === "PATCH") return { status: 200, body: { workshop: apres, message: "Carnet publié." } };
      if (url.endsWith("/my/notebooks/workshop")) return { status: 200, body: { workshop: ATELIER } };
      if (url.endsWith("/my/notebooks")) return { status: 200, body: { notebooks: CARNETS } };
    });
    renderPage("/member/notebooks/workshop");
    const mares = within(await screen.findByTestId("workshop-publish"));
    const fichier = new File(["%PDF-1.4"], "mares.pdf", { type: "application/pdf" });
    fireEvent.change(mares.getByLabelText("Le carnet mis en forme (PDF)"), { target: { files: [fichier] } });
    fireEvent.click(mares.getByRole("button", { name: /^Publier le carnet/ }));
    fireEvent.click(mares.getByRole("button", { name: "Publier le carnet" }));
    await waitFor(() => expect(appels.some((a) => a.method === "PATCH" && a.url.endsWith("/workshop/21/publish"))).toBe(true));
    expect(envoyerFichier).toHaveBeenCalledWith(fichier, expect.objectContaining({ hubId: null, usage: "notebook_pdf" }));
    expect(appels.find((a) => a.method === "PATCH")?.body).toEqual({ pdf: "signed-mares.pdf" });
  });

  it("arrivé par « Ouvrir l'atelier » (#carnet-21) : la carte se montre une fois les données là", async () => {
    const vu: string[] = [];
    const avant = Element.prototype.scrollIntoView;
    Element.prototype.scrollIntoView = function (this: Element) {
      vu.push(this.id);
    };
    try {
      stub((url) => (url.endsWith("/my/notebooks/workshop") ? { status: 200, body: { workshop: ATELIER } } : undefined));
      renderPage("/member/notebooks/workshop#carnet-21");
      await screen.findByTestId("workshop-publish");
      await waitFor(() => expect(vu).toContain("carnet-21"));
    } finally {
      Element.prototype.scrollIntoView = avant;
    }
  });

  it("hors de l'équipe éditoriale : l'atelier le dit", async () => {
    stub((url) => (url.endsWith("/my/notebooks/workshop") ? { status: 403, body: { error: { code: "not_in_team" } } } : undefined));
    renderPage("/member/notebooks/workshop");
    expect(await screen.findByTestId("carnets-hors-equipe")).toHaveTextContent("réservé à l'équipe éditoriale");
  });
});
