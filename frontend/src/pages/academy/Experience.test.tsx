import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Calendrier, DateDuCalendrier, PageDate, Proposition } from "../../api/academyExperience";
import { repondreSommaireVide } from "../../test/sommaireVide";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const o = (cle: string, libelle: string, url: string) => ({ cle, libelle, url });

const date = (id: number, jour: string, x: Partial<DateDuCalendrier> = {}): DateDuCalendrier => ({
  id, date: jour, debut: "09:30", fin: "15:30", etat: "open", etat_libelle: "Ouverte", theme: null, lieu: "Jardins d'ici",
  propositions: 0, session: null, date_limite: "2026-12-13", url: `/app/academy/experience/${id}`, ...x,
});

function calendrier(annee: number, dates: DateDuCalendrier[], x: Partial<Calendrier> = {}): Calendrier {
  return {
    onglets: [o("activities", "Activités", "/app/academy"), o("tasks", "Tâches", "/academio/tasks")],
    sous_onglets: [o("activities", "Activités", "/app/academy"), o("types", "Types d'activité", "/academio/types"), o("experience", "Experience", "/app/academy/experience")],
    volets: [
      o("dates", "Dates", "/app/academy/experience"), o("trainers", "Formateur·rices", "/academio/experience/trainers"),
      o("agreement", "Convention", "/academio/experience/convention"),
    ],
    annee, annees: [2026, 2027],
    types: [{ id: 3, nom: "Semisto Experience" }],
    lieux: [{ id: 9, nom: "Jardins d'ici" }, { id: 10, nom: "Naninne" }],
    liens: { types: "/academio/types" },
    deuxiemes_samedis: true,
    modele: { date: "2027-01-09", debut: "09:30", fin: "15:30", type_id: 3, lieu_id: 9 },
    dates,
    ...x,
  };
}

const proposition = (id: number, titre: string, x: Partial<Proposition> = {}): Proposition => ({
  id, titre, formateur: "Julie EXEMPLE", adhesion: { cle: "none", libelle: "Pas encore membre" }, statut: "submitted", statut_libelle: "À examiner",
  resume: "Une journée au jardin.", details: [{ libelle: "Déroulé", texte: "10h théorie" }], minimum: 6, maximum: 14,
  prix_cents: 5000, frais_cents: 4250, frais: [{ libelle: "Porte-greffes", montant_cents: 4250 }], remuneration: "Facture",
  facturation_nom: "Julie Exemple", facturation_numero: "BE0000000000", contact: "email masqué", telephone: null,
  convention: "Convention v1 acceptée le 07/10/2026", minimum_reglable: true, retenable: true, declinable: true, ...x,
});

const PAGE = (x: Partial<PageDate> = {}): PageDate => ({
  date: {
    id: 21, date: "2027-03-13", debut: "09:30", fin: "15:30", etat: "open", etat_libelle: "Ouverte", type_id: 3, lieu_id: 9,
    theme: "Greffe", notes: "", date_limite: "2026-12-13", statut: "open", fermable: true,
  },
  types: [{ id: 3, nom: "Semisto Experience" }],
  lieux: [{ id: 9, nom: "Jardins d'ici" }],
  session: null,
  session_retenue: null,
  propositions: [proposition(31, "Greffer ses fruitiers"), proposition(32, "Tailler en hiver")],
  supprimable: false,
  liens: { calendrier: "/app/academy/experience?year=2027", v1: "/academio/experience/21/edit" },
  ...x,
});

type Appel = { url: string; method: string; body?: unknown };
type Etat = { calendriers: Record<string, Calendrier>; page: PageDate; reponses?: Record<string, [unknown, number]> };

