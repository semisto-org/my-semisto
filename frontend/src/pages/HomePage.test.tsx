import { QueryClientProvider } from "@tanstack/react-query";
import { fireEvent, render, screen, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import type { Home } from "../api/home";
import type { ProjectHome, MyProjects } from "../api/myProjects";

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
function myStubProjects(home: Home, active: ProjectHome["actifs"] = []): MyProjects {
  return {
    vue: "miens",
    hubs: home.hubs,
    types: [],
    dossiers: [],
    projets: [],
    accueil: { qg: [], mis_en_avant: [], actifs: active, modeles: [], recents: [] },
  };
}

const EMPTY: Home = { date: "2026-11-30", hubs: [{ id: 1, name: "Semisto Wallonie" }], invitation_annuaire: null, vers_designs: null, agir: null, semaine: null, projets: null, hub: null, toi: null, feedback: null };

const FULL: Home = {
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
    waiting: [
      { id: 7, kind: "mention", actor: "Romane Collin", actor_short: "Romane", title: "Remorque", created_at: "2026-11-30T09:42:00Z", hub_id: 1 },
      { id: 8, kind: "task", actor: "Lou Fictif", actor_short: "Lou", title: "Choisir les photos", created_at: "2026-11-30T08:00:00Z", hub_id: 1 },
    ],
    waiting_others: 2,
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

function stub(home: Home, active: ProjectHome["actifs"] = []) {
  const projects = myStubProjects(home, active);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      if (url.endsWith("/home")) return Promise.resolve(new Response(JSON.stringify({ home }), { status: 200 }));
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      if (url.includes("/my/projects")) return Promise.resolve(new Response(JSON.stringify({ my_projects: projects }), { status: 200 }));
      return Promise.resolve(new Response(JSON.stringify({ error: { code: "not_found" } }), { status: 404 }));
    }),
  );
}

