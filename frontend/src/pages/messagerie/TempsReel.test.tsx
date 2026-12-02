import { QueryClientProvider, type QueryClient } from "@tanstack/react-query";
import { act, cleanup, fireEvent, render, renderHook, screen, waitFor } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { RAFRAICHIR, type Fenetre, type Message, type Sommaire } from "../../api/messagerie";
import { remplacerConsommateur, type Consommateur, type Rappels } from "../../lib/cable";
import { ECRIT_PENDANT, noterEcriture, oublierEcritures, phraseEcrit, useEcrivent } from "./TempsReel";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const SOMMAIRE: Sommaire = {
  hub: { id: 1, name: "Semisto Wallonie" },
  non_lus: [],
  favoris: [{ lieu: "canal", id: 40, nom: "Verger d'Erpent", projet_id: 4, non_lus: 0, sourdine: false }],
  qg: null,
  sections: [],
  directs: [{ lieu: "direct", id: 9, nom: "Julie", groupe: false, participants: [{ id: 2, name: "Julie Exemple" }], non_lus: 0, sourdine: false }],
  aucun_canal: false,
  aucun_direct: false,
  gardes_a_traiter: 0,
  fils_non_lus: null,
};

const msg = (id: number, corps: string): Message => ({
  id, corps, corps_html: `<p>${corps}</p>`, corps_edition: null, auteur: { id: 2, name: "Julie Exemple" }, mien: false, created_at: `2026-12-01T10:${String(id).padStart(2, "0")}:00Z`,
  reponses: 0, fil_de: null, fil_racine_id: null, derniers_repondants: [], derniere_reponse_at: null, garde_id: null, fichiers: [], note_vocale: null,
  boosts: [], reponse_a: null, editable: false, destroyable: false, apercus: [], apercu_masquable: false,
});

const FIL: Fenetre = {
  conversation: { lieu: "canal", id: 40, nom: "Verger d'Erpent", projet: { id: 4, name: "Verger d'Erpent" }, archive: false, lecture_seule: false, sourdine: false, v1: "/ouvrir/salon/40" },
  messages: [msg(11, "On plante samedi ?")],
  plus_anciens: false,
  frontiere_id: null,
};

// Un faux consommateur Action Cable : il garde les abonnements, et le test
// joue le serveur en appelant leurs rappels.
type Abo = { identifiant: Record<string, unknown>; rappels: Rappels; ferme: boolean };
class Faux implements Consommateur {
  abonnements: Abo[] = [];
  abonner(identifiant: Record<string, unknown>, rappels: Rappels) {
    const a: Abo = { identifiant, rappels, ferme: false };
    this.abonnements.push(a);
    return { fermer: () => void (a.ferme = true) };
  }
  get ouverts() {
    return this.abonnements.filter((a) => !a.ferme);
  }
  get courant() {
    const o = this.ouverts;
    expect(o).toHaveLength(1);
    return o[0]!;
  }
}

type Appel = { url: string; method: string };

function stub(fil: Fenetre = FIL) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      appels.push({ url, method });
      const ok = (corps: unknown) => Promise.resolve(new Response(JSON.stringify(corps), { status: 200 }));
      if (url.endsWith("/me")) return ok(ME);
      if (url.endsWith("/my/messaging")) return ok({ messagerie: structuredClone(SOMMAIRE) });
      if (url.endsWith("/read") || url.endsWith("/typing")) return Promise.resolve(new Response(null, { status: 204 }));
      if (url.endsWith("/mentionables")) return ok({ mentionnables: [] });
      return ok(structuredClone(fil));
    }),
  );
  return appels;
}

