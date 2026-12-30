import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { EntreeActivite, JourMonActivite, MonActivite } from "../api/myActivity";
import { attendreFocus } from "../test/attentes";
import { renderPage } from "../test/hubSettings";
import { repondreSommaireVide } from "../test/sommaireVide";

const entree = (id: string, phrase: string, extra: Partial<EntreeActivite> = {}): EntreeActivite => ({
  id,
  at: "2026-12-03T10:00:00Z",
  heure: "il y a 2 heures",
  phrase,
  contexte: "Jardin des Tilleuls",
  extrait: null,
  lien: { v1: `/ouvrir/recording/${id.slice(1)}` },
  elements: [],
  ...extra,
});
const jour = (date: string, entrees: EntreeActivite[], extra: Partial<JourMonActivite> = {}): JourMonActivite => ({
  date,
  aujourdhui: false,
  suite: false,
  silence: 0,
  entrees,
  ...extra,
});

const camille = { id: 7, name: "Camille Dubois", display_name: "Camille D.", me: false };

function stub(reponse: (params: URLSearchParams) => MonActivite | null) {
  const appels: URLSearchParams[] = [];
  const personnes: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) {
        return ok({ me: { id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [] } });
      }
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      // Seul le fil d'activité compte : le shell lit aussi d'autres choses de la personne (sa fiche).
      if (url.startsWith("/api/v1/people/") && (url.split("?")[0] ?? "").endsWith("/activity")) {
        const params = new URLSearchParams(url.split("?")[1] ?? "");
        appels.push(params);
        personnes.push(url.split("?")[0] ?? url);
        const r = reponse(params);
        return r ? ok({ person_activity: { ...r, person: r.person ?? camille } }) : ok({ error: { code: "not_found" } }, 404);
      }
      if (url.startsWith("/api/v1/my/activity")) {
        const params = new URLSearchParams(url.split("?")[1] ?? "");
        appels.push(params);
        const r = reponse(params);
        // 403 et non 500 : un 5xx est retenté deux fois par le client de requêtes, et le banc attendrait.
        return r ? ok({ my_activity: r }) : ok({ error: { code: "insufficient_scope" } }, 403);
      }
      return ok({});
    }),
  );
  return { appels, personnes };
}

