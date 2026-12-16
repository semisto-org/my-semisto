import { QueryClientProvider } from "@tanstack/react-query";
import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import type { Recherche, Resultat } from "../api/mySearch";
import { repondreSommaireVide } from "../test/sommaireVide";
import { memoriserVisite } from "../lib/visites";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    active_member: true,
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const BARRE = {
  my_bar: {
    date: "2026-12-14",
    tasks: { today: 0, overdue: 0, week: 0 },
    next_event: null,
    events: [],
    poles: [],
    hours_today: null,
  },
};

const resultat = (id: number, title: string, extra: Partial<Resultat> = {}): Resultat => ({
  id, hub_id: 1, type: "Todo", type_label: "Tâche", title, annule: false, contenant: null, extrait: null,
  projet: { id: 10, name: "Verger des Sources" }, auteur: "Julie Exemple", date: "2026-11-20T10:00:00Z",
  evenement: null, tache: null, ...extra,
});

const REPONSE: Recherche = {
  q: "pommiers", outil: null, tri: "best_match", periode: "last_12_months",
  personne: null, personne_ignoree: false, sans_chats: false, archives: false, hub_id: null, projets: [],
  hubs: [{ id: 1, name: "Semisto Wallonie" }, { id: 2, name: "Semisto Catalunya" }],
  outils: [],
  resultats: [
    resultat(1, "Tailler les pommiers", { contenant: "Hiver", tache: { faite: false, assignes: ["Léa Martin", "Tom Exemple"] } }),
    resultat(2, "Plan de plantation", {
      type: "Message", type_label: "Message", hub_id: 2, projet: { id: 20, name: "Bosc" },
      extrait: [{ texte: "On plante les ", trouve: false }, { texte: "pommiers", trouve: true }, { texte: " en mars.", trouve: false }],
    }),
    resultat(3, "Visite des pommiers", {
      type: "ScheduleEntry", type_label: "Événement", annule: true,
      evenement: { debut: "2026-12-03T13:30:00Z", toute_la_journee: false },
    }),
    resultat(4, "Fête des pommiers", {
      type: "ScheduleEntry", type_label: "Événement",
      evenement: { debut: "2026-12-05T00:00:00+01:00", toute_la_journee: true },
    }),
    resultat(5, "Pommiers greffés", { tache: { faite: true, assignes: [] } }),
  ],
  tronque: false,
  projets_trouves: [],
  conversations: [],
  contacts: [],
  facettes: { personnes: [], projets: [] },
};

const CONVERSATIONS: Recherche["conversations"] = [
  {
    kind: "chat", label: "Ligne de chat", lieu: "Chat · Verger des Sources", auteur: "Julie Exemple", date: "2026-11-21T09:00:00Z", hub_id: 1,
    extrait: [{ texte: "On greffe les ", trouve: false }, { texte: "pommiers", trouve: true }, { texte: " jeudi.", trouve: false }],
    url: "/app/messagerie/canal/77?hub=1&message=900",
  },
  {
    kind: "ping", label: "Message direct", lieu: "Tom Exemple", auteur: "Tom Exemple", date: "2026-11-22T09:00:00Z", hub_id: 2,
    extrait: [{ texte: "Tu passes pour les pommiers ?", trouve: false }],
    url: "/app/messagerie/direct/12?hub=2&message=31",
  },
];

type Reponse = Recherche | "erreur" | "attente";

