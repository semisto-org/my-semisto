import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { MissionCard, Mission, MissionsMember } from "../../api/memberMissions";
import { waitFocus } from "../../test/waitFor";
import { renderPage } from "../../test/hubSettings";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const card = (id: number, extra: Partial<MissionCard> = {}): MissionCard => ({
  id,
  title: `Mission ${id}`,
  category: { key: "nursery_school", label: "Pépinière-école" },
  status: { key: "open", label: "À pourvoir" },
  first_step: false,
  duration: "Rôle au long cours",
  location: "Sur place : Jardins d'ici",
  remote: false,
  places: "2 places",
  interested: "1 personne intéressée",
  cover: null,
  crest_url: null,
  ...extra,
});

const LIST: MissionsMember = {
  admin: false,
  q: "",
  category: null,
  categories: [
    { key: "experience", label: "Semisto Experience" },
    { key: "nursery_school", label: "Pépinière-école" },
  ],
  links: { journey: "/app/member/missions/journey", propose: "/app/member/missions/propose", positioning: "/app/member/missions/positioning", welcome: null, new: null },
  quest: {
    state: "en_cours",
    done: 1,
    total: 3,
    step: [
      { key: "profile", title: "Te présenter", help: "Quelques mots.", done: true, action: null },
      { key: "interest", title: "Lever la main", help: "Sur une mission.", done: false, action: { label: "Voir les missions", link: "#missions-open" } },
    ],
  },
  for_you: { complete: false, missions: [] },
  open: [card(1, { title: "Tenir la grainothèque", first_step: true })],
  filled: [card(2, { title: "Accueillir Semisto Experience", status: { key: "filled", label: "Pourvue" }, interested: null })],
  completed: [],
  archived: [],
  proposals: [{ id: 5, title: "Un atelier de greffe", by: "Proposée par Léa Martin", category: null, vote: { count: 2, label: "2 soutiens", voted: false, can_vote: true } }],
  week: {
    heroes_of_month: [{ hub_id: 1, title: "Hero du mois de novembre", open: false, vote_call: null, vote_href: null, winners: ["Noé Dubois"] }],
    challenge: { title: "Le défi de décembre", text: "12 h données sur 20 h.", percent: 60 },
    feed: [{ kind: "hero", before: "Noé rejoint ", mission: { id: 1, title: "Tenir la grainothèque" }, after: "", quote: null, date: "2 décembre 2026" }],
  },
};

const MISSION_VOTED = { id: 5, proposal: { by: "x", vote: { count: 3, label: "3 soutiens", voted: true, can_vote: true }, decision_note: null, can_decide: false } } as unknown as Mission;

function stub(data: (q: string, cat: string) => MissionsMember, { refusal: refusal = null as string | null } = {}) {
  const calls: { url: string; method: string }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      calls.push({ url, method });
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) {
        return ok({ me: { id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [] } });
      }
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.startsWith("/api/v1/my/missions?") || url === "/api/v1/my/missions") {
        if (refusal) return ok({ error: { code: refusal } }, refusal === "not_a_member" ? 403 : 422);
        const p = new URLSearchParams(url.split("?")[1] ?? "");
        return ok({ member_missions: data(p.get("q") ?? "", p.get("category") ?? "") });
      }
      if (url === "/api/v1/my/missions/5/vote" && method === "POST") return ok({ member_mission: MISSION_VOTED, notice: "Ton soutien est noté." });
      return ok({});
    }),
  );
  return { calls };
}

