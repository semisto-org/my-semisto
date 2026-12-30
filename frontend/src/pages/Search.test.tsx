import { QueryClientProvider } from "@tanstack/react-query";
import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import type { Search, Result } from "../api/mySearch";
import { answerEmptyTableOfContents } from "../test/emptyTableOfContents";
import { rememberVisit } from "../lib/visits";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    active_member: true,
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const BAR = {
  my_bar: {
    date: "2026-12-14",
    tasks: { today: 0, overdue: 0, week: 0 },
    next_event: null,
    events: [],
    poles: [],
    hours_today: null,
  },
};

const result = (id: number, title: string, extra: Partial<Result> = {}): Result => ({
  id, hub_id: 1, type: "Todo", type_label: "Tâche", title, annule: false, contenant: null, extrait: null,
  projet: { id: 10, name: "Verger des Sources" }, auteur: "Julie Exemple", date: "2026-11-20T10:00:00Z",
  evenement: null, tache: null, ...extra,
});

const ANSWER: Search = {
  q: "pommiers", outil: null, tri: "best_match", periode: "last_12_months",
  personne: null, personne_ignoree: false, sans_chats: false, archives: false, hub_id: null, projets: [],
  hubs: [{ id: 1, name: "Semisto Wallonie" }, { id: 2, name: "Semisto Catalunya" }],
  outils: [],
  resultats: [
    result(1, "Tailler les pommiers", { contenant: "Hiver", tache: { faite: false, assignes: ["Léa Martin", "Tom Exemple"] } }),
    result(2, "Plan de plantation", {
      type: "Message", type_label: "Message", hub_id: 2, projet: { id: 20, name: "Bosc" },
      extrait: [{ texte: "On plante les ", trouve: false }, { texte: "pommiers", trouve: true }, { texte: " en mars.", trouve: false }],
    }),
    result(3, "Visite des pommiers", {
      type: "ScheduleEntry", type_label: "Événement", annule: true,
      evenement: { debut: "2026-12-03T13:30:00Z", toute_la_journee: false },
    }),
    result(4, "Fête des pommiers", {
      type: "ScheduleEntry", type_label: "Événement",
      evenement: { debut: "2026-12-05T00:00:00+01:00", toute_la_journee: true },
    }),
    result(5, "Pommiers greffés", { tache: { faite: true, assignes: [] } }),
  ],
  tronque: false,
  projets_trouves: [],
  conversations: [],
  contacts: [],
  facettes: { personnes: [], projets: [] },
};

const CONVERSATIONS: Search["conversations"] = [
  {
    kind: "chat", label: "Ligne de chat", lieu: "Chat · Verger des Sources", auteur: "Julie Exemple", date: "2026-11-21T09:00:00Z", hub_id: 1,
    extrait: [{ texte: "On greffe les ", trouve: false }, { texte: "pommiers", trouve: true }, { texte: " jeudi.", trouve: false }],
    url: "/app/messaging/channel/77?hub=1&message=900",
  },
  {
    kind: "ping", label: "Message direct", lieu: "Tom Exemple", auteur: "Tom Exemple", date: "2026-11-22T09:00:00Z", hub_id: 2,
    extrait: [{ texte: "Tu passes pour les pommiers ?", trouve: false }],
    url: "/app/messaging/direct/12?hub=2&message=31",
  },
];

type Answer = Search | "erreur" | "attente";

function stub(answers: Answer[] = [ANSWER]) {
  const urls: string[] = [];
  const file = [...answers];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      if (url.includes("/my/bar")) return Promise.resolve(new Response(JSON.stringify(BAR), { status: 200 }));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (!url.includes("/my/search")) return Promise.resolve(new Response("{}", { status: 404 }));
      urls.push(url);
      const r = file.length > 1 ? file.shift()! : file[0]!;
      if (r === "attente") return new Promise(() => {});
      if (r === "erreur") return Promise.resolve(new Response("{}", { status: 500 }));
      return Promise.resolve(new Response(JSON.stringify({ my_search: structuredClone(r) }), { status: 200 }));
    }),
  );
  return urls;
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