function stub(reponses: Reponse[] = [REPONSE]) {
  const urls: string[] = [];
  const file = [...reponses];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      if (url.includes("/my/bar")) return Promise.resolve(new Response(JSON.stringify(BARRE), { status: 200 }));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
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

function renderPage(entree: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const champ = () => screen.getByRole("combobox", { name: "Chercher dans tous tes hubs" });

describe("Recherche, en spotlight", () => {
  afterEach(() => {
    vi.unstubAllGlobals();
    window.localStorage.clear();
  });

  it("champ vide : les dernières pages visitées, sans la page en cours, et Entrée en ouvre une", async () => {
    stub();
    // Du plus ancien au plus récent.
    memoriserVisite(1, "/projets/9", "Trop ancien", 0);
    memoriserVisite(1, "/outils/sondages/2", "Journée de greffe", 1);
    memoriserVisite(1, "/projets/5", "Verger des Sources", 2);
    memoriserVisite(1, "/academy/sessions/7", "Focus forêt comestible", 3);
    memoriserVisite(1, "/nulle-part", "Ici même", 4);
    memoriserVisite(2, "/projets/99", "Une autre personne", 5);
    const router = renderPage("/nulle-part");
    fireEvent.click(await screen.findByRole("button", { name: "Recherche" }));
    const groupe = await screen.findByRole("group", { name: "Récemment visités" });
    expect(within(groupe).getAllByRole("option").map((o) => o.textContent)).toEqual(["Focus forêt comestibleAcademy", "Verger des SourcesProjet", "Journée de greffeOutils"]);
    expect(screen.queryByText(/Tape un mot pour chercher/)).toBeNull();
    fireEvent.keyDown(champ(), { key: "Enter" });
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/sessions/7"));
  });

  it("l'adresse /recherche ouvre l'overlay : conseil, focus, aucun appel", () => {
    const urls = stub();
    renderPage("/recherche");
    expect(screen.getByRole("dialog", { name: "Recherche" })).toBeInTheDocument();
    expect(champ()).toHaveFocus();
    expect(screen.getByText(/Tape un mot pour chercher/)).toBeInTheDocument();
    expect(urls).toEqual([]);
  });

  it("taper met ?q= dans l'adresse et interroge l'API, sans quitter l'overlay", async () => {
    const urls = stub();
    const router = renderPage("/recherche");
    fireEvent.change(champ(), { target: { value: " pommiers " } });
    await screen.findByText("Tailler les pommiers");
    expect(router.state.location.pathname).toBe("/recherche");
    await waitFor(() => expect(router.state.location.search).toBe("?q=pommiers"));
    expect(urls.some((u) => u.includes("/api/v1/my/search?q=pommiers"))).toBe(true);
    expect(champ()).toHaveFocus();
  });

  it("depuis une autre page, la loupe ouvre le même overlay sans naviguer", async () => {
    const urls = stub();
    const router = renderPage("/nulle-part");
    fireEvent.click(await screen.findByRole("button", { name: "Recherche" }));
    expect(screen.getByRole("dialog", { name: "Recherche" })).toBeInTheDocument();
    expect(router.state.location.pathname).toBe("/nulle-part");
    fireEvent.change(champ(), { target: { value: "pommiers" } });
    await screen.findByText("Tailler les pommiers");
    expect(router.state.location.pathname).toBe("/nulle-part");
    expect(router.state.location.search).toBe("");
    expect(urls.some((u) => u.includes("/my/search?q=pommiers"))).toBe(true);
  });

  it("les résultats : type, extrait, date, pastille, lien /ouvrir, et le clavier les parcourt", async () => {
    stub();
    renderPage("/recherche?q=pommiers");
    const lien = await screen.findByRole("option", { name: /Tailler les pommiers/ });
    expect(lien.getAttribute("href")).toBe("/ouvrir/recording/1");
    expect(lien).toHaveAttribute("aria-selected", "true");
    expect(within(lien).getByText("Tâche")).toBeInTheDocument();
    expect(within(lien).getByText("Semisto Wallonie")).toBeInTheDocument();
    expect(within(lien).getByText(/Verger des Sources · Hiver · Julie Exemple/)).toBeInTheDocument();
    expect(within(lien).getByText("20 nov. 11h00")).toBeInTheDocument();
    expect(within(lien).getByText(/À faire · Léa Martin, Tom Exemple/)).toBeInTheDocument();

    const faite = screen.getByRole("option", { name: /Pommiers greffés/ });
    expect(within(faite).getByText("Faite")).toBeInTheDocument();
    const message = screen.getByRole("option", { name: /Plan de plantation/ });
    expect(within(message).getByText("pommiers").tagName).toBe("MARK");
    expect(within(message).getByText("Semisto Catalunya")).toBeInTheDocument();
    const annule = screen.getByRole("option", { name: /Visite des pommiers\s*\(annulé\)/ });
    expect(within(annule).getByText("Annulé")).toBeInTheDocument();
    // Un événement : la date complète, année comprise.
    expect(within(annule).getByText("3 décembre 2026 · 14h30")).toBeInTheDocument();
    expect(within(screen.getByRole("option", { name: /Fête des pommiers/ })).getByText("5 décembre 2026 · Toute la journée")).toBeInTheDocument();
    expect(screen.getByRole("status")).toHaveTextContent("5 résultats pour « pommiers ».");
    expect(screen.getByRole("heading", { level: 2, name: "Contenus (5)" })).toBeInTheDocument();

    fireEvent.keyDown(champ(), { key: "ArrowDown" });
    expect(message).toHaveAttribute("aria-selected", "true");
    expect(lien).toHaveAttribute("aria-selected", "false");
    fireEvent.keyDown(champ(), { key: "Home" });
    expect(lien).toHaveAttribute("aria-selected", "true");
  });

  it("les pastilles de type : Tout par défaut, puis un seul type ; le clavier suit la liste filtrée", async () => {
    stub();
    renderPage("/recherche?q=pommiers");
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
    expect(document.activeElement).toBe(champ());

    fireEvent.click(within(types).getByRole("button", { name: /^Tout/ }));
    expect(screen.getAllByRole("option")).toHaveLength(5);
  });

  it("une conversation s'ouvre dans la Messagerie et l'overlay se ferme", async () => {
    stub([{ ...REPONSE, resultats: [], conversations: [CONVERSATIONS[0]!] }]);
    const router = renderPage("/recherche?q=pommiers");
    const chat = await screen.findByRole("option", { name: /Chat · Verger des Sources/ });
    expect(chat.getAttribute("href")).toBe("/messagerie/canal/77?hub=1&message=900");
    expect(within(chat).getByText("pommiers").tagName).toBe("MARK");
    fireEvent.keyDown(champ(), { key: "Enter" });
    await waitFor(() => expect(router.state.location.pathname).toBe("/messagerie/canal/77"));
    expect(router.state.location.search).toBe("?hub=1&message=900");
    expect(screen.queryByRole("dialog", { name: "Recherche" })).toBeNull();
  });

  it("projets, conversations et contacts comptent dans l'annonce", async () => {
    stub([{
      ...REPONSE,
      projets_trouves: [{ id: 10, name: "Verger des Sources", hub_id: 1 }],
      conversations: CONVERSATIONS,
      contacts: [{ id: 3, nom: "Pomme Exemple", email: "pomme@exemple.org", hub_id: 1 }],
    }]);
    renderPage("/recherche?q=pommiers");
    const projet = await screen.findByRole("option", { name: /^Verger des Sources/ });
    expect(projet.getAttribute("href")).toBe("/ouvrir/projet/10");
    expect(screen.getByRole("heading", { name: "Projets (1)" })).toBeInTheDocument();
    expect(screen.getByRole("heading", { name: "Conversations (2)" })).toBeInTheDocument();
    expect(screen.getByRole("option", { name: /Message direct/ })).toHaveAttribute("href", "/messagerie/direct/12?hub=2&message=31");
    expect(screen.getByText("Pomme Exemple")).toBeInTheDocument();
    expect(screen.getByText("pomme@exemple.org")).toBeInTheDocument();
    expect(screen.getByRole("status")).toHaveTextContent("9 résultats pour « pommiers ».");
  });

  it("au plafond, invite à préciser ; un seul hub n'affiche pas de pastille", async () => {
    stub([{ ...REPONSE, tronque: true, hubs: [{ id: 1, name: "Semisto Wallonie" }] }]);
    renderPage("/recherche?q=pommiers");
    expect(await screen.findByText("5 premiers résultats, précise ta recherche.")).toBeInTheDocument();
    expect(screen.getByRole("status")).toHaveTextContent("5 premiers résultats pour « pommiers », précise ta recherche.");
    expect(screen.queryByText("Semisto Wallonie")).not.toBeInTheDocument();
  });

  it("aucun résultat propose toute la période, et les filtres de l'adresse partent dans l'appel", async () => {
    const urls = stub([{ ...REPONSE, resultats: [] }]);
    const router = renderPage("/recherche?q=pommiers&outil=todos&archives=1");
    expect(await screen.findByText(/Aucun résultat pour «\s*pommiers\s*» avec ces filtres/)).toBeInTheDocument();
    expect(urls.find((u) => u.includes("/my/search"))).toContain("outil=todos");
    expect(urls.find((u) => u.includes("/my/search"))).toContain("archives=1");
    expect(screen.getByText(/Filtres de l'adresse appliqués/)).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Chercher sur toute la période" }));
    await waitFor(() => expect(router.state.location.search).toContain("periode=all_time"));
    expect(router.state.location.search).toContain("outil=todos");
    fireEvent.click(screen.getByRole("button", { name: "Effacer les filtres" }));
    await waitFor(() => expect(router.state.location.search).toBe("?q=pommiers"));
  });

  it("Échap ferme l'overlay et quitte l'adresse /recherche ; Tab boucle dans le dialogue", async () => {
    stub();
    const router = renderPage("/recherche?q=pommiers");
    await screen.findByRole("option", { name: /Tailler les pommiers/ });
    const dialogue = screen.getByRole("dialog", { name: "Recherche" });
    // Le dernier élément du dialogue : la dernière pastille de type.
    const boutons = within(dialogue).getAllByRole("button");
    const dernier = boutons[boutons.length - 1]!;
    expect(dernier).toHaveTextContent("Événement");
    dernier.focus();
    fireEvent.keyDown(dialogue, { key: "Tab" });
    expect(champ()).toHaveFocus();
    fireEvent.keyDown(champ(), { key: "Tab", shiftKey: true });
    expect(dernier).toHaveFocus();

    fireEvent.keyDown(document, { key: "Escape" });
    expect(screen.queryByRole("dialog", { name: "Recherche" })).toBeNull();
    expect(router.state.location.pathname).toBe("/");
  });

  it("pendant le chargement", async () => {
    stub(["attente"]);
    renderPage("/recherche?q=pommiers");
    expect(await screen.findByText("Recherche en cours…")).toBeInTheDocument();
  });

  it("un échec se dit et se relance", async () => {
    stub(["erreur", "erreur", "erreur", REPONSE]);
    renderPage("/recherche?q=pommiers");
    const alerte = await screen.findByRole("alert", {}, { timeout: 8000 });
    expect(alerte).toHaveTextContent("Impossible de lancer la recherche.");
    fireEvent.click(within(alerte).getByRole("button", { name: "Réessayer" }));
    expect(await screen.findByRole("option", { name: /Tailler les pommiers/ }, { timeout: 8000 })).toBeInTheDocument();
  }, 15_000);
});
