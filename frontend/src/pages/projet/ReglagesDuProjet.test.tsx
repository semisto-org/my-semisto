import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ReglagesDuProjet } from "../../api/projectSettings";
import { attendreFocus } from "../../test/attentes";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }, { id: 2, name: "Semisto Catalunya", role: "member", default: false }],
    grants: [],
  },
};

const REGLAGES = (extra: Partial<ReglagesDuProjet> = {}, projet: Partial<ReglagesDuProjet["projet"]> = {}): ReglagesDuProjet => ({
  projet: {
    id: 7, name: "Verger des Sources", hub_id: 2, kind: "Standard", access: "invite_only", hq: false, archived: false,
    description_editable: true, description_html: "<p>Un verger <strong>haute tige</strong>.</p>", ...projet,
  },
  outils: [
    { id: 71, kind: "message_board", name: "Tableau de messages", enabled: true },
    { id: 72, kind: "vault", name: "Docs et fichiers", enabled: false },
  ],
  peut_archiver: true,
  peut_jeter: false,
  corbeille_jours: 30,
  ...extra,
});

type Appel = { url: string; method: string; body: unknown; hub: string | null };

function stub(etat: { reglages?: ReglagesDuProjet; refus?: [unknown, number]; ecriture?: [unknown, number] } = {}) {
  const appels: Appel[] = [];
  let r = structuredClone(etat.reglages ?? REGLAGES());
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const headers = (init.headers ?? {}) as Record<string, string>;
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      appels.push({ url, method, body, hub: headers["X-Hub-Id"] ?? null });
      const json = (corps: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status }));
      if (url.endsWith("/me")) return json(ME);
      if (url.endsWith("/my/projects/7/settings")) return etat.refus ? json(...etat.refus) : json({ project_settings: r });
      if (method !== "GET" && etat.ecriture) return json(...etat.ecriture);
      if (method === "PATCH" && url.endsWith("/projects/7")) {
        r = { ...r, projet: { ...r.projet, ...(body.access ? { access: body.access } : {}), ...(body.status ? { archived: body.status === "archived" } : {}), ...(body.name ? { name: body.name } : {}) } };
        return json({ project: { id: 7 } });
      }
      if (method === "PATCH" && /\/projects\/7\/tools\/(\d+)$/.test(url)) {
        const outilId = Number(url.match(/tools\/(\d+)$/)?.[1]);
        r = { ...r, outils: r.outils.map((o) => (o.id === outilId ? { ...o, enabled: body.enabled } : o)) };
        return json({ tool: { id: outilId } });
      }
      if (method === "POST" && url.endsWith("/projects/7/trash")) return Promise.resolve(new Response(null, { status: 204 }));
      if (url.includes("/my/projects?vue=")) return json({ my_projects: { vue: "miens", hubs: [], projets: [] } });
      return json({}, 404);
    }),
  );
  return appels;
}

