import { cleanup, screen, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { TachesDeLaPersonne, TravailAssigne } from "../api/personTasks";
import { attendreFocus } from "../test/attentes";
import { renderPage } from "../test/hubSettings";
import { repondreSommaireVide } from "../test/sommaireVide";

const camille = { id: 7, name: "Camille Dubois", display_name: "Camille D.", me: false };
const travail = (id: number, title: string, extra: Partial<TravailAssigne> = {}): TravailAssigne => ({
  id,
  kind: "todo",
  title,
  due_on: null,
  project: { id: 4, name: "Jardin des Tilleuls" },
  assignees: [{ id: 7, name: "Camille Dubois", display_name: "Camille D." }],
  ...extra,
});

function stub(reponse: () => TachesDeLaPersonne | null) {
  const urls: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) {
        return ok({ me: { id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [] } });
      }
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.startsWith("/api/v1/reports/assignments")) {
        urls.push(`${url} hub=${new Headers(init?.headers).get("X-Hub-Id")}`);
        const r = reponse();
        return r ? ok(r) : ok({ error: { code: "person_not_found" } }, 404);
      }
      return ok({});
    }),
  );
  return { urls };
}

describe("Les tâches de X", () => {
  afterEach(() => {
    cleanup();
    vi.useRealTimers();
    vi.unstubAllGlobals();
  });

  it("liste le travail ouvert : titre lié, nature, projet, échéance (en retard dite), co-assignés", async () => {
    const { urls } = stub(() => ({
      person: camille,
      items: [
        travail(11, "Tailler les groseilliers", { due_on: "2020-01-15" }),
        travail(12, "Commander le BRF", { kind: "card", due_on: "2099-03-02", assignees: [{ id: 7, name: "Camille Dubois", display_name: "Camille D." }, { id: 9, name: "Noé Lambert", display_name: "Noé L." }] }),
        travail(13, "", {}),
      ],
    }));
    renderPage("/people/7/tasks?hub=3");
    await attendreFocus("heading", { level: 1, name: "Les tâches de Camille D." });
    expect(urls[0]).toBe("/api/v1/reports/assignments?person_id=7 hub=3");

    const items = screen.getAllByTestId("taches-personne-item");
    expect(items).toHaveLength(3);
    const [premier, carte, sansTitre] = items as [HTMLElement, HTMLElement, HTMLElement];
    expect(within(premier).getByRole("link", { name: "Tailler les groseilliers" })).toHaveAttribute("href", "/projects/4/todos/11");
    expect(within(premier).getByText("To-do")).toBeInTheDocument();
    expect(within(premier).getByRole("link", { name: "Jardin des Tilleuls" })).toHaveAttribute("href", "/projects/4");
    expect(within(premier).getByTestId("taches-personne-echeance")).toHaveTextContent(/^En retard, pour le 15 janvier 2020$/);

    // Une carte s'ouvre encore dans la v1, par la porte /ouvrir.
    expect(within(carte).getByRole("link", { name: "Commander le BRF" })).toHaveAttribute("href", "/ouvrir/recording/12");
    expect(within(carte).getByText("Carte")).toBeInTheDocument();
    expect(within(carte).getByTestId("taches-personne-echeance")).toHaveTextContent(/^Pour le 2 mars 2099$/);
    expect(within(carte).getByText("Avec Noé L.")).toBeInTheDocument();

    expect(within(sansTitre).getByRole("link", { name: "Sans titre" })).toBeInTheDocument();
    expect(within(sansTitre).getByText("Sans échéance")).toBeInTheDocument();

    expect(screen.getByRole("link", { name: "Voir ce que Camille D. a fait récemment" })).toHaveAttribute("href", "/people/7/activity?hub=3");
  });

  it("rien d'assigné : le dit en nommant la personne", async () => {
    stub(() => ({ person: camille, items: [] }));
    renderPage("/people/7/tasks");
    expect(await screen.findByTestId("taches-personne-vide")).toHaveTextContent("Rien n'est assigné à Camille D. en ce moment.");
  });

  it("mes propres tâches : à la deuxième personne, sans lien vers moi-même", async () => {
    stub(() => ({ person: { id: 1, name: "Léa Martin", display_name: "Léa M.", me: true }, items: [] }));
    renderPage("/people/1/tasks");
    await screen.findByRole("heading", { level: 1, name: "Mes tâches assignées" });
    expect(screen.getByTestId("taches-personne-vide")).toHaveTextContent("Rien ne t'est assigné en ce moment.");
    expect(screen.queryByTestId("taches-personne-activite")).not.toBeInTheDocument();
  });

  it("une personne hors du hub : une alerte et « Réessayer »", async () => {
    stub(() => null);
    renderPage("/people/99/tasks");
    expect(await screen.findByRole("alert")).toHaveTextContent("Impossible de charger ces tâches.");
    expect(within(screen.getByTestId("taches-personne-echec")).getByRole("button", { name: "Réessayer" })).toBeInTheDocument();
  });
});
