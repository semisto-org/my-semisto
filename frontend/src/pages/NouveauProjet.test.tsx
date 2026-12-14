import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import type { FormulaireNouveauProjet } from "../api/newProject";
import { attendreFocus } from "../test/attentes";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const FORMULAIRE: FormulaireNouveauProjet = {
  hub: { id: 1, name: "Semisto Wallonie" },
  plusieurs_hubs: false,
  types: [
    { value: "circle", label: "Standard" },
    { value: "design", label: "Design" },
  ],
  type_par_defaut: "circle",
  types_avec_timesheets: ["design"],
  outils: [
    { kind: "message_board", label: "Tableau de messages" },
    { kind: "todoset", label: "To-dos" },
    { kind: "vault", label: "Docs et fichiers" },
  ],
  outils_toujours: ["schedule"],
  modeles: [
    { id: 20, name: "Verger type" },
    { id: 21, name: "Haie fruitière" },
  ],
};

const ACCUEIL = {
  project_home: {
    projet: { id: 99, name: "Forêt comestible d'Erpent", hub_id: 1, kind: "circle", pole: null, description: null, archived: false, read_only: false, access: "invite_only", demande_acces: null },
    outils: [], mis_en_avant: [], membres: [],
  },
};

type Appel = { url: string; method: string; body: unknown; hub: string | null };

function stub(options: { formulaire?: Partial<FormulaireNouveauProjet>; creation?: [unknown, number] } = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const headers = (init.headers ?? {}) as Record<string, string>;
      const method = init.method ?? "GET";
      appels.push({ url, method, body: init.body ? JSON.parse(String(init.body)) : undefined, hub: headers["X-Hub-Id"] ?? null });
      const json = (corps: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status }));
      if (url.endsWith("/me")) return json(ME);
      if (url.endsWith("/my/projects/new")) return json({ new_project: { ...FORMULAIRE, ...options.formulaire } });
      if (method === "POST") {
        const [corps, status] = options.creation ?? [{ project: { id: 99, name: "x" } }, 201];
        return json(corps, status);
      }
      if (url.endsWith("/my/projects/99/home")) return json(ACCUEIL);
      return json({}, 404);
    }),
  );
  return appels;
}

