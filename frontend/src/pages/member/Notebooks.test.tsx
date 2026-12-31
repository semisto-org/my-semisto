import { QueryClientProvider } from "@tanstack/react-query";
import { act, cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { NotebooksPage, Reader } from "../../api/notebooks";
import { waitFocus } from "../../test/waitFor";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

// L'envoi direct (PUT des octets) n'a pas de serveur dans jsdom : le signed_id suffit.
vi.mock("../../api/directUpload", async (original) => ({
  ...(await original<typeof import("../../api/directUpload")>()),
  sendFile: vi.fn((file: File, { progress }: { progress?: (f: number) => void }) => {
    progress?.(0.5);
    return Promise.resolve(`signed-${file.name}`);
  }),
}));

// PDF.js n'a rien à dessiner dans jsdom : la liseuse est éprouvée par la sonde Playwright.
const pdf = vi.hoisted(() => ({ open_action: () => new Promise<never>(() => {}) as Promise<unknown> }));
vi.mock("../../../../vendor/javascript/pdfjs.js", () => ({
  GlobalWorkerOptions: { workerSrc: "" },
  getDocument: () => ({ promise: pdf.open_action() }),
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

const NOTEBOOKS: NotebooksPage = {
  manage: false,
  workshop: null,
  open_requests: 2,
  hubs: [{ id: 1, name: "Semisto Wallonie" }],
  notebooks: [
    {
      id: 7,
      title: "La greffe pas à pas",
      authors: "Par Patrick Essai",
      online: "En ligne depuis le 23 octobre 2026",
      description_html: "<p>Au printemps.</p>",
      cover: "/my/notebooks/7/cover",
    },
    { id: 8, title: "Creuser une mare", authors: null, online: "En ligne depuis le 24 octobre 2026", description_html: "", cover: null },
  ],
  proposals: [
    {
      id: 9,
      title: "Les champignons",
      step: "changes_requested",
      state: "À retravailler (le 24 octobre 2026) : lis le mot du comité, puis envoie une nouvelle version.",
      steps: ["Sujet", "Document", "Mise en forme", "En ligne"],
      reached: 1,
      word: "Ajoute des photos.",
      remove: true,
      sending: { button: "Envoyer une nouvelle version", help: "PDF, Word (.doc, .docx), 100 Mo maximum.", accept: ".pdf,.docx" },
    },
  ],
};

const reader = (thanks: Reader["thanks"]): Reader => ({ ...NOTEBOOKS.notebooks[0]!, document_url: "/my/notebooks/7/read", thanks: thanks });

type Answer = { status: number; body: unknown };

function stub(routes: Record<string, Answer | (() => Answer)>) {
  const calls: { url: string; method: string }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      calls.push({ url, method: init?.method ?? "GET" });
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      const key = Object.keys(routes).find((k) => url.endsWith(k));
      if (!key) return Promise.resolve(new Response("{}", { status: 404 }));
      const r = routes[key]!;
      const { status, body } = typeof r === "function" ? r() : r;
      return Promise.resolve(new Response(JSON.stringify(body), { status }));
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

describe("Carnets de l'Espace Membre", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la liste : en-tête et ses liens, les carnets, mes propositions ; le titre prend le focus", async () => {
    stub({ "/my/notebooks": { status: 200, body: { notebooks: structuredClone(NOTEBOOKS) } } });
    renderPage("/member/notebooks");
    await waitFocus("heading", { level: 1, name: "Carnets" });
    const actions = within(screen.getByTestId("notebooks-actions"));
    expect(actions.queryByText("Gérer les carnets")).toBeNull();
    expect(actions.getByRole("link", { name: "Proposer un carnet" }).getAttribute("href")).toBe("/member/notebooks/propose");
    expect(actions.getByRole("link", { name: /Sujets demandés/ }).getAttribute("href")).toBe("/member/notebooks/requests");
    expect(actions.getByRole("link", { name: /Sujets demandés/ }).textContent).toBe("Sujets demandés2 ouverts");
    expect(screen.getByTestId("notebooks-count").textContent).toBe("2 carnets");

    const [registry, pond] = screen.getAllByTestId("notebook-card");
    expect(within(registry!).getByRole("link", { name: "La greffe pas à pas" }).getAttribute("href")).toBe("/member/notebooks/7");
    expect(
      within(registry!)
        .getByRole("link", { name: /^Lire\s*« La greffe pas à pas »$/ })
        .getAttribute("href"),
    ).toBe("/member/notebooks/7");
    expect(within(registry!).getByTestId("notebook-cover-image").getAttribute("src")).toBe("/my/notebooks/7/cover");
    expect(within(registry!).getByTestId("notebook-authors").textContent).toBe("Par Patrick Essai");
    expect(within(registry!).getByTestId("notebook-description").textContent).toBe("Au printemps.");
    expect(within(pond!).queryByTestId("notebook-cover-image")).toBeNull();
    expect(within(pond!).queryByTestId("notebook-authors")).toBeNull();

    const p = within(screen.getByTestId("my-proposal"));
    expect(p.getByTestId("my-proposal-note").textContent).toBe("Le mot du comité : « Ajoute des photos. »");
    expect(p.getByTestId("my-proposal-steps").querySelector("[aria-current=step]")?.textContent).toBe("Document·");
    expect(p.getByLabelText(/^Mon document\s*pour « Les champignons »$/)).toHaveAttribute("accept", ".pdf,.docx");
    expect(p.getByRole("button", { name: "Envoyer une nouvelle version" })).toBeInTheDocument();
    expect(p.getByRole("button", { name: /^Retirer\s*la proposition « Les champignons »$/ })).toBeInTheDocument();
  });

  it("envoyer mon document : sans fichier, le champ le dit ; envoyé, la phrase de la v1 et l'étape suivante", async () => {
    const after = structuredClone(NOTEBOOKS);
    after.proposals[0] = { ...after.proposals[0]!, step: "manuscript_submitted", state: "Version 2 envoyée le 25 octobre 2026 · en relecture." };
    const calls = stub({
      "/my/notebooks/proposals/9/manuscript": { status: 200, body: { notebooks: after, message: "Document envoyé : le comité de relecture est prévenu." } },
      "/my/notebooks": { status: 200, body: { notebooks: structuredClone(NOTEBOOKS) } },
    });
    renderPage("/member/notebooks");
    const p = within(await screen.findByTestId("my-proposal"));
    const field = p.getByLabelText(/^Mon document/);
    fireEvent.click(p.getByRole("button", { name: "Envoyer une nouvelle version" }));
    await waitFor(() => expect(field).toHaveFocus());
    expect(field).toHaveAttribute("aria-invalid", "true");
    expect(field).toHaveAccessibleDescription(/Choisis d'abord le fichier de ton document\./);

    fireEvent.change(field, { target: { files: [new File(["x"], "champignons-v2.docx")] } });
    fireEvent.click(p.getByRole("button", { name: "Envoyer une nouvelle version" }));
    expect(await p.findByTestId("my-proposal-manuscript-sent")).toHaveTextContent("Document envoyé : le comité de relecture est prévenu.");
    expect(p.getByTestId("my-proposal-state")).toHaveTextContent("Version 2 envoyée le 25 octobre 2026");
    expect(calls.find((a) => a.method === "PATCH")?.url).toBe("/api/v1/my/notebooks/proposals/9/manuscript");
    await waitFor(() => expect(screen.getByTestId("notebooks-announce")).toHaveTextContent("Document envoyé"));
  });

  it("retirer ma proposition : confirmée dans la page, elle part et le focus revient au titre", async () => {
    const calls = stub({
      "/my/notebooks/proposals/9": { status: 200, body: { notebooks: { ...structuredClone(NOTEBOOKS), proposals: [] }, message: "Proposition retirée." } },
      "/my/notebooks": { status: 200, body: { notebooks: structuredClone(NOTEBOOKS) } },
    });
    renderPage("/member/notebooks");
    const p = within(await screen.findByTestId("my-proposal"));
    fireEvent.click(p.getByRole("button", { name: /^Retirer\s*la proposition/ }));
    const confirm = p.getByRole("button", { name: "Retirer ma proposition" });
    await waitFor(() => expect(confirm).toHaveFocus());
    fireEvent.click(p.getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(p.getByRole("button", { name: /^Retirer\s*la proposition/ })).toHaveFocus());
    expect(calls.some((a) => a.method === "DELETE")).toBe(false);

    fireEvent.click(p.getByRole("button", { name: /^Retirer\s*la proposition/ }));
    fireEvent.click(p.getByRole("button", { name: "Retirer ma proposition" }));
    await waitFor(() => expect(screen.queryByTestId("my-proposal")).toBeNull());
    await waitFor(() => expect(screen.getByRole("heading", { level: 1, name: "Carnets" })).toHaveFocus());
    expect(calls.find((a) => a.method === "DELETE")?.url).toBe("/api/v1/my/notebooks/proposals/9");
    await waitFor(() => expect(screen.getByTestId("notebooks-announce")).toHaveTextContent("Proposition retirée."));
  });

  it("un titre d'un seul long mot passe à la ligne au lieu de déborder", async () => {
    const long = "Agroforesterietransfrontalièreetsylvopastoralismedesforêtscomestibles";
    stub({ "/my/notebooks": { status: 200, body: { notebooks: { ...NOTEBOOKS, notebooks: [{ ...NOTEBOOKS.notebooks[1]!, title: long }], proposals: [] } } } });
    renderPage("/member/notebooks");
    const link = await screen.findByRole("link", { name: long });
    expect(link.className).toContain("min-w-0");
    expect(link.className).toContain("max-w-full");
    expect(link.firstElementChild?.className).toContain("[overflow-wrap:anywhere]");
    expect(screen.getByTestId("notebook-title").className).toContain("[overflow-wrap:anywhere]");
  });

  it("aucun carnet en ligne : la liste le dit ; un admin voit « Gérer les carnets »", async () => {
    stub({ "/my/notebooks": { status: 200, body: { notebooks: { ...NOTEBOOKS, manage: true, workshop: 3, notebooks: [], proposals: [] } } } });
    renderPage("/member/notebooks");
    expect((await screen.findByTestId("notebooks-empty")).textContent).toContain("Aucun carnet n'est encore en ligne");
    expect(screen.getByRole("link", { name: "Gérer les carnets" }).getAttribute("href")).toBe("/hub/settings/notebooks");
    expect(screen.getByTestId("notebooks-workshop").textContent).toBe("Atelier des carnets3 en attente");
    expect(screen.queryByTestId("my-proposals")).toBeNull();
  });

  it("réservé aux membres de l'association", async () => {
    stub({ "/my/notebooks": { status: 403, body: { error: { code: "not_a_member" } } } });
    renderPage("/member/notebooks");
    expect((await screen.findByTestId("notebooks-reserve")).textContent).toContain("réservés aux membres de l'association");
  });

  it("un échec garde « Réessayer » monté pendant le nouvel essai, et le focus dessus", async () => {
    let relacher: () => void = () => {};
    let attempts = 0;
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation(async (url: string) => {
        if (url.endsWith("/me")) return new Response(JSON.stringify(ME), { status: 200 });
        const tableOfContents = answerEmptyTableOfContents(url);
        if (tableOfContents) return tableOfContents;
        attempts += 1;
        if (attempts > 1) await new Promise<void>((r) => (relacher = r));
        return new Response(JSON.stringify({ error: { code: "boom" } }), { status: 422 });
      }),
    );
    renderPage("/member/notebooks");
    const button = await screen.findByRole("button", { name: "Réessayer" });
    button.focus();
    fireEvent.click(button);
    // Pendant l'essai : le même bouton, occupé, garde le focus ; pas de « Chargement ».
    await waitFor(() => expect(button.getAttribute("aria-disabled")).toBe("true"));
    expect(button.textContent).toBe("Nouvel essai…");
    expect(document.activeElement).toBe(button);
    expect(screen.queryByText("Chargement des carnets…")).toBeNull();
    await act(async () => relacher());
    await waitFor(() => expect(button.getAttribute("aria-disabled")).toBeNull());
    expect(button.isConnected).toBe(true);
    expect(document.activeElement).toBe(button);
    expect(screen.getByRole("alert").textContent).toContain("Impossible de charger les carnets.");
  });

  it("la liseuse : titre, retour, pied « Remercier » ; le merci part après confirmation", async () => {
    let thanks: Reader["thanks"] = {
      state: "ouvert",
      account: null,
      invitee: "Ce carnet t'a été utile ?",
      button: "Remercier Patrick",
      confirm: "Envoyer 0,1 Semos à Patrick pour ce carnet ?",
      help: "0,1 Semos de ton portefeuille, partagés entre les auteurs. Une fois par carnet.",
    };
    const calls = stub({
      "/my/notebooks/7/thank": () => {
        thanks = { state: "fait", account: "1 merci reçu", text: "Tu as remercié Patrick (0,1 Semos). Merci !" };
        return { status: 200, body: { notebook: reader(thanks), message: "Merci envoyé : les auteurs reçoivent tes Semos." } };
      },
      "/my/notebooks/7": () => ({ status: 200, body: { notebook: reader(thanks) } }),
    });
    renderPage("/member/notebooks/7");
    await waitFocus("heading", { level: 1, name: "La greffe pas à pas" });
    expect(screen.getByRole("link", { name: "Carnets" }).getAttribute("href")).toBe("/member/notebooks");
    expect(screen.getByTestId("notebook-reader-status").textContent).toBe("Ouverture du carnet…");

    fireEvent.click(screen.getByRole("button", { name: "Remercier Patrick" }));
    const confirmation = within(screen.getByTestId("notebook-thank-confirm"));
    expect(confirmation.getByText("Envoyer 0,1 Semos à Patrick pour ce carnet ?")).toBeTruthy();
    expect(calls.some((a) => a.method === "POST")).toBe(false);
    fireEvent.click(confirmation.getByRole("button", { name: "Envoyer les Semos" }));

    await waitFor(() => expect(document.activeElement).toBe(screen.getByTestId("notebook-thanked")));
    expect(screen.getByTestId("notebook-thanked").textContent).toBe("Tu as remercié Patrick (0,1 Semos). Merci !");
    expect(screen.getByTestId("notebook-thank-status").textContent).toBe("Merci envoyé : les auteurs reçoivent tes Semos.");
    expect(screen.getByTestId("notebook-thanks-count").textContent).toBe("1 merci reçu");
    expect(calls.filter((a) => a.method === "POST").map((a) => a.url)).toEqual(["/api/v1/my/notebooks/7/thank"]);
  });

  it("la liseuse : sans portefeuille, le pied mène aux Semos ; un refus du serveur se dit", async () => {
    stub({
      "/my/notebooks/7": {
        status: 200,
        body: {
          notebook: reader({
            state: "sans_portefeuille",
            account: null,
            text: "Pour remercier Patrick en Semos, active d'abord ton portefeuille.",
            wallet_card: "Mon portefeuille Semos",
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
          notebook: reader({
            state: "ouvert",
            account: null,
            invitee: "Ce carnet t'a été utile ?",
            button: "Remercier Patrick",
            confirm: "Envoyer ?",
            help: "…",
          }),
        },
      },
    });
    renderPage("/member/notebooks/7");
    fireEvent.click(await screen.findByRole("button", { name: "Remercier Patrick" }));
    fireEvent.click(screen.getByRole("button", { name: "Envoyer les Semos" }));
    expect((await screen.findByTestId("notebook-thank-error")).textContent).toBe("Tu as déjà remercié les auteurs de ce carnet.");
  });

  it("la liseuse de son propre carnet n'a pas de pied « Remercier »", async () => {
    stub({ "/my/notebooks/7": { status: 200, body: { notebook: reader({ state: "sans_auteur", account: null }) } } });
    renderPage("/member/notebooks/7");
    await waitFocus("heading", { level: 1, name: "La greffe pas à pas" });
    expect(screen.queryByTestId("notebook-thanks")).toBeNull();
  });

  it("un PDF qui ne s'ouvre pas : « Réessayer » reste monté et garde le focus, puis le focus va aux pages", async () => {
    let issue: { failed: boolean; relacher: () => void } = { failed: true, relacher: () => {} };
    let attempts = 0;
    pdf.open_action = () => {
      attempts += 1;
      if (attempts === 1) return Promise.reject(new Error("réseau"));
      return new Promise((ok, ko) => {
        issue.relacher = () => (issue.failed ? ko(new Error("réseau")) : ok({ numPages: 0, getPage: async () => ({}), destroy: async () => {} }));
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
    stub({ "/my/notebooks/7": { status: 200, body: { notebook: reader({ state: "sans_auteur", account: null }) } } });
    renderPage("/member/notebooks/7");
    const button = await screen.findByTestId("notebook-reader-retry");
    const first = screen.getByRole("alert");
    button.focus();

    // Nouvel essai qui échoue encore : le même bouton, occupé, puis libre ; le focus y reste ; l'alerte est redite.
    fireEvent.click(button);
    await waitFor(() => expect(button.getAttribute("aria-disabled")).toBe("true"));
    expect(button.textContent).toBe("Nouvel essai…");
    expect(document.activeElement).toBe(button);
    await act(async () => issue.relacher());
    await waitFor(() => expect(button.getAttribute("aria-disabled")).toBeNull());
    expect(button.isConnected).toBe(true);
    expect(document.activeElement).toBe(button);
    expect(screen.getByRole("alert")).not.toBe(first);
    expect(screen.getByRole("alert").textContent).toContain("Le carnet n'a pas pu s'ouvrir.");

    // Puis réussi : le bouton s'en va, le focus va au groupe des pages.
    issue = { failed: false, relacher: () => {} };
    fireEvent.click(button);
    await waitFor(() => expect(button.getAttribute("aria-disabled")).toBe("true"));
    await act(async () => issue.relacher());
    await waitFor(() => expect(screen.queryByTestId("notebook-reader-retry")).toBeNull());
    const group = screen.getByRole("group", { name: "Pages du carnet" });
    await waitFor(() => expect(document.activeElement).toBe(group));
    expect(group.getAttribute("tabindex")).toBe("0");
    expect(screen.getByRole("button", { name: "Agrandir les pages" })).toBeTruthy();
    expect(attempts).toBe(3);
    pdf.open_action = () => new Promise<never>(() => {});
  });

  it("un carnet hors de portée répond « introuvable »", async () => {
    stub({ "/my/notebooks/99": { status: 404, body: { error: { code: "not_found" } } } });
    renderPage("/member/notebooks/99");
    await waitFocus("heading", { level: 1, name: "Carnet introuvable" });
    expect(screen.getByTestId("notebook-introuvable").textContent).toContain("pas (ou plus) en ligne");
  });
});
