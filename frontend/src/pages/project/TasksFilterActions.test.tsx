import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ProjectTask, ProjectTasks } from "../../api/projectTodoset";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const task = (id: number, title: string): ProjectTask => ({
  id, title, completed: false, due_on: null, completable: true, recurrence: null,
  assignees: [], sous_taches: null, commentaires: 0, notes: false,
});

const base = (extra: Partial<NonNullable<ProjectTasks["todoset"]>> = {}, singleReading = false): ProjectTasks => ({
  date: "2026-12-01",
  projet: { id: 7, name: "Verger d'Erpent", hub_id: 2, archived: false, read_only: singleReading, outils: { messages: 70, documents: 71 } },
  todoset: {
    id: 100, title: "Tâches", listes_terminees_affichees: false,
    libres: { list_id: 101, taches: [], terminees: [] },
    listes: [
      { id: 200, title: "Printemps", description: null, terminee: false, taches: [task(21, "Tailler les pommiers"), task(22, "Pailler les buttes")], groupes: [], terminees: [] },
    ],
    filtre: null,
    abonne: false,
    personnes: singleReading ? [] : [{ id: 5, name: "Julie Exemple" }, { id: 6, name: "Tom Exemple" }],
    cibles: singleReading ? [] : [{ id: 200, title: "Printemps", liste: null }, { id: 210, title: "Semis", liste: "Printemps" }],
    ...extra,
  },
});

type Call = { url: string; method: string; body: unknown };

function stub(data: ProjectTasks, options: { bulkFailure?: string } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      calls.push({ url, method, body });
      const answer = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return answer(ME);
      if (url.match(/\/todosets\/\d+\/todos\/bulk$/)) {
        if (options.bulkFailure) return answer({ error: { code: options.bulkFailure } }, 422);
        return answer({ bulk_action: body.bulk_action, count: body.ids.length, absent_assignees: [] });
      }
      if (url.match(/\/recordings\/100\/subscription$/)) return answer({}, method === "POST" ? 201 : 200);
      if (url.includes("/my/projects/7/todoset")) return answer({ project_todoset: data });
      return answer({ error: { code: "not_found" } }, 404);
    }),
  );
  return calls;
}

