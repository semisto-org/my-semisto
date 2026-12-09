import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { FormulaireIdee, Positionnement } from "../../api/memberMissions";
import { attendreFocus } from "../../test/attentes";
import { repondreSommaireVide } from "../../test/sommaireVide";

// « Proposer une mission » et « Mon positionnement » (v2). Personnes et textes fictifs.

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const FORMULAIRE: FormulaireIdee = {
  hubs: [],
  chantiers: [
    { cle: "kids", libelle: "Semisto Kids" },
    { cle: "experience", libelle: "Semisto Experience" },
  ],
  durees: [
    { cle: "one_off", libelle: "Ponctuelle" },
    { cle: "role", libelle: "Rôle dans la durée" },
  ],
  intro: "Une idée de mission ? Propose-la : l'équipe du hub la relit.",
};

const POSITIONNEMENT: Positionnement = {
  path: "practicing",
  chantiers: ["kids"],
  time: "two_four_week",
  duration: null,
  location: "Namur",
  profession: "",
  attracted: "",
  contributions: "",
  message: "",
  hero_alerts: false,
  max_chantiers: 3,
  text_limit: 1000,
  lecture_seule: false,
  textes: {
    intro: "Quelques questions pour te proposer les missions qui te correspondent.",
    location: "Où habites-tu ?",
    location_placeholder: "Ta commune",
    profession: "Ton métier ou ton activité",
    attracted: "Qu'est-ce qui t'attire chez Semisto ?",
    contributions: "Qu'aimerais-tu apporter ?",
    contributions_placeholder: "Tes savoir-faire",
    message: "Un mot pour l'équipe ?",
    alerts: "Préviens-moi par e-mail quand une mission s'ouvre dans mes chantiers",
    submit: "Enregistrer mon positionnement",
    path_label: "Où en es-tu avec les jardins-forêts ?",
    chantiers_label: "Quels chantiers t'attirent ?",
    time_label: "Combien de temps peux-tu donner ?",
    duration_label: "Sur quelle durée ?",
    chantiers_hint: "Trois au plus.",
  },
  choix: {
    paths: [
      { cle: "discovering", libelle: "Je découvre" },
      { cle: "practicing", libelle: "J'ai une pratique régulière" },
    ],
    chantiers: [
      { cle: "kids", libelle: "Semisto Kids" },
      { cle: "experience", libelle: "Semisto Experience" },
      { cle: "communication", libelle: "Communication" },
      { cle: "transversal", libelle: "Transversal" },
    ],
    times: [
      { cle: "few_hours_month", libelle: "Quelques heures par mois" },
      { cle: "two_four_week", libelle: "2 à 4 h par semaine" },
    ],
    durations: [
      { cle: "one_off", libelle: "Ponctuel (une mission courte)" },
      { cle: "year_plus", libelle: "1 an ou plus" },
    ],
  },
};

type Reponse = { status: number; body: unknown };

function stub(route: (url: string, method: string, body: unknown) => Reponse | undefined) {
  const appels: { url: string; method: string; body: unknown }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      appels.push({ url, method, body });
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const r = route(url, method, body);
      return Promise.resolve(new Response(JSON.stringify((r ?? { body: { error: { code: "not_found" } } }).body), { status: r?.status ?? 404 }));
    }),
  );
  return appels;
}

const ecrits = (appels: { method: string; body: unknown }[]) => appels.filter((a) => a.method !== "GET");

