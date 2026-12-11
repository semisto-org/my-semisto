import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import type { Recherche, Resultat } from "../api/mySearch";
import { repondreSommaireVide } from "../test/sommaireVide";
import { attendreFocus } from "../test/attentes";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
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
  facettes: {
    personnes: [{ id: 5, name: "Julie Exemple" }, { id: 6, name: "Tom Exemple" }],
    projets: [{ id: 10, name: "Verger des Sources", hub_id: 1 }, { id: 20, name: "Bosc", hub_id: 2 }],
  },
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
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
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

describe("Recherche", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("sans requête : un conseil, le champ a le focus, aucun appel", () => {
    const urls = stub();
    renderPage("/recherche");
    const champ = screen.getByRole("searchbox", { name: "Chercher dans tous tes hubs" });
    expect(champ).toHaveFocus();
    expect(screen.getByText(/Tape un mot pour chercher/)).toBeInTheDocument();
    expect(urls).toEqual([]);
  });

  it("soumettre met à jour ?q= et le focus reste dans le champ", async () => {
    const urls = stub();
    const router = renderPage("/recherche");
    const champ = screen.getByRole("searchbox", { name: "Chercher dans tous tes hubs" });
    fireEvent.change(champ, { target: { value: " pommiers " } });
    fireEvent.submit(champ.closest("form")!);
    await screen.findByText("Tailler les pommiers");
    expect(router.state.location.search).toBe("?q=pommiers");
    expect(champ).toHaveFocus();
    expect(urls[0]).toContain("/api/v1/my/search?q=pommiers");
  });

  it("les résultats : type, titre, extrait surligné, projet, date, pastille de hub, lien étiré vers /ouvrir", async () => {
    stub();
    renderPage("/recherche?q=pommiers");
    const lien = await screen.findByRole("link", { name: "Tailler les pommiers" });
    expect(lien.getAttribute("href")).toBe("/ouvrir/recording/1");
    const ligne = lien.closest("li")!;
    expect(within(ligne).getByText("Tâche")).toBeInTheDocument();
    expect(within(ligne).getByText("Semisto Wallonie")).toBeInTheDocument();
    expect(within(ligne).getByText(/Verger des Sources · Hiver · Julie Exemple/)).toBeInTheDocument();
    expect(within(ligne).getByText("20 nov. 11h00")).toBeInTheDocument();
    expect(within(ligne).getByText(/À faire · Léa Martin, Tom Exemple/)).toBeInTheDocument();
    expect(within(ligne).queryByRole("checkbox")).not.toBeInTheDocument();
    const faite = screen.getByRole("link", { name: "Pommiers greffés" }).closest("li")!;
    expect(within(faite).getByText("Faite")).toBeInTheDocument();

    const message = screen.getByRole("link", { name: "Plan de plantation" }).closest("li")!;
    expect(within(message).getByText("pommiers").tagName).toBe("MARK");
    expect(within(message).getByText("Semisto Catalunya")).toBeInTheDocument();

    const annule = screen.getByRole("link", { name: /^Visite des pommiers\s*\(annulé\)$/ }).closest("li")!;
    expect(within(annule).getByText("Annulé")).toBeInTheDocument();
    expect(within(annule).getByText("3 déc. 14h30")).toBeInTheDocument();
    const fete = screen.getByRole("link", { name: "Fête des pommiers" }).closest("li")!;
    expect(within(fete).getByText("5 décembre 2026 · Toute la journée")).toBeInTheDocument();

    expect(screen.getByRole("status")).toHaveTextContent("5 résultats pour « pommiers ».");
    expect(screen.queryByText(/premiers résultats/)).not.toBeInTheDocument();
    expect(within(message).getByText("pommiers")).toHaveClass("font-bold");
    expect(screen.getByRole("button", { name: "Chats" })).toBeInTheDocument();
    // Les quatre sections de la v1, avec leurs comptes.
    expect(screen.getByRole("heading", { level: 2, name: "Contenus (5)" })).toBeInTheDocument();
    expect(screen.getByRole("heading", { level: 2, name: "Projets (0)" })).toBeInTheDocument();
    expect(screen.getByRole("heading", { level: 2, name: "Contacts (0)" })).toBeInTheDocument();
    expect(screen.queryByRole("heading", { name: /^Conversations/ })).not.toBeInTheDocument();
  });

  it("au plafond : invite à préciser", async () => {
    stub([{ ...REPONSE, tronque: true }]);
    renderPage("/recherche?q=pommiers");
    expect(await screen.findByText("5 premiers résultats, précise ta recherche.")).toBeInTheDocument();
    expect(screen.getByRole("status")).toHaveTextContent("5 premiers résultats pour « pommiers », précise ta recherche.");
  });

  it("un seul hub : pas de pastille de hub", async () => {
    stub([{ ...REPONSE, hubs: [{ id: 1, name: "Semisto Wallonie" }] }]);
    renderPage("/recherche?q=pommiers");
    await screen.findByText("Tailler les pommiers");
    expect(screen.queryByText("Semisto Wallonie")).not.toBeInTheDocument();
  });

  it("les facettes passent dans l'URL et l'appel", async () => {
    const urls = stub();
    const router = renderPage("/recherche?q=pommiers");
    await screen.findByText("Tailler les pommiers");
    fireEvent.click(screen.getByRole("button", { name: "Tâches" }));
    await waitFor(() => expect(router.state.location.search).toBe("?q=pommiers&outil=todos"));
    expect(screen.getByRole("button", { name: "Tâches" })).toHaveAttribute("aria-pressed", "true");
    fireEvent.click(screen.getByRole("button", { name: "Plus récents" }));
    fireEvent.click(screen.getByRole("button", { name: "Tout" }));
    await waitFor(() => expect(urls.at(-1)).toContain("tri=most_recent&periode=all_time&outil=todos"));
  });

  it("aucun résultat", async () => {
    stub([{ ...REPONSE, resultats: [] }]);
    renderPage("/recherche?q=pommiers");
    expect(await screen.findByText(/Aucun résultat pour « pommiers » avec ces filtres\./)).toBeInTheDocument();
    expect(screen.getByRole("status")).toHaveTextContent("Aucun résultat pour « pommiers ».");
  });

  it("pendant le chargement", async () => {
    stub(["attente"]);
    renderPage("/recherche?q=pommiers");
    expect(await screen.findByText("Recherche en cours…")).toBeInTheDocument();
  });

  it("Réessayer : nouvel échec, le focus reste sur le bouton et le message change ; succès, le focus va au titre", async () => {
    // 3 essais par chargement (réessais de TanStack Query sur une erreur 500).
    stub(["erreur", "erreur", "erreur", "erreur", "erreur", "erreur", REPONSE]);
    renderPage("/recherche?q=pommiers");
    const alerte = await screen.findByRole("alert", {}, { timeout: 5000 });
    expect(alerte).toHaveTextContent("Impossible de lancer la recherche.");
    const bouton = within(alerte).getByRole("button", { name: "Réessayer" });
    bouton.focus();
    fireEvent.click(bouton);
    expect(await within(alerte).findByText("Recherche en cours…")).toBeInTheDocument();
    expect(alerte).toHaveAttribute("aria-busy", "true");
    expect(await within(alerte).findByText(/La recherche échoue encore/, {}, { timeout: 5000 })).toBeInTheDocument();
    expect(within(alerte).getByRole("button", { name: "Réessayer" })).toHaveFocus();

    fireEvent.click(within(alerte).getByRole("button", { name: "Réessayer" }));
    await screen.findByText("Tailler les pommiers");
    await attendreFocus("heading", { level: 1, name: "Recherche" });
  }, 15_000);

  it("le retour arrière ramène à la recherche précédente, champ compris", async () => {
    stub();
    const router = renderPage("/recherche?q=pommiers");
    await screen.findByText("Tailler les pommiers");
    const champ = screen.getByRole("searchbox", { name: "Chercher dans tous tes hubs" });
    fireEvent.change(champ, { target: { value: "poiriers" } });
    fireEvent.submit(champ.closest("form")!);
    await waitFor(() => expect(router.state.location.search).toBe("?q=poiriers"));
    await router.navigate(-1);
    await waitFor(() => expect(champ).toHaveValue("pommiers"));
    expect(router.state.location.search).toBe("?q=pommiers");
  });

  it("aucun résultat sur 12 mois : chercher sur toute la période", async () => {
    stub([{ ...REPONSE, resultats: [] }]);
    const router = renderPage("/recherche?q=pommiers");
    fireEvent.click(await screen.findByRole("button", { name: "Chercher sur toute la période" }));
    await waitFor(() => expect(router.state.location.search).toBe("?q=pommiers&periode=all_time"));
  });

  it("sous sm, tri et période se replient derrière un bouton", async () => {
    stub();
    renderPage("/recherche?q=pommiers");
    const bascule = await screen.findByRole("button", { name: /^Tri et période\s*: Pertinence · 12 mois$/ });
    expect(bascule).toHaveAttribute("aria-expanded", "false");
    fireEvent.click(bascule);
    expect(bascule).toHaveAttribute("aria-expanded", "true");
    expect(document.getElementById("reglages-recherche")).toHaveClass("flex");
  });

  it("les projets, les conversations et les contacts : leurs sections, leurs liens", async () => {
    stub([{
      ...REPONSE,
      projets_trouves: [{ id: 10, name: "Verger des Sources", hub_id: 1 }],
      conversations: CONVERSATIONS,
      contacts: [{ id: 3, nom: "Pomme Exemple", email: "pomme@exemple.org", hub_id: 1 }],
    }]);
    renderPage("/recherche?q=pommiers");
    const projet = await screen.findByRole("link", { name: "Verger des Sources" });
    expect(projet.getAttribute("href")).toBe("/ouvrir/projet/10");
    expect(screen.getByRole("heading", { level: 2, name: "Projets (1)" })).toBeInTheDocument();

    expect(screen.getByRole("heading", { level: 2, name: "Conversations (2)" })).toBeInTheDocument();
    const chat = screen.getByRole("link", { name: "Chat · Verger des Sources" });
    // Le routeur de l'app porte la base /app : ici, sans base, le lien est relatif à elle.
    expect(chat.getAttribute("href")).toBe("/messagerie/canal/77?hub=1&message=900");
    const ligneChat = chat.closest("li")!;
    expect(within(ligneChat).getByText("Ligne de chat")).toBeInTheDocument();
    expect(within(ligneChat).getByText("pommiers").tagName).toBe("MARK");
    const ping = screen.getByRole("link", { name: "Tom Exemple" });
    expect(ping.getAttribute("href")).toBe("/messagerie/direct/12?hub=2&message=31");
    expect(within(ping.closest("li")!).getByText("Message direct")).toBeInTheDocument();
    // Plusieurs hubs mélangés : la pastille dit lequel.
    expect(within(ping.closest("li")!).getByText("Semisto Catalunya")).toBeInTheDocument();

    expect(screen.getByRole("heading", { level: 2, name: "Contacts (1)" })).toBeInTheDocument();
    expect(screen.getByText("Pomme Exemple")).toBeInTheDocument();
    expect(screen.getByText("pomme@exemple.org")).toBeInTheDocument();
    expect(screen.getByRole("status")).toHaveTextContent("9 résultats pour « pommiers ».");
  });

  it("une conversation s'ouvre dans la Messagerie sans quitter l'app (lien du routeur, sans /app)", async () => {
    stub([{ ...REPONSE, resultats: [], conversations: [CONVERSATIONS[0]!] }]);
    const router = renderPage("/recherche?q=pommiers");
    fireEvent.click(await screen.findByRole("link", { name: "Chat · Verger des Sources" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/messagerie/canal/77"));
    expect(router.state.location.search).toBe("?hub=1&message=900");
  });

  it("seules les conversations : pas de « aucun résultat », et les autres sections disent qu'elles sont vides", async () => {
    stub([{ ...REPONSE, resultats: [], conversations: [CONVERSATIONS[0]!] }]);
    renderPage("/recherche?q=pommiers");
    await screen.findByRole("heading", { level: 2, name: "Conversations (1)" });
    expect(screen.queryByText(/Aucun résultat pour «/)).not.toBeInTheDocument();
    expect(screen.getByText("Aucun résultat pour ces filtres.")).toBeInTheDocument();
    expect(screen.getByText("Aucun projet.")).toBeInTheDocument();
    expect(screen.getByText("Aucun contact.")).toBeInTheDocument();
  });

  it("le filtre par personne est une liste cherchable, passe dans l'URL et l'appel", async () => {
    const urls = stub();
    const router = renderPage("/recherche?q=pommiers");
    await screen.findByText("Tailler les pommiers");
    const champ = screen.getByRole("combobox", { name: "Auteur" });
    expect(champ).toHaveValue("Tout le monde");
    fireEvent.click(champ);
    fireEvent.change(champ, { target: { value: "tom" } });
    expect(screen.getAllByRole("option").map((o) => o.textContent)).toEqual(["Tom Exemple"]);
    fireEvent.click(screen.getByRole("option", { name: "Tom Exemple" }));
    await waitFor(() => expect(router.state.location.search).toBe("?q=pommiers&personne=6"));
    await waitFor(() => expect(urls.at(-1)).toContain("personne=6"));
    // Le focus reste dans le champ de la liste, jamais sur le corps de la page.
    expect(document.activeElement).not.toBe(document.body);
  });

  it("une personne inconnue de ces hubs : le filtre est ignoré, et l'écran le dit", async () => {
    stub([{ ...REPONSE, personne: null, personne_ignoree: true }]);
    renderPage("/recherche?q=pommiers&personne=999");
    expect(await screen.findByText(/Cette personne n'est pas dans les hubs de la recherche/)).toBeInTheDocument();
    expect(screen.getByRole("combobox", { name: "Auteur" })).toHaveValue("Tout le monde");
  });

  it("masquer les chats, inclure les archivés : deux boutons à bascule, dans l'URL et l'appel", async () => {
    const urls = stub();
    const router = renderPage("/recherche?q=pommiers");
    await screen.findByText("Tailler les pommiers");
    const chats = screen.getByRole("button", { name: "Masquer les chats et les messages directs" });
    const archives = screen.getByRole("button", { name: "Inclure les archivés" });
    expect(chats).toHaveAttribute("aria-pressed", "false");
    fireEvent.click(chats);
    fireEvent.click(archives);
    await waitFor(() => expect(router.state.location.search).toBe("?q=pommiers&sans_chats=1&archives=1"));
    expect(screen.getByRole("button", { name: "Masquer les chats et les messages directs" })).toHaveAttribute("aria-pressed", "true");
    await waitFor(() => expect(urls.at(-1)).toContain("sans_chats=1&archives=1"));
    fireEvent.click(screen.getByRole("button", { name: "Masquer les chats et les messages directs" }));
    await waitFor(() => expect(router.state.location.search).toBe("?q=pommiers&archives=1"));
  });

  it("la facette Chats passe dans l'URL", async () => {
    stub();
    const router = renderPage("/recherche?q=pommiers");
    await screen.findByText("Tailler les pommiers");
    fireEvent.click(screen.getByRole("button", { name: "Chats" }));
    await waitFor(() => expect(router.state.location.search).toBe("?q=pommiers&outil=chats"));
  });

  it("les projets : une liste cherchable les ajoute, des puces les retirent, le focus ne tombe jamais sur le corps", async () => {
    const urls = stub([
      REPONSE,
      { ...REPONSE, projets: [{ id: 10, name: "Verger des Sources" }] },
      { ...REPONSE, projets: [{ id: 10, name: "Verger des Sources" }] },
      REPONSE,
    ]);
    const router = renderPage("/recherche?q=pommiers");
    await screen.findByText("Tailler les pommiers");
    const liste = screen.getByRole("combobox", { name: "Projet" });
    expect(liste).toHaveValue("Tous les projets");
    fireEvent.click(liste);
    fireEvent.click(screen.getByRole("option", { name: "Verger des Sources (Semisto Wallonie)" }));
    await waitFor(() => expect(router.state.location.search).toBe("?q=pommiers&projets=10"));
    await waitFor(() => expect(urls.at(-1)).toContain("projets=10"));
    const retirer = await screen.findByRole("button", { name: "Retirer le projet Verger des Sources" });
    expect(retirer.className).toContain("min-h-11");
    fireEvent.click(retirer);
    await waitFor(() => expect(router.state.location.search).toBe("?q=pommiers"));
    expect(document.activeElement).not.toBe(document.body);
    expect(screen.getByRole("searchbox", { name: "Chercher dans tous tes hubs" })).toHaveFocus();
  });

  it("ajouter le dernier projet disponible garde la liste en place et ne perd pas la première puce (deux choix rapides)", async () => {
    // Les réponses restent « sans projet retenu » : seule l'URL fait foi pour construire la liste.
    const urls = stub([REPONSE]);
    const router = renderPage("/recherche?q=pommiers");
    await screen.findByText("Tailler les pommiers");
    const liste = screen.getByRole("combobox", { name: "Projet" });
    liste.focus();
    fireEvent.click(liste);
    fireEvent.click(screen.getByRole("option", { name: "Verger des Sources (Semisto Wallonie)" }));
    await waitFor(() => expect(router.state.location.search).toBe("?q=pommiers&projets=10"));
    expect(document.activeElement).not.toBe(document.body);
    const encore = screen.getByRole("combobox", { name: "Projet" });
    encore.focus();
    fireEvent.click(encore);
    fireEvent.click(screen.getByRole("option", { name: /Bosc/ }));
    await waitFor(() => expect(router.state.location.search).toBe("?q=pommiers&projets=10%2C20"));
    await waitFor(() => expect(urls.at(-1)).toContain("projets=10%2C20"));
    expect(document.activeElement).not.toBe(document.body);
    expect(screen.getByRole("combobox", { name: "Projet" })).toBeInTheDocument();
  });

  it("ajouter le dernier projet disponible (réponses qui retiennent les projets) garde la liste et le focus", async () => {
    const urls = stub([
      REPONSE,
      { ...REPONSE, projets: [{ id: 10, name: "Verger des Sources" }] },
      { ...REPONSE, projets: [{ id: 10, name: "Verger des Sources" }, { id: 20, name: "Bosc" }] },
    ]);
    const router = renderPage("/recherche?q=pommiers");
    await screen.findByText("Tailler les pommiers");
    const liste = screen.getByRole("combobox", { name: "Projet" });
    liste.focus();
    fireEvent.click(liste);
    fireEvent.click(screen.getByRole("option", { name: "Verger des Sources (Semisto Wallonie)" }));
    await waitFor(() => expect(urls.length).toBe(2));
    await screen.findByRole("button", { name: "Retirer le projet Verger des Sources" });
    expect(document.activeElement).not.toBe(document.body);
    const encore = screen.getByRole("combobox", { name: "Projet" });
    encore.focus();
    fireEvent.click(encore);
    fireEvent.click(screen.getByRole("option", { name: /Bosc/ }));
    await waitFor(() => expect(urls.length).toBe(3));
    await screen.findByRole("button", { name: "Retirer le projet Bosc" });
    await waitFor(() => expect(router.state.location.search).toBe("?q=pommiers&projets=10%2C20"));
    expect(document.activeElement).not.toBe(document.body);
    expect(screen.getByRole("combobox", { name: "Projet" })).toBeInTheDocument();
  });

  it("les projets de l'URL sont bornés aux ids valides et ⌘ + Entrée cherche dans tous les projets", async () => {
    const urls = stub([{ ...REPONSE, projets: [{ id: 10, name: "Verger des Sources" }] }]);
    const router = renderPage("/recherche?q=pommiers&projets=10,x,<script>,20");
    await screen.findByRole("button", { name: "Retirer le projet Verger des Sources" });
    expect(urls[0]).toContain("projets=10%2C20");
    const champ = screen.getByRole("searchbox", { name: "Chercher dans tous tes hubs" });
    fireEvent.keyDown(champ, { key: "Enter", metaKey: true });
    await waitFor(() => expect(router.state.location.search).toBe("?q=pommiers"));
  });

  it("un seul hub : pas de sélecteur de hub ; plusieurs : la liste cherchable restreint à un hub", async () => {
    stub([{ ...REPONSE, hubs: [{ id: 1, name: "Semisto Wallonie" }] }]);
    renderPage("/recherche?q=pommiers");
    await screen.findByText("Tailler les pommiers");
    expect(screen.queryByRole("combobox", { name: "Hub" })).not.toBeInTheDocument();
    cleanup();
    vi.unstubAllGlobals();

    const urls = stub();
    const router = renderPage("/recherche?q=pommiers");
    await screen.findByText("Tailler les pommiers");
    const hub = screen.getByRole("combobox", { name: "Hub" });
    expect(hub).toHaveValue("Tous mes hubs");
    fireEvent.click(hub);
    fireEvent.click(screen.getByRole("option", { name: "Semisto Catalunya" }));
    await waitFor(() => expect(router.state.location.search).toBe("?q=pommiers&hub=2"));
    await waitFor(() => expect(urls.at(-1)).toContain("hub_id=2"));
  });

  it("Effacer les filtres : visible dès qu'un filtre s'écarte du défaut, garde la requête, rend le focus au champ", async () => {
    stub();
    const router = renderPage("/recherche?q=pommiers");
    await screen.findByText("Tailler les pommiers");
    expect(screen.queryByRole("button", { name: "Effacer les filtres" })).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Inclure les archivés" }));
    fireEvent.click(await screen.findByRole("button", { name: "Effacer les filtres" }));
    await waitFor(() => expect(router.state.location.search).toBe("?q=pommiers"));
    expect(screen.queryByRole("button", { name: "Effacer les filtres" })).not.toBeInTheDocument();
    expect(screen.getByRole("searchbox", { name: "Chercher dans tous tes hubs" })).toHaveFocus();
  });

  it("aucun résultat nulle part : le bouton « toute la période » rend le focus au titre", async () => {
    stub([{ ...REPONSE, resultats: [] }]);
    renderPage("/recherche?q=pommiers");
    fireEvent.click(await screen.findByRole("button", { name: "Chercher sur toute la période" }));
    await attendreFocus("heading", { level: 1, name: "Recherche" });
  });
});