const field = () => screen.getByRole("combobox", { name: "Chercher dans tous tes hubs" });

describe("Recherche, en spotlight", () => {
  afterEach(() => {
    vi.unstubAllGlobals();
    window.localStorage.clear();
  });

  it("champ vide : les dernières pages visitées, sans la page en cours, et Entrée en ouvre une", async () => {
    stub();
    // Du plus ancien au plus récent.
    rememberVisit(1, "/projects/9", "Trop ancien", 0);
    rememberVisit(1, "/tools/polls/2", "Journée de greffe", 1);
    rememberVisit(1, "/projects/5", "Verger des Sources", 2);
    rememberVisit(1, "/academy/sessions/7", "Focus forêt comestible", 3);
    rememberVisit(1, "/nulle-part", "Ici même", 4);
    rememberVisit(2, "/projects/99", "Une autre personne", 5);
    const router = renderPage("/nulle-part");
    fireEvent.click(await screen.findByRole("button", { name: "Recherche" }));
    const group = await screen.findByRole("group", { name: "Récemment visités" });
    expect(within(group).getAllByRole("option").map((o) => o.textContent)).toEqual(["Focus forêt comestibleAcademy", "Verger des SourcesProjet", "Journée de greffeOutils"]);
    expect(screen.queryByText(/Tape un mot pour chercher/)).toBeNull();
    fireEvent.keyDown(field(), { key: "Enter" });
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/sessions/7"));
  });

  it("l'adresse /search ouvre l'overlay : conseil, focus, aucun appel", () => {
    const urls = stub();
    renderPage("/search");
    expect(screen.getByRole("dialog", { name: "Recherche" })).toBeInTheDocument();
    expect(field()).toHaveFocus();
    expect(screen.getByText(/Tape un mot pour chercher/)).toBeInTheDocument();
    expect(urls).toEqual([]);
  });

  it("taper met ?q= dans l'adresse et interroge l'API, sans quitter l'overlay", async () => {
    const urls = stub();
    const router = renderPage("/search");
    fireEvent.change(field(), { target: { value: " pommiers " } });
    await screen.findByText("Tailler les pommiers");
    expect(router.state.location.pathname).toBe("/search");
    await waitFor(() => expect(router.state.location.search).toBe("?q=pommiers"));
    expect(urls.some((u) => u.includes("/api/v1/my/search?q=pommiers"))).toBe(true);
    expect(field()).toHaveFocus();
  });

  it("depuis une autre page, la loupe ouvre le même overlay sans naviguer", async () => {
    const urls = stub();
    const router = renderPage("/nulle-part");
    fireEvent.click(await screen.findByRole("button", { name: "Recherche" }));
    expect(screen.getByRole("dialog", { name: "Recherche" })).toBeInTheDocument();
    expect(router.state.location.pathname).toBe("/nulle-part");
    fireEvent.change(field(), { target: { value: "pommiers" } });
    await screen.findByText("Tailler les pommiers");
    expect(router.state.location.pathname).toBe("/nulle-part");
    expect(router.state.location.search).toBe("");
    expect(urls.some((u) => u.includes("/my/search?q=pommiers"))).toBe(true);
  });

  it("les résultats : type, extrait, date, pastille, lien /ouvrir, et le clavier les parcourt", async () => {
    stub();
    renderPage("/search?q=pommiers");
    const link = await screen.findByRole("option", { name: /Tailler les pommiers/ });
    expect(link.getAttribute("href")).toBe("/open/recording/1");
    expect(link).toHaveAttribute("aria-selected", "true");
    expect(within(link).getByText("Tâche")).toBeInTheDocument();
    expect(within(link).getByText("Semisto Wallonie")).toBeInTheDocument();
    expect(within(link).getByText(/Verger des Sources · Hiver · Julie Exemple/)).toBeInTheDocument();
    expect(within(link).getByText("20 nov. 11h00")).toBeInTheDocument();
    expect(within(link).getByText(/À faire · Léa Martin, Tom Exemple/)).toBeInTheDocument();

    const done = screen.getByRole("option", { name: /Pommiers greffés/ });
    expect(within(done).getByText("Faite")).toBeInTheDocument();
    const message = screen.getByRole("option", { name: /Plan de plantation/ });
    expect(within(message).getByText("pommiers").tagName).toBe("MARK");
    expect(within(message).getByText("Semisto Catalunya")).toBeInTheDocument();
    const cancelled = screen.getByRole("option", { name: /Visite des pommiers\s*\(annulé\)/ });
    expect(within(cancelled).getByText("Annulé")).toBeInTheDocument();
    // Un événement : la date complète, année comprise.
    expect(within(cancelled).getByText("3 décembre 2026 · 14h30")).toBeInTheDocument();
    expect(within(screen.getByRole("option", { name: /Fête des pommiers/ })).getByText("5 décembre 2026 · Toute la journée")).toBeInTheDocument();
    expect(screen.getByRole("status")).toHaveTextContent("5 résultats pour « pommiers ».");
    expect(screen.getByRole("heading", { level: 2, name: "Contenus (5)" })).toBeInTheDocument();

    fireEvent.keyDown(field(), { key: "ArrowDown" });
    expect(message).toHaveAttribute("aria-selected", "true");
    expect(link).toHaveAttribute("aria-selected", "false");
    fireEvent.keyDown(field(), { key: "Home" });
    expect(link).toHaveAttribute("aria-selected", "true");
  });

  it("les pastilles de type : Tout par défaut, puis un seul type ; le clavier suit la liste filtrée", async () => {
    stub();
    renderPage("/search?q=pommiers");
    await screen.findByRole("option", { name: /Tailler les pommiers/ });
    const types = screen.getByRole("group", { name: "Type de résultat" });
    expect(within(types).getAllByRole("button").map((b) => b.textContent)).toEqual(["Tout5", "Tâche2", "Message1", "Événement2"]);
    expect(within(types).getByRole("button", { name: /^Tout/ })).toHaveAttribute("aria-pressed", "true");

    fireEvent.click(within(types).getByRole("button", { name: /^Événement/ }));
    expect(within(types).getByRole("button", { name: /^Événement/ })).toHaveAttribute("aria-pressed", "true");
    const options = screen.getAllByRole("option");
    expect(options).toHaveLength(2);
    expect(options[0]).toHaveTextContent("Visite des pommiers");
    expect(options[1]).toHaveTextContent("Fête des pommiers");
    expect(screen.getByRole("heading", { level: 2, name: "Contenus (2)" })).toBeInTheDocument();
    expect(screen.getByRole("option", { name: /Visite des pommiers/ })).toHaveAttribute("aria-selected", "true");
    expect(document.activeElement).toBe(field());

    fireEvent.click(within(types).getByRole("button", { name: /^Tout/ }));
    expect(screen.getAllByRole("option")).toHaveLength(5);
  });

  it("une conversation s'ouvre dans la Messagerie et l'overlay se ferme", async () => {
    stub([{ ...ANSWER, resultats: [], conversations: [CONVERSATIONS[0]!] }]);
    const router = renderPage("/search?q=pommiers");
    const chat = await screen.findByRole("option", { name: /Chat · Verger des Sources/ });
    expect(chat.getAttribute("href")).toBe("/messaging/channel/77?hub=1&message=900");
    expect(within(chat).getByText("pommiers").tagName).toBe("MARK");
    fireEvent.keyDown(field(), { key: "Enter" });
    await waitFor(() => expect(router.state.location.pathname).toBe("/messaging/channel/77"));
    expect(router.state.location.search).toBe("?hub=1&message=900");
    expect(screen.queryByRole("dialog", { name: "Recherche" })).toBeNull();
  });

  it("projets, conversations et contacts comptent dans l'annonce", async () => {
    stub([{
      ...ANSWER,
      projets_trouves: [{ id: 10, name: "Verger des Sources", hub_id: 1 }],
      conversations: CONVERSATIONS,
      contacts: [{ id: 3, nom: "Pomme Exemple", email: "pomme@exemple.org", hub_id: 1 }],
    }]);
    renderPage("/search?q=pommiers");
    const project = await screen.findByRole("option", { name: /^Verger des Sources/ });
    expect(project.getAttribute("href")).toBe("/open/project/10");
    expect(screen.getByRole("heading", { name: "Projets (1)" })).toBeInTheDocument();
    expect(screen.getByRole("heading", { name: "Conversations (2)" })).toBeInTheDocument();
    expect(screen.getByRole("option", { name: /Message direct/ })).toHaveAttribute("href", "/messaging/direct/12?hub=2&message=31");
    expect(screen.getByText("Pomme Exemple")).toBeInTheDocument();
    expect(screen.getByText("pomme@exemple.org")).toBeInTheDocument();
    expect(screen.getByRole("status")).toHaveTextContent("9 résultats pour « pommiers ».");
  });

  it("au plafond, invite à préciser ; un seul hub n'affiche pas de pastille", async () => {
    stub([{ ...ANSWER, tronque: true, hubs: [{ id: 1, name: "Semisto Wallonie" }] }]);
    renderPage("/search?q=pommiers");
    expect(await screen.findByText("5 premiers résultats, précise ta recherche.")).toBeInTheDocument();
    expect(screen.getByRole("status")).toHaveTextContent("5 premiers résultats pour « pommiers », précise ta recherche.");
    expect(screen.queryByText("Semisto Wallonie")).not.toBeInTheDocument();
  });

  it("aucun résultat propose toute la période, et les filtres de l'adresse partent dans l'appel", async () => {
    const urls = stub([{ ...ANSWER, resultats: [] }]);
    const router = renderPage("/search?q=pommiers&tool=todos&archived=1");
    expect(await screen.findByText(/Aucun résultat pour «\s*pommiers\s*» avec ces filtres/)).toBeInTheDocument();
    expect(urls.find((u) => u.includes("/my/search"))).toContain("tool=todos");
    expect(urls.find((u) => u.includes("/my/search"))).toContain("archived=1");
    expect(screen.getByText(/Filtres de l'adresse appliqués/)).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Chercher sur toute la période" }));
    await waitFor(() => expect(router.state.location.search).toContain("period=all_time"));
    expect(router.state.location.search).toContain("tool=todos");
    fireEvent.click(screen.getByRole("button", { name: "Effacer les filtres" }));
    await waitFor(() => expect(router.state.location.search).toBe("?q=pommiers"));
  });

  it("Échap ferme l'overlay et quitte l'adresse /search ; Tab boucle dans le dialogue", async () => {
    stub();
    const router = renderPage("/search?q=pommiers");
    await screen.findByRole("option", { name: /Tailler les pommiers/ });
    const dialog = screen.getByRole("dialog", { name: "Recherche" });
    // Le dernier élément du dialogue : la dernière pastille de type.
    const buttons = within(dialog).getAllByRole("button");
    const last = buttons[buttons.length - 1]!;
    expect(last).toHaveTextContent("Événement");
    last.focus();
    fireEvent.keyDown(dialog, { key: "Tab" });
    expect(field()).toHaveFocus();
    fireEvent.keyDown(field(), { key: "Tab", shiftKey: true });
    expect(last).toHaveFocus();

    fireEvent.keyDown(document, { key: "Escape" });
    expect(screen.queryByRole("dialog", { name: "Recherche" })).toBeNull();
    expect(router.state.location.pathname).toBe("/");
  });

  it("pendant le chargement", async () => {
    stub(["attente"]);
    renderPage("/search?q=pommiers");
    expect(await screen.findByText("Recherche en cours…")).toBeInTheDocument();
  });

  it("un échec se dit et se relance", async () => {
    stub(["erreur", "erreur", "erreur", ANSWER]);
    renderPage("/search?q=pommiers");
    const alert = await screen.findByRole("alert", {}, { timeout: 8000 });
    expect(alert).toHaveTextContent("Impossible de lancer la recherche.");
    fireEvent.click(within(alert).getByRole("button", { name: "Réessayer" }));
    expect(await screen.findByRole("option", { name: /Tailler les pommiers/ }, { timeout: 8000 })).toBeInTheDocument();
  }, 15_000);
});
