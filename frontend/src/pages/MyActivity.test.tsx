import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { ActivityEntry, MyActivityDay, MyActivity } from "../api/myActivity";
import { waitFocus } from "../test/waitFor";
import { renderPage } from "../test/hubSettings";
import { answerEmptyTableOfContents } from "../test/emptyTableOfContents";

const entry = (id: string, sentence: string, extra: Partial<ActivityEntry> = {}): ActivityEntry => ({
  id,
  at: "2026-12-03T10:00:00Z",
  hour: "il y a 2 heures",
  sentence: sentence,
  context: "Jardin des Tilleuls",
  excerpt: null,
  link: { v1: `/open/recording/${id.slice(1)}` },
  elements: [],
  ...extra,
});
const day = (date: string, entries: ActivityEntry[], extra: Partial<MyActivityDay> = {}): MyActivityDay => ({
  date,
  today: false,
  more_available: false,
  silence: 0,
  entries: entries,
  ...extra,
});

const camille = { id: 7, name: "Camille Dubois", display_name: "Camille D.", me: false };

function stub(answer: (params: URLSearchParams) => MyActivity | null) {
  const calls: URLSearchParams[] = [];
  const people: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) {
        return ok({ me: { id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [] } });
      }
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      // Seul le fil d'activité compte : le shell lit aussi d'autres choses de la personne (sa fiche).
      if (url.startsWith("/api/v1/people/") && (url.split("?")[0] ?? "").endsWith("/activity")) {
        const params = new URLSearchParams(url.split("?")[1] ?? "");
        calls.push(params);
        people.push(url.split("?")[0] ?? url);
        const r = answer(params);
        return r ? ok({ person_activity: { ...r, person: r.person ?? camille } }) : ok({ error: { code: "not_found" } }, 404);
      }
      if (url.startsWith("/api/v1/my/activity")) {
        const params = new URLSearchParams(url.split("?")[1] ?? "");
        calls.push(params);
        const r = answer(params);
        // 403 et non 500 : un 5xx est retenté deux fois par le client de requêtes, et le banc attendrait.
        return r ? ok({ my_activity: r }) : ok({ error: { code: "insufficient_scope" } }, 403);
      }
      return ok({});
    }),
  );
  return { calls, people: people };
}

