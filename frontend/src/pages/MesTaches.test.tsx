import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import type { Confiees, Ouvertes, Terminees } from "../api/myTasks";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const DEUX_HUBS = [{ id: 1, name: "Semisto Wallonie" }, { id: 2, name: "Semisto Catalunya" }];

const tache = (id: number, title: string, extra: Partial<Ouvertes["taches"][number]> = {}) => ({
  id, title, type: "Todo", due_on: null, project: "Chantier participatif", project_id: 5, hub_id: 1, list: "Préparatifs", prioritaire: false, completable: true, ...extra,
});

const OUVERTES: Ouvertes = {
  date: "2026-12-01",
  hubs: DEUX_HUBS,
  taches: [
    tache(11, "Confirmer les outils", { due_on: "2026-11-28" }),
    tache(12, "Relire l'article", { due_on: "2026-12-01", project: "Newsletter", project_id: 6, hub_id: 2, list: null }),
    tache(13, "Appeler la pépinière", { prioritaire: true }),
    tache(14, "Commander les piquets", { due_on: "2026-12-04" }),
    tache(15, "Préparer le bilan", { due_on: "2027-01-15" }),
    tache(16, "Trier les graines"),
  ],
  rappels: [{ id: 3, title: "Rappeler Julie", due_on: "2026-12-01", hub_id: 1, completed_at: null, notes_excerpt: "Appeler le notaire avant vendredi" }],
};

const RAPPEL = {
  personal_reminder: {
    id: 3, title: "Rappeler Julie", due_on: "2026-12-01", completed: false, completed_at: null,
    notes_html: "<p>Appeler le notaire avant vendredi</p>", notes_source_html: "<p>Appeler le notaire avant vendredi</p>", saved_message_id: null,
  },
};

const TERMINEES: Terminees = {
  hubs: DEUX_HUBS,
  taches: [tache(20, "Envoyer le devis", { completed_at: "2026-11-30T10:00:00Z" })],
  rappels: [],
};

const CONFIEES: Confiees = {
  date: "2026-12-01",
  hubs: DEUX_HUBS,
  groupes: [{ person: { id: 8, name: "Julie Collin" }, taches: [tache(30, "Tondre la prairie", { due_on: "2026-12-03" })] }],
  terminees: [{ person: { id: 8, name: "Julie Collin" }, taches: [tache(31, "Pailler le verger", { completed_at: "2026-11-30T09:00:00Z" })] }],
};

type Appel = { url: string; method: string; headers: Record<string, string>; body: unknown };

// L'e-mail du lundi, tel que l'API le dit (GET /account, puis la réponse du PATCH).
let lundi = false;
// Le compte refuse tant que ce drapeau est levé (les tests de « Réessayer » le baissent en cours de route).
let compteRefuse = false;
const compte = () => ({ account: { notifications: { weekly_tasks_email_enabled: lundi } }, choices: {}, timesheet_ratio: null });

function stub({ ouvertes = OUVERTES, echec = false, compteEnEchec = false }: { ouvertes?: Ouvertes; echec?: boolean; compteEnEchec?: boolean } = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      appels.push({ url, method, headers: (init.headers ?? {}) as Record<string, string>, body: init.body ? JSON.parse(String(init.body)) : null });
      const json = (data: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(data), { status }));
      if (url.endsWith("/account/weekly_tasks_email")) {
        lundi = (JSON.parse(String(init.body)) as { enabled: boolean }).enabled;
        return json(compte());
      }
      if (method !== "GET") return json({});
      if (url.endsWith("/me")) return json(ME);
      if (url.endsWith("/account")) return compteEnEchec || compteRefuse ? json({ error: "boom" }, 500) : json(compte());
      if (echec) return json({ error: "boom" }, 500);
      if (url.endsWith("/my/tasks")) return json({ my_tasks: ouvertes });
      if (url.endsWith("/my/tasks/completed")) return json({ my_tasks: TERMINEES });
      if (url.endsWith("/my/tasks/delegated")) return json({ my_tasks: CONFIEES });
      if (url.endsWith("/my/reminders/3")) return json(RAPPEL);
      if (url.endsWith("/my/tasks/choices")) return json({ my_task_choices: { hubs: [{ id: 1, name: "Semisto Wallonie", projects: [], meetings: [], destinations: [] }] } });
      return json({}, 404);
    }),
  );
  return appels;
}

