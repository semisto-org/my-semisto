import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../../app/App";
import type { Idea, IdeaCard, IdeaInterest, Ideas, IdeasSorting, IdeaToSort } from "../../../api/academyIdeas";
import { answerEmptyTableOfContents } from "../../../test/emptyTableOfContents";

const me = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: ["academio"],
  },
};
const LEA = { id: 1, name: "Léa Martin", first_name: "Léa" };
const THEMES = [{ key: "skills", label: "Savoir-faire" }, { key: "visits", label: "Visites" }];

const line = (id: number, title: string, x: Partial<Idea> = {}): Idea => ({
  id, title, url: `/app/academy/ideas/${id}`, preview: null, theme: null, type: null, owner: null, answered: 0, next_question: "venue", interested: null, ...x,
});
const PAGE: Ideas = {
  tabs: [{ key: "ideas", label: "Idées", url: "/app/academy/ideas" }],
  total: 14, max_in_progress: 3, filters: { q: "", theme: null }, words: [],
  themes: [{ ...THEMES[0]!, count: 4 }], reserve_total: 10,
  sorting: { duplicates: 1, without_theme: 2, set_aside: 3 },
  in_progress: [line(1, "Cuisine des plantes sauvages", { type: "Atelier", owner: LEA, answered: 5, next_question: "facilitators" })],
  reserve: Array.from({ length: 10 }, (_, i) => line(10 + i, `Réserve ${i + 1}`, i === 0 ? { answered: 2, theme: "Savoir-faire" } : {})),
  launched: [{ ...line(30, "Greffe de printemps", { answered: 7, next_question: null }), sessions: [{ id: 5, name: "Greffe", starts_on: "2027-03-01", url: "/app/academy/sessions/5" }] }],
};

const CARD: IdeaCard = {
  tabs: [], return_to: "/app/academy/ideas",
  idea: {
    id: 1, title: "Cuisine des plantes sauvages", stage: "in_progress", theme: "skills", tags: ["printemps"], duration_days: 1, max_participants: null,
    type: { id: 7, name: "Atelier" }, owner: LEA,
    answered: ["audience", "program"], missing: ["venue", "period", "takeaways", "facilitators", "price"],
    venue: null, period: "", program: [{ day: 1, starts: "10:00", ends: "12:00", title: "Cueillette", note: "Prévoir des paniers" }, { day: 1, starts: "14:00", ends: "16:30", title: "Cuisine", note: null }],
    facilitators: [], facilitators_note: "", price: null,
    audience: "<p>Les familles</p>", audience_editable: true, audience_source_html: "<p>Les familles</p>",
    takeaways: "", takeaways_editable: true, takeaways_source_html: "",
    notes: "<p>Vue chez un voisin</p>", notes_editable: true, notes_source_html: "<p>Vue chez un voisin</p>",
  },
  sessions: [],
  interest: null,
  calculation: {} as IdeaCard["calculation"],
  choices: {
    themes: THEMES, types: [{ id: 7, name: "Atelier", color: null }, { id: 8, name: "Visite", color: null }], people: [{ id: 1, name: "Léa Martin" }], facilitators: [{ id: 4, name: "Alice Exemple" }],
    venues: [{ id: 21, name: "Verger du Moulin", town: "Yvoir", suits: true, sessions: 2, suggested: true }, { id: 22, name: "Salle communale", town: null, suits: false, sessions: 0, suggested: false }],
  },
  session_preview: { facilitators: ["Alice Exemple"], facilitators_from_type: true, places: 12, price_euros: "60.00", price_from_type: true, vat_rate: "21", workflow_steps: 4, public_text: true },
};

const old = (id: number, title: string): IdeaToSort => ({ id, title, url: `/app/academy/ideas/${id}`, preview: null, answered: 0, stage: "reserve", tags: [], created_at: "2026-05-04T10:00:00Z" });
const SORTING: IdeasSorting = { tabs: [], themes: THEMES, duplicates: [{ ideas: [old(40, "Troc de plantes"), old(41, "Troc de plantes")] }], without_theme: [old(50, "Balade du soir"), old(51, "Appeler la commune")], set_aside: [old(60, "Acheter des chaises")] };

