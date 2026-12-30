import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { AssignedWork } from "../../api/personTasks";
import { waitFocus } from "../../test/waitFor";
import { renderPage } from "../../test/hubSettings";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const me = { id: 1, name: "Léa Martin", display_name: "Léa M.", me: true };
const camille = { id: 7, name: "Camille Dubois", display_name: "Camille D.", me: false };
const PEOPLE = [
  { id: 1, display_name: "Léa M.", me: true },
  { id: 7, display_name: "Camille D.", me: false },
  { id: 9, display_name: "Noé L.", me: false },
];
const work = (id: number, title: string, extra: Partial<AssignedWork> = {}): AssignedWork => ({
  id, kind: "todo", title, due_on: null, project: { id: 4, name: "Jardin des Tilleuls" }, assignees: [], ...extra,
});

function stub({ personnes: people = PEOPLE as unknown, activiteVide: emptyActivity = false } = {}) {
  const urls: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) {
        return ok({ me: { id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [] } });
      }
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.startsWith("/api/v1/reports/people")) return people ? ok({ people: people }) : ok({}, 500);
      if (url.startsWith("/api/v1/reports/assignments")) {
        urls.push(url);
        const id = Number(new URLSearchParams(url.split("?")[1] ?? "").get("person_id")) || 1;
        if (id === 999) return ok({ error: { code: "person_not_found" } }, 404);
        return ok(id === 1 ? { person: me, items: [work(21, "Semer les engrais verts")] } : { person: camille, items: id === 7 ? [work(11, "Tailler les groseilliers", { due_on: "2099-03-02" })] : [] });
      }
      const act = url.match(/^\/api\/v1\/people\/(\d+)\/activity/);
      if (act) {
        urls.push(url);
        const id = Number(act[1]);
        const person = id === 1 ? me : camille;
        const days = emptyActivity ? [] : [{ date: "2026-12-03", aujourdhui: false, suite: false, silence: 0, entrees: [{ id: "e1", at: "2026-12-03T10:00:00Z", heure: "10:00", phrase: id === 1 ? "as créé « Plan »" : "a créé « Taille »", contexte: "Jardin", extrait: null, lien: null, elements: [] }] }];
        return ok({ person_activity: { jours: days, suite: null, person, days: 30 } });
      }
      return ok({});
    }),
  );
  return { urls };
}

