import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Personne, ReglagesPersonnes } from "../../api/hubReglages";
import { repondreSommaireVide } from "../../test/sommaireVide";
import { attendreFocus } from "../../test/attentes";

const me = (role: string) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role, default: true }],
    grants: [],
  },
});

const personne = (x: Partial<Personne> & Pick<Personne, "membership_id" | "user_id" | "nom" | "email">): Personne => ({
  role: "member", projects_access: "all", seul_admin: false, moi: false, avatar_url: null, vu: "Vu en ligne : jamais", lentilles: [], ...x,
});

const BASE: ReglagesPersonnes = {
  hub: { id: 1, nom: "Semisto Wallonie" },
  navigation: [
    { cle: "hub", libelle: "Le hub", entrees: [{ cle: "general", libelle: "Général", url: "/hub_settings" }, { cle: "conges", libelle: "Congés scolaires", url: "/app/conges-scolaires" }] },
    { cle: "personnes", libelle: "Personnes", entrees: [{ cle: "personnes", libelle: "Personnes et rôles", url: "/app/hub/reglages/personnes" }, { cle: "groupes", libelle: "Groupes", url: "/app/hub/reglages/groupes" }] },
  ],
  personnes: [
    personne({ membership_id: 11, user_id: 1, nom: "Léa Martin", email: "lea@exemple.org", role: "admin", seul_admin: true, moi: true, lentilles: ["administratio"] }),
    personne({ membership_id: 12, user_id: 2, nom: "Tom Dupont", email: "tom@exemple.org", vu: "Vu en ligne : il y a 3 jours" }),
    personne({ membership_id: 13, user_id: 3, nom: "Zoé Leroy", email: "zoe@exemple.org" }),
  ],
  lentilles: [
    { cle: "financio", libelle: "Finances" },
    { cle: "administratio", libelle: "Administratif" },
    { cle: "contacto", libelle: "Contacts" },
    { cle: "conceptio", libelle: "Design Labs Dashboard" },
    { cle: "academio", libelle: "Academy" },
  ],
  projets: [{ id: 100, nom: "Forêt comestible de Namur", couleur: "#234766" }, { id: 101, nom: "Verger partagé", couleur: "#ef9b0d" }],
  periode_calme: false,
};

type Appel = { url: string; method: string; body?: unknown };
type Reponses = Record<string, [unknown, number, ((e: ReglagesPersonnes) => void)?]>;

function stub({ role = "admin", etat = structuredClone(BASE), reponses = {} as Reponses } = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      appels.push({ url, method, body: init?.body ? JSON.parse(String(init.body)) : undefined });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(role));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const r = reponses[`${method} ${url}`];
      if (r) {
        if (r[1] < 300) r[2]?.(etat);
        return ok(r[0], r[1]);
      }
      if (url === "/api/v1/my/hub/reglages/personnes") return ok({ hub_reglages_personnes: etat });
      return ok({});
    }),
  );
  return appels;
}