const INTEREST: IdeaInterest = {
  tabs: [], idea: { id: 1, title: "Cuisine des plantes sauvages", period: "", break_even: 2 },
  suggestion: { question: "Cuisine des plantes sauvages, ça te tenterait ?", intro: "Les familles", periods: ["En mai"], price_cents: 7500 },
  test: {
    question: "Ça te tenterait ?", intro: "", periods: ["Mai", "Juin"], price_cents: 7500, open: true, url: "https://exemple.org/interest/abc", total: 4, since: "2027-01-04", to_notify: 4,
    period_counts: [{ label: "Juin", count: 3, yes: 2 }, { label: "Mai", count: 1, yes: 1 }], price_counts: { yes: 3, too_expensive: 1, unsure: 0 },
    comments: [{ id: 1, text: "Avec mes enfants", first_name: "Aline" }],
  },
};

type Write = { method: string; url: string; body: unknown };

function open(entry: string, { page = PAGE, card = CARD, interest = INTEREST, refuse }: { page?: Ideas; card?: IdeaCard; interest?: IdeaInterest; refuse?: string } = {}) {
  const writes: Write[] = [];
  const reads: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((full: string, init?: RequestInit) => {
      const url = full.replace(/^.*\/api\/v1/, "");
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(s === 204 ? null : JSON.stringify(body), { status: s }));
      if (url === "/me") return ok(me);
      const tableOfContents = answerEmptyTableOfContents(full);
      if (tableOfContents) return tableOfContents;
      const method = init?.method ?? "GET";
      if (method !== "GET") {
        writes.push({ method, url, body: init?.body ? JSON.parse(init.body as string) : null });
        if (refuse) return ok({ error: { code: "validation_failed", messages: [refuse] } }, 422);
        if (method === "DELETE") return ok(null, 204);
        if (url.endsWith("/sessions")) return ok({ session: { id: 99, url: "/app/academy/sessions/99" } }, 201);
        return ok({ idea: { id: 77, title: (init?.body && JSON.parse(init.body as string).title) ?? "Idée" } });
      }
      reads.push(url);
      if (url.startsWith("/my/academy/ideas/sorting")) return ok({ academy_ideas_sorting: SORTING });
      if (url.endsWith("/interest")) return ok({ academy_idea_interest: interest });
      if (/^\/my\/academy\/ideas\/\d+/.test(url)) return ok({ academy_idea: card });
      if (url.startsWith("/my/academy/ideas")) return ok({ academy_ideas: page });
      return ok({});
    }),
  );
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return { writes, reads, router };
}