describe("Mon activité", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("les journées, le silence, la phrase liée, l'extrait et une fournée qui liste ses éléments", async () => {
    stub(() => ({
      jours: [
        jour(
          "2026-12-03",
          [
            entree("e1", "a commenté « Commande BRF »", { lien: { app: "/projects/4/messages/1" }, extrait: "On prend trois mètres cubes." }),
            entree("e2", "a ajouté 2 tâches", {
              lien: null,
              elements: [
                { id: "e3", titre: "Semer les fèves", coche: true, lien: { v1: "/ouvrir/recording/3" } },
                { id: "e4", titre: "Repiquer les choux", coche: false, lien: { v1: "/ouvrir/recording/4" } },
              ],
            }),
          ],
          { aujourdhui: true },
        ),
        jour("2026-11-29", [entree("e5", "a créé la liste « Semis »", { heure: "09:12" })], { silence: 3 }),
      ],
      suite: null,
    }));
    renderPage("/my/activity");
    await attendreFocus("heading", { level: 1, name: "Mon activité" });
    const titres = screen.getAllByRole("heading", { level: 2 }).map((h) => h.textContent);
    expect(titres).toEqual(["Aujourd'hui, jeudi 3 décembre", "dimanche 29 novembre"]);
    expect(screen.getByText("Aucune activité pendant 3 jours")).toBeInTheDocument();

    const commente = screen.getByRole("link", { name: /a commenté « Commande BRF »/ });
    expect(commente).toHaveAttribute("href", "/projects/4/messages/1");
    expect(commente).toHaveTextContent("Jardin des Tilleuls · il y a 2 heures");
    expect(screen.getByTestId("mon-activite-extrait")).toHaveTextContent("On prend trois mètres cubes.");

    // La fournée n'est pas un lien d'ensemble ; chacun de ses éléments l'est, et dit s'il est fait.
    expect(screen.queryByRole("link", { name: /a ajouté 2 tâches/ })).toBeNull();
    const fournee = screen.getByTestId("mon-activite-fournee");
    expect(within(fournee).getByRole("link", { name: "Semer les fèves, faite" })).toHaveAttribute("href", "/ouvrir/recording/3");
    expect(within(fournee).getByRole("link", { name: "Repiquer les choux" })).toHaveAttribute("href", "/ouvrir/recording/4");
    expect(screen.getByRole("link", { name: /a créé la liste « Semis »/ })).toHaveTextContent("09:12");
  });

  it("le filtre part quand on cesse de taper, dit combien de lignes, et dit quand rien ne correspond", async () => {
    const { appels } = stub((p) => {
      const q = p.get("q");
      if (q === "xyz") return { jours: [], suite: null };
      if (q) return { jours: [jour("2026-12-03", [entree("e1", "a créé « Taille des pommiers »")])], suite: null };
      return { jours: [jour("2026-12-03", [entree("e1", "a créé « Taille des pommiers »"), entree("e2", "a créé « Paillage »")])], suite: null };
    });
    renderPage("/my/activity");
    const filtre = await screen.findByLabelText("Filtrer mon activité");
    fireEvent.change(filtre, { target: { value: "pommiers" } });
    await waitFor(() => expect(filtre).toHaveAccessibleDescription("1 ligne pour « pommiers »"));
    expect(screen.getAllByTestId("mon-activite-entree")).toHaveLength(1);
    expect(appels.map((p) => p.get("q"))).toEqual([null, "pommiers"]);

    fireEvent.change(filtre, { target: { value: "xyz" } });
    expect(await screen.findByText("Rien dans ton activité ne correspond à « xyz ».")).toBeInTheDocument();
  });

  it("« Voir plus » ramène la tranche suivante par curseur, recolle la journée coupée et pose le focus sur la première journée arrivée", async () => {
    const curseur = { cursor_at: "2026-12-02T08:00:00.000000Z", cursor_id: 77, after_day: "2026-12-02" };
    const { appels } = stub((p) =>
      p.get("cursor_id")
        ? { jours: [jour("2026-12-02", [entree("e9", "a modifié « Plan »")], { suite: true }), jour("2026-11-30", [entree("e8", "a créé « Plan »")])], suite: null }
        : { jours: [jour("2026-12-02", [entree("e7", "a commenté « Plan »")])], suite: curseur },
    );
    renderPage("/my/activity");
    fireEvent.click(await screen.findByRole("button", { name: "Voir plus" }));
    await attendreFocus("heading", { level: 2, name: "lundi 30 novembre" });
    expect(screen.getAllByRole("heading", { level: 2 })).toHaveLength(2);
    expect(screen.getAllByTestId("mon-activite-entree")).toHaveLength(3);
    expect(screen.queryByRole("button", { name: "Voir plus" })).toBeNull();
    expect(Object.fromEntries(appels[1] ?? [])).toEqual({ cursor_at: curseur.cursor_at, cursor_id: "77", after_day: "2026-12-02" });
  });

  it("un fil vide le dit ; un échec le dit dans une alerte avec « Réessayer »", async () => {
    let echoue = true;
    stub(() => (echoue ? null : { jours: [], suite: null }));
    renderPage("/my/activity");
    const alerte = await screen.findByRole("alert");
    expect(alerte).toHaveTextContent("Impossible de charger ton activité.");
    echoue = false;
    // L'alerte ne porte que la phrase ; « Réessayer » est à côté (ui/Echec).
    fireEvent.click(within(screen.getByTestId("mon-activite-echec")).getByRole("button", { name: "Réessayer" }));
    expect(await screen.findByTestId("mon-activite-vide")).toHaveTextContent("Rien encore");
  });

  it("une première tranche toute à la corbeille (aucun jour, mais une suite) offre « Voir plus », pas l'état vide", async () => {
    const curseur = { cursor_at: "2026-12-02T08:00:00.000000Z", cursor_id: 77, after_day: "2026-12-02" };
    stub((p) => (p.get("cursor_id") ? { jours: [jour("2026-11-30", [entree("e8", "a créé « Plan »")])], suite: null } : { jours: [], suite: curseur }));
    renderPage("/my/activity");
    fireEvent.click(await screen.findByRole("button", { name: "Voir plus" }));
    expect(screen.queryByTestId("mon-activite-vide")).toBeNull();
    await attendreFocus("heading", { level: 2, name: "lundi 30 novembre" });
  });

  it("un deuxième échec de « Voir plus » est redit (une nouvelle alerte)", async () => {
    const curseur = { cursor_at: "2026-12-02T08:00:00.000000Z", cursor_id: 77, after_day: "2026-12-02" };
    stub((p) => (p.get("cursor_id") ? null : { jours: [jour("2026-12-02", [entree("e7", "a commenté « Plan »")])], suite: curseur }));
    renderPage("/my/activity");
    const bouton = await screen.findByRole("button", { name: "Voir plus" });
    fireEvent.click(bouton);
    const premiere = await screen.findByRole("alert");
    expect(premiere).toHaveTextContent("Impossible de charger la suite de ton activité.");
    fireEvent.click(bouton);
    await waitFor(() => expect(screen.getByRole("alert")).not.toBe(premiere));
    expect(screen.getByRole("alert")).toHaveTextContent("Impossible de charger la suite de ton activité.");
  });

  it("si le focus a bougé ailleurs pendant le chargement de la suite, il n'est pas repris", async () => {
    const curseur = { cursor_at: "2026-12-02T08:00:00.000000Z", cursor_id: 77, after_day: "2026-12-02" };
    let livrer: (() => void) | null = null;
    const attente = new Promise<void>((r) => (livrer = r));
    stub((p) => (p.get("cursor_id") ? { jours: [jour("2026-11-30", [entree("e8", "a créé « Plan »")])], suite: null } : { jours: [jour("2026-12-02", [entree("e7", "a commenté « Plan »")])], suite: curseur }));
    const fetchReel = globalThis.fetch;
    vi.stubGlobal("fetch", (url: string, init?: RequestInit) => (url.includes("cursor_id") ? attente.then(() => fetchReel(url, init)) : fetchReel(url, init)));
    renderPage("/my/activity");
    const bouton = await screen.findByRole("button", { name: "Voir plus" });
    bouton.focus();
    fireEvent.click(bouton);
    const filtre = screen.getByLabelText("Filtrer mon activité");
    filtre.focus();
    livrer!();
    expect(await screen.findByRole("heading", { level: 2, name: "lundi 30 novembre" })).toBeInTheDocument();
    await new Promise((r) => setTimeout(r, 50));
    expect(filtre).toHaveFocus();
  });
});

