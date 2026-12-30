import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ProjectSettings } from "../../api/projectSettings";
import { waitFocus } from "../../test/waitFor";

// L'envoi direct : les octets ne partent pas en test, le fichier « perdu… » échoue.
vi.mock("../../api/directUpload", async (original) => ({
  ...(await original<typeof import("../../api/directUpload")>()),
  // « attente… » ne finit jamais : un fichier encore en route.
  sendFile: vi.fn((file: File) =>
    file.name.startsWith("attente") ? new Promise<string>(() => {}) : file.name.startsWith("perdu") ? Promise.reject(new Error("réseau")) : Promise.resolve(`signed-${file.name}`),
  ),
}));

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }, { id: 2, name: "Semisto Catalunya", role: "member", default: false }],
    grants: [],
  },
};

const SETTINGS = (extra: Partial<ProjectSettings> = {}, project: Partial<ProjectSettings["projet"]> = {}): ProjectSettings => ({
  projet: {
    id: 7, name: "Verger des Sources", hub_id: 2, kind: "Standard", access: "invite_only", hq: false, archived: false,
    description_editable: true, description_html: "<p>Un verger <strong>haute tige</strong>.</p>",
    starts_on: null, ends_on: null, nova_watch: false, pole_id: null, folder_id: null, image_url: null, ...project,
  },
  dossiers: [],
  poles: [],
  ajoutables: [],
  outils_hors_onglets: [],
  outils: [
    { id: 71, kind: "message_board", name: "Tableau de messages", enabled: true, custom_name: "", default_name: "Tableau de messages", url: null, removable: false, url_kind: false, description: null, reglages: [] },
    { id: 72, kind: "vault", name: "Docs et fichiers", enabled: false, custom_name: "", default_name: "Docs et fichiers", url: null, removable: false, url_kind: false, description: null, reglages: [] },
  ],
  peut_archiver: true,
  peut_jeter: false,
  corbeille_jours: 30,
  ...extra,
});

type Call = { url: string; method: string; body: unknown; hub: string | null };

function stub(state: { reglages?: ProjectSettings; refus?: [unknown, number]; ecriture?: [unknown, number] } = {}) {
  const calls: Call[] = [];
  let r = structuredClone(state.reglages ?? SETTINGS());
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const headers = (init.headers ?? {}) as Record<string, string>;
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      calls.push({ url, method, body, hub: headers["X-Hub-Id"] ?? null });
      const json = (body: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(body), { status }));
      if (url.endsWith("/me")) return json(ME);
      if (url.endsWith("/my/projects/7/settings")) return state.refus ? json(...state.refus) : json({ project_settings: r });
      if (method !== "GET" && state.ecriture) return json(...state.ecriture);
      if (method === "PATCH" && url.endsWith("/projects/7")) {
        r = { ...r, projet: { ...r.projet, ...(body.access ? { access: body.access } : {}), ...(body.status ? { archived: body.status === "archived" } : {}), ...(body.name ? { name: body.name } : {}), ...(body.icon ? { image_url: "/rails/image.png" } : {}), ...(body.remove_icon ? { image_url: null } : {}) } };
        return json({ project: { id: 7 } });
      }
      if (method === "PATCH" && url.endsWith("/projects/7/tools/reorder")) {
        const order = (body.order as { id: number }[]).map((x) => x.id);
        r = { ...r, outils: order.map((id) => r.outils.find((o) => o.id === id)!) };
        return Promise.resolve(new Response(null, { status: 204 }));
      }
      if (method === "POST" && url.endsWith("/projects/7/tools")) {
        r = { ...r, outils: [...r.outils, { id: 99, kind: body.kind, name: body.name ?? body.url, enabled: true, custom_name: body.name ?? "", default_name: body.url, url: body.url, removable: true, url_kind: true, description: null, reglages: [] }] };
        return json({ tool: { id: 99 } }, 201);
      }
      if (method === "DELETE" && /\/projects\/7\/tools\/\d+$/.test(url)) {
        const toolId = Number(url.match(/tools\/(\d+)$/)?.[1]);
        r = { ...r, outils: r.outils.filter((o) => o.id !== toolId) };
        return Promise.resolve(new Response(null, { status: 204 }));
      }
      if (method === "PATCH" && /\/projects\/7\/tools\/(\d+)$/.test(url)) {
        const toolId = Number(url.match(/tools\/(\d+)$/)?.[1]);
        r = { ...r, outils: r.outils.map((o) => (o.id === toolId ? { ...o, ...(body.enabled === undefined ? { custom_name: body.name, name: body.name || o.default_name } : { enabled: body.enabled }) } : o)) };
        return json({ tool: { id: toolId } });
      }
      if (method === "POST" && url.endsWith("/projects/7/trash")) return Promise.resolve(new Response(null, { status: 204 }));
      if (url.includes("/my/projects?view=")) return json({ my_projects: { vue: "miens", hubs: [], projets: [] } });
      return json({}, 404);
    }),
  );
  return calls;
}