function stub(etat: Etat, { grants = ["academio"] }: { grants?: string[] } = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      const body = init?.body ? JSON.parse(String(init.body)) : undefined;
      appels.push({ url, method, body });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(s === 204 ? null : JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const prevue = etat.reponses?.[`${method} ${url}`];
      if (prevue) return ok(prevue[0], prevue[1]);
      if (url.startsWith("/api/v1/my/academy/experience/")) return ok({ academy_experience_date: etat.page });
      if (url.startsWith("/api/v1/my/academy/experience")) {
        const annee = new URL(url, "http://x").searchParams.get("year") ?? "defaut";
        return ok({ academy_experience: etat.calendriers[annee] ?? etat.calendriers.defaut });
      }
      return ok({});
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

describe("Academy, Semisto Experience", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le calendrier : fil d'Ariane, onglets, volets en v1, années, une ligne par date groupée par mois", async () => {
    stub({
      calendriers: {
        defaut: calendrier(2027, [
          date(21, "2027-03-13", { theme: "Greffe", propositions: 2 }),
          date(22, "2027-03-27", { etat: "closed", etat_libelle: "Fermée", date_limite: null, lieu: null }),
          date(23, "2027-04-10", { etat: "assigned", etat_libelle: "Attribuée", session: { nom: "Tailler en hiver" }, date_limite: null }),
        ]),
      },
      page: PAGE(),
    });
    renderPage("/academy/experience");
    expect(await screen.findByRole("heading", { level: 1, name: "Semisto Experience" })).toBeInTheDocument();
    await screen.findAllByTestId("date");
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByText("Experience")).toHaveAttribute("aria-current", "page");
    expect(within(screen.getByRole("navigation", { name: "Activités" })).getByRole("link", { name: "Experience" })).toHaveAttribute("aria-current", "page");
    const volets = screen.getByRole("navigation", { name: "Semisto Experience" });
    expect(within(volets).getByRole("link", { name: "Dates" })).toHaveAttribute("aria-current", "page");
    expect(within(volets).getByRole("link", { name: "Formateur·rices" })).toHaveAttribute("href", "/academio/experience/trainers");
    expect(within(screen.getByRole("navigation", { name: "Années" })).getByRole("link", { name: "2027" })).toHaveAttribute("aria-current", "page");

    expect(screen.getAllByRole("heading", { level: 2 }).map((h) => h.textContent)).toEqual(["Mars 2027", "Avril 2027"]);
    expect(screen.getByText("3 dates")).toBeInTheDocument();
    const [mars, fermee, avril] = screen.getAllByTestId("date");
    expect(mars).toHaveAttribute("href", "/academy/experience/21");
    expect(mars).toHaveTextContent("Samedi 13 mars09:30 – 15:30Ouverte2 propositions");
    expect(mars).toHaveTextContent("Greffe · Jardins d'ici");
    expect(mars).toHaveTextContent(/propositions jusqu'au 13 déc\.? 2026/);
    expect(fermee).toHaveTextContent("Fermée");
    expect(fermee).toHaveTextContent("Thème libre");
    expect(avril).toHaveTextContent("Attribuée");
    expect(avril).toHaveTextContent("Tailler en hiver");
    // Nom court : le jour et l'état ; le reste suit en description.
    expect(mars).toHaveAccessibleName("Samedi 13 mars Ouverte");
    expect(mars).toHaveAccessibleDescription(/^09:30 – 15:30 2 propositions Greffe · Jardins d'ici propositions jusqu'au 13 déc\.? 2026$/);
    expect(fermee).toHaveAccessibleDescription(/Thème libre/);
  });

  it("ouvrir une date : le formulaire se déplie, rien ne part avant le bouton, la nouvelle ligne reçoit le focus", async () => {
    const etat: Etat = { calendriers: { defaut: calendrier(2026, []), 2027: calendrier(2027, [date(40, "2027-01-09")]) }, page: PAGE() };
    etat.reponses = { "POST /api/v1/academio/experience_slots": [{ experience_slot: { id: 40, date: "2027-01-09" } }, 201] };
    const appels = stub(etat);
    const router = renderPage("/academy/experience");
    expect(await screen.findByRole("heading", { name: "Aucune date ouverte en 2026" })).toBeInTheDocument();
    const declencheur = screen.getByRole("button", { name: "Ouvrir une date", expanded: false });
    fireEvent.click(declencheur);
    const formulaire = screen.getByRole("form", { name: "Ouvrir une date" });
    await waitFor(() => expect(screen.getByRole("heading", { level: 2, name: "Ouvrir une date" })).toHaveFocus());
    expect(within(formulaire).getByLabelText("Date")).toHaveValue("2027-01-09");
    expect(within(formulaire).getByLabelText("Lieu")).toHaveValue("9");
    expect(within(formulaire).queryByLabelText("Type d'activité")).not.toBeInTheDocument();
    expect(within(formulaire).queryByLabelText("Fermer cette date")).not.toBeInTheDocument();
    fireEvent.change(within(formulaire).getByLabelText("Lieu"), { target: { value: "10" } });
    fireEvent.change(within(formulaire).getByLabelText("Thème de saison"), { target: { value: "Taille" } });
    expect(appels.some((a) => a.method === "POST")).toBe(false);

    fireEvent.change(within(formulaire).getByLabelText("Début"), { target: { value: "" } });
    fireEvent.click(within(formulaire).getByRole("button", { name: "Ouvrir la date" }));
    expect(within(formulaire).getByLabelText("Début")).toHaveFocus();
    expect(within(formulaire).getByLabelText("Début")).toHaveAttribute("aria-invalid", "true");
    expect(appels.some((a) => a.method === "POST")).toBe(false);
    fireEvent.change(within(formulaire).getByLabelText("Début"), { target: { value: "10:00" } });
    fireEvent.click(within(formulaire).getByRole("button", { name: "Ouvrir la date" }));

    expect(await screen.findByText("Date du 9 janvier 2027 ouverte.")).toHaveAttribute("role", "status");
    expect(appels.find((a) => a.method === "POST")).toMatchObject({
      body: { date: "2027-01-09", start_time: "10:00", end_time: "15:30", training_type_id: 3, training_location_id: 10, theme: "Taille", proposals_deadline: "", notes: "" },
    });
    expect(appels.find((a) => a.method === "POST")!.body).not.toHaveProperty("status");
    await waitFor(() => expect(router.state.location.search).toBe("?year=2027"));
    await waitFor(() => expect(screen.getByTestId("date")).toHaveFocus());
  });

  it("une erreur du serveur à l'ouverture est dite", async () => {
    const etat: Etat = { calendriers: { defaut: calendrier(2026, []) }, page: PAGE() };
    etat.reponses = { "POST /api/v1/academio/experience_slots": [{ error: { code: "invalid", messages: ["Propositions jusqu'au doit précéder la date"] } }, 422] };
    stub(etat);
    renderPage("/academy/experience");
    fireEvent.click(await screen.findByRole("button", { name: "Ouvrir une date", expanded: false }));
    fireEvent.click(screen.getByRole("button", { name: "Ouvrir la date" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Propositions jusqu'au doit précéder la date");
    fireEvent.click(screen.getByRole("button", { name: "Annuler" }));
    expect(screen.getByRole("button", { name: "Ouvrir une date", expanded: false })).toHaveFocus();
  });

  it("les deuxièmes samedis : une confirmation sur place, puis le compte annoncé", async () => {
    const etat: Etat = { calendriers: { defaut: calendrier(2027, []) }, page: PAGE() };
    etat.reponses = { "POST /api/v1/academio/experience_slots/second_saturdays?year=2027": [{ experience_slots: [{ id: 1 }, { id: 2 }, { id: 3 }] }, 201] };
    const appels = stub(etat);
    renderPage("/academy/experience");
    fireEvent.click(await screen.findByRole("button", { name: "Ouvrir les deuxièmes samedis de 2027" }));
    await waitFor(() => expect(screen.getByText("Ouvrir les deuxièmes samedis de 2027 ?")).toHaveFocus());
    expect(appels.some((a) => a.method === "POST")).toBe(false);
    fireEvent.click(screen.getByRole("button", { name: "Ouvrir" }));
    expect(await screen.findByText("3 deuxièmes samedis de 2027 sont ouverts.")).toHaveAttribute("role", "status");
    expect(appels.find((a) => a.method === "POST")).toMatchObject({ body: { training_type_id: 3, training_location_id: 9, start_time: "09:30", end_time: "15:30" } });
    expect(screen.getByRole("heading", { level: 1 })).toHaveFocus();
  });

  it("sans type Experience : on dit où le cocher, sans bouton d'ouverture", async () => {
    stub({ calendriers: { defaut: calendrier(2026, [], { types: [] }) }, page: PAGE() });
    renderPage("/academy/experience");
    expect(await screen.findByRole("heading", { name: "Aucun type d'activité Semisto Experience" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Voir les types d'activité" })).toHaveAttribute("href", "/academio/types");
    expect(screen.queryByRole("button", { name: "Ouvrir une date" })).not.toBeInTheDocument();
  });

  it("la page d'une date : les propositions, retenir après confirmation, le focus va à la session créée", async () => {
    const etat: Etat = { calendriers: { defaut: calendrier(2027, []) }, page: PAGE() };
    const appels = stub(etat);
    renderPage("/academy/experience/21");
    expect(await screen.findByRole("heading", { level: 1, name: "Samedi 13 mars 2027" })).toBeInTheDocument();
    expect(within(screen.getByRole("navigation", { name: "Fil d'Ariane" })).getByRole("link", { name: "Experience" })).toHaveAttribute("href", "/academy/experience?year=2027");
    const [greffe] = screen.getAllByTestId("proposition");
    expect(within(greffe!).getByRole("heading", { level: 3, name: "Greffer ses fruitiers" })).toBeInTheDocument();
    expect(greffe).toHaveTextContent("Pas encore membre");
    expect(greffe).toHaveTextContent("6 à 14 personnes");
    expect(greffe).toHaveTextContent("Contact public : email masqué");
    expect(screen.queryByRole("button", { name: "Supprimer la date" })).not.toBeInTheDocument();

    fireEvent.click(within(greffe!).getByRole("button", { name: "Retenir « Greffer ses fruitiers »" }));
    await waitFor(() => expect(within(greffe!).getByText(/crée la session et décline les autres/)).toHaveFocus());
    expect(appels.some((a) => a.method === "POST")).toBe(false);

    // La relecture : la date est attribuée, la session existe.
    etat.page = PAGE({
      date: { ...PAGE().date, etat: "assigned", etat_libelle: "Attribuée", statut: "assigned", fermable: false },
      session: { nom: "Greffer ses fruitiers", url: "/app/academy/sessions/77" },
      session_retenue: { proposition_id: 31, titre: "Greffer ses fruitiers", annulee_le: null, annulable: true, inscrits: 2, minimum: 6, sous_minimum: true },
      propositions: [
        proposition(31, "Greffer ses fruitiers", { statut: "selected", statut_libelle: "Retenue", retenable: false, declinable: false }),
        proposition(32, "Tailler en hiver", { statut: "declined", statut_libelle: "Non retenue", retenable: false, declinable: false }),
      ],
    });
    fireEvent.click(within(greffe!).getByRole("button", { name: "Retenir « Greffer ses fruitiers »" }));
    expect(await screen.findByText("« Greffer ses fruitiers » est retenue : la session est créée.")).toHaveAttribute("role", "status");
    expect(appels.find((a) => a.method === "POST")).toMatchObject({ url: "/api/v1/academio/experience_proposals/31/select" });
    const session = await screen.findByRole("link", { name: "Greffer ses fruitiers" });
    expect(session).toHaveAttribute("href", "/academy/sessions/77");
    await waitFor(() => expect(session).toHaveFocus());
    expect(screen.getByText("2 inscrits pour un minimum de 6")).toBeInTheDocument();
    expect(screen.queryByLabelText("Fermer cette date")).not.toBeInTheDocument();
  });

  it("décliner une proposition, régler son minimum", async () => {
    const etat: Etat = { calendriers: { defaut: calendrier(2027, []) }, page: PAGE() };
    const appels = stub(etat);
    renderPage("/academy/experience/21");
    const minimum = await screen.findByLabelText("Minimum fixé par Semisto", { selector: "#minimum-32" });
    fireEvent.change(minimum, { target: { value: "8" } });
    expect(appels.some((a) => a.method === "PATCH")).toBe(false);
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer le minimum de « Tailler en hiver »" }));
    expect(await screen.findByText("« Tailler en hiver » est mise à jour.")).toBeInTheDocument();
    expect(appels.find((a) => a.method === "PATCH")).toMatchObject({ url: "/api/v1/academio/experience_proposals/32", body: { min_participants: 8 } });

    fireEvent.click(screen.getByRole("button", { name: "Décliner « Tailler en hiver »" }));
    expect(await screen.findByText("« Tailler en hiver » est déclinée.")).toBeInTheDocument();
    expect(appels.some((a) => a.method === "POST" && a.url === "/api/v1/academio/experience_proposals/32/decline")).toBe(true);
    await waitFor(() => expect(screen.getByRole("heading", { level: 3, name: "Tailler en hiver" })).toHaveFocus());
  });

  it("un refus du serveur sur Retenir est dit dans les mots de la v1", async () => {
    const etat: Etat = { calendriers: { defaut: calendrier(2027, []) }, page: PAGE() };
    etat.reponses = { "POST /api/v1/academio/experience_proposals/31/select": [{ error: { code: "proposal_slot_taken" } }, 409] };
    stub(etat);
    renderPage("/academy/experience/21");
    fireEvent.click(await screen.findByRole("button", { name: "Retenir « Greffer ses fruitiers »" }));
    fireEvent.click(screen.getByRole("button", { name: "Retenir « Greffer ses fruitiers »" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Une proposition a déjà été retenue pour cette date.");
  });

  it("annuler la session retenue : la confirmation dit ce qui se passe", async () => {
    const etat: Etat = {
      calendriers: { defaut: calendrier(2027, []) },
      page: PAGE({
        session: { nom: "Greffer ses fruitiers", url: "/app/academy/sessions/77" },
        session_retenue: { proposition_id: 31, titre: "Greffer ses fruitiers", annulee_le: null, annulable: true, inscrits: 2, minimum: 6, sous_minimum: true },
        propositions: [proposition(31, "Greffer ses fruitiers", { statut: "selected", statut_libelle: "Retenue", retenable: false, declinable: false })],
      }),
    };
    const appels = stub(etat);
    renderPage("/academy/experience/21");
    fireEvent.click(await screen.findByRole("button", { name: "Annuler la session" }));
    await waitFor(() => expect(screen.getByText(/Les 2 inscriptions sont annulées/)).toHaveFocus());
    fireEvent.click(screen.getByRole("button", { name: "Garder la session" }));
    await waitFor(() => expect(screen.getByRole("button", { name: "Annuler la session" })).toHaveFocus());
    fireEvent.click(screen.getByRole("button", { name: "Annuler la session" }));
    const confirmer = screen.getAllByRole("button", { name: "Annuler la session" }).at(-1)!;
    fireEvent.click(confirmer);
    expect(await screen.findByText("La session « Greffer ses fruitiers » est annulée : les inscrits sont prévenus.")).toBeInTheDocument();
    expect(appels.some((a) => a.method === "POST" && a.url.endsWith("/31/cancel"))).toBe(true);
  });

  it("modifier la date : fermer, enregistrer, retour au calendrier sur sa ligne", async () => {
    const etat: Etat = { calendriers: { defaut: calendrier(2027, [date(21, "2027-03-13", { etat: "closed", etat_libelle: "Fermée" })]) }, page: PAGE() };
    etat.reponses = { "PATCH /api/v1/academio/experience_slots/21": [{ experience_slot: { id: 21, date: "2027-03-13" } }, 200] };
    const appels = stub(etat);
    const router = renderPage("/academy/experience/21");
    const formulaire = await screen.findByRole("form", { name: "La date" });
    expect(within(formulaire).getByLabelText("Thème de saison")).toHaveValue("Greffe");
    fireEvent.click(within(formulaire).getByLabelText("Fermer cette date"));
    fireEvent.click(within(formulaire).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/experience"));
    expect(appels.find((a) => a.method === "PATCH")).toMatchObject({ body: { status: "closed", theme: "Greffe", date: "2027-03-13" } });
    expect(await screen.findByText("Date du 13 mars 2027 enregistrée.")).toHaveAttribute("role", "status");
    await waitFor(() => expect(screen.getByTestId("date")).toHaveFocus());
  });

  it("supprimer une date sans proposition, après confirmation", async () => {
    const etat: Etat = { calendriers: { defaut: calendrier(2027, []) }, page: PAGE({ propositions: [], supprimable: true }) };
    etat.reponses = { "DELETE /api/v1/academio/experience_slots/21": [null, 204] };
    const appels = stub(etat);
    const router = renderPage("/academy/experience/21");
    expect(await screen.findByText("Aucune proposition sur cette date pour l'instant.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Supprimer la date" }));
    await waitFor(() => expect(screen.getByRole("heading", { name: "Supprimer cette date ?" })).toHaveFocus());
    fireEvent.click(screen.getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(screen.getByRole("button", { name: "Supprimer la date" })).toHaveFocus());
    fireEvent.click(screen.getByRole("button", { name: "Supprimer la date" }));
    fireEvent.click(await screen.findByRole("button", { name: "Supprimer la date" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/experience"));
    expect(appels.some((a) => a.method === "DELETE")).toBe(true);
    expect(await screen.findByText("Date du 13 mars 2027 supprimée.")).toHaveAttribute("role", "status");
    await waitFor(() => expect(screen.getByRole("heading", { level: 1 })).toHaveFocus());
  });

  it("sans la lentille, ni requête ni écran ; une date d'ailleurs est introuvable", async () => {
    const appels = stub({ calendriers: { defaut: calendrier(2027, []) }, page: PAGE() }, { grants: [] });
    renderPage("/academy/experience");
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
    expect(appels.some((a) => a.url.includes("/my/academy"))).toBe(false);
    cleanup();
    vi.unstubAllGlobals();
    const etat: Etat = { calendriers: {}, page: PAGE() };
    etat.reponses = { "GET /api/v1/my/academy/experience/99": [{ error: { code: "not_found" } }, 404] };
    stub(etat);
    renderPage("/academy/experience/99");
    expect(await screen.findByRole("heading", { name: "Date introuvable" })).toBeInTheDocument();
  });
});