describe("Mon activité", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("les journées, le silence, la phrase liée, l'extrait et une fournée qui liste ses éléments", async () => {
    stub(() => ({
      days: [
        day(
          "2026-12-03",
          [
            entry("e1", "a commenté « Commande BRF »", { link: { app: "/projects/4/messages/1" }, excerpt: "On prend trois mètres cubes." }),
            entry("e2", "a ajouté 2 tâches", {
              link: null,
              elements: [
                { id: "e3", title: "Semer les fèves", checkmark: true, link: { v1: "/open/recording/3" } },
                { id: "e4", title: "Repiquer les choux", checkmark: false, link: { v1: "/open/recording/4" } },
              ],
            }),
          ],
          { today: true },
        ),
        day("2026-11-29", [entry("e5", "a créé la liste « Semis »", { hour: "09:12" })], { silence: 3 }),
      ],
      more_available: null,
    }));
    renderPage("/my/activity");
    await waitFocus("heading", { level: 1, name: "Mon activité" });
    const titles = screen.getAllByRole("heading", { level: 2 }).map((h) => h.textContent);
    expect(titles).toEqual(["Aujourd'hui, jeudi 3 décembre", "dimanche 29 novembre"]);
    expect(screen.getByText("Aucune activité pendant 3 jours")).toBeInTheDocument();

    const commented = screen.getByRole("link", { name: /a commenté « Commande BRF »/ });
    expect(commented).toHaveAttribute("href", "/projects/4/messages/1");
    expect(commented).toHaveTextContent("Jardin des Tilleuls · il y a 2 heures");
    expect(screen.getByTestId("mon-activite-extrait")).toHaveTextContent("On prend trois mètres cubes.");

    // La fournée n'est pas un lien d'ensemble ; chacun de ses éléments l'est, et dit s'il est fait.
    expect(screen.queryByRole("link", { name: /a ajouté 2 tâches/ })).toBeNull();
    const batch = screen.getByTestId("mon-activite-fournee");
    expect(within(batch).getByRole("link", { name: "Semer les fèves, faite" })).toHaveAttribute("href", "/open/recording/3");
    expect(within(batch).getByRole("link", { name: "Repiquer les choux" })).toHaveAttribute("href", "/open/recording/4");
    expect(screen.getByRole("link", { name: /a créé la liste « Semis »/ })).toHaveTextContent("09:12");
  });

  it("le filtre part quand on cesse de taper, dit combien de lignes, et dit quand rien ne correspond", async () => {
    const { calls } = stub((p) => {
      const q = p.get("q");
      if (q === "xyz") return { days: [], more_available: null };
      if (q) return { days: [day("2026-12-03", [entry("e1", "a créé « Taille des pommiers »")])], more_available: null };
      return { days: [day("2026-12-03", [entry("e1", "a créé « Taille des pommiers »"), entry("e2", "a créé « Paillage »")])], more_available: null };
    });
    renderPage("/my/activity");
    const filter = await screen.findByLabelText("Filtrer mon activité");
    fireEvent.change(filter, { target: { value: "pommiers" } });
    await waitFor(() => expect(filter).toHaveAccessibleDescription("1 ligne pour « pommiers »"));
    expect(screen.getAllByTestId("mon-activite-entree")).toHaveLength(1);
    expect(calls.map((p) => p.get("q"))).toEqual([null, "pommiers"]);

    fireEvent.change(filter, { target: { value: "xyz" } });
    expect(await screen.findByText("Rien dans ton activité ne correspond à « xyz ».")).toBeInTheDocument();
  });

  it("« Voir plus » ramène la tranche suivante par curseur, recolle la journée coupée et pose le focus sur la première journée arrivée", async () => {
    const cursor = { cursor_at: "2026-12-02T08:00:00.000000Z", cursor_id: 77, after_day: "2026-12-02" };
    const { calls } = stub((p) =>
      p.get("cursor_id")
        ? { days: [day("2026-12-02", [entry("e9", "a modifié « Plan »")], { more_available: true }), day("2026-11-30", [entry("e8", "a créé « Plan »")])], more_available: null }
        : { days: [day("2026-12-02", [entry("e7", "a commenté « Plan »")])], more_available: cursor },
    );
    renderPage("/my/activity");
    fireEvent.click(await screen.findByRole("button", { name: "Voir plus" }));
    await waitFocus("heading", { level: 2, name: "lundi 30 novembre" });
    expect(screen.getAllByRole("heading", { level: 2 })).toHaveLength(2);
    expect(screen.getAllByTestId("mon-activite-entree")).toHaveLength(3);
    expect(screen.queryByRole("button", { name: "Voir plus" })).toBeNull();
    expect(Object.fromEntries(calls[1] ?? [])).toEqual({ cursor_at: cursor.cursor_at, cursor_id: "77", after_day: "2026-12-02" });
  });

  it("un fil vide le dit ; un échec le dit dans une alerte avec « Réessayer »", async () => {
    let failed = true;
    stub(() => (failed ? null : { days: [], more_available: null }));
    renderPage("/my/activity");
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("Impossible de charger ton activité.");
    failed = false;
    // L'alerte ne porte que la phrase ; « Réessayer » est à côté (ui/Echec).
    fireEvent.click(within(screen.getByTestId("mon-activite-echec")).getByRole("button", { name: "Réessayer" }));
    expect(await screen.findByTestId("mon-activite-vide")).toHaveTextContent("Rien encore");
  });

  it("une première tranche toute à la corbeille (aucun jour, mais une suite) offre « Voir plus », pas l'état vide", async () => {
    const cursor = { cursor_at: "2026-12-02T08:00:00.000000Z", cursor_id: 77, after_day: "2026-12-02" };
    stub((p) => (p.get("cursor_id") ? { days: [day("2026-11-30", [entry("e8", "a créé « Plan »")])], more_available: null } : { days: [], more_available: cursor }));
    renderPage("/my/activity");
    fireEvent.click(await screen.findByRole("button", { name: "Voir plus" }));
    expect(screen.queryByTestId("mon-activite-vide")).toBeNull();
    await waitFocus("heading", { level: 2, name: "lundi 30 novembre" });
  });

  it("un deuxième échec de « Voir plus » est redit (une nouvelle alerte)", async () => {
    const cursor = { cursor_at: "2026-12-02T08:00:00.000000Z", cursor_id: 77, after_day: "2026-12-02" };
    stub((p) => (p.get("cursor_id") ? null : { days: [day("2026-12-02", [entry("e7", "a commenté « Plan »")])], more_available: cursor }));
    renderPage("/my/activity");
    const button = await screen.findByRole("button", { name: "Voir plus" });
    fireEvent.click(button);
    const first = await screen.findByRole("alert");
    expect(first).toHaveTextContent("Impossible de charger la suite de ton activité.");
    fireEvent.click(button);
    await waitFor(() => expect(screen.getByRole("alert")).not.toBe(first));
    expect(screen.getByRole("alert")).toHaveTextContent("Impossible de charger la suite de ton activité.");
  });

  it("si le focus a bougé ailleurs pendant le chargement de la suite, il n'est pas repris", async () => {
    const cursor = { cursor_at: "2026-12-02T08:00:00.000000Z", cursor_id: 77, after_day: "2026-12-02" };
    let deliver: (() => void) | null = null;
    const waiting = new Promise<void>((r) => (deliver = r));
    stub((p) => (p.get("cursor_id") ? { days: [day("2026-11-30", [entry("e8", "a créé « Plan »")])], more_available: null } : { days: [day("2026-12-02", [entry("e7", "a commenté « Plan »")])], more_available: cursor }));
    const fetchActual = globalThis.fetch;
    vi.stubGlobal("fetch", (url: string, init?: RequestInit) => (url.includes("cursor_id") ? waiting.then(() => fetchActual(url, init)) : fetchActual(url, init)));
    renderPage("/my/activity");
    const button = await screen.findByRole("button", { name: "Voir plus" });
    button.focus();
    fireEvent.click(button);
    const filter = screen.getByLabelText("Filtrer mon activité");
    filter.focus();
    deliver!();
    expect(await screen.findByRole("heading", { level: 2, name: "lundi 30 novembre" })).toBeInTheDocument();
    await new Promise((r) => setTimeout(r, 50));
    expect(filter).toHaveFocus();
  });
});

