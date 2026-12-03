import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ReglagesGroupes } from "../../api/hubReglages";
import { repondreSommaireVide } from "../../test/sommaireVide";

const me = (role: string) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role, default: true }],
    grants: [],
  },
});

const lea = { user_id: 1, nom: "Léa Martin", email: "lea@exemple.org" };
const tom = { user_id: 2, nom: "Tom Dupont", email: "tom@exemple.org" };
const zoe = { user_id: 3, nom: "Zoé Leroy", email: "zoe@exemple.org" };

const BASE: ReglagesGroupes = {
  hub: { id: 1, nom: "Semisto Wallonie" },
  navigation: [{ cle: "personnes", libelle: "Personnes", entrees: [{ cle: "groupes", libelle: "Groupes", url: "/app/hub/reglages/groupes" }] }],
  groupes: [
    { id: 5, nom: "Équipe design", handle: "equipe-design", membres: [lea, tom], projets: [{ id: 100, nom: "Forêt comestible de Namur" }] },
    { id: 6, nom: "Pépinière", handle: "pepiniere", membres: [], projets: [] },
  ],
  personnes: [lea, tom, zoe],
};

type Appel = { url: string; method: string; body?: unknown };
type Reponses = Record<string, [unknown, number, ((e: ReglagesGroupes) => void)?]>;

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
      if (url === "/api/v1/my/hub/reglages/groupes") return ok({ hub_reglages_groupes: etat });
      return ok({});
    }),
  );
  return appels;
}

