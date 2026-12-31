import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Workshop, WorkshopCard, NotebooksPage, Requests } from "../../api/notebooks";
import { sendFile } from "../../api/directUpload";
import { waitFocus } from "../../test/waitFor";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

// Proposer un carnet, les sujets demandés et l'atelier (v2). Personnes et textes fictifs.

vi.mock("../../api/directUpload", async (original) => ({
  ...(await original<typeof import("../../api/directUpload")>()),
  sendFile: vi.fn((file: File) => Promise.resolve(`signed-${file.name}`)),
}));

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const NOTEBOOKS: NotebooksPage = { manage: false, workshop: null, open_requests: 0, hubs: [{ id: 1, name: "Semisto Wallonie" }], notebooks: [], proposals: [] };

type Answer = { status: number; body: unknown };
type Call = { url: string; method: string; body: unknown };

function stub(route: (url: string, method: string, body: unknown) => Answer | Promise<Answer> | undefined) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      calls.push({ url, method, body });
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      return Promise.resolve(route(url, method, body)).then(
        (r) => new Response(JSON.stringify((r ?? { body: { error: { code: "not_found" } } }).body), { status: r?.status ?? 404 }),
      );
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

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Proposer un carnet", () => {
  it("un sujet vide est dit sans aller-retour ; envoyé, retour aux carnets avec la phrase de la v1", async () => {
    const calls = stub((url, method) => {
      if (url.endsWith("/my/notebooks/proposals") && method === "POST")
        return { status: 201, body: { notebooks: NOTEBOOKS, proposal_id: 12, message: "Merci ! Ton sujet est envoyé au comité de relecture, qui te répond par email." } };
      if (url.endsWith("/my/notebooks")) return { status: 200, body: { notebooks: NOTEBOOKS } };
    });
    const router = renderPage("/member/notebooks/propose");
    await waitFocus("heading", { level: 1, name: "Proposer un carnet" });
    const form = within(await screen.findByTestId("notebook-proposal-form"));
    expect(form.queryByRole("combobox", { name: "Pour" })).toBeNull();

    fireEvent.click(form.getByRole("button", { name: "Proposer ce sujet" }));
    const topic = form.getByRole("textbox", { name: "Le sujet" });
    await waitFor(() => expect(topic).toHaveFocus());
    expect(topic).toHaveAccessibleDescription("Indique le sujet.");
    expect(calls.some((a) => a.method === "POST")).toBe(false);

    fireEvent.change(topic, { target: { value: "Les champignons du jardin-forêt" } });
    fireEvent.click(form.getByRole("button", { name: "Proposer ce sujet" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/member/notebooks"));
    expect(calls.find((a) => a.method === "POST")?.body).toMatchObject({ hub_id: 1, title: "Les champignons du jardin-forêt" });
    await waitFor(() => expect(screen.getByTestId("message-navigation")).toHaveTextContent("Merci ! Ton sujet est envoyé au comité de relecture"));
  });

  it("avec deux hubs, le hub se choisit ; un refus du serveur sur un champ y met le focus", async () => {
    stub((url, method) => {
      if (url.endsWith("/my/notebooks/proposals") && method === "POST")
        return { status: 422, body: { error: { code: "invalid", message: "Titre est trop long", fields: { title: "Titre est trop long" } } } };
      if (url.endsWith("/my/notebooks"))
        return { status: 200, body: { notebooks: { ...NOTEBOOKS, hubs: [{ id: 1, name: "Semisto Wallonie" }, { id: 2, name: "Semisto Bruxelles" }] } } };
    });
    renderPage("/member/notebooks/propose");
    const form = within(await screen.findByTestId("notebook-proposal-form"));
    const hub = form.getByRole("combobox", { name: "Pour" });
    // Le premier hub est choisi d'avance, comme la v1.
    expect(hub).toHaveValue("1");
    fireEvent.change(form.getByRole("textbox", { name: "Le sujet" }), { target: { value: "Les mares" } });
    fireEvent.change(hub, { target: { value: "2" } });
    fireEvent.click(form.getByRole("button", { name: "Proposer ce sujet" }));
    const topic = form.getByRole("textbox", { name: "Le sujet" });
    await waitFor(() => expect(topic).toHaveFocus());
    expect(topic).toHaveAccessibleDescription("Titre est trop long");
  });

  it("un refus sur le descriptif met le focus dans l'éditeur ; un refus sans champ, sur l'alerte", async () => {
    let attempt = 0;
    stub((url, method) => {
      if (url.endsWith("/my/notebooks/proposals") && method === "POST") {
        attempt += 1;
        return attempt === 1
          ? { status: 422, body: { error: { code: "invalid", message: "Descriptif est trop long", fields: { description: "Descriptif est trop long" } } } }
          : { status: 409, body: { error: { code: "conflict", message: "Ce sujet est déjà proposé." } } };
      }
      if (url.endsWith("/my/notebooks")) return { status: 200, body: { notebooks: NOTEBOOKS } };
    });
    renderPage("/member/notebooks/propose");
    const form = within(await screen.findByTestId("notebook-proposal-form"));
    fireEvent.change(form.getByRole("textbox", { name: "Le sujet" }), { target: { value: "Les mares" } });
    fireEvent.click(form.getByRole("button", { name: "Proposer ce sujet" }));
    const editor = form.getByRole("textbox", { name: "Descriptif" });
    expect(editor).toHaveAttribute("contenteditable");
    await waitFor(() => expect(editor).toHaveFocus());

    fireEvent.click(form.getByRole("button", { name: "Proposer ce sujet" }));
    const alert = await form.findByRole("alert");
    expect(alert).toHaveTextContent("Ce sujet est déjà proposé.");
    await waitFor(() => expect(alert).toHaveFocus());
  });

  it("réservé aux membres de l'association", async () => {
    stub((url) => (url.endsWith("/my/notebooks") ? { status: 403, body: { error: { code: "not_a_member" } } } : undefined));
    renderPage("/member/notebooks/propose");
    expect(await screen.findByTestId("notebooks-reserve")).toHaveTextContent("réservés aux membres de l'association");
    expect(screen.queryByTestId("notebook-proposal-form")).toBeNull();
  });
});

const REQUESTS: Requests = {
  hubs: [{ id: 1, name: "Semisto Wallonie" }],
  opened: [
    { id: 3, title: "Les mares", requested: "Demandé par Patrick Essai le 2 octobre 2026", description_html: "<p>Creuser.</p>", votes: 2, vote: false, remove: false },
    { id: 4, title: "Tailler un fruitier", requested: "Demandé par Léa Martin le 3 octobre 2026", description_html: "", votes: 1, vote: true, remove: true },
  ],
  done: [{ id: 5, title: "Greffer", notebook: { id: 7, title: "La greffe pas à pas" } }],
};

describe("Sujets demandés", () => {
  it("la liste, voter (aria-pressed), retirer ma demande, et les sujets réalisés mènent au carnet", async () => {
    let state = structuredClone(REQUESTS);
    const calls = stub((url, method) => {
      if (url.endsWith("/my/notebooks/requests/3/vote") && method === "POST") {
        state.opened[0] = { ...state.opened[0]!, votes: 3, vote: true };
        return { status: 200, body: { requests: state } };
      }
      if (url.endsWith("/my/notebooks/requests/4") && method === "DELETE") {
        state = { ...state, opened: [state.opened[0]!] };
        return { status: 200, body: { requests: state, message: "Demande retirée." } };
      }
      if (url.endsWith("/my/notebooks/requests")) return { status: 200, body: { requests: state } };
      if (url.endsWith("/my/notebooks")) return { status: 200, body: { notebooks: NOTEBOOKS } };
    });
    renderPage("/member/notebooks/requests");
    await waitFocus("heading", { level: 1, name: "Sujets demandés" });
    const [ponds, size] = await screen.findAllByTestId("notebook-request");
    const vote = within(ponds!).getByRole("button", { name: /Je veux le lire aussi : « Les mares », 2 votes/ });
    expect(vote).toHaveAttribute("aria-pressed", "false");
    expect(within(size!).getByRole("button", { name: /« Tailler un fruitier », 1 vote$/ })).toHaveAttribute("aria-pressed", "true");
    expect(within(ponds!).queryByTestId("notebook-request-withdraw")).toBeNull();

    fireEvent.click(vote);
    await waitFor(() => expect(vote).toHaveAttribute("aria-pressed", "true"));
    expect(vote).toHaveAccessibleName(/3 votes/);
    await waitFor(() => expect(screen.getByTestId("notebook-requests-announce")).toHaveTextContent("Ton vote est compté pour « Les mares »."));

    fireEvent.click(within(size!).getByRole("button", { name: /^Retirer ma demande/ }));
    fireEvent.click(within(size!).getByRole("button", { name: "Retirer ma demande" }));
    await waitFor(() => expect(screen.getAllByTestId("notebook-request")).toHaveLength(1));
    await waitFor(() => expect(screen.getByRole("heading", { level: 1, name: "Sujets demandés" })).toHaveFocus());
    expect(calls.filter((a) => a.method !== "GET").map((a) => `${a.method} ${a.url}`)).toEqual([
      "POST /api/v1/my/notebooks/requests/3/vote",
      "DELETE /api/v1/my/notebooks/requests/4",
    ]);

    const performed = within(screen.getByTestId("notebook-requests-fulfilled"));
    expect(performed.getByRole("link", { name: /La greffe pas à pas/ })).toHaveAttribute("href", "/member/notebooks/7");
  });

  it("retrait refusé : l'alerte le dit, « Retirer ma demande » revient et reprend le focus", async () => {
    stub((url, method) => {
      if (url.endsWith("/my/notebooks/requests/4") && method === "DELETE")
        return { status: 409, body: { error: { code: "cannot_withdraw", message: "Des membres ont déjà voté pour ce sujet." } } };
      if (url.endsWith("/my/notebooks/requests")) return { status: 200, body: { requests: REQUESTS } };
    });
    renderPage("/member/notebooks/requests");
    const [, size] = await screen.findAllByTestId("notebook-request");
    fireEvent.click(within(size!).getByRole("button", { name: /^Retirer ma demande/ }));
    fireEvent.click(within(size!).getByRole("button", { name: "Retirer ma demande" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Des membres ont déjà voté pour ce sujet.");
    await waitFor(() => expect(within(size!).getByTestId("notebook-request-withdraw")).toHaveFocus());
  });

  it("demander un sujet : le formulaire se replie, la phrase de la v1 s'affiche", async () => {
    const calls = stub((url, method) => {
      if (url.endsWith("/my/notebooks/requests") && method === "POST")
        return { status: 201, body: { requests: REQUESTS, request_id: 9, message: "Ta demande est posée. Les autres membres peuvent maintenant voter pour elle." } };
      if (url.endsWith("/my/notebooks/requests")) return { status: 200, body: { requests: { ...REQUESTS, opened: [], done: [] } } };
    });
    renderPage("/member/notebooks/requests");
    expect(await screen.findByTestId("notebook-requests-empty")).toBeInTheDocument();
    const details = screen.getByTestId("notebook-request-new");
    fireEvent.click(within(details).getByText("Demander un sujet"));
    const form = within(screen.getByTestId("notebook-request-form"));
    fireEvent.change(form.getByRole("textbox", { name: "Le sujet" }), { target: { value: "Les haies fruitières" } });
    fireEvent.click(form.getByRole("button", { name: "Demander ce sujet" }));
    expect(await screen.findByTestId("notebook-request-sent")).toHaveTextContent("Ta demande est posée.");
    expect(details).not.toHaveAttribute("open");
    expect(calls.find((a) => a.method === "POST")?.body).toMatchObject({ hub_id: 1, title: "Les haies fruitières" });
  });
});

const workshopCard = (c: Partial<WorkshopCard>): WorkshopCard => ({
  id: 20, title: "Les haies", step: "topic_proposed", state: "Sujet à valider", propose: "Proposé par Inès Lambert le 2 octobre 2026",
  author: { email: "ines@exemple.org", phone: "+32 470 00 00 00" }, description_html: "<p>Planter.</p>", manuscrit: null,
  last_word: null, gestures: ["approve_topic", "decline"], waiting: null, ...c,
});

const WORKSHOP: Workshop = {
  groups: {
    review: [workshopCard({})],
    design: [workshopCard({ id: 21, title: "Les mares", step: "in_design", state: "En mise en forme", gestures: ["publish"] })],
    author: [workshopCard({ id: 22, title: "Les champignons", step: "topic_approved", state: "Sujet validé, en écriture", gestures: [], waiting: "L'auteur écrit son carnet : son document arrivera ici." })],
  },
  issues: [{ id: 7, title: "La greffe", step: "published", state: "En ligne", online: true }],
};

describe("Atelier des carnets", () => {
  it("les trois groupes, les coordonnées de l'auteur ; valider le sujet avec un mot", async () => {
    const after: Workshop = { ...WORKSHOP, groups: { ...WORKSHOP.groups, review: [], author: [...WORKSHOP.groups.author, workshopCard({ step: "topic_approved", gestures: [] })] } };
    const calls = stub((url, method) => {
      if (url.endsWith("/my/notebooks/workshop/20/approve_topic") && method === "PATCH")
        return { status: 200, body: { workshop: after, message: "Sujet validé : l'auteur est prévenu." } };
      if (url.endsWith("/my/notebooks/workshop")) return { status: 200, body: { workshop: WORKSHOP } };
      if (url.endsWith("/my/notebooks")) return { status: 200, body: { notebooks: NOTEBOOKS } };
    });
    renderPage("/member/notebooks/workshop");
    await waitFocus("heading", { level: 1, name: "Atelier des carnets" });
    expect(await screen.findByRole("heading", { level: 2, name: "À relire · 1" })).toBeInTheDocument();
    const hedges = within(screen.getByTestId("workshop-group-review")).getByTestId("workshop-item");
    expect(within(hedges).getByRole("link", { name: "ines@exemple.org" })).toHaveAttribute("href", "mailto:ines@exemple.org");
    expect(within(hedges).getByRole("link", { name: "+32 470 00 00 00" })).toHaveAttribute("href", "tel:+32470000000");
    expect(within(screen.getByTestId("workshop-group-author")).getByText("L'auteur écrit son carnet : son document arrivera ici.")).toBeInTheDocument();
    expect(within(screen.getByTestId("workshop-done")).getByRole("link", { name: /Lire\s*« La greffe »/ })).toHaveAttribute("href", "/member/notebooks/7");

    fireEvent.change(within(hedges).getByRole("textbox", { name: "Un mot pour l'auteur, envoyé par email" }), { target: { value: "Belle idée." } });
    fireEvent.click(within(hedges).getByRole("button", { name: /^Valider le sujet/ }));
    const done = await screen.findByTestId("workshop-done-message");
    expect(done).toHaveTextContent("Sujet validé : l'auteur est prévenu.");
    await waitFor(() => expect(done).toHaveFocus());
    expect(calls.find((a) => a.method === "PATCH")?.body).toEqual({ note: "Belle idée." });
  });

  it("publier : sans PDF le champ le dit ; décliner se confirme dans la page", async () => {
    const calls = stub((url, method) => {
      if (url.endsWith("/my/notebooks/workshop/21/publish") && method === "PATCH")
        return { status: 422, body: { error: { code: "pdf_required", message: "Dépose le carnet mis en forme (PDF) pour le publier.", field: "pdf" } } };
      if (url.endsWith("/my/notebooks/workshop/20/decline") && method === "PATCH")
        return { status: 200, body: { workshop: { ...WORKSHOP, groups: { ...WORKSHOP.groups, review: [] } }, message: "Proposition déclinée : l'auteur est prévenu." } };
      if (url.endsWith("/my/notebooks/workshop")) return { status: 200, body: { workshop: WORKSHOP } };
    });
    renderPage("/member/notebooks/workshop");
    const ponds = within(await screen.findByTestId("workshop-publish"));
    fireEvent.click(ponds.getByRole("button", { name: /^Publier le carnet/ }));
    fireEvent.click(ponds.getByRole("button", { name: "Publier le carnet" }));
    const pdf = ponds.getByLabelText("Le carnet mis en forme (PDF)");
    await waitFor(() => expect(pdf).toHaveFocus());
    expect(pdf).toHaveAccessibleDescription(/Dépose le carnet mis en forme \(PDF\) pour le publier\./);

    const hedges = within(within(screen.getByTestId("workshop-group-review")).getByTestId("workshop-item"));
    fireEvent.click(hedges.getByRole("button", { name: /^Décliner\s*« Les haies »/ }));
    expect(hedges.getByText("Décliner cette proposition ? L'auteur reçoit ton mot par email.")).toBeInTheDocument();
    fireEvent.click(hedges.getByRole("button", { name: "Décliner" }));
    const done = await screen.findByTestId("workshop-done-message");
    expect(done).toHaveTextContent("Proposition déclinée");
    await waitFor(() => expect(done).toHaveFocus());
    expect(calls.filter((a) => a.method === "PATCH").map((a) => a.url)).toEqual([
      "/api/v1/my/notebooks/workshop/21/publish",
      "/api/v1/my/notebooks/workshop/20/decline",
    ]);
  });

  it("publier avec un PDF : l'envoi se réserve pour l'usage « notebook_pdf », ouvert à la session du portail", async () => {
    const after: Workshop = { ...WORKSHOP, groups: { ...WORKSHOP.groups, design: [] } };
    const calls = stub((url, method) => {
      if (url.endsWith("/my/notebooks/workshop/21/publish") && method === "PATCH") return { status: 200, body: { workshop: after, message: "Carnet publié." } };
      if (url.endsWith("/my/notebooks/workshop")) return { status: 200, body: { workshop: WORKSHOP } };
      if (url.endsWith("/my/notebooks")) return { status: 200, body: { notebooks: NOTEBOOKS } };
    });
    renderPage("/member/notebooks/workshop");
    const ponds = within(await screen.findByTestId("workshop-publish"));
    const file = new File(["%PDF-1.4"], "mares.pdf", { type: "application/pdf" });
    fireEvent.change(ponds.getByLabelText("Le carnet mis en forme (PDF)"), { target: { files: [file] } });
    fireEvent.click(ponds.getByRole("button", { name: /^Publier le carnet/ }));
    fireEvent.click(ponds.getByRole("button", { name: "Publier le carnet" }));
    await waitFor(() => expect(calls.some((a) => a.method === "PATCH" && a.url.endsWith("/workshop/21/publish"))).toBe(true));
    expect(sendFile).toHaveBeenCalledWith(file, expect.objectContaining({ hubId: null, usage: "notebook_pdf" }));
    expect(calls.find((a) => a.method === "PATCH")?.body).toEqual({ pdf: "signed-mares.pdf" });
  });

  it("arrivé par « Ouvrir l'atelier » (#notebook-21) : la carte se montre une fois les données là", async () => {
    const seen: string[] = [];
    const before = Element.prototype.scrollIntoView;
    Element.prototype.scrollIntoView = function (this: Element) {
      seen.push(this.id);
    };
    try {
      stub((url) => (url.endsWith("/my/notebooks/workshop") ? { status: 200, body: { workshop: WORKSHOP } } : undefined));
      renderPage("/member/notebooks/workshop#notebook-21");
      await screen.findByTestId("workshop-publish");
      await waitFor(() => expect(seen).toContain("notebook-21"));
    } finally {
      Element.prototype.scrollIntoView = before;
    }
  });

  it("hors de l'équipe éditoriale : l'atelier le dit", async () => {
    stub((url) => (url.endsWith("/my/notebooks/workshop") ? { status: 403, body: { error: { code: "not_in_team" } } } : undefined));
    renderPage("/member/notebooks/workshop");
    expect(await screen.findByTestId("notebooks-hors-equipe")).toHaveTextContent("réservé à l'équipe éditoriale");
  });
});
