import { QueryClientProvider } from "@tanstack/react-query";
import { fireEvent, render, screen, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import type { Home } from "../api/home";
import type { AccueilDesProjets, MesProjets } from "../api/myProjects";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
    espace_membre: true,
  },
};

// Minimal /my/projects payload so Accueil can read `accueil.actifs` without a 404.
function mesProjetsStub(home: Home, actifs: AccueilDesProjets["actifs"] = []): MesProjets {
  return {
    vue: "miens",
    hubs: home.hubs,
    types: [],
    dossiers: [],
    projets: [],
    accueil: { qg: [], mis_en_avant: [], actifs, modeles: [], recents: [] },
  };
}

const VIDE: Home = { date: "2026-11-30", hubs: [{ id: 1, name: "Semisto Wallonie" }], invitation_annuaire: null, vers_designs: null, agir: null, semaine: null, projets: null, hub: null, toi: null, feedback: null };

const PLEIN: Home = {
  date: "2026-11-30",
  hubs: [{ id: 1, name: "Semisto Wallonie" }, { id: 2, name: "Semisto Catalunya" }],
  invitation_annuaire: null,
  vers_designs: null,
  agir: {
    messages_non_lus: 3,
    messages_directs: 1,
    taches_du_jour: [
      { id: 11, title: "Confirmer les outils", type: "Todo", due_on: "2026-11-29", project: "Chantier participatif", project_id: 5, hub_id: 1, prioritaire: false },
      { id: 12, title: "Relire l'article", type: "Todo", due_on: "2026-11-30", project: "Newsletter", project_id: 6, hub_id: 2, prioritaire: false },
      { id: 13, title: "Appeler la pépinière", type: "Todo", due_on: null, project: null, project_id: null, hub_id: 1, prioritaire: true },
    ],
    taches_pour_aujourdhui: 2,
    taches_en_retard: 1,
    taches_ouvertes: 40,
    autres_taches: 37,
    mentions: [{ id: 7, actor: "Romane Collin", recording_id: 99, title: "Remorque", created_at: "2026-11-30T09:42:00Z", hub_id: 1 }],
    mentions_non_lues: 1,
  },
  semaine: [
    { id: 21, title: "Réunion des bénévoles", starts_at: "2026-12-02T17:00:00Z", ends_at: null, all_day: false, cancelled: false, location: "Les 4 Sources", project: null, project_id: null, hub_id: 1, video_url: null, duration_minutes: null, registered: false },
  ],
  projets: { a_bouge: [{ id: 5, name: "Chantier participatif", hub_id: 1, evenements: 4, dernier: "2026-11-30T08:00:00Z", detail: [] }], total: 3 },
  hub: {
    news: { recording_id: 50, titre: "Nouvelles de novembre", auteur: "Hector Fictif", publie_le: "2026-11-27T10:00:00Z", hub_id: 1 },
    welcome: null,
    thanks: null,
    playbook: null,
    upcoming: null,
    admins: null,
  },
  toi: {
    semos: { state: "wallet", balance_cents: 2750, month_gain_cents: 300, month_gain_reason: "Mission · Chantier de Rhisnes" },
    notebooks: [{ id: 3, title: "Une haie nourricière", authors: "Par Noé Fictif", cover: null, url: "/app/member/notebooks/3" }],
    next_activity: null,
    marketplace_new: null,
    herbarium: { lived: 3 },
  },
  feedback: null,
};

const NOW = new Date("2026-11-30T11:15:00Z");
const VISIO: Home["semaine"] = [
  { id: 31, title: "Les midis de Semisto", starts_at: "2026-11-30T11:30:00Z", ends_at: "2026-11-30T12:15:00Z", all_day: false, cancelled: false, location: null, project: null, project_id: null, hub_id: 1, video_url: "https://meet.google.com/abc-defg-hij", duration_minutes: 45, registered: false },
  { id: 32, title: "Chantier participatif", starts_at: "2026-12-05T08:00:00Z", ends_at: "2026-12-05T12:00:00Z", all_day: false, cancelled: false, location: "Beauvechain", project: null, project_id: null, hub_id: 1, video_url: null, duration_minutes: 240, registered: true },
  { id: 33, title: "Visio de jeudi", starts_at: "2026-12-03T11:30:00Z", ends_at: null, all_day: false, cancelled: false, location: null, project: null, project_id: null, hub_id: 1, video_url: "https://meet.google.com/xyz-abcd-efg", duration_minutes: null, registered: false },
];

