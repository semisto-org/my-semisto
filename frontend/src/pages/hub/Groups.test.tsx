import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { GroupSettings } from "../../api/hubSettingsScreens";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import { waitFocus } from "../../test/waitFor";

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

const BASE: GroupSettings = {
  hub: { id: 1, nom: "Semisto Wallonie" },
  navigation: [{ cle: "personnes", libelle: "Personnes", entrees: [{ cle: "groupes", libelle: "Groupes", url: "/app/hub/settings/groups" }] }],
  groupes: [
    { id: 5, nom: "Équipe design", handle: "equipe-design", membres: [lea, tom], projets: [{ id: 100, nom: "Forêt comestible de Namur" }] },
    { id: 6, nom: "Pépinière", handle: "pepiniere", membres: [], projets: [] },
  ],
  personnes: [lea, tom, zoe],
};

type Call = { url: string; method: string; body?: unknown };
type Answers = Record<string, [unknown, number, ((e: GroupSettings) => void)?]>;

function stub({ role = "admin", etat: state = structuredClone(BASE), reponses: answers = {} as Answers } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      calls.push({ url, method, body: init?.body ? JSON.parse(String(init.body)) : undefined });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(role));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      const r = answers[`${method} ${url}`];
      if (r) {
        if (r[1] < 300) r[2]?.(state);
        return ok(r[0], r[1]);
      }
      if (url === "/api/v1/my/hub/settings/groups") return ok({ hub_reglages_groupes: state });
      return ok({});
    }),
  );
  return calls;
}