describe("Ce que X a fait récemment", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("lit le fil de la personne dans le hub de l'adresse, la nomme, et mène à ses tâches", async () => {
    const { people: people } = stub(() => ({ days: [day("2026-12-03", [entry("e1", "a commenté « Commande BRF »")])], more_available: null }));
    renderPage("/people/7/activity?hub=3");
    await waitFocus("heading", { level: 1, name: "Ce que Camille D. a fait récemment" });
    expect(people[0]).toBe("/api/v1/people/7/activity");
    const fetchMock = vi.mocked(fetch);
    const call = fetchMock.mock.calls.find(([u]) => String(u).startsWith("/api/v1/people/7/activity"));
    expect(new Headers((call?.[1] as RequestInit | undefined)?.headers).get("X-Hub-Id")).toBe("3");
    expect(screen.getByRole("region", { name: "Activité de Camille D., jour par jour" })).toBeInTheDocument();
    expect(screen.getByLabelText("Filtrer son activité")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Voir les tâches de Camille D." })).toHaveAttribute("href", "/people/7/tasks?hub=3");
  });

  it("le filtre garde le hub dans l'adresse ; un fil vide le dit à la troisième personne", async () => {
    const { calls } = stub((p) => (p.get("q") ? { days: [], more_available: null } : { days: [day("2026-12-03", [entry("e1", "a créé « Plan »")])], more_available: null }));
    const router = renderPage("/people/7/activity?hub=3");
    await screen.findByRole("heading", { level: 1, name: "Ce que Camille D. a fait récemment" });
    fireEvent.change(screen.getByLabelText("Filtrer son activité"), { target: { value: "verger" } });
    expect(await screen.findByTestId("mon-activite-vide")).toHaveTextContent("Rien dans son activité ne correspond à « verger ».");
    expect(calls.at(-1)?.get("q")).toBe("verger");
    expect(router.state.location.search).toContain("hub=3");
  });

  it("la période de la v1 : 30 jours par défaut, 7 ou 90 au choix, gardée dans l'adresse et dite dans l'état vide", async () => {
    const { calls } = stub((p) => (p.get("days") === "7" ? { days: [], more_available: null } : { days: [day("2026-12-03", [entry("e1", "a créé « Plan »")])], more_available: null }));
    const router = renderPage("/people/7/activity?hub=3");
    await screen.findByRole("heading", { level: 1, name: "Ce que Camille D. a fait récemment" });
    const period = screen.getByRole("group", { name: "Période" });
    expect(within(period).getByRole("radio", { name: "30 jours" })).toBeChecked();
    expect(calls.at(-1)?.get("days")).toBe("30");
    fireEvent.click(within(period).getByRole("radio", { name: "7 jours" }));
    expect(await screen.findByTestId("mon-activite-vide")).toHaveTextContent("Camille D. n'a rien fait ces 7 derniers jours dans les projets de ce hub que tu peux voir.");
    expect(calls.at(-1)?.get("days")).toBe("7");
    expect(router.state.location.search).toContain("days=7");
    expect(router.state.location.search).toContain("hub=3");
    fireEvent.click(within(period).getByRole("radio", { name: "30 jours" }));
    await waitFor(() => expect(router.state.location.search).not.toContain("days="));
  });

  it("une personne hors du hub : l'échec le dit, sans titre nominatif", async () => {
    stub(() => null);
    renderPage("/people/99/activity");
    expect(await screen.findByRole("alert")).toHaveTextContent("Impossible de charger cette activité.");
    expect(screen.getByRole("heading", { level: 1 })).toHaveTextContent("Activité");
  });

  it("mon propre fil, ouvert par ma fiche, garde « Mon activité » et ne renvoie pas vers moi-même", async () => {
    stub(() => ({ days: [], more_available: null, person: { id: 1, name: "Léa Martin", display_name: "Léa M.", me: true } }));
    renderPage("/people/1/activity");
    await screen.findByRole("heading", { level: 1, name: "Mon activité" });
    expect(screen.queryByTestId("activite-personne-taches")).not.toBeInTheDocument();
  });
});