function renderPage(chemin = "/hub/reglages/personnes") {
  const router = createMemoryRouter(routes, { initialEntries: [chemin] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const annonce = () => screen.getAllByRole("status").find((n) => n.className.includes("empty:sr-only"))!;
const ligne = (nom: string) => screen.getAllByTestId("personne").find((li) => li.textContent?.includes(nom))!;

describe("Réglages du hub : Personnes et rôles", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("un membre non admin voit l'accès réservé, sans requête", async () => {
    const appels = stub({ role: "member" });
    renderPage();
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
    expect(appels.some((a) => a.url.includes("/my/hub/reglages"))).toBe(false);
  });

  it("/hub/reglages mène aux Personnes ; la navigation, le fil d'Ariane, les personnes et leurs lentilles", async () => {
    stub();
    const router = renderPage("/hub/reglages");
    await screen.findByText("Tom Dupont");
    expect(router.state.location.pathname).toBe("/hub/reglages/personnes");
    expect(screen.getByRole("heading", { level: 1, name: "Personnes et rôles" })).toBeInTheDocument();
    const nav = screen.getByRole("navigation", { name: "Sections des réglages" });
    expect(within(nav).getByRole("link", { name: "Personnes et rôles" })).toHaveAttribute("aria-current", "page");
    expect(within(nav).getByRole("link", { name: "Groupes" })).toHaveAttribute("href", "/hub/reglages/groupes");
    expect(within(nav).getByRole("link", { name: "Général" })).toHaveAttribute("href", "/hub_settings");
    expect(within(screen.getByRole("navigation", { name: "Fil d'Ariane" })).getByText("Semisto Wallonie")).toBeInTheDocument();

    const lea = ligne("Léa Martin");
    expect(lea).toHaveTextContent("(toi)");
    expect(lea).toHaveTextContent("Seul·e admin du hub");
    expect(within(lea).getByRole("checkbox", { name: "Administratif" })).toBeChecked();
    expect(within(lea).getByRole("checkbox", { name: "Finances" })).not.toBeChecked();
    expect(within(ligne("Tom Dupont")).getByText("Vu en ligne : il y a 3 jours")).toBeInTheDocument();
    expect(within(ligne("Tom Dupont")).getByRole("combobox", { name: "Rôle de Tom Dupont" })).toHaveValue("member");

    // Changer de section : le focus va au titre de la nouvelle, pas sur BODY.
    expect(screen.getByRole("heading", { level: 1, name: "Personnes et rôles" })).not.toHaveFocus();
    fireEvent.click(within(nav).getByRole("link", { name: "Groupes" }));
    await attendreFocus("heading", { level: 1, name: "Groupes" });
  });

  it("la recherche filtre par nom ou adresse, sans accents", async () => {
    stub();
    renderPage();
    await screen.findByText("Tom Dupont");
    fireEvent.change(screen.getByRole("searchbox", { name: "Chercher une personne" }), { target: { value: "zoe" } });
    expect(screen.getAllByTestId("personne")).toHaveLength(1);
    expect(screen.getByText("Zoé Leroy")).toBeInTheDocument();
  });

  it("cocher une lentille l'accorde, la décocher la retire, et l'écran l'annonce", async () => {
    const appels = stub({
      reponses: {
        "POST /api/v1/my/hub/reglages/personnes/12/lentilles": [{}, 201, (e) => (e.personnes[1]!.lentilles = ["contacto"])],
        "DELETE /api/v1/my/hub/reglages/personnes/12/lentilles/contacto": [{}, 200, (e) => (e.personnes[1]!.lentilles = [])],
      },
    });
    renderPage();
    await screen.findByText("Tom Dupont");
    const contacts = within(ligne("Tom Dupont")).getByRole("checkbox", { name: "Contacts" });
    fireEvent.click(contacts);
    await waitFor(() => expect(annonce()).toHaveTextContent("Accès « Contacts » donné à Tom Dupont."));
    expect(appels.find((a) => a.method === "POST")?.body).toEqual({ lentille: "contacto" });
    await waitFor(() => expect(within(ligne("Tom Dupont")).getByRole("checkbox", { name: "Contacts" })).toBeChecked());
    fireEvent.click(within(ligne("Tom Dupont")).getByRole("checkbox", { name: "Contacts" }));
    await waitFor(() => expect(annonce()).toHaveTextContent("Accès « Contacts » retiré à Tom Dupont."));
  });

  it("le niveau Projets : « Ses projets » ou « Tous les projets », envoyé puis annoncé", async () => {
    const appels = stub({
      reponses: { "PATCH /api/v1/my/hub/reglages/personnes/12/projects_access": [{}, 200, (e) => (e.personnes[1]!.projects_access = "own")] },
    });
    renderPage();
    await screen.findByText("Tom Dupont");
    const groupe = within(ligne("Tom Dupont")).getByRole("group", { name: "Niveau Projets de Tom Dupont" });
    expect(within(groupe).getAllByRole("radio").map((r) => r.closest("label")?.textContent)).toEqual(["Ses projets", "Tous les projets"]);
    expect(within(groupe).getByRole("radio", { name: "Tous les projets" })).toBeChecked();
    fireEvent.click(within(groupe).getByRole("radio", { name: "Ses projets" }));
    await waitFor(() => expect(annonce()).toHaveTextContent("Projets de Tom Dupont : Ses projets."));
    expect(appels.find((a) => a.method === "PATCH")?.body).toEqual({ projects_access: "own" });
    await waitFor(() =>
      expect(within(within(ligne("Tom Dupont")).getByRole("group", { name: "Niveau Projets de Tom Dupont" })).getByRole("radio", { name: "Ses projets" })).toBeChecked(),
    );
  });

  it("le dernier admin ne redevient pas membre : l'alerte prend le focus", async () => {
    stub({ reponses: { "PATCH /api/v1/hub_settings/people/12/role": [{ error: { code: "last_admin" } }, 422] } });
    renderPage();
    await screen.findByText("Tom Dupont");
    fireEvent.change(within(ligne("Tom Dupont")).getByRole("combobox", { name: "Rôle de Tom Dupont" }), { target: { value: "admin" } });
    const alerte = await within(ligne("Tom Dupont")).findByRole("alert");
    expect(alerte).toHaveTextContent("Rôle inchangé. Le hub garde au moins un·e admin");
    await waitFor(() => expect(alerte).toHaveFocus());
  });

  it("se retirer soi-même le rôle d'admin se confirme d'abord", async () => {
    const appels = stub();
    renderPage();
    await screen.findByText("Tom Dupont");
    fireEvent.change(within(ligne("Léa Martin")).getByRole("combobox", { name: "Rôle de Léa Martin" }), { target: { value: "member" } });
    const question = await within(ligne("Léa Martin")).findByText(/Redevenir membre \? Tu ne pourras plus ouvrir les réglages du hub/);
    await waitFor(() => expect(question).toHaveFocus());
    expect(appels.some((a) => a.method === "PATCH")).toBe(false);
  });

  it("retirer du hub : le menu, la confirmation, puis le focus sur la ligne suivante", async () => {
    const appels = stub({ reponses: { "DELETE /api/v1/hub_settings/people/12": [{}, 200, (e) => e.personnes.splice(1, 1)] } });
    renderPage();
    await screen.findByText("Tom Dupont");
    fireEvent.click(within(ligne("Tom Dupont")).getByRole("button", { name: "Actions pour Tom Dupont" }));
    fireEvent.click(within(ligne("Tom Dupont")).getByRole("button", { name: "Retirer du hub" }));
    const question = await within(ligne("Tom Dupont")).findByText(/Retirer Tom Dupont de ce hub \?/);
    await waitFor(() => expect(question).toHaveFocus());
    fireEvent.click(within(ligne("Tom Dupont")).getByRole("button", { name: "Retirer du hub" }));
    await waitFor(() => expect(screen.queryByText("Tom Dupont")).not.toBeInTheDocument());
    expect(appels.some((a) => a.method === "DELETE" && a.url.endsWith("/people/12"))).toBe(true);
    await attendreFocus("button", { name: "Actions pour Zoé Leroy" });
    expect(annonce()).toHaveTextContent("Tom Dupont a été retiré·e du hub.");
  });

  it("envoyer un lien de connexion l'annonce et rend le focus au menu", async () => {
    const appels = stub({ reponses: { "POST /api/v1/my/hub/reglages/personnes/13/lien-connexion": [{ envoye_a: "Zoé Leroy" }, 202] } });
    renderPage();
    await screen.findByText("Zoé Leroy");
    fireEvent.click(within(ligne("Zoé Leroy")).getByRole("button", { name: "Actions pour Zoé Leroy" }));
    fireEvent.click(within(ligne("Zoé Leroy")).getByRole("button", { name: "Envoyer un lien de connexion" }));
    await waitFor(() => expect(annonce()).toHaveTextContent("Lien de connexion envoyé à Zoé Leroy."));
    expect(appels.some((a) => a.url.endsWith("/13/lien-connexion"))).toBe(true);
  });

  it("la note du droit « Design Labs Dashboard » dit ce qu'il donne, là où on l'attribue (v1 ISC-951)", async () => {
    stub();
    renderPage();
    await screen.findByText("Tom Dupont");
    const note = screen.getByText(/L'accès « Design Labs Dashboard » est le droit de coordination/);
    expect(note).toHaveTextContent("tous les chantiers design du hub");
    expect(note).toHaveTextContent("Un étudiant du cursus n'en a pas besoin");
    cleanup();
    stub({ etat: { ...structuredClone(BASE), lentilles: BASE.lentilles.filter((l) => l.cle !== "conceptio") } });
    renderPage();
    await screen.findByText("Tom Dupont");
    expect(screen.queryByText(/droit de coordination/)).not.toBeInTheDocument();
  });

  it("le rôle se choisit entre Membre et Admin (jamais les valeurs brutes), pour une personne comme pour l'invitation", async () => {
    stub();
    renderPage();
    await screen.findByText("Tom Dupont");
    for (const select of [within(ligne("Tom Dupont")).getByRole("combobox", { name: "Rôle de Tom Dupont" }), screen.getByRole("combobox", { name: "Rôle" })]) {
      expect(within(select).getByRole("option", { name: "Membre" })).toHaveValue("member");
      expect(within(select).getByRole("option", { name: "Admin" })).toHaveValue("admin");
      expect(within(select).queryByRole("option", { name: "member" })).not.toBeInTheDocument();
    }
  });

  it("l'avatar : « Ajouter » sans image, « Changer » et « Retirer » avec, et les initiales quand l'image ne charge pas", async () => {
    const appels = stub({
      etat: { ...structuredClone(BASE), personnes: BASE.personnes.map((p) => (p.user_id === 2 ? { ...p, avatar_url: "/rails/active_storage/tom.png" } : p)) },
      reponses: { "DELETE /api/v1/hub_settings/people/12/avatar": [{}, 200] },
    });
    renderPage();
    await screen.findByText("Tom Dupont");
    fireEvent.click(within(ligne("Zoé Leroy")).getByRole("button", { name: "Actions pour Zoé Leroy" }));
    expect(within(ligne("Zoé Leroy")).getByRole("button", { name: "Ajouter un avatar" })).toBeInTheDocument();
    expect(within(ligne("Zoé Leroy")).queryByRole("button", { name: "Retirer l'avatar" })).not.toBeInTheDocument();

    const image = ligne("Tom Dupont").querySelector("img")!;
    expect(image).toHaveAttribute("src", "/rails/active_storage/tom.png");
    fireEvent.error(image); // le fichier manque : la pastille d'initiales prend le relais
    expect(ligne("Tom Dupont").querySelector("img")).toBeNull();
    expect(within(ligne("Tom Dupont")).getByText("TD")).toBeInTheDocument();

    fireEvent.click(within(ligne("Tom Dupont")).getByRole("button", { name: "Actions pour Tom Dupont" }));
    expect(within(ligne("Tom Dupont")).getByRole("button", { name: "Changer l'avatar" })).toBeInTheDocument();
    fireEvent.click(within(ligne("Tom Dupont")).getByRole("button", { name: "Retirer l'avatar" }));
    await within(ligne("Tom Dupont")).findByText(/Retirer l'avatar de Tom Dupont \?/);
    fireEvent.click(within(ligne("Tom Dupont")).getByRole("button", { name: "Retirer l'avatar" }));
    await waitFor(() => expect(appels.some((a) => a.method === "DELETE" && a.url.endsWith("/people/12/avatar"))).toBe(true));
  });

  it("la période calme est dite avant d'inviter : les comptes naissent sans e-mail", async () => {
    stub({ etat: { ...structuredClone(BASE), periode_calme: true } });
    renderPage();
    await screen.findByText("Tom Dupont");
    expect(screen.getByText(/Période calme : les comptes sont créés mais aucun e-mail ne part/)).toBeInTheDocument();
  });

  it("inviter plusieurs personnes avec un mot, puis les mettre dans des projets", async () => {
    const appels = stub({
      reponses: {
        "POST /api/v1/hub_settings/people": [{ invited: [{ id: 40, name: "Ana Bento" }], added: [{ id: 41, name: "Paul Henry" }] }, 201],
        "POST /api/v1/hub_settings/invitation_assignments": [{ user_ids: [40, 41], project_ids: [101] }, 201],
      },
    });
    renderPage();
    await screen.findByText("Tom Dupont");
    const form = screen.getByRole("form", { name: "Ajouter des personnes au hub" });
    fireEvent.change(within(form).getByLabelText("Prénom"), { target: { value: "Ana" } });
    fireEvent.change(within(form).getByLabelText("E-mail"), { target: { value: "ana@exemple.org" } });
    fireEvent.click(within(form).getByRole("button", { name: "+ Une autre personne" }));
    const deuxieme = within(form).getByRole("listitem", { name: "Personne 2" });
    await waitFor(() => expect(within(deuxieme).getByLabelText("Prénom")).toHaveFocus());
    fireEvent.change(within(deuxieme).getByLabelText("E-mail"), { target: { value: "paul@exemple" } });
    fireEvent.click(within(form).getByRole("button", { name: "Ajouter au hub" }));
    expect(within(deuxieme).getByText("E-mail : cette adresse n'a pas la bonne forme.")).toBeInTheDocument();
    expect(within(deuxieme).getByLabelText("E-mail")).toHaveFocus();
    fireEvent.change(within(deuxieme).getByLabelText("E-mail"), { target: { value: "paul@exemple.org" } });
    fireEvent.change(within(form).getByLabelText("Un mot d'accompagnement"), { target: { value: "Bienvenue dans l'équipe !" } });
    fireEvent.click(within(form).getByRole("button", { name: "Ajouter au hub" }));

    const titre = await screen.findByRole("heading", { name: "Et maintenant, dans quels projets ?" });
    await waitFor(() => expect(titre).toHaveFocus());
    expect(appels.find((a) => a.url.endsWith("/hub_settings/people") && a.method === "POST")?.body).toEqual({
      invitees: [
        { first_name: "Ana", last_name: "", email_address: "ana@exemple.org" },
        { first_name: "", last_name: "", email_address: "paul@exemple.org" },
      ],
      role: "member",
      note: "Bienvenue dans l'équipe !",
    });
    expect(screen.getByText("1 personne invitée, 1 compte existant ajouté.")).toBeInTheDocument();
    fireEvent.change(screen.getByRole("searchbox", { name: "Chercher un projet" }), { target: { value: "verger" } });
    fireEvent.click(screen.getByRole("checkbox", { name: "Verger partagé" }));
    fireEvent.click(screen.getByRole("button", { name: "Ajouter aux projets" }));
    await waitFor(() => expect(annonce()).toHaveTextContent("Projets rejoints : 1."));
    expect(appels.find((a) => a.url.endsWith("/invitation_assignments"))?.body).toEqual({ user_ids: [40, 41], project_ids: [101] });
    await attendreFocus("heading", { name: "Ajouter des personnes au hub" });
  });

  it("« Mettre dans des projets » rouvre l'étape pour une personne déjà du hub (v1 invitation_assignments/new)", async () => {
    const appels = stub({ reponses: { "POST /api/v1/hub_settings/invitation_assignments": [{ user_ids: [2], project_ids: [101] }, 201] } });
    renderPage();
    await screen.findByText("Tom Dupont");
    fireEvent.click(within(ligne("Tom Dupont")).getByRole("button", { name: "Actions pour Tom Dupont" }));
    fireEvent.click(within(ligne("Tom Dupont")).getByRole("button", { name: "Mettre dans des projets" }));
    const titre = await screen.findByRole("heading", { name: "Et maintenant, dans quels projets ?" });
    await waitFor(() => expect(titre).toHaveFocus());
    expect(screen.getByText("1 personne du hub.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("checkbox", { name: "Verger partagé" }));
    fireEvent.click(screen.getByRole("button", { name: "Ajouter aux projets" }));
    await waitFor(() => expect(annonce()).toHaveTextContent("Projets rejoints : 1."));
    expect(appels.find((a) => a.url.endsWith("/invitation_assignments"))?.body).toEqual({ user_ids: [2], project_ids: [101] });
    await attendreFocus("heading", { name: "Ajouter des personnes au hub" });
  });

  it("l'étape nomme chaque personne (comme la v1) et pose la pastille du pôle devant chaque projet", async () => {
    stub();
    renderPage("/hub/reglages/personnes?affecter=2,3");
    const titre = await screen.findByRole("heading", { name: "Et maintenant, dans quels projets ?" });
    expect(screen.getByText("2 personnes du hub.")).toBeInTheDocument();
    expect(screen.getByText("Coche les projets où mettre Tom Dupont et Zoé Leroy. Tu peux aussi passer cette étape.")).toBeInTheDocument();
    expect(titre).toBeInTheDocument();
    const etiquette = screen.getByRole("checkbox", { name: "Verger partagé" }).closest("label") as HTMLElement;
    const pastille = etiquette.querySelector("span[aria-hidden='true']") as HTMLElement;
    expect(pastille).not.toBeNull();
    expect(pastille.style.backgroundColor).toBe("rgb(239, 155, 13)");
    expect((screen.getByRole("checkbox", { name: "Forêt comestible de Namur" }).closest("label") as HTMLElement).querySelector("span[aria-hidden='true']")).toHaveStyle({ backgroundColor: "#234766" });
  });

  it("l'adresse ?affecter= ignore une personne qui n'est pas du hub", async () => {
    stub();
    renderPage("/hub/reglages/personnes?affecter=999");
    await screen.findByText("Tom Dupont");
    expect(screen.queryByRole("heading", { name: "Et maintenant, dans quels projets ?" })).toBeNull();
  });

  it("inviter sans adresse : l'erreur sur le champ, rien n'est envoyé", async () => {
    const appels = stub();
    renderPage();
    await screen.findByText("Tom Dupont");
    const form = screen.getByRole("form", { name: "Ajouter des personnes au hub" });
    fireEvent.click(within(form).getByRole("button", { name: "Ajouter au hub" }));
    expect(within(form).getByText("E-mail : à remplir.")).toBeInTheDocument();
    expect(within(form).getByLabelText("E-mail")).toHaveAttribute("aria-invalid", "true");
    expect(appels.some((a) => a.method === "POST")).toBe(false);
  });

  it("inviter : le champ fautif prend le focus après le rendu, décrit par l'erreur, à chaque refus", async () => {
    const appels = stub();
    renderPage();
    await screen.findByText("Tom Dupont");
    const form = screen.getByRole("form", { name: "Ajouter des personnes au hub" });
    const email = within(form).getByLabelText("E-mail");
    const envoyer = within(form).getByRole("button", { name: "Ajouter au hub" });
    fireEvent.click(envoyer);
    await waitFor(() => expect(email).toHaveFocus());
    expect(email).toHaveAccessibleDescription("E-mail : à remplir.");
    expect(within(form).getByRole("alert")).toHaveTextContent("E-mail : à remplir.");

    fireEvent.change(email, { target: { value: "pas-une-adresse" } });
    envoyer.focus();
    fireEvent.click(envoyer);
    await waitFor(() => expect(email).toHaveFocus());
    expect(email).toHaveAttribute("aria-invalid", "true");
    expect(email).toHaveAccessibleDescription("E-mail : cette adresse n'a pas la bonne forme.");
    const premiere = within(form).getByRole("alert");

    envoyer.focus();
    fireEvent.click(envoyer);
    await waitFor(() => expect(email).toHaveFocus());
    expect(within(form).getByRole("alert")).not.toBe(premiere);
    expect(appels.some((a) => a.method === "POST")).toBe(false);
  });
});
