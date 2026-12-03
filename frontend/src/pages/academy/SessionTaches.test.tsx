import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { TachesSession } from "../../api/academySessionTaches";
import type { TacheProjet } from "../../api/projectTodoset";
import { repondreSommaireVide } from "../../test/sommaireVide";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const onglet = (cle: string, libelle: string, url: string) => ({ cle, libelle, url, compte: null, solde_cents: null });
const tache = (id: number, title: string, extra: Partial<TacheProjet> = {}): TacheProjet => ({
  id, title, completed: false, due_on: null, completable: true, recurrence: null,
  assignees: [], sous_taches: null, commentaires: 0, notes: false, ...extra,
});

const AVEC: TachesSession = {
  id: 4,
  entete: {
    session: {
      projet_id: 11, nom: "Concevoir sa forêt comestible", parcours: { cle: "open", libelle: "Inscriptions ouvertes" }, type: null,
      du: "2027-01-09", au: "2027-01-10", lieu: "Les 4 Sources", animateurs: [], annulee: false, jour_j: null,
    },
    onglets: [onglet("inscrits", "Inscrit·es", "/app/academy/sessions/4"), onglet("tasks", "Tâches", "/app/academy/sessions/4/taches")],
    reglages: "/app/academy/sessions/4/reglages",
  },
  can_write: true,
  can_enable: false,
  personnes: [{ id: 5, nom: "Julie Exemple" }, { id: 6, nom: "Tom Exemple" }],
  outil_url: "/app/projets/11/taches",
  date: "2026-12-01",
  projet: { id: 11, name: "Concevoir sa forêt comestible", hub_id: 1, archived: false, read_only: false, outils: {} },
  todoset: {
    id: 100, title: "Tâches", listes_terminees_affichees: false,
    libres: { list_id: 101, taches: [tache(11, "Réserver la salle")], terminees: [] },
    listes: [{ id: 200, title: "Avant le week-end", description: null, terminee: false, taches: [tache(21, "Imprimer les feuilles", { due_on: "2027-01-05" })], groupes: [], terminees: [] }],
  },
};

const SANS: TachesSession = { ...AVEC, can_enable: true, outil_url: null, todoset: null };

type Appel = { url: string; method: string; body: unknown };

function stub({ donnees = AVEC, echec = false }: { donnees?: TachesSession; echec?: boolean } = {}) {
  const appels: Appel[] = [];
  let etat = structuredClone(donnees);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const chemin = url.replace(/^\/api\/v1/, "");
      const method = init.method ?? "GET";
      if (method !== "GET") {
        const body = init.body ? JSON.parse(String(init.body)) : undefined;
        appels.push({ url: chemin, method, body });
        if (echec) return ok({ error: { code: "read_only_project" } }, 403);
        if (chemin.endsWith("/tasks/seed")) {
          etat = { ...structuredClone(AVEC), todoset: { ...AVEC.todoset!, libres: { list_id: null, taches: [], terminees: [] }, listes: [] } };
          return ok({ todoset_id: 100 }, 201);
        }
        if (chemin === "/my/academy/sessions/4/tasks") {
          etat.todoset!.libres.taches.push(tache(99, body.title));
          const absent = body.assignee_ids?.includes(6) ? { avertissement: "Tom Exemple est absent·e, de retour le 9 janv." } : {};
          return ok({ tache: { id: 99, title: body.title }, ...absent }, 201);
        }
        return ok({});
      }
      if (chemin === "/my/academy/sessions/4/tasks") return ok({ academy_session_tasks: etat });
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return { appels };
}