function renderPage() {
  const router = createMemoryRouter(routes, { initialEntries: ["/hub/reglages/groupes"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

const annonce = () => screen.getAllByRole("status").find((n) => n.className.includes("empty:sr-only"))!;
const carte = (nom: string) => screen.getByRole("listitem", { name: nom });

describe("Réglages du hub : Groupes", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("un membre non admin voit l'accès réservé", async () => {
    stub({ role: "member" });
    renderPage();
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
  });

  it("les groupes, leur mention, leurs membres et leurs projets liés", async () => {
    stub();
    renderPage();
    await screen.findByRole("heading", { level: 3, name: "Équipe design" });
    expect(screen.getByRole("heading", { level: 1, name: "Groupes" })).toBeInTheDocument();
    const design = carte("Équipe design");
    expect(within(design).getByText("@equipe-design")).toBeInTheDocument();
    expect(within(design).getByText("Projets liés : Forêt comestible de Namur")).toBeInTheDocument();
    expect(within(design).getByRole("button", { name: "Retirer Tom Dupont du groupe" })).toBeInTheDocument();
    expect(within(carte("Pépinière")).getByText("Personne dans ce groupe pour l'instant.")).toBeInTheDocument();
  });

  it("créer un groupe : le focus va au nouveau groupe", async () => {
    const appels = stub({
      reponses: { "POST /api/v1/hub_settings/groups": [{ group: { id: 7 } }, 201, (e) => e.groupes.push({ id: 7, nom: "Accueil", handle: "accueil", membres: [], projets: [] })] },
    });
    renderPage();
    await screen.findByRole("heading", { level: 3, name: "Équipe design" });
    fireEvent.click(screen.getByRole("button", { name: "Créer le groupe" }));
    expect(screen.getByText("Nom du groupe : à remplir.")).toBeInTheDocument();
    fireEvent.change(screen.getByLabelText("Nom du groupe"), { target: { value: " Accueil " } });
    fireEvent.click(screen.getByRole("button", { name: "Créer le groupe" }));
    await waitFor(() => expect(screen.getByRole("heading", { level: 3, name: "Accueil" })).toHaveFocus());
    expect(appels.find((a) => a.method === "POST")?.body).toEqual({ name: "Accueil" });
    expect(annonce()).toHaveTextContent("Groupe « Accueil » créé.");
  });

  it("ajouter plusieurs personnes d'un coup, cherchées parmi celles hors du groupe", async () => {
    const appels = stub({ reponses: { "POST /api/v1/hub_settings/groups/6/members": [{ added: [2, 3], unknown: [] }, 200, (e) => (e.groupes[1]!.membres = [tom, zoe])] } });
    renderPage();
    await screen.findByRole("heading", { level: 3, name: "Pépinière" });
    fireEvent.click(within(carte("Pépinière")).getByRole("button", { name: "Ajouter des personnes au groupe Pépinière" }));
    const recherche = within(carte("Pépinière")).getByRole("searchbox", { name: "Chercher une personne" });
    await waitFor(() => expect(recherche).toHaveFocus());
    fireEvent.change(recherche, { target: { value: "zoe" } });
    fireEvent.click(within(carte("Pépinière")).getByRole("checkbox", { name: /Zoé Leroy/ }));
    fireEvent.change(recherche, { target: { value: "" } });
    fireEvent.click(within(carte("Pépinière")).getByRole("checkbox", { name: /Tom Dupont/ }));
    fireEvent.click(within(carte("Pépinière")).getByRole("button", { name: "Ajouter 2 personnes" }));
    await waitFor(() => expect(annonce()).toHaveTextContent("2 personnes ajoutées au groupe « Pépinière »."));
    expect(appels.find((a) => a.url.endsWith("/groups/6/members"))?.body).toEqual({ user_ids: [3, 2] });
    await waitFor(() => expect(within(carte("Pépinière")).getByRole("button", { name: "Ajouter des personnes au groupe Pépinière" })).toHaveFocus());
  });

  it("retirer un membre : la confirmation, puis le focus sur la voisine", async () => {
    stub({ reponses: { "DELETE /api/v1/hub_settings/groups/5/members/1": [{}, 200, (e) => (e.groupes[0]!.membres = [tom])] } });
    renderPage();
    await screen.findByRole("heading", { level: 3, name: "Équipe design" });
    fireEvent.click(within(carte("Équipe design")).getByRole("button", { name: "Retirer Léa Martin du groupe" }));
    const question = within(carte("Équipe design")).getByText(/Retirer Léa Martin du groupe « Équipe design » \?/);
    await waitFor(() => expect(question).toHaveFocus());
    fireEvent.click(within(carte("Équipe design")).getByRole("button", { name: "Retirer du groupe" }));
    await waitFor(() => expect(within(carte("Équipe design")).getByRole("button", { name: "Retirer Tom Dupont du groupe" })).toHaveFocus());
    expect(annonce()).toHaveTextContent("Léa Martin a été retiré·e du groupe « Équipe design ».");
  });

  it("un retrait refusé par le modèle dit pourquoi, dans une alerte qui prend le focus", async () => {
    const message = "Tom Dupont est la dernière personne de Forêt comestible de Namur. Invite quelqu'un d'autre sur ce projet, ou délie le groupe de ce projet.";
    stub({ reponses: { "DELETE /api/v1/hub_settings/groups/5/members/2": [{ error: { code: "member_protected", messages: [message] } }, 422] } });
    renderPage();
    await screen.findByRole("heading", { level: 3, name: "Équipe design" });
    fireEvent.click(within(carte("Équipe design")).getByRole("button", { name: "Retirer Tom Dupont du groupe" }));
    fireEvent.click(within(carte("Équipe design")).getByRole("button", { name: "Retirer du groupe" }));
    const alerte = await within(carte("Équipe design")).findByRole("alert");
    expect(alerte).toHaveTextContent(`Pas retiré·e. ${message}`);
    await waitFor(() => expect(alerte).toHaveFocus());
  });

  it("renommer, puis supprimer un groupe : le focus va au groupe suivant", async () => {
    const appels = stub({
      reponses: {
        "PATCH /api/v1/hub_settings/groups/5": [{}, 200, (e) => (e.groupes[0]!.nom = "Design")],
        "DELETE /api/v1/hub_settings/groups/5": [{}, 200, (e) => e.groupes.splice(0, 1)],
      },
    });
    renderPage();
    await screen.findByRole("heading", { level: 3, name: "Équipe design" });
    fireEvent.click(within(carte("Équipe design")).getByRole("button", { name: "Renommer Équipe design" }));
    const saisie = within(carte("Équipe design")).getByLabelText("Nouveau nom");
    await waitFor(() => expect(saisie).toHaveFocus());
    fireEvent.change(saisie, { target: { value: "Design" } });
    fireEvent.click(within(carte("Équipe design")).getByRole("button", { name: "Renommer" }));
    await waitFor(() => expect(annonce()).toHaveTextContent("Groupe renommé en « Design »."));
    expect(appels.find((a) => a.method === "PATCH")?.body).toEqual({ name: "Design" });

    fireEvent.click(within(carte("Design")).getByRole("button", { name: "Supprimer Design" }));
    fireEvent.click(within(carte("Design")).getByRole("button", { name: "Supprimer le groupe" }));
    await waitFor(() => expect(screen.getByRole("heading", { level: 3, name: "Pépinière" })).toHaveFocus());
    expect(annonce()).toHaveTextContent("Groupe « Design » supprimé.");
  });

  it("créer sans nom : le champ prend le focus après le rendu qui le marque, et l'erreur s'annonce", async () => {
    stub();
    renderPage();
    await screen.findByRole("heading", { level: 3, name: "Équipe design" });
    fireEvent.click(screen.getByRole("button", { name: "Créer le groupe" }));
    const nom = screen.getByLabelText("Nom du groupe");
    await waitFor(() => expect(nom).toHaveFocus());
    expect(nom).toHaveAttribute("aria-invalid", "true");
    expect(nom).toHaveAccessibleDescription("Nom du groupe : à remplir.");
    expect(screen.getByRole("alert")).toHaveTextContent("Nom du groupe : à remplir.");
  });

  it("un refus répété se rejoue : renommer à vide, puis ajouter sans personne cochée, deux fois chacun", async () => {
    const appels = stub();
    renderPage();
    await screen.findByRole("heading", { level: 3, name: "Équipe design" });
    fireEvent.click(within(carte("Équipe design")).getByRole("button", { name: "Renommer Équipe design" }));
    const saisie = within(carte("Équipe design")).getByLabelText("Nouveau nom");
    await waitFor(() => expect(saisie).toHaveFocus());
    fireEvent.change(saisie, { target: { value: "  " } });
    const renommer = within(carte("Équipe design")).getByRole("button", { name: "Renommer" });
    fireEvent.click(renommer);
    const premiere = await within(carte("Équipe design")).findByRole("alert");
    expect(premiere).toHaveTextContent("Nom du groupe : à remplir.");
    await waitFor(() => expect(premiere).toHaveFocus());
    renommer.focus();
    fireEvent.click(renommer);
    await waitFor(() => expect(within(carte("Équipe design")).getByRole("alert")).toHaveFocus());
    expect(within(carte("Équipe design")).getByRole("alert")).not.toBe(premiere);

    fireEvent.click(within(carte("Pépinière")).getByRole("button", { name: "Ajouter des personnes au groupe Pépinière" }));
    const ajouter = within(carte("Pépinière")).getByRole("button", { name: "Ajouter au groupe" });
    fireEvent.click(ajouter);
    const refus = await within(carte("Pépinière")).findByRole("alert");
    expect(refus).toHaveTextContent("Coche au moins une personne.");
    await waitFor(() => expect(refus).toHaveFocus());
    ajouter.focus();
    fireEvent.click(ajouter);
    await waitFor(() => expect(within(carte("Pépinière")).getByRole("alert")).toHaveFocus());
    expect(within(carte("Pépinière")).getByRole("alert")).not.toBe(refus);
    expect(appels.some((a) => a.method !== "GET")).toBe(false);
  });
});