describe("Ce que X a fait récemment", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("lit le fil de la personne dans le hub de l'adresse, la nomme, et mène à ses tâches", async () => {
    const { personnes } = stub(() => ({ jours: [jour("2026-12-03", [entree("e1", "a commenté « Commande BRF »")])], suite: null }));
    renderPage("/people/7/activity?hub=3");
    await attendreFocus("heading", { level: 1, name: "Ce que Camille D. a fait récemment" });
    expect(personnes[0]).toBe("/api/v1/people/7/activity");
    const fetchMock = vi.mocked(fetch);
    const appel = fetchMock.mock.calls.find(([u]) => String(u).startsWith("/api/v1/people/7/activity"));
    expect(new Headers((appel?.[1] as RequestInit | undefined)?.headers).get("X-Hub-Id")).toBe("3");
    expect(screen.getByRole("region", { name: "Activité de Camille D., jour par jour" })).toBeInTheDocument();
    expect(screen.getByLabelText("Filtrer son activité")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Voir les tâches de Camille D." })).toHaveAttribute("href", "/people/7/tasks?hub=3");
  });

  it("le filtre garde le hub dans l'adresse ; un fil vide le dit à la troisième personne", async () => {
    const { appels } = stub((p) => (p.get("q") ? { jours: [], suite: null } : { jours: [jour("2026-12-03", [entree("e1", "a créé « Plan »")])], suite: null }));
    const router = renderPage("/people/7/activity?hub=3");
    await screen.findByRole("heading", { level: 1, name: "Ce que Camille D. a fait récemment" });
    fireEvent.change(screen.getByLabelText("Filtrer son activité"), { target: { value: "verger" } });
    expect(await screen.findByTestId("mon-activite-vide")).toHaveTextContent("Rien dans son activité ne correspond à « verger ».");
    expect(appels.at(-1)?.get("q")).toBe("verger");
    expect(router.state.location.search).toContain("hub=3");
  });

  it("la période de la v1 : 30 jours par défaut, 7 ou 90 au choix, gardée dans l'adresse et dite dans l'état vide", async () => {
    const { appels } = stub((p) => (p.get("days") === "7" ? { jours: [], suite: null } : { jours: [jour("2026-12-03", [entree("e1", "a créé « Plan »")])], suite: null }));
    const router = renderPage("/people/7/activity?hub=3");
    await screen.findByRole("heading", { level: 1, name: "Ce que Camille D. a fait récemment" });
    const periode = screen.getByRole("group", { name: "Période" });
    expect(within(periode).getByRole("radio", { name: "30 jours" })).toBeChecked();
    expect(appels.at(-1)?.get("days")).toBe("30");
    fireEvent.click(within(periode).getByRole("radio", { name: "7 jours" }));
    expect(await screen.findByTestId("mon-activite-vide")).toHaveTextContent("Camille D. n'a rien fait ces 7 derniers jours dans les projets de ce hub que tu peux voir.");
    expect(appels.at(-1)?.get("days")).toBe("7");
    expect(router.state.location.search).toContain("days=7");
    expect(router.state.location.search).toContain("hub=3");
    fireEvent.click(within(periode).getByRole("radio", { name: "30 jours" }));
    await waitFor(() => expect(router.state.location.search).not.toContain("days="));
  });

  it("une personne hors du hub : l'échec le dit, sans titre nominatif", async () => {
    stub(() => null);
    renderPage("/people/99/activity");
    expect(await screen.findByRole("alert")).toHaveTextContent("Impossible de charger cette activité.");
    expect(screen.getByRole("heading", { level: 1 })).toHaveTextContent("Activité");
  });

  it("mon propre fil, ouvert par ma fiche, garde « Mon activité » et ne renvoie pas vers moi-même", async () => {
    stub(() => ({ jours: [], suite: null, person: { id: 1, name: "Léa Martin", display_name: "Léa M.", me: true } }));
    renderPage("/people/1/activity");
    await screen.findByRole("heading", { level: 1, name: "Mon activité" });
    expect(screen.queryByTestId("activite-personne-taches")).not.toBeInTheDocument();
  });
});
