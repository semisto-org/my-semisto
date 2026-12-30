import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Tool, ProjectSettings } from "../../api/projectSettings";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }, { id: 2, name: "Semisto Catalunya", role: "member", default: false }],
    grants: [],
  },
};

const BASE: Tool = { id: 71, kind: "message_board", name: "Tableau de messages", enabled: true, custom_name: "", default_name: "Tableau de messages", url: null, removable: true, url_kind: false, description: null, reglages: [] };
const LINK: Tool = { id: 72, kind: "external_link", name: "Drive", enabled: true, custom_name: "Drive", default_name: "https://exemple.org/a", url: "https://exemple.org/a", removable: true, url_kind: true, description: "Les devis.", reglages: [] };
const CARD: Tool = { id: 74, kind: "designer_map", name: "Carte", enabled: true, custom_name: "Carte", default_name: "Semisto Designer", url: "https://designer.semisto.org/maps/42", removable: true, url_kind: true, description: null, reglages: [] };
const WITH_CHECKBOX: Tool = { ...BASE, id: 73, kind: "campfire", name: "Salon", reglages: [{ cle: "auto_subscribe", actif: true, libelle: "Abonner les membres du projet", aide: "Décoché, personne n'est abonné d'office." }] };

const CALENDAR: Tool = { ...BASE, id: 75, kind: "schedule", name: "Agenda des visites", custom_name: "Agenda des visites", default_name: "Calendrier", reglages: [{ cle: "show_dated_todos", actif: true, libelle: "Afficher les tâches datées", aide: "Décoché, l'instance ne montre que des événements." }] };

const SETTINGS = (tools: Tool[], outsideTabs: Tool[] = []): ProjectSettings => ({
  projet: {
    id: 7, name: "Verger des Sources", hub_id: 2, kind: "Standard", access: "invite_only", hq: false, archived: false,
    description_editable: true, description_html: null, starts_on: null, ends_on: null, nova_watch: false, pole_id: null, folder_id: null, image_url: null,
  },
  dossiers: [],
  poles: [], outils: tools, outils_hors_onglets: outsideTabs, ajoutables: [], peut_archiver: true, peut_jeter: false, corbeille_jours: 30,
});

type Call = { url: string; method: string; body?: Record<string, unknown>; hub: string | null };

function stub(tools: Tool[], refusal: Record<string, [unknown, number]> = {}, outsideTabs: Tool[] = []) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const headers = (init.headers ?? {}) as Record<string, string>;
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      calls.push({ url, method, body, hub: headers["X-Hub-Id"] ?? null });
      const json = (body: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(body), { status }));
      if (url.endsWith("/me")) return json(ME);
      const r = refusal[`${method} ${url.replace(/^.*\/api\/v1/, "")}`];
      if (r) return json(...r);
      if (url.endsWith("/my/projects/7/settings")) return json({ project_settings: SETTINGS(tools, outsideTabs) });
      if (method === "PATCH" || method === "DELETE") return method === "DELETE" ? Promise.resolve(new Response(null, { status: 204 })) : json({ tool: { id: 1 } });
      if (url.includes("/my/projects?view=")) return json({ my_projects: { vue: "miens", hubs: [], projets: [] } });
      return json({}, 404);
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

