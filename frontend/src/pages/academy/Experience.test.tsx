import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Calendar, CalendarDate, PageDate, Proposal } from "../../api/academyExperience";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import { waitFocus } from "../../test/waitFor";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const o = (key: string, label: string, url: string) => ({ cle: key, libelle: label, url });

const date = (id: number, day: string, x: Partial<CalendarDate> = {}): CalendarDate => ({
  id, date: day, debut: "09:30", fin: "15:30", etat: "open", etat_libelle: "Ouverte", theme: null, lieu: "Jardins d'ici",
  propositions: 0, session: null, date_limite: "2026-12-13", url: `/app/academy/experience/${id}`, ...x,
});

function calendar(year: number, dates: CalendarDate[], x: Partial<Calendar> = {}): Calendar {
  return {
    onglets: [o("activities", "Activités", "/app/academy"), o("tasks", "Tâches", "/academio/tasks")],
    sous_onglets: [o("activities", "Prochainement", "/app/academy"), o("types", "Types d'activité", "/academio/types"), o("experience", "Experience", "/app/academy/experience")],
    volets: [
      o("dates", "Dates", "/app/academy/experience"), o("trainers", "Formateur·rices", "/academio/experience/trainers"),
      o("agreement", "Convention", "/academio/experience/convention"),
    ],
    annee: year, annees: [2026, 2027],
    types: [{ id: 3, nom: "Semisto Experience" }],
    lieux: [{ id: 9, nom: "Jardins d'ici" }, { id: 10, nom: "Naninne" }],
    liens: { types: "/app/academy/types" },
    deuxiemes_samedis: true,
    modele: { date: "2027-01-09", debut: "09:30", fin: "15:30", type_id: 3, lieu_id: 9 },
    dates,
    ...x,
  };
}

const proposal = (id: number, title: string, x: Partial<Proposal> = {}): Proposal => ({
  id, titre: title, formateur: "Julie EXEMPLE", adhesion: { cle: "none", libelle: "Pas encore membre" }, statut: "submitted", statut_libelle: "À examiner",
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
  propositions: [proposal(31, "Greffer ses fruitiers"), proposal(32, "Tailler en hiver")],
  supprimable: false,
  liens: { calendrier: "/app/academy/experience?year=2027" },
  ...x,
});

type Call = { url: string; method: string; body?: unknown };
type State = { calendars: Record<string, Calendar>; page: PageDate; reponses?: Record<string, [unknown, number]> };

