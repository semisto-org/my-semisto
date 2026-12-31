import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { HeroOfTheMonth, WelcomeDayQuest } from "../../api/heroAndWelcome";
import { waitFocus } from "../../test/waitFor";
import { renderPage } from "../../test/hubSettings";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

// Personnes fictives.
const person = (id: number, name: string) => ({ id, name, initials: name.split(" ").map((m) => m[0]).join(""), avatar_url: null });

const HERO: HeroOfTheMonth = {
  hub: { id: 1, name: "Semisto Wallonie" },
  hubs: [{ id: 1, name: "Semisto Wallonie" }, { id: 2, name: "Semisto Catalunya" }],
  title: "Hero du mois de novembre",
  intro: "Du 1er au 7, chaque membre vote pour une personne qui a semé le mois écoulé.",
  open: true,
  can_vote: true,
  rules: "Tu peux changer ta voix jusqu'au 7. Personne ne voit pour qui tu as voté.",
  no_candidates: null,
  candidates: [
    { ...person(11, "Noé Dubois"), you: false, voted: false },
    { ...person(12, "Léa Martin"), you: true, voted: false },
    { ...person(13, "Inès Bernard"), you: false, voted: false },
  ],
  winners: [],
  winner_hint: "Élu·e par les membres. Merci !",
  no_winner: "Pas de Hero du mois cette fois-ci.",
  next_vote: "Prochain vote du 1er au 7 du mois prochain.",
};

const QUEST: WelcomeDayQuest = {
  q: "",
  title: "Welcome Day : la quête de Semeur",
  intro: "Les trois pas de chaque membre.",
  search: "Chercher un membre",
  met_button: "A rencontré l'équipe",
  badge_name: "Semeur",
  members: [
    {
      ...person(21, "Tom Dupont"), complete: false, can_meet: true,
      steps: [{ key: "profile", label: "Présenté·e", done: true }, { key: "interest", label: "Main levée", done: true }, { key: "met", label: "Rencontré·e", done: false }],
    },
    {
      ...person(22, "Zoé Leroy"), complete: true, can_meet: false,
      steps: [{ key: "profile", label: "Présenté·e", done: true }, { key: "interest", label: "Main levée", done: true }, { key: "met", label: "Rencontré·e", done: true }],
    },
  ],
};

type Answer = { status: number; body: unknown };

function stub({ hero = HERO, quest = QUEST, refusal: refusal = null as Answer | null, vote = null as Answer | null, clocking: clocking = null as Answer | null } = {}) {
  const calls: { url: string; method: string; body?: unknown }[] = [];
  // Le serveur se souvient : une relecture après le vote rend la voix et la rencontre.
  let hero_ = hero;
  let quest_ = quest;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      calls.push({ url, method, body: init.body ? JSON.parse(String(init.body)) : undefined });
      const rep = (r: Answer) => Promise.resolve(new Response(JSON.stringify(r.body), { status: r.status }));
      if (url.endsWith("/me")) {
        return rep({ status: 200, body: { me: { id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [] } } });
      }
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (refusal && url.includes("/my/missions/")) return rep(refusal);
      if (url.includes("/my/missions/hero-month") && method === "POST") {
        if (vote) return rep(vote);
        const body = JSON.parse(String(init.body)) as { candidate_id: number };
        hero_ = { ...hero, candidates: hero.candidates.map((c) => ({ ...c, voted: c.id === body.candidate_id })) };
        return rep({ status: 200, body: { hero_month: hero_, notice: "Ta voix va à Noé Dubois. Tu peux en changer jusqu'au 7." } });
      }
      if (url.includes("/my/missions/hero-month")) return rep({ status: 200, body: { hero_month: hero_ } });
      if (/\/my\/missions\/welcome\/\d+\/met/.test(url) && method === "POST") {
        if (clocking) return rep(clocking);
        quest_ = { ...quest, members: quest.members.map((m) => (m.id === 21 ? { ...m, complete: true, can_meet: false, steps: m.steps.map((s) => ({ ...s, done: true })) } : m)) };
        return rep({ status: 200, body: { welcome_day: quest_, notice: "C'est noté : Tom Dupont gagne le badge Semeur !" } });
      }
      if (url.includes("/my/missions/welcome")) return rep({ status: 200, body: { welcome_day: quest_ } });
      return rep({ status: 200, body: {} });
    }),
  );
  return { calls };
}

