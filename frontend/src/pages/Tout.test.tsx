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

function stub(parPersonne: Record<string, EverythingItem[]>, { limit = 50, refus = false, statutRefus = 500, retenir = null as Promise<void> | null } = {}) {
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
        if (refus) {
          const reponse = () => ok({ error: { code: "internal" } }, statutRefus);
          return retenir && calls.filter((c) => c.startsWith("/api/v1/my/everything/")).length > 1 ? retenir.then(reponse) : reponse();
        }
        const ecran: EverythingScreen = {
          ...(ECRANS.find((e) => e.key === m[1]) as EverythingScreen),
          limit,
          person_id: m[2] && PEOPLE.some((p) => p.id === Number(m[2])) ? Number(m[2]) : null,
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

  it("les cartes Fichiers et Commentaires mènent à la v1 (hors de l'app React), les autres restent dans l'app", async () => {
    stub({});
    const router = renderPage("/everything");
    await attendreFocus("heading", { level: 1, name: "Tout" });
    const fichiers = screen.getByTestId("tout-carte-files");
    const commentaires = screen.getByTestId("tout-carte-comments");
    expect(fichiers).toHaveAttribute("href", "/everything/files");
    expect(commentaires).toHaveAttribute("href", "/everything/comments");
    // Une adresse du site (`<a>` brut) : le routeur de l'app ne la prend pas en charge.
    fireEvent.click(fichiers);
    fireEvent.click(commentaires);
    expect(router.state.location.pathname).toBe("/everything");
    fireEvent.click(screen.getByTestId("tout-carte-tasks"));
    await waitFor(() => expect(router.state.location.pathname).toBe("/everything/tasks"));
  });

  it("un écran : chaque ligne mène à l'élément, dit sa provenance et l'état d'une tâche", async () => {
    stub({
      "": [
        item(7, { completed: true, assignees: [{ id: 3, name: "Noé Dubois" }], due_on: "2026-12-24", comments_count: 2, subtasks: { total: 3, done: 1 } }),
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
    expect(within(tache).getByTestId("tout-assignes")).toHaveTextContent("Noé Dubois");
    expect(within(tache).getByTestId("tout-echeance")).toHaveTextContent("Échéance : 24 déc.");
    expect(within(tache).getByTestId("tout-sous-taches")).toHaveTextContent("1/3 sous-tâches");
    expect(within(tache).getByTestId("tout-commentaires")).toHaveTextContent("2 commentaires");
    const carte = within(liste).getByRole("link", { name: /Réparer la serre/ });
    expect(carte).toHaveAttribute("href", "/ouvrir/recording/8");
    expect(carte).toHaveTextContent("À faire");
    expect(screen.getByTestId("tout-compte")).toHaveTextContent("2 éléments");
  });

  it("un message dit sa catégorie et ses commentaires", async () => {
    stub({ "": [item(5, { type: "Message", type_label: "Message", title: "Plantation", completed: null, category: "Annonce", comments_count: 1, lien: { app: "/projets/4/messages/5" } })] });
    renderPage("/everything/messages");
    const lien = await screen.findByRole("link", { name: /Plantation/ });
    expect(lien).toHaveTextContent("Annonce");
    expect(within(lien).getByTestId("tout-commentaires")).toHaveTextContent("1 commentaire");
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
    expect(screen.getByTestId("tout-compte")).toHaveTextContent("1 élément de Noé Dubois");
  });

  it("le compte nomme la personne : un même nombre se redit quand le filtre change", async () => {
    stub({ "": [item(7)], "3": [item(8, { title: "Tâche de Noé" })] });
    renderPage("/everything/tasks");
    await waitFor(() => expect(screen.getByTestId("tout-compte")).toHaveTextContent("1 élément pour tout le monde"));
    fireEvent.change(screen.getByRole("combobox", { name: "Filtrer par personne" }), { target: { value: "noe" } });
    fireEvent.click(within(screen.getByRole("listbox", { name: "Filtrer par personne" })).getByRole("option", { name: "Noé Dubois" }));
    await waitFor(() => expect(screen.getByTestId("tout-compte")).toHaveTextContent("1 élément de Noé Dubois"));
    expect(screen.getByTestId("tout-compte")).toHaveAttribute("aria-live", "polite");
  });

  it("une personne inconnue dans l'adresse est oubliée", async () => {
    stub({ "": [item(7)] });
    const router = renderPage("/everything/tasks?person=999");
    await screen.findByRole("link", { name: /Tâche 7/ });
    await waitFor(() => expect(router.state.location.search).toBe(""));
    expect(screen.getByRole("combobox", { name: "Filtrer par personne" })).toHaveValue("Tout le monde");
  });

  it("« Réessayer » reste monté pendant le nouvel essai, et garde le focus après un nouvel échec", async () => {
    let relacher: () => void = () => {};
    const retenir = new Promise<void>((r) => (relacher = r));
    stub({}, { refus: true, statutRefus: 422, retenir });
    renderPage("/everything/tasks");
    const bouton = await screen.findByRole("button", { name: "Réessayer" });
    bouton.focus();
    fireEvent.click(bouton);
    // Pendant l'essai : le même bouton, occupé, garde le focus.
    await waitFor(() => expect(bouton).toHaveAttribute("aria-disabled", "true"));
    expect(bouton).toHaveTextContent("Nouvel essai…");
    expect(bouton).toBeInTheDocument();
    expect(document.activeElement).toBe(bouton);
    expect(screen.queryByText("Chargement…")).toBeNull();
    relacher();
    await waitFor(() => expect(bouton).toHaveAttribute("aria-disabled", "false"));
    expect(bouton).toBeInTheDocument();
    expect(document.activeElement).toBe(bouton);
    expect(screen.getByRole("alert")).toHaveTextContent("Impossible de charger cette liste.");
    expect(within(screen.getByRole("alert")).queryByRole("button")).toBeNull();
  });

  it("le fil d'Ariane « Tout » est une cible d'au moins 44 px dans les deux sens", async () => {
    stub({});
    renderPage("/everything/tasks");
    const lien = await screen.findByRole("link", { name: "Tout" });
    expect(lien.className).toContain("min-h-11");
    expect(lien.className).toContain("min-w-11");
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