function renderPage(entry = "/projects/7/settings") {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const statusValue = () => document.querySelector<HTMLElement>("p.sr-only[role=status]")!;

describe("Réglages du projet", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("nom et description partent ensemble, avec le hub du projet ; le succès est annoncé", async () => {
    const calls = stub();
    renderPage();
    const name = await screen.findByRole("textbox", { name: "Nom" });
    expect(screen.getByRole("heading", { level: 1, name: "Réglages du projet" })).toHaveFocus();
    expect(screen.getByRole("link", { name: "Verger des Sources" })).toHaveAttribute("href", "/projects/7");
    fireEvent.change(name, { target: { value: "Verger du Nord" } });
    const description = screen.getByRole("textbox", { name: "Description" });
    description.innerHTML = "<p>Un verger <strong>haute tige</strong> et une haie.</p>";
    fireEvent.input(description);
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls.find((a) => a.method === "PATCH")).toBeDefined());
    const patch = calls.find((a) => a.method === "PATCH")!;
    expect(patch.url).toMatch(/\/api\/v1\/projects\/7$/);
    expect(patch.hub).toBe("2");
    expect(patch.body).toMatchObject({ name: "Verger du Nord" });
    expect(String((patch.body as { description: string }).description)).toContain("haute tige");
    await waitFor(() => expect(statusValue()).toHaveTextContent("Réglages et description enregistrés."));
  });

  it("sans nom : l'erreur est sur le champ, et rien ne part", async () => {
    const calls = stub();
    renderPage();
    const name = await screen.findByRole("textbox", { name: "Nom" });
    fireEvent.change(name, { target: { value: "  " } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Donne un nom au projet.");
    await waitFor(() => expect(name).toHaveFocus());
    expect(name).toHaveAttribute("aria-invalid", "true");
    expect(name).toHaveAccessibleDescription("Donne un nom au projet.");
    expect(calls.some((a) => a.method === "PATCH")).toBe(false);
  });

  it("un simple renommage n'envoie pas la description : rien de ce que l'éditeur ne sait pas garder ne se perd", async () => {
    const calls = stub();
    renderPage();
    const name = await screen.findByRole("textbox", { name: "Nom" });
    fireEvent.change(name, { target: { value: "Verger du Nord" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls.find((a) => a.method === "PATCH")?.body).toEqual({ name: "Verger du Nord" }));
    await waitFor(() => expect(statusValue()).toHaveTextContent("Réglages enregistrés."));
  });

  it("un fichier encore en cours d'envoi : rien ne part, l'alerte le dit", async () => {
    const calls = stub();
    renderPage();
    const name = await screen.findByRole("textbox", { name: "Nom" });
    fireEvent.change(screen.getByTestId("joindre-fichier"), { target: { files: [new File(["x"], "attente.png", { type: "image/png" })] } });
    fireEvent.change(name, { target: { value: "Verger du Nord" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant d'enregistrer.");
    expect(calls.some((a) => a.method === "PATCH")).toBe(false);
  });

  it("une description au contenu que l'éditeur ne garde pas ne s'édite pas ici : seul le nom part", async () => {
    const calls = stub({ reglages: SETTINGS({}, { description_editable: false, description_html: "<table><tr><td>Un tableau de plantes</td></tr></table>" }) });
    renderPage();
    await screen.findByRole("textbox", { name: "Nom" });
    expect(screen.getByText(/La description porte un élément que cet écran ne sait pas garder/)).toBeInTheDocument();
    expect(screen.getByTestId("description-lecture")).toHaveTextContent("Un tableau de plantes");
    // Plus de détour par l'ancienne version : une vidéo ou un cadre intégré traversent l'éditeur (bloc gardé).
    expect(screen.queryByRole("link", { name: /ancienne version/ })).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls.find((a) => a.method === "PATCH")?.body).toEqual({ name: "Verger des Sources" }));
    await waitFor(() => expect(statusValue()).toHaveTextContent("Réglages enregistrés."));
  });

  it("une description avec une vidéo ou un cadre intégré s'édite : le bloc gardé repart tel quel", async () => {
    const token = `<bloc-garde cle="bloc:${"c".repeat(64)}" genre="video"></bloc-garde>`;
    const calls = stub({ reglages: SETTINGS({}, { description_editable: true, description_source_html: `<p>Un verger.</p>${token}` }) });
    renderPage();
    const zone = await screen.findByRole("textbox", { name: "Description" });
    expect(within(zone).getByRole("group", { name: "Vidéo, conservé tel quel" })).toBeInTheDocument();
    expect(zone.querySelector("video, iframe")).toBeNull();
    expect(screen.queryByRole("link", { name: /ancienne version/ })).toBeNull();
    zone.querySelector("p")!.firstChild!.textContent = "Un grand verger.";
    fireEvent.input(zone);
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls.find((a) => a.method === "PATCH")?.body).toBeDefined());
    expect(JSON.stringify(calls.find((a) => a.method === "PATCH")?.body)).toContain(`bloc:${"c".repeat(64)}`);
  });

  it("l'accès bascule, le bouton garde le focus et dit le nouvel état", async () => {
    const calls = stub();
    renderPage();
    const section = await screen.findByRole("region", { name: "Accès" });
    expect(section).toHaveTextContent("Ce projet est sur invitation. Seules les personnes du projet y ont accès.");
    const b = within(section).getByRole("button", { name: "Passer en accès à tout le hub" });
    b.focus();
    fireEvent.click(b);
    await waitFor(() => expect(within(section).getByRole("button", { name: "Passer sur invitation" })).toHaveFocus());
    expect(calls.find((a) => a.method === "PATCH")?.body).toEqual({ access: "all_access" });
    await waitFor(() => expect(statusValue()).toHaveTextContent("Le projet est maintenant accessible à tout le hub."));
  });

  it("le QG : pas de bascule d'accès, pas d'archivage", async () => {
    stub({ reglages: SETTINGS({ peut_archiver: false, peut_jeter: false }, { hq: true }) });
    renderPage();
    const section = await screen.findByRole("region", { name: "Accès" });
    expect(within(section).queryByRole("button")).not.toBeInTheDocument();
    expect(section).toHaveTextContent("son accès ne se change pas");
    expect(screen.queryByRole("region", { name: "Archiver ou jeter" })).not.toBeInTheDocument();
  });

  it("un onglet s'affiche ou se masque d'un geste, annoncé", async () => {
    const calls = stub();
    renderPage();
    const tabs = await screen.findByRole("region", { name: "Onglets" });
    const docs = within(tabs).getByRole("checkbox", { name: "Afficher Docs et fichiers" });
    expect(docs).not.toBeChecked();
    fireEvent.click(docs);
    await waitFor(() => expect(within(tabs).getByRole("checkbox", { name: "Afficher Docs et fichiers" })).toBeChecked());
    const patch = calls.find((a) => a.method === "PATCH")!;
    expect(patch.url).toMatch(/\/projects\/7\/tools\/72$/);
    expect(patch.body).toEqual({ enabled: true });
    expect(patch.hub).toBe("2");
    await waitFor(() => expect(statusValue()).toHaveTextContent("Docs et fichiers affiché."));
  });

  it("archiver demande confirmation, puis le focus va à Désarchiver ; Annuler le rend à Archiver", async () => {
    const calls = stub();
    renderPage();
    const end = await screen.findByRole("region", { name: "Archiver ou jeter" });
    fireEvent.click(within(end).getByRole("button", { name: "Archiver" }));
    const group = within(end).getByRole("group", { name: "Archiver ce projet ?" });
    fireEvent.click(within(group).getByRole("button", { name: "Annuler" }));
    await waitFocus("button", { name: "Archiver" });

    fireEvent.click(within(end).getByRole("button", { name: "Archiver" }));
    fireEvent.click(within(within(end).getByRole("group", { name: "Archiver ce projet ?" })).getByRole("button", { name: "Archiver" }));
    await waitFocus("button", { name: "Désarchiver" });
    expect(calls.find((a) => a.method === "PATCH")?.body).toEqual({ status: "archived" });
    await waitFor(() => expect(statusValue()).toHaveTextContent("Projet archivé."));

    fireEvent.click(within(end).getByRole("button", { name: "Désarchiver" }));
    await waitFocus("button", { name: "Archiver" });
    expect(calls.filter((a) => a.method === "PATCH").at(-1)?.body).toEqual({ status: "active" });
  });

  it("la corbeille n'est offerte qu'à l'admin du hub, confirmée avec son délai, puis retour aux projets", async () => {
    const calls = stub({ reglages: SETTINGS({ peut_jeter: true }) });
    const router = renderPage();
    const end = await screen.findByRole("region", { name: "Archiver ou jeter" });
    fireEvent.click(within(end).getByRole("button", { name: "Mettre le projet à la corbeille" }));
    const group = within(end).getByRole("group", { name: /pendant 30 jours/ });
    fireEvent.click(within(group).getByRole("button", { name: "Mettre à la corbeille" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projects"));
    const post = calls.find((a) => a.method === "POST")!;
    expect(post.url).toMatch(/\/projects\/7\/trash$/);
    expect(post.hub).toBe("2");
    await waitFor(() => expect(screen.getAllByRole("status").some((s) => s.textContent === "« Verger des Sources » est à la corbeille.")).toBe(true));
  });

  it("sans corbeille pour un admin du projet", async () => {
    stub();
    renderPage();
    const end = await screen.findByRole("region", { name: "Archiver ou jeter" });
    expect(within(end).queryByRole("button", { name: "Mettre le projet à la corbeille" })).not.toBeInTheDocument();
  });

  it("un Membre du projet : les réglages sont fermés, avec le chemin du retour", async () => {
    stub({ refus: [{ error: { code: "project_admins_only" } }, 403] });
    renderPage();
    expect(await screen.findByText(/Seuls les admins du projet, ou du hub, ouvrent ses réglages./)).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Revenir au projet" })).toHaveAttribute("href", "/projects/7");
  });

  it("les dates, le pôle et la veille de Nova partent avec le nom ; une date vidée efface la date", async () => {
    const calls = stub({
      reglages: SETTINGS({ poles: [{ id: 3, label: "Jardin" }, { id: 4, label: "Académie" }] }, { starts_on: "2026-03-01", ends_on: "2026-09-30" }),
    });
    renderPage();
    const start = await screen.findByLabelText("Début du projet");
    expect(start).toHaveValue("2026-03-01");
    fireEvent.change(screen.getByLabelText("Fin du projet"), { target: { value: "" } });
    fireEvent.change(start, { target: { value: "2026-04-01" } });
    fireEvent.click(screen.getByRole("checkbox", { name: /Veille de Nova/ }));
    const pole = screen.getByRole("combobox", { name: "Pôle" });
    fireEvent.focus(pole);
    fireEvent.change(pole, { target: { value: "Acad" } });
    fireEvent.click(await screen.findByRole("option", { name: "Académie" }));
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls.find((a) => a.method === "PATCH")).toBeDefined());
    expect(calls.find((a) => a.method === "PATCH")!.body).toEqual({
      name: "Verger des Sources", starts_on: "2026-04-01", ends_on: "", pole_id: 4, nova_watch: true,
    });
  });

  it("le dossier se choisit dans une liste qui se cherche, et part avec le nom ; « Aucun dossier » sort le projet du dossier", async () => {
    const folders = [{ id: 11, name: "Vergers" }, { id: 12, name: "Pépinière-école" }];
    const calls = stub({ reglages: SETTINGS({ dossiers: folders }) });
    renderPage();
    const list = await screen.findByRole("combobox", { name: "Dossier" });
    expect(list).toHaveValue("Aucun dossier");
    fireEvent.focus(list);
    fireEvent.change(list, { target: { value: "pepi" } });
    fireEvent.click(await screen.findByRole("option", { name: "Pépinière-école" }));
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls.find((a) => a.method === "PATCH")).toBeDefined());
    expect(calls.find((a) => a.method === "PATCH")!.body).toEqual({ name: "Verger des Sources", folder_id: 12 });
  });

  it("un projet déjà rangé montre son dossier ; le retirer envoie folder_id null", async () => {
    const folders = [{ id: 11, name: "Vergers" }];
    const calls = stub({ reglages: SETTINGS({ dossiers: folders }, { folder_id: 11 }) });
    renderPage();
    const list = await screen.findByRole("combobox", { name: "Dossier" });
    expect(list).toHaveValue("Vergers");
    fireEvent.click(list);
    fireEvent.click(await screen.findByRole("option", { name: "Aucun dossier" }));
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls.find((a) => a.method === "PATCH")).toBeDefined());
    expect(calls.find((a) => a.method === "PATCH")!.body).toEqual({ name: "Verger des Sources", folder_id: null });
  });

  it("sans dossier dans le hub, aucune liste Dossier", async () => {
    stub();
    renderPage();
    await screen.findByLabelText("Début du projet");
    expect(screen.queryByRole("combobox", { name: "Dossier" })).toBeNull();
  });

  it("une fin avant le début : l'erreur est sur le champ, et rien ne part", async () => {
    const calls = stub();
    renderPage();
    fireEvent.change(await screen.findByLabelText("Début du projet"), { target: { value: "2026-05-01" } });
    const end = screen.getByLabelText("Fin du projet");
    fireEvent.change(end, { target: { value: "2026-04-01" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByText("La fin du projet ne peut pas précéder son début.")).toBeInTheDocument();
    await waitFor(() => expect(end).toHaveFocus());
    expect(end).toHaveAttribute("aria-invalid", "true");
    expect(calls.some((a) => a.method === "PATCH")).toBe(false);
  });

  it("un onglet monte d'un cran, annoncé, et garde le focus sur son bouton", async () => {
    const calls = stub();
    renderPage();
    const tabs = await screen.findByRole("region", { name: "Onglets" });
    const moveDown = within(tabs).getByRole("button", { name: "Descendre Tableau de messages" });
    moveDown.focus();
    fireEvent.click(moveDown);
    await waitFor(() => expect(statusValue()).toHaveTextContent("Tableau de messages est en position 2 sur 2."));
    const put = calls.find((a) => a.url.endsWith("/tools/reorder"))!;
    expect(put.method).toBe("PATCH");
    expect(put.hub).toBe("2");
    expect(put.body).toEqual({ order: [{ id: 72, column: 0, position: 0 }, { id: 71, column: 0, position: 1 }] });
    await waitFor(() => expect(within(tabs).getAllByRole("textbox", { name: /Nom de l'onglet/ })[0]).toHaveAccessibleName("Nom de l'onglet Docs et fichiers"));
    expect(within(tabs).getByRole("button", { name: "Descendre Tableau de messages" })).toHaveFocus();
  });

  it("un onglet se renomme : seuls les noms changés partent", async () => {
    const calls = stub();
    renderPage();
    const tabs = await screen.findByRole("region", { name: "Onglets" });
    fireEvent.change(within(tabs).getByRole("textbox", { name: "Nom de l'onglet Docs et fichiers" }), { target: { value: "Dossiers" } });
    fireEvent.click(within(tabs).getByRole("button", { name: "Enregistrer les noms" }));
    await waitFor(() => expect(statusValue()).toHaveTextContent("Nom de l'onglet enregistré."));
    const patchs = calls.filter((a) => a.method === "PATCH" && /tools\/\d+$/.test(a.url));
    expect(patchs).toHaveLength(1);
    expect(patchs[0]!.url).toMatch(/tools\/72$/);
    expect(patchs[0]!.body).toEqual({ name: "Dossiers" });
  });

  it("ajouter un lien externe : l'adresse manquante est signalée sur le champ, puis le lien s'ajoute et se retire", async () => {
    const calls = stub({ reglages: SETTINGS({ ajoutables: [{ kind: "external_link", label: "Lien externe", url_required: true }] }) });
    renderPage();
    const tabs = await screen.findByRole("region", { name: "Onglets" });
    fireEvent.click(within(tabs).getByRole("button", { name: "Ajouter" }));
    const url = within(tabs).getByLabelText("Adresse du lien");
    expect(await within(tabs).findByText("Colle l'adresse du lien.")).toBeInTheDocument();
    await waitFor(() => expect(url).toHaveFocus());
    expect(url).toHaveAttribute("aria-invalid", "true");
    expect(calls.some((a) => a.method === "POST")).toBe(false);

    fireEvent.change(within(tabs).getByLabelText("Nom (facultatif)"), { target: { value: "Plan du site" } });
    fireEvent.change(url, { target: { value: "https://exemple.org/plan" } });
    fireEvent.click(within(tabs).getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(statusValue()).toHaveTextContent("Lien externe ajouté."));
    expect(calls.find((a) => a.method === "POST")!.body).toEqual({ kind: "external_link", name: "Plan du site", url: "https://exemple.org/plan" });

    fireEvent.click(await within(tabs).findByRole("button", { name: "Retirer Plan du site" }));
    fireEvent.click(within(tabs).getByRole("button", { name: "Retirer" }));
    await waitFor(() => expect(statusValue()).toHaveTextContent("Plan du site retiré."));
    expect(calls.some((a) => a.method === "DELETE" && a.url.endsWith("/tools/99"))).toBe(true);
  });

  it("ajouter une carte du Designer : champ d'adresse dédié, adresse manquante et adresse refusée dites sur le champ", async () => {
    stub({
      reglages: SETTINGS({ ajoutables: [{ kind: "designer_map", label: "Semisto Designer", url_required: true }, { kind: "card_table", label: "Tableau de cartes", url_required: false }] }),
      ecriture: [{ error: { code: "invalid", messages: ["Url doit être l'adresse d'une carte du Semisto Designer."] } }, 422],
    });
    renderPage();
    const tabs = await screen.findByRole("region", { name: "Onglets" });
    expect(within(tabs).getByRole("option", { name: "Tableau de cartes" })).toBeInTheDocument();
    fireEvent.change(within(tabs).getByLabelText("Outil"), { target: { value: "designer_map" } });
    fireEvent.click(within(tabs).getByRole("button", { name: "Ajouter" }));
    expect(await within(tabs).findByText("Colle l'adresse de la carte du Designer.")).toBeInTheDocument();

    const url = within(tabs).getByLabelText("URL de la carte sur le Semisto Designer");
    fireEvent.change(url, { target: { value: "https://exemple.org/x" } });
    fireEvent.click(within(tabs).getByRole("button", { name: "Ajouter" }));
    expect(await within(tabs).findByText(/doit être l'adresse d'une carte/)).toBeInTheDocument();
    expect(url).toHaveAttribute("aria-invalid", "true");
    await waitFor(() => expect(url).toHaveFocus());
  });

  it("annuler le retrait d'un lien externe (bouton ou Échap) rend le focus à « Retirer … »", async () => {
    stub({
      reglages: SETTINGS({
        outils: [
          { id: 71, kind: "message_board", name: "Tableau de messages", enabled: true, custom_name: "", default_name: "Tableau de messages", url: null, removable: false, url_kind: false, description: null, reglages: [] },
          { id: 98, kind: "external_link", name: "Plan du site", enabled: true, custom_name: "Plan du site", default_name: "https://exemple.org/plan", url: "https://exemple.org/plan", removable: true, url_kind: true, description: null, reglages: [] },
        ],
      }),
    });
    renderPage();
    const tabs = await screen.findByRole("region", { name: "Onglets" });
    fireEvent.click(await within(tabs).findByRole("button", { name: "Retirer Plan du site" }));
    fireEvent.click(within(tabs).getByRole("button", { name: "Annuler" }));
    const remove = await within(tabs).findByRole("button", { name: "Retirer Plan du site" });
    await waitFocus("button", { name: "Retirer Plan du site" });

    fireEvent.click(remove);
    fireEvent.keyDown(await within(tabs).findByRole("button", { name: "Annuler" }), { key: "Escape" });
    await waitFocus("button", { name: "Retirer Plan du site" });
  });

  it("ajouter le dernier outil ajoutable rend le focus au titre « Onglets »", async () => {
    stub({ reglages: SETTINGS({ ajoutables: [{ kind: "retrospective", label: "Rétrospective", url_required: false }] }) });
    renderPage();
    const tabs = await screen.findByRole("region", { name: "Onglets" });
    fireEvent.click(within(tabs).getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(statusValue()).toHaveTextContent("Rétrospective ajouté."));
    expect(within(tabs).getByRole("heading", { name: "Onglets" })).toHaveFocus();
  });

  it("un refus du serveur se dit en alerte, en français", async () => {
    stub({ ecriture: [{ error: { code: "project_admins_only" } }, 403] });
    renderPage();
    const section = await screen.findByRole("region", { name: "Accès" });
    fireEvent.click(within(section).getByRole("button", { name: "Passer en accès à tout le hub" }));
    expect(await within(section).findByRole("alert")).toHaveTextContent("Seuls les admins du projet, ou du hub, changent ses réglages.");
  });

  describe("L'image du projet", () => {
    const file = (name = "verger.png", type = "image/png", size = 1000) => {
      const f = new File(["x"], name, { type });
      Object.defineProperty(f, "size", { value: size });
      return f;
    };
    const choose = (f: File) => fireEvent.change(screen.getByLabelText("Fichier de l'image du projet"), { target: { files: [f] } });

    it("sans image : la pastille d'initiale ; une image choisie est envoyée puis posée dans le hub du projet", async () => {
      const calls = stub();
      renderPage();
      const button = await screen.findByRole("button", { name: "Choisir une image" });
      expect(screen.getByTestId("project-icon-fallback")).toHaveTextContent("V");
      expect(screen.queryByRole("button", { name: "Retirer l'image" })).not.toBeInTheDocument();
      choose(file());
      expect(await screen.findByRole("button", { name: "Remplacer l'image" })).toBeInTheDocument();
      const patch = calls.find((a) => a.method === "PATCH" && a.url.endsWith("/projects/7") && (a.body as { icon?: string }).icon);
      expect(patch?.body).toEqual({ icon: "signed-verger.png" });
      expect(patch?.hub).toBe("2");
      expect(screen.getByTestId("project-icon-image")).toHaveAttribute("src", "/rails/image.png");
      await waitFor(() => expect(statusValue()).toHaveTextContent("Image du projet enregistrée."));
      await waitFor(() => expect(screen.getByRole("button", { name: "Remplacer l'image" })).toHaveFocus());
      expect(button).toBeTruthy();
    });

    it("retirer l'image : le geste part, la pastille revient et le focus reste sur un bouton", async () => {
      const calls = stub({ reglages: SETTINGS({}, { image_url: "/rails/image.png" }) });
      renderPage();
      fireEvent.click(await screen.findByRole("button", { name: "Retirer l'image" }));
      await screen.findByRole("button", { name: "Choisir une image" });
      expect(calls.find((a) => (a.body as { remove_icon?: boolean } | undefined)?.remove_icon)?.hub).toBe("2");
      expect(screen.getByTestId("project-icon-fallback")).toBeInTheDocument();
      await waitFor(() => expect(statusValue()).toHaveTextContent("Image du projet retirée."));
      await waitFor(() => expect(screen.getByRole("button", { name: "Choisir une image" })).toHaveFocus());
    });

    it("un fichier qui n'est pas une image, trop gros ou perdu en route : refusé, rien n'est posé", async () => {
      const calls = stub();
      renderPage();
      await screen.findByRole("button", { name: "Choisir une image" });
      choose(file("note.pdf", "application/pdf"));
      expect(await screen.findByRole("alert")).toHaveTextContent("choisis une image PNG, JPEG, WebP ou GIF");
      choose(file("grosse.png", "image/png", 6 * 1024 * 1024));
      await waitFor(() => expect(screen.getByRole("alert")).toHaveTextContent("dépasse 5 Mo"));
      choose(file("perdu.png"));
      await waitFor(() => expect(screen.getByRole("alert")).toHaveTextContent("n'a pas pu être envoyée"));
      expect(calls.some((a) => a.method === "PATCH" && (a.body as { icon?: string }).icon)).toBe(false);
    });
  });
});