describe("Missions de l'Espace Membre", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la liste : quête, à pourvoir, la semaine, les idées, en cours ; chaque carte mène à sa mission", async () => {
    stub(() => LIST);
    renderPage("/member/missions");
    await waitFocus("heading", { level: 1, name: "Food Forest Heroes" });
    expect(screen.queryByText("Bénévolat")).toBeNull();
    expect(screen.queryByRole("navigation", { name: "Fil d'Ariane" })).not.toBeInTheDocument();
    const open = screen.getByTestId("missions-open");
    expect(within(open).getByRole("heading", { level: 2 })).toHaveTextContent("À pourvoir · 1");
    const link = within(open).getByRole("link", { name: "Tenir la grainothèque" });
    expect(link).toHaveAttribute("href", "/member/missions/1");
    expect(within(open).getByTestId("mission-first-step")).toHaveTextContent("Premier pas");
    expect(within(open).getByTestId("mission-card-interested")).toHaveTextContent("1 personne intéressée");
    expect(within(screen.getByTestId("missions-filled")).getByTestId("mission-status")).toHaveTextContent("Pourvue");
    expect(screen.queryByTestId("missions-archived")).toBeNull();
    expect(screen.queryByTestId("mission-new")).toBeNull();
    expect(screen.getByRole("link", { name: "Proposer une mission" })).toHaveAttribute("href", "/member/missions/propose");
    expect(within(screen.getByTestId("quest-step-interest")).getByRole("link", { name: "Voir les missions" })).toHaveAttribute("href", "#missions-open");
    expect(screen.getByTestId("positioning-invite")).toHaveTextContent("Trouve ta mission");
    expect(screen.getByTestId("hero-month-winner")).toHaveTextContent("Noé Dubois");
    expect(screen.getByRole("progressbar", { name: "Le défi de décembre" })).toHaveAttribute("aria-valuenow", "60");
    expect(within(screen.getByTestId("feed-item")).getByRole("link", { name: "Tenir la grainothèque" })).toHaveAttribute("href", "/member/missions/1");
  });

  it("le chantier et la recherche vivent dans l'adresse, relisent la liste et se redisent", async () => {
    const { calls } = stub((q, cat) => ({ ...LIST, q, category: cat || null, open: cat === "experience" ? [] : LIST.open }));
    const router = renderPage("/member/missions");
    await screen.findByTestId("missions-open");
    const filters = screen.getByRole("navigation", { name: "Filtrer par chantier" });
    expect(within(filters).getByRole("link", { name: "Tous les chantiers" })).toHaveAttribute("aria-current", "page");
    fireEvent.click(within(filters).getByRole("link", { name: "Semisto Experience" }));
    await waitFor(() => expect(router.state.location.search).toBe("?category=experience"));
    await waitFor(() => expect(screen.getByTestId("missions-empty")).toBeInTheDocument());
    expect(calls.map((c) => c.url)).toContain("/api/v1/my/missions?category=experience");
    await waitFor(() => expect(screen.getByTestId("missions-annonce")).toHaveTextContent("0 mission à pourvoir, Semisto Experience."));

    fireEvent.change(screen.getByRole("searchbox", { name: "Chercher une mission" }), { target: { value: "greffe" } });
    fireEvent.click(screen.getByRole("button", { name: "Chercher" }));
    await waitFor(() => expect(router.state.location.search).toBe("?q=greffe&category=experience"));
    // Le compte annoncé est celui de la nouvelle recherche, pas celui d'avant.
    await waitFor(() => expect(screen.getByTestId("missions-annonce")).toHaveTextContent("0 mission à pourvoir pour « greffe », Semisto Experience."));
    fireEvent.click(await screen.findByRole("button", { name: "Effacer" }));
    await waitFor(() => expect(router.state.location.search).toBe("?category=experience"));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("searchbox", { name: "Chercher une mission" })));
  });

  it("le « +1 » d'une idée est un bouton à bascule, et l'annonce le dit", async () => {
    const { calls } = stub(() => LIST);
    renderPage("/member/missions");
    const button = await screen.findByRole("button", { name: "Je soutiens « Un atelier de greffe », 2 soutiens" });
    expect(button).toHaveAttribute("aria-pressed", "false");
    fireEvent.click(button);
    await waitFor(() => expect(calls).toContainEqual({ url: "/api/v1/my/missions/5/vote", method: "POST" }));
    await waitFor(() => expect(screen.getByText("Ton soutien est noté.")).toBeInTheDocument());
  });

  it("sa propre idée : le compteur seul, sans bouton", async () => {
    stub(() => ({ ...LIST, proposals: [{ ...LIST.proposals[0]!, vote: { count: 2, label: "2 soutiens", voted: false, can_vote: false } }] }));
    renderPage("/member/missions");
    const idea = await screen.findByTestId("mission-proposal");
    expect(within(idea).queryByRole("button")).toBeNull();
    expect(within(idea).getByTestId("mission-votes")).toHaveTextContent("2 soutiens");
  });

  it("l'admin voit ses liens et les archivées", async () => {
    stub(() => ({ ...LIST, admin: true, links: { ...LIST.links, new: "/my/missions/new", welcome: "/app/member/missions/welcome" }, archived: [card(9, { title: "Ancienne", status: { key: "archived", label: "Archivée" } })] }));
    renderPage("/member/missions");
    expect(await screen.findByRole("link", { name: "Nouvelle mission" })).toHaveAttribute("href", "/member/missions/new");
    expect(screen.getByRole("link", { name: "Welcome Day" })).toHaveAttribute("href", "/member/missions/welcome");
    expect(within(screen.getByTestId("missions-archived")).getByRole("link", { name: "Ancienne" })).toBeInTheDocument();
  });

  it("hors de l'association : la page le dit et mène aux designs", async () => {
    stub(() => LIST, { refusal: "not_a_member" });
    renderPage("/member/missions");
    expect(await screen.findByTestId("missions-hors-asbl")).toHaveTextContent("réservées aux membres de l'association");
  });

  it("un échec se dit, et « Réessayer » reste là", async () => {
    stub(() => LIST, { refusal: "invalid" });
    renderPage("/member/missions");
    expect(await screen.findByRole("alert")).toHaveTextContent("Impossible de charger les missions.");
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { level: 1, name: "Food Forest Heroes" })));
    expect(within(screen.getByRole("alert")).queryByRole("button")).toBeNull();
    expect(screen.getByRole("button", { name: "Réessayer" })).toBeInTheDocument();
  });
});
