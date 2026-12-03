import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Notebook, NotebookRequestsSettings, NotebooksSettings, NotebookTeamSettings } from "../../api/hubReglages";
import { repondreSommaireVide } from "../../test/sommaireVide";

// The carnets in hub settings (C8, part B): the carnets, the editorial team,
// the topic requests. Fictional people, fictional hub.

vi.mock("../../api/envoiDirect", () => ({ TAILLE_MAX: 100 * 1024 * 1024, envoyerFichier: vi.fn(() => Promise.resolve("signed-pdf")) }));

const me = (role: string) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role, default: true }],
    grants: [],
  },
});

const FRAME = {
  hub: { id: 1, nom: "Semisto Wallonie" },
  navigation: [
    {
      cle: "notebooks",
      libelle: "Carnets",
      entrees: [
        { cle: "notebooks", libelle: "Carnets", url: "/app/hub/reglages/notebooks" },
        { cle: "notebook_team", libelle: "Équipe éditoriale", url: "/app/hub/reglages/notebook-team" },
        { cle: "notebook_requests", libelle: "Sujets demandés", url: "/app/hub/reglages/notebook-requests" },
      ],
    },
  ],
};

const CANDIDATES = [
  { id: 3, name: "Jeanne Dupont", email: "jeanne@exemple.org" },
  { id: 4, name: "Éloi Martin", email: "eloi@exemple.org" },
  { id: 5, name: "Inès Lambert", email: "ines@exemple.org" },
];

const nb = (id: number, title: string, extra: Partial<Notebook> = {}): Notebook => ({
  id, title, description: "<p>Greffer.</p>", description_text: "Greffer.", published: false, state_label: "Brouillon",
  author_ids: [3, 4], authors_label: "Par Jeanne Dupont et Éloi Martin", proposed_label: null,
  pdf: { filename: "greffe.pdf", byte_size: 1200000, size_label: "1,14 Mo", download_url: "/rails/active_storage/blobs/x/greffe.pdf" },
  ...extra,
});

const NOTEBOOKS: NotebooksSettings = {
  ...FRAME,
  candidates: CANDIDATES,
  open_requests: 2,
  proposals: [nb(20, "Les haies", { proposed_label: "Proposé par Inès Lambert le 2 octobre 2026", stage_label: "Document à relire", workshop_url: "/my/notebooks/workshop#carnet-20", pdf: null })],
  carnets: [
    nb(10, "Les mares"),
    nb(11, "La greffe", { published: true, state_label: "En ligne depuis le 1 octobre 2026", stats_label: "2 lecteurs · 3 ouvertures · dernière le 20 oct. 14:02" }),
  ],
  declined: [nb(30, "Les ronces", { proposed_label: "Proposé par Éloi Martin le 1 septembre 2026", decline_note: "Déjà couvert." })],
};

type Call = { url: string; method: string; body?: unknown };
type Replies<E> = Record<string, [unknown, number, ((e: E) => void)?]>;

function stub<E>(screenPath: string, key: string, state: E, { role = "admin", replies = {} as Replies<E> } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      calls.push({ url, method, body: init?.body ? JSON.parse(String(init.body)) : undefined });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(s === 204 ? null : JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(role));
      const summary = repondreSommaireVide(url);
      if (summary) return summary;
      const r = replies[`${method} ${url}`];
      if (r) {
        if (r[1] < 300) r[2]?.(state);
        return ok(r[0], r[1]);
      }
      if (url === `/api/v1/my/hub/reglages/${screenPath}`) return ok({ [key]: state });
      return ok({});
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
}

