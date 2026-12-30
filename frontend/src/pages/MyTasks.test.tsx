import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import type { Entrusted, Open, Finished } from "../api/myTasks";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const TWO_HUBS = [{ id: 1, name: "Semisto Wallonie" }, { id: 2, name: "Semisto Catalunya" }];

const task = (id: number, title: string, extra: Partial<Open["taches"][number]> = {}) => ({
  id, title, type: "Todo", due_on: null, project: "Chantier participatif", project_id: 5, hub_id: 1, list: "Préparatifs", prioritaire: false, completable: true, ...extra,
});

const OPEN: Open = {
  date: "2026-12-01",
  hubs: TWO_HUBS,
  taches: [
    task(11, "Confirmer les outils", { due_on: "2026-11-28" }),
    task(12, "Relire l'article", { due_on: "2026-12-01", project: "Newsletter", project_id: 6, hub_id: 2, list: null }),
    task(13, "Appeler la pépinière", { prioritaire: true }),
    task(14, "Commander les piquets", { due_on: "2026-12-04" }),
    task(15, "Préparer le bilan", { due_on: "2027-01-15" }),
    task(16, "Trier les graines"),
  ],
  rappels: [{ id: 3, title: "Rappeler Julie", due_on: "2026-12-01", hub_id: 1, completed_at: null, notes_excerpt: "Appeler le notaire avant vendredi" }],
};

const REMINDER = {
  personal_reminder: {
    id: 3, title: "Rappeler Julie", due_on: "2026-12-01", completed: false, completed_at: null,
    notes_html: "<p>Appeler le notaire avant vendredi</p>", notes_source_html: "<p>Appeler le notaire avant vendredi</p>", saved_message_id: null,
  },
};

const FINISHED: Finished = {
  hubs: TWO_HUBS,
  taches: [task(20, "Envoyer le devis", { completed_at: "2026-11-30T10:00:00Z" })],
  rappels: [],
};

const ENTRUSTED: Entrusted = {
  date: "2026-12-01",
  hubs: TWO_HUBS,
  groupes: [{ person: { id: 8, name: "Julie Collin" }, taches: [task(30, "Tondre la prairie", { due_on: "2026-12-03" })] }],
  terminees: [{ person: { id: 8, name: "Julie Collin" }, taches: [task(31, "Pailler le verger", { completed_at: "2026-11-30T09:00:00Z" })] }],
};

type Call = { url: string; method: string; headers: Record<string, string>; body: unknown };

// L'e-mail du lundi, tel que l'API le dit (GET /account, puis la réponse du PATCH).
let monday = false;
// Le compte refuse tant que ce drapeau est levé (les tests de « Réessayer » le baissent en cours de route).
let refuseAccount = false;
const account = () => ({ account: { notifications: { weekly_tasks_email_enabled: monday } }, choices: {}, timesheet_ratio: null });

function stub({ ouvertes: open = OPEN, echec: failure = false, accountInFailure = false }: { ouvertes?: Open; echec?: boolean; accountInFailure?: boolean } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      calls.push({ url, method, headers: (init.headers ?? {}) as Record<string, string>, body: init.body ? JSON.parse(String(init.body)) : null });
      const json = (data: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(data), { status }));
      if (url.endsWith("/account/weekly_tasks_email")) {
        monday = (JSON.parse(String(init.body)) as { enabled: boolean }).enabled;
        return json(account());
      }
      if (method !== "GET") return json({});
      if (url.endsWith("/me")) return json(ME);
      if (url.endsWith("/account")) return accountInFailure || refuseAccount ? json({ error: "boom" }, 500) : json(account());
      if (failure) return json({ error: "boom" }, 500);
      if (url.endsWith("/my/tasks")) return json({ my_tasks: open });
      if (url.endsWith("/my/tasks/completed")) return json({ my_tasks: FINISHED });
      if (url.endsWith("/my/tasks/delegated")) return json({ my_tasks: ENTRUSTED });
      if (url.endsWith("/my/reminders/3")) return json(REMINDER);
      if (url.endsWith("/my/tasks/choices")) return json({ my_task_choices: { hubs: [{ id: 1, name: "Semisto Wallonie", projects: [], meetings: [], destinations: [] }] } });
      return json({}, 404);
    }),
  );
  return calls;
}

