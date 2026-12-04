import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { PersonnesDuProjet } from "../../api/projectPeople";
import { attendreFocus } from "../../test/attentes";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const DONNEES = (extra: Partial<PersonnesDuProjet> = {}): PersonnesDuProjet => ({
  projet: { id: 7, name: "Verger des Sources", hub_id: 3, access: "invite_only", hq: false },
  membres: [
    { id: 1, name: "Léa Martin", role: "member", createur: false, moi: true, groupes: [], retrait: null },
    { id: 2, name: "Julie Durand", role: "admin", createur: true, moi: false, groupes: [], retrait: "not_allowed" },
  ],
  peut_ajouter: true,
  admin_du_hub: false,
  candidats: [
    { id: 5, name: "Camille Candidate" },
    { id: 6, name: "Zoé Zèbre" },
  ],
  admins_du_hub: [{ id: 9, name: "Alix Admin" }],
  ...extra,
});

type Appel = { url: string; method: string; body: unknown; hub: string | null };

function stub(d: PersonnesDuProjet = DONNEES(), reponses: Record<string, [unknown, number]> = {}) {
  const appels: Appel[] = [];
  let etat = structuredClone(d);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const headers = (init.headers ?? {}) as Record<string, string>;
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      appels.push({ url, method, body, hub: headers["X-Hub-Id"] ?? null });
      const json = (corps: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status }));
      const cle = `${method} ${url.replace(/^.*\/api\/v1/, "")}`;
      if (reponses[cle]) return json(...reponses[cle]);
      if (url.endsWith("/me")) return json(ME);
      if (url.endsWith("/my/projects/7/people")) return json({ project_people: etat });
      if (method === "POST" && url.endsWith("/projects/7/people")) {
        const c = etat.candidats.find((x) => x.id === body.user_id)!;
        etat = { ...etat, candidats: etat.candidats.filter((x) => x.id !== c.id), membres: [...etat.membres, { id: c.id, name: c.name, role: "member", createur: false, moi: false, groupes: [], retrait: "not_allowed" }] };
        return json({ added: c.id }, 201);
      }
      if (method === "POST" && url.endsWith("/projects/7/invitations")) return json({ added: [...body.user_ids, 99], failed: ["pas-une-adresse"] }, 201);
      if (method === "PATCH" && /members\/(\d+)\/role$/.test(url)) {
        const uid = Number(url.match(/members\/(\d+)\/role$/)?.[1]);
        etat = { ...etat, membres: etat.membres.map((m) => (m.id === uid ? { ...m, role: body.role } : m)) };
        return json({ projet: {} });
      }
      if (method === "DELETE") {
        const uid = Number(url.match(/people\/(\d+)$/)?.[1]);
        etat = { ...etat, membres: etat.membres.filter((m) => m.id !== uid) };
        return Promise.resolve(new Response(null, { status: 204 }));
      }
      if (url.includes("/my/projects?vue=")) return json({ my_projects: { vue: "miens", hubs: [], projets: [] } });
      return json({}, 404);
    }),
  );
  return appels;
}

