import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { EventComposerEdit, EventComposerNew } from "../../api/events";
import { retourBorne } from "./Events";
import { attendreFocus } from "../../test/attentes";
import { repondreSommaireVide } from "../../test/sommaireVide";

const ME = {
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const RECURRENCES = [
  { value: "none", label: "Ne pas répéter" },
  { value: "weekly", label: "Toutes les semaines" },
  { value: "weekly_custom", label: "Hebdomadaire personnalisé…" },
  { value: "monthly_custom", label: "Mensuel personnalisé…" },
];

const PEOPLE = [
  { id: 1, name: "Léa Martin" },
  { id: 2, name: "Tom Exemple" },
];

const NEW: EventComposerNew = {
  hub: { id: 1, name: "Semisto Wallonie" },
  hubs: [{ id: 1, name: "Semisto Wallonie" }],
  no_project: false,
  targets: [
    { value: "hub", label: "Agenda du hub" },
    { value: "11", label: "Verger partagé", pole: "Projets" },
    { value: "21", label: "Stage de taille", pole: "Academy", academy: true },
  ],
  target: "hub",
  starts: { date: "2026-12-10", time: "09:00" },
  ends: { date: "2026-12-10", time: "10:00" },
  people: PEOPLE,
  organizer_ids: [1],
  participant_ids: [1],
  recurrences: RECURRENCES,
  facilitators: [
    { id: 31, name: "Fanny Exemple" },
    { id: 32, name: "Noé Exemple" },
  ],
  meeting_types: [{ id: 5, name: "Réunion d'équipe" }],
  meeting_types_admin: false,
};

const EDIT: EventComposerEdit = {
  id: 40,
  hub_id: 2,
  title: "Point du verger",
  starts: { date: "2026-12-10", time: "14:00" },
  ends: { date: "2026-12-10", time: "15:30" },
  all_day: false,
  in_series: true,
  // The rule starts four weeks earlier: what « et les suivants » and « toute la série » write.
  series_starts: { date: "2026-11-12", time: "14:00" },
  series_ends: { date: "2026-11-12", time: "15:30" },
  recurrence_label: "Toutes les semaines",
  meeting_mode: true,
  meeting_type_id: null,
  organizer_ids: [1],
  participant_ids: [1, 2],
  public_registrations: false,
  location: "Salle du verger",
  video_url: null,
  project_id: 11,
  can_write: true,
  projects: [
    { value: "11", label: "Verger partagé" },
    { value: "12", label: "Pépinière" },
  ],
  people: PEOPLE,
  logistics: { meeting_point: "", accommodation_info: "", meals_info: "", packing_list: "", facilitator_ids: [] },
  facilitators: [],
  meeting_types: [],
  meeting_types_admin: false,
};

// An Academy session: the logistics belong to it, the meals carry an image the editor cannot keep.
const ACADEMY: EventComposerEdit = {
  ...EDIT,
  project_id: 21,
  in_series: false,
  series_starts: null,
  series_ends: null,
  recurrence_label: null,
  projects: [
    { value: "21", label: "Stage de taille", academy: true },
    { value: "11", label: "Verger partagé" },
  ],
  logistics: {
    meeting_point: "8h30 au parking",
    accommodation_info: "<p>Gîte sur place</p>",
    meals_info: '<p>Voir <img src="x.png"></p>',
    packing_list: "Bottes\nGants",
    facilitator_ids: [31],
  },
  facilitators: [
    { id: 31, name: "Fanny Exemple" },
    { id: 32, name: "Noé Exemple" },
  ],
};

type Call = { method: string; path: string; body: unknown; hub: string | null };

function serve({ nouveau = NEW, edition = EDIT }: { nouveau?: EventComposerNew; edition?: EventComposerEdit } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(s === 204 ? null : JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const path = url.replace(/^\/api\/v1/, "");
      const method = init.method ?? "GET";
      const headers = (init.headers ?? {}) as Record<string, string>;
      if (method !== "GET") calls.push({ method, path, body: init.body ? JSON.parse(String(init.body)) : undefined, hub: headers["X-Hub-Id"] ?? null });
      if (method === "GET" && path.startsWith("/my/events/new")) return ok({ composer: nouveau });
      if (method === "GET" && path === "/my/events/40/edit") return ok({ event: edition });
      if (method === "POST" && path === "/calendar/events") return ok({ recording: { id: 99 } }, 201);
      if (method === "PATCH" && path === "/recordings/40/schedule_entry") return ok({ recording: { id: 40 } });
      if (method === "DELETE" && path.startsWith("/recordings/40/schedule_entry")) return ok(null, 204);
      if (method === "GET" && path.includes("/agenda/filtres")) return ok({ filtres: { personnes: [], projets: [] } });
      if (method === "GET" && path.startsWith("/agenda"))
        return ok({
          agenda: {
            debut: "2026-12-08",
            fin: "2026-12-14",
            scope: "tout",
            date: "2026-12-10",
            hubs: [{ id: 1, name: "Semisto Wallonie" }],
            poles: [],
            evenements: [],
            conges: [],
            anniversaires: [],
            show: "events",
            taches: [],
            total: 0,
            personne_id: null,
            q: null,
            favoris: false,
            a_venir: { cette_semaine: [], semaine_prochaine: [], plus_tard: [] },
            abonnements: [],
          },
        });
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return calls;
}

function renderAt(url: string) {
  const router = createMemoryRouter(routes, { initialEntries: [url] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

async function renderComposer(url = "/agenda?nouveau=1&date=2026-12-10") {
  const router = renderAt(url);
  await screen.findByTestId("panneau-nouvel-evenement");
  return router;
}

const press = (el: HTMLElement) => {
  el.focus();
  fireEvent.click(el);
};

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Ajouter l'événement", () => {
  it("the heading takes the focus; the end follows the start, one hour later then with its duration", async () => {
    serve();
    await renderComposer();
    expect(await screen.findByRole("heading", { name: "Ajouter l'événement" })).toBeInTheDocument();

    expect(screen.getByLabelText("Heure de fin")).toHaveValue("10:00");
    fireEvent.change(screen.getByLabelText("Heure de fin"), { target: { value: "11:30" } });
    fireEvent.change(screen.getByLabelText("Heure de début"), { target: { value: "13:00" } });
    expect(screen.getByLabelText("Heure de fin")).toHaveValue("15:30");
    fireEvent.change(screen.getByLabelText("Date de début"), { target: { value: "2026-12-12" } });
    expect(screen.getByLabelText("Date de fin")).toHaveValue("2026-12-12");
  });

  it("creates the event through the v1 composer's door, then goes to the agenda with the v1 message", async () => {
    const calls = serve();
    const router = await renderComposer();
    fireEvent.change(await screen.findByLabelText("Titre"), { target: { value: "Plantation des haies" } });
    press(screen.getByRole("button", { name: "Ajouter l'événement" }));

    await waitFor(() => expect(calls).toHaveLength(1));
    expect(calls[0]).toMatchObject({
      method: "POST",
      path: "/calendar/events",
      hub: "1",
      body: {
        target_project_id: "hub",
        organizers_in_participants: "1",
        schedule_entry: {
          title: "Plantation des haies",
          starts_at: "2026-12-10T09:00",
          ends_at: "2026-12-10T10:00",
          all_day: false,
          meeting_mode: true,
          meeting_type_id: "",
          location: "",
          recurrence: "none",
          public_registrations: false,
          organizer_ids: [1],
          participant_ids: [1],
        },
      },
    });
    await waitFor(() => expect(router.state.location.pathname).toBe("/agenda"));
    expect(router.state.location.search).toBe("?date=2026-12-10");
    expect(await screen.findByText("Événement ajouté.")).toBeInTheDocument();
    // The clicked button is gone: the Agenda's heading takes the focus, not BODY.
    await attendreFocus("heading", { level: 1, name: "7 au 13 décembre 2026" });
  });

  it("creating with a place sends location", async () => {
    const calls = serve();
    await renderComposer();
    fireEvent.change(await screen.findByLabelText("Titre"), { target: { value: "Visite du verger" } });
    fireEvent.change(screen.getByLabelText("Lieu"), { target: { value: "Les 4 Sources" } });
    press(screen.getByRole("button", { name: "Ajouter l'événement" }));
    await waitFor(() => expect(calls).toHaveLength(1));
    expect(calls[0]!.body).toMatchObject({ schedule_entry: { title: "Visite du verger", location: "Les 4 Sources" } });
  });

  it("refuses an empty title, says why and puts the focus on the field", async () => {
    const calls = serve();
    await renderComposer();
    press(await screen.findByRole("button", { name: "Ajouter l'événement" }));
    expect(await screen.findByText("Donne un titre à l'événement.")).toBeInTheDocument();
    expect(screen.getByLabelText("Titre")).toHaveFocus();
    expect(screen.getByLabelText("Titre")).toHaveAttribute("aria-invalid", "true");
    expect(calls).toHaveLength(0);
    // Announced: a role=alert, a new one at each refusal so the same words are said again.
    const premiere = screen.getByRole("alert");
    expect(premiere).toHaveTextContent("Donne un titre à l'événement.");
    press(screen.getByRole("button", { name: "Ajouter l'événement" }));
    await waitFor(() => expect(screen.getByRole("alert")).not.toBe(premiere));
    // Typing clears the error and aria-invalid.
    fireEvent.change(screen.getByLabelText("Titre"), { target: { value: "P" } });
    expect(screen.queryByRole("alert")).not.toBeInTheDocument();
    expect(screen.getByLabelText("Titre")).not.toHaveAttribute("aria-invalid");
  });

  it("refuses an empty start date with an announced error, cleared once a date is chosen", async () => {
    serve();
    await renderComposer();
    fireEvent.change(await screen.findByLabelText("Titre"), { target: { value: "Plantation" } });
    fireEvent.change(screen.getByLabelText("Date de début"), { target: { value: "" } });
    press(screen.getByRole("button", { name: "Ajouter l'événement" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Choisis la date de début.");
    expect(screen.getByLabelText("Date de début")).toHaveFocus();
    expect(screen.getByLabelText("Date de début")).toHaveAttribute("aria-invalid", "true");
    fireEvent.change(screen.getByLabelText("Date de début"), { target: { value: "2026-12-11" } });
    expect(screen.queryByRole("alert")).not.toBeInTheDocument();
    expect(screen.getByLabelText("Date de début")).not.toHaveAttribute("aria-invalid");
  });

  it("« Planifier la prochaine » fills the type, the title and the people from the edition, and leaves the date empty", async () => {
    serve({ nouveau: { ...NEW, target: "11", prefill: { title: "Réunion d'équipe", meeting_type_id: 5, organizer_ids: [1], participant_ids: [1, 2] } } });
    await renderComposer("/agenda?nouveau=1&hub=1&target_project_id=11&next_from=40");
    expect(await screen.findByLabelText("Titre")).toHaveValue("Réunion d'équipe");
    expect(screen.getByLabelText("Date de début")).toHaveValue("");
    press(screen.getByRole("button", { name: "Ajouter l'événement" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Choisis la date de début.");
    expect(screen.getByLabelText("Date de début")).toHaveFocus();
  });

  it("« Planifier la prochaine » keeps the all-day choice of the previous edition", async () => {
    serve({ nouveau: { ...NEW, target: "11", prefill: { title: "Journée", meeting_type_id: 5, all_day: true, organizer_ids: [], participant_ids: [] } } });
    await renderComposer("/agenda?nouveau=1&hub=1&target_project_id=11&next_from=40");
    expect(await screen.findByTestId("event-all-day")).toBeChecked();
  });

  it("« Répéter » opens its section on the menu, the custom settings follow the choice, the cross gives it up", async () => {
    const calls = serve();
    await renderComposer();
    press(await screen.findByRole("button", { name: "Répéter" }));
    await waitFor(() => expect(screen.getByTestId("event-recurrence-select")).toHaveFocus());
    expect(screen.queryByText("Jusqu'au")).not.toBeInTheDocument();
    fireEvent.change(screen.getByTestId("event-recurrence-select"), { target: { value: "weekly" } });
    press(screen.getByRole("button", { name: "Retirer la répétition" }));
    await attendreFocus("button", { name: "Répéter" });

    press(screen.getByRole("button", { name: "Répéter" }));
    expect(await screen.findByTestId("event-recurrence-select")).toHaveValue("none");

    fireEvent.change(screen.getByTestId("event-recurrence-select"), { target: { value: "weekly_custom" } });
    expect(screen.getByText("Jusqu'au")).toBeInTheDocument();
    const jours = screen.getByRole("group", { name: "Jours de la semaine" });
    fireEvent.click(within(jours).getByLabelText("lun."));
    fireEvent.click(within(jours).getByLabelText("mer."));
    fireEvent.change(screen.getByRole("spinbutton"), { target: { value: "2" } });

    fireEvent.change(screen.getByLabelText("Titre"), { target: { value: "Point hebdo" } });
    press(screen.getByRole("button", { name: "Ajouter l'événement" }));
    await waitFor(() => expect(calls).toHaveLength(1));
    expect(calls[0]!.body).toMatchObject({
      schedule_entry: { recurrence: "weekly_custom", interval: "2", weekdays: ["MO", "WE"], monthday: "10", recurrence_until: "" },
    });
  });

  it("monthly custom asks for the day of the month, the start's day by default", async () => {
    serve();
    await renderComposer();
    press(await screen.findByRole("button", { name: "Répéter" }));
    fireEvent.change(await screen.findByTestId("event-recurrence-select"), { target: { value: "monthly_custom" } });
    expect(screen.getByTestId("event-custom-monthly")).toHaveTextContent("Le jour du mois");
    expect(screen.getByRole("spinbutton")).toHaveValue(10);
  });

  it("on open, the current user is organizer and participant", async () => {
    serve();
    await renderComposer();
    expect(await screen.findByRole("list", { name: "Qui organise ? choisi·es" })).toHaveTextContent("Léa Martin");
    expect(screen.getByRole("list", { name: "Participants choisi·es" })).toHaveTextContent("Léa Martin");
  });

  it("a chosen organizer joins the participants, where they can be removed", async () => {
    serve();
    await renderComposer();
    const orga = await screen.findByRole("combobox", { name: "Qui organise ?" });
    fireEvent.focus(orga);
    fireEvent.click(await screen.findByRole("option", { name: "Tom Exemple" }));
    expect(screen.getByRole("list", { name: "Qui organise ? choisi·es" })).toHaveTextContent("Tom Exemple");
    expect(screen.getByRole("list", { name: "Participants choisi·es" })).toHaveTextContent("Tom Exemple");
  });

  it("Inscriptions publiques is off by default; checking it sends public_registrations", async () => {
    const calls = serve();
    await renderComposer();
    const case_ = await screen.findByTestId("event-public-registrations");
    expect(case_).not.toBeChecked();
    expect(screen.getByText(/chantier participatif/)).toBeInTheDocument();
    fireEvent.click(case_);
    fireEvent.change(screen.getByLabelText("Titre"), { target: { value: "Chantier haies" } });
    press(screen.getByRole("button", { name: "Ajouter l'événement" }));
    await waitFor(() => expect(calls).toHaveLength(1));
    expect(calls[0]!.body).toMatchObject({ schedule_entry: { public_registrations: true } });
  });

  it("« Toute la journée » hides the times; « Sur plusieurs jours » shows the end date", async () => {
    serve();
    await renderComposer();
    expect(await screen.findByTestId("event-end-date")).toHaveClass("invisible");
    press(screen.getByRole("button", { name: "+ Sur plusieurs jours" }));
    await waitFor(() => expect(screen.getByLabelText("Date de fin")).toHaveFocus());
    expect(screen.getByTestId("event-end-date")).not.toHaveClass("invisible");

    fireEvent.click(screen.getByLabelText("Toute la journée"));
    expect(screen.queryByLabelText("Heure de début")).not.toBeInTheDocument();
    expect(screen.queryByLabelText("Heure de fin")).not.toBeInTheDocument();
  });

  it("the meeting type is offered in meeting mode only, with the series-only hint and where types are managed", async () => {
    serve();
    await renderComposer();
    expect(await screen.findByRole("combobox", { name: "Type de réunion" })).toBeInTheDocument();
    const aide = screen.getByTestId("event-meeting-type");
    expect(aide).toHaveTextContent("À sélectionner seulement pour une réunion qui fait partie d'une série (ex. Semisto Days, Design Morning).");
    expect(aide).toHaveTextContent("Un type manque ? Les types de réunion se gèrent par les admins du hub.");
    fireEvent.click(screen.getByLabelText("Cet événement est une réunion"));
    expect(screen.queryByRole("combobox", { name: "Type de réunion" })).not.toBeInTheDocument();
  });

  it("the target is a searchable list, the hub agenda first", async () => {
    serve();
    await renderComposer();
    const panneau = screen.getByTestId("panneau-nouvel-evenement");
    const cible = await within(panneau).findByRole("combobox", { name: "Calendrier cible" });
    expect(cible).toHaveValue("Agenda du hub");
    fireEvent.change(cible, { target: { value: "verger" } });
    expect(within(panneau).getAllByRole("option").map((o) => o.textContent)).toEqual(["Verger partagé (Projets)"]);
  });

  it("without a project to write in, says so as v1 does", async () => {
    serve({ nouveau: { ...NEW, no_project: true } });
    await renderComposer();
    expect(await screen.findByText("Crée d'abord un projet pour y ajouter un événement.")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Ajouter l'événement" })).not.toBeInTheDocument();
  });
});

describe("Annuler après une redirection depuis le calendrier d'un projet", () => {
  it("revient au calendrier du projet quand le retour est une adresse interne", async () => {
    serve();
    await renderComposer("/agenda?nouveau=1&date=2026-12-10&retour=%2Fcalendar%3Fproject_ids%255B%255D%3D11");
    const panneau = screen.getByTestId("panneau-nouvel-evenement");
    await within(panneau).findByLabelText("Titre");
    expect(within(panneau).getByRole("link", { name: "Annuler" })).toHaveAttribute("href", "/calendar?project_ids%5B%5D=11");
  });

  it("un retour dans l'app React reste dans le routeur", async () => {
    serve();
    const router = await renderComposer("/agenda?nouveau=1&date=2026-12-10&retour=%2Fapp%2Fprojets%2F11");
    const panneau = screen.getByTestId("panneau-nouvel-evenement");
    await within(panneau).findByLabelText("Titre");
    press(within(panneau).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets/11"));
  });

  it("un retour externe ou forgé est ignoré : Annuler referme le panneau", async () => {
    serve();
    await renderComposer("/agenda?nouveau=1&date=2026-12-10&retour=https%3A%2F%2Fexemple.org%2F");
    const panneau = screen.getByTestId("panneau-nouvel-evenement");
    await within(panneau).findByLabelText("Titre");
    press(within(panneau).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(screen.queryByTestId("panneau-nouvel-evenement")).toBeNull());
  });

  it("retourBorne n'accepte que /app/… et /calendar", () => {
    expect(retourBorne("/app/projets/3")).toBe("/projets/3");
    expect(retourBorne("/calendar?project_ids[]=3")).toBe("/calendar?project_ids[]=3");
    for (const mauvais of ["//exemple.org", "https://exemple.org", "/app/../admin", "/app//x", "javascript:alert(1)", "/autre", "/app/x\\y", "", null])
      expect(retourBorne(mauvais)).toBeNull();
  });
});

describe("Logistique d'une activité Academy", () => {
  it("is not offered on the hub agenda or an ordinary project, only once the chosen calendar is an Academy activity", async () => {
    serve();
    await renderComposer();
    const cible = await screen.findByRole("combobox", { name: "Calendrier cible" });
    expect(screen.queryByTestId("event-logistics")).not.toBeInTheDocument();
    fireEvent.change(cible, { target: { value: "verger" } });
    fireEvent.click(screen.getByRole("option", { name: "Verger partagé (Projets)" }));
    expect(screen.queryByTestId("event-logistics")).not.toBeInTheDocument();
    fireEvent.change(cible, { target: { value: "stage" } });
    fireEvent.click(screen.getByRole("option", { name: "Stage de taille (Academy)" }));
    const logistique = screen.getByTestId("event-logistics");
    // Comme en v1 : vide, la section est repliée (le résumé la nomme et l'ouvre).
    expect(logistique.tagName).toBe("DETAILS");
    expect(logistique).not.toHaveAttribute("open");
    expect(within(logistique).getByText("Logistique (facultatif)").tagName).toBe("SUMMARY");
    expect(within(logistique).getByLabelText("Point de rendez-vous")).toBeInTheDocument();
    expect(within(logistique).getByRole("textbox", { name: "Hébergement" })).toBeInTheDocument();
    expect(within(logistique).getByRole("textbox", { name: "Repas" })).toBeInTheDocument();
    expect(within(logistique).getByLabelText("À emporter")).toBeInTheDocument();
    expect(within(logistique).getByText("Animateurs de la session")).toBeInTheDocument();
  });

  it("une séance qui porte déjà de la logistique ouvre la section", async () => {
    serve({ edition: ACADEMY });
    renderAt("/events/40/edit");
    await screen.findByLabelText("Titre");
    expect(screen.getByTestId("event-logistics")).toHaveAttribute("open");
  });

  it("creating on an Academy activity sends the meeting point, what to bring and the facilitators (hub contacts)", async () => {
    const calls = serve({ nouveau: { ...NEW, target: "21" } });
    await renderComposer("/agenda?nouveau=1&target_project_id=21");
    fireEvent.change(await screen.findByLabelText("Titre"), { target: { value: "Jour 1" } });
    fireEvent.change(screen.getByLabelText("Point de rendez-vous"), { target: { value: "Gare" } });
    fireEvent.change(screen.getByLabelText("À emporter"), { target: { value: "Bottes\nGants" } });
    fireEvent.change(screen.getByLabelText(/Ajouter quelqu'un/), { target: { value: "fanny" } });
    fireEvent.click(screen.getByRole("button", { name: "Ajouter Fanny Exemple" }));
    press(screen.getByRole("button", { name: "Ajouter l'événement" }));
    await waitFor(() => expect(calls).toHaveLength(1));
    expect(calls[0]!.body).toMatchObject({
      target_project_id: "21",
      schedule_entry: { title: "Jour 1", meeting_point: "Gare", packing_list: "Bottes\nGants", facilitator_ids: [31], accommodation_info: "", meals_info: "" },
    });
  });

  it("an ordinary project sends no logistics at all (the v1 form does not render them there)", async () => {
    const calls = serve({ nouveau: { ...NEW, target: "11" } });
    await renderComposer("/agenda?nouveau=1&target_project_id=11");
    fireEvent.change(await screen.findByLabelText("Titre"), { target: { value: "Plantation" } });
    press(screen.getByRole("button", { name: "Ajouter l'événement" }));
    await waitFor(() => expect(calls).toHaveLength(1));
    const entree = (calls[0]!.body as { schedule_entry: Record<string, unknown> }).schedule_entry;
    for (const cle of ["meeting_point", "packing_list", "facilitator_ids", "accommodation_info", "meals_info"]) expect(entree).not.toHaveProperty(cle);
  });

  it("editing an Academy session shows what is set; a rich text with an image is read, not sent back, with the way to the old version", async () => {
    const calls = serve({ edition: ACADEMY });
    renderAt("/events/40/edit");
    expect(await screen.findByLabelText("Point de rendez-vous")).toHaveValue("8h30 au parking");
    expect(screen.getByLabelText("À emporter")).toHaveValue("Bottes\nGants");
    expect(screen.getByText("Fanny Exemple")).toBeInTheDocument();
    expect(screen.getByRole("textbox", { name: "Hébergement" })).toBeInTheDocument();
    expect(screen.getByRole("group", { name: "Repas" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Le modifier dans le Calendrier" })).toHaveAttribute("href", "/schedule_entries/40/edit?ancienne=1");

    fireEvent.change(screen.getByLabelText("Point de rendez-vous"), { target: { value: "Gare" } });
    press(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls).toHaveLength(1));
    const entree = (calls[0]!.body as { schedule_entry: Record<string, unknown> }).schedule_entry;
    expect(entree).toMatchObject({ meeting_point: "Gare", packing_list: "Bottes\nGants", facilitator_ids: [31] });
    expect(entree).toHaveProperty("accommodation_info");
    expect(entree).not.toHaveProperty("meals_info");
  });

  it("moving a session out of the Academy hides the logistics and sends none", async () => {
    const calls = serve({ edition: ACADEMY });
    renderAt("/events/40/edit");
    const projet = await screen.findByRole("combobox", { name: "Projet" });
    fireEvent.change(projet, { target: { value: "verger" } });
    fireEvent.click(screen.getByRole("option", { name: "Verger partagé" }));
    expect(screen.queryByTestId("event-logistics")).not.toBeInTheDocument();
    press(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls).toHaveLength(1));
    const entree = (calls[0]!.body as { schedule_entry: Record<string, unknown> }).schedule_entry;
    expect(entree).not.toHaveProperty("meeting_point");
    expect(entree).not.toHaveProperty("facilitator_ids");
  });
});

describe("Modifier l'événement", () => {
  it("shows the series' recurrence as text, the scope choice, and saves in the event's hub", async () => {
    const calls = serve();
    const router = renderAt("/events/40/edit");
    await attendreFocus("heading", { name: "Modifier l'événement" });
    expect(screen.getByLabelText("Titre")).toHaveValue("Point du verger");
    expect(screen.getByLabelText("Lieu")).toHaveValue("Salle du verger");
    expect(screen.getByTestId("event-recurrence")).toHaveTextContent("Se répète : Toutes les semaines");
    expect(screen.queryByRole("button", { name: "Répéter" })).not.toBeInTheDocument();
    expect(screen.getByTestId("event-public-registrations")).not.toBeChecked();

    const portee = screen.getByRole("group", { name: "Appliquer la modification à" });
    expect(within(portee).getByLabelText("Cet événement")).toBeChecked();
    fireEvent.click(within(portee).getByLabelText("Cet événement et les suivants"));
    fireEvent.change(screen.getByLabelText("Heure de début"), { target: { value: "15:00" } });
    expect(screen.getByLabelText("Heure de fin")).toHaveValue("16:30");
    press(screen.getByRole("button", { name: "Enregistrer" }));

    await waitFor(() => expect(calls).toHaveLength(1));
    expect(calls[0]).toMatchObject({
      method: "PATCH",
      path: "/recordings/40/schedule_entry",
      hub: "2",
      body: {
        recurring_scope: "following",
        // The series rule's dates, at the new time: never the occurrence's, which would move the rule's start.
        schedule_entry: {
          starts_at: "2026-11-12T15:00",
          ends_at: "2026-11-12T16:30",
          location: "Salle du verger",
          organizer_ids: [1],
          participant_ids: [1, 2],
          public_registrations: false,
        },
      },
    });
    expect((calls[0]!.body as { schedule_entry: Record<string, unknown> }).schedule_entry).not.toHaveProperty("recurrence");
    expect(calls[0]!.body).not.toHaveProperty("target_project_id");
    await waitFor(() => expect(router.state.location.pathname).toBe("/agenda"));
    expect(router.state.location.search).toBe("?date=2026-12-10");
    expect(await screen.findByText("Événement mis à jour.")).toBeInTheDocument();
  });

  it("editing the place sends location, and keeps the video URL beside it", async () => {
    const calls = serve({
      edition: { ...EDIT, in_series: false, recurrence_label: null, location: "Salle du bas", video_url: "https://meet.google.com/abc-defg-hij" },
    });
    renderAt("/events/40/edit");
    expect(await screen.findByLabelText("Lieu")).toHaveValue("Salle du bas");
    fireEvent.change(screen.getByLabelText("Lieu"), { target: { value: "Grande serre" } });
    press(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls).toHaveLength(1));
    expect(calls[0]!.body).toMatchObject({
      schedule_entry: { location: "Grande serre · https://meet.google.com/abc-defg-hij" },
    });
  });

  it("clearing the place keeps only the video URL when one was stored", async () => {
    const calls = serve({
      edition: { ...EDIT, in_series: false, recurrence_label: null, location: "Orangerie", video_url: "https://meet.google.com/abc-defg-hij" },
    });
    renderAt("/events/40/edit");
    fireEvent.change(await screen.findByLabelText("Lieu"), { target: { value: "  " } });
    press(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls).toHaveLength(1));
    expect(calls[0]!.body).toMatchObject({ schedule_entry: { location: "https://meet.google.com/abc-defg-hij" } });
  });

  it("« toute la série », only the title changed: the rule gets its own dates back, the title travels", async () => {
    const calls = serve();
    renderAt("/events/40/edit");
    fireEvent.change(await screen.findByLabelText("Titre"), { target: { value: "Point renommé" } });
    fireEvent.click(within(screen.getByRole("group", { name: "Appliquer la modification à" })).getByLabelText("Toute la série"));
    press(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls).toHaveLength(1));
    expect(calls[0]!.body).toMatchObject({
      recurring_scope: "all",
      schedule_entry: { title: "Point renommé", starts_at: "2026-11-12T14:00", ends_at: "2026-11-12T15:30" },
    });
  });

  it("« cet événement » keeps the occurrence's own dates", async () => {
    const calls = serve();
    renderAt("/events/40/edit");
    press(await screen.findByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls).toHaveLength(1));
    expect(calls[0]!.body).toMatchObject({ recurring_scope: "this", schedule_entry: { starts_at: "2026-12-10T14:00", ends_at: "2026-12-10T15:30" } });
  });

  it("« et les suivants » refuses another day, says the way out, and sends nothing", async () => {
    const calls = serve();
    renderAt("/events/40/edit");
    fireEvent.click(within(await screen.findByRole("group", { name: "Appliquer la modification à" })).getByLabelText("Cet événement et les suivants"));
    fireEvent.change(screen.getByLabelText("Date de début"), { target: { value: "2026-12-11" } });
    press(screen.getByRole("button", { name: "Enregistrer" }));
    const premiere = await screen.findByRole("alert");
    expect(premiere).toHaveTextContent("choisis « Cet événement » ou « Toute la série »");
    expect(calls).toHaveLength(0);
    // Refused again, word for word: a new alert, so it is announced again.
    press(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(screen.getByRole("alert")).not.toBe(premiere));
    expect(screen.getByRole("alert")).toHaveTextContent("choisis « Cet événement » ou « Toute la série »");
  });

  it("an occurrence without organizers sends none, so the series keeps its own (as the v1 form)", async () => {
    const calls = serve({ edition: { ...EDIT, organizer_ids: [] } });
    renderAt("/events/40/edit");
    fireEvent.click(within(await screen.findByRole("group", { name: "Appliquer la modification à" })).getByLabelText("Toute la série"));
    press(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls).toHaveLength(1));
    expect(calls[0]!.body).toMatchObject({ recurring_scope: "all" });
    expect((calls[0]!.body as { schedule_entry: Record<string, unknown> }).schedule_entry).not.toHaveProperty("organizer_ids");
  });

  it("edit loads public_registrations and can open them", async () => {
    const calls = serve({ edition: { ...EDIT, in_series: false, recurrence_label: null, public_registrations: true } });
    renderAt("/events/40/edit");
    expect(await screen.findByTestId("event-public-registrations")).toBeChecked();
    press(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls).toHaveLength(1));
    expect(calls[0]!.body).toMatchObject({ schedule_entry: { public_registrations: true } });
  });

  it("moving to another project sends it, and the message names it", async () => {
    const calls = serve();
    renderAt("/events/40/edit");
    const projet = await screen.findByRole("combobox", { name: "Projet" });
    fireEvent.change(projet, { target: { value: "pépi" } });
    fireEvent.click(screen.getByRole("option", { name: "Pépinière" }));
    press(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls).toHaveLength(1));
    expect(calls[0]!.body).toMatchObject({ target_project_id: "12", recurring_scope: "this" });
    expect(await screen.findByText("Événement mis à jour et déplacé dans « Pépinière ».")).toBeInTheDocument();
  });

  it("a lone event has no scope and a single delete, asked first", async () => {
    const calls = serve({ edition: { ...EDIT, in_series: false, recurrence_label: null } });
    const router = renderAt("/events/40/edit");
    await screen.findByLabelText("Titre");
    expect(screen.queryByRole("group", { name: "Appliquer la modification à" })).not.toBeInTheDocument();

    press(within(screen.getByTestId("event-delete")).getByRole("button", { name: "Supprimer" }));
    await waitFor(() => expect(screen.getByText("Supprimer cet événement ?")).toHaveFocus());
    press(screen.getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(within(screen.getByTestId("event-delete")).getByRole("button", { name: "Supprimer" })).toHaveFocus());

    press(within(screen.getByTestId("event-delete")).getByRole("button", { name: "Supprimer" }));
    press(await screen.findByRole("button", { name: "Oui, supprimer" }));
    await waitFor(() => expect(calls).toHaveLength(1));
    expect(calls[0]).toMatchObject({ method: "DELETE", path: "/recordings/40/schedule_entry?recurring_scope=this", hub: "2" });
    await waitFor(() => expect(router.state.location.pathname).toBe("/agenda"));
    expect(await screen.findByText("Événement supprimé.")).toBeInTheDocument();
  });

  it("an event of a series is deleted with a scope; the whole series asks its own question", async () => {
    const calls = serve();
    renderAt("/events/40/edit");
    const zone = await screen.findByTestId("event-delete");
    expect(
      within(zone)
        .getAllByRole("button")
        .map((b) => b.textContent),
    ).toEqual(["Cet événement", "Celui-ci et les suivants", "Toute la série"]);
    press(within(zone).getByRole("button", { name: "Toute la série" }));
    await waitFor(() => expect(screen.getByText("Supprimer toute la série ?")).toHaveFocus());
    press(screen.getByRole("button", { name: "Oui, supprimer" }));
    await waitFor(() => expect(calls).toHaveLength(1));
    expect(calls[0]!.path).toBe("/recordings/40/schedule_entry?recurring_scope=all");
  });

  it("a failed delete says it could not be deleted", async () => {
    serve();
    vi.mocked(fetch).mockImplementation((url: string | URL | Request, init: RequestInit = {}) => {
      const u = String(url);
      if (u.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const sommaire = repondreSommaireVide(u);
      if (sommaire) return sommaire;
      if ((init.method ?? "GET") === "DELETE") return Promise.resolve(new Response(JSON.stringify({ error: { code: "boom" } }), { status: 500 }));
      if (u.endsWith("/my/events/40/edit")) return Promise.resolve(new Response(JSON.stringify({ event: { ...EDIT, in_series: false } }), { status: 200 }));
      return Promise.resolve(new Response(JSON.stringify({ error: { code: "not_found" } }), { status: 404 }));
    });
    renderAt("/events/40/edit");
    press(within(await screen.findByTestId("event-delete")).getByRole("button", { name: "Supprimer" }));
    press(await screen.findByRole("button", { name: "Oui, supprimer" }));
    expect(await screen.findByText("L'événement n'a pas pu être supprimé. Réessaie dans un instant.")).toBeInTheDocument();
  });

  it("a reader is told the event cannot be changed from here", async () => {
    serve({ edition: { ...EDIT, can_write: false } });
    renderAt("/events/40/edit");
    expect(await screen.findByText("Tu ne fais que lire ce projet : l'événement ne se change pas d'ici.")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Enregistrer" })).not.toBeInTheDocument();
  });
});