// An immediate requestAnimationFrame: only a post-commit effect finds a
// target that the next render brings.
const immediateFrames = () => vi.stubGlobal("requestAnimationFrame", (f: FrameRequestCallback) => (f(0), 0));
const announcement = () => screen.getAllByRole("status").find((n) => n.className.includes("empty:sr-only"))!;
const item = (name: string | RegExp) => screen.getByRole("listitem", { name });

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Hub settings: Carnets", () => {
  it("a member who is not admin sees the reserved access", async () => {
    stub("notebooks", "hub_reglages_notebooks", structuredClone(NOTEBOOKS), { role: "member" });
    renderPage("/hub/reglages/notebooks");
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
  });

  it("proposals with their stage and workshop, carnets with their state, authors, PDF and readers", async () => {
    const calls = stub("notebooks", "hub_reglages_notebooks", structuredClone(NOTEBOOKS), {
      replies: {
        "GET /api/v1/hub_settings/notebooks/11": [{ carnet: { readers: [{ member_id: 3, name: "Jeanne Dupont", opens: 2, last_read_at: "2026-10-20T14:02:00Z" }] } }, 200],
      },
    });
    renderPage("/hub/reglages/notebooks");
    await screen.findByRole("heading", { level: 3, name: "Les haies" });
    expect(screen.getByRole("link", { name: "Sujets demandés (2)" })).toBeInTheDocument();
    const haies = item("Les haies");
    expect(haies).toHaveTextContent("Document à relire");
    expect(within(haies).getByRole("link", { name: "Ouvrir l'atelier pour Les haies" })).toHaveAttribute("href", "/my/notebooks/workshop#carnet-20");
    const greffe = item("La greffe");
    expect(greffe).toHaveTextContent("En ligne depuis le 1 octobre 2026");
    expect(greffe).toHaveTextContent("Par Jeanne Dupont et Éloi Martin");
    expect(within(greffe).getByRole("link", { name: /greffe\.pdf/ })).toHaveTextContent("(1,14 Mo)");
    const toggle = within(greffe).getByRole("button", { name: "Voir les lecteurs" });
    fireEvent.click(toggle);
    expect(toggle).toHaveAttribute("aria-expanded", "true");
    const readers = await within(greffe).findByRole("list", { name: "Lecteurs de « La greffe »" });
    expect(within(readers).getByRole("listitem")).toHaveTextContent(/^Jeanne Dupont2 ouvertures · dernière le 20 oct\. 2026/);
    expect(calls.some((c) => c.url === "/api/v1/hub_settings/notebooks/11")).toBe(true);
  });

  it("put a draft online: the focus stays on its button, now « Retirer »", async () => {
    immediateFrames();
    stub("notebooks", "hub_reglages_notebooks", structuredClone(NOTEBOOKS), {
      replies: {
        "PATCH /api/v1/hub_settings/notebooks/10/publish": [{}, 200, (s) => Object.assign(s.carnets[0]!, { published: true, state_label: "En ligne depuis le 3 décembre 2026", stats_label: "Pas encore lu." })],
      },
    });
    renderPage("/hub/reglages/notebooks");
    await screen.findByRole("heading", { level: 3, name: "Les mares" });
    fireEvent.click(screen.getByRole("button", { name: "Mettre en ligne Les mares" }));
    await waitFor(() => expect(screen.getByRole("button", { name: "Retirer Les mares" })).toHaveFocus());
    expect(announcement()).toHaveTextContent("Carnet en ligne : les membres le trouvent dans My Semisto.");
  });

  it("a refused publication says the model's reason in an alert that takes the focus", async () => {
    stub("notebooks", "hub_reglages_notebooks", structuredClone(NOTEBOOKS), {
      replies: { "PATCH /api/v1/hub_settings/notebooks/10/publish": [{ error: { code: "invalid", messages: ["Fichier PDF doit être rempli(e)"] } }, 422] },
    });
    renderPage("/hub/reglages/notebooks");
    await screen.findByRole("heading", { level: 3, name: "Les mares" });
    fireEvent.click(screen.getByRole("button", { name: "Mettre en ligne Les mares" }));
    const alert = await within(item("Les mares")).findByRole("alert");
    expect(alert).toHaveTextContent("Rien n'a changé : Fichier PDF doit être rempli(e)");
    await waitFor(() => expect(alert).toHaveFocus());
  });

  it("delete is confirmed, then the next carnet takes the focus", async () => {
    immediateFrames();
    const calls = stub("notebooks", "hub_reglages_notebooks", structuredClone(NOTEBOOKS), {
      replies: { "DELETE /api/v1/hub_settings/notebooks/10": [{}, 204, (s) => s.carnets.splice(0, 1)] },
    });
    renderPage("/hub/reglages/notebooks");
    await screen.findByRole("heading", { level: 3, name: "Les mares" });
    fireEvent.click(screen.getByRole("button", { name: "Supprimer Les mares" }));
    await waitFor(() => expect(screen.getByText(/son PDF et ses statistiques de lecture/)).toHaveFocus());
    expect(calls.some((c) => c.method === "DELETE")).toBe(false);
    fireEvent.click(screen.getByRole("button", { name: "Supprimer le carnet" }));
    await waitFor(() => expect(screen.getByRole("heading", { level: 3, name: "La greffe" })).toHaveFocus());
    expect(announcement()).toHaveTextContent("Carnet « Les mares » supprimé.");
  });

  it("edit: reorder and remove authors, add one, save; the focus comes back on « Modifier »", async () => {
    immediateFrames();
    const calls = stub("notebooks", "hub_reglages_notebooks", structuredClone(NOTEBOOKS), {
      replies: { "PATCH /api/v1/hub_settings/notebooks/10": [{}, 200, (s) => Object.assign(s.carnets[0]!, { title: "Les mares vivantes" })] },
    });
    renderPage("/hub/reglages/notebooks");
    await screen.findByRole("heading", { level: 3, name: "Les mares" });
    fireEvent.click(screen.getByRole("button", { name: "Modifier Les mares" }));
    const form = screen.getByRole("form", { name: "Modifier Les mares" });
    const title = within(form).getByLabelText("Titre");
    await waitFor(() => expect(title).toHaveFocus());
    fireEvent.change(title, { target: { value: "Les mares vivantes" } });

    const authors = within(form).getByRole("group", { name: "Auteurs" });
    fireEvent.click(within(authors).getByRole("button", { name: "Descendre Jeanne Dupont" }));
    // At the bottom, its « down » no longer moves: the focus goes to « up ».
    await waitFor(() => expect(within(authors).getByRole("button", { name: "Monter Jeanne Dupont" })).toHaveFocus());
    const said = () => within(authors).getByRole("status");
    expect(said()).toHaveTextContent("Jeanne Dupont passe 2e auteur.");
    expect(within(authors).getAllByRole("listitem").map((l) => l.textContent?.split("↑")[0])).toEqual(["1. Éloi Martin", "2. Jeanne Dupont"]);
    fireEvent.click(within(authors).getByRole("button", { name: "Retirer Éloi Martin des auteurs" }));
    await waitFor(() => expect(within(authors).getByRole("button", { name: "Retirer Jeanne Dupont des auteurs" })).toHaveFocus());
    expect(said()).toHaveTextContent("Éloi Martin retiré·e des auteurs.");
    const add = within(authors).getByRole("combobox", { name: "Ajouter un auteur" });
    fireEvent.change(add, { target: { value: "ines" } });
    fireEvent.click(within(authors).getByRole("option", { name: /Inès Lambert/ }));
    expect(said()).toHaveTextContent("Inès Lambert ajouté·e, 2e auteur.");

    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(screen.getByRole("button", { name: "Modifier Les mares vivantes" })).toHaveFocus());
    const body = calls.find((c) => c.method === "PATCH")?.body as { carnet: Record<string, unknown> };
    expect(body.carnet).toMatchObject({ title: "Les mares vivantes", author_ids: [3, 5] });
    expect(body.carnet.description).toContain("Greffer.");
    expect(body.carnet).not.toHaveProperty("pdf");
    expect(announcement()).toHaveTextContent("Carnet enregistré.");
  });

  it("a field the server refuses gets the refusal and the focus", async () => {
    stub("notebooks", "hub_reglages_notebooks", structuredClone(NOTEBOOKS), {
      replies: { "PATCH /api/v1/hub_settings/notebooks/10": [{ error: { code: "invalid", messages: ["Titre est trop long"], fields: ["title"] } }, 422] },
    });
    renderPage("/hub/reglages/notebooks");
    await screen.findByRole("heading", { level: 3, name: "Les mares" });
    fireEvent.click(screen.getByRole("button", { name: "Modifier Les mares" }));
    const form = screen.getByRole("form", { name: "Modifier Les mares" });
    const title = within(form).getByLabelText("Titre");
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(title).toHaveAccessibleDescription("Pas enregistré : Titre est trop long"));
    expect(title).toHaveAttribute("aria-invalid", "true");
    await waitFor(() => expect(title).toHaveFocus());
  });

  it("new carnet: the PDF is required, then sent by direct upload, and the new carnet takes the focus", async () => {
    const calls = stub("notebooks", "hub_reglages_notebooks", structuredClone(NOTEBOOKS), {
      replies: { "POST /api/v1/hub_settings/notebooks": [{ carnet: { id: 12 } }, 201, (s) => s.carnets.unshift(nb(12, "Les champignons", { published: true, state_label: "En ligne depuis le 3 décembre 2026", stats_label: "Pas encore lu." }))] },
    });
    renderPage("/hub/reglages/notebooks");
    await screen.findByRole("heading", { level: 3, name: "Les mares" });
    fireEvent.click(screen.getByRole("button", { name: "+ Nouveau carnet" }));
    const form = screen.getByRole("form", { name: "Nouveau carnet" });
    fireEvent.change(within(form).getByLabelText("Titre"), { target: { value: "Les champignons" } });
    fireEvent.click(within(form).getByRole("button", { name: "Mettre en ligne" }));
    const file = within(form).getByLabelText("Fichier PDF");
    await waitFor(() => expect(file).toHaveFocus());
    expect(file).toHaveAccessibleDescription("Fichier PDF : à choisir.");

    fireEvent.change(file, { target: { files: [new File(["x"], "notes.txt", { type: "text/plain" })] } });
    fireEvent.click(within(form).getByRole("button", { name: "Mettre en ligne" }));
    await waitFor(() => expect(file).toHaveAccessibleDescription("Fichier PDF : ce fichier n'est pas un PDF."));

    fireEvent.change(file, { target: { files: [new File(["%PDF"], "champignons.pdf", { type: "application/pdf" })] } });
    fireEvent.click(within(form).getByRole("button", { name: "Mettre en ligne" }));
    await waitFor(() => expect(screen.getByRole("heading", { level: 3, name: "Les champignons" })).toHaveFocus());
    expect(calls.find((c) => c.method === "POST")?.body).toMatchObject({ carnet: { title: "Les champignons", author_ids: [], pdf: "signed-pdf", published: true } });
    expect(announcement()).toHaveTextContent("Carnet en ligne : les membres le trouvent dans My Semisto.");
  });

  it("a declined proposal put online moves to the list, and takes the focus there", async () => {
    stub("notebooks", "hub_reglages_notebooks", structuredClone(NOTEBOOKS), {
      replies: {
        "PATCH /api/v1/hub_settings/notebooks/30/publish": [{}, 200, (s) => s.carnets.push({ ...s.declined.splice(0, 1)[0]!, published: true, state_label: "En ligne depuis le 3 décembre 2026", stats_label: "Pas encore lu." })],
      },
    });
    renderPage("/hub/reglages/notebooks");
    const toggle = await screen.findByRole("button", { name: "1 proposition non retenue" });
    expect(toggle).toHaveAttribute("aria-expanded", "false");
    fireEvent.click(toggle);
    expect(item("Les ronces")).toHaveTextContent("« Déjà couvert. »");
    fireEvent.click(screen.getByRole("button", { name: "Mettre en ligne Les ronces" }));
    await waitFor(() => expect(screen.getByRole("heading", { level: 3, name: "Les ronces" })).toHaveFocus());
    expect(screen.getByRole("heading", { level: 3, name: "Les ronces" }).id).toBe("notebook-30-title");
  });
});