function renderPage(entree = "/my/tasks") {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const titres = (section: HTMLElement) => within(section).getAllByRole("heading", { level: 2 }).map((h) => h.textContent);

describe("Mes tâches", () => {
  beforeEach(() => {
    lundi = false;
    compteRefuse = false;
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
    const journee = await screen.findByRole("region", { name: "Ma journée" });
    expect(titres(journee)).toEqual(["En retard", "Aujourd'hui", "Étoilées pour aujourd'hui"]);
    expect(within(journee).getByRole("link", { name: "Confirmer les outils" })).toHaveAttribute("href", "/open/recording/11");
    expect(within(journee).getByText(/En retard :/)).toBeInTheDocument();
    expect(within(journee).queryByText("Rappeler Julie")).not.toBeInTheDocument();
    const rappels = screen.getByRole("region", { name: "Mes rappels" });
    expect(within(rappels).getByRole("button", { name: "Rappeler Julie" })).toBeInTheDocument();
    expect(within(rappels).getByText("Appeler le notaire avant vendredi")).toBeInTheDocument();
    expect(within(journee).getByRole("link", { name: "Appeler la pépinière" })).toBeInTheDocument();
    expect(within(journee).queryByText("Commander les piquets")).not.toBeInTheDocument();
    const bouton = screen.getByRole("button", { name: /^Ma journée/ });
    expect(bouton).toHaveAttribute("aria-pressed", "true");
    expect(bouton).toHaveAccessibleName("Ma journée, 3 tâches");
  });

  it("un rappel s'ouvre dans un tiroir : on y change le titre et l'échéance", async () => {
    const appels = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Rappeler Julie" }));
    const tiroir = await screen.findByTestId("panneau-rappel");
    const titre = await within(tiroir).findByRole("textbox", { name: "Titre" });
    expect(await within(tiroir).findByText("Appeler le notaire avant vendredi", {}, { timeout: 3000 })).toBeInTheDocument();
    fireEvent.change(titre, { target: { value: "Rappeler Julie Collin" } });
    fireEvent.change(within(tiroir).getByLabelText("Échéance (facultative)"), { target: { value: "2026-12-05" } });
    fireEvent.click(within(tiroir).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(appels.some((a) => a.method === "PATCH")).toBe(true));
    const patch = appels.find((a) => a.method === "PATCH")!;
    expect(patch.url).toMatch(/\/api\/v1\/my\/reminders\/3$/);
    expect(patch.body).toEqual({ personal_reminder: { title: "Rappeler Julie Collin", due_on: "2026-12-05" } });
    expect(patch.headers["X-Hub-Id"]).toBe("1");
  });

  it("supprimer un rappel demande confirmation", async () => {
    const appels = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Rappeler Julie" }));
    const tiroir = await screen.findByTestId("panneau-rappel");
    fireEvent.click(await within(tiroir).findByRole("button", { name: "Supprimer" }));
    const modale = await screen.findByTestId("rappel-supprimer-confirmation");
    expect(appels.some((a) => a.method === "DELETE")).toBe(false);
    fireEvent.click(within(modale).getByRole("button", { name: "Supprimer" }));
    await waitFor(() => expect(appels.some((a) => a.method === "DELETE" && /\/my\/reminders\/3$/.test(a.url))).toBe(true));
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
    const noms = screen.getAllByRole("region").map((r) => r.getAttribute("aria-label"));
    expect(noms).toEqual(["Mes rappels", "En retard", "Aujourd'hui", "Cette semaine", "Plus tard", "Sans échéance"]);
    const aujourdhui = screen.getByRole("region", { name: "Aujourd'hui" });
    expect(within(aujourdhui).getByText("Semisto Catalunya")).toBeInTheDocument();
    expect(within(screen.getByRole("region", { name: "Cette semaine" })).getByText("Commander les piquets")).toBeInTheDocument();
  });

  it("un seul hub : ni étiquette ni filtre de hub", async () => {
    stub({ ouvertes: { ...OUVERTES, hubs: [{ id: 1, name: "Semisto Wallonie" }], taches: OUVERTES.taches.map((t) => ({ ...t, hub_id: 1 })) } });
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
    const appels = stub();
    renderPage("/my/tasks?view=toutes");
    fireEvent.click(await screen.findByRole("button", { name: "Marquer « Relire l'article » comme faite" }));
    await waitFor(() => expect(appels.some((a) => a.method === "PATCH")).toBe(true));
    const patch = appels.find((a) => a.method === "PATCH")!;
    expect(patch.url).toMatch(/\/api\/v1\/recordings\/12$/);
    expect(patch.body).toEqual({ completed: true });
    expect(patch.headers["X-Hub-Id"]).toBe("2");
  });

  it("cocher un rappel passe par mes rappels", async () => {
    const appels = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Marquer « Rappeler Julie » comme fait" }));
    await waitFor(() => expect(appels.some((a) => a.method === "PATCH")).toBe(true));
    const patch = appels.find((a) => a.method === "PATCH")!;
    expect(patch.url).toMatch(/\/api\/v1\/my\/reminders\/3$/);
    expect(patch.body).toEqual({ personal_reminder: { completed: true } });
    expect(patch.headers["X-Hub-Id"]).toBe("1");
  });

  it("l'étoile ajoute à ma journée ou l'en retire", async () => {
    const appels = stub();
    renderPage("/my/tasks?view=toutes");
    const ajouter = await screen.findByRole("button", { name: "Ajouter « Trier les graines » à ma journée" });
    expect(ajouter).toHaveAttribute("aria-pressed", "false");
    fireEvent.click(ajouter);
    fireEvent.click(screen.getByRole("button", { name: "Retirer « Appeler la pépinière » de ma journée" }));
    await waitFor(() => expect(appels.filter((a) => a.url.endsWith("/up_next"))).toHaveLength(2));
    const gestes = appels.filter((a) => a.url.endsWith("/up_next")).map((a) => `${a.method} ${a.url.split("/v1")[1]}`);
    expect(gestes).toEqual(["POST /recordings/16/up_next", "DELETE /recordings/13/up_next"]);
  });

  it("Assignées par moi : groupées par personne, en lecture seule", async () => {
    stub();
    // Arrivée directe par l'adresse : sous Node 24, un changement de vue dans
    // jsdom fait construire à React Router un Request avec l'AbortSignal de
    // jsdom, que undici refuse (le navigateur, lui, n'a pas ce problème).
    renderPage("/my/tasks?view=confiees");
    expect(await screen.findByRole("button", { name: "Assignées par moi" })).toHaveAttribute("aria-pressed", "true");
    const groupe = await screen.findByRole("region", { name: "Julie Collin" });
    expect(within(groupe).getByText("Tondre la prairie")).toBeInTheDocument();
    expect(within(groupe).queryByRole("button")).not.toBeInTheDocument();
    fireEvent.click(screen.getByText("Voir ce qui est fait"));
    const fait = screen.getByRole("region", { name: "Julie Collin, fait" });
    expect(within(fait).getByText("Pailler le verger").closest("p")).toHaveClass("line-through");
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
    const premiere = await screen.findByRole("button", { name: "Marquer « Confirmer les outils » comme faite" });
    fireEvent.click(premiere);
    await waitFor(() => expect(screen.getByRole("status")).toHaveTextContent("« Confirmer les outils » est faite."));
    expect(document.activeElement).toHaveAccessibleName("Marquer « Relire l'article » comme faite");
  });

  it("Terminées : les plus récentes, barrées", async () => {
    stub();
    renderPage("/my/tasks?view=terminees");
    const groupe = await screen.findByRole("region", { name: "Les plus récentes" });
    expect(within(groupe).getByText("Envoyer le devis").closest("p")).toHaveClass("line-through");
  });

  it("Ma journée vide invite à étoiler", async () => {
    stub({ ouvertes: { ...OUVERTES, taches: [tache(16, "Trier les graines")], rappels: [] } });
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
    const appels = stub();
    renderPage();
    const bascule = await screen.findByRole("switch", { name: "Recevoir tes tâches par e-mail chaque lundi" });
    expect(bascule).toHaveAttribute("aria-checked", "false");
    fireEvent.click(bascule);
    await waitFor(() => expect(screen.getByRole("switch", { name: "Tes tâches par e-mail chaque lundi" })).toHaveAttribute("aria-checked", "true"));
    const patch = appels.find((a) => a.method === "PATCH" && a.url.endsWith("/account/weekly_tasks_email"));
    expect(patch?.body).toEqual({ enabled: true });
    expect(await screen.findByText("Tu recevras tes tâches par e-mail chaque lundi.")).toBeInTheDocument();
  });

  it("si le compte ne se lit pas, le réglage de l'e-mail du lundi le dit au lieu de disparaître", async () => {
    stub({ compteEnEchec: true });
    renderPage();
    const alerte = await screen.findByTestId("weekly-tasks-echec", undefined, { timeout: 5000 });
    expect(within(alerte).getByRole("button", { name: "Réessayer" })).toBeInTheDocument();
    expect(alerte).toHaveTextContent("Impossible de charger le réglage de l'e-mail du lundi.");
  });

  // Le focus ne passe jamais sur BODY : on l'échantillonne pendant tout l'essai, pas seulement à la fin.
  const surveillerFocus = () => {
    const sur_body: number[] = [];
    const minuteur = setInterval(() => {
      if (document.activeElement === document.body) sur_body.push(Date.now());
    }, 10);
    return { sur_body, arreter: () => clearInterval(minuteur) };
  };

  it("« Réessayer » de l'e-mail du lundi garde le focus pendant l'essai, puis le donne à la bascule", async () => {
    compteRefuse = true;
    stub();
    renderPage();
    const alerte = await screen.findByTestId("weekly-tasks-echec", undefined, { timeout: 8000 });
    const bouton = within(alerte).getByRole("button", { name: "Réessayer" });
    bouton.focus();
    compteRefuse = false;
    const veille = surveillerFocus();
    fireEvent.click(bouton);
    await waitFor(() => expect(screen.getByTestId("weekly-tasks-toggle")).toHaveFocus(), { timeout: 8000 });
    veille.arreter();
    expect(veille.sur_body).toEqual([]);
    expect(screen.queryByTestId("weekly-tasks-echec")).toBeNull();
  }, 20000);

  it("« Réessayer » de l'e-mail du lundi qui échoue encore laisse le bouton monté et focalisé", async () => {
    compteRefuse = true;
    stub();
    renderPage();
    const alerte = await screen.findByTestId("weekly-tasks-echec", undefined, { timeout: 8000 });
    const bouton = within(alerte).getByRole("button", { name: "Réessayer" });
    bouton.focus();
    const veille = surveillerFocus();
    fireEvent.click(bouton);
    await waitFor(() => expect(screen.getByRole("button", { name: "Nouvel essai…" })).toHaveFocus());
    await waitFor(() => expect(screen.getByRole("button", { name: "Réessayer" })).toHaveFocus(), { timeout: 8000 });
    veille.arreter();
    expect(veille.sur_body).toEqual([]);
    expect(screen.getByTestId("weekly-tasks-echec")).toBeInTheDocument();
    expect(screen.queryByTestId("weekly-tasks-toggle")).toBeNull();
  }, 20000);
});
