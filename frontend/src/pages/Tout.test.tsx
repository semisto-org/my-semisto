import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { EverythingItem, EverythingScreen } from "../api/everything";
import { attendreFocus } from "../test/attentes";
import { renderPage } from "../test/hubSettings";
import { repondreSommaireVide } from "../test/sommaireVide";

const ECRANS = [
  { key: "messages", title: "Tous les messages", subtitle: "Voir tous les messages de tes projets." },
  { key: "files", title: "Tous les docs et fichiers", subtitle: "Parcourir tous les documents et fichiers de tes projets." },
  { key: "tasks", title: "Toutes les tâches", subtitle: "Voir toutes les tâches et les cartes de tes projets." },
  { key: "comments", title: "Tous les commentaires", subtitle: "Voir tous les commentaires de tes projets." },
];

const item = (id: number, extra: Partial<EverythingItem> = {}): EverythingItem => ({
  id,
  type: "Todo",
  type_label: "Tâche",
  title: `Tâche ${id}`,
  project: { id: 4, name: "Verger des Sources" },
  holder: "Préparer le verger",
  creator: { id: 2, name: "Léa Martin" },
  created_at: "2026-12-02T10:00:00Z",
  completed: false,
  excerpt: null,
  lien: { app: `/projets/4/todos/${id}` },
  ...extra,
});

const PEOPLE = [
  { id: 2, name: "Léa Martin" },
  { id: 3, name: "Noé Dubois" },
];

function stub(parPersonne: Record<string, EverythingItem[]>, { limit = 50, refus = false } = {}) {
  const calls: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      calls.push(url);
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) {
        return ok({ me: { id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [] } });
      }
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url === "/api/v1/my/everything") return ok({ everything: { screens: ECRANS } });
      const m = url.match(/^\/api\/v1\/my\/everything\/(\w+)(?:\?person_id=(\d+))?$/);
      if (m) {
        if (refus) return ok({ error: { code: "internal" } }, 500);
        const ecran: EverythingScreen = {
          ...(ECRANS.find((e) => e.key === m[1]) as EverythingScreen),
          limit,
          person_id: m[2] ? Number(m[2]) : null,
          people: PEOPLE,
          items: parPersonne[m[2] ?? ""] ?? [],
        };
        return ok({ everything_screen: ecran });
      }
      return ok({});
    }),
  );
  return { calls };
}

describe("Tout", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le lanceur : quatre cartes, chacune vers son écran", async () => {
    stub({});
    renderPage("/everything");
    await attendreFocus("heading", { level: 1, name: "Tout" });
    const lanceur = screen.getByRole("navigation", { name: "Tout le contenu du hub" });
    const liens = within(lanceur).getAllByRole("link");
    expect(liens.map((l) => l.getAttribute("href"))).toEqual(["/everything/messages", "/everything/files", "/everything/tasks", "/everything/comments"]);
    expect(liens[2]).toHaveTextContent("Toutes les tâches");
    expect(liens[2]).toHaveTextContent("Voir toutes les tâches et les cartes de tes projets.");
  });

  it("un écran : chaque ligne mène à l'élément, dit sa provenance et l'état d'une tâche", async () => {
    stub({
      "": [
        item(7, { completed: true }),
        item(8, { type: "Card", type_label: "Carte", title: "Réparer la serre", holder: "À faire", completed: false, lien: { v1: "/ouvrir/recording/8" } }),
      ],
    });
    renderPage("/everything/tasks");
    await attendreFocus("heading", { level: 1, name: "Toutes les tâches" });
    expect(screen.getByRole("link", { name: "Tout" })).toHaveAttribute("href", "/everything");
    const liste = screen.getByRole("list", { name: "Toutes les tâches" });
    const tache = within(liste).getByRole("link", { name: /Tâche 7/ });
    expect(tache).toHaveAttribute("href", "/projets/4/todos/7");
    expect(tache).toHaveTextContent("Terminée");
    expect(tache).toHaveTextContent("Tâche · Verger des Sources · Préparer le verger · Léa Martin · 2 décembre 2026");
    const carte = within(liste).getByRole("link", { name: /Réparer la serre/ });
    expect(carte).toHaveAttribute("href", "/ouvrir/recording/8");
    expect(carte).toHaveTextContent("À faire");
    expect(screen.getByTestId("tout-compte")).toHaveTextContent("2 éléments");
  });

  it("un commentaire sans titre se nomme par son type et montre son extrait", async () => {
    stub({ "": [item(9, { type: "Comment", type_label: "Commentaire", title: null, completed: null, excerpt: "J'apporte les bêches.", holder: "Plantation" })] });
    renderPage("/everything/comments");
    const lien = await screen.findByRole("link", { name: /Commentaire/ });
    expect(lien).toHaveTextContent("J'apporte les bêches.");
    expect(lien).toHaveTextContent("Verger des Sources · Plantation");
    expect(within(lien).queryByTestId("tout-etat")).toBeNull();
  });

  it("le filtre par personne se cherche, vit dans l'adresse, et relit la liste", async () => {
    const { calls } = stub({ "": [item(7), item(8, { title: "Tâche de Noé", creator: { id: 3, name: "Noé Dubois" } })], "3": [item(8, { title: "Tâche de Noé" })] });
    const router = renderPage("/everything/tasks");
    await screen.findByRole("link", { name: /Tâche 7/ });
    const champ = screen.getByRole("combobox", { name: "Filtrer par personne" });
    expect(champ).toHaveValue("Tout le monde");
    fireEvent.change(champ, { target: { value: "noe" } });
    const options = within(screen.getByRole("listbox", { name: "Filtrer par personne" })).getAllByRole("option");
    expect(options.map((o) => o.textContent)).toEqual(["Noé Dubois"]);
    fireEvent.click(options[0]!);
    await waitFor(() => expect(router.state.location.search).toBe("?person=3"));
    await waitFor(() => expect(screen.queryByRole("link", { name: /Tâche 7/ })).toBeNull());
    expect(screen.getByRole("link", { name: /Tâche de Noé/ })).toBeInTheDocument();
    expect(calls).toContain("/api/v1/my/everything/tasks?person_id=3");
    expect(screen.getByRole("combobox", { name: "Filtrer par personne" })).toHaveValue("Noé Dubois");
  });

  it("une liste pleine dit qu'elle montre les plus récents ; une liste vide le dit", async () => {
    stub({ "": Array.from({ length: 3 }, (_, i) => item(i + 1)) }, { limit: 3 });
    renderPage("/everything/tasks");
    await waitFor(() => expect(screen.getByTestId("tout-compte")).toHaveTextContent("Les 3 plus récents"));
    cleanup();
    stub({});
    renderPage("/everything/files");
    expect(await screen.findByTestId("tout-vide")).toHaveTextContent("Rien à afficher pour l'instant.");
  });

  it("un échec se dit, avec « Réessayer » ; un écran inconnu est introuvable", async () => {
    stub({}, { refus: true });
    renderPage("/everything/tasks");
    expect(await screen.findByRole("alert")).toHaveTextContent("Impossible de charger cette liste.");
    expect(screen.getByRole("button", { name: "Réessayer" })).toBeInTheDocument();
    cleanup();
    stub({});
    renderPage("/everything/events");
    expect(await screen.findByRole("heading", { level: 1 })).not.toHaveTextContent("Tout");
  });
});
