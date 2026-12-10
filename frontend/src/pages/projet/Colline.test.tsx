import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { CollineDuProjet, ModelesDeListe as Modeles } from "../../api/projectHillChart";
import { hauteurColline } from "./Colline";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }], grants: [],
  },
};

const recent = new Date(Date.now() - 3600_000).toISOString();
const ancien = new Date(Date.now() - 30 * 24 * 3600_000).toISOString();

const BASE: CollineDuProjet = {
  date: "2026-12-01",
  projet: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 2, archived: false, read_only: false },
  todoset: { id: 100, title: "Tâches" },
  listes: [
    { id: 200, title: "Printemps", suivie: true, position: 20, couleur: "#15803d" },
    { id: 201, title: "Été", suivie: false, position: 15, couleur: "#b45309" },
  ],
  instantanes: [
    { id: 900, created_at: recent, auteur: { id: 5, name: "Julie Exemple" }, note_html: "<p>Les plants sont arrivés.</p>", commentaires: 2, points: [{ liste_id: 200, title: "Printemps", couleur: "#15803d", position: 20 }] },
    { id: 901, created_at: ancien, auteur: { id: 6, name: "Tom Exemple" }, note_html: null, commentaires: 0, points: [{ liste_id: 200, title: "Printemps", couleur: "#15803d", position: 5 }] },
  ],
  abonnes: [{ id: 5, name: "Julie Exemple" }],
  personnes: [{ id: 5, name: "Julie Exemple" }, { id: 6, name: "Tom Exemple" }],
};

type Appel = { url: string; method: string; hub: string | null; body: any };

function stub(options: { donnees?: CollineDuProjet; modeles?: Modeles; statut?: number; echecEcriture?: string; hubCourant?: number } = {}) {
  const appels: Appel[] = [];
  const etat = structuredClone(options.donnees ?? BASE);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const headers = (init.headers ?? {}) as Record<string, string>;
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      appels.push({ url, method, hub: headers["X-Hub-Id"] ?? null, body });
      const repondre = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return repondre(options.hubCourant ? { me: { ...ME.me, current_hub: { id: options.hubCourant, name: "Hub du projet" } } } : ME);
      if (options.statut && options.statut !== 200) return repondre({ error: { code: "not_found" } }, options.statut);
      if (method !== "GET" && options.echecEcriture) return repondre({ error: { code: options.echecEcriture } }, 403);
      if (url.endsWith("/hill_chart/updates")) {
        for (const l of etat.listes) if (l.suivie && body.positions[l.id] !== undefined) l.position = body.positions[l.id];
        etat.instantanes.unshift({ id: 950, created_at: new Date().toISOString(), auteur: { id: 1, name: "Léa Martin" }, note_html: body.note || null, commentaires: 0, points: etat.listes.filter((l) => l.suivie).map((l) => ({ liste_id: l.id, title: l.title, couleur: l.couleur, position: l.position })) });
        return repondre({ hill_chart: etat }, 201);
      }
      const suivi = url.match(/\/hill_chart\/lists\/(\d+)\/tracking$/);
      if (suivi) {
        const l = etat.listes.find((x) => x.id === Number(suivi[1]))!;
        l.suivie = method === "POST";
        return repondre({ hill_chart: etat });
      }
      if (url.endsWith("/hill_chart")) return repondre({ hill_chart: etat });
      if (url.endsWith("/todolist_templates")) return repondre(options.modeles);
      if (url.endsWith("/template_copies")) return repondre({ liste: { id: 700, title: "Plantation", tasks: 2 } }, 201);
      if (url.includes("/my/projects/7/todoset")) return repondre({ project_todoset: { date: "2026-12-01", projet: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 2, archived: false, read_only: false, outils: {} }, todoset: null } });
      return repondre({ error: { code: "not_found" } }, 404);
    }),
  );
  return appels;
}