describe("Hub settings: Équipe éditoriale", () => {
  it("reviewers and designer from the hub's members, one save", async () => {
    const team: NotebookTeamSettings = { ...FRAME, candidates: CANDIDATES, reviewer_ids: [3], designer_ids: [] };
    const calls = stub("notebook-team", "hub_reglages_notebook_team", team, { replies: { "PATCH /api/v1/hub_settings/notebook_team": [{}, 200] } });
    renderPage("/hub/reglages/notebook-team");
    const reviewers = await screen.findByRole("group", { name: "Relecteurs" });
    const designers = screen.getByRole("group", { name: "Graphiste" });
    fireEvent.click(within(reviewers).getByRole("checkbox", { name: /Éloi Martin/ }));
    fireEvent.click(within(designers).getByRole("checkbox", { name: /Inès Lambert/ }));
    expect(within(reviewers).getByText("Retenus (2) : Jeanne Dupont, Éloi Martin.")).toBeInTheDocument();
    const save = screen.getByRole("button", { name: "Enregistrer" });
    save.focus();
    fireEvent.click(save);
    await waitFor(() => expect(announcement()).toHaveTextContent("Équipe éditoriale enregistrée."));
    expect(calls.find((c) => c.method === "PATCH")?.body).toEqual({ reviewer_ids: [3, 4], designer_ids: [5] });
    expect(save).toHaveFocus();
  });
});