function renderPage() {
  const router = createMemoryRouter(routes, { initialEntries: ["/projets/7/personnes"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const statut = () => document.querySelector<HTMLElement>("p.sr-only[role=status]")!;

describe("Personnes du projet", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la liste : rôle, propriétaire, toi ; un membre ne règle ni rôle ni retrait d'autrui, et sait à qui demander", async () => {
    stub();
    renderPage();
    const liste = await screen.findByRole("region", { name: "Membres du projet" });
    expect(screen.getByRole("heading", { level: 1, name: "Personnes du projet" })).toHaveFocus();
    const julie = within(liste).getByText("Julie Durand").closest("li")!;
    expect(within(julie).getByText("Propriétaire")).toBeInTheDocument();
    expect(within(julie).getByText("Admin du projet")).toBeInTheDocument();
    expect(within(julie).queryByRole("button")).not.toBeInTheDocument();
    expect(within(liste).queryByRole("combobox")).not.toBeInTheDocument();
    expect(within(liste).getByText("(toi)")).toBeInTheDocument();
    expect(within(liste).getByRole("button", { name: "Quitter ce projet" })).toBeInTheDocument();
    expect(screen.getByText(/demande à Alix Admin/)).toBeInTheDocument();
    expect(screen.queryByLabelText("Inviter par e-mail")).not.toBeInTheDocument();
  });

  it("un membre ajoute des personnes du hub cherchées dans la liste, une requête chacune, avec le hub du projet", async () => {
    const appels = stub();
    renderPage();
    const ajout = await screen.findByRole("region", { name: "Ajouter des personnes" });
    fireEvent.change(within(ajout).getByRole("searchbox"), { target: { value: "cam" } });
    expect(within(ajout).queryByRole("button", { name: "Ajouter Zoé Zèbre" })).not.toBeInTheDocument();
    fireEvent.click(within(ajout).getByRole("button", { name: "Ajouter Camille Candidate" }));
    fireEvent.click(within(ajout).getByRole("button", { name: "Ajouter au projet" }));
    await waitFor(() => expect(statut()).toHaveTextContent("1 personne a été ajoutée au projet."));
    const post = appels.find((a) => a.method === "POST")!;
    expect(post.url).toMatch(/\/projects\/7\/people$/);
    expect(post.body).toEqual({ user_id: 5 });
    expect(post.hub).toBe("3");
    await waitFor(() => expect(within(screen.getByRole("region", { name: "Membres du projet" })).getByText("Camille Candidate")).toBeInTheDocument());
  });

  it("sans personne choisie : l'erreur est dite, le focus va à la recherche, rien ne part", async () => {
    const appels = stub();
    renderPage();
    const ajout = await screen.findByRole("region", { name: "Ajouter des personnes" });
    fireEvent.click(within(ajout).getByRole("button", { name: "Ajouter au projet" }));
    expect(await within(ajout).findByRole("alert")).toHaveTextContent("Choisis au moins une personne.");
    await waitFor(() => expect(within(ajout).getByRole("searchbox")).toHaveFocus());
    expect(appels.some((a) => a.method === "POST")).toBe(false);
  });

  it("l'admin du hub invite un lot avec e-mails, et l'adresse refusée est nommée", async () => {
    const appels = stub(DONNEES({ admin_du_hub: true, admins_du_hub: [] }));
    renderPage();
    const ajout = await screen.findByRole("region", { name: "Ajouter des personnes" });
    fireEvent.change(within(ajout).getByRole("searchbox"), { target: { value: "zo" } });
    fireEvent.click(within(ajout).getByRole("button", { name: "Ajouter Zoé Zèbre" }));
    fireEvent.change(within(ajout).getByLabelText("Inviter par e-mail"), { target: { value: "Nouvelle@exemple.org\npas-une-adresse" } });
    fireEvent.change(within(ajout).getByLabelText("Rôle dans le hub d'un nouveau compte"), { target: { value: "admin" } });
    fireEvent.click(within(ajout).getByRole("button", { name: "Ajouter au projet" }));
    await waitFor(() => expect(appels.find((a) => a.method === "POST")).toBeDefined());
    const post = appels.find((a) => a.method === "POST")!;
    expect(post.url).toMatch(/\/projects\/7\/invitations$/);
    expect(post.body).toEqual({ user_ids: [6], emails: ["nouvelle@exemple.org", "pas-une-adresse"], role: "admin" });
    expect(await within(ajout).findByRole("alert")).toHaveTextContent("Adresse invalide, ignorée : pas-une-adresse.");
    await waitFor(() => expect(statut()).toHaveTextContent("2 personnes ont été ajoutées au projet."));
  });

  it("l'admin du hub change un rôle dans le projet, annoncé", async () => {
    const appels = stub(DONNEES({ admin_du_hub: true, admins_du_hub: [] }));
    renderPage();
    const role = await screen.findByRole("combobox", { name: "Rôle de Léa Martin dans le projet" });
    fireEvent.change(role, { target: { value: "admin" } });
    await waitFor(() => expect(statut()).toHaveTextContent("Léa Martin est maintenant admin du projet."));
    const patch = appels.find((a) => a.method === "PATCH")!;
    expect(patch.url).toMatch(/\/my\/hub\/reglages\/projets\/7\/members\/1\/role$/);
    expect(patch.body).toEqual({ role: "admin" });
    expect(patch.hub).toBe("3");
  });

  it("retirer quelqu'un : confirmation, puis le focus va au titre de la liste ; Annuler rend le focus au bouton", async () => {
    const d = DONNEES({ admin_du_hub: true, admins_du_hub: [] });
    d.membres[1]!.retrait = null;
    const appels = stub(d);
    renderPage();
    const liste = await screen.findByRole("region", { name: "Membres du projet" });
    fireEvent.click(within(liste).getByRole("button", { name: /Retirer\s*Julie Durand\s*du projet/ }));
    fireEvent.click(within(within(liste).getByRole("group", { name: /Retirer Julie Durand de ce projet/ })).getByRole("button", { name: "Annuler" }));
    await attendreFocus("button", { name: /Retirer\s*Julie Durand\s*du projet/ });

    fireEvent.click(within(liste).getByRole("button", { name: /Retirer\s*Julie Durand\s*du projet/ }));
    fireEvent.click(within(within(liste).getByRole("group", { name: /Retirer Julie Durand de ce projet/ })).getByRole("button", { name: "Retirer" }));
    await attendreFocus("heading", { name: "Membres du projet" });
    expect(appels.find((a) => a.method === "DELETE")?.url).toMatch(/\/projects\/7\/people\/2$/);
    await waitFor(() => expect(statut()).toHaveTextContent("Julie Durand est retiré·e du projet."));
    await waitFor(() => expect(within(liste).queryByText("Julie Durand")).not.toBeInTheDocument());
  });

  it("se retirer ramène à la liste des projets, annoncé", async () => {
    stub();
    const router = renderPage();
    const liste = await screen.findByRole("region", { name: "Membres du projet" });
    fireEvent.click(within(liste).getByRole("button", { name: "Quitter ce projet" }));
    fireEvent.click(within(within(liste).getByRole("group", { name: "Te retirer de ce projet ?" })).getByRole("button", { name: "Me retirer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets"));
    await waitFor(() => expect(screen.getAllByRole("status").some((s) => s.textContent === "Tu as quitté « Verger des Sources ».")).toBe(true));
  });

  it("ce que le serveur refuserait est dit d'avance, à la place du bouton", async () => {
    const d = DONNEES({ admin_du_hub: true, admins_du_hub: [] });
    d.membres[0]!.retrait = "last_project_admin";
    d.membres[1]!.retrait = "carried_by_groups";
    d.membres[1]!.groupes = ["Équipe verger"];
    stub(d);
    renderPage();
    const liste = await screen.findByRole("region", { name: "Membres du projet" });
    expect(within(liste).queryByRole("button", { name: /Quitter|Retirer/ })).not.toBeInTheDocument();
    expect(within(liste).getByText("Tu es le dernier admin de ce projet : nomme d'abord quelqu'un d'autre admin du projet.")).toBeInTheDocument();
    expect(within(liste).getAllByText("Accès par le groupe « Équipe verger ».").length).toBeGreaterThan(0);
  });

  it("un lecteur n'a pas de formulaire d'ajout", async () => {
    stub(DONNEES({ peut_ajouter: false, candidats: [] }));
    renderPage();
    await screen.findByRole("region", { name: "Membres du projet" });
    expect(screen.queryByRole("region", { name: "Ajouter des personnes" })).not.toBeInTheDocument();
  });

  it("un refus du serveur se dit en alerte", async () => {
    stub(DONNEES(), { "POST /projects/7/people": [{ error: { code: "user_not_in_hub" } }, 422] });
    renderPage();
    const ajout = await screen.findByRole("region", { name: "Ajouter des personnes" });
    fireEvent.change(within(ajout).getByRole("searchbox"), { target: { value: "cam" } });
    fireEvent.click(within(ajout).getByRole("button", { name: "Ajouter Camille Candidate" }));
    fireEvent.click(within(ajout).getByRole("button", { name: "Ajouter au projet" }));
    expect(await within(ajout).findByRole("alert")).toHaveTextContent("Cette personne ne fait pas partie du hub.");
  });
});