function stub(state: State, { grants = ["academio"] }: { grants?: string[] } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      const body = init?.body ? JSON.parse(String(init.body)) : undefined;
      calls.push({ url, method, body });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(s === 204 ? null : JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      const planned = state.reponses?.[`${method} ${url}`];
      if (planned) return ok(planned[0], planned[1]);
      if (url.startsWith("/api/v1/my/academy/experience/")) return ok({ academy_experience_date: state.page });
      if (url.startsWith("/api/v1/my/academy/experience")) {
        const year = new URL(url, "http://x").searchParams.get("year") ?? "defaut";
        return ok({ academy_experience: state.calendars[year] ?? state.calendars.defaut });
      }
      return ok({});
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

describe("Academy, Semisto Experience", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le calendrier : pas de fil d'Ariane, onglets, volets en v1, années, une ligne par date groupée par mois", async () => {
    stub({
      calendars: {
        defaut: calendar(2027, [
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
    expect(screen.queryByRole("navigation", { name: "Fil d'Ariane" })).not.toBeInTheDocument();
    expect(within(screen.getByRole("navigation", { name: "Activités" })).getByRole("link", { name: "Experience" })).toHaveAttribute("aria-current", "page");
    const panes = screen.getByRole("navigation", { name: "Semisto Experience" });
    expect(within(panes).getByRole("link", { name: "Dates" })).toHaveAttribute("aria-current", "page");
    expect(within(panes).getByRole("link", { name: "Formateur·rices" })).toHaveAttribute("href", "/academio/experience/trainers");
    expect(within(screen.getByRole("navigation", { name: "Années" })).getByRole("link", { name: "2027" })).toHaveAttribute("aria-current", "page");

    expect(screen.getAllByRole("heading", { level: 2 }).map((h) => h.textContent)).toEqual(["Mars 2027", "Avril 2027"]);
    expect(screen.getByText("3 dates")).toBeInTheDocument();
    const [mars, closed, avril] = screen.getAllByTestId("date");
    expect(mars).toHaveAttribute("href", "/academy/experience/21");
    expect(mars).toHaveTextContent("Samedi 13 mars09:30 – 15:30Ouverte2 propositions");
    expect(mars).toHaveTextContent("Greffe · Jardins d'ici");
    expect(mars).toHaveTextContent(/propositions jusqu'au 13 déc\.? 2026/);
    expect(closed).toHaveTextContent("Fermée");
    expect(closed).toHaveTextContent("Thème libre");
    expect(avril).toHaveTextContent("Attribuée");
    expect(avril).toHaveTextContent("Tailler en hiver");
    // Nom court : le jour et l'état ; le reste suit en description.
    expect(mars).toHaveAccessibleName("Samedi 13 mars Ouverte");
    expect(mars).toHaveAccessibleDescription(/^09:30 – 15:30 2 propositions Greffe · Jardins d'ici propositions jusqu'au 13 déc\.? 2026$/);
    expect(closed).toHaveAccessibleDescription(/Thème libre/);
  });

  it("ouvrir une date : le formulaire se déplie, rien ne part avant le bouton, la nouvelle ligne reçoit le focus", async () => {
    const state: State = { calendars: { defaut: calendar(2026, []), 2027: calendar(2027, [date(40, "2027-01-09")]) }, page: PAGE() };
    state.reponses = { "POST /api/v1/academio/experience_slots": [{ experience_slot: { id: 40, date: "2027-01-09" } }, 201] };
    const calls = stub(state);
    const router = renderPage("/academy/experience");
    expect(await screen.findByRole("heading", { name: "Aucune date ouverte en 2026" })).toBeInTheDocument();
    const trigger = screen.getByRole("button", { name: "Ouvrir une date", expanded: false });
    fireEvent.click(trigger);
    const form = screen.getByRole("form", { name: "Ouvrir une date" });
    await waitFocus("heading", { level: 2, name: "Ouvrir une date" });
    expect(within(form).getByLabelText("Date")).toHaveValue("2027-01-09");
    expect(within(form).getByLabelText("Lieu")).toHaveValue("9");
    expect(within(form).queryByLabelText("Type d'activité")).not.toBeInTheDocument();
    expect(within(form).queryByLabelText("Fermer cette date")).not.toBeInTheDocument();
    fireEvent.change(within(form).getByLabelText("Lieu"), { target: { value: "10" } });
    fireEvent.change(within(form).getByLabelText("Thème de saison"), { target: { value: "Taille" } });
    expect(calls.some((a) => a.method === "POST")).toBe(false);

    fireEvent.change(within(form).getByLabelText("Début"), { target: { value: "" } });
    fireEvent.click(within(form).getByRole("button", { name: "Ouvrir la date" }));
    expect(within(form).getByLabelText("Début")).toHaveFocus();
    expect(within(form).getByLabelText("Début")).toHaveAttribute("aria-invalid", "true");
    expect(calls.some((a) => a.method === "POST")).toBe(false);
    fireEvent.change(within(form).getByLabelText("Début"), { target: { value: "10:00" } });
    fireEvent.click(within(form).getByRole("button", { name: "Ouvrir la date" }));

    expect(await screen.findByText("Date du 9 janvier 2027 ouverte.")).toHaveAttribute("role", "status");
    expect(calls.find((a) => a.method === "POST")).toMatchObject({
      body: { date: "2027-01-09", start_time: "10:00", end_time: "15:30", training_type_id: 3, training_location_id: 10, theme: "Taille", proposals_deadline: "", notes: "" },
    });
    expect(calls.find((a) => a.method === "POST")!.body).not.toHaveProperty("status");
    await waitFor(() => expect(router.state.location.search).toBe("?year=2027"));
    await waitFor(() => expect(screen.getByTestId("date")).toHaveFocus());
  });

  it("une erreur du serveur à l'ouverture est dite", async () => {
    const state: State = { calendars: { defaut: calendar(2026, []) }, page: PAGE() };
    state.reponses = { "POST /api/v1/academio/experience_slots": [{ error: { code: "invalid", messages: ["Propositions jusqu'au doit précéder la date"] } }, 422] };
    stub(state);
    renderPage("/academy/experience");
    fireEvent.click(await screen.findByRole("button", { name: "Ouvrir une date", expanded: false }));
    fireEvent.click(screen.getByRole("button", { name: "Ouvrir la date" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Propositions jusqu'au doit précéder la date");
    fireEvent.click(screen.getByRole("button", { name: "Annuler" }));
    expect(screen.getByRole("button", { name: "Ouvrir une date", expanded: false })).toHaveFocus();
  });

  it("les deuxièmes samedis : une confirmation sur place, puis le compte annoncé", async () => {
    const state: State = { calendars: { defaut: calendar(2027, []) }, page: PAGE() };
    state.reponses = { "POST /api/v1/academio/experience_slots/second_saturdays?year=2027": [{ experience_slots: [{ id: 1 }, { id: 2 }, { id: 3 }] }, 201] };
    const calls = stub(state);
    renderPage("/academy/experience");
    fireEvent.click(await screen.findByRole("button", { name: "Ouvrir les deuxièmes samedis de 2027" }));
    await waitFor(() => expect(screen.getByText("Ouvrir les deuxièmes samedis de 2027 ?")).toHaveFocus());
    expect(calls.some((a) => a.method === "POST")).toBe(false);
    fireEvent.click(screen.getByRole("button", { name: "Ouvrir" }));
    expect(await screen.findByText("3 deuxièmes samedis de 2027 sont ouverts.")).toHaveAttribute("role", "status");
    expect(calls.find((a) => a.method === "POST")).toMatchObject({ body: { training_type_id: 3, training_location_id: 9, start_time: "09:30", end_time: "15:30" } });
    expect(screen.getByRole("heading", { level: 1 })).toHaveFocus();
  });

  it("sans type Experience : on dit où le cocher, sans bouton d'ouverture", async () => {
    stub({ calendars: { defaut: calendar(2026, [], { types: [] }) }, page: PAGE() });
    renderPage("/academy/experience");
    expect(await screen.findByRole("heading", { name: "Aucun type d'activité Semisto Experience" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Voir les types d'activité" })).toHaveAttribute("href", "/academy/types");
    expect(screen.queryByRole("button", { name: "Ouvrir une date" })).not.toBeInTheDocument();
  });

  it("la page d'une date : les propositions, retenir après confirmation, le focus va à la session créée", async () => {
    const state: State = { calendars: { defaut: calendar(2027, []) }, page: PAGE() };
    const calls = stub(state);
    renderPage("/academy/experience/21");
    expect(await screen.findByRole("heading", { level: 1, name: "Samedi 13 mars 2027" })).toBeInTheDocument();
    expect(within(screen.getByRole("navigation", { name: "Fil d'Ariane" })).getByRole("link", { name: "Experience" })).toHaveAttribute("href", "/academy/experience?year=2027");
    const [registry] = screen.getAllByTestId("proposition");
    expect(within(registry!).getByRole("heading", { level: 3, name: "Greffer ses fruitiers" })).toBeInTheDocument();
    expect(registry).toHaveTextContent("Pas encore membre");
    expect(registry).toHaveTextContent("6 à 14 personnes");
    expect(registry).toHaveTextContent("Contact public : email masqué");
    expect(screen.queryByRole("button", { name: "Supprimer la date" })).not.toBeInTheDocument();

    fireEvent.click(within(registry!).getByRole("button", { name: "Retenir « Greffer ses fruitiers »" }));
    await waitFor(() => expect(within(registry!).getByText(/crée la session et décline les autres/)).toHaveFocus());
    expect(calls.some((a) => a.method === "POST")).toBe(false);

    // La relecture : la date est attribuée, la session existe.
    state.page = PAGE({
      date: { ...PAGE().date, etat: "assigned", etat_libelle: "Attribuée", statut: "assigned", fermable: false },
      session: { nom: "Greffer ses fruitiers", url: "/app/academy/sessions/77" },
      session_retenue: { proposition_id: 31, titre: "Greffer ses fruitiers", annulee_le: null, annulable: true, inscrits: 2, minimum: 6, sous_minimum: true },
      propositions: [
        proposal(31, "Greffer ses fruitiers", { statut: "selected", statut_libelle: "Retenue", retenable: false, declinable: false }),
        proposal(32, "Tailler en hiver", { statut: "declined", statut_libelle: "Non retenue", retenable: false, declinable: false }),
      ],
    });
    fireEvent.click(within(registry!).getByRole("button", { name: "Retenir « Greffer ses fruitiers »" }));
    expect(await screen.findByText("« Greffer ses fruitiers » est retenue : la session est créée.")).toHaveAttribute("role", "status");
    expect(calls.find((a) => a.method === "POST")).toMatchObject({ url: "/api/v1/academio/experience_proposals/31/select" });
    const session = await screen.findByRole("link", { name: "Greffer ses fruitiers" });
    expect(session).toHaveAttribute("href", "/academy/sessions/77");
    await waitFor(() => expect(session).toHaveFocus());
    expect(screen.getByText("2 inscrits pour un minimum de 6")).toBeInTheDocument();
    expect(screen.queryByLabelText("Fermer cette date")).not.toBeInTheDocument();
  });

  it("décliner une proposition, régler son minimum", async () => {
    const state: State = { calendars: { defaut: calendar(2027, []) }, page: PAGE() };
    const calls = stub(state);
    renderPage("/academy/experience/21");
    const minimum = await screen.findByLabelText("Minimum fixé par Semisto", { selector: "#minimum-32" });
    fireEvent.change(minimum, { target: { value: "8" } });
    expect(calls.some((a) => a.method === "PATCH")).toBe(false);
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer le minimum de « Tailler en hiver »" }));
    expect(await screen.findByText("« Tailler en hiver » est mise à jour.")).toBeInTheDocument();
    expect(calls.find((a) => a.method === "PATCH")).toMatchObject({ url: "/api/v1/academio/experience_proposals/32", body: { min_participants: 8 } });

    fireEvent.click(screen.getByRole("button", { name: "Décliner « Tailler en hiver »" }));
    expect(await screen.findByText("« Tailler en hiver » est déclinée.")).toBeInTheDocument();
    expect(calls.some((a) => a.method === "POST" && a.url === "/api/v1/academio/experience_proposals/32/decline")).toBe(true);
    await waitFocus("heading", { level: 3, name: "Tailler en hiver" });
  });

  it("un refus du serveur sur Retenir est dit dans les mots de la v1", async () => {
    const state: State = { calendars: { defaut: calendar(2027, []) }, page: PAGE() };
    state.reponses = { "POST /api/v1/academio/experience_proposals/31/select": [{ error: { code: "proposal_slot_taken" } }, 409] };
    stub(state);
    renderPage("/academy/experience/21");
    fireEvent.click(await screen.findByRole("button", { name: "Retenir « Greffer ses fruitiers »" }));
    fireEvent.click(screen.getByRole("button", { name: "Retenir « Greffer ses fruitiers »" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Une proposition a déjà été retenue pour cette date.");
  });

  it("annuler la session retenue : la confirmation dit ce qui se passe", async () => {
    const state: State = {
      calendars: { defaut: calendar(2027, []) },
      page: PAGE({
        session: { nom: "Greffer ses fruitiers", url: "/app/academy/sessions/77" },
        session_retenue: { proposition_id: 31, titre: "Greffer ses fruitiers", annulee_le: null, annulable: true, inscrits: 2, minimum: 6, sous_minimum: true },
        propositions: [proposal(31, "Greffer ses fruitiers", { statut: "selected", statut_libelle: "Retenue", retenable: false, declinable: false })],
      }),
    };
    const calls = stub(state);
    renderPage("/academy/experience/21");
    fireEvent.click(await screen.findByRole("button", { name: "Annuler la session" }));
    await waitFor(() => expect(screen.getByText(/Les 2 inscriptions sont annulées/)).toHaveFocus());
    fireEvent.click(screen.getByRole("button", { name: "Garder la session" }));
    await waitFocus("button", { name: "Annuler la session" });
    fireEvent.click(screen.getByRole("button", { name: "Annuler la session" }));
    const confirm = screen.getAllByRole("button", { name: "Annuler la session" }).at(-1)!;
    fireEvent.click(confirm);
    expect(await screen.findByText("La session « Greffer ses fruitiers » est annulée : les inscrits sont prévenus.")).toBeInTheDocument();
    expect(calls.some((a) => a.method === "POST" && a.url.endsWith("/31/cancel"))).toBe(true);
  });

  it("modifier la date : fermer, enregistrer, retour au calendrier sur sa ligne", async () => {
    const state: State = { calendars: { defaut: calendar(2027, [date(21, "2027-03-13", { etat: "closed", etat_libelle: "Fermée" })]) }, page: PAGE() };
    state.reponses = { "PATCH /api/v1/academio/experience_slots/21": [{ experience_slot: { id: 21, date: "2027-03-13" } }, 200] };
    const calls = stub(state);
    const router = renderPage("/academy/experience/21");
    const form = await screen.findByRole("form", { name: "La date" });
    expect(within(form).getByLabelText("Thème de saison")).toHaveValue("Greffe");
    fireEvent.click(within(form).getByLabelText("Fermer cette date"));
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/experience"));
    expect(calls.find((a) => a.method === "PATCH")).toMatchObject({ body: { status: "closed", theme: "Greffe", date: "2027-03-13" } });
    expect(await screen.findByText("Date du 13 mars 2027 enregistrée.")).toHaveAttribute("role", "status");
    await waitFor(() => expect(screen.getByTestId("date")).toHaveFocus());
  });

  it("supprimer une date sans proposition, après confirmation", async () => {
    const state: State = { calendars: { defaut: calendar(2027, []) }, page: PAGE({ propositions: [], supprimable: true }) };
    state.reponses = { "DELETE /api/v1/academio/experience_slots/21": [null, 204] };
    const calls = stub(state);
    const router = renderPage("/academy/experience/21");
    expect(await screen.findByText("Aucune proposition sur cette date pour l'instant.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Supprimer la date" }));
    await waitFocus("heading", { name: "Supprimer cette date ?" });
    fireEvent.click(screen.getByRole("button", { name: "Annuler" }));
    await waitFocus("button", { name: "Supprimer la date" });
    fireEvent.click(screen.getByRole("button", { name: "Supprimer la date" }));
    fireEvent.click(await screen.findByRole("button", { name: "Supprimer la date" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/experience"));
    expect(calls.some((a) => a.method === "DELETE")).toBe(true);
    expect(await screen.findByText("Date du 13 mars 2027 supprimée.")).toHaveAttribute("role", "status");
    await waitFocus("heading", { level: 1 });
  });

  it("sans la lentille, ni requête ni écran ; une date d'ailleurs est introuvable", async () => {
    const calls = stub({ calendars: { defaut: calendar(2027, []) }, page: PAGE() }, { grants: [] });
    renderPage("/academy/experience");
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
    expect(calls.some((a) => a.url.includes("/my/academy"))).toBe(false);
    cleanup();
    vi.unstubAllGlobals();
    const state: State = { calendars: {}, page: PAGE() };
    state.reponses = { "GET /api/v1/my/academy/experience/99": [{ error: { code: "not_found" } }, 404] };
    stub(state);
    renderPage("/academy/experience/99");
    expect(await screen.findByRole("heading", { name: "Date introuvable" })).toBeInTheDocument();
  });
});