function stub(home: Home, actifs: AccueilDesProjets["actifs"] = []) {
  const projets = mesProjetsStub(home, actifs);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      if (url.endsWith("/home")) return Promise.resolve(new Response(JSON.stringify({ home }), { status: 200 }));
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      if (url.includes("/my/projects")) return Promise.resolve(new Response(JSON.stringify({ my_projects: projets }), { status: 200 }));
      return Promise.resolve(new Response(JSON.stringify({ error: { code: "not_found" } }), { status: 404 }));
    }),
  );
}

function renderAccueil() {
  const router = createMemoryRouter(routes, { initialEntries: ["/"] });
  return render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

afterEach(() => {
  vi.unstubAllGlobals();
  vi.useRealTimers();
});

// Only Date is faked: React Query and the router keep their real timers.
const figerLHeure = (at: Date) => vi.useFakeTimers({ now: at, toFake: ["Date"] });

describe("Accueil", () => {
  it("la fête d'arrivée piège Tab, puis « Commencer » rend le focus au titre « Bonjour Léa »", async () => {
    stub(VIDE);
    const router = createMemoryRouter(routes, { initialEntries: [{ pathname: "/", state: { fete: true } }] });
    render(
      <QueryClientProvider client={makeQueryClient()}>
        <RouterProvider router={router} />
      </QueryClientProvider>,
    );
    const titre = await screen.findByRole("heading", { level: 1, name: "Bonjour Léa" });
    const bouton = await screen.findByTestId("bienvenue-fete-fermer");
    expect(bouton.closest("[role=dialog]")?.parentElement?.parentElement).toBe(document.body);
    expect(bouton).toHaveFocus();
    // Un seul élément focusable : Tab et Maj+Tab restent sur lui.
    fireEvent.keyDown(bouton, { key: "Tab" });
    expect(bouton).toHaveFocus();
    fireEvent.keyDown(bouton, { key: "Tab", shiftKey: true });
    expect(bouton).toHaveFocus();
    fireEvent.click(bouton);
    expect(screen.queryByRole("dialog")).toBeNull();
    expect(titre).toHaveFocus();
    expect(router.state.location.state).toBeNull();
  });

  it("salue par le prénom, sans la date du jour", async () => {
    stub(VIDE);
    renderAccueil();
    expect(await screen.findByRole("heading", { level: 1, name: "Bonjour Léa" })).toBeInTheDocument();
    expect(screen.queryByText("lundi 30 novembre")).not.toBeInTheDocument();
  });

  it("n'affiche pas un bloc vide, et dit « rien d'urgent » quand il n'y a rien à faire", async () => {
    stub(VIDE);
    renderAccueil();
    expect(await screen.findByText(/Rien d'urgent/)).toBeInTheDocument();
    for (const titre of ["Agenda", "Ce qui a bougé", "La vie du hub", "Ton espace"]) {
      expect(screen.queryByRole("heading", { name: titre })).not.toBeInTheDocument();
    }
  });

  it("montre les blocs dans l'ordre agir, semaine, hub", async () => {
    stub(PLEIN);
    renderAccueil();
    const agir = await screen.findByRole("region", { name: "Ce qui t'attend" });
    expect(within(agir).queryByRole("heading")).not.toBeInTheDocument();
    const titres = screen.getAllByRole("heading", { level: 2 });
    expect(titres.map((h) => h.textContent)).toEqual(["Agenda", "La vie du hub"]);
    expect(agir.compareDocumentPosition(titres[0]!) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    expect(screen.getByText((_, el) => el?.tagName === "P" && el.textContent === "1 · Ta semaine")).toBeInTheDocument();
    expect(screen.queryByRole("heading", { name: "Ce qui a bougé" })).not.toBeInTheDocument();
    expect(screen.queryByRole("heading", { name: "Ton espace" })).not.toBeInTheDocument();
    expect(screen.getByTestId("accueil-semos")).toBeInTheDocument();
    expect(screen.getByTestId("accueil-carnets")).toBeInTheDocument();
  });

  it("montre les personnes actives des dernières 24 h en haut à droite, à côté du titre", async () => {
    stub(PLEIN, [{ hub_id: 1, total: 14, personnes: [{ id: 2, name: "Julie Dupont" }, { id: 3, name: "Tom Lambert" }] }]);
    renderAccueil();
    const actifs = await screen.findByTestId("home-active-people");
    expect(actifs).toHaveTextContent("14 personnes actives ces dernières 24 h (Semisto Wallonie)");
    const titre = screen.getByRole("heading", { level: 1, name: "Bonjour Léa" });
    const agir = screen.getByRole("region", { name: "Ce qui t'attend" });
    expect(titre.compareDocumentPosition(actifs) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    expect(actifs.compareDocumentPosition(agir) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
  });

  it("ne montre pas les personnes actives quand personne n'a bougé", async () => {
    stub(PLEIN, []);
    renderAccueil();
    await screen.findByRole("region", { name: "Ce qui t'attend" });
    expect(screen.queryByTestId("home-active-people")).not.toBeInTheDocument();
  });

  it("sans la semaine, aucun sourcil numéroté, et pas la carte projets", async () => {
    stub({ ...PLEIN, semaine: null });
    renderAccueil();
    await screen.findByRole("region", { name: "Ce qui t'attend" });
    expect(screen.queryByRole("heading", { name: "Ce qui t'attend" })).not.toBeInTheDocument();
    // Mes Semos / Carnets are sibling cards without a numbered surtitre.
    expect(screen.queryByRole("heading", { name: "Ce qui a bougé" })).not.toBeInTheDocument();
    expect(screen.queryByText((_, el) => el?.tagName === "P" && (el.textContent ?? "").includes("Tes projets"))).not.toBeInTheDocument();
    expect(screen.queryByText((_, el) => el?.tagName === "P" && (el.textContent ?? "").includes("Toi chez Semisto"))).not.toBeInTheDocument();
    expect(screen.queryByText((_, el) => el?.tagName === "P" && (el.textContent ?? "").includes("· Agir"))).not.toBeInTheDocument();
    expect(screen.queryByText(/· Ta semaine/)).not.toBeInTheDocument();
    expect(screen.queryByText(/· S'informer/)).not.toBeInTheDocument();
    expect(screen.getByRole("heading", { level: 2, name: "La vie du hub" })).toBeInTheDocument();
  });

  it("ta journée : tuiles, tâches avec échéance, et le reste compté vers Mes tâches", async () => {
    stub(PLEIN);
    renderAccueil();
    const agir = await screen.findByRole("region", { name: "Ce qui t'attend" });
    expect(within(agir).getByRole("link", { name: /3 messages non lus dont 1 message direct/ })).toHaveAttribute("href", "/messaging");
    expect(within(agir).getByRole("link", { name: /2 tâches pour aujourd'hui 1 en retard/ })).toHaveAttribute("href", "/my/tasks");
    const tache = within(agir).getByRole("link", { name: /Confirmer les outils/ });
    expect(tache).toHaveAttribute("href", "/open/recording/11");
    expect(tache).toHaveTextContent("En retard : Hier");
    expect(within(agir).getByRole("link", { name: /Appeler la pépinière/ })).toHaveTextContent("À suivre");
    expect(within(agir).getByText(/Et 37 autres tâches ouvertes/)).toBeInTheDocument();
  });

  it("plusieurs hubs : chaque ligne nomme le sien", async () => {
    stub(PLEIN);
    renderAccueil();
    const ligne = await screen.findByRole("link", { name: /Relire l'article/ });
    expect(ligne).toHaveTextContent("Semisto Catalunya");
  });

  it("un seul hub : aucune étiquette de hub", async () => {
    stub({ ...PLEIN, hubs: [{ id: 1, name: "Semisto Wallonie" }] });
    renderAccueil();
    const ligne = await screen.findByRole("link", { name: /Relire l'article/ });
    expect(ligne).not.toHaveTextContent("Semisto");
  });

  it("les liens vers la v1 passent par la porte qui pose le bon hub", async () => {
    stub(PLEIN);
    renderAccueil();
    expect(await screen.findByRole("link", { name: /Réunion des bénévoles/ })).toHaveAttribute("href", "/open/recording/21");
    expect(screen.getByRole("link", { name: "Lire la suite : Nouvelles de novembre" })).toHaveAttribute("href", "/news/50");
    expect(screen.getByRole("link", { name: /Romane Collin t'a mentionné/ })).toHaveAttribute("href", "/open/notification/7");
    expect(screen.getByRole("link", { name: /Mon herbier.*3 activités vécues/ })).toHaveAttribute("href", "/member/herbarium");
    expect(screen.getByRole("link", { name: "Découvre les missions bénévoles" })).toHaveAttribute("href", "/member/missions");
  });

  it("Mes Semos et Nouveaux Carnets en cartes sœurs, sans Ton espace, plus le lien missions", async () => {
    stub(PLEIN);
    renderAccueil();
    expect(screen.queryByRole("heading", { name: "Ton espace" })).not.toBeInTheDocument();
    expect(screen.queryByText((_, el) => el?.tagName === "P" && (el.textContent ?? "").includes("Toi chez Semisto"))).not.toBeInTheDocument();
    const semos = await screen.findByTestId("accueil-semos");
    expect(semos.textContent).toContain("27,5 Semos");
    expect(within(semos).getByText("+3 ce mois-ci, dernier gain : Mission · Chantier de Rhisnes")).toBeTruthy();
    expect(within(semos).getByRole("link", { name: "Dépenser mes Semos" })).toHaveAttribute("href", "/marketplace?filter=semisto");
    const carnets = screen.getByTestId("accueil-carnets");
    expect(within(carnets).getByRole("heading", { level: 3, name: "Nouveaux Carnets" })).toBeTruthy();
    expect(within(carnets).getByRole("link", { name: /Une haie nourricière/ })).toHaveAttribute("href", "/member/notebooks/3");
    expect(within(carnets).getByRole("link", { name: "Tous les Carnets" })).toHaveAttribute("href", "/member/notebooks");
    expect(screen.getByRole("link", { name: "Découvre les missions bénévoles" })).toHaveAttribute("href", "/member/missions");
  });

  it("montre l'invitation à l'annuaire quand l'accueil la demande", async () => {
    stub({ ...PLEIN, invitation_annuaire: true });
    renderAccueil();
    expect(await screen.findByTestId("directory-invite")).toBeInTheDocument();
  });

  it("un événement annulé reste visible, barré et nommé annulé", async () => {
    stub({ ...PLEIN, semaine: [{ ...PLEIN.semaine![0]!, cancelled: true }] });
    renderAccueil();
    expect(await screen.findByRole("link", { name: /Annulé : Réunion des bénévoles/ })).toBeInTheDocument();
  });

  it("dit quand l'accueil ne charge pas", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string) =>
        Promise.resolve(url.endsWith("/home") ? new Response(JSON.stringify({ error: { code: "forbidden" } }), { status: 403 }) : new Response(JSON.stringify(ME), { status: 200 })),
      ),
    );
    renderAccueil();
    expect(await screen.findByRole("alert")).toHaveTextContent("Impossible de charger ton accueil");
    expect(screen.getByRole("button", { name: "Réessayer" })).toBeInTheDocument();
  });
  it("ta semaine : « Visio · 45 min », « Rejoindre » within the hour, « tu es inscrit·e »", async () => {
    figerLHeure(NOW);
    stub({ ...PLEIN, semaine: VISIO });
    renderAccueil();
    const semaine = (await screen.findByRole("heading", { name: "Agenda" })).closest("section")!;
    expect(within(semaine).getByRole("link", { name: /^Auj.*Les midis de Semisto/ })).toHaveTextContent("Visio · 45 min");
    const rejoindre = within(semaine).getByRole("link", { name: "Rejoindre la visio « Les midis de Semisto »" });
    expect(rejoindre).toHaveAttribute("href", "https://meet.google.com/abc-defg-hij");
    expect(rejoindre).toHaveAttribute("target", "_blank");
    expect(within(semaine).getByRole("link", { name: /^(?!Rejoindre).*Chantier participatif/ })).toHaveTextContent("Beauvechain · tu es inscrit·e");
    // Another day: the video link waits for its day.
    expect(within(semaine).getByRole("link", { name: /^(?!Rejoindre).*Visio de jeudi/ })).toHaveTextContent("Visio");
    expect(within(semaine).queryByRole("link", { name: /Rejoindre la visio « Visio de jeudi »/ })).not.toBeInTheDocument();
  });

  it("ta semaine : no « Rejoindre » more than an hour before", async () => {
    figerLHeure(new Date("2026-11-30T08:00:00Z"));
    stub({ ...PLEIN, semaine: VISIO });
    renderAccueil();
    await screen.findByRole("heading", { name: "Agenda" });
    expect(screen.queryByRole("link", { name: /Rejoindre la visio/ })).not.toBeInTheDocument();
  });

  it("maintenant : the event under way opens the page, with « Rejoindre »", async () => {
    figerLHeure(new Date("2026-11-30T11:45:00Z"));
    stub({ ...PLEIN, semaine: VISIO });
    renderAccueil();
    const maintenant = await screen.findByRole("region", { name: "Maintenant" });
    expect(maintenant).toHaveTextContent(/Maintenant · jusqu'à 13:15/);
    expect(within(maintenant).getByRole("link", { name: "Rejoindre la visio « Les midis de Semisto »" })).toBeInTheDocument();
  });

  it("maintenant : absent when nothing is under way", async () => {
    figerLHeure(NOW);
    stub({ ...PLEIN, semaine: VISIO });
    renderAccueil();
    await screen.findByRole("heading", { name: "Agenda" });
    expect(screen.queryByRole("region", { name: "Maintenant" })).not.toBeInTheDocument();
  });

  it("la vie du hub : nouveaux membres (comme la page hub) et merci", async () => {
    stub({
      ...PLEIN,
      hub: {
        news: null,
        welcome: [
          { id: 1, name: "Ondine Fictive", role: "Membre", commune: "Yvoir", hub_id: 1 },
          { id: 2, name: "Basile Fictif", role: "Membre", commune: null, hub_id: 1 },
        ],
        thanks: { note: "Merci pour l'accueil de samedi.", from: "Gaspard", mission_id: 8, at: "2026-11-29T10:00:00Z", hub_id: 1 },
        playbook: { recording_id: 70, title: "Accueillir un nouveau bénévole", hub_id: 1 },
        upcoming: null,
        admins: null,
      },
    });
    renderAccueil();
    await screen.findByRole("heading", { name: "La vie du hub" });
    expect(screen.queryByRole("link", { name: /Lire la suite/ })).not.toBeInTheDocument();
    const welcome = screen.getByTestId("accueil-hub-welcome");
    expect(within(welcome).getByRole("link", { name: /Ondine Fictive/ })).toHaveAttribute("href", "/member/directory/1");
    expect(welcome).toHaveTextContent("Membre, Yvoir");
    expect(screen.getByRole("link", { name: "Annuaire" })).toHaveAttribute("href", "/member/directory");
    const merci = screen.getByRole("heading", { level: 3, name: "Un merci pour toi" }).closest("section")!;
    expect(merci).toHaveTextContent("« Merci pour l'accueil de samedi. »");
    expect(merci).toHaveTextContent("De Gaspard");
  });

  it("la vie du hub : un seul nouveau membre, sans cartes vides", async () => {
    stub({
      ...PLEIN,
      hub: { ...PLEIN.hub!, welcome: [{ id: 1, name: "Ondine Fictive", role: "Membre", commune: null, hub_id: 1 }], thanks: null },
    });
    renderAccueil();
    expect(await screen.findByRole("link", { name: /Ondine Fictive/ })).toBeInTheDocument();
    expect(screen.queryByRole("heading", { name: "Un merci pour toi" })).not.toBeInTheDocument();
  });

  it("admins du hub en pied de page, sans carte Agenda en double ni La vie du hub vide", async () => {
    stub({
      ...PLEIN,
      hub: {
        news: null,
        welcome: null,
        thanks: null,
        playbook: null,
        upcoming: [
          {
            id: 40,
            title: "Taille des fruitiers",
            starts_at: "2026-12-05T10:00:00Z",
            all_day: false,
            pole: { key: "academy", label: "Academy" },
            openable: true,
            website_url: null,
            hub_id: 1,
          },
        ],
        admins: [
          {
            hub_id: 1,
            name: "Semisto Wallonie",
            people: [
              { id: 1, name: "Léa Martin", me: true },
              { id: 2, name: "Hector Fictif", me: false },
            ],
          },
        ],
      },
    });
    renderAccueil();
    const admins = await screen.findByTestId("accueil-hub-admins-1");
    expect(screen.queryByRole("heading", { name: "La vie du hub" })).not.toBeInTheDocument();
    expect(screen.queryByRole("heading", { name: "Bientôt au hub" })).not.toBeInTheDocument();
    expect(screen.queryByTestId("accueil-hub-upcoming")).not.toBeInTheDocument();
    expect(admins).toHaveTextContent("Hector Fictif");
    expect(admins).toHaveTextContent("(toi)");
    expect(screen.getByRole("button", { name: "Écris-leur dans la Messagerie." })).toBeInTheDocument();
    expect(admins.closest("footer")).toBeTruthy();
    const missions = screen.getByTestId("accueil-missions");
    expect(missions.compareDocumentPosition(admins) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
  });

  it("prochaine activité et marketplace sans carte Ton espace, Semos/Carnets absents", async () => {
    stub({
      ...PLEIN,
      toi: {
        semos: null,
        notebooks: null,
        next_activity: { id: 9, name: "Greffe en fente", day: "2027-01-09" },
        marketplace_new: 2,
        herbarium: null,
      },
    });
    renderAccueil();
    expect(await screen.findByRole("link", { name: /Prochaine activité.*Greffe en fente · sam\. 9 janv\./ })).toHaveAttribute("href", "/member/activities/9");
    expect(screen.queryByRole("heading", { name: "Ton espace" })).not.toBeInTheDocument();
    expect(screen.getByRole("link", { name: /Marketplace.*2 nouvelles annonces/ })).toHaveAttribute("href", "/marketplace");
    expect(screen.queryByTestId("accueil-semos")).not.toBeInTheDocument();
    expect(screen.queryByTestId("accueil-carnets")).not.toBeInTheDocument();
  });

  it("écris-nous : opens the direct conversation with the feedback recipient", async () => {
    const appels: string[] = [];
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string, init?: RequestInit) => {
        appels.push(`${init?.method ?? "GET"} ${url}`);
        if (url.endsWith("/my/messaging/pings")) return Promise.resolve(new Response(JSON.stringify({ conversation: { lieu: "direct", id: 44 } }), { status: 201 }));
        if (url.endsWith("/home")) return Promise.resolve(new Response(JSON.stringify({ home: { ...PLEIN, feedback: { user_id: 3, hub_id: 1 } } }), { status: 200 }));
        if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
        return Promise.resolve(new Response(JSON.stringify({ error: { code: "not_found" } }), { status: 404 }));
      }),
    );
    const router = createMemoryRouter(routes, { initialEntries: ["/"] });
    render(
      <QueryClientProvider client={makeQueryClient()}>
        <RouterProvider router={router} />
      </QueryClientProvider>,
    );
    fireEvent.click(await screen.findByRole("button", { name: "Écris-nous." }));
    await vi.waitFor(() => expect(router.state.location.pathname).toMatch(/messaging/));
    expect(appels).toContain("POST /api/v1/my/messaging/pings");
  });

  it("écris-nous : absent without a recipient", async () => {
    stub(PLEIN);
    renderAccueil();
    await screen.findByRole("region", { name: "Ce qui t'attend" });
    expect(screen.queryByRole("button", { name: "Écris-nous." })).not.toBeInTheDocument();
  });
});

describe("Accueil : « Cette semaine chez Semisto » en grille horaire (à partir de md)", () => {
  const AGENDA = {
    debut: "2026-11-30", fin: "2026-12-06", scope: "tout", show: "events", date: "2026-11-30", personne_id: null, q: null, favoris: false,
    hubs: [{ id: 1, name: "Semisto Wallonie" }],
    poles: [{ key: "transversal", label: "Transversal", color: "#5b5781" }],
    evenements: [
      {
        id: 41, title: "Conseil d'administration", starts_at: "2026-12-01T09:00:00Z", ends_at: "2026-12-01T11:00:00Z", all_day: false, location: "Les 4 Sources",
        cancelled: false, project: null, project_id: null, archived: false, hub_id: 1, pole: "transversal",
        organizers: ["Julie Collin"], participants: 4, people_count: 5, mine: false, organizes: false, openable: true, website_url: null, en_cours: false,
      },
    ],
    taches: [], conges: [], anniversaires: [], total: 1,
    a_venir: { cette_semaine: [], semaine_prochaine: [], plus_tard: [] }, abonnements: [],
  };

  function stubLarge() {
    const urls: string[] = [];
    vi.stubGlobal("matchMedia", (q: string) => ({ matches: q.includes("min-width"), media: q, addEventListener() {}, removeEventListener() {} }));
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string) => {
        urls.push(url);
        if (url.endsWith("/home")) return Promise.resolve(new Response(JSON.stringify({ home: PLEIN }), { status: 200 }));
        if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
        if (url.includes("/agenda?")) return Promise.resolve(new Response(JSON.stringify({ agenda: AGENDA }), { status: 200 }));
        return Promise.resolve(new Response(JSON.stringify({ error: { code: "not_found" } }), { status: 404 }));
      }),
    );
    return urls;
  }

  it("montre la semaine du collectif en grille et avance d'une semaine", async () => {
    const urls = stubLarge();
    renderAccueil();
    const carte = await screen.findByTestId("accueil-calendrier-semaine");
    const agir = screen.getByRole("region", { name: "Ce qui t'attend" });
    expect(carte.compareDocumentPosition(agir) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    expect(within(carte).getByText((_, el) => el?.tagName === "P" && el.textContent === "Cette semaine chez Semisto")).toBeInTheDocument();
    expect(carte).toHaveAccessibleName("Cette semaine chez Semisto");
    expect(within(carte).queryByRole("heading", { name: "Agenda" })).not.toBeInTheDocument();
    expect(within(carte).queryByRole("checkbox", { name: "Seulement tes événements" })).not.toBeInTheDocument();
    expect(await within(carte).findByText("Conseil d'administration")).toBeInTheDocument();
    expect(within(carte).getByText("30 novembre au 6 décembre 2026")).toBeInTheDocument();
    // La liste « Ta semaine » ne double pas la grille.
    expect(screen.queryByText("Réunion des bénévoles")).toBeNull();
    expect(urls.some((u) => u.includes("debut=2026-11-30&fin=2026-12-06&scope=tout"))).toBe(true);
    expect(urls.some((u) => u.includes("scope=moi"))).toBe(false);

    const precedente = within(carte).getByRole("button", { name: "Semaine précédente" });
    const suivante = within(carte).getByRole("button", { name: "Semaine suivante" });
    expect(precedente.querySelector("svg")).toBeInTheDocument();
    expect(suivante.querySelector("svg")).toBeInTheDocument();
    expect(precedente).not.toHaveTextContent("‹");
    expect(suivante).not.toHaveTextContent("›");

    fireEvent.click(suivante);
    expect(await within(carte).findByText("7 au 13 décembre 2026")).toBeInTheDocument();
    expect(urls.some((u) => u.includes("debut=2026-12-07&fin=2026-12-13&scope=tout"))).toBe(true);
    expect(urls.some((u) => u.includes("scope=moi"))).toBe(false);
    expect(within(carte).getByRole("link", { name: "Ouvrir l'agenda" })).toHaveAttribute("href", "/agenda?date=2026-12-07");
    expect(screen.queryByRole("heading", { name: "Ce qui a bougé" })).not.toBeInTheDocument();
  });
});

describe("Accueil : blocs de coordination (maquette « 4 · Coordination »)", () => {
  it("sessions Academy et Administratif à traiter, seulement avec la lentille", async () => {
    const meLentilles = { me: { ...ME.me, grants: ["academio", "administratio"] } };
    const session = { id: 4, nom: "Taille des fruitiers", url: "/app/academy/sessions/4", type: null, couleur: "#b01a19", du: "2099-01-05", au: "2099-01-05", statut: null, annulee: false, lieu: "Les 4 Sources", inscrits: 14, capacite: 16, workflow: null };
    const ligne = { cle: "depenses", libelle: "Dépenses sans justificatif", indice: null, ton: "a_faire", nombre: 7, montant_cents: 125000, url: "/app/administration/expenses" };
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string) =>
        Promise.resolve(
          new Response(
            JSON.stringify(
              url.endsWith("/home") && !url.includes("/administration/")
                ? { home: PLEIN }
                : url.includes("/my/academy/activities")
                  ? { academy_activities: { a_venir: [{ ...session, id: 6, nom: "Octobre jamais clôturée", du: "2026-10-01", au: "2026-10-01" }, session, { ...session, id: 5, annulee: true, nom: "Annulée" }], passees: [] } }
                  : url.includes("/my/administration/home")
                    ? { administratif_accueil: { a_traiter: { total: 13, lignes: [ligne, { ...ligne, cle: "a" }, { ...ligne, cle: "b" }, { ...ligne, cle: "c" }, { ...ligne, cle: "d" }, { ...ligne, cle: "cotisations", ton: "urgent", libelle: "Cotisations en retard", nombre: 2, montant_cents: null }] } } }
                    : meLentilles,
            ),
            { status: 200 },
          ),
        ),
      ),
    );
    renderAccueil();
    const sessions = (await screen.findByRole("heading", { name: "Sessions Academy à venir" })).closest("section")!;
    expect(within(sessions).getByRole("link", { name: /Taille des fruitiers.*14 sur 16 places/ })).toHaveAttribute("href", "/academy/sessions/4");
    expect(within(sessions).queryByText("Annulée")).not.toBeInTheDocument();
    expect(within(sessions).queryByText("Octobre jamais clôturée")).not.toBeInTheDocument();
    const admin = (await screen.findByRole("heading", { name: "Administratif à traiter" })).closest("section")!;
    const liens = within(admin).getAllByRole("link").filter((l) => l.getAttribute("href") !== "/administration");
    expect(liens[0]).toHaveAccessibleName(/^2 Cotisations en retard/);
    expect(liens).toHaveLength(4);
    expect(within(admin).getByText("Et 2 autres choses à traiter dans l'Administratif.")).toBeInTheDocument();
    expect(within(admin).getAllByRole("link", { name: /^7 Dépenses sans justificatif/ })[0]).toHaveTextContent("1 250,00 €");
  });

  it("sans lentille, aucun bloc ni requête", async () => {
    stub(PLEIN);
    renderAccueil();
    await screen.findByRole("heading", { name: "Agenda" });
    expect(screen.queryByRole("heading", { name: "Sessions Academy à venir" })).not.toBeInTheDocument();
    const appels = (fetch as unknown as { mock: { calls: unknown[][] } }).mock.calls.map((c) => String(c[0]));
    expect(appels.some((u) => u.includes("/my/academy"))).toBe(false);
    expect(appels.some((u) => u.includes("/my/administration"))).toBe(false);
  });
});
