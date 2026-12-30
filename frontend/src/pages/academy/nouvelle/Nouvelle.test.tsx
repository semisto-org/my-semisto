import { QueryClientProvider } from "@tanstack/react-query";
import { act, cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../../app/App";
import type { NouvelleActivite } from "../../../api/academyNouvelle";
import { repondreSommaireVide } from "../../../test/sommaireVide";
import { sansAccents } from "./ChampRecherche";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const TYPES: NouvelleActivite["types"] = [
  { id: 1, nom: "Concevoir sa forêt comestible", couleur: "#b01a19", description: "Formation longue, trente jours", etapes: 9 },
  { id: 2, nom: "Taille d'été", couleur: "#EF4444", description: null, etapes: 0 },
];
const MODES = [{ cle: "open", libelle: "Ouverte" }, { cle: "invite", libelle: "Sur invitation" }, { cle: "closed", libelle: "Fermée" }];
const SANS_TYPE: NouvelleActivite = { types: TYPES, formulaire: null, lieux: [], animateurs: [], modes_inscription: MODES, liens: { nouveau_type: "/academio/types/new" } };
const avecType = (id: number): NouvelleActivite => ({
  ...SANS_TYPE,
  formulaire: {
    type_id: id, nom: TYPES.find((t) => t.id === id)!.nom, journees: [{ date: null, debut: "09:00", fin: "17:00" }],
    lieu_id: null, animateur_ids: [5], prix: id === 1 ? "1450" : null, acompte: id === 1 ? "725" : null, tva: "21",
    places: id === 1 ? 20 : null, inscription: "open", hebergement: false, lancer_workflow: true, etapes_workflow: TYPES.find((t) => t.id === id)!.etapes,
  },
  lieux: [{ id: 30, nom: "Les 4 Sources, Yvoir", compatible: true }, { id: 31, nom: "Verger d'Erpent", compatible: false }],
  animateurs: [{ id: 5, nom: "Iris Exemple" }, { id: 6, nom: "Théo Exemple" }, { id: 7, nom: "Zoé Démo" }],
});

type Appel = { url: string; methode: string; corps: unknown };

function stub({ grants = ["academio"], creation = { status: 201, corps: { session: { id: 40, session_id: 77, url: "/app/academy/sessions/77" } } as unknown } } = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      appels.push({ url, methode: init?.method ?? "GET", corps: init?.body ? JSON.parse(String(init.body)) : undefined });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.includes("/my/academy/sessions/new") && init?.method === "POST") return ok(creation.corps, creation.status);
      if (url.includes("/my/academy/sessions/new")) {
        const type = new URL(url, "http://x").searchParams.get("type");
        return ok({ academy_nouvelle: type ? avecType(Number(type)) : SANS_TYPE });
      }
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return appels;
}