function renderPage(entree = "/projets/7/reglages") {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const statut = () => document.querySelector<HTMLElement>("p.sr-only[role=status]")!;

describe("Réglages du projet", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("nom et description partent ensemble, avec le hub du projet ; le succès est annoncé", async () => {
    const appels = stub();
    renderPage();
    const nom = await screen.findByRole("textbox", { name: "Nom" });
    expect(screen.getByRole("heading", { level: 1, name: "Réglages du projet" })).toHaveFocus();
    expect(screen.getByRole("link", { name: "Verger des Sources" })).toHaveAttribute("href", "/projets/7");
    fireEvent.change(nom, { target: { value: "Verger du Nord" } });
    const description = screen.getByRole("textbox", { name: "Description" });
    description.innerHTML = "<p>Un verger <strong>haute tige</strong> et une haie.</p>";
    fireEvent.input(description);
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(appels.find((a) => a.method === "PATCH")).toBeDefined());
    const patch = appels.find((a) => a.method === "PATCH")!;
    expect(patch.url).toMatch(/\/api\/v1\/projects\/7$/);
    expect(patch.hub).toBe("2");
    expect(patch.body).toMatchObject({ name: "Verger du Nord" });
    expect(String((patch.body as { description: string }).description)).toContain("haute tige");
    await waitFor(() => expect(statut()).toHaveTextContent("Nom et description enregistrés."));
  });

  it("sans nom : l'erreur est sur le champ, et rien ne part", async () => {
    const appels = stub();
    renderPage();
    const nom = await screen.findByRole("textbox", { name: "Nom" });
    fireEvent.change(nom, { target: { value: "  " } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Donne un nom au projet.");
    await waitFor(() => expect(nom).toHaveFocus());
    expect(nom).toHaveAttribute("aria-invalid", "true");
    expect(nom).toHaveAccessibleDescription("Donne un nom au projet.");
    expect(appels.some((a) => a.method === "PATCH")).toBe(false);
  });

  it("un simple renommage n'envoie pas la description : rien de ce que l'éditeur ne sait pas garder ne se perd", async () => {
    const appels = stub();
    renderPage();
    const nom = await screen.findByRole("textbox", { name: "Nom" });
    fireEvent.change(nom, { target: { value: "Verger du Nord" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(appels.find((a) => a.method === "PATCH")?.body).toEqual({ name: "Verger du Nord" }));
    await waitFor(() => expect(statut()).toHaveTextContent("Nom enregistré."));
  });

  it("une description à pièces jointes ne s'édite pas ici : seul le nom part", async () => {
    const appels = stub({ reglages: REGLAGES({}, { description_editable: false, description_html: null }) });
    renderPage();
    await screen.findByRole("textbox", { name: "Nom" });
    expect(screen.getByText(/La description porte des pièces jointes ou une mise en forme/)).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(appels.find((a) => a.method === "PATCH")?.body).toEqual({ name: "Verger des Sources" }));
    await waitFor(() => expect(statut()).toHaveTextContent("Nom enregistré."));
  });

  it("l'accès bascule, le bouton garde le focus et dit le nouvel état", async () => {
    const appels = stub();
    renderPage();
    const section = await screen.findByRole("region", { name: "Accès" });
    expect(section).toHaveTextContent("Ce projet est sur invitation. Seules les personnes du projet y ont accès.");
    const b = within(section).getByRole("button", { name: "Passer en accès à tout le hub" });
    b.focus();
    fireEvent.click(b);
    await waitFor(() => expect(within(section).getByRole("button", { name: "Passer sur invitation" })).toHaveFocus());
    expect(appels.find((a) => a.method === "PATCH")?.body).toEqual({ access: "all_access" });
    await waitFor(() => expect(statut()).toHaveTextContent("Le projet est maintenant accessible à tout le hub."));
  });

  it("le QG : pas de bascule d'accès, pas d'archivage", async () => {
    stub({ reglages: REGLAGES({ peut_archiver: false, peut_jeter: false }, { hq: true }) });
    renderPage();
    const section = await screen.findByRole("region", { name: "Accès" });
    expect(within(section).queryByRole("button")).not.toBeInTheDocument();
    expect(section).toHaveTextContent("son accès ne se change pas");
    expect(screen.queryByRole("region", { name: "Archiver ou jeter" })).not.toBeInTheDocument();
  });

  it("un onglet s'affiche ou se masque d'un geste, annoncé", async () => {
    const appels = stub();
    renderPage();
    const onglets = await screen.findByRole("region", { name: "Onglets" });
    const docs = within(onglets).getByRole("checkbox", { name: "Afficher Docs et fichiers" });
    expect(docs).not.toBeChecked();
    fireEvent.click(docs);
    await waitFor(() => expect(within(onglets).getByRole("checkbox", { name: "Afficher Docs et fichiers" })).toBeChecked());
    const patch = appels.find((a) => a.method === "PATCH")!;
    expect(patch.url).toMatch(/\/projects\/7\/tools\/72$/);
    expect(patch.body).toEqual({ enabled: true });
    expect(patch.hub).toBe("2");
    await waitFor(() => expect(statut()).toHaveTextContent("Docs et fichiers affiché."));
  });

  it("archiver demande confirmation, puis le focus va à Désarchiver ; Annuler le rend à Archiver", async () => {
    const appels = stub();
    renderPage();
    const fin = await screen.findByRole("region", { name: "Archiver ou jeter" });
    fireEvent.click(within(fin).getByRole("button", { name: "Archiver" }));
    const groupe = within(fin).getByRole("group", { name: "Archiver ce projet ?" });
    fireEvent.click(within(groupe).getByRole("button", { name: "Annuler" }));
    await attendreFocus("button", { name: "Archiver" });

    fireEvent.click(within(fin).getByRole("button", { name: "Archiver" }));
    fireEvent.click(within(within(fin).getByRole("group", { name: "Archiver ce projet ?" })).getByRole("button", { name: "Archiver" }));
    await attendreFocus("button", { name: "Désarchiver" });
    expect(appels.find((a) => a.method === "PATCH")?.body).toEqual({ status: "archived" });
    await waitFor(() => expect(statut()).toHaveTextContent("Projet archivé."));

    fireEvent.click(within(fin).getByRole("button", { name: "Désarchiver" }));
    await attendreFocus("button", { name: "Archiver" });
    expect(appels.filter((a) => a.method === "PATCH").at(-1)?.body).toEqual({ status: "active" });
  });

  it("la corbeille n'est offerte qu'à l'admin du hub, confirmée avec son délai, puis retour aux projets", async () => {
    const appels = stub({ reglages: REGLAGES({ peut_jeter: true }) });
    const router = renderPage();
    const fin = await screen.findByRole("region", { name: "Archiver ou jeter" });
    fireEvent.click(within(fin).getByRole("button", { name: "Mettre le projet à la corbeille" }));
    const groupe = within(fin).getByRole("group", { name: /pendant 30 jours/ });
    fireEvent.click(within(groupe).getByRole("button", { name: "Mettre à la corbeille" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets"));
    const post = appels.find((a) => a.method === "POST")!;
    expect(post.url).toMatch(/\/projects\/7\/trash$/);
    expect(post.hub).toBe("2");
    await waitFor(() => expect(screen.getAllByRole("status").some((s) => s.textContent === "« Verger des Sources » est à la corbeille.")).toBe(true));
  });

  it("sans corbeille pour un admin du projet", async () => {
    stub();
    renderPage();
    const fin = await screen.findByRole("region", { name: "Archiver ou jeter" });
    expect(within(fin).queryByRole("button", { name: "Mettre le projet à la corbeille" })).not.toBeInTheDocument();
  });

  it("un Membre du projet : les réglages sont fermés, avec le chemin du retour", async () => {
    stub({ refus: [{ error: { code: "project_admins_only" } }, 403] });
    renderPage();
    expect(await screen.findByText(/Seuls les admins du projet, ou du hub, ouvrent ses réglages./)).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Revenir au projet" })).toHaveAttribute("href", "/projets/7");
  });

  it("un refus du serveur se dit en alerte, en français", async () => {
    stub({ ecriture: [{ error: { code: "project_admins_only" } }, 403] });
    renderPage();
    const section = await screen.findByRole("region", { name: "Accès" });
    fireEvent.click(within(section).getByRole("button", { name: "Passer en accès à tout le hub" }));
    expect(await within(section).findByRole("alert")).toHaveTextContent("Seuls les admins du projet, ou du hub, changent ses réglages.");
  });
});