function renderPage(entree: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  const client = makeQueryClient();
  render(
    <QueryClientProvider client={client}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return { router, client };
}

// Le relevé périodique d'une requête, tel que TanStack Query l'applique.
const releve = (client: QueryClient, cle: unknown[]) => client.getQueryCache().find({ queryKey: cle, exact: true })?.observers[0]?.options.refetchInterval;
const lus = (appels: Appel[], fin: string) => appels.filter((a) => a.method === "GET" && a.url.split("?")[0]!.endsWith(fin)).length;

describe("Messagerie : le temps réel", () => {
  let faux: Faux;
  beforeEach(() => {
    window.localStorage.clear();
    faux = new Faux();
    remplacerConsommateur(faux);
  });
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    oublierEcritures();
    remplacerConsommateur({ abonner: () => ({ fermer: () => {} }) });
  });

  it("s'abonne à la colonne du hub et à la conversation ouverte ; changer de conversation change d'abonnement", async () => {
    stub();
    const { router } = renderPage("/messagerie/canal/40");
    await screen.findByRole("heading", { level: 2, name: /Verger d'Erpent/ });
    await waitFor(() => expect(faux.courant.identifiant).toEqual({ channel: "MessagerieChannel", hub_id: 1, lieu: "canal", id: 40 }));

    await act(() => router.navigate("/messagerie/direct/9"));
    await waitFor(() => expect(faux.courant.identifiant).toEqual({ channel: "MessagerieChannel", hub_id: 1, lieu: "direct", id: 9 }));
    expect(faux.abonnements[0]!.ferme).toBe(true);

    await act(() => router.navigate("/messagerie"));
    await waitFor(() => expect(faux.courant.identifiant).toEqual({ channel: "MessagerieChannel", hub_id: 1 }));
  });

  it("le relevé toutes les 10 s s'arrête à la connexion, repart à la coupure, s'arrête de nouveau à la reconnexion", async () => {
    stub();
    const { client } = renderPage("/messagerie/canal/40");
    await screen.findByRole("heading", { level: 2, name: /Verger d'Erpent/ });
    const fil = ["messagerie", "session", "fil", "canal", 40];
    const sommaire = ["messagerie", "session", "sommaire"];
    await waitFor(() => expect(faux.ouverts).toHaveLength(1));
    expect(releve(client, fil)).toBe(RAFRAICHIR);

    act(() => faux.courant.rappels.connecte?.());
    await waitFor(() => expect(releve(client, fil)).toBe(false));
    expect(releve(client, sommaire)).toBe(false);

    act(() => faux.courant.rappels.deconnecte?.());
    await waitFor(() => expect(releve(client, fil)).toBe(RAFRAICHIR));
    expect(releve(client, sommaire)).toBe(RAFRAICHIR);

    act(() => faux.courant.rappels.connecte?.());
    await waitFor(() => expect(releve(client, fil)).toBe(false));
  });

  it("un refus du serveur laisse le relevé périodique en place", async () => {
    stub();
    const { client } = renderPage("/messagerie/canal/40");
    await screen.findByRole("heading", { level: 2, name: /Verger d'Erpent/ });
    await waitFor(() => expect(faux.ouverts).toHaveLength(1));
    act(() => faux.courant.rappels.refuse?.());
    expect(releve(client, ["messagerie", "session", "fil", "canal", 40])).toBe(RAFRAICHIR);
  });

  it("un signal « message » relit la conversation ; un signal « colonne » relit la colonne ; la reconnexion rattrape tout", async () => {
    const appels = stub();
    renderPage("/messagerie/canal/40");
    await screen.findByText("On plante samedi ?");
    await waitFor(() => expect(faux.ouverts).toHaveLength(1));
    act(() => faux.courant.rappels.connecte?.());
    await waitFor(() => expect(lus(appels, "/channels/40")).toBeGreaterThanOrEqual(2));

    const fil0 = lus(appels, "/channels/40");
    const sommaire0 = lus(appels, "/my/messaging");
    act(() => faux.courant.rappels.recu({ type: "message", quoi: "cree", id: 12, racine_id: null, dans_le_flux: true }));
    await waitFor(() => expect(lus(appels, "/channels/40")).toBe(fil0 + 1));
    expect(lus(appels, "/my/messaging")).toBe(sommaire0);

    act(() => faux.courant.rappels.recu({ type: "colonne" }));
    await waitFor(() => expect(lus(appels, "/my/messaging")).toBe(sommaire0 + 1));
  });

  it("« … écrit » : affiché à l'écran, annoncé une fois par personne, pas à chaque signal", async () => {
    stub();
    renderPage("/messagerie/canal/40");
    await screen.findByText("On plante samedi ?");
    await waitFor(() => expect(faux.ouverts).toHaveLength(1));
    const recu = (qui: { id: number; name: string }, id = 40) => act(() => faux.courant.rappels.recu({ type: "ecrit", lieu: "canal", id, qui }));

    // Une autre conversation : rien ici.
    recu({ id: 2, name: "Julie Exemple" }, 41);
    expect(screen.getByTestId("ecrit")).toHaveTextContent("");

    recu({ id: 2, name: "Julie Exemple" });
    expect(screen.getByTestId("ecrit")).toHaveTextContent("Julie Exemple écrit…");
    expect(screen.getByTestId("ecrit")).toHaveAttribute("aria-hidden", "true");
    expect(screen.getByTestId("annonce-ecrit")).toHaveTextContent("Julie Exemple écrit un message.");

    recu({ id: 3, name: "Malik Exemple" });
    expect(screen.getByTestId("ecrit")).toHaveTextContent("Julie Exemple et Malik Exemple écrivent…");
    expect(screen.getByTestId("annonce-ecrit")).toHaveTextContent("Malik Exemple écrit un message.");

    // Julie continue : l'écran le montre, le lecteur d'écran n'est pas relancé.
    recu({ id: 2, name: "Julie Exemple" });
    expect(screen.getByTestId("annonce-ecrit")).toHaveTextContent("Malik Exemple écrit un message.");
  });

  it("taper dans le champ signale « écrit » au serveur, au plus une fois toutes les 3 s", async () => {
    const appels = stub();
    renderPage("/messagerie/canal/40");
    const champ = await screen.findByRole("textbox", { name: "Message à Verger d'Erpent" });
    champ.innerHTML = "<p>On</p>";
    fireEvent.input(champ);
    champ.innerHTML = "<p>On y va</p>";
    fireEvent.input(champ);
    await waitFor(() => expect(appels.filter((a) => a.method === "POST" && a.url.endsWith("/my/messaging/channels/40/typing"))).toHaveLength(1));
  });
});

describe("« … écrit » : l'échéance", () => {
  afterEach(() => {
    oublierEcritures();
    vi.useRealTimers();
  });

  it("s'éteint 6 s après le dernier signal", () => {
    vi.useFakeTimers();
    const { result } = renderHook(() => useEcrivent("direct", 9));
    act(() => noterEcriture("direct", 9, { id: 2, name: "Julie Exemple" }));
    expect(result.current).toEqual(["Julie Exemple"]);
    act(() => vi.advanceTimersByTime(ECRIT_PENDANT - 1_000));
    act(() => noterEcriture("direct", 9, { id: 2, name: "Julie Exemple" }));
    act(() => vi.advanceTimersByTime(ECRIT_PENDANT - 1_000));
    expect(result.current).toEqual(["Julie Exemple"]);
    act(() => vi.advanceTimersByTime(1_000));
    expect(result.current).toEqual([]);
  });

  it("la phrase visible", () => {
    expect(phraseEcrit([])).toBe("");
    expect(phraseEcrit(["Julie"])).toBe("Julie écrit…");
    expect(phraseEcrit(["Julie", "Malik"])).toBe("Julie et Malik écrivent…");
    expect(phraseEcrit(["Julie", "Malik", "Sam"])).toBe("Plusieurs personnes écrivent…");
  });
});