function renderPage(entree: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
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
    const lieu = screen.getByRole("combobox", { name: "Lieu" });
    lieu.focus();
    fireEvent.change(lieu, { target: { value: "verger" } });
    fireEvent.click(within(screen.getByRole("listbox")).getByRole("option", { name: "Verger d'Erpent" }));
    expect(lieu).toHaveValue("Verger d'Erpent");

    const gens = screen.getByRole("combobox", { name: "Animateur·rices" });
    gens.focus();
    fireEvent.change(gens, { target: { value: "zoe" } });
    fireEvent.keyDown(gens, { key: "Enter" });
    const choisis = screen.getByTestId("animateurs-choisis");
    expect(within(choisis).getAllByRole("listitem").map((l) => l.textContent)).toEqual(["Iris Exemple×", "Zoé Démo×"]);
    expect(screen.getByText("Zoé Démo ajouté·e.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Retirer Iris Exemple" }));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Retirer Zoé Démo" })));
    fireEvent.click(screen.getByRole("button", { name: "Retirer Zoé Démo" }));
    await waitFor(() => expect(document.activeElement).toBe(gens));
  });

  it("Échap referme la liste sans rien choisir", async () => {
    stub();
    renderPage("/academy/sessions/new?type=1");
    await screen.findByTestId("formulaire");
    const lieu = screen.getByRole("combobox", { name: "Lieu" });
    lieu.focus();
    fireEvent.keyDown(lieu, { key: "ArrowDown" });
    fireEvent.keyDown(lieu, { key: "ArrowDown" });
    expect(lieu).toHaveAttribute("aria-activedescendant");
    fireEvent.keyDown(lieu, { key: "Escape" });
    expect(lieu).toHaveAttribute("aria-expanded", "false");
    expect(lieu).toHaveValue("À définir");
  });

  it("créer envoie le formulaire au service v1 puis ouvre la page de la session", async () => {
    const appels = stub();
    const router = renderPage("/academy/sessions/new?type=1");
    await screen.findByTestId("formulaire");
    fireEvent.change(screen.getByRole("textbox", { name: "Nom de la session" }), { target: { value: "Forêt comestible 2027" } });
    fireEvent.change(screen.getAllByTestId("journee-date")[0]!, { target: { value: "2027-01-09" } });
    fireEvent.change(screen.getByRole("combobox", { name: "Inscription" }), { target: { value: "invite" } });
    fireEvent.click(screen.getByRole("checkbox", { name: "Hébergement requis" }));
    fireEvent.click(screen.getByRole("checkbox", { name: /Lancer le workflow/ }));
    fireEvent.click(screen.getByRole("button", { name: "Créer l'activité" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/sessions/77"));
    const post = appels.find((a) => a.methode === "POST")!;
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
    const appels = stub({ creation: { status: 422, corps: { error: { code: "invalid", messages: ["Nom doit être rempli(e)", "La journée du 9 janvier 2027 finit avant de commencer"] } } } });
    const router = renderPage("/academy/sessions/new?type=1");
    await screen.findByTestId("formulaire");
    const creer = screen.getByRole("button", { name: "Créer l'activité" });
    fireEvent.click(creer);
    const erreurs = await screen.findByTestId("erreurs");
    expect(erreurs).toHaveAttribute("role", "alert");
    expect(within(erreurs).getAllByRole("listitem").map((l) => l.textContent)).toEqual(["Nom doit être rempli(e)", "La journée du 9 janvier 2027 finit avant de commencer"]);
    await waitFor(() => expect(document.activeElement).toBe(erreurs));
    expect(router.state.location.pathname).toBe("/academy/sessions/new");
    expect(appels.filter((a) => a.methode === "POST")).toHaveLength(1);
  });

  it("un nom vide : rien n'est envoyé, le champ est marqué invalide et prend le focus", async () => {
    const appels = stub();
    renderPage("/academy/sessions/new?type=1");
    await screen.findByTestId("formulaire");
    const nom = screen.getByRole("textbox", { name: "Nom de la session" });
    fireEvent.change(nom, { target: { value: "  " } });
    fireEvent.click(screen.getByRole("button", { name: "Créer l'activité" }));
    await waitFor(() => expect(document.activeElement).toBe(nom));
    expect(nom).toHaveAttribute("aria-invalid", "true");
    expect(nom).toHaveAccessibleDescription(/Donne un nom à la session\./);
    expect(appels.some((a) => a.methode === "POST")).toBe(false);
    fireEvent.change(nom, { target: { value: "Forêt comestible 2027" } });
    expect(nom).not.toHaveAttribute("aria-invalid");
  });

  it("« aucun résultat » est une option inerte de la liste", async () => {
    stub();
    renderPage("/academy/sessions/new?type=1");
    await screen.findByTestId("formulaire");
    const lieu = screen.getByRole("combobox", { name: "Lieu" });
    lieu.focus();
    fireEvent.change(lieu, { target: { value: "zzzz" } });
    const option = within(screen.getByRole("listbox")).getByRole("option", { name: "Aucun résultat." });
    expect(option).toHaveAttribute("aria-disabled", "true");
  });

  it("pendant l'envoi, le bouton est aria-disabled et un second clic n'envoie rien", async () => {
    let finir: (r: Response) => void = () => {};
    const appels = stub();
    const fetchInitial = globalThis.fetch as unknown as (u: string, i?: RequestInit) => Promise<Response>;
    vi.stubGlobal("fetch", vi.fn().mockImplementation((u: string, i?: RequestInit) => {
      if (i?.method === "POST") {
        appels.push({ url: u, methode: "POST", corps: undefined });
        return new Promise<Response>((r) => (finir = r));
      }
      return fetchInitial(u, i);
    }));
    renderPage("/academy/sessions/new?type=1");
    await screen.findByTestId("formulaire");
    const creer = screen.getByRole("button", { name: "Créer l'activité" });
    fireEvent.click(creer);
    await waitFor(() => expect(creer).toHaveAttribute("aria-disabled", "true"));
    expect(creer).not.toBeDisabled();
    fireEvent.click(creer);
    expect(appels.filter((a) => a.methode === "POST")).toHaveLength(1);
    expect(screen.getByText("Création de l'activité…")).toBeInTheDocument();
    await act(async () => finir(new Response(JSON.stringify({ session: { id: 1, session_id: 2, url: "/app/academy/sessions/2" } }), { status: 201 })));
  });

  it("sans la lentille : ni requête ni formulaire, l'accès réservé", async () => {
    const appels = stub({ grants: [] });
    renderPage("/academy/sessions/new");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
    expect(appels.some((a) => a.url.includes("/my/academy/sessions/new"))).toBe(false);
  });

  it("la recherche ignore les accents et la casse", () => {
    expect(sansAccents("Forêt Comestible")).toBe("foret comestible");
  });
});