describe("Hub settings: Sujets demandés", () => {
  const REQUESTS: NotebookRequestsSettings = {
    ...FRAME,
    open: [
      { id: 40, title: "Les champignons", votes: 3, votes_label: "3 votes", asked_label: "Demandé par Jeanne Dupont le 2 octobre 2026", description_text: "Lesquels planter." },
      { id: 41, title: "Les mares", votes: 1, votes_label: "1 vote", asked_label: "Demandé par un ancien membre le 1 octobre 2026", description_text: "" },
    ],
    resolved: [{ id: 42, title: "La greffe", state_label: "réalisée par « La greffe »" }],
    published_carnets: [{ id: 11, title: "La greffe" }, { id: 12, title: "Les champignons des forêts comestibles" }],
  };

  it("fulfil needs a carnet, chosen by searching; then the next request takes the focus", async () => {
    immediateFrames();
    const calls = stub("notebook-requests", "hub_reglages_notebook_requests", structuredClone(REQUESTS), {
      replies: { "PATCH /api/v1/hub_settings/notebook_requests/40/fulfill": [{}, 200, (s) => s.open.splice(0, 1)] },
    });
    renderPage("/hub/reglages/notebook-requests");
    await screen.findByRole("heading", { level: 3, name: "Les champignons" });
    expect(item("Les champignons")).toHaveTextContent("3 votes");
    const form = screen.getByRole("form", { name: "Marquer réalisée Les champignons" });
    fireEvent.click(within(form).getByRole("button", { name: "Marquer réalisée" }));
    const alert = await within(item("Les champignons")).findByRole("alert");
    expect(alert).toHaveTextContent("Choisis le carnet qui répond à la demande.");
    const chooser = within(form).getByRole("combobox", { name: "Le carnet qui répond à « Les champignons »" });
    await waitFor(() => expect(chooser).toHaveFocus());
    expect(chooser).toHaveAttribute("aria-invalid", "true");
    expect(chooser).toHaveAccessibleDescription("Choisis le carnet qui répond à la demande.");
    expect(calls.some((c) => c.method === "PATCH")).toBe(false);

    fireEvent.change(chooser, { target: { value: "comest" } });
    fireEvent.click(within(form).getByRole("option", { name: "Les champignons des forêts comestibles" }));
    fireEvent.click(within(form).getByRole("button", { name: "Marquer réalisée" }));
    await waitFor(() => expect(screen.getByRole("heading", { level: 3, name: "Les mares" })).toHaveFocus());
    expect(calls.find((c) => c.method === "PATCH")?.body).toEqual({ carnet_id: 12 });
    expect(announcement()).toHaveTextContent("Demande marquée réalisée.");
  });

  it("delete is confirmed; reopen a resolved one: it takes the focus among the open ones", async () => {
    immediateFrames();
    const calls = stub("notebook-requests", "hub_reglages_notebook_requests", structuredClone(REQUESTS), {
      replies: {
        "DELETE /api/v1/hub_settings/notebook_requests/41": [{}, 204, (s) => s.open.splice(1, 1)],
        "PATCH /api/v1/hub_settings/notebook_requests/42/reopen": [
          {}, 200,
          (s) => { s.resolved = []; s.open.push({ id: 42, title: "La greffe", votes: 0, votes_label: "0 vote", asked_label: "Demandé par Éloi Martin le 1 août 2026", description_text: "" }); },
        ],
      },
    });
    renderPage("/hub/reglages/notebook-requests");
    await screen.findByRole("heading", { level: 3, name: "Les mares" });
    fireEvent.click(screen.getByRole("button", { name: "Supprimer Les mares" }));
    await waitFor(() => expect(screen.getByText("Supprimer la demande « Les mares » et ses votes ?")).toHaveFocus());
    fireEvent.click(screen.getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(screen.getByRole("button", { name: "Supprimer Les mares" })).toHaveFocus());
    fireEvent.click(screen.getByRole("button", { name: "Supprimer Les mares" }));
    fireEvent.click(screen.getByRole("button", { name: "Supprimer la demande" }));
    await waitFor(() => expect(screen.getByRole("heading", { level: 3, name: "Les champignons" })).toHaveFocus());
    expect(calls.some((c) => c.method === "DELETE" && c.url.endsWith("/41"))).toBe(true);

    fireEvent.click(screen.getByRole("button", { name: "Rouvrir La greffe" }));
    await waitFor(() => expect(screen.getByRole("heading", { level: 3, name: "La greffe" })).toHaveFocus());
    expect(announcement()).toHaveTextContent("Demande rouverte.");
  });
});
