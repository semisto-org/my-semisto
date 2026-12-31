import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { PreviewPage } from "../../api/academyPreview";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import { waitFocus } from "../../test/waitFor";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const tab = (key: string, label: string, url: string) => ({ key: key, label: label, url, account: null, balance_cents: null });

const PAGE: PreviewPage = {
  id: 3,
  project_id: 11,
  reading: false,
  header: {
    session: {
      project_id: 11, name: "Concevoir sa forêt comestible", track: { key: "preparing", label: "En préparation" }, type: null,
      from: "2027-03-15", until: "2027-03-17", location: null, facilitators: [], canceled: false, day_of: null,
    },
    tabs: [
      tab("overview", "Aperçu", "/app/academy/sessions/3/overview"), tab("inscrits", "Inscrit·es", "/app/academy/sessions/3"),
      tab("attendance", "Présences", "/app/academy/sessions/3/attendance"), tab("tasks", "Tâches", "/app/academy/sessions/3/tasks"),
    ],
    settings: "/app/academy/sessions/3/settings",
  },
  emails_auto: { planned: [{ kind: "reminder", label: "Rappel", date: "2027-03-08" }], url: "/participant_lists/3/emails" },
  remaining: [],
  other_tasks: 0,
  seats: { taken: 7, capacity: 16, free: 9 },
  money: { paid_cents: 300000, expected_cents: 700000 },
  price: { cents: 90000, deposit_cents: 30000 },
  note: "Prévoir les bottes",
  class_sessions: [
    { id: 41, title: "Jour 0", location: null, meeting_point: null, canceled: true, logistics: false, start: "2027-03-14T08:00:00Z", finish: null, all_day: false, url: "/app/academy/sessions/3/classes/41" },
    { id: 42, title: "Jour 1, lecture du terrain", location: "Verger du haut", meeting_point: "8h30 au parking", canceled: false, logistics: true, start: "2027-03-15T08:30:00Z", finish: "2027-03-15T16:00:00Z", all_day: false, url: "/app/academy/sessions/3/classes/42" },
    { id: 43, title: "Jour 2", location: null, meeting_point: null, canceled: false, logistics: false, start: "2027-03-16T00:00:00+01:00", finish: null, all_day: true, url: "/app/academy/sessions/3/classes/43" },
  ],
  add_class_session: "/app/academy/sessions/3/classes/new",
  record_sheet: {
    name: "Concevoir sa forêt comestible", from: "2027-03-15", until: "2027-03-17",
    type: { id: 5, name: "Forêt comestible", color: "#22C55E" }, location: null, places: 0,
    mode: "closed", mode_label: "Fermée", status: "planned", status_label: "Planifiée",
    trainers: [{ id: 21, name: "Fanny EXEMPLE" }],
  },
  form: {
    types: [{ id: 5, name: "Forêt comestible" }, { id: 6, name: "Taille" }],
    locations: [{ id: 7, name: "Les 4 Sources" }],
    statuses: [{ key: "planned", label: "Planifiée" }, { key: "confirmed", label: "Confirmée" }, { key: "cancelled", label: "Annulée" }],
    modes: [{ key: "open", label: "Ouverte" }, { key: "closed", label: "Fermée" }],
    offerable_trainers: [{ id: 21, name: "Fanny EXEMPLE" }, { id: 22, name: "Noé EXEMPLE" }],
  },
};

type Writing = { methode: string; url: string; body: unknown };