function renderPage() {
  const router = createMemoryRouter(routes, { initialEntries: ["/hub/settings/groups"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

const announcement = () => screen.getAllByRole("status").find((n) => n.className.includes("empty:sr-only"))!;
const card = (name: string) => screen.getByRole("listitem", { name: name });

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
    const design = card("Équipe design");
    expect(within(design).getByText("@equipe-design")).toBeInTheDocument();
    expect(within(design).getByText("Projets liés : Forêt comestible de Namur")).toBeInTheDocument();
    expect(within(design).getByRole("button", { name: "Retirer Tom Dupont du groupe" })).toBeInTheDocument();
    expect(within(card("Pépinière")).getByText("Personne dans ce groupe pour l'instant.")).toBeInTheDocument();
  });

  it("créer un groupe : le focus va au nouveau groupe", async () => {
    const calls = stub({
      reponses: { "POST /api/v1/hub_settings/groups": [{ group: { id: 7 } }, 201, (e) => e.groupes.push({ id: 7, nom: "Accueil", handle: "accueil", membres: [], projets: [] })] },
    });
    renderPage();
    await screen.findByRole("heading", { level: 3, name: "Équipe design" });
    fireEvent.click(screen.getByRole("button", { name: "Créer le groupe" }));
    expect(screen.getByText("Nom du groupe : à remplir.")).toBeInTheDocument();
    fireEvent.change(screen.getByLabelText("Nom du groupe"), { target: { value: " Accueil " } });
    fireEvent.click(screen.getByRole("button", { name: "Créer le groupe" }));
    await waitFocus("heading", { level: 3, name: "Accueil" });
    expect(calls.find((a) => a.method === "POST")?.body).toEqual({ name: "Accueil" });
    expect(announcement()).toHaveTextContent("Groupe « Accueil » créé.");
  });

  it("ajouter plusieurs personnes d'un coup, cherchées parmi celles hors du groupe", async () => {
    const calls = stub({ reponses: { "POST /api/v1/hub_settings/groups/6/members": [{ added: [2, 3], unknown: [] }, 200, (e) => (e.groupes[1]!.membres = [tom, zoe])] } });
    renderPage();
    await screen.findByRole("heading", { level: 3, name: "Pépinière" });
    fireEvent.click(within(card("Pépinière")).getByRole("button", { name: "Ajouter des personnes au groupe Pépinière" }));
    const search = within(card("Pépinière")).getByRole("searchbox", { name: "Chercher une personne" });
    await waitFor(() => expect(search).toHaveFocus());
    fireEvent.change(search, { target: { value: "zoe" } });
    fireEvent.click(within(card("Pépinière")).getByRole("checkbox", { name: /Zoé Leroy/ }));
    fireEvent.change(search, { target: { value: "" } });
    fireEvent.click(within(card("Pépinière")).getByRole("checkbox", { name: /Tom Dupont/ }));
    fireEvent.click(within(card("Pépinière")).getByRole("button", { name: "Ajouter 2 personnes" }));
    await waitFor(() => expect(announcement()).toHaveTextContent("2 personnes ajoutées au groupe « Pépinière »."));
    expect(calls.find((a) => a.url.endsWith("/groups/6/members"))?.body).toEqual({ user_ids: [3, 2] });
    await waitFor(() => expect(within(card("Pépinière")).getByRole("button", { name: "Ajouter des personnes au groupe Pépinière" })).toHaveFocus());
  });

  it("retirer un membre : la confirmation, puis le focus sur la voisine", async () => {
    stub({ reponses: { "DELETE /api/v1/hub_settings/groups/5/members/1": [{}, 200, (e) => (e.groupes[0]!.membres = [tom])] } });
    renderPage();
    await screen.findByRole("heading", { level: 3, name: "Équipe design" });
    fireEvent.click(within(card("Équipe design")).getByRole("button", { name: "Retirer Léa Martin du groupe" }));
    const question = within(card("Équipe design")).getByText(/Retirer Léa Martin du groupe « Équipe design » \?/);
    await waitFor(() => expect(question).toHaveFocus());
    fireEvent.click(within(card("Équipe design")).getByRole("button", { name: "Retirer du groupe" }));
    await waitFor(() => expect(within(card("Équipe design")).getByRole("button", { name: "Retirer Tom Dupont du groupe" })).toHaveFocus());
    expect(announcement()).toHaveTextContent("Léa Martin a été retiré·e du groupe « Équipe design ».");
  });

  it("un retrait refusé par le modèle dit pourquoi, dans une alerte qui prend le focus", async () => {
    const message = "Tom Dupont est la dernière personne de Forêt comestible de Namur. Invite quelqu'un d'autre sur ce projet, ou délie le groupe de ce projet.";
    stub({ reponses: { "DELETE /api/v1/hub_settings/groups/5/members/2": [{ error: { code: "member_protected", messages: [message] } }, 422] } });
    renderPage();
    await screen.findByRole("heading", { level: 3, name: "Équipe design" });
    fireEvent.click(within(card("Équipe design")).getByRole("button", { name: "Retirer Tom Dupont du groupe" }));
    fireEvent.click(within(card("Équipe design")).getByRole("button", { name: "Retirer du groupe" }));
    const alert = await within(card("Équipe design")).findByRole("alert");
    expect(alert).toHaveTextContent(`Pas retiré·e. ${message}`);
    await waitFor(() => expect(alert).toHaveFocus());
  });

  it("renommer, puis supprimer un groupe : le focus va au groupe suivant", async () => {
    const calls = stub({
      reponses: {
        "PATCH /api/v1/hub_settings/groups/5": [{}, 200, (e) => (e.groupes[0]!.nom = "Design")],
        "DELETE /api/v1/hub_settings/groups/5": [{}, 200, (e) => e.groupes.splice(0, 1)],
      },
    });
    renderPage();
    await screen.findByRole("heading", { level: 3, name: "Équipe design" });
    fireEvent.click(within(card("Équipe design")).getByRole("button", { name: "Renommer Équipe design" }));
    const input = within(card("Équipe design")).getByLabelText("Nouveau nom");
    await waitFor(() => expect(input).toHaveFocus());
    fireEvent.change(input, { target: { value: "Design" } });
    fireEvent.click(within(card("Équipe design")).getByRole("button", { name: "Renommer" }));
    await waitFor(() => expect(announcement()).toHaveTextContent("Groupe renommé en « Design »."));
    expect(calls.find((a) => a.method === "PATCH")?.body).toEqual({ name: "Design" });

    fireEvent.click(within(card("Design")).getByRole("button", { name: "Supprimer Design" }));
    fireEvent.click(within(card("Design")).getByRole("button", { name: "Supprimer le groupe" }));
    await waitFocus("heading", { level: 3, name: "Pépinière" });
    expect(announcement()).toHaveTextContent("Groupe « Design » supprimé.");
  });

  it("créer sans nom : le champ prend le focus après le rendu qui le marque, et l'erreur s'annonce", async () => {
    stub();
    renderPage();
    await screen.findByRole("heading", { level: 3, name: "Équipe design" });
    fireEvent.click(screen.getByRole("button", { name: "Créer le groupe" }));
    const name = screen.getByLabelText("Nom du groupe");
    await waitFor(() => expect(name).toHaveFocus());
    expect(name).toHaveAttribute("aria-invalid", "true");
    expect(name).toHaveAccessibleDescription("Nom du groupe : à remplir.");
    expect(screen.getByRole("alert")).toHaveTextContent("Nom du groupe : à remplir.");
  });

  it("un refus répété se rejoue : renommer à vide, puis ajouter sans personne cochée, deux fois chacun", async () => {
    const calls = stub();
    renderPage();
    await screen.findByRole("heading", { level: 3, name: "Équipe design" });
    fireEvent.click(within(card("Équipe design")).getByRole("button", { name: "Renommer Équipe design" }));
    const input = within(card("Équipe design")).getByLabelText("Nouveau nom");
    await waitFor(() => expect(input).toHaveFocus());
    fireEvent.change(input, { target: { value: "  " } });
    const rename = within(card("Équipe design")).getByRole("button", { name: "Renommer" });
    fireEvent.click(rename);
    const first = await within(card("Équipe design")).findByRole("alert");
    expect(first).toHaveTextContent("Nom du groupe : à remplir.");
    await waitFor(() => expect(first).toHaveFocus());
    rename.focus();
    fireEvent.click(rename);
    await waitFor(() => expect(within(card("Équipe design")).getByRole("alert")).toHaveFocus());
    expect(within(card("Équipe design")).getByRole("alert")).not.toBe(first);

    fireEvent.click(within(card("Pépinière")).getByRole("button", { name: "Ajouter des personnes au groupe Pépinière" }));
    const add = within(card("Pépinière")).getByRole("button", { name: "Ajouter au groupe" });
    fireEvent.click(add);
    const refusal = await within(card("Pépinière")).findByRole("alert");
    expect(refusal).toHaveTextContent("Coche au moins une personne.");
    await waitFor(() => expect(refusal).toHaveFocus());
    add.focus();
    fireEvent.click(add);
    await waitFor(() => expect(within(card("Pépinière")).getByRole("alert")).toHaveFocus());
    expect(within(card("Pépinière")).getByRole("alert")).not.toBe(refusal);
    expect(calls.some((a) => a.method !== "GET")).toBe(false);
  });
});
