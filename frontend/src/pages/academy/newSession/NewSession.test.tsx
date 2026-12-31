import { QueryClientProvider } from "@tanstack/react-query";
import { act, cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../../app/App";
import type { NewActivity } from "../../../api/academyNewSession";
import { answerEmptyTableOfContents } from "../../../test/emptyTableOfContents";
import { withoutAccents } from "./SearchField";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const TYPES: NewActivity["types"] = [
  { id: 1, nom: "Concevoir sa forêt comestible", couleur: "#b01a19", description: "Formation longue, trente jours", etapes: 9 },
  { id: 2, nom: "Taille d'été", couleur: "#EF4444", description: null, etapes: 0 },
];
const MODES = [{ cle: "open", libelle: "Ouverte" }, { cle: "invite", libelle: "Sur invitation" }, { cle: "closed", libelle: "Fermée" }];
const WITHOUT_TYPE: NewActivity = { types: TYPES, formulaire: null, lieux: [], animateurs: [], registration_modes: MODES, liens: { new_type: "/academio/types/new" } };
const withType = (id: number): NewActivity => ({
  ...WITHOUT_TYPE,
  formulaire: {
    type_id: id, nom: TYPES.find((t) => t.id === id)!.nom, journees: [{ date: null, debut: "09:00", fin: "17:00" }],
    venue_id: null, facilitator_ids: [5], prix: id === 1 ? "1450" : null, acompte: id === 1 ? "725" : null, tva: "21",
    places: id === 1 ? 20 : null, inscription: "open", accommodation: false, launch_workflow: true, workflow_steps: TYPES.find((t) => t.id === id)!.etapes,
  },
  lieux: [{ id: 30, nom: "Les 4 Sources, Yvoir", compatible: true }, { id: 31, nom: "Verger d'Erpent", compatible: false }],
  animateurs: [{ id: 5, nom: "Iris Exemple" }, { id: 6, nom: "Théo Exemple" }, { id: 7, nom: "Zoé Démo" }],
});

type Call = { url: string; methode: string; corps: unknown };

function stub({ grants = ["academio"], creation = { status: 201, corps: { session: { id: 40, session_id: 77, url: "/app/academy/sessions/77" } } as unknown } } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      calls.push({ url, methode: init?.method ?? "GET", corps: init?.body ? JSON.parse(String(init.body)) : undefined });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.includes("/my/academy/sessions/new") && init?.method === "POST") return ok(creation.corps, creation.status);
      if (url.includes("/my/academy/sessions/new")) {
        const type = new URL(url, "http://x").searchParams.get("type");
        return ok({ academy_nouvelle: type ? withType(Number(type)) : WITHOUT_TYPE });
      }
      return ok({ error: { code: "not_found" } }, 404);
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

describe("Academy, Nouvelle activité", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("sans type : le fil d'Ariane, le titre, le choix du type, et rien d'autre", async () => {
    stub();
    renderPage("/academy/sessions/new");
    const type = await screen.findByRole("combobox", { name: "Type d'activité" });
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getAllByRole("link").map((l) => l.textContent)).toEqual(["Academy", "Activités"]);
    expect(within(ariane).getByText("Nouvelle activité")).toHaveAttribute("aria-current", "page");
    expect(screen.getByRole("heading", { level: 1, name: "Nouvelle activité" })).toBeInTheDocument();
    expect(screen.queryByTestId("formulaire")).toBeNull();
    expect(screen.getByRole("link", { name: "Ajouter un type d'activité" })).toHaveAttribute("href", "/academio/types/new");
    fireEvent.focus(type);
    const options = within(screen.getByRole("listbox")).getAllByRole("option");
    expect(options.map((o) => o.textContent)).toEqual(["Concevoir sa forêt comestibleWorkflow : 9 étapes", "Taille d'étéPas encore de workflow"]);
  });

  it("chercher un type au clavier le choisit, le formulaire se remplit de son gabarit, le focus reste dans le champ", async () => {
    stub();
    const router = renderPage("/academy/sessions/new");
    const type = await screen.findByRole("combobox", { name: "Type d'activité" });
    type.focus();
    fireEvent.change(type, { target: { value: "foret" } });
    expect(within(screen.getByRole("listbox")).getAllByRole("option")).toHaveLength(1);
    expect(screen.getByText("1 résultat")).toBeInTheDocument();
    fireEvent.keyDown(type, { key: "Enter" });
    await screen.findByTestId("formulaire");
    expect(router.state.location.search).toBe("?type=1");
    expect(document.activeElement).toBe(screen.getByRole("combobox", { name: "Type d'activité" }));
    expect(screen.getByRole("combobox", { name: "Type d'activité" })).toHaveValue("Concevoir sa forêt comestible");
    expect(screen.getByRole("textbox", { name: "Nom de la session" })).toHaveValue("Concevoir sa forêt comestible");
    expect(screen.getByRole("spinbutton", { name: "Prix (€)" })).toHaveValue(1450);
    expect(screen.getByRole("spinbutton", { name: "Acompte (€)" })).toHaveValue(725);
    expect(screen.getByRole("spinbutton", { name: "Places" })).toHaveValue(20);
    expect(screen.getByRole("combobox", { name: "Lieu" })).toHaveValue("À définir");
    expect(within(screen.getByTestId("animateurs-choisis")).getByText("Iris Exemple")).toBeInTheDocument();
    expect(screen.getByRole("checkbox", { name: /Lancer le workflow dès la création/ })).toBeChecked();
    expect(screen.getByText(/Les 9 étapes prévues pour « Concevoir sa forêt comestible »/)).toBeInTheDocument();
    expect(screen.getByText(/sont repris de « Concevoir sa forêt comestible »/)).toBeInTheDocument();
  });

  it("un type sans workflow le dit, sans case à cocher", async () => {
    stub();
    renderPage("/academy/sessions/new?type=2");
    const workflow = await screen.findByTestId("workflow");
    expect(within(workflow).queryByRole("checkbox")).toBeNull();
    expect(workflow).toHaveTextContent("« Taille d'été » n'a pas encore de workflow.");
  });

  it("les journées : en ajouter met le focus sur sa date, en retirer le rend à la voisine", async () => {
    stub();
    renderPage("/academy/sessions/new?type=1");
    await screen.findByTestId("formulaire");
    expect(screen.queryByRole("button", { name: /Retirer cette journée/ })).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: "+ Ajouter une journée" }));
    const dates = screen.getAllByTestId("journee-date");
    expect(dates).toHaveLength(2);
    await waitFor(() => expect(document.activeElement).toBe(dates[1]));
    expect(screen.getByRole("group", { name: "Journée 2" })).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Retirer cette journée 2" }));
    await waitFor(() => expect(document.activeElement).toBe(screen.getAllByTestId("journee-date")[0]));
    expect(screen.getAllByTestId("journee-date")).toHaveLength(1);
  });

  it("le lieu et les animateur·rices se cherchent ; retirer une pastille garde le focus", async () => {
    stub();
    renderPage("/academy/sessions/new?type=1");
    await screen.findByTestId("formulaire");
    const venue = screen.getByRole("combobox", { name: "Lieu" });
    venue.focus();
    fireEvent.change(venue, { target: { value: "verger" } });
    fireEvent.click(within(screen.getByRole("listbox")).getByRole("option", { name: "Verger d'Erpent" }));
    expect(venue).toHaveValue("Verger d'Erpent");

    const people = screen.getByRole("combobox", { name: "Animateur·rices" });
    people.focus();
    fireEvent.change(people, { target: { value: "zoe" } });
    fireEvent.keyDown(people, { key: "Enter" });
    const chosen = screen.getByTestId("animateurs-choisis");
    expect(within(chosen).getAllByRole("listitem").map((l) => l.textContent)).toEqual(["Iris Exemple×", "Zoé Démo×"]);
    expect(screen.getByText("Zoé Démo ajouté·e.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Retirer Iris Exemple" }));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Retirer Zoé Démo" })));
    fireEvent.click(screen.getByRole("button", { name: "Retirer Zoé Démo" }));
    await waitFor(() => expect(document.activeElement).toBe(people));
  });

  it("Échap referme la liste sans rien choisir", async () => {
    stub();
    renderPage("/academy/sessions/new?type=1");
    await screen.findByTestId("formulaire");
    const venue = screen.getByRole("combobox", { name: "Lieu" });
    venue.focus();
    fireEvent.keyDown(venue, { key: "ArrowDown" });
    fireEvent.keyDown(venue, { key: "ArrowDown" });
    expect(venue).toHaveAttribute("aria-activedescendant");
    fireEvent.keyDown(venue, { key: "Escape" });
    expect(venue).toHaveAttribute("aria-expanded", "false");
    expect(venue).toHaveValue("À définir");
  });

  it("créer envoie le formulaire au service v1 puis ouvre la page de la session", async () => {
    const calls = stub();
    const router = renderPage("/academy/sessions/new?type=1");
    await screen.findByTestId("formulaire");
    fireEvent.change(screen.getByRole("textbox", { name: "Nom de la session" }), { target: { value: "Forêt comestible 2027" } });
    fireEvent.change(screen.getAllByTestId("journee-date")[0]!, { target: { value: "2027-01-09" } });
    fireEvent.change(screen.getByRole("combobox", { name: "Inscription" }), { target: { value: "invite" } });
    fireEvent.click(screen.getByRole("checkbox", { name: "Hébergement requis" }));
    fireEvent.click(screen.getByRole("checkbox", { name: /Lancer le workflow/ }));
    fireEvent.click(screen.getByRole("button", { name: "Créer l'activité" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/sessions/77"));
    const post = calls.find((a) => a.methode === "POST")!;
    expect(post.url).toBe("/api/v1/my/academy/sessions/new");
    expect(post.corps).toEqual({
      session: {
        training_type_id: 1, name: "Forêt comestible 2027", training_location_id: null, price_euros: "1450", deposit_euros: "725", vat_rate: "21",
        max_participants: "20", registration_mode: "invite", requires_accommodation: true, start_workflow: false, facilitator_ids: [5],
        days: [{ date: "2027-01-09", starts: "09:00", ends: "17:00" }],
      },
    });
  });

  it("un refus (422) affiche les messages de la v1 et y met le focus ; rien n'est quitté", async () => {
    const calls = stub({ creation: { status: 422, corps: { error: { code: "invalid", messages: ["Nom doit être rempli(e)", "La journée du 9 janvier 2027 finit avant de commencer"] } } } });
    const router = renderPage("/academy/sessions/new?type=1");
    await screen.findByTestId("formulaire");
    const create = screen.getByRole("button", { name: "Créer l'activité" });
    fireEvent.click(create);
    const errors = await screen.findByTestId("erreurs");
    expect(errors).toHaveAttribute("role", "alert");
    expect(within(errors).getAllByRole("listitem").map((l) => l.textContent)).toEqual(["Nom doit être rempli(e)", "La journée du 9 janvier 2027 finit avant de commencer"]);
    await waitFor(() => expect(document.activeElement).toBe(errors));
    expect(router.state.location.pathname).toBe("/academy/sessions/new");
    expect(calls.filter((a) => a.methode === "POST")).toHaveLength(1);
  });

  it("un nom vide : rien n'est envoyé, le champ est marqué invalide et prend le focus", async () => {
    const calls = stub();
    renderPage("/academy/sessions/new?type=1");
    await screen.findByTestId("formulaire");
    const name = screen.getByRole("textbox", { name: "Nom de la session" });
    fireEvent.change(name, { target: { value: "  " } });
    fireEvent.click(screen.getByRole("button", { name: "Créer l'activité" }));
    await waitFor(() => expect(document.activeElement).toBe(name));
    expect(name).toHaveAttribute("aria-invalid", "true");
    expect(name).toHaveAccessibleDescription(/Donne un nom à la session\./);
    expect(calls.some((a) => a.methode === "POST")).toBe(false);
    fireEvent.change(name, { target: { value: "Forêt comestible 2027" } });
    expect(name).not.toHaveAttribute("aria-invalid");
  });

  it("« aucun résultat » est une option inerte de la liste", async () => {
    stub();
    renderPage("/academy/sessions/new?type=1");
    await screen.findByTestId("formulaire");
    const venue = screen.getByRole("combobox", { name: "Lieu" });
    venue.focus();
    fireEvent.change(venue, { target: { value: "zzzz" } });
    const option = within(screen.getByRole("listbox")).getByRole("option", { name: "Aucun résultat." });
    expect(option).toHaveAttribute("aria-disabled", "true");
  });

  it("pendant l'envoi, le bouton est aria-disabled et un second clic n'envoie rien", async () => {
    let finish: (r: Response) => void = () => {};
    const calls = stub();
    const fetchInitial = globalThis.fetch as unknown as (u: string, i?: RequestInit) => Promise<Response>;
    vi.stubGlobal("fetch", vi.fn().mockImplementation((u: string, i?: RequestInit) => {
      if (i?.method === "POST") {
        calls.push({ url: u, methode: "POST", corps: undefined });
        return new Promise<Response>((r) => (finish = r));
      }
      return fetchInitial(u, i);
    }));
    renderPage("/academy/sessions/new?type=1");
    await screen.findByTestId("formulaire");
    const create = screen.getByRole("button", { name: "Créer l'activité" });
    fireEvent.click(create);
    await waitFor(() => expect(create).toHaveAttribute("aria-disabled", "true"));
    expect(create).not.toBeDisabled();
    fireEvent.click(create);
    expect(calls.filter((a) => a.methode === "POST")).toHaveLength(1);
    expect(screen.getByText("Création de l'activité…")).toBeInTheDocument();
    await act(async () => finish(new Response(JSON.stringify({ session: { id: 1, session_id: 2, url: "/app/academy/sessions/2" } }), { status: 201 })));
  });

  it("sans la lentille : ni requête ni formulaire, l'accès réservé", async () => {
    const calls = stub({ grants: [] });
    renderPage("/academy/sessions/new");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
    expect(calls.some((a) => a.url.includes("/my/academy/sessions/new"))).toBe(false);
  });

  it("la recherche ignore les accents et la casse", () => {
    expect(withoutAccents("Forêt Comestible")).toBe("foret comestible");
  });
});