function stub({ page = PAGE, reply: answer = [{}, 200] as [unknown, number], after: after = undefined as PreviewPage | undefined } = {}) {
  const writings: Writing[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (init?.method && init.method !== "GET") {
        writings.push({ methode: init.method, url: url.replace(/^\/api\/v1/, ""), body: init.body ? JSON.parse(String(init.body)) : null });
        if (after && answer[1] < 300) page = after;
        return ok(answer[0], answer[1]);
      }
      if (url.includes("/my/academy/sessions/3/overview")) return ok({ academy_session_preview: page });
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return { writings };
}

async function edit() {
  fireEvent.click(await screen.findByRole("button", { name: "Modifier les infos pratiques" }));
}

function renderPage(entry = "/academy/sessions/3/overview") {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Academy, la vue d'ensemble d'une session", () => {
  beforeEach(() => vi.useFakeTimers({ toFake: ["Date"], now: new Date("2027-03-01T10:00:00Z") }));
  afterEach(() => {
    cleanup();
    vi.useRealTimers();
    vi.unstubAllGlobals();
  });

  it("l'en-tête : l'étape, les onglets groupés, « Inscrire quelqu'un » ; les infos, les jauges, les e-mails prévus", async () => {
    stub();
    renderPage();
    expect(await screen.findByRole("heading", { level: 2, name: "Infos pratiques" })).toBeInTheDocument();
    expect(screen.getByTestId("parcours")).toHaveTextContent("Étape 1 sur 5 : préparation");
    const tabs = screen.getByRole("navigation", { name: "Pages de la session" });
    expect(within(tabs).getAllByRole("link").map((l) => l.textContent)).toEqual(["Vue d'ensemble", "Participant·es", "Organisation", "Réglages"]);
    expect(within(tabs).getByRole("link", { name: "Vue d'ensemble" })).toHaveAttribute("aria-current", "page");
    expect(screen.getByRole("link", { name: "Inscrire quelqu'un" })).toHaveAttribute("href", "/academy/sessions/3?register=1");
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: "Academy" })).toHaveAttribute("href", "/academy");
    expect(screen.getByTestId("emails-auto")).toHaveTextContent("Rappel8 mars");
    expect(screen.getByRole("link", { name: "Voir" })).toHaveAttribute("href", "/participant_lists/3/emails");
    expect(screen.getByTestId("infos")).toHaveTextContent("Prévoir les bottes");
    expect(screen.getByTestId("infos")).toHaveTextContent(/900\s€, acompte 300\s€/);
    expect(screen.getByTestId("gauge-seats")).toHaveTextContent("7 sur 16");
    expect(screen.getByTestId("gauge-seats")).toHaveTextContent("9 places libres");
    expect(screen.getByTestId("gauge-money")).toHaveTextContent(/sur 7\s000\s€ attendus/);
  });

  it("ce qu'il reste à faire : une phrase, un geste et sa page ; le reste des tâches est compté", async () => {
    const row = { late: false, count: null, cents: null, date: null, title: null, people: [], url: "/app/academy/sessions/3" };
    stub({
      page: {
        ...PAGE,
        remaining: [
          { ...row, kind: "confirm_registrations", count: 3, date: "2027-02-24", url: "/app/academy/sessions/3?filter=confirm" },
          { ...row, kind: "late_payments", late: true, count: 1, cents: 60000 },
          { ...row, kind: "task", title: "Réserver la salle", date: "2027-03-10", people: ["Fanny"], url: "/app/tasks/9" },
        ],
        other_tasks: 2,
      },
    });
    renderPage();
    const remainder = await screen.findByRole("region", { name: "Ce qu'il reste à faire pour cette étape" });
    expect(within(remainder).getByTestId("remaining-confirm_registrations")).toHaveTextContent("Confirmer 3 inscriptionsLa plus ancienne date du 24 février");
    expect(within(remainder).getByRole("link", { name: "Confirmer : Confirmer 3 inscriptions" })).toHaveAttribute("href", "/academy/sessions/3?filter=confirm");
    expect(within(remainder).getByTestId("remaining-late_payments")).toHaveTextContent(/Relancer 1 paiement en retard600\s€ à recevoir/);
    expect(within(remainder).getByTestId("remaining-task")).toHaveTextContent("Réserver la sallePour le 10 mars");
    expect(within(remainder).getByTestId("remaining-task")).toHaveTextContent("Fanny");
    expect(within(remainder).getByRole("link", { name: "Et 2 autres tâches" })).toHaveAttribute("href", "/academy/sessions/3/tasks");
  });

  it("plus rien à faire : une ligne le dit, sans titre de liste vide", async () => {
    stub();
    renderPage();
    expect(await screen.findByText("Tout est fait pour cette étape.")).toBeInTheDocument();
    expect(screen.queryByRole("heading", { name: /reste à faire/ })).not.toBeInTheDocument();
  });

  it("les prochaines séances : l'annulée barrée et dite, heures, lieu, liens ; les passées à un clic", async () => {
    vi.setSystemTime(new Date("2027-03-15T06:00:00Z"));
    stub();
    renderPage();
    const classSessions = await screen.findByRole("region", { name: "Prochaines séances" });
    const [day1, day2] = within(classSessions).getAllByTestId("seance");
    expect(day1).toHaveAttribute("href", "/academy/sessions/3/classes/42");
    expect(day1).toHaveTextContent("15mars");
    expect(day1).toHaveTextContent("9h30 à 17h, Verger du haut");
    expect(day1).toHaveTextContent("8h30 au parking");
    expect(day2).toHaveTextContent("Toute la journée");
    expect(within(classSessions).getByRole("link", { name: "Ajouter une séance" })).toHaveAttribute("href", "/academy/sessions/3/classes/new");
    fireEvent.click(within(classSessions).getByRole("button", { name: "Voir les 3 séances" }));
    const cancelled = screen.getAllByTestId("seance")[0]!;
    expect(cancelled).toHaveTextContent("Annulée");
    expect(within(cancelled).getByText("Jour 0")).toHaveClass("line-through");
  });

  it("une séance de plusieurs jours affiche la plage ; une fois toutes passées, elles se lisent toutes", async () => {
    stub({
      page: {
        ...PAGE,
        class_sessions: [
          { ...PAGE.class_sessions[2]!, id: 44, title: "Semaine au verger", start: "2025-03-03T00:00:00+01:00", finish: "2025-03-07T00:00:00+01:00" },
          { ...PAGE.class_sessions[1]!, id: 45, title: "Une journée", start: "2025-03-10T08:00:00Z", finish: "2025-03-10T16:00:00Z" },
        ],
      },
    });
    renderPage();
    const classSessions = await screen.findByRole("region", { name: "Séances" });
    const [week, day] = within(classSessions).getAllByTestId("seance");
    expect(week).toHaveTextContent("3 au 7 mars 2025");
    expect(day).toHaveTextContent("9h à 17h");
  });

  it("sans séance : une ligne et son geste, ou rien pour qui ne peut pas en ajouter", async () => {
    stub({ page: { ...PAGE, class_sessions: [] } });
    renderPage();
    expect(await screen.findByText("Aucune séance pour l'instant.")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Ajouter une séance" })).toBeInTheDocument();
  });

  it("« Modifier » ouvre la fiche ligne à ligne, et renvoie aux Réglages pour le reste", async () => {
    stub();
    renderPage();
    await edit();
    const record = await screen.findByTestId("fiche");
    expect(within(record).getByTestId("fiche-dates")).toHaveTextContent(/15.*17 mars 2027/);
    expect(within(record).getByTestId("fiche-type")).toHaveTextContent("Forêt comestible");
    expect(within(record).getByTestId("fiche-lieu")).toHaveTextContent("Non renseigné");
    expect(within(record).getByTestId("fiche-places")).toHaveTextContent("Sans limite");
    expect(within(record).getByTestId("fiche-formateurs")).toHaveTextContent("Fanny EXEMPLE");
    expect(screen.getByRole("link", { name: "Prix, packs, accès et checklist : dans les Réglages." })).toHaveAttribute("href", "/academy/sessions/3/settings");
    fireEvent.click(screen.getByRole("button", { name: "Terminer les infos pratiques" }));
    expect(screen.queryByTestId("fiche")).not.toBeInTheDocument();
  });

  it("modifier la note : rien ne part avant « Enregistrer », puis l'annonce et le focus rendu au bouton", async () => {
    const after = { ...PAGE, note: "Prévoir les bottes et les gants" };
    const { writings } = stub({ after: after });
    renderPage();
    await edit();
    const button = await screen.findByRole("button", { name: "Modifier la note" });
    fireEvent.click(button);
    expect(button).toHaveAttribute("aria-expanded", "true");
    const zone = screen.getByRole("textbox", { name: "Note du coordinateur" });
    expect(zone).toHaveFocus();
    fireEvent.change(zone, { target: { value: "Prévoir les bottes et les gants" } });
    expect(writings).toHaveLength(0);
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(screen.getByText("Activité mise à jour.")).toHaveAttribute("role", "status"));
    expect(writings).toEqual([{ methode: "PATCH", url: "/projects/11/training", body: { coordinator_note: "Prévoir les bottes et les gants" } }]);
    await waitFocus("button", { name: "Modifier la note" });
    expect(screen.getByTestId("note")).toHaveTextContent("Prévoir les bottes et les gants");
  });

  it("modifier une ligne de la fiche : changer le choix n'enregistre pas, « Enregistrer » le fait", async () => {
    const { writings } = stub();
    renderPage();
    await edit();
    fireEvent.click(await screen.findByRole("button", { name: "Modifier : Statut" }));
    const choice = screen.getByRole("combobox", { name: "Statut" });
    expect(choice).toHaveFocus();
    fireEvent.change(choice, { target: { value: "confirmed" } });
    expect(writings).toHaveLength(0);
    fireEvent.click(within(screen.getByRole("form", { name: "Modifier : Statut" })).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(writings).toEqual([{ methode: "PATCH", url: "/projects/11/training", body: { academy_status: "confirmed" } }]));
    await waitFocus("button", { name: "Modifier : Statut" });
  });

  it("le nom et les dates passent par la porte du projet ; un nom vide est refusé sur place", async () => {
    const { writings } = stub();
    renderPage();
    await edit();
    fireEvent.click(await screen.findByRole("button", { name: "Modifier : Nom" }));
    const name = screen.getByRole("textbox", { name: "Nom" });
    fireEvent.change(name, { target: { value: "  " } });
    fireEvent.click(within(screen.getByRole("form", { name: "Modifier : Nom" })).getByRole("button", { name: "Enregistrer" }));
    expect(name).toHaveAttribute("aria-invalid", "true");
    expect(name).toHaveFocus();
    expect(writings).toHaveLength(0);
    fireEvent.change(name, { target: { value: "Forêt comestible, printemps" } });
    fireEvent.click(within(screen.getByRole("form", { name: "Modifier : Nom" })).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(writings).toEqual([{ methode: "PATCH", url: "/projects/11", body: { name: "Forêt comestible, printemps" } }]));

    fireEvent.click(screen.getByRole("button", { name: "Modifier : Dates" }));
    fireEvent.change(screen.getByLabelText("Fin"), { target: { value: "2027-03-18" } });
    fireEvent.click(within(screen.getByRole("form", { name: "Modifier : Dates" })).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(writings[1]).toEqual({ methode: "PATCH", url: "/projects/11", body: { starts_on: "2027-03-15", ends_on: "2027-03-18" } }));
  });

  it("le type peut redevenir « Aucun » ; les formateur·rices se choisissent par la recherche", async () => {
    const { writings } = stub();
    renderPage();
    await edit();
    fireEvent.click(await screen.findByRole("button", { name: "Modifier : Activité" }));
    fireEvent.change(screen.getByRole("combobox", { name: "Activité" }), { target: { value: "" } });
    fireEvent.click(within(screen.getByRole("form", { name: "Modifier : Activité" })).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(writings[0]?.body).toEqual({ training_type_id: null }));

    await waitFor(() => expect(screen.getByRole("button", { name: "Modifier : Formateur·rices" })).toBeInTheDocument());
    fireEvent.click(screen.getByRole("button", { name: "Modifier : Formateur·rices" }));
    fireEvent.change(screen.getByRole("searchbox", { name: /Ajouter quelqu'un/ }), { target: { value: "noe" } });
    fireEvent.click(screen.getByRole("button", { name: "Ajouter Noé EXEMPLE" }));
    fireEvent.click(within(screen.getByRole("form", { name: "Modifier : Formateur·rices" })).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(writings[1]?.body).toEqual({ facilitator_ids: [21, 22] }));
  });

  it("un refus du serveur est dit dans la ligne, le formulaire reste ouvert", async () => {
    stub({ reply: [{ error: { code: "invalid", messages: ["Places doit être supérieur ou égal à 0"] } }, 422] });
    renderPage();
    await edit();
    fireEvent.click(await screen.findByRole("button", { name: "Modifier : Places" }));
    fireEvent.click(within(screen.getByRole("form", { name: "Modifier : Places" })).getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Pas enregistré : Places doit être supérieur ou égal à 0.");
    expect(screen.getByRole("form", { name: "Modifier : Places" })).toBeInTheDocument();
  });

  it("les places : « 12,5 » ne devient pas 125, le champ le dit ; un entier part tel quel", async () => {
    const { writings } = stub();
    renderPage();
    await edit();
    fireEvent.click(await screen.findByRole("button", { name: "Modifier : Places" }));
    const seats = screen.getByRole("textbox", { name: "Places" });
    expect(seats).toHaveAttribute("inputmode", "numeric");
    fireEvent.change(seats, { target: { value: "12,5" } });
    fireEvent.click(within(screen.getByRole("form", { name: "Modifier : Places" })).getByRole("button", { name: "Enregistrer" }));
    expect(seats).toHaveAttribute("aria-invalid", "true");
    expect(seats).toHaveAccessibleDescription(/Écris un nombre entier de places, sans virgule\./);
    expect(seats).toHaveFocus();
    expect(writings).toEqual([]);

    fireEvent.change(seats, { target: { value: " 14 " } });
    expect(seats).not.toHaveAttribute("aria-invalid");
    fireEvent.click(within(screen.getByRole("form", { name: "Modifier : Places" })).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(writings).toHaveLength(1));
    expect(writings[0]).toMatchObject({ methode: "PATCH", url: "/projects/11/training", body: { max_participants: 14 } });
  });

  it("les places : vide vaut 0, sans limite, comme en v1", async () => {
    const { writings } = stub();
    renderPage();
    await edit();
    fireEvent.click(await screen.findByRole("button", { name: "Modifier : Places" }));
    fireEvent.change(screen.getByRole("textbox", { name: "Places" }), { target: { value: "  " } });
    fireEvent.click(within(screen.getByRole("form", { name: "Modifier : Places" })).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(writings).toHaveLength(1));
    expect(writings[0]).toMatchObject({ methode: "PATCH", url: "/projects/11/training", body: { max_participants: 0 } });
  });

  it("la fiche est une liste de définitions valide : chaque groupe ne porte que dt et dd, le bouton vit dans le dd", async () => {
    stub();
    renderPage();
    await edit();
    const record = await screen.findByTestId("fiche");
    const groups = Array.from(record.querySelectorAll(":scope > div"));
    expect(groups).toHaveLength(8);
    for (const g of groups) expect(Array.from(g.children).map((c) => c.tagName)).toEqual(["DT", "DD"]);
    fireEvent.click(screen.getByRole("button", { name: "Modifier : Places" }));
    expect(screen.getByRole("form", { name: "Modifier : Places" }).closest("dd")).not.toBeNull();
    expect(screen.getByRole("button", { name: "Modifier : Places" }).closest("dd")).not.toBeNull();
  });

  it("en lecture seule : aucun « Modifier », ni « Ajouter une séance »", async () => {
    stub({ page: { ...PAGE, reading: true, form: null, add_class_session: null, header: { ...PAGE.header, settings: null } } });
    renderPage();
    await screen.findByTestId("infos");
    expect(screen.queryByTestId("remaining")).not.toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Inscrire quelqu'un" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /Modifier/ })).not.toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Ajouter une séance" })).not.toBeInTheDocument();
    expect(screen.queryByRole("link", { name: /dans les Réglages/ })).not.toBeInTheDocument();
  });

  it("une session introuvable le dit", async () => {
    stub();
    renderPage("/academy/sessions/99/overview");
    expect(await screen.findByText("Cette session est introuvable, ou tu n'y as pas accès.")).toBeInTheDocument();
  });
});