function renderPage(entree = "/projets/nouveau") {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("NouveauProjet", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("un projet vierge : nom, type, outils cochés, le calendrier envoyé sans se choisir, dans le hub du formulaire", async () => {
    const appels = stub();
    const router = renderPage();
    const nom = await screen.findByRole("textbox", { name: "Nom" });
    expect(screen.getByRole("heading", { level: 1, name: "Nouveau projet" })).toHaveFocus();
    const outils = screen.getByRole("group", { name: "Outils à activer" });
    expect(within(outils).getAllByRole("checkbox")).toHaveLength(3);
    expect(within(outils).queryByText("Calendrier")).not.toBeInTheDocument();
    expect(screen.getByRole("checkbox", { name: "Ce projet doit avoir des timesheets" })).not.toBeChecked();

    fireEvent.change(nom, { target: { value: "  Forêt comestible d'Erpent " } });
    fireEvent.click(within(outils).getByRole("checkbox", { name: "Tableau de messages" }));
    fireEvent.click(screen.getByRole("button", { name: "Créer le projet" }));

    await waitFor(() => expect(appels.find((a) => a.method === "POST")).toBeDefined());
    const post = appels.find((a) => a.method === "POST")!;
    expect(post.url).toMatch(/\/api\/v1\/projects$/);
    expect(post.hub).toBe("1");
    expect(post.body).toEqual({ name: "Forêt comestible d'Erpent", kind: "circle", time_tracking_enabled: false, tools: ["todoset", "vault", "schedule"] });
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets/99"));
    await waitFor(() => expect(screen.getByText("Projet créé.")).toBeInTheDocument());
    await attendreFocus("heading", { name: "Forêt comestible d'Erpent" });
  });

  it("pas de description à la création : elle se renseigne ensuite, dans « Nom et description »", async () => {
    stub();
    renderPage();
    await screen.findByRole("textbox", { name: "Nom" });
    expect(screen.queryByLabelText(/description/i)).not.toBeInTheDocument();
  });

  it("la case des timesheets suit le type tant qu'on n'y a pas touché", async () => {
    stub();
    renderPage();
    const type = await screen.findByRole("combobox", { name: "Type" });
    const caseT = screen.getByRole("checkbox", { name: "Ce projet doit avoir des timesheets" });
    fireEvent.change(type, { target: { value: "design" } });
    expect(caseT).toBeChecked();
    fireEvent.change(type, { target: { value: "circle" } });
    expect(caseT).not.toBeChecked();
    fireEvent.click(caseT);
    fireEvent.change(type, { target: { value: "design" } });
    fireEvent.change(type, { target: { value: "circle" } });
    expect(caseT).toBeChecked();
  });

  it("sans nom : l'erreur est sur le champ, redite à chaque tentative, et rien ne part", async () => {
    const appels = stub();
    renderPage();
    const nom = await screen.findByRole("textbox", { name: "Nom" });
    fireEvent.click(screen.getByRole("button", { name: "Créer le projet" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Donne un nom à ton projet.");
    await waitFor(() => expect(nom).toHaveFocus());
    expect(nom).toHaveAttribute("aria-invalid", "true");
    expect(nom).toHaveAccessibleDescription("Donne un nom à ton projet.");
    const premiere = screen.getByRole("alert");
    fireEvent.click(screen.getByRole("button", { name: "Créer le projet" }));
    await waitFor(() => expect(screen.getByRole("alert")).not.toBe(premiere));
    expect(appels.some((a) => a.method === "POST")).toBe(false);
  });

  it("un refus du serveur se dit en français, la saisie gardée", async () => {
    stub({ creation: [{ error: { code: "invalid", messages: ["Nom est trop long"] } }, 422] });
    renderPage();
    const nom = await screen.findByRole("textbox", { name: "Nom" });
    fireEvent.change(nom, { target: { value: "Verger" } });
    fireEvent.click(screen.getByRole("button", { name: "Créer le projet" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Le projet n'a pas pu être créé. Ta saisie est gardée. Nom est trop long");
    expect(nom).toHaveValue("Verger");
  });

  it("depuis un modèle : la liste se cherche, le modèle choisi part avec le nom", async () => {
    const appels = stub();
    const router = renderPage();
    fireEvent.click(await screen.findByRole("radio", { name: "Un modèle du hub" }));
    const recherche = screen.getByRole("searchbox", { name: "Chercher un modèle" });
    fireEvent.change(recherche, { target: { value: "haie" } });
    expect(screen.queryByRole("radio", { name: "Verger type" })).not.toBeInTheDocument();
    await waitFor(() => expect(screen.getByText("1 modèle.")).toBeInTheDocument());
    fireEvent.click(screen.getByRole("radio", { name: "Haie fruitière" }));
    expect(screen.getByText("Laissé vide, il s'appellera « Haie fruitière (copie) ».")).toBeInTheDocument();
    fireEvent.change(screen.getByRole("textbox", { name: "Nom du nouveau projet" }), { target: { value: "Haie de Ciney" } });
    fireEvent.click(screen.getByRole("button", { name: "Créer depuis le modèle" }));

    await waitFor(() => expect(appels.find((a) => a.method === "POST")).toBeDefined());
    const post = appels.find((a) => a.method === "POST")!;
    expect(post.url).toMatch(/\/projects\/from_template$/);
    expect(post.hub).toBe("1");
    expect(post.body).toEqual({ template_id: 21, name: "Haie de Ciney" });
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets/99"));
    await waitFor(() => expect(screen.getByText("Projet créé depuis le modèle « Haie fruitière ».")).toBeInTheDocument());
  });

  it("depuis un modèle sans choix : l'erreur va au premier modèle, rien ne part", async () => {
    const appels = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("radio", { name: "Un modèle du hub" }));
    fireEvent.click(screen.getByRole("button", { name: "Créer depuis le modèle" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Choisis le modèle dont partir.");
    await attendreFocus("radio", { name: "Verger type" });
    expect(screen.getByRole("group", { name: "Modèle" })).toHaveAccessibleDescription("Choisis le modèle dont partir.");
    const radio = screen.getByRole("radio", { name: "Verger type" });
    expect(radio).toHaveAttribute("aria-invalid", "true");
    expect(radio).toHaveAccessibleDescription("Choisis le modèle dont partir.");
    expect(appels.some((a) => a.method === "POST")).toBe(false);
  });

  it("sans modèle dans le hub, pas de choix à faire ; avec plusieurs hubs, le hub est dit", async () => {
    stub({ formulaire: { modeles: [], plusieurs_hubs: true } });
    renderPage();
    await screen.findByRole("textbox", { name: "Nom" });
    expect(screen.queryByRole("radio", { name: "Un modèle du hub" })).not.toBeInTheDocument();
    expect(screen.getByText(/Le projet sera créé dans le hub/)).toHaveTextContent("Le projet sera créé dans le hub Semisto Wallonie.");
  });

  // --- Ce que l'adresse décide : `type` (projects#new?kind= en v1), `hub`, `modele` --------------------

  it("?type= : le formulaire s'ouvre sur ce type, et la case des timesheets le suit (un design naît pointable)", async () => {
    const appels = stub();
    renderPage("/projets/nouveau?type=design");
    const type = await screen.findByRole("combobox", { name: "Type" });
    expect(type).toHaveValue("design");
    expect(screen.getByRole("checkbox", { name: "Ce projet doit avoir des timesheets" })).toBeChecked();
    fireEvent.change(screen.getByRole("textbox", { name: "Nom" }), { target: { value: "Haie de Ciney" } });
    fireEvent.click(screen.getByRole("button", { name: "Créer le projet" }));
    await waitFor(() => expect(appels.find((a) => a.method === "POST")).toBeDefined());
    expect(appels.find((a) => a.method === "POST")!.body).toMatchObject({ kind: "design", time_tracking_enabled: true });
  });

  it("?type= inconnu ou « academy » (une formation se crée depuis Academy) : le type par défaut", async () => {
    stub();
    renderPage("/projets/nouveau?type=academy");
    expect(await screen.findByRole("combobox", { name: "Type" })).toHaveValue("circle");
    cleanup();
    renderPage("/projets/nouveau?type=nimportequoi");
    expect(await screen.findByRole("combobox", { name: "Type" })).toHaveValue("circle");
  });

  it("?hub= : le formulaire se lit et crée dans ce hub", async () => {
    const appels = stub();
    renderPage("/projets/nouveau?hub=2");
    await screen.findByRole("textbox", { name: "Nom" });
    expect(appels.find((a) => a.url.endsWith("/my/projects/new"))!.hub).toBe("2");
  });

  it("?modele= : « Un modèle du hub » est choisi d'office, avec ce modèle ; un modèle inconnu laisse le projet vierge", async () => {
    stub();
    renderPage("/projets/nouveau?modele=21");
    const choisi = await screen.findByRole("radio", { name: "Haie fruitière" });
    expect(choisi).toBeChecked();
    expect(screen.getByRole("radio", { name: "Un modèle du hub" })).toBeChecked();
    expect(screen.getByText("Laissé vide, il s'appellera « Haie fruitière (copie) ».")).toBeInTheDocument();
    cleanup();
    renderPage("/projets/nouveau?modele=999");
    expect(await screen.findByRole("radio", { name: "Un projet vierge" })).toBeChecked();
  });
});