describe("Academy › Idées", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("notes an idea in one line, then offers its card", async () => {
    const { writes } = open("/academy/ideas/new");
    const field = await screen.findByRole("textbox", { name: "Nouvelle idée" });
    expect(field).toHaveFocus();
    fireEvent.click(screen.getByRole("button", { name: "Noter" }));
    expect(writes).toHaveLength(0);
    fireEvent.change(field, { target: { value: "  Balade aux orties " } });
    fireEvent.click(screen.getByRole("button", { name: "Noter" }));
    expect(await screen.findByRole("link", { name: "Ouvrir sa fiche" })).toHaveAttribute("href", "/academy/ideas/77");
    expect(writes).toEqual([{ method: "POST", url: "/academio/ideas", body: { title: "Balade aux orties" } }]);
    expect(field).toHaveValue("");
  });

  it("shows what is in progress with its next question, the reserve, and what became an activity", async () => {
    const { router } = open("/academy/ideas");
    const current = await screen.findByTestId("idea-in-progress");
    expect(current).toHaveTextContent("5 réponses sur 7");
    expect(current).toHaveTextContent("Qui anime ?");
    expect(within(current).getByRole("link", { name: /Continuer/ })).toHaveAttribute("href", "/academy/ideas/1");
    expect(screen.getByText("1 idée est notée plusieurs fois, et 2 attendent un thème.")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Trier les notes" })).toHaveAttribute("href", "/academy/ideas/sorting");
    expect(screen.getByRole("link", { name: "Session du 1er mars 2027" })).toBeInTheDocument();

    expect(screen.getAllByTestId("idea-in-reserve")).toHaveLength(8);
    fireEvent.click(screen.getByRole("button", { name: "Voir les 2 autres" }));
    expect(screen.getAllByTestId("idea-in-reserve")).toHaveLength(10);
    fireEvent.click(screen.getByRole("button", { name: "Savoir-faire" }));
    await waitFor(() => expect(router.state.location.search).toBe("?theme=skills"));
  });

  it("digs an idea: in progress, then its card", async () => {
    const { writes, router } = open("/academy/ideas");
    fireEvent.click(await screen.findByRole("button", { name: /Creuser\s*« Réserve 2 »/ }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/ideas/11"));
    expect(writes[0]).toMatchObject({ method: "POST", url: "/academio/ideas/11/start" });
  });

  it("with three in progress, asks which one goes back to the reserve", async () => {
    const three = [1, 2, 3].map((i) => line(i, `En cours ${i}`));
    const { writes } = open("/academy/ideas", { page: { ...PAGE, in_progress: three } });
    fireEvent.click(await screen.findByRole("button", { name: /Creuser\s*« Réserve 1 »/ }));
    const dialog = screen.getByRole("dialog", { name: "3 idées sont déjà en chantier" });
    expect(writes).toHaveLength(0);
    fireEvent.click(within(dialog).getByRole("button", { name: /En cours 2/ }));
    await waitFor(() => expect(writes).toEqual([{ method: "POST", url: "/academio/ideas/10/start", body: { instead_of: 2 } }]));
  });
});

describe("The card of an idea", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("opens the first missing question, and a place is chosen in one tap", async () => {
    const { writes } = open("/academy/ideas/1");
    expect(await screen.findByRole("heading", { level: 1, name: "Cuisine des plantes sauvages" })).toBeInTheDocument();
    expect(screen.getByText("Atelier, une journée")).toBeInTheDocument();
    expect(screen.getByRole("heading", { name: "Prête à 2 sur 7" })).toBeInTheDocument();
    expect(screen.getByText("Il reste 5 questions.")).toBeInTheDocument();
    const venue = screen.getByTestId("question-venue");
    fireEvent.click(within(venue).getByRole("button", { name: /Verger du Moulin/ }));
    await waitFor(() => expect(writes).toEqual([{ method: "PATCH", url: "/academio/ideas/1", body: { training_location_id: 21 } }]));
    // The next missing question opens by itself.
    expect(await within(screen.getByTestId("question-period")).findByRole("textbox")).toBeInTheDocument();
  });

  it("reads the programme and edits it moment by moment", async () => {
    const { writes } = open("/academy/ideas/1");
    const program = await screen.findByTestId("question-program");
    expect(program).toHaveTextContent("Prévoir des paniers");
    fireEvent.click(within(program).getByRole("button", { name: /Modifier/ }));
    fireEvent.click(within(program).getByRole("button", { name: "Ajouter un moment" }));
    const titles = within(program).getAllByRole("textbox", { name: "Ce qui se passe" });
    expect(titles).toHaveLength(3);
    fireEvent.change(titles[2]!, { target: { value: "Repas partagé" } });
    fireEvent.click(within(program).getByRole("button", { name: "Retirer le moment 1, Cueillette" }));
    fireEvent.click(within(program).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(writes).toHaveLength(1));
    expect(writes[0]!.body).toEqual({
      program: [
        { day: 1, starts: "14:00", ends: "16:30", title: "Cuisine", note: null },
        { day: 1, starts: "16:30", ends: null, title: "Repas partagé", note: null },
      ],
    });
  });

  it("says a refusal of the server and keeps what was typed", async () => {
    open("/academy/ideas/1", { refuse: "Un moment du programme n'a pas de titre" });
    const period = await screen.findByTestId("question-period");
    fireEvent.click(within(period).getByRole("button", { name: /Répondre/ }));
    fireEvent.change(within(period).getByRole("textbox"), { target: { value: "En mai" } });
    fireEvent.click(within(period).getByRole("button", { name: "Enregistrer" }));
    expect(await within(period).findByRole("alert")).toHaveTextContent("Un moment du programme n'a pas de titre");
    expect(within(period).getByRole("textbox")).toHaveValue("En mai");
  });

  it("does not offer to rewrite a text the editor cannot keep", async () => {
    open("/academy/ideas/1", { card: { ...CARD, idea: { ...CARD.idea, audience_editable: false, audience_source_html: null } } });
    const audience = await screen.findByTestId("question-audience");
    expect(audience).toHaveTextContent("Les familles");
    expect(within(audience).queryByRole("button")).toBeNull();
  });

  it("deletes only once confirmed", async () => {
    const { writes, router } = open("/academy/ideas/1");
    fireEvent.click(await screen.findByRole("button", { name: "Supprimer l'idée" }));
    expect(writes).toHaveLength(0);
    fireEvent.click(within(screen.getByRole("dialog")).getByRole("button", { name: "Supprimer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/ideas"));
    expect(writes).toEqual([{ method: "DELETE", url: "/academio/ideas/1", body: null }]);
  });
});

describe("Creating the activity", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("asks only the date: the hours come from the programme, then the session opens", async () => {
    const { writes, router } = open("/academy/ideas/1/create");
    const day = await screen.findByLabelText("Journée");
    expect(screen.getByLabelText("De")).toHaveValue("10:00");
    expect(screen.getByLabelText("À")).toHaveValue("16:30");
    expect(screen.getByText("60,00 € TVAC, 21 % de TVA")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Créer l'activité" }));
    expect(screen.getByRole("alert")).toHaveTextContent("Indique la date.");
    expect(day).toHaveFocus();
    expect(writes).toHaveLength(0);
    fireEvent.change(day, { target: { value: "2027-05-08" } });
    fireEvent.click(screen.getByRole("button", { name: "Créer l'activité" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/sessions/99"));
    expect(writes).toEqual([{ method: "POST", url: "/academio/ideas/1/sessions", body: { days: [{ date: "2027-05-08", starts: "10:00", ends: "16:30" }], start_workflow: true } }]);
  });

  it("fills the following days from the first one", async () => {
    open("/academy/ideas/1/create", { card: { ...CARD, idea: { ...CARD.idea, duration_days: 2, program: [] } } });
    fireEvent.change(await screen.findByLabelText("Jour 1", { selector: "input" }), { target: { value: "2027-05-31" } });
    expect(screen.getByLabelText("Jour 2", { selector: "input" })).toHaveValue("2027-06-01");
  });

  it("without a type, asks for it before creating", async () => {
    const { writes } = open("/academy/ideas/1/create", { card: { ...CARD, idea: { ...CARD.idea, type: null } } });
    fireEvent.change(await screen.findByLabelText("Journée"), { target: { value: "2027-05-08" } });
    fireEvent.click(screen.getByRole("button", { name: "Créer l'activité" }));
    expect(screen.getByRole("alert")).toHaveTextContent("Choisis d'abord le type d'activité.");
    expect(writes).toHaveLength(0);
  });
});

describe("The interest test", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("opens from the card, with what the idea already says", async () => {
    const { writes } = open("/academy/ideas/1", { interest: { ...INTEREST, test: null } });
    fireEvent.click(await screen.findByRole("link", { name: "Tester l'envie" }));
    expect(await screen.findByRole("textbox", { name: "Question" })).toHaveValue("Cuisine des plantes sauvages, ça te tenterait ?");
    expect(screen.getByRole("textbox", { name: /Prix/ })).toHaveValue("75");
    fireEvent.change(screen.getByRole("textbox", { name: "Période 1" }), { target: { value: "" } });
    fireEvent.click(screen.getByRole("button", { name: "Ouvrir le test" }));
    expect(screen.getByRole("alert")).toHaveTextContent("Propose au moins une période.");
    expect(writes).toHaveLength(0);
    fireEvent.change(screen.getByRole("textbox", { name: "Période 2" }), { target: { value: "Juin" } });
    fireEvent.change(screen.getByRole("textbox", { name: /Prix/ }), { target: { value: "62,50" } });
    fireEvent.click(screen.getByRole("button", { name: "Ouvrir le test" }));
    await waitFor(() => expect(writes).toEqual([{ method: "PUT", url: "/academio/ideas/1/interest_test", body: { question: "Cuisine des plantes sauvages, ça te tenterait ?", intro: "Les familles", periods: ["Juin"], price_cents: 6250 } }]));
  });

  it("says what the answers add up to, and keeps the period", async () => {
    const copied = vi.fn().mockResolvedValue(undefined);
    Object.defineProperty(navigator, "clipboard", { value: { writeText: copied }, configurable: true });
    const { writes } = open("/academy/ideas/1/interest");
    expect(await screen.findByRole("heading", { level: 1, name: "4 personnes intéressées" })).toBeInTheDocument();
    expect(screen.getByText("Juin et 75 € tiennent la route : 2 oui, il en faut 2 pour couvrir les frais.")).toBeInTheDocument();
    expect(screen.getByText("Aline")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Copier le lien" }));
    expect(await screen.findByRole("button", { name: "Lien copié" })).toBeInTheDocument();
    expect(copied).toHaveBeenCalledWith("https://exemple.org/interest/abc");
    fireEvent.click(screen.getByRole("button", { name: "Garder juin" }));
    await waitFor(() => expect(writes).toEqual([{ method: "PATCH", url: "/academio/ideas/1", body: { period: "Juin" } }]));
  });

  it("does not promise more than the answers say", async () => {
    open("/academy/ideas/1/interest", { interest: { ...INTEREST, idea: { ...INTEREST.idea, break_even: 8 } } });
    expect(await screen.findByText("Juin arrive en tête : 2 oui à 75 €, il en faut 8 pour couvrir les frais.")).toBeInTheDocument();
  });

  it("warns the interested people only when the box stays ticked", async () => {
    const { writes } = open("/academy/ideas/1/create", { card: { ...CARD, interest: { total: 4, open: true, to_notify: 4, preferred_period: "Juin" } } });
    fireEvent.click(await screen.findByRole("checkbox", { name: /Prévenir les 4 personnes intéressées/ }));
    expect(screen.getByText("Période préférée des personnes intéressées : Juin")).toBeInTheDocument();
    fireEvent.change(screen.getByLabelText("Journée"), { target: { value: "2027-06-05" } });
    fireEvent.click(screen.getByRole("button", { name: "Créer l'activité" }));
    await waitFor(() => expect(writes[0]?.body).toMatchObject({ announce: false }));
  });
});

describe("Sorting the notebook", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("gathers duplicates after a confirmation", async () => {
    const { writes } = open("/academy/ideas/sorting");
    fireEvent.click((await screen.findAllByRole("button", { name: /Garder celle-ci/ }))[1]!);
    expect(writes).toHaveLength(0);
    fireEvent.click(within(screen.getByRole("dialog")).getByRole("button", { name: "Garder celle-ci" }));
    await waitFor(() => expect(writes).toEqual([{ method: "POST", url: "/academio/ideas/41/merge", body: { idea_ids: [40] } }]));
  });

  it("gives a theme in one tap, or sets the note aside", async () => {
    const { writes } = open("/academy/ideas/sorting");
    fireEvent.click(within(await screen.findByRole("group", { name: "Ranger « Balade du soir »" })).getByRole("button", { name: "Visites" }));
    expect(await screen.findByText("« Balade du soir » est rangée dans Visites.")).toBeInTheDocument();
    fireEvent.click(within(screen.getByRole("group", { name: "Ranger « Appeler la commune »" })).getByRole("button", { name: "Ce n'est pas une activité" }));
    await waitFor(() => expect(writes).toEqual([
      { method: "PATCH", url: "/academio/ideas/50", body: { theme: "visits" } },
      { method: "PATCH", url: "/academio/ideas/51", body: { stage: "set_aside" } },
    ]));
  });
});