function renderPage(entry = "/my/tasks") {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const titles = (section: HTMLElement) => within(section).getAllByRole("heading", { level: 2 }).map((h) => h.textContent);

describe("Mes tâches", () => {
  beforeEach(() => {
    monday = false;
    refuseAccount = false;
  });
  // Démonter d'abord : une relecture lancée par un geste ne doit pas partir
  // vers le vrai fetch une fois le faux retiré.
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("Ma journée : les rappels en post-it au-dessus, puis en retard, aujourd'hui et les étoilées", async () => {
    stub();
    renderPage();
    const day = await screen.findByRole("region", { name: "Ma journée" });
    expect(titles(day)).toEqual(["En retard", "Aujourd'hui", "Étoilées pour aujourd'hui"]);
    expect(within(day).getByRole("link", { name: "Confirmer les outils" })).toHaveAttribute("href", "/open/recording/11");
    expect(within(day).getByText(/En retard :/)).toBeInTheDocument();
    expect(within(day).queryByText("Rappeler Julie")).not.toBeInTheDocument();
    const reminders = screen.getByRole("region", { name: "Mes rappels" });
    expect(within(reminders).getByRole("button", { name: "Rappeler Julie" })).toBeInTheDocument();
    expect(within(reminders).getByText("Appeler le notaire avant vendredi")).toBeInTheDocument();
    expect(within(day).getByRole("link", { name: "Appeler la pépinière" })).toBeInTheDocument();
    expect(within(day).queryByText("Commander les piquets")).not.toBeInTheDocument();
    const button = screen.getByRole("button", { name: /^Ma journée/ });
    expect(button).toHaveAttribute("aria-pressed", "true");
    expect(button).toHaveAccessibleName("Ma journée, 3 tâches");
  });

  it("un rappel s'ouvre dans un tiroir : on y change le titre et l'échéance", async () => {
    const calls = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Rappeler Julie" }));
    const drawer = await screen.findByTestId("panneau-rappel");
    const title = await within(drawer).findByRole("textbox", { name: "Titre" });
    expect(await within(drawer).findByText("Appeler le notaire avant vendredi", {}, { timeout: 3000 })).toBeInTheDocument();
    fireEvent.change(title, { target: { value: "Rappeler Julie Collin" } });
    fireEvent.change(within(drawer).getByLabelText("Échéance (facultative)"), { target: { value: "2026-12-05" } });
    fireEvent.click(within(drawer).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls.some((a) => a.method === "PATCH")).toBe(true));
    const patch = calls.find((a) => a.method === "PATCH")!;
    expect(patch.url).toMatch(/\/api\/v1\/my\/reminders\/3$/);
    expect(patch.body).toEqual({ personal_reminder: { title: "Rappeler Julie Collin", due_on: "2026-12-05" } });
    expect(patch.headers["X-Hub-Id"]).toBe("1");
  });

  it("supprimer un rappel demande confirmation", async () => {
    const calls = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Rappeler Julie" }));
    const drawer = await screen.findByTestId("panneau-rappel");
    fireEvent.click(await within(drawer).findByRole("button", { name: "Supprimer" }));
    const modal = await screen.findByTestId("rappel-supprimer-confirmation");
    expect(calls.some((a) => a.method === "DELETE")).toBe(false);
    fireEvent.click(within(modal).getByRole("button", { name: "Supprimer" }));
    await waitFor(() => expect(calls.some((a) => a.method === "DELETE" && /\/my\/reminders\/3$/.test(a.url))).toBe(true));
  });

  it("« Nouveau rappel » ouvre le formulaire sur « Rappel perso »", async () => {
    stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: /Nouveau rappel/ }));
    expect(await screen.findByRole("radio", { name: "Rappel perso" })).toBeChecked();
  });

  it("Toutes : groupées par échéance, avec le hub quand on en a plusieurs", async () => {
    stub();
    renderPage("/my/tasks?view=toutes");
    await screen.findByRole("region", { name: "Sans échéance" });
    const names = screen.getAllByRole("region").map((r) => r.getAttribute("aria-label"));
    expect(names).toEqual(["Mes rappels", "En retard", "Aujourd'hui", "Cette semaine", "Plus tard", "Sans échéance"]);
    const today = screen.getByRole("region", { name: "Aujourd'hui" });
    expect(within(today).getByText("Semisto Catalunya")).toBeInTheDocument();
    expect(within(screen.getByRole("region", { name: "Cette semaine" })).getByText("Commander les piquets")).toBeInTheDocument();
  });

  it("un seul hub : ni étiquette ni filtre de hub", async () => {
    stub({ ouvertes: { ...OPEN, hubs: [{ id: 1, name: "Semisto Wallonie" }], taches: OPEN.taches.map((t) => ({ ...t, hub_id: 1 })) } });
    renderPage("/my/tasks?view=toutes");
    await screen.findByRole("region", { name: "Sans échéance" });
    expect(screen.queryByText("Semisto Wallonie")).not.toBeInTheDocument();
    expect(screen.queryByRole("combobox", { name: "Hub" })).not.toBeInTheDocument();
  });

  it("les filtres texte, hub et projet se combinent", async () => {
    stub();
    renderPage("/my/tasks?view=toutes");
    await screen.findByRole("region", { name: "Sans échéance" });
    fireEvent.change(screen.getByRole("combobox", { name: "Hub" }), { target: { value: "2" } });
    expect(screen.getByText("Relire l'article")).toBeInTheDocument();
    expect(screen.queryByText("Confirmer les outils")).not.toBeInTheDocument();
    fireEvent.change(screen.getByRole("combobox", { name: "Hub" }), { target: { value: "" } });
    fireEvent.change(screen.getByRole("combobox", { name: "Projet" }), { target: { value: "chantier" } });
    expect(screen.queryByText("Relire l'article")).not.toBeInTheDocument();
    fireEvent.change(screen.getByRole("searchbox", { name: "Filtrer" }), { target: { value: "piquets" } });
    expect(screen.getAllByRole("region")).toHaveLength(1);
    expect(screen.getByText("Commander les piquets")).toBeInTheDocument();
  });

  it("cocher une tâche passe par la spine avec le hub de la ligne", async () => {
    const calls = stub();
    renderPage("/my/tasks?view=toutes");
    fireEvent.click(await screen.findByRole("button", { name: "Marquer « Relire l'article » comme faite" }));
    await waitFor(() => expect(calls.some((a) => a.method === "PATCH")).toBe(true));
    const patch = calls.find((a) => a.method === "PATCH")!;
    expect(patch.url).toMatch(/\/api\/v1\/recordings\/12$/);
    expect(patch.body).toEqual({ completed: true });
    expect(patch.headers["X-Hub-Id"]).toBe("2");
  });

  it("cocher un rappel passe par mes rappels", async () => {
    const calls = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Marquer « Rappeler Julie » comme fait" }));
    await waitFor(() => expect(calls.some((a) => a.method === "PATCH")).toBe(true));
    const patch = calls.find((a) => a.method === "PATCH")!;
    expect(patch.url).toMatch(/\/api\/v1\/my\/reminders\/3$/);
    expect(patch.body).toEqual({ personal_reminder: { completed: true } });
    expect(patch.headers["X-Hub-Id"]).toBe("1");
  });

  it("l'étoile ajoute à ma journée ou l'en retire", async () => {
    const calls = stub();
    renderPage("/my/tasks?view=toutes");
    const add = await screen.findByRole("button", { name: "Ajouter « Trier les graines » à ma journée" });
    expect(add).toHaveAttribute("aria-pressed", "false");
    fireEvent.click(add);
    fireEvent.click(screen.getByRole("button", { name: "Retirer « Appeler la pépinière » de ma journée" }));
    await waitFor(() => expect(calls.filter((a) => a.url.endsWith("/up_next"))).toHaveLength(2));
    const actions = calls.filter((a) => a.url.endsWith("/up_next")).map((a) => `${a.method} ${a.url.split("/v1")[1]}`);
    expect(actions).toEqual(["POST /recordings/16/up_next", "DELETE /recordings/13/up_next"]);
  });

  it("Assignées par moi : groupées par personne, en lecture seule", async () => {
    stub();
    // Arrivée directe par l'adresse : sous Node 24, un changement de vue dans
    // jsdom fait construire à React Router un Request avec l'AbortSignal de
    // jsdom, que undici refuse (le navigateur, lui, n'a pas ce problème).
    renderPage("/my/tasks?view=confiees");
    expect(await screen.findByRole("button", { name: "Assignées par moi" })).toHaveAttribute("aria-pressed", "true");
    const group = await screen.findByRole("region", { name: "Julie Collin" });
    expect(within(group).getByText("Tondre la prairie")).toBeInTheDocument();
    expect(within(group).queryByRole("button")).not.toBeInTheDocument();
    fireEvent.click(screen.getByText("Voir ce qui est fait"));
    const done = screen.getByRole("region", { name: "Julie Collin, fait" });
    expect(within(done).getByText("Pailler le verger").closest("p")).toHaveClass("line-through");
  });

  it("le filtre ignore les accents", async () => {
    stub();
    renderPage("/my/tasks?view=toutes");
    await screen.findByRole("region", { name: "Sans échéance" });
    fireEvent.change(screen.getByRole("searchbox", { name: "Filtrer" }), { target: { value: "pepiniere" } });
    expect(screen.getByText("Appeler la pépinière")).toBeInTheDocument();
    expect(screen.queryByText("Trier les graines")).not.toBeInTheDocument();
  });

  it("après avoir coché, le focus passe à la case suivante et c'est annoncé", async () => {
    stub();
    renderPage("/my/tasks?view=toutes");
    const first = await screen.findByRole("button", { name: "Marquer « Confirmer les outils » comme faite" });
    fireEvent.click(first);
    await waitFor(() => expect(screen.getByRole("status")).toHaveTextContent("« Confirmer les outils » est faite."));
    expect(document.activeElement).toHaveAccessibleName("Marquer « Relire l'article » comme faite");
  });

  it("Terminées : les plus récentes, barrées", async () => {
    stub();
    renderPage("/my/tasks?view=terminees");
    const group = await screen.findByRole("region", { name: "Les plus récentes" });
    expect(within(group).getByText("Envoyer le devis").closest("p")).toHaveClass("line-through");
  });

  it("Ma journée vide invite à étoiler", async () => {
    stub({ ouvertes: { ...OPEN, taches: [task(16, "Trier les graines")], rappels: [] } });
    renderPage();
    expect(await screen.findByText(/Rien pour aujourd'hui\. Étoile une tâche/)).toBeInTheDocument();
  });

  it("dit quand la liste ne charge pas, et permet de réessayer", async () => {
    stub({ echec: true });
    renderPage();
    expect(await screen.findByText("Impossible de charger tes tâches.", {}, { timeout: 5000 })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Réessayer" })).toBeInTheDocument();
  });

  it("la navigation mène à Mes tâches dans la nouvelle interface", async () => {
    stub();
    renderPage();
    await screen.findByRole("region", { name: "Ma journée" });
    const [rail, mobile] = screen.getAllByRole("navigation", { name: "Navigation principale" });
    expect(within(rail!).queryByRole("link", { name: "Mes tâches" })).toBeNull();
    expect(within(mobile!).getByRole("link", { name: "Mes tâches" })).toHaveAttribute("href", "/my/tasks");
  });

  it("le filtre `?q=` de l'ancienne adresse est lu, et filtre aussi les terminées", async () => {
    stub();
    renderPage("/my/tasks?view=terminees&q=zzz");
    expect(await screen.findByText("Aucune tâche terminée ne correspond à ce filtre.")).toBeInTheDocument();
    expect(screen.getByRole("searchbox", { name: "Filtrer" })).toHaveValue("zzz");
    fireEvent.change(screen.getByRole("searchbox", { name: "Filtrer" }), { target: { value: "devis" } });
    expect(await screen.findByText("Envoyer le devis")).toBeInTheDocument();
  });

  it("le filtre texte s'applique aux tâches assignées par moi", async () => {
    stub();
    renderPage("/my/tasks?view=confiees&q=prairie");
    expect(await screen.findByText("Tondre la prairie")).toBeInTheDocument();
    fireEvent.change(screen.getByRole("searchbox", { name: "Filtrer" }), { target: { value: "inconnu" } });
    expect(await screen.findByText("Aucune tâche confiée ne correspond à ce filtre.")).toBeInTheDocument();
  });

  it("l'e-mail du lundi se règle d'ici, et c'est annoncé", async () => {
    const calls = stub();
    renderPage();
    const toggle = await screen.findByRole("switch", { name: "Recevoir tes tâches par e-mail chaque lundi" });
    expect(toggle).toHaveAttribute("aria-checked", "false");
    fireEvent.click(toggle);
    await waitFor(() => expect(screen.getByRole("switch", { name: "Tes tâches par e-mail chaque lundi" })).toHaveAttribute("aria-checked", "true"));
    const patch = calls.find((a) => a.method === "PATCH" && a.url.endsWith("/account/weekly_tasks_email"));
    expect(patch?.body).toEqual({ enabled: true });
    expect(await screen.findByText("Tu recevras tes tâches par e-mail chaque lundi.")).toBeInTheDocument();
  });

  it("si le compte ne se lit pas, le réglage de l'e-mail du lundi le dit au lieu de disparaître", async () => {
    stub({ accountInFailure: true });
    renderPage();
    const alert = await screen.findByTestId("weekly-tasks-echec", undefined, { timeout: 5000 });
    expect(within(alert).getByRole("button", { name: "Réessayer" })).toBeInTheDocument();
    expect(alert).toHaveTextContent("Impossible de charger le réglage de l'e-mail du lundi.");
  });

  // Le focus ne passe jamais sur BODY : on l'échantillonne pendant tout l'essai, pas seulement à la fin.
  const monitorFocus = () => {
    const on_body: number[] = [];
    const timer = setInterval(() => {
      if (document.activeElement === document.body) on_body.push(Date.now());
    }, 10);
    return { on_body, stop: () => clearInterval(timer) };
  };

  it("« Réessayer » de l'e-mail du lundi garde le focus pendant l'essai, puis le donne à la bascule", async () => {
    refuseAccount = true;
    stub();
    renderPage();
    const alert = await screen.findByTestId("weekly-tasks-echec", undefined, { timeout: 8000 });
    const button = within(alert).getByRole("button", { name: "Réessayer" });
    button.focus();
    refuseAccount = false;
    const eve = monitorFocus();
    fireEvent.click(button);
    await waitFor(() => expect(screen.getByTestId("weekly-tasks-toggle")).toHaveFocus(), { timeout: 8000 });
    eve.stop();
    expect(eve.on_body).toEqual([]);
    expect(screen.queryByTestId("weekly-tasks-echec")).toBeNull();
  }, 20000);

  it("« Réessayer » de l'e-mail du lundi qui échoue encore laisse le bouton monté et focalisé", async () => {
    refuseAccount = true;
    stub();
    renderPage();
    const alert = await screen.findByTestId("weekly-tasks-echec", undefined, { timeout: 8000 });
    const button = within(alert).getByRole("button", { name: "Réessayer" });
    button.focus();
    const eve = monitorFocus();
    fireEvent.click(button);
    await waitFor(() => expect(screen.getByRole("button", { name: "Nouvel essai…" })).toHaveFocus());
    await waitFor(() => expect(screen.getByRole("button", { name: "Réessayer" })).toHaveFocus(), { timeout: 8000 });
    eve.stop();
    expect(eve.on_body).toEqual([]);
    expect(screen.getByTestId("weekly-tasks-echec")).toBeInTheDocument();
    expect(screen.queryByTestId("weekly-tasks-toggle")).toBeNull();
  }, 20000);
});