function renderPage(entree = "/academy/sessions/4/taches") {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Academy, l'onglet Tâches d'une session", () => {
  it("reads the session's lists like a project's, and links the whole tool", async () => {
    stub();
    renderPage();
    expect(await screen.findByRole("heading", { name: "Tâches", level: 2 })).toBeInTheDocument();
    expect(screen.getByRole("checkbox", { name: "Imprimer les feuilles" })).toBeInTheDocument();
    expect(screen.getByRole("checkbox", { name: "Réserver la salle" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Ouvrir l'outil Tâches" })).toHaveAttribute("href", "/projets/11/taches");
    expect(screen.getByRole("link", { name: "Tâches" })).toHaveAttribute("aria-current", "page");
  });

  it("adds a task with its due date and who it is for, announces it and gives the focus back", async () => {
    const { appels } = stub();
    renderPage();
    const ajouter = await screen.findByRole("button", { name: "Ajouter une tâche" });
    fireEvent.click(ajouter);
    const form = screen.getByTestId("session-task-form");
    await waitFor(() => expect(within(form).getByRole("textbox", { name: "Tâche" })).toHaveFocus());

    fireEvent.click(within(form).getByRole("button", { name: "Ajouter" }));
    expect(await within(form).findByRole("alert")).toHaveTextContent("Écris ce qu'il faut faire.");
    expect(within(form).getByRole("textbox", { name: "Tâche" })).toHaveAttribute("aria-invalid", "true");
    const premiere = within(form).getByRole("alert");
    fireEvent.click(within(form).getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(within(form).getByRole("alert")).not.toBe(premiere));
    expect(within(form).getByRole("alert")).toHaveTextContent("Écris ce qu'il faut faire.");

    fireEvent.change(within(form).getByRole("textbox", { name: "Tâche" }), { target: { value: " Prévoir le pique-nique " } });
    fireEvent.change(within(form).getByLabelText("Échéance"), { target: { value: "2027-01-08" } });
    fireEvent.change(within(form).getByRole("combobox", { name: "Pour" }), { target: { value: "6" } });
    fireEvent.click(within(form).getByRole("button", { name: "Ajouter" }));

    await waitFor(() => expect(screen.getByTestId("taches-annonce")).toHaveTextContent("Tâche ajoutée : Prévoir le pique-nique. Tom Exemple est absent·e, de retour le 9 janv."));
    expect(appels).toEqual([{ url: "/my/academy/sessions/4/tasks", method: "POST", body: { title: "Prévoir le pique-nique", due_on: "2027-01-08", assignee_ids: [6] } }]);
    await waitFor(() => expect(screen.getByRole("button", { name: "Ajouter une tâche" })).toHaveFocus());
    expect(await screen.findByRole("checkbox", { name: "Prévoir le pique-nique" })).toBeInTheDocument();

    // La même tâche une seconde fois : l'annonce se vide puis revient, pour être relue.
    fireEvent.click(screen.getByRole("button", { name: "Ajouter une tâche" }));
    const encore = screen.getByTestId("session-task-form");
    fireEvent.change(within(encore).getByRole("textbox", { name: "Tâche" }), { target: { value: "Prévoir le pique-nique" } });
    fireEvent.click(within(encore).getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(screen.getByTestId("taches-annonce")).toHaveTextContent(/^$/));
    await waitFor(() => expect(screen.getByTestId("taches-annonce")).toHaveTextContent("Tâche ajoutée : Prévoir le pique-nique."));
  });

  it("Escape closes the form and returns to the button", async () => {
    stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Ajouter une tâche" }));
    const champ = within(screen.getByTestId("session-task-form")).getByRole("textbox", { name: "Tâche" });
    fireEvent.keyDown(champ, { key: "Escape" });
    await waitFor(() => expect(screen.getByRole("button", { name: "Ajouter une tâche" })).toHaveFocus());
    expect(screen.queryByTestId("session-task-form")).not.toBeInTheDocument();
  });

  it("a session without the tool offers to enable it; the focus then goes to the title", async () => {
    const { appels } = stub({ donnees: SANS });
    renderPage();
    expect(await screen.findByText("La session n'a pas encore de liste de tâches.")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Ajouter une tâche" })).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Activer les tâches" }));
    await waitFor(() => expect(screen.getByTestId("taches-annonce")).toHaveTextContent("Les tâches sont activées pour cette session."));
    await waitFor(() => expect(screen.getByRole("heading", { name: "Tâches", level: 2 })).toHaveFocus());
    expect(await screen.findByRole("button", { name: "Ajouter une tâche" })).toBeInTheDocument();
    expect(appels.map((a) => a.url)).toEqual(["/my/academy/sessions/4/tasks/seed"]);
  });

  it("enabling refused: an alert that takes the focus", async () => {
    stub({ donnees: SANS, echec: true });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Activer les tâches" }));
    await waitFor(() => expect(screen.getByRole("alert")).toHaveTextContent("Tu ne fais que lire cette session"));
    await waitFor(() => expect(screen.getByRole("alert")).toHaveFocus());
  });

  it("who only reads gets neither the add button nor the enable button", async () => {
    stub({ donnees: { ...SANS, can_write: false, can_enable: false, personnes: [] } });
    renderPage();
    expect(await screen.findByText("La session n'a pas encore de liste de tâches.")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Activer les tâches" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Ajouter une tâche" })).not.toBeInTheDocument();
  });
});