describe("Le Hero du mois", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("ouvert : les candidats, les règles ; pas de bouton pour soi ; voter dit la phrase et rend le focus à « Ta voix »", async () => {
    const { calls } = stub();
    renderPage("/member/missions/hero-month?hub_id=1");
    await waitFocus("heading", { level: 1, name: "Hero du mois de novembre" });
    const rows = screen.getAllByTestId("hero-month-candidate");
    expect(rows).toHaveLength(3);
    expect(within(rows[1]!).getByText(/C'est toi/)).toBeInTheDocument();
    expect(within(rows[1]!).queryByRole("button")).toBeNull();
    expect(screen.getByText(/Personne ne voit pour qui tu as voté/)).toBeInTheDocument();
    expect(screen.getByRole("navigation", { name: "Choisir le hub" })).toBeInTheDocument();
    expect(calls.some((c) => c.url.includes("/api/v1/my/missions/hero-month?hub_id=1"))).toBe(true);

    fireEvent.click(screen.getByRole("button", { name: "Voter pour Noé Dubois" }));
    await waitFor(() => expect(screen.getByTestId("hero-month-my-vote")).toHaveTextContent("Ta voix"));
    expect(calls.find((c) => c.method === "POST")!.body).toEqual({ hub_id: 1, candidate_id: 11 });
    await waitFor(() => expect(screen.getByTestId("hero-month-message")).toHaveTextContent("Ta voix va à Noé Dubois"));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByTestId("hero-month-my-vote")));
  });

  it("voix donnée à Inès, voter pour Noé : le focus va sur « Ta voix » de la ligne de Noé", async () => {
    stub({ hero: { ...HERO, candidates: HERO.candidates.map((c) => ({ ...c, voted: c.id === 13 })) } });
    renderPage("/member/missions/hero-month?hub_id=1");
    await waitFocus("heading", { level: 1, name: "Hero du mois de novembre" });
    const rows = screen.getAllByTestId("hero-month-candidate");
    expect(within(rows[2]!).getByTestId("hero-month-my-vote")).toBeInTheDocument();
    fireEvent.click(within(rows[0]!).getByRole("button", { name: "Voter pour Noé Dubois" }));
    await waitFor(() => expect(within(screen.getAllByTestId("hero-month-candidate")[0]!).getByTestId("hero-month-my-vote")).toBeInTheDocument());
    await waitFor(() => expect(document.activeElement).toBe(within(screen.getAllByTestId("hero-month-candidate")[0]!).getByTestId("hero-month-my-vote")));
    expect(document.activeElement).not.toBe(document.body);
  });

  it("un refus du serveur se dit et le focus reste sur le bouton", async () => {
    stub({ vote: { status: 422, body: { error: { code: "vote_closed", message: "Le vote n'est ouvert que du 1er au 7, pour une personne qui a semé le mois écoulé." } } } });
    renderPage("/member/missions/hero-month?hub_id=1");
    const button = await screen.findByRole("button", { name: "Voter pour Noé Dubois" });
    fireEvent.click(button);
    expect(await screen.findByTestId("hero-month-alerte")).toHaveTextContent("Le vote n'est ouvert que du 1er au 7");
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Voter pour Noé Dubois" })));
  });

  it("en prise d'identité : on lit, sans bouton de vote", async () => {
    stub({ hero: { ...HERO, can_vote: false } });
    renderPage("/member/missions/hero-month?hub_id=1");
    await screen.findByTestId("hero-month-candidates");
    expect(screen.queryByRole("button", { name: /Voter pour/ })).toBeNull();
    expect(screen.getByTestId("hero-month-lecture-seule")).toBeInTheDocument();
  });

  it("dès le 8 : le résultat ; sans candidat : la phrase de la v1", async () => {
    stub({ hero: { ...HERO, open: false, can_vote: false, candidates: [], winners: ["Noé Dubois"] } });
    renderPage("/member/missions/hero-month?hub_id=1");
    expect(await screen.findByTestId("hero-month-winner")).toHaveTextContent("Noé Dubois");
    expect(screen.getByText("Prochain vote du 1er au 7 du mois prochain.")).toBeInTheDocument();
    cleanup();
    vi.unstubAllGlobals();

    stub({ hero: { ...HERO, candidates: [], no_candidates: "Personne n'a semé le mois dernier : pas de vote ce mois-ci." } });
    renderPage("/member/missions/hero-month?hub_id=1");
    expect(await screen.findByTestId("hero-month-no-candidates")).toHaveTextContent("pas de vote ce mois-ci");
  });

  it("hors de l'association : la page le dit", async () => {
    stub({ refusal: { status: 403, body: { error: { code: "not_a_member" } } } });
    renderPage("/member/missions/hero-month");
    expect(await screen.findByTestId("missions-hors-asbl")).toBeInTheDocument();
  });
});