function renderPage(entry = "/projects/7/tasks") {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

async function openMenu() {
  const button = await screen.findByRole("button", { name: "Plus d'actions" });
  fireEvent.click(button);
  const menu = await screen.findByRole("menu", { name: "Plus d'actions" });
  return { bouton: button, menu };
}

describe("Tâches : filtre, notification, lien, gestes groupés", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le filtre ?q= part au serveur, et « Effacer le filtre » le retire et rend le focus au champ", async () => {
    const calls = stub(base({ filtre: "xyz", listes: [] }));
    const router = renderPage("/projects/7/tasks?q=xyz");
    expect(await screen.findByText("Aucune tâche ne correspond à « xyz ».")).toBeInTheDocument();
    expect(calls.some((a) => a.url.includes("/todoset?q=xyz"))).toBe(true);
    fireEvent.click(screen.getByRole("button", { name: "Effacer le filtre" }));
    await waitFor(() => expect(router.state.location.search).toBe(""));
    expect(document.activeElement).toBe(screen.getByRole("searchbox", { name: "Filtrer les tâches" }));
  });

  it("taper dans « Filtrer les tâches » met q dans l'adresse", async () => {
    stub(base());
    const router = renderPage();
    fireEvent.change(await screen.findByRole("searchbox", { name: "Filtrer les tâches" }), { target: { value: "pomm" } });
    await waitFor(() => expect(router.state.location.search).toBe("?q=pomm"));
  });

  it("les gestes d'outil sont derrière ···, pas en ligne toujours visible", async () => {
    stub(base());
    renderPage();
    await screen.findByRole("button", { name: "Plus d'actions" });
    expect(screen.queryByRole("button", { name: "Me notifier quand des tâches sont ajoutées" })).toBeNull();
    expect(screen.queryByRole("button", { name: "Copier le lien" })).toBeNull();
    expect(screen.queryByText("Paramètres du hill chart")).toBeNull();
    const { menu } = await openMenu();
    expect(within(menu).getByRole("menuitem", { name: "Me notifier quand des tâches sont ajoutées" })).toBeInTheDocument();
    expect(within(menu).getByRole("menuitem", { name: "Copier le lien" })).toBeInTheDocument();
    expect(within(menu).queryByText("Paramètres du hill chart")).toBeNull();
  });

  it("··· est dans l'en-tête de page (bandeau titre / onglets), pas dans le corps des listes", async () => {
    stub(base());
    renderPage();
    const button = await screen.findByRole("button", { name: "Plus d'actions" });
    const header = screen.getByRole("banner");
    expect(header).toContainElement(button);
    expect(within(header).getByRole("heading", { level: 1, name: "Verger d'Erpent" })).toBeInTheDocument();
    expect(within(header).getByRole("navigation", { name: "Onglets du projet" })).toBeInTheDocument();
  });

  it("« Me notifier » bascule l'abonnement à l'outil (POST puis DELETE) et le dit", async () => {
    const calls = stub(base());
    renderPage();
    let { menu } = await openMenu();
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Me notifier quand des tâches sont ajoutées" }));
    await waitFor(() => expect(calls.some((a) => a.method === "POST" && a.url.endsWith("/recordings/100/subscription"))).toBe(true));
    ({ menu } = await openMenu());
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Ne plus me notifier quand des tâches sont ajoutées" }));
    await waitFor(() => expect(calls.some((a) => a.method === "DELETE" && a.url.endsWith("/recordings/100/subscription"))).toBe(true));
  });

  it("en lecture seule : ni notification, ni cases de sélection ; « Copier le lien » reste dans ···", async () => {
    stub(base({}, true));
    renderPage();
    await screen.findByRole("heading", { level: 1, name: "Verger d'Erpent" });
    expect(screen.queryByRole("checkbox", { name: /Sélectionner/ })).not.toBeInTheDocument();
    const { menu } = await openMenu();
    expect(within(menu).queryByRole("menuitem", { name: /Me notifier/ })).toBeNull();
    expect(within(menu).getByRole("menuitem", { name: "Copier le lien" })).toBeInTheDocument();
  });

  it("« Copier le lien » copie l'adresse de l'écran et l'annonce", async () => {
    stub(base());
    const write = vi.fn().mockResolvedValue(undefined);
    vi.stubGlobal("navigator", { ...navigator, clipboard: { writeText: write } });
    renderPage();
    const { menu } = await openMenu();
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Copier le lien" }));
    await waitFor(() => expect(write).toHaveBeenCalledTimes(1));
    await waitFor(() => expect(screen.getAllByRole("status").some((s) => s.textContent === "Lien copié.")).toBe(true));
  });

  it("Échap ferme le menu et rend le focus au bouton ···", async () => {
    stub(base());
    renderPage();
    const { bouton: button, menu } = await openMenu();
    expect(button).toHaveAttribute("aria-expanded", "true");
    fireEvent.keyDown(menu, { key: "Escape" });
    expect(screen.queryByRole("menu")).toBeNull();
    expect(document.activeElement).toBe(button);
  });

  it("cocher des tâches fait apparaître la barre ; assigner envoie le lot, vide la sélection et l'annonce", async () => {
    const calls = stub(base());
    renderPage();
    expect(screen.queryByTestId("barre-groupee")).not.toBeInTheDocument();
    fireEvent.click(await screen.findByRole("checkbox", { name: "Sélectionner « Tailler les pommiers »" }));
    fireEvent.click(screen.getByRole("checkbox", { name: "Sélectionner « Pailler les buttes »" }));
    const bar = await screen.findByTestId("barre-groupee");
    expect(within(bar).getByText("2 tâches sélectionnées")).toBeInTheDocument();
    // Sans personne choisie, rien ne part.
    fireEvent.click(within(bar).getByRole("button", { name: "Assigner" }));
    expect(await within(bar).findByRole("alert")).toHaveTextContent("Choisis d'abord une personne");
    expect(calls.some((a) => a.url.includes("/bulk"))).toBe(false);
    const field = within(bar).getByRole("combobox", { name: "Assigner à" });
    fireEvent.focus(field);
    fireEvent.click(field);
    fireEvent.click(await screen.findByRole("option", { name: "Tom Exemple" }));
    fireEvent.click(within(bar).getByRole("button", { name: "Assigner" }));
    await waitFor(() => expect(calls.find((a) => a.url.endsWith("/todosets/100/todos/bulk"))?.body).toEqual({ bulk_action: "assign", ids: [21, 22], assignee_ids: [6] }));
    await waitFor(() => expect(screen.queryByTestId("barre-groupee")).not.toBeInTheDocument());
    await waitFor(() => expect(screen.getAllByRole("status").some((s) => s.textContent === "2 tâches réassignées.")).toBe(true));
  });

  it("la corbeille se confirme : rien ne part avant « Mettre à la corbeille » dans la confirmation, puis confirmed est envoyé", async () => {
    const calls = stub(base());
    renderPage();
    fireEvent.click(await screen.findByRole("checkbox", { name: "Sélectionner « Tailler les pommiers »" }));
    const bar = await screen.findByTestId("barre-groupee");
    fireEvent.click(within(bar).getByRole("button", { name: "Mettre à la corbeille" }));
    const confirmation = await within(bar).findByRole("group", { name: "Mettre à la corbeille" });
    expect(calls.some((a) => a.url.includes("/bulk"))).toBe(false);
    fireEvent.click(within(confirmation).getByRole("button", { name: "Mettre à la corbeille" }));
    await waitFor(() => expect(calls.find((a) => a.url.includes("/bulk"))?.body).toEqual({ bulk_action: "trash", ids: [21], confirmed: true }));
  });

  it("décaler, poser une échéance et déplacer envoient les bons paramètres ; un refus du serveur reste dans la barre", async () => {
    const calls = stub(base(), { bulkFailure: "read_only_project" });
    renderPage();
    fireEvent.click(await screen.findByRole("checkbox", { name: "Sélectionner « Tailler les pommiers »" }));
    const bar = await screen.findByTestId("barre-groupee");
    fireEvent.change(within(bar).getByLabelText("Décaler de (jours)"), { target: { value: "-3" } });
    fireEvent.click(within(bar).getByRole("button", { name: "Décaler" }));
    await waitFor(() => expect(calls.find((a) => a.url.includes("/bulk"))?.body).toEqual({ bulk_action: "shift", ids: [21], days: -3 }));
    expect(await within(bar).findByRole("alert")).toHaveTextContent("Tu lis ce projet sans pouvoir y écrire.");
    // La sélection n'est pas perdue sur un refus.
    expect(screen.getByRole("checkbox", { name: "Sélectionner « Tailler les pommiers »" })).toBeChecked();
    fireEvent.change(within(bar).getByLabelText("Échéance"), { target: { value: "2026-12-24" } });
    fireEvent.click(within(bar).getByRole("button", { name: "Poser l'échéance" }));
    await waitFor(() => expect(calls.filter((a) => a.url.includes("/bulk")).at(-1)?.body).toEqual({ bulk_action: "due", ids: [21], due_on: "2026-12-24" }));
    // Les listes et groupes où ranger : le groupe se lit « liste : groupe ».
    const target = within(bar).getByRole("combobox", { name: "Déplacer vers" });
    fireEvent.focus(target);
    fireEvent.click(target);
    fireEvent.click(await screen.findByRole("option", { name: "Printemps : Semis" }));
    fireEvent.click(within(bar).getByRole("button", { name: "Déplacer" }));
    await waitFor(() => expect(calls.filter((a) => a.url.includes("/bulk")).at(-1)?.body).toEqual({ bulk_action: "move", ids: [21], target_id: 210 }));
  });

  it("« Tout décocher » vide la sélection et ferme la barre", async () => {
    stub(base());
    renderPage();
    fireEvent.click(await screen.findByRole("checkbox", { name: "Sélectionner « Tailler les pommiers »" }));
    fireEvent.click(await screen.findByRole("button", { name: "Tout décocher" }));
    await waitFor(() => expect(screen.queryByTestId("barre-groupee")).not.toBeInTheDocument());
    expect(screen.getByRole("checkbox", { name: "Sélectionner « Tailler les pommiers »" })).not.toBeChecked();
    // Le bouton a disparu avec la barre : le focus va au titre de l'écran, pas sur BODY.
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { level: 1, name: "Verger d'Erpent" })));
  });

  it("un geste sans sa saisie rattache l'erreur au champ (aria-invalid, aria-describedby) et lui rend le focus, sans seconde annonce", async () => {
    const calls = stub(base());
    renderPage();
    fireEvent.click(await screen.findByRole("checkbox", { name: "Sélectionner « Tailler les pommiers »" }));
    const bar = await screen.findByTestId("barre-groupee");
    fireEvent.click(within(bar).getByRole("button", { name: "Poser l'échéance" }));
    const field = within(bar).getByLabelText("Échéance");
    expect(field).toHaveAttribute("aria-invalid", "true");
    const alert = within(bar).getByRole("alert");
    expect(alert).toHaveTextContent("Choisis d'abord une date d'échéance.");
    expect(field.getAttribute("aria-describedby")).toBe(alert.id);
    expect(document.activeElement).toBe(field);
    // Une seule annonce : le role="alert" de la barre ; la région d'état de l'écran reste vide.
    expect(screen.queryAllByText("Choisis d'abord une date d'échéance.")).toHaveLength(1);
    expect(calls.some((a) => a.url.includes("/bulk"))).toBe(false);

    fireEvent.click(within(bar).getByRole("button", { name: "Assigner" }));
    const person = within(bar).getByRole("combobox", { name: "Assigner à" });
    expect(person).toHaveAttribute("aria-invalid", "true");
    expect(person.getAttribute("aria-describedby")).toBe(within(bar).getByRole("alert").id);
    expect(document.activeElement).toBe(person);
    expect(field).not.toHaveAttribute("aria-invalid");
  });
});