function renderPage(entree = "/projets/7/taches/hill-chart") {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Hill Chart d'un projet", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la courbe de la v1 : plate aux bouts, au sommet au milieu", () => {
    expect(hauteurColline(0)).toBe(0);
    expect(hauteurColline(100)).toBe(0);
    expect(hauteurColline(50)).toBe(1);
    expect(hauteurColline(25)).toBeCloseTo(0.5, 5);
  });

  it("montre la colline, l'auteur, le statut, le pager et l'historique", async () => {
    stub();
    renderPage();
    expect(await screen.findByRole("heading", { level: 1, name: "Hill Chart" })).toBeInTheDocument();
    expect(await screen.findByTestId("hill-author")).toHaveTextContent("Julie Exemple");
    expect(screen.getByTestId("hill-statut")).toHaveTextContent("Mis à jour");
    expect(screen.getByTestId("hill-pager-nav")).toHaveTextContent("1/2");
    expect(screen.queryByTestId("hill-stale-toast")).toBeNull();
    // Le pager remonte dans le temps : la mise à jour ancienne, sans note.
    fireEvent.click(screen.getByRole("button", { name: "Mise à jour plus ancienne" }));
    expect(screen.getByTestId("hill-author")).toHaveTextContent("Tom Exemple");
    expect(screen.getAllByTestId("hill-history-entry")).toHaveLength(2);
    expect(screen.getByRole("link", { name: /Discuter \(2 commentaires\)/ })).toHaveAttribute("href", "/projets/7/taches/hill-chart/instantanes/900");
  });

  it("« Copier le lien » d'une entrée de l'historique copie l'adresse de sa discussion et l'annonce", async () => {
    const ecrire = vi.fn().mockResolvedValue(undefined);
    Object.defineProperty(navigator, "clipboard", { value: { writeText: ecrire }, configurable: true });
    stub();
    renderPage();
    await screen.findByTestId("hill-author");
    const boutons = screen.getAllByRole("button", { name: /Copier le lien/ });
    expect(boutons).toHaveLength(2);
    fireEvent.click(boutons[0]!);
    await waitFor(() => expect(ecrire).toHaveBeenCalledTimes(1));
    expect(ecrire.mock.calls[0]![0]).toMatch(/^https?:\/\/[^/]+\/app\/projets\/7\/taches\/hill-chart\/instantanes\/\d+$/);
    expect(await screen.findByText("Lien copié.")).toBeInTheDocument();
  });

  it("« Copier le lien » sans presse-papiers : la personne en est prévenue au lieu de ne rien entendre", async () => {
    Object.defineProperty(navigator, "clipboard", { value: undefined, configurable: true });
    stub();
    renderPage();
    await screen.findByTestId("hill-author");
    fireEvent.click(screen.getAllByRole("button", { name: /Copier le lien/ })[0]!);
    expect(await screen.findByText("Le lien n'a pas pu être copié : copie-le à la main.")).toBeInTheDocument();
  });

  it("l'ancre #colline-reglages (redirection de la v1) : défile jusqu'aux réglages et leur donne le focus", async () => {
    const defiler = vi.fn();
    window.HTMLElement.prototype.scrollIntoView = defiler;
    stub();
    renderPage("/projets/7/taches/hill-chart#colline-reglages");
    const titre = await screen.findByRole("heading", { name: "Listes suivies" });
    expect(titre.id).toBe("colline-reglages");
    await waitFor(() => expect(titre).toHaveFocus());
    expect(defiler).toHaveBeenCalled();
    expect(titre).toHaveAttribute("tabindex", "-1");
  });

  it("prévient quand la dernière mise à jour est ancienne", async () => {
    const d = structuredClone(BASE);
    d.instantanes = [d.instantanes[1]!];
    stub({ donnees: d });
    renderPage();
    expect(await screen.findByTestId("hill-stale-toast")).toBeInTheDocument();
  });

  it("sans liste suivie, dit comment commencer; sans historique, un état vide", async () => {
    const d = structuredClone(BASE);
    d.listes.forEach((l) => (l.suivie = false));
    d.instantanes = [];
    stub({ donnees: d });
    renderPage();
    expect(await screen.findByTestId("hill-vide")).toBeInTheDocument();
    expect(screen.getByTestId("hill-historique-vide")).toBeInTheDocument();
  });

  it("enregistre une mise à jour : positions, note, qui est prévenu", async () => {
    const appels = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Mettre à jour" }));
    const curseur = await screen.findByRole("slider", { name: "Printemps" });
    fireEvent.change(curseur, { target: { value: "60" } });
    fireEvent.click(screen.getByRole("radio", { name: "Ne prévenir personne" }));
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer cette mise à jour" }));
    await waitFor(() => expect(screen.queryByTestId("hill-composer")).toBeNull());
    const envoi = appels.find((a) => a.url.endsWith("/hill_chart/updates"))!;
    expect(envoi.method).toBe("POST");
    expect(envoi.hub).toBe("2");
    expect(envoi.body.positions).toEqual({ "200": 60 });
    expect(envoi.body.notify).toBe("none");
    expect(await screen.findByTestId("hill-pager-nav")).toHaveTextContent("1/3");
  });

  it("annuler la mise à jour n'écrit rien", async () => {
    const appels = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Mettre à jour" }));
    fireEvent.click(await screen.findByRole("button", { name: "Annuler" }));
    expect(screen.queryByTestId("hill-composer")).toBeNull();
    expect(appels.some((a) => a.method === "POST")).toBe(false);
  });

  it("la colline montre l'état courant des listes suivies, pas le dernier instantané", async () => {
    stub();
    renderPage();
    await screen.findByTestId("hill-pager-nav");
    expect(within(screen.getByRole("region", { name: "La colline" })).getAllByTestId("hill-dot")).toHaveLength(1);
    fireEvent.click(screen.getByRole("button", { name: "Suivre la liste Été" }));
    await waitFor(() => expect(within(screen.getByRole("region", { name: "La colline" })).getAllByTestId("hill-dot")).toHaveLength(2));
    fireEvent.click(screen.getByRole("button", { name: "Ne plus suivre la liste Été" }));
    await waitFor(() => expect(within(screen.getByRole("region", { name: "La colline" })).getAllByTestId("hill-dot")).toHaveLength(1));
  });

  it("le composeur prend le focus, et le pager garde le sien en bout de course", async () => {
    stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Mettre à jour" }));
    await screen.findByTestId("hill-composer");
    await waitFor(() => expect(document.activeElement).not.toBe(document.body));
    expect(screen.getByTestId("hill-composer").contains(document.activeElement)).toBe(true);
    fireEvent.click(screen.getByRole("button", { name: "Annuler" }));
    const plusAncienne = await screen.findByRole("button", { name: "Mise à jour plus ancienne" });
    const plusRecente = screen.getByRole("button", { name: "Mise à jour plus récente" });
    expect(plusRecente).toHaveAttribute("aria-disabled", "true");
    expect(plusRecente).not.toBeDisabled();
    plusAncienne.focus();
    fireEvent.click(plusAncienne);
    expect(screen.getByTestId("hill-pager-nav")).toHaveTextContent("2/2");
    expect(plusAncienne).toHaveAttribute("aria-disabled", "true");
    expect(plusAncienne).not.toBeDisabled();
    expect(document.activeElement).toBe(plusAncienne);
    fireEvent.click(plusAncienne);
    expect(screen.getByTestId("hill-pager-nav")).toHaveTextContent("2/2");
    expect(screen.getByTestId("hill-statut")).toHaveTextContent("Mis à jour");
  });

  it("suit et ne suit plus une liste", async () => {
    const appels = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Suivre la liste Été" }));
    await waitFor(() => expect(screen.getByRole("button", { name: "Ne plus suivre la liste Été" })).toBeInTheDocument());
    const post = appels.find((a) => a.url.endsWith("/hill_chart/lists/201/tracking"))!;
    expect(post.method).toBe("POST");
    expect(post.hub).toBe("2");
    fireEvent.click(screen.getByRole("button", { name: "Ne plus suivre la liste Printemps" }));
    await waitFor(() => expect(screen.getByRole("button", { name: "Suivre la liste Printemps" })).toBeInTheDocument());
  });

  it("en lecture seule : ni mise à jour ni suivi", async () => {
    const d = structuredClone(BASE);
    d.projet.read_only = true;
    stub({ donnees: d });
    renderPage();
    expect(await screen.findByText("Tu lis ce projet sans pouvoir y écrire.")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Mettre à jour" })).toBeNull();
    expect(within(screen.getByTestId("hill-settings-lists")).queryAllByRole("button")).toHaveLength(0);
  });

  it("un refus du serveur s'affiche sans fermer la mise à jour", async () => {
    stub({ echecEcriture: "impersonation_refused" });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Mettre à jour" }));
    fireEvent.click(await screen.findByRole("button", { name: "Enregistrer cette mise à jour" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("prise d'identité");
    expect(screen.getByTestId("hill-composer")).toBeInTheDocument();
  });

  it("projet introuvable : le dit", async () => {
    stub({ statut: 404 });
    renderPage();
    expect(await screen.findByRole("heading", { level: 1, name: "Hill Chart introuvable" })).toBeInTheDocument();
  });
});

const MODELES: Modeles = {
  projet: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 2 },
  todoset: { id: 100, title: "Tâches" },
  can_manage: true,
  read_only: false,
  todolist_templates: [
    { id: 5, name: "Plantation", tasks: 7, items: [{ title: "Commander les plants", offset: "J-7" }, { title: "Planter", offset: "J" }, { title: "Ranger", offset: null }] },
  ],
};

describe("Utiliser un modèle de liste", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("liste les modèles avec leurs décalages et dépose celui qu'on choisit, calé sur la date d'ancrage", async () => {
    const appels = stub({ modeles: MODELES });
    const router = renderPage("/projets/7/taches/modeles");
    expect(await screen.findByRole("heading", { level: 1, name: "Modèles de listes de tâches" })).toBeInTheDocument();
    expect(await screen.findByText("7 tâches")).toBeInTheDocument();
    // Le fil d'Ariane remonte aux tâches du projet (la barre v1 remontait au todoset).
    expect(within(screen.getByRole("navigation", { name: "Fil d'Ariane" })).getByRole("link", { name: /Tâches/ })).toHaveAttribute("href", "/projets/7/taches");
    expect(screen.getByText("J-7")).toBeInTheDocument();
    fireEvent.change(screen.getByLabelText("Date d'ancrage"), { target: { value: "2027-03-15" } });
    fireEvent.click(screen.getByRole("button", { name: "Utiliser ce modèle : Plantation" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets/7/taches"));
    const envoi = appels.find((a) => a.url.endsWith("/template_copies"))!;
    expect(envoi.body).toEqual({ template_id: 5, anchor: "2027-03-15" });
    expect(envoi.hub).toBe("2");
  });

  it("sans modèle : l'état vide, avec le lien des réglages pour un admin du hub du projet", async () => {
    stub({ modeles: { ...MODELES, todolist_templates: [] }, hubCourant: 2 });
    renderPage("/projets/7/taches/modeles");
    expect(await screen.findByTestId("template-copy-blank")).toBeInTheDocument();
    expect(await screen.findByRole("link", { name: /Créer un modèle/ })).toHaveAttribute("href", "/hub_settings/todolist_templates");
  });

  it("sans modèle, depuis un autre hub que celui du projet : aucun lien, une phrase", async () => {
    stub({ modeles: { ...MODELES, todolist_templates: [] } });
    renderPage("/projets/7/taches/modeles");
    expect(await screen.findByTestId("template-copy-blank")).toBeInTheDocument();
    expect(await screen.findByText(/après être passé sur ce hub/)).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: /Créer un modèle/ })).toBeNull();
  });

  it("en lecture seule : rien à déposer", async () => {
    stub({ modeles: { ...MODELES, read_only: true } });
    renderPage("/projets/7/taches/modeles");
    expect(await screen.findByText("Tu lis ce projet sans pouvoir y écrire.")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /Utiliser ce modèle/ })).toBeNull();
  });
});