const statusValue = () => document.querySelector<HTMLElement>("p.sr-only[role=status]")!;

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Réglages d'un outil", () => {
  it("renommer : le nom part dans le hub du projet, le défaut est en repli, le focus est sur le titre", async () => {
    const calls = stub([BASE]);
    renderPage("/projects/7/settings/tools/71");
    const name = await screen.findByRole("textbox", { name: "Nom" });
    expect(screen.getByRole("heading", { level: 1, name: "Réglages de l'outil" })).toHaveFocus();
    expect(name).toHaveAttribute("placeholder", "Tableau de messages");
    expect(screen.queryByRole("textbox", { name: "Adresse du lien" })).not.toBeInTheDocument();
    fireEvent.change(name, { target: { value: "  Les annonces  " } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(statusValue()).toHaveTextContent("Réglages de l'outil enregistrés."));
    const patch = calls.find((a) => a.method === "PATCH");
    expect(patch?.url).toMatch(/\/projects\/7\/tools\/71$/);
    expect(patch?.body).toEqual({ name: "Les annonces" });
    expect(patch?.hub).toBe("2");
  });

  it("un lien externe : l'adresse et la phrase se règlent ; une adresse vide est refusée sur le champ", async () => {
    const calls = stub([LINK]);
    renderPage("/projects/7/settings/tools/72");
    const address = await screen.findByRole("textbox", { name: "Adresse du lien" });
    fireEvent.change(address, { target: { value: " " } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Colle l'adresse du lien.");
    expect(address).toHaveAttribute("aria-invalid", "true");
    await waitFor(() => expect(address).toHaveFocus());
    expect(calls.some((a) => a.method === "PATCH")).toBe(false);

    fireEvent.change(address, { target: { value: "https://exemple.org/b" } });
    fireEvent.change(screen.getByRole("textbox", { name: "Description" }), { target: { value: "Les devis 2026." } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls.find((a) => a.method === "PATCH")?.body).toEqual({ name: "Drive", url: "https://exemple.org/b", description: "Les devis 2026." }));
  });

  it("carte du Designer, adresse refusée par le serveur : erreur rattachée au champ, focus sur le champ", async () => {
    const calls = stub([CARD], { "PATCH /projects/7/tools/74": [{ error: { code: "invalid", messages: ["Url doit être l'adresse d'une carte du Semisto Designer."] } }, 422] });
    renderPage("/projects/7/settings/tools/74");
    const address = await screen.findByRole("textbox", { name: "URL de la carte sur le Semisto Designer" });

    fireEvent.change(address, { target: { value: " " } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Colle l'adresse de la carte du Designer.");
    expect(calls.some((a) => a.method === "PATCH")).toBe(false);

    fireEvent.change(address, { target: { value: "https://exemple.org/pas-une-carte" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls.some((a) => a.method === "PATCH")).toBe(true));
    const error = await screen.findByText(/doit être l'adresse d'une carte du Semisto Designer/);
    expect(error).toHaveAttribute("role", "alert");
    expect(address).toHaveAttribute("aria-invalid", "true");
    expect(address).toHaveAttribute("aria-describedby", error.id);
    await waitFor(() => expect(address).toHaveFocus());
    expect(screen.getAllByRole("alert")).toHaveLength(1);
  });

  it("les cases du type : lues du serveur, décochées puis envoyées", async () => {
    const calls = stub([WITH_CHECKBOX]);
    renderPage("/projects/7/settings/tools/73");
    const checkbox_ = await screen.findByRole("checkbox", { name: /Abonner les membres du projet/ });
    expect(checkbox_).toBeChecked();
    fireEvent.click(checkbox_);
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls.find((a) => a.method === "PATCH")?.body).toEqual({ name: "", settings: { auto_subscribe: false } }));
  });

  it("retirer un outil vide : confirmation, puis retour aux réglages du projet", async () => {
    const calls = stub([BASE]);
    const router = renderPage("/projects/7/settings/tools/71");
    fireEvent.click(await screen.findByRole("button", { name: "Retirer Tableau de messages" }));
    fireEvent.click(await screen.findByRole("button", { name: "Retirer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projects/7/settings"));
    expect(calls.find((a) => a.method === "DELETE")?.url).toMatch(/\/projects\/7\/tools\/71$/);
    await waitFor(() => expect(statusValue()).toHaveTextContent("Tableau de messages retiré."));
  });

  it("un outil qui porte du travail ne se retire pas, et l'écran dit pourquoi", async () => {
    stub([{ ...BASE, removable: false }]);
    renderPage("/projects/7/settings/tools/71");
    expect(await screen.findByTestId("tool-remove-blocked")).toHaveTextContent("contient du travail");
    expect(screen.queryByRole("button", { name: /^Retirer/ })).not.toBeInTheDocument();
  });

  it("un refus du serveur est dit, la saisie est gardée", async () => {
    stub([BASE], { "PATCH /projects/7/tools/71": [{ error: { code: "project_admins_only" } }, 403] });
    renderPage("/projects/7/settings/tools/71");
    const name = await screen.findByRole("textbox", { name: "Nom" });
    fireEvent.change(name, { target: { value: "Annonces" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Seuls les admins du projet, ou du hub, règlent ses outils.");
    expect(name).toHaveValue("Annonces");
  });

  it("un outil inconnu ou un projet fermé : introuvable, avec le chemin du retour", async () => {
    stub([BASE]);
    renderPage("/projects/7/settings/tools/999");
    expect(await screen.findByText(/introuvable, ou tu n'y as pas accès/)).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Revenir aux réglages du projet" })).toHaveAttribute("href", "/projects/7/settings");
  });

  it("la liste des onglets mène aux réglages de chaque outil", async () => {
    stub([BASE, LINK]);
    renderPage("/projects/7/settings");
    expect(await screen.findByRole("link", { name: "Réglages de Drive" })).toHaveAttribute("href", "/projects/7/settings/tools/72");
    expect(screen.getByRole("link", { name: "Réglages de Tableau de messages" })).toHaveAttribute("href", "/projects/7/settings/tools/71");
  });

  it("le Chat et le Calendrier n'ont pas d'onglet : la liste des onglets y mène, et leurs réglages sont les mêmes", async () => {
    const calls = stub([BASE], {}, [WITH_CHECKBOX, CALENDAR]);
    renderPage("/projects/7/settings");
    const section = await screen.findByTestId("outils-hors-onglets");
    expect(within(section).getByRole("link", { name: "Réglages de Salon" })).toHaveAttribute("href", "/projects/7/settings/tools/73");
    expect(within(section).getByRole("link", { name: "Réglages de Agenda des visites" })).toHaveAttribute("href", "/projects/7/settings/tools/75");
    cleanup();

    renderPage("/projects/7/settings/tools/75");
    const show = await screen.findByRole("checkbox", { name: /Afficher les tâches datées/ });
    expect(show).toBeChecked();
    fireEvent.click(show);
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls.filter((a) => a.method === "PATCH").at(-1)?.body).toEqual({ name: "Agenda des visites", settings: { show_dated_todos: false } }));
  });

  it("un projet sans Chat ni Calendrier n'affiche pas la section", async () => {
    stub([BASE]);
    renderPage("/projects/7/settings");
    await screen.findByRole("link", { name: "Réglages de Tableau de messages" });
    expect(screen.queryByTestId("outils-hors-onglets")).toBeNull();
  });
});