function renderPage(chemin: string) {
  const router = createMemoryRouter(routes, { initialEntries: [chemin] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Proposer une mission", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("un titre manquant prend le focus ; l'idée part avec son chantier et sa durée, puis la page de la mission s'ouvre", async () => {
    const appels = stub((url, method) => {
      if (url.endsWith("/my/missions/proposal")) return { status: 200, body: { member_mission_proposal: FORMULAIRE } };
      if (url.endsWith("/my/missions/proposals") && method === "POST")
        return { status: 201, body: { id: 9, lien: "/app/member/missions/9", notice: "Merci ! Ton idée est proposée." } };
      return undefined;
    });
    const router = renderPage("/member/missions/propose");
    await attendreFocus("heading", { level: 1, name: "Proposer une mission" });
    expect(screen.getByText(FORMULAIRE.intro)).toBeInTheDocument();
    expect(screen.queryByLabelText("Hub")).not.toBeInTheDocument();

    fireEvent.click(screen.getByRole("button", { name: "Proposer" }));
    await attendreFocus("textbox", { name: "Titre" });
    expect(screen.getByRole("alert")).toHaveTextContent("Donne un titre à ton idée.");
    expect(ecrits(appels)).toHaveLength(0);

    fireEvent.change(screen.getByRole("textbox", { name: "Titre" }), { target: { value: "  Atelier de greffe " } });
    fireEvent.change(screen.getByRole("combobox", { name: "Chantier" }), { target: { value: "kids" } });
    fireEvent.change(screen.getByRole("combobox", { name: "Durée" }), { target: { value: "role" } });
    fireEvent.click(screen.getByRole("button", { name: "Proposer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/member/missions/9"));
    expect(ecrits(appels)[0]!.body).toEqual({ title: "Atelier de greffe", description: "", category: "kids", duration_kind: "role" });
  });

  it("une idée sans chantier part avec category null ; avec plusieurs hubs, le hub se choisit dans une liste cherchable", async () => {
    const appels = stub((url, method) => {
      if (url.endsWith("/my/missions/proposal"))
        return { status: 200, body: { member_mission_proposal: { ...FORMULAIRE, hubs: [{ id: 1, nom: "Semisto Wallonie" }, { id: 2, nom: "Semisto Bruxelles" }] } } };
      if (url.endsWith("/my/missions/proposals") && method === "POST")
        return { status: 201, body: { id: 9, lien: "/app/member/missions/9", notice: "Merci !" } };
      return undefined;
    });
    const router = renderPage("/member/missions/propose");
    await attendreFocus("heading", { level: 1, name: "Proposer une mission" });
    const hub = screen.getByRole("combobox", { name: "Hub" });
    expect(hub).toHaveValue("Semisto Wallonie");
    fireEvent.change(hub, { target: { value: "bruxelles" } });
    fireEvent.click(screen.getByRole("option", { name: "Semisto Bruxelles" }));
    fireEvent.change(screen.getByRole("textbox", { name: "Titre" }), { target: { value: "Idée libre" } });
    fireEvent.click(screen.getByRole("button", { name: "Proposer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/member/missions/9"));
    expect(ecrits(appels)[0]!.body).toEqual({ title: "Idée libre", description: "", category: null, duration_kind: "one_off", hub_id: 2 });
  });

  it("un refus du serveur sur un champ y met le focus ; en prise d'identité, l'écran le dit", async () => {
    stub((url, method) => {
      if (url.endsWith("/my/missions/proposal")) return { status: 200, body: { member_mission_proposal: FORMULAIRE } };
      if (method === "POST") return { status: 422, body: { error: { code: "invalid", field: "category", message: "Chantier n'est pas inclus dans la liste" } } };
      return undefined;
    });
    renderPage("/member/missions/propose");
    await attendreFocus("heading", { level: 1, name: "Proposer une mission" });
    fireEvent.change(screen.getByRole("textbox", { name: "Titre" }), { target: { value: "Idée" } });
    fireEvent.click(screen.getByRole("button", { name: "Proposer" }));
    await attendreFocus("combobox", { name: "Chantier" });
    expect(screen.getByRole("combobox", { name: "Chantier" })).toHaveAttribute("aria-invalid", "true");
    expect(screen.getByRole("alert")).toHaveTextContent("Chantier n'est pas inclus dans la liste");
    cleanup();
    vi.unstubAllGlobals();

    stub((url) => (url.endsWith("/my/missions/proposal") ? { status: 403, body: { error: { code: "impersonation_refused" } } } : undefined));
    renderPage("/member/missions/propose");
    expect(await screen.findByTestId("proposal-prise")).toHaveTextContent("propose une mission en ton nom propre");
    expect(screen.queryByRole("button", { name: "Proposer" })).not.toBeInTheDocument();
  });
});

describe("Mon positionnement", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("relu tel quel ; au-delà de trois chantiers le focus revient aux chantiers, sinon tout part et la liste s'ouvre", async () => {
    const appels = stub((url, method) => {
      if (url.endsWith("/my/missions/positioning") && method === "PATCH")
        return { status: 200, body: { member_positioning: POSITIONNEMENT, notice: "Merci ! Ton positionnement est enregistré.", lien: "/app/member/missions" } };
      if (url.endsWith("/my/missions/positioning")) return { status: 200, body: { member_positioning: POSITIONNEMENT } };
      if (url.endsWith("/my/missions")) return { status: 500, body: {} };
      return undefined;
    });
    const router = renderPage("/member/missions/positioning");
    await attendreFocus("heading", { level: 1, name: "Mon positionnement" });
    expect(screen.getByRole("radio", { name: "J'ai une pratique régulière" })).toBeChecked();
    expect(screen.getByRole("checkbox", { name: "Semisto Kids" })).toBeChecked();
    expect(screen.getByRole("radio", { name: "2 à 4 h par semaine" })).toBeChecked();
    expect(screen.getByRole("textbox", { name: "Où habites-tu ?" })).toHaveValue("Namur");
    expect(screen.getByRole("group", { name: "Quels chantiers t'attirent ?" })).toHaveAccessibleDescription("Trois au plus.");

    for (const nom of ["Semisto Experience", "Communication", "Transversal"]) fireEvent.click(screen.getByRole("checkbox", { name: nom }));
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer mon positionnement" }));
    await attendreFocus("checkbox", { name: "Semisto Kids" });
    expect(screen.getByRole("alert")).toHaveTextContent("Choisis 3 chantiers au plus.");
    expect(ecrits(appels)).toHaveLength(0);

    fireEvent.click(screen.getByRole("checkbox", { name: "Transversal" }));
    fireEvent.click(screen.getByRole("radio", { name: "1 an ou plus" }));
    fireEvent.click(screen.getByRole("checkbox", { name: /Préviens-moi par e-mail/ }));
    fireEvent.change(screen.getByRole("textbox", { name: "Un mot pour l'équipe ?" }), { target: { value: "Bonjour" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer mon positionnement" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/member/missions"));
    expect(ecrits(appels)[0]!.body).toEqual({
      path: "practicing",
      chantiers: ["kids", "experience", "communication"],
      time: "two_four_week",
      duration: "year_plus",
      location: "Namur",
      profession: "",
      attracted: "",
      contributions: "",
      message: "Bonjour",
      hero_alerts: true,
    });
  });

  it("enregistré tel quel, une durée non répondue part en null", async () => {
    const appels = stub((url, method) => {
      if (url.endsWith("/my/missions/positioning") && method === "PATCH")
        return { status: 200, body: { member_positioning: POSITIONNEMENT, notice: "Merci !", lien: "/app/member/missions" } };
      if (url.endsWith("/my/missions/positioning")) return { status: 200, body: { member_positioning: POSITIONNEMENT } };
      return undefined;
    });
    const router = renderPage("/member/missions/positioning");
    await attendreFocus("heading", { level: 1, name: "Mon positionnement" });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer mon positionnement" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/member/missions"));
    expect(ecrits(appels)[0]!.body).toMatchObject({ path: "practicing", duration: null });
  });

  it("en prise d'identité, il se lit sans s'écrire", async () => {
    stub((url) => (url.endsWith("/my/missions/positioning") ? { status: 200, body: { member_positioning: { ...POSITIONNEMENT, lecture_seule: true } } } : undefined));
    renderPage("/member/missions/positioning");
    await attendreFocus("heading", { level: 1, name: "Mon positionnement" });
    expect(screen.getByTestId("positioning-prise")).toBeInTheDocument();
    expect(screen.getByRole("radio", { name: "J'ai une pratique régulière" })).toBeDisabled();
    expect(screen.queryByRole("button", { name: "Enregistrer mon positionnement" })).not.toBeInTheDocument();
  });
});