function renderHome() {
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
const freezeHour = (at: Date) => vi.useFakeTimers({ now: at, toFake: ["Date"] });

describe("Accueil", () => {
  it("la fête d'arrivée piège Tab, puis « Commencer » rend le focus au titre « Bonjour Léa »", async () => {
    stub(EMPTY);
    const router = createMemoryRouter(routes, { initialEntries: [{ pathname: "/", state: { fete: true } }] });
    render(
      <QueryClientProvider client={makeQueryClient()}>
        <RouterProvider router={router} />
      </QueryClientProvider>,
    );
    const title = await screen.findByRole("heading", { level: 1, name: "Bonjour Léa" });
    const button = await screen.findByTestId("bienvenue-fete-fermer");
    expect(button.closest("[role=dialog]")?.parentElement?.parentElement).toBe(document.body);
    expect(button).toHaveFocus();
    // Un seul élément focusable : Tab et Maj+Tab restent sur lui.
    fireEvent.keyDown(button, { key: "Tab" });
    expect(button).toHaveFocus();
    fireEvent.keyDown(button, { key: "Tab", shiftKey: true });
    expect(button).toHaveFocus();
    fireEvent.click(button);
    expect(screen.queryByRole("dialog")).toBeNull();
    expect(title).toHaveFocus();
    expect(router.state.location.state).toBeNull();
  });

  it("salue par le prénom, avec la date du jour", async () => {
    stub(EMPTY);
    renderHome();
    expect(await screen.findByRole("heading", { level: 1, name: "Bonjour Léa" })).toBeInTheDocument();
    expect(screen.getByText("lundi 30 novembre")).toBeInTheDocument();
  });

  it("n'affiche pas un bloc vide, et dit « rien d'urgent » quand il n'y a rien à faire", async () => {
    stub(EMPTY);
    renderHome();
    expect(await screen.findByText(/Rien d'urgent/)).toBeInTheDocument();
    for (const title of ["À faire aujourd'hui", "On t'attend", "Ce qui a bougé", "La vie du hub", "Ton espace"]) {
      expect(screen.queryByRole("heading", { name: title })).not.toBeInTheDocument();
    }
  });

  it("montre les blocs dans l'ordre : tâches, on t'attend, semaine, hub", async () => {
    stub(FULL);
    renderHome();
    await screen.findByRole("heading", { name: "À faire aujourd'hui" });
    expect(screen.getAllByRole("heading", { level: 2 }).map((h) => h.textContent)).toEqual(["À faire aujourd'hui", "On t'attend", "La semaine chez Semisto", "La vie du hub"]);
    expect(screen.queryByRole("heading", { name: "Ce qui a bougé" })).not.toBeInTheDocument();
    expect(screen.queryByRole("heading", { name: "Ton espace" })).not.toBeInTheDocument();
    expect(screen.getByTestId("accueil-semos")).toBeInTheDocument();
    expect(screen.getByTestId("accueil-carnets")).toBeInTheDocument();
  });

  it("montre les personnes actives des dernières 24 h en haut à droite, à côté du titre", async () => {
    stub(FULL, [{ hub_id: 1, total: 14, personnes: [{ id: 2, name: "Julie Dupont" }, { id: 3, name: "Tom Lambert" }] }]);
    renderHome();
    const active = await screen.findByTestId("home-active-people");
    expect(active).toHaveTextContent("14 personnes actives ces dernières 24 h (Semisto Wallonie)");
    const title = screen.getByRole("heading", { level: 1, name: "Bonjour Léa" });
    const act = screen.getByRole("region", { name: "À faire aujourd'hui" });
    expect(title.compareDocumentPosition(active) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    expect(active.compareDocumentPosition(act) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
  });

  it("ne montre pas les personnes actives quand personne n'a bougé", async () => {
    stub(FULL, []);
    renderHome();
    await screen.findByRole("region", { name: "À faire aujourd'hui" });
    expect(screen.queryByTestId("home-active-people")).not.toBeInTheDocument();
  });

  it("à faire aujourd'hui : l'échéance en pastille, et le reste compté vers Mes tâches", async () => {
    stub(FULL);
    renderHome();
    const card = await screen.findByRole("region", { name: "À faire aujourd'hui" });
    const [late, today, followed] = within(card).getAllByRole("listitem");
    expect(within(late!).getByRole("link", { name: "Confirmer les outils" })).toHaveAttribute("href", "/open/recording/11");
    expect(late).toHaveTextContent("En retard : Hier");
    expect(today).toHaveTextContent("Aujourd'hui");
    expect(followed).toHaveTextContent("Suivie");
    expect(within(card).getByText(/Et 37 autres tâches ouvertes/)).toBeInTheDocument();
    expect(within(card).getByRole("link", { name: "Mes tâches" })).toHaveAttribute("href", "/my/tasks");
  });

  it("coche une tâche sur place, la garde barrée, puis la rouvre", async () => {
    const calls: [string, unknown][] = [];
    let open = FULL;
    stub(FULL);
    const read = globalThis.fetch;
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string, init?: RequestInit) => {
        if (init?.method === "PATCH") {
          const body = JSON.parse(String(init.body));
          calls.push([url, body]);
          // Once done, the server no longer lists it.
          open = body.completed ? { ...FULL, agir: { ...FULL.agir!, taches_du_jour: FULL.agir!.taches_du_jour.slice(1) } } : FULL;
          return Promise.resolve(new Response("{}", { status: 200 }));
        }
        if (url.endsWith("/home")) return Promise.resolve(new Response(JSON.stringify({ home: open }), { status: 200 }));
        return read(url, init);
      }),
    );
    renderHome();
    const card = await screen.findByRole("region", { name: "À faire aujourd'hui" });
    const box = within(card).getByRole("checkbox", { name: "« Confirmer les outils » est faite" });
    expect(box).not.toBeChecked();
    fireEvent.click(box);
    expect(box).toBeChecked();
    expect(await within(card).findByText("« Confirmer les outils » est terminée.")).toBeInTheDocument();
    expect(within(card).getAllByRole("listitem")[0]).toHaveTextContent("Fait");
    expect(within(card).getAllByRole("listitem")).toHaveLength(3);

    fireEvent.click(within(card).getByRole("checkbox", { name: "« Confirmer les outils » est faite" }));
    expect(await within(card).findByText("« Confirmer les outils » est rouverte.")).toBeInTheDocument();
    expect(within(card).getAllByRole("listitem")[0]).toHaveTextContent("Hier");
    expect(calls.map(([, body]) => body)).toEqual([{ completed: true }, { completed: false }]);
    expect(calls[0]![0]).toContain("/recordings/11");
  });

  it("une coche refusée revient en arrière et le dit", async () => {
    stub(FULL);
    const read = globalThis.fetch;
    vi.stubGlobal("fetch", vi.fn().mockImplementation((url: string, init?: RequestInit) => (init?.method === "PATCH" ? Promise.resolve(new Response("{}", { status: 422 })) : read(url, init))));
    renderHome();
    const box = await screen.findByRole("checkbox", { name: "« Confirmer les outils » est faite" });
    fireEvent.click(box);
    expect(await screen.findByText(/n'a pas pu être cochée/)).toHaveAttribute("role", "alert");
    expect(screen.getByRole("checkbox", { name: "« Confirmer les outils » est faite" })).not.toBeChecked();
  });

  it("une carte n'a pas de case à cocher", async () => {
    stub({ ...FULL, agir: { ...FULL.agir!, taches_du_jour: [{ ...FULL.agir!.taches_du_jour[0]!, type: "Card", completable: false }] } });
    renderHome();
    await screen.findByRole("link", { name: "Confirmer les outils" });
    expect(screen.queryByRole("checkbox")).not.toBeInTheDocument();
  });

  it("on t'attend : qui demande quoi, et ce qui n'est pas montré", async () => {
    stub(FULL);
    renderHome();
    const card = await screen.findByRole("region", { name: "On t'attend" });
    expect(within(card).getByRole("link", { name: /Romane t'a mentionné·e.*Remorque.*Ouvrir/ })).toHaveAttribute("href", "/open/notification/7");
    expect(within(card).getByRole("link", { name: /Lou t'a confié une tâche.*Choisir les photos.*Voir/ })).toHaveAttribute("href", "/open/notification/8");
    expect(card).toHaveTextContent("Et 2 autres.");
  });

  it("plusieurs hubs : chaque ligne nomme le sien", async () => {
    stub(FULL);
    renderHome();
    const row = (await screen.findByRole("link", { name: /Relire l'article/ })).closest("li");
    expect(row).toHaveTextContent("Semisto Catalunya");
  });

  it("un seul hub : aucune étiquette de hub", async () => {
    stub({ ...FULL, hubs: [{ id: 1, name: "Semisto Wallonie" }] });
    renderHome();
    const row = (await screen.findByRole("link", { name: /Relire l'article/ })).closest("li");
    expect(row).not.toHaveTextContent("Semisto");
  });

  it("les liens vers la v1 passent par la porte qui pose le bon hub", async () => {
    stub(FULL);
    renderHome();
    expect(await screen.findByRole("link", { name: "Lire la suite : Nouvelles de novembre" })).toHaveAttribute("href", "/news/50");
    expect(screen.getByRole("link", { name: /Mon herbier.*3 activités vécues/ })).toHaveAttribute("href", "/member/herbarium");
    expect(screen.getByRole("link", { name: "Découvre les missions bénévoles" })).toHaveAttribute("href", "/member/missions");
  });

  it("Mes Semos et Nouveaux Carnets en cartes sœurs, sans Ton espace, plus le lien missions", async () => {
    stub(FULL);
    renderHome();
    expect(screen.queryByRole("heading", { name: "Ton espace" })).not.toBeInTheDocument();
    expect(screen.queryByText((_, el) => el?.tagName === "P" && (el.textContent ?? "").includes("Toi chez Semisto"))).not.toBeInTheDocument();
    const semos = await screen.findByTestId("accueil-semos");
    expect(semos.textContent).toContain("27,5 Semos");
    expect(within(semos).getByText("+3 ce mois-ci, dernier gain : Mission · Chantier de Rhisnes")).toBeTruthy();
    expect(within(semos).getByRole("link", { name: "Dépenser mes Semos" })).toHaveAttribute("href", "/marketplace?filter=semisto");
    const notebooks = screen.getByTestId("accueil-carnets");
    expect(within(notebooks).getByRole("heading", { level: 3, name: "Nouveaux Carnets" })).toBeTruthy();
    expect(within(notebooks).getByRole("link", { name: /Une haie nourricière/ })).toHaveAttribute("href", "/member/notebooks/3");
    expect(within(notebooks).getByRole("link", { name: "Tous les Carnets" })).toHaveAttribute("href", "/member/notebooks");
    expect(screen.getByRole("link", { name: "Découvre les missions bénévoles" })).toHaveAttribute("href", "/member/missions");
  });

  it("montre l'invitation à l'annuaire quand l'accueil la demande", async () => {
    stub({ ...FULL, invitation_annuaire: true });
    renderHome();
    expect(await screen.findByTestId("directory-invite")).toBeInTheDocument();
  });

  it("dit quand l'accueil ne charge pas", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string) =>
        Promise.resolve(url.endsWith("/home") ? new Response(JSON.stringify({ error: { code: "forbidden" } }), { status: 403 }) : new Response(JSON.stringify(ME), { status: 200 })),
      ),
    );
    renderHome();
    expect(await screen.findByRole("alert")).toHaveTextContent("Impossible de charger ton accueil");
    expect(screen.getByRole("button", { name: "Réessayer" })).toBeInTheDocument();
  });

  it("prochaine réunion : dans combien de temps, avec qui, « Rejoindre » dans l'heure", async () => {
    freezeHour(NOW);
    stub({ ...FULL, semaine: [{ ...VISIO![0]!, people: ["Inès", "Bastien", "Lou"], people_others: 2, has_agenda: true }, ...VISIO!.slice(1)] });
    renderHome();
    const meeting = await screen.findByRole("region", { name: "Prochaine réunion" });
    expect(meeting).toHaveTextContent("Dans 15 min");
    expect(meeting).toHaveTextContent("12h30 à 13h15, en ligne, avec Inès, Bastien, Lou et 2 autres");
    const join = within(meeting).getByRole("link", { name: "Rejoindre la visio « Les midis de Semisto »" });
    expect(join).toHaveAttribute("href", "https://meet.google.com/abc-defg-hij");
    expect(join).toHaveAttribute("target", "_blank");
    expect(within(meeting).getByRole("link", { name: "Voir l'ordre du jour" })).toHaveAttribute("href", "/open/recording/31");
  });

  it("prochaine réunion : pas de « Rejoindre » plus d'une heure avant", async () => {
    freezeHour(new Date("2026-11-30T08:00:00Z"));
    stub({ ...FULL, semaine: VISIO });
    renderHome();
    const meeting = await screen.findByRole("region", { name: "Prochaine réunion" });
    expect(within(meeting).queryByRole("link", { name: /Rejoindre/ })).not.toBeInTheDocument();
    expect(within(meeting).getByRole("link", { name: "Voir la réunion" })).toBeInTheDocument();
  });

  it("maintenant : the event under way opens the page, with « Rejoindre »", async () => {
    freezeHour(new Date("2026-11-30T11:45:00Z"));
    stub({ ...FULL, semaine: VISIO });
    renderHome();
    const currentNow = await screen.findByRole("region", { name: "Maintenant" });
    expect(currentNow).toHaveTextContent("En ce moment, jusqu'à 13h15");
    expect(within(currentNow).getByRole("link", { name: "Rejoindre la visio « Les midis de Semisto »" })).toBeInTheDocument();
  });

  it("prochaine réunion : rien quand celles du jour sont finies, annulées ou un autre jour", async () => {
    freezeHour(new Date("2026-11-30T14:00:00Z"));
    stub({ ...FULL, semaine: [...VISIO!, { ...VISIO![0]!, id: 40, starts_at: "2026-11-30T15:00:00Z", ends_at: null, cancelled: true }] });
    renderHome();
    await screen.findByRole("heading", { name: "À faire aujourd'hui" });
    expect(screen.queryByTestId("home-next-meeting")).not.toBeInTheDocument();
  });

  it("la vie du hub : nouveaux membres (comme la page hub) et merci", async () => {
    stub({
      ...FULL,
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
    renderHome();
    await screen.findByRole("heading", { name: "La vie du hub" });
    expect(screen.queryByRole("link", { name: /Lire la suite/ })).not.toBeInTheDocument();
    const welcome = screen.getByTestId("accueil-hub-welcome");
    expect(within(welcome).getByRole("link", { name: /Ondine Fictive/ })).toHaveAttribute("href", "/member/directory/1");
    expect(welcome).toHaveTextContent("Membre, Yvoir");
    expect(screen.getByRole("link", { name: "Annuaire" })).toHaveAttribute("href", "/member/directory");
    const thanks = screen.getByRole("heading", { level: 3, name: "Un merci pour toi" }).closest("section")!;
    expect(thanks).toHaveTextContent("« Merci pour l'accueil de samedi. »");
    expect(thanks).toHaveTextContent("De Gaspard");
  });

  it("la vie du hub : un seul nouveau membre, sans cartes vides", async () => {
    stub({
      ...FULL,
      hub: { ...FULL.hub!, welcome: [{ id: 1, name: "Ondine Fictive", role: "Membre", commune: null, hub_id: 1 }], thanks: null },
    });
    renderHome();
    expect(await screen.findByRole("link", { name: /Ondine Fictive/ })).toBeInTheDocument();
    expect(screen.queryByRole("heading", { name: "Un merci pour toi" })).not.toBeInTheDocument();
  });

  it("admins du hub en pied de page, sans carte Agenda en double ni La vie du hub vide", async () => {
    stub({
      ...FULL,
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
    renderHome();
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
      ...FULL,
      toi: {
        semos: null,
        notebooks: null,
        next_activity: { id: 9, name: "Greffe en fente", day: "2027-01-09" },
        marketplace_new: 2,
        herbarium: null,
      },
    });
    renderHome();
    expect(await screen.findByRole("link", { name: /Prochaine activité.*Greffe en fente · sam\. 9 janv\./ })).toHaveAttribute("href", "/member/activities/9");
    expect(screen.queryByRole("heading", { name: "Ton espace" })).not.toBeInTheDocument();
    expect(screen.getByRole("link", { name: /Marketplace.*2 nouvelles annonces/ })).toHaveAttribute("href", "/marketplace");
    expect(screen.queryByTestId("accueil-semos")).not.toBeInTheDocument();
    expect(screen.queryByTestId("accueil-carnets")).not.toBeInTheDocument();
  });

  it("écris-nous : opens the direct conversation with the feedback recipient", async () => {
    const calls: string[] = [];
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string, init?: RequestInit) => {
        calls.push(`${init?.method ?? "GET"} ${url}`);
        if (url.endsWith("/my/messaging/pings")) return Promise.resolve(new Response(JSON.stringify({ conversation: { lieu: "direct", id: 44 } }), { status: 201 }));
        if (url.endsWith("/home")) return Promise.resolve(new Response(JSON.stringify({ home: { ...FULL, feedback: { user_id: 3, hub_id: 1 } } }), { status: 200 }));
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
    expect(calls).toContain("POST /api/v1/my/messaging/pings");
  });

  it("écris-nous : absent without a recipient", async () => {
    stub(FULL);
    renderHome();
    await screen.findByRole("region", { name: "À faire aujourd'hui" });
    expect(screen.queryByRole("button", { name: "Écris-nous." })).not.toBeInTheDocument();
  });
});

describe("Accueil : « La semaine chez Semisto » en une bande", () => {
  const AGENDA = {
    debut: "2026-11-30", fin: "2026-12-06", scope: "tout", show: "events", date: "2026-11-30", personne_id: null, q: null, favoris: false,
    hubs: [{ id: 1, name: "Semisto Wallonie" }],
    poles: [{ key: "transversal", label: "Transversal", color: "#5b5781" }],
    evenements: [
      {
        id: 41, title: "Conseil d'administration", starts_at: "2026-12-01T09:00:00Z", ends_at: "2026-12-01T11:00:00Z", all_day: false, location: "Les 4 Sources",
        cancelled: false, project: null, project_id: null, archived: false, hub_id: 1, pole: "transversal",
        organizers: ["Julie Collin"], people: ["Julie Collin", "Inès Moreau"], participants: 4, people_count: 5, mine: false, organizes: false, openable: true, website_url: null, en_cours: false,
      },
    ],
    taches: [], conges: [], anniversaires: [], total: 1,
    a_venir: { cette_semaine: [], semaine_prochaine: [], plus_tard: [] }, abonnements: [],
  };

  function stubWide(wide: boolean) {
    const urls: string[] = [];
    vi.stubGlobal("matchMedia", (q: string) => ({ matches: wide && q.includes("min-width"), media: q, addEventListener() {}, removeEventListener() {} }));
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string) => {
        urls.push(url);
        if (url.endsWith("/home")) return Promise.resolve(new Response(JSON.stringify({ home: FULL }), { status: 200 }));
        if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
        if (url.includes("/agenda?")) return Promise.resolve(new Response(JSON.stringify({ agenda: AGENDA }), { status: 200 }));
        return Promise.resolve(new Response(JSON.stringify({ error: { code: "not_found" } }), { status: 404 }));
      }),
    );
    return urls;
  }

  it("large : sept colonnes, tout le collectif, l'événement à son jour", async () => {
    const urls = stubWide(true);
    renderHome();
    const card = await screen.findByTestId("home-week");
    const event = await within(card).findByRole("link", { name: /Conseil d'administration/ });
    expect(event).toHaveTextContent("10h Conseil d'administration, pôle Transversal");
    expect(event).toHaveAttribute("href", "/open/recording/41");
    // The faces of those who take part, then how many more.
    expect(within(event).getAllByRole("img", { name: "Julie Collin, Inès Moreau" })[0]).toHaveTextContent("+3");
    const days = within(card).getAllByText(/^(lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche) /);
    expect(days).toHaveLength(7);
    expect(event.closest("ol > li")).toHaveTextContent("mardi 1 décembre");
    expect(urls.some((u) => u.includes("start=2026-11-30&end=2026-12-06&scope=tout"))).toBe(true);
    expect(within(card).getByRole("link", { name: "Ouvrir l'agenda" })).toHaveAttribute("href", "/agenda");
  });

  it("téléphone : sept jours, chacun ouvre l'agenda à sa date", async () => {
    stubWide(false);
    renderHome();
    const card = await screen.findByTestId("home-week");
    expect(await within(card).findByRole("link", { name: "mardi 1 décembre, 1 événement" })).toHaveAttribute("href", "/agenda?date=2026-12-01");
    expect(within(card).getByRole("link", { name: "lundi 30 novembre, rien de prévu" })).toHaveAttribute("aria-current", "date");
    expect(within(card).queryByText(/Conseil/)).not.toBeInTheDocument();
  });
});

describe("Accueil : blocs de coordination (maquette « 4 · Coordination »)", () => {
  it("sessions Academy et Administratif à traiter, seulement avec la lentille", async () => {
    const meLenses = { me: { ...ME.me, grants: ["academio", "administratio"] } };
    const session = { id: 4, nom: "Taille des fruitiers", url: "/app/academy/sessions/4", type: null, couleur: "#b01a19", du: "2099-01-05", au: "2099-01-05", statut: null, annulee: false, lieu: "Les 4 Sources", inscrits: 14, capacite: 16, workflow: null };
    const row = { cle: "depenses", libelle: "Dépenses sans justificatif", indice: null, ton: "a_faire", nombre: 7, montant_cents: 125000, url: "/app/administration/expenses" };
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string) =>
        Promise.resolve(
          new Response(
            JSON.stringify(
              url.endsWith("/home") && !url.includes("/administration/")
                ? { home: FULL }
                : url.includes("/my/academy/activities")
                  ? { academy_activities: { a_venir: [{ ...session, id: 6, nom: "Octobre jamais clôturée", du: "2026-10-01", au: "2026-10-01" }, session, { ...session, id: 5, annulee: true, nom: "Annulée" }], passees: [] } }
                  : url.includes("/my/administration/home")
                    ? { administratif_accueil: { a_traiter: { total: 13, lignes: [row, { ...row, cle: "a" }, { ...row, cle: "b" }, { ...row, cle: "c" }, { ...row, cle: "d" }, { ...row, cle: "cotisations", ton: "urgent", libelle: "Cotisations en retard", nombre: 2, montant_cents: null }] } } }
                    : meLenses,
            ),
            { status: 200 },
          ),
        ),
      ),
    );
    renderHome();
    const sessions = (await screen.findByRole("heading", { name: "Sessions Academy à venir" })).closest("section")!;
    expect(within(sessions).getByRole("link", { name: /Taille des fruitiers.*14 sur 16 places/ })).toHaveAttribute("href", "/academy/sessions/4");
    expect(within(sessions).queryByText("Annulée")).not.toBeInTheDocument();
    expect(within(sessions).queryByText("Octobre jamais clôturée")).not.toBeInTheDocument();
    const admin = (await screen.findByRole("heading", { name: "Administratif à traiter" })).closest("section")!;
    const links = within(admin).getAllByRole("link").filter((l) => l.getAttribute("href") !== "/administration");
    expect(links[0]).toHaveAccessibleName(/^2 Cotisations en retard/);
    expect(links).toHaveLength(4);
    expect(within(admin).getByText("Et 2 autres choses à traiter dans l'Administratif.")).toBeInTheDocument();
    expect(within(admin).getAllByRole("link", { name: /^7 Dépenses sans justificatif/ })[0]).toHaveTextContent("1 250,00 €");
  });

  it("sans lentille, aucun bloc ni requête", async () => {
    stub(FULL);
    renderHome();
    await screen.findByRole("heading", { name: "À faire aujourd'hui" });
    expect(screen.queryByRole("heading", { name: "Sessions Academy à venir" })).not.toBeInTheDocument();
    const calls = (fetch as unknown as { mock: { calls: unknown[][] } }).mock.calls.map((c) => String(c[0]));
    expect(calls.some((u) => u.includes("/my/academy"))).toBe(false);
    expect(calls.some((u) => u.includes("/my/administration"))).toBe(false);
  });
});
