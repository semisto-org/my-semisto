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
    { id: 1, name: "Léa Martin", email: "lea@exemple.org", role: "member", createur: false, moi: true, admin_hub: false, sourdine: false, groupes: [], retrait: null },
    { id: 2, name: "Julie Durand", email: "julie@exemple.org", role: "admin", createur: true, moi: false, admin_hub: false, sourdine: false, groupes: [], retrait: "not_allowed" },
    { id: 3, name: "Marc Lenoir", email: "marc@exemple.org", role: "member", createur: false, moi: false, admin_hub: true, sourdine: false, groupes: [], retrait: "not_allowed" },
  ],
  mes_notifications: true,
  peut_ajouter: true,
  admin_du_hub: false,
  candidats: [
    { id: 5, name: "Camille Candidate" },
    { id: 6, name: "Zoé Zèbre" },
  ],
  admins_du_hub: [{ id: 9, name: "Alix Admin" }],
  groupes_du_hub: [
    { id: 11, name: "Cercle design", handle: "cercle-design", lie: false, membres: 2, derives_ici: 0, apercu: ["Camille Candidate", "Zoé Zèbre"] },
    { id: 12, name: "Équipe verger", handle: "equipe-verger", lie: true, membres: 1, derives_ici: 1, apercu: ["Marc Lenoir"] },
  ],
  peut_gerer_groupes: false,
  peut_changer_acces: false,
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
        etat = { ...etat, candidats: etat.candidats.filter((x) => x.id !== c.id), membres: [...etat.membres, { id: c.id, name: c.name, email: `${c.id}@exemple.org`, role: "member", createur: false, moi: false, admin_hub: false, sourdine: false, groupes: [], retrait: "not_allowed" }] };
        return json({ added: c.id }, 201);
      }
      if (method === "POST" && url.endsWith("/projects/7/invitations")) return json({ added: [...body.user_ids, 99], failed: ["pas-une-adresse"] }, 201);
      if (method === "PATCH" && /members\/(\d+)\/role$/.test(url)) {
        const uid = Number(url.match(/members\/(\d+)\/role$/)?.[1]);
        etat = { ...etat, membres: etat.membres.map((m) => (m.id === uid ? { ...m, role: body.role } : m)) };
        return json({ projet: {} });
      }
      if (method === "PATCH" && url.endsWith("/projects/7/notifications")) {
        etat = { ...etat, mes_notifications: body.notify };
        return json({ project_id: 7, notify: body.notify });
      }
      if (method === "DELETE" && /hub_settings\/groups\/\d+\/members\/\d+$/.test(url)) {
        const [, gid, uid] = url.match(/groups\/(\d+)\/members\/(\d+)$/)!.map(Number);
        etat = {
          ...etat,
          membres: etat.membres.map((m) => (m.id === uid ? { ...m, groupes: m.groupes.filter((g) => g.id !== gid) } : m)),
        };
        return Promise.resolve(new Response(null, { status: 204 }));
      }
      if (method === "DELETE" && /people\/\d+$/.test(url)) {
        const uid = Number(url.match(/people\/(\d+)$/)?.[1]);
        etat = { ...etat, membres: etat.membres.filter((m) => m.id !== uid) };
        return Promise.resolve(new Response(null, { status: 204 }));
      }
      if (method === "PATCH" && url.endsWith("/my/projects/7/people/access")) {
        etat = { ...etat, projet: { ...etat.projet, access: body.access } };
        return json({ project_people: etat });
      }
      if (method === "POST" && url.endsWith("/hub_settings/groups")) {
        etat = { ...etat, groupes_du_hub: [...etat.groupes_du_hub, { id: 13, name: body.name, handle: "nouveau", lie: false, membres: 0, derives_ici: 0, apercu: [] }] };
        return json({ group: { id: 13 } }, 201);
      }
      if (method === "POST" && url.endsWith("/projects/7/groups")) {
        etat = { ...etat, groupes_du_hub: etat.groupes_du_hub.map((g) => (g.id === body.group_id ? { ...g, lie: true } : g)) };
        return json({ linked: body.group_id }, 201);
      }
      if (method === "DELETE" && /\/projects\/7\/groups\/(\d+)$/.test(url)) {
        const gid = Number(url.match(/groups\/(\d+)$/)?.[1]);
        etat = { ...etat, groupes_du_hub: etat.groupes_du_hub.map((g) => (g.id === gid ? { ...g, lie: false } : g)) };
        return Promise.resolve(new Response(null, { status: 204 }));
      }
      if (method === "POST" && url.endsWith("/mutes")) {
        etat = { ...etat, membres: etat.membres.map((m) => (m.id === body.muted_id ? { ...m, sourdine: true } : m)) };
        return json({ muted: true }, 201);
      }
      if (method === "DELETE" && /\/mutes\/(\d+)$/.test(url)) {
        const uid = Number(url.match(/mutes\/(\d+)$/)?.[1]);
        etat = { ...etat, membres: etat.membres.map((m) => (m.id === uid ? { ...m, sourdine: false } : m)) };
        return json({ muted: false });
      }
      if (method === "POST" && url.endsWith("/my/messaging/pings")) return json({ conversation: { lieu: "direct", id: 55 } }, 201);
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
    expect(within(julie).queryByRole("button", { name: /Retirer|Quitter/ })).not.toBeInTheDocument();
    // Le nom ouvre la fiche de la personne (v1 person_cards).
    expect(within(julie).getByRole("button", { name: "Julie Durand" })).toHaveAttribute("aria-haspopup", "dialog");
    expect(within(liste).queryByRole("group", { name: /^Rôle de / })).not.toBeInTheDocument();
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
    fireEvent.click(within(within(ajout).getByRole("group", { name: "Rôle dans le hub d'un nouveau compte" })).getByRole("button", { name: "Admin" }));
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
    const role = await screen.findByRole("group", { name: "Rôle de Marc Lenoir dans le projet" });
    fireEvent.click(within(role).getByRole("button", { name: "Admin du projet" }));
    await waitFor(() => expect(statut()).toHaveTextContent("Marc Lenoir est maintenant admin du projet."));
    const patch = appels.find((a) => a.method === "PATCH")!;
    expect(patch.url).toMatch(/\/my\/hub\/reglages\/projets\/7\/members\/3\/role$/);
    expect(patch.body).toEqual({ role: "admin" });
    expect(patch.hub).toBe("3");
  });

  it("retirer quelqu'un : confirmation, puis le focus va au titre de la liste ; Annuler rend le focus au bouton", async () => {
    const d = DONNEES({ admin_du_hub: true, admins_du_hub: [] });
    d.membres[2]!.retrait = null;
    const appels = stub(d);
    renderPage();
    const liste = await screen.findByRole("region", { name: "Membres du projet" });
    fireEvent.click(within(liste).getByRole("button", { name: /Retirer\s*Marc Lenoir\s*du projet/ }));
    fireEvent.click(within(within(liste).getByRole("group", { name: /Retirer Marc Lenoir de ce projet/ })).getByRole("button", { name: "Annuler" }));
    await attendreFocus("button", { name: /Retirer\s*Marc Lenoir\s*du projet/ });

    fireEvent.click(within(liste).getByRole("button", { name: /Retirer\s*Marc Lenoir\s*du projet/ }));
    fireEvent.click(within(within(liste).getByRole("group", { name: /Retirer Marc Lenoir de ce projet/ })).getByRole("button", { name: "Retirer" }));
    await attendreFocus("heading", { name: "Membres du projet" });
    expect(appels.find((a) => a.method === "DELETE")?.url).toMatch(/\/projects\/7\/people\/3$/);
    await waitFor(() => expect(statut()).toHaveTextContent("Marc Lenoir est retiré·e du projet."));
    await waitFor(() => expect(within(liste).queryByText("Marc Lenoir")).not.toBeInTheDocument());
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
    d.membres[1]!.groupes = [{ id: 12, name: "Équipe verger" }];
    stub(d);
    renderPage();
    const liste = await screen.findByRole("region", { name: "Membres du projet" });
    expect(within(liste).queryByRole("button", { name: /Quitter|Retirer .* du projet/ })).not.toBeInTheDocument();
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

  it("le propriétaire et soi-même : ni sélecteur de rôle ni « Retirer » ; l'admin du hub est dit à part, avec le lien vers les réglages du hub", async () => {
    const d = DONNEES({ admin_du_hub: true, admins_du_hub: [] });
    d.membres[1]!.retrait = "owner";
    stub(d);
    renderPage();
    const liste = await screen.findByRole("region", { name: "Membres du projet" });
    const julie = within(liste).getByText("Julie Durand").closest("li")!;
    expect(within(julie).queryByRole("group", { name: /^Rôle de / })).not.toBeInTheDocument();
    expect(within(julie).queryByRole("button", { name: /Retirer|Quitter/ })).not.toBeInTheDocument();
    expect(within(julie).getByText("Admin du projet")).toBeInTheDocument();
    const lea = within(liste).getByText("Léa Martin").closest("li")!;
    expect(within(lea).queryByRole("group", { name: /^Rôle de / })).not.toBeInTheDocument();
    expect(within(lea).getByText("Membre")).toBeInTheDocument();
    const marc = within(liste).getByText("Marc Lenoir").closest("li")!;
    expect(within(marc).getByText("Admin du hub")).toBeInTheDocument();
    expect(within(within(marc).getByRole("group", { name: "Rôle de Marc Lenoir dans le projet" })).getByRole("button", { name: "Membre" })).toHaveAttribute("aria-pressed", "true");
    expect(within(liste).getByRole("link", { name: "Changer le rôle dans le hub" })).toHaveAttribute("href", "/hub/reglages/personnes");
  });

  it("un membre ne voit pas le lien des réglages du hub ; les admins à qui demander se lisent « A, B et C »", async () => {
    stub(DONNEES({ admins_du_hub: [{ id: 9, name: "Alix Admin" }, { id: 10, name: "Bea Bos" }, { id: 11, name: "Cleo Cap" }] }));
    renderPage();
    await screen.findByRole("region", { name: "Membres du projet" });
    expect(screen.queryByRole("link", { name: "Changer le rôle dans le hub" })).not.toBeInTheDocument();
    expect(screen.getByText(/Seuls les admins du hub ajoutent ou retirent quelqu'un ici\..*demande à Alix Admin, Bea Bos et Cleo Cap\./)).toBeInTheDocument();
  });

  it("mes notifications pour ce projet se coupent et se rallument, annoncé, avec le hub du projet", async () => {
    const appels = stub();
    renderPage();
    const interrupteur = await screen.findByRole("switch", { name: "Notifications de ce projet" });
    expect(interrupteur).toHaveTextContent("Notifications activées");
    expect(interrupteur).toHaveAttribute("aria-checked", "true");
    fireEvent.click(interrupteur);
    await waitFor(() => expect(statut()).toHaveTextContent("Notifications désactivées pour ce projet."));
    const patch = appels.find((a) => a.method === "PATCH")!;
    expect(patch.url).toMatch(/\/projects\/7\/notifications$/);
    expect(patch.body).toEqual({ notify: false });
    expect(patch.hub).toBe("3");
    await waitFor(() => expect(screen.getByRole("switch", { name: "Notifications de ce projet" })).toHaveAttribute("aria-checked", "false"));
    expect(screen.getByRole("switch", { name: "Notifications de ce projet" })).toHaveTextContent("Notifications désactivées");
  });

  it("qui n'est pas membre n'a pas de réglage de notifications", async () => {
    stub(DONNEES({ mes_notifications: null }));
    renderPage();
    await screen.findByRole("region", { name: "Membres du projet" });
    expect(screen.queryByRole("switch")).not.toBeInTheDocument();
  });

  it("l'admin du hub bascule l'accès après confirmation, annoncé, le focus revient au bouton", async () => {
    const appels = stub(DONNEES({ peut_changer_acces: true, admin_du_hub: true }));
    renderPage();
    const bascule = await screen.findByRole("button", { name: "Passer en accès à tout le hub" });
    fireEvent.click(bascule);
    const groupe = await screen.findByRole("group", { name: /Ouvrir ce projet à tout le hub/ });
    fireEvent.click(within(groupe).getByRole("button", { name: "Ouvrir à tout le hub" }));
    await waitFor(() => expect(statut()).toHaveTextContent("Le projet est maintenant accessible à tout le hub."));
    const patch = appels.find((a) => a.method === "PATCH" && a.url.endsWith("/people/access"))!;
    expect(patch.body).toEqual({ access: "all_access" });
    expect(patch.hub).toBe("3");
    const retour = await screen.findByRole("button", { name: "Passer sur invitation" });
    await waitFor(() => expect(retour).toHaveFocus());
  });

  it("Annuler la bascule ne change rien ; sans droit, pas de bascule", async () => {
    const appels = stub(DONNEES({ peut_changer_acces: true }));
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Passer en accès à tout le hub" }));
    fireEvent.click(screen.getByRole("button", { name: "Annuler" }));
    expect(appels.some((a) => a.method === "PATCH")).toBe(false);
    await waitFor(() => expect(screen.getByRole("button", { name: "Passer en accès à tout le hub" })).toHaveFocus());
    cleanup();
    stub(DONNEES());
    renderPage();
    await screen.findByRole("region", { name: "Membres du projet" });
    expect(screen.queryByRole("button", { name: /Passer/ })).not.toBeInTheDocument();
  });

  it("un refus de la bascule se dit en alerte", async () => {
    stub(DONNEES({ peut_changer_acces: true }), { "PATCH /my/projects/7/people/access": [{ error: { code: "forbidden" } }, 403] });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Passer en accès à tout le hub" }));
    fireEvent.click(screen.getByRole("button", { name: "Ouvrir à tout le hub" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Seul·e un·e admin du hub change l'accès");
  });

  it("les groupes : lecture pour un membre, recherche par nom", async () => {
    stub();
    renderPage();
    const region = await screen.findByRole("region", { name: "Groupes" });
    expect(within(region).getByText("Cercle design")).toBeInTheDocument();
    expect(within(region).getByText("Dans ce projet")).toBeInTheDocument();
    expect(within(region).queryByRole("button", { name: /au projet|du projet/ })).not.toBeInTheDocument();
    expect(within(region).queryByLabelText("Nouveau groupe")).not.toBeInTheDocument();
    fireEvent.change(within(region).getByRole("searchbox", { name: "Chercher un groupe" }), { target: { value: "verger" } });
    expect(within(region).queryByText("Cercle design")).not.toBeInTheDocument();
    expect(within(region).getByText("Équipe verger")).toBeInTheDocument();
    fireEvent.change(within(region).getByRole("searchbox"), { target: { value: "zzz" } });
    expect(within(region).getByText("Aucun groupe ne correspond.")).toBeInTheDocument();
  });

  it("l'admin du hub lie un groupe puis le délie, avec confirmation, et le hub du projet", async () => {
    const appels = stub(DONNEES({ peut_gerer_groupes: true, admin_du_hub: true }));
    renderPage();
    const region = await screen.findByRole("region", { name: "Groupes" });
    fireEvent.click(within(region).getByRole("button", { name: /Ajouter au projet\s*: Cercle design/ }));
    fireEvent.click(within(region).getByRole("button", { name: "Ajouter le groupe" }));
    await waitFor(() => expect(statut()).toHaveTextContent("Le groupe « Cercle design » est ajouté au projet."));
    const post = appels.find((a) => a.method === "POST" && a.url.endsWith("/projects/7/groups"))!;
    expect(post.body).toEqual({ group_id: 11 });
    expect(post.hub).toBe("3");
    const retirer = await within(region).findByRole("button", { name: /Retirer du projet\s*: Cercle design/ });
    await waitFor(() => expect(retirer).toHaveFocus());
    fireEvent.click(retirer);
    fireEvent.click(within(region).getByRole("button", { name: "Retirer le groupe" }));
    await waitFor(() => expect(statut()).toHaveTextContent("Le groupe « Cercle design » est retiré du projet."));
    expect(appels.some((a) => a.method === "DELETE" && a.url.endsWith("/projects/7/groups/11"))).toBe(true);
  });

  it("projet ouvert à tout le hub : les groupes se lisent sans bouton", async () => {
    stub(DONNEES({ peut_gerer_groupes: true, projet: { id: 7, name: "Verger des Sources", hub_id: 3, access: "all_access", hq: false } }));
    renderPage();
    const region = await screen.findByRole("region", { name: "Groupes" });
    expect(within(region).getByText(/ouvert à tout le hub/)).toBeInTheDocument();
    expect(within(region).queryByRole("button", { name: /au projet|du projet/ })).not.toBeInTheDocument();
  });

  it("l'admin du hub crée un groupe ; un nom vide est refusé sur le champ", async () => {
    const appels = stub(DONNEES({ peut_gerer_groupes: true }));
    renderPage();
    const region = await screen.findByRole("region", { name: "Groupes" });
    fireEvent.click(within(region).getByRole("button", { name: "Créer" }));
    const champ = within(region).getByLabelText("Nouveau groupe");
    expect(champ).toHaveAttribute("aria-invalid", "true");
    expect(champ).toHaveFocus();
    expect(appels.some((a) => a.method === "POST")).toBe(false);
    fireEvent.change(champ, { target: { value: "Les semis" } });
    fireEvent.click(within(region).getByRole("button", { name: "Créer" }));
    await waitFor(() => expect(statut()).toHaveTextContent("Le groupe « Les semis » est créé."));
    expect(appels.find((a) => a.url.endsWith("/hub_settings/groups"))!.body).toEqual({ name: "Les semis" });
    expect(await within(region).findByText("Les semis")).toBeInTheDocument();
  });

  it("la sourdine d'une personne se met et se lève, annoncée ; jamais sur soi", async () => {
    const appels = stub();
    renderPage();
    const liste = await screen.findByRole("region", { name: "Membres du projet" });
    const toi = within(liste).getByText("Léa Martin").closest("li")!;
    expect(within(toi).queryByRole("button", { name: /Sourdine/ })).not.toBeInTheDocument();
    const julie = within(liste).getByText("Julie Durand").closest("li")!;
    fireEvent.click(within(julie).getByRole("button", { name: /Sourdine pour Julie Durand/ }));
    await waitFor(() => expect(statut()).toHaveTextContent("Julie Durand est en sourdine."));
    expect(appels.find((a) => a.method === "POST" && a.url.endsWith("/mutes"))!.body).toEqual({ muted_id: 2 });
    const bouton = await within(liste).findByRole("button", { name: /Sourdine pour Julie Durand/ });
    await waitFor(() => expect(bouton).toHaveAttribute("aria-pressed", "true"));
    fireEvent.click(bouton);
    await waitFor(() => expect(statut()).toHaveTextContent("Les notifications de Julie Durand sont réactivées."));
  });

  it("écrire à une personne ouvre la conversation directe dans le hub du projet", async () => {
    const appels = stub();
    const router = renderPage();
    const liste = await screen.findByRole("region", { name: "Membres du projet" });
    const julie = within(liste).getByText("Julie Durand").closest("li")!;
    fireEvent.click(within(julie).getByRole("button", { name: "Écrire à Julie Durand" }));
    await waitFor(() => expect(router.state.location.pathname).toMatch(/messag/));
    const post = appels.find((a) => a.url.endsWith("/my/messaging/pings"))!;
    expect(post.body).toEqual({ user_ids: [2] });
    expect(post.hub).toBe("3");
  });

  it("l'adresse e-mail de chaque membre se lit sous son nom", async () => {
    stub();
    renderPage();
    const liste = await screen.findByRole("region", { name: "Membres du projet" });
    const julie = within(liste).getByText("Julie Durand").closest("li")!;
    const adresse = within(julie).getByText("julie@exemple.org");
    expect(adresse.className).toContain("[overflow-wrap:anywhere]");
  });

  const AVEC_GROUPE = () =>
    DONNEES({
      admin_du_hub: true,
      membres: DONNEES().membres.map((m) => (m.id === 3 ? { ...m, groupes: [{ id: 12, name: "Équipe verger" }], retrait: "carried_by_groups" as const } : m)),
    });

  it("un admin du hub sort la personne du groupe, après confirmation, et la liste se relit", async () => {
    const appels = stub(AVEC_GROUPE());
    renderPage();
    const liste = await screen.findByRole("region", { name: "Membres du projet" });
    const marc = within(liste).getByText("Marc Lenoir").closest("li")!;
    fireEvent.click(within(marc).getByRole("button", { name: /Retirer Marc Lenoir du groupe « Équipe verger »/ }));
    expect(appels.some((a) => a.method === "DELETE")).toBe(false);
    const confirmation = within(marc).getByRole("group", { name: /Sortir Marc Lenoir du groupe/ });
    fireEvent.click(within(confirmation).getByRole("button", { name: "Sortir du groupe" }));
    await waitFor(() => expect(statut()).toHaveTextContent("Marc Lenoir est sorti·e du groupe « Équipe verger »."));
    const appel = appels.find((a) => a.method === "DELETE" && a.url.endsWith("/hub_settings/groups/12/members/3"))!;
    expect(appel.hub).toBe("3");
    await waitFor(() => expect(within(liste).queryByRole("button", { name: /du groupe « Équipe verger »/ })).not.toBeInTheDocument());
    await attendreFocus("heading", { name: "Membres du projet" });
  });

  it("annuler la sortie du groupe rend le focus au bouton ; hors admin du hub, pas de geste", async () => {
    stub(AVEC_GROUPE());
    renderPage();
    const liste = await screen.findByRole("region", { name: "Membres du projet" });
    const marc = within(liste).getByText("Marc Lenoir").closest("li")!;
    fireEvent.click(within(marc).getByRole("button", { name: /Retirer Marc Lenoir du groupe/ }));
    fireEvent.click(within(marc).getByRole("button", { name: "Annuler" }));
    await attendreFocus("button", { name: /Retirer Marc Lenoir du groupe/ });
    cleanup();

    stub(DONNEES({ membres: AVEC_GROUPE().membres }));
    renderPage();
    const liste2 = await screen.findByRole("region", { name: "Membres du projet" });
    expect(within(liste2).queryByRole("button", { name: /du groupe « Équipe verger »/ })).not.toBeInTheDocument();
  });

  it("le refus member_protected du serveur est dit avec ses raisons", async () => {
    stub(AVEC_GROUPE(), {
      "DELETE /hub_settings/groups/12/members/3": [{ error: { code: "member_protected", messages: ["Le projet Verger resterait sans membre humain."] } }, 422],
    });
    renderPage();
    const liste = await screen.findByRole("region", { name: "Membres du projet" });
    const marc = within(liste).getByText("Marc Lenoir").closest("li")!;
    fireEvent.click(within(marc).getByRole("button", { name: /Retirer Marc Lenoir du groupe/ }));
    fireEvent.click(within(marc).getByRole("button", { name: "Sortir du groupe" }));
    const alerte = await within(liste).findByRole("alert");
    expect(alerte).toHaveTextContent("Le projet Verger resterait sans membre humain.");
    await attendreFocus("button", { name: /Retirer Marc Lenoir du groupe/ });
  });

  it("le bouton de sourdine garde un nom stable sans deux-points ; aria-pressed porte l'état", async () => {
    stub();
    renderPage();
    const liste = await screen.findByRole("region", { name: "Membres du projet" });
    const julie = within(liste).getByText("Julie Durand").closest("li")!;
    const bouton = within(julie).getByRole("button", { name: "Sourdine pour Julie Durand" });
    expect(bouton).toHaveAttribute("aria-pressed", "false");
    fireEvent.click(bouton);
    await waitFor(() => expect(within(liste).getByRole("button", { name: "Sourdine pour Julie Durand" })).toHaveAttribute("aria-pressed", "true"));
  });
});