describe("Rapports par personne", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("tâches : toi par défaut, puis une autre personne choisie dans la liste, gardée dans l'adresse", async () => {
    const { urls } = stub();
    const router = renderPage("/reports/tasks");
    await waitFocus("heading", { level: 1, name: "Tâches d'une personne" });
    expect(await screen.findByText("Semer les engrais verts")).toBeInTheDocument();
    expect(urls[0]).toBe("/api/v1/reports/assignments");
    const nav = screen.getByTestId("rapports-nav");
    expect(within(nav).getByRole("link", { name: "Tâches d'une personne" })).toHaveAttribute("href", "/reports/tasks");
    expect(within(nav).getByRole("link", { name: "Activité d'une personne" })).toHaveAttribute("href", "/reports/activity");

    const field = await screen.findByRole("combobox", { name: "Personne" });
    expect(field).toHaveValue("Léa M. (moi)");
    fireEvent.focus(field);
    fireEvent.change(field, { target: { value: "cam" } });
    fireEvent.click(await screen.findByRole("option", { name: "Camille D." }));
    await waitFor(() => expect(router.state.location.search).toBe("?person_id=7"));
    const item = await screen.findByText("Tailler les groseilliers");
    expect(item).toBeInTheDocument();
    expect(urls.at(-1)).toBe("/api/v1/reports/assignments?person_id=7");
    expect(screen.getByTestId("rapport-echeance")).toHaveTextContent("Pour le 2 mars 2099");
  });

  it("tâches d'une personne sans rien d'assigné : l'état vide la nomme ; toi : « Rien ne t'est assigné »", async () => {
    stub();
    renderPage("/reports/tasks?person_id=9");
    expect(await screen.findByTestId("rapport-vide")).toHaveTextContent(/Rien n'est assigné à .+ en ce moment\./);
  });

  it("une personne qui n'est plus dans le hub : on retombe sur toi et on le dit, sans écran vide", async () => {
    const { urls } = stub();
    renderPage("/reports/tasks?person_id=999");
    expect(await screen.findByTestId("rapport-personne-absente")).toHaveTextContent("Cette personne n'est plus dans le hub");
    expect(await screen.findByText("Semer les engrais verts")).toBeInTheDocument();
    expect(urls).toEqual(["/api/v1/reports/assignments"]);
    expect(screen.getByRole("combobox", { name: "Personne" })).toHaveValue("Léa M. (moi)");
  });

  it("activité d'une personne qui n'est plus dans le hub : ton activité, et le message", async () => {
    const { urls } = stub();
    renderPage("/reports/activity?person_id=999");
    expect(await screen.findByTestId("rapport-personne-absente")).toBeInTheDocument();
    expect(await screen.findByText("as créé « Plan »")).toBeInTheDocument();
    expect(urls.every((u) => u.startsWith("/api/v1/people/1/activity"))).toBe(true);
  });

  it("tâches : le chargement d'une autre personne se dit", async () => {
    stub();
    renderPage("/reports/tasks");
    await screen.findByText("Semer les engrais verts");
    const field = await screen.findByRole("combobox", { name: "Personne" });
    fireEvent.focus(field);
    fireEvent.change(field, { target: { value: "cam" } });
    fireEvent.click(await screen.findByRole("option", { name: "Camille D." }));
    expect(await screen.findByTestId("rapports-chargement")).toHaveTextContent("Chargement…");
    expect(await screen.findByText("Tailler les groseilliers")).toBeInTheDocument();
  });

  it("activité : changer de période au clavier garde le focus sur le radio choisi", async () => {
    stub();
    renderPage("/reports/activity");
    await screen.findByText("as créé « Plan »");
    const period = screen.getByRole("group", { name: "Période" });
    const seven = within(period).getByRole("radio", { name: "7 jours" });
    seven.focus();
    fireEvent.click(seven);
    await waitFor(() => expect(within(period).getByRole("radio", { name: "7 jours" })).toBeChecked());
    await screen.findByText("as créé « Plan »");
    expect(document.activeElement).toBe(within(screen.getByRole("group", { name: "Période" })).getByRole("radio", { name: "7 jours" }));
  });

  it("activité : toi par défaut, la période et la personne gardées dans l'adresse", async () => {
    const { urls } = stub();
    const router = renderPage("/reports/activity?days=7");
    await waitFocus("heading", { level: 1, name: "Activité d'une personne" });
    expect(await screen.findByText("as créé « Plan »")).toBeInTheDocument();
    expect(urls[0]).toBe("/api/v1/people/1/activity?days=7");
    // Un seul h1 : le fil porte son titre en h2.
    expect(screen.getAllByRole("heading", { level: 1 })).toHaveLength(1);

    const field = await screen.findByRole("combobox", { name: "Personne" });
    fireEvent.focus(field);
    fireEvent.change(field, { target: { value: "cam" } });
    fireEvent.click(await screen.findByRole("option", { name: "Camille D." }));
    expect(await screen.findByText("a créé « Taille »")).toBeInTheDocument();
    expect(router.state.location.search).toContain("person_id=7");
    expect(router.state.location.search).toContain("days=7");
    expect(screen.getByRole("heading", { level: 2, name: "Ce que Camille D. a fait récemment" })).toBeInTheDocument();
    expect(urls.at(-1)).toBe("/api/v1/people/7/activity?days=7");
  });

  it("activité sans rien : l'état vide dit la période", async () => {
    stub({ activiteVide: true });
    renderPage("/reports/activity?person_id=7");
    expect(await screen.findByTestId("mon-activite-vide")).toHaveTextContent("Camille D. n'a rien fait ces 30 derniers jours");
  });

  it("la liste des personnes qui ne charge pas se dit", async () => {
    stub({ personnes: null });
    renderPage("/reports/tasks");
    expect(await screen.findByTestId("rapports-personnes-echec")).toBeInTheDocument();
  });
});