describe("Welcome Day : la quête de Semeur", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("les trois pas de chacun ; « A rencontré l'équipe » seulement pour qui n'a pas fini ; le badge pour qui a fini", async () => {
    stub();
    renderPage("/member/missions/welcome");
    await waitFocus("heading", { level: 1, name: "Welcome Day : la quête de Semeur" });
    const rows = screen.getAllByTestId("quest-member");
    expect(within(rows[0]!).getByRole("button", { name: "A rencontré l'équipe : Tom Dupont" })).toBeInTheDocument();
    expect(within(rows[0]!).getByTestId("quest-step-met")).toHaveTextContent("pas encore");
    expect(within(rows[1]!).queryByRole("button")).toBeNull();
    expect(within(rows[1]!).getByTestId("quest-badge")).toHaveTextContent("Semeur");
  });

  it("pointer la rencontre : la phrase de la v1, la ligne se met à jour, le focus ne se perd pas", async () => {
    const { calls } = stub();
    renderPage("/member/missions/welcome");
    fireEvent.click(await screen.findByRole("button", { name: "A rencontré l'équipe : Tom Dupont" }));
    await waitFor(() => expect(screen.getByTestId("welcome-day-message")).toHaveTextContent("Tom Dupont gagne le badge Semeur"));
    expect(calls.some((c) => c.method === "POST" && c.url.endsWith("/my/missions/welcome/21/met"))).toBe(true);
    expect(screen.queryByRole("button", { name: /A rencontré l'équipe/ })).toBeNull();
    await waitFor(() => expect(document.activeElement).not.toBe(document.body));
    expect(document.activeElement).toHaveTextContent("Tom Dupont");
  });

  it("la recherche vit dans l'adresse et part à l'API", async () => {
    const { calls } = stub();
    const router = renderPage("/member/missions/welcome");
    const field = await screen.findByRole("searchbox", { name: "Chercher un membre" });
    fireEvent.change(field, { target: { value: "tom" } });
    fireEvent.click(screen.getByRole("button", { name: "Chercher" }));
    await waitFor(() => expect(router.state.location.search).toBe("?q=tom"));
    await waitFor(() => expect(calls.some((c) => c.url.endsWith("/my/missions/welcome?q=tom"))).toBe(true));
  });

  it("un membre qui n'est pas admin : page introuvable", async () => {
    stub({ refusal: { status: 404, body: { error: { code: "not_found" } } } });
    renderPage("/member/missions/welcome");
    expect(await screen.findByRole("heading", { name: "Page introuvable" })).toBeInTheDocument();
  });

  it("un refus au pointage se dit", async () => {
    stub({ clocking: { status: 403, body: { error: { code: "impersonation_refused", message: "Tu ne peux pas agir au nom de quelqu'un d'autre." } } } });
    renderPage("/member/missions/welcome");
    fireEvent.click(await screen.findByRole("button", { name: "A rencontré l'équipe : Tom Dupont" }));
    expect(await screen.findByTestId("welcome-day-alerte")).toHaveTextContent("Tu ne peux pas agir au nom de quelqu'un d'autre.");
  });
});
