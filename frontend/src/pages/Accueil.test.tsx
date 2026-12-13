import { QueryClientProvider } from "@tanstack/react-query";
import { fireEvent, render, screen, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import type { Agenda, Evenement } from "../api/agenda";
import type { Home } from "../api/home";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const VIDE: Home = { date: "2026-11-30", hubs: [{ id: 1, name: "Semisto Wallonie" }], agir: null, semaine: null, projets: null, hub: null, toi: null };

const PLEIN: Home = {
  date: "2026-11-30",
  hubs: [{ id: 1, name: "Semisto Wallonie" }, { id: 2, name: "Semisto Catalunya" }],
  agir: {
    messages_non_lus: 3,
    messages_directs: 1,
    taches_du_jour: [
      { id: 11, title: "Confirmer les outils", type: "Todo", due_on: "2026-11-29", project: "Chantier participatif", project_id: 5, hub_id: 1, prioritaire: false },
      { id: 12, title: "Relire l'article", type: "Todo", due_on: "2026-11-30", project: "Newsletter", project_id: 6, hub_id: 2, prioritaire: false },
      { id: 13, title: "Appeler la pépinière", type: "Todo", due_on: null, project: null, project_id: null, hub_id: 1, prioritaire: true },
    ],
    taches_pour_aujourdhui: 2,
    taches_en_retard: 1,
    taches_ouvertes: 40,
    autres_taches: 37,
    mentions: [{ id: 7, actor: "Julie Collin", recording_id: 99, title: "Remorque", created_at: "2026-11-30T09:42:00Z", hub_id: 1 }],
    mentions_non_lues: 1,
  },
  semaine: [
    { id: 21, title: "Réunion des bénévoles", starts_at: "2026-12-02T17:00:00Z", ends_at: null, all_day: false, cancelled: false, location: "Les 4 Sources", project: null, project_id: null, hub_id: 1 },
  ],
  projets: { a_bouge: [{ id: 5, name: "Chantier participatif", hub_id: 1, evenements: 4, dernier: "2026-11-30T08:00:00Z" }], total: 3 },
  hub: { recording_id: 50, titre: "Nouvelles de novembre", auteur: "Michael", publie_le: "2026-11-27T10:00:00Z", hub_id: 1 },
  toi: { semos_cents: 2750 },
};

const REUNION: Evenement = {
  id: 21, title: "Réunion des bénévoles", starts_at: "2026-12-02T17:00:00Z", ends_at: "2026-12-02T18:30:00Z", all_day: false, location: "Les 4 Sources",
  cancelled: false, project: "Bénévoles", project_id: 5, archived: false, hub_id: 1, pole: "p1", organizers: ["Julie Collin"], participants: 4,
  mine: true, organizes: false, openable: true, website_url: null, en_cours: false,
};

function agenda(evenements: Evenement[], hubs = [{ id: 1, name: "Semisto Wallonie" }]): Agenda {
  return {
    debut: "2026-11-30", fin: "2026-12-06", scope: "tout", show: "events", date: "2026-11-30", personne_id: null, q: null, favoris: false,
    hubs, poles: [{ key: "p1", label: "Academy", color: "#b01a19" }], evenements, taches: [], conges: [], anniversaires: [],
    total: evenements.length, a_venir: { cette_semaine: [], semaine_prochaine: [], plus_tard: [] }, abonnements: [],
  };
}

function stub(home: Home, evenements: Evenement[] = [REUNION]) {
  const fetch = vi.fn().mockImplementation((url: string) =>
    Promise.resolve(
      new Response(JSON.stringify(url.endsWith("/home") ? { home } : url.includes("/agenda?") ? { agenda: agenda(evenements, home.hubs) } : ME), { status: 200 }),
    ),
  );
  vi.stubGlobal("fetch", fetch);
  return fetch;
}

function renderAccueil() {
  const router = createMemoryRouter(routes, { initialEntries: ["/"] });
  return render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

afterEach(() => vi.unstubAllGlobals());

describe("Accueil", () => {
  it("la fête d'arrivée piège Tab, puis « Commencer » rend le focus au titre « Bonjour Léa »", async () => {
    stub(VIDE);
    const router = createMemoryRouter(routes, { initialEntries: [{ pathname: "/", state: { fete: true } }] });
    render(
      <QueryClientProvider client={makeQueryClient()}>
        <RouterProvider router={router} />
      </QueryClientProvider>,
    );
    const titre = await screen.findByRole("heading", { level: 1, name: "Bonjour Léa" });
    const bouton = await screen.findByTestId("bienvenue-fete-fermer");
    expect(bouton.closest("[role=dialog]")?.parentElement?.parentElement).toBe(document.body);
    expect(bouton).toHaveFocus();
    // Un seul élément focusable : Tab et Maj+Tab restent sur lui.
    fireEvent.keyDown(bouton, { key: "Tab" });
    expect(bouton).toHaveFocus();
    fireEvent.keyDown(bouton, { key: "Tab", shiftKey: true });
    expect(bouton).toHaveFocus();
    fireEvent.click(bouton);
    expect(screen.queryByRole("dialog")).toBeNull();
    expect(titre).toHaveFocus();
    expect(router.state.location.state).toBeNull();
  });

  it("salue par le prénom et donne la date du jour", async () => {
    stub(VIDE);
    renderAccueil();
    expect(await screen.findByRole("heading", { level: 1, name: "Bonjour Léa" })).toBeInTheDocument();
    expect(screen.getByText("Lundi 30 novembre")).toBeInTheDocument();
  });

  it("n'affiche pas un bloc vide, et dit « rien d'urgent » quand il n'y a rien à faire", async () => {
    stub(VIDE);
    renderAccueil();
    expect(await screen.findByText(/Rien d'urgent/)).toBeInTheDocument();
    for (const titre of ["Ce qui a bougé", "La vie du hub", "Ton espace"]) {
      expect(screen.queryByRole("heading", { name: titre })).not.toBeInTheDocument();
    }
  });

  it("montre les cinq blocs dans l'ordre agir, semaine, projets, hub, toi", async () => {
    stub(PLEIN);
    renderAccueil();
    await screen.findByRole("heading", { name: "Ce qui t'attend" });
    const titres = screen.getAllByRole("heading", { level: 2 }).map((h) => h.textContent);
    expect(titres).toEqual(["Ce qui t'attend", "Agenda", "Ce qui a bougé", "La vie du hub", "Ton espace"]);
  });

  it("ta journée : tuiles, tâches avec échéance, et le reste compté vers Mes tâches", async () => {
    stub(PLEIN);
    renderAccueil();
    const agir = (await screen.findByRole("heading", { name: "Ce qui t'attend" })).closest("section")!;
    expect(within(agir).getByRole("link", { name: /3 messages non lus dont 1 message direct/ })).toHaveAttribute("href", "/messagerie");
    expect(within(agir).getByRole("link", { name: /2 tâches pour aujourd'hui 1 en retard/ })).toHaveAttribute("href", "/taches");
    const tache = within(agir).getByRole("link", { name: /Confirmer les outils/ });
    expect(tache).toHaveAttribute("href", "/ouvrir/recording/11");
    expect(tache).toHaveTextContent("En retard : Hier");
    expect(within(agir).getByRole("link", { name: /Appeler la pépinière/ })).toHaveTextContent("À suivre");
    expect(within(agir).getByText(/Et 37 autres tâches ouvertes/)).toBeInTheDocument();
  });

  it("plusieurs hubs : chaque ligne nomme le sien", async () => {
    stub(PLEIN);
    renderAccueil();
    const ligne = await screen.findByRole("link", { name: /Relire l'article/ });
    expect(ligne).toHaveTextContent("Semisto Catalunya");
  });

  it("un seul hub : aucune étiquette de hub", async () => {
    stub({ ...PLEIN, hubs: [{ id: 1, name: "Semisto Wallonie" }] });
    renderAccueil();
    const ligne = await screen.findByRole("link", { name: /Relire l'article/ });
    expect(ligne).not.toHaveTextContent("Semisto");
  });

  it("les liens vers la v1 passent par la porte qui pose le bon hub", async () => {
    stub(PLEIN);
    renderAccueil();
    expect(await screen.findByRole("link", { name: /Chantier participatif.*A bougé/ })).toHaveAttribute("href", "/projets/5");
    expect(await screen.findByRole("link", { name: /Réunion des bénévoles/ })).toHaveAttribute("href", "/ouvrir/recording/21");
    expect(screen.getByRole("link", { name: "Lire la suite : Nouvelles de novembre" })).toHaveAttribute("href", "/news/50");
    expect(screen.getByRole("link", { name: /Julie Collin t'a mentionné/ })).toHaveAttribute("href", "/ouvrir/notification/7");
    expect(screen.getByRole("link", { name: /Mes Semos.*27,5 Semos/ })).toHaveAttribute("href", "/semos");
  });

  it("un événement annulé reste visible, barré et nommé annulé", async () => {
    stub(PLEIN, [{ ...REUNION, cancelled: true }]);
    renderAccueil();
    expect(await screen.findByRole("link", { name: /Annulé : Réunion des bénévoles/ })).toBeInTheDocument();
  });

  it("la semaine en grille : l'événement à son jour, et la navigation d'une semaine à l'autre", async () => {
    const fetch = stub(PLEIN, [REUNION, { ...REUNION, id: 22, title: "Visite d'une forêt comestible", mine: false, starts_at: "2026-12-04T09:00:00Z", ends_at: "2026-12-04T11:00:00Z" }]);
    renderAccueil();
    const semaine = (await screen.findByRole("heading", { name: "Agenda" })).closest("section")!;
    const mercredi = await within(semaine).findByRole("list", { name: "Événements du mer. 2" });
    expect(within(mercredi).getByRole("link", { name: /Réunion des bénévoles, 18:00 à 19:30, Les 4 Sources/ })).toHaveAttribute("href", "/ouvrir/recording/21");
    expect(within(semaine).getByRole("link", { name: /Visite d'une forêt comestible.*tu n'y participes pas/ })).toBeInTheDocument();
    expect(within(semaine).getByText("30 novembre au 6 décembre 2026")).toBeInTheDocument();
    fireEvent.click(within(semaine).getByRole("button", { name: "Semaine suivante" }));
    expect(await within(semaine).findByText("7 au 13 décembre 2026")).toBeInTheDocument();
    expect(fetch).toHaveBeenCalledWith(expect.stringContaining("/agenda?debut=2026-12-07&fin=2026-12-13&scope=tout"), expect.anything());
    fireEvent.click(within(semaine).getByRole("checkbox", { name: "Seulement tes événements" }));
    await vi.waitFor(() => expect(fetch).toHaveBeenCalledWith(expect.stringContaining("scope=moi"), expect.anything()));
  });

  it("la semaine : « Ouvrir l'agenda » garde le filtre, et une couleur pâle passe le texte à l'encre", async () => {
    const fetch = stub(PLEIN, [{ ...REUNION, pole: "p2", mine: false }]);
    vi.mocked(fetch).mockImplementation((url: string) =>
      Promise.resolve(
        new Response(
          JSON.stringify(
            url.endsWith("/home")
              ? { home: PLEIN }
              : url.includes("/agenda?")
                ? { agenda: { ...agenda([{ ...REUNION, pole: "p2", mine: false }], PLEIN.hubs), poles: [{ key: "p2", label: "Pépinière", color: "#ef9b0d" }] } }
                : ME,
          ),
          { status: 200 },
        ),
      ),
    );
    renderAccueil();
    const semaine = (await screen.findByRole("heading", { name: "Agenda" })).closest("section")!;
    const evenement = await within(semaine).findByRole("link", { name: /Réunion des bénévoles/ });
    expect(evenement).toHaveStyle({ color: "#1a1a1a" });
    fireEvent.click(within(semaine).getByRole("checkbox", { name: "Seulement tes événements" }));
    expect(within(semaine).getByRole("link", { name: /Ouvrir l'agenda/ })).toHaveAttribute("href", "/agenda?vue=semaine&date=2026-11-30&scope=moi");
  });

  it("coordination : sessions Academy et Administratif à traiter, seulement avec la lentille", async () => {
    const meLentilles = { me: { ...ME.me, grants: ["academio", "administratio"] } };
    const session = { id: 4, nom: "Taille des fruitiers", url: "/app/academy/sessions/4", type: null, couleur: "#b01a19", du: "2099-01-05", au: "2099-01-05", statut: null, annulee: false, lieu: "Les 4 Sources", inscrits: 14, capacite: 16, workflow: null };
    const ligne = { cle: "depenses", libelle: "Dépenses sans justificatif", indice: null, ton: "a_faire", nombre: 7, montant_cents: 125000, url: "/app/administratif/depenses" };
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string) =>
        Promise.resolve(
          new Response(
            JSON.stringify(
              url.endsWith("/home")
                ? { home: PLEIN }
                : url.includes("/agenda?")
                  ? { agenda: agenda([]) }
                  : url.includes("/my/academy/activities")
                    ? { academy_activities: { a_venir: [{ ...session, id: 6, nom: "Octobre jamais clôturée", du: "2026-10-01", au: "2026-10-01" }, session, { ...session, id: 5, annulee: true, nom: "Annulée" }], passees: [] } }
                    : url.includes("/my/administratif/accueil")
                      ? { administratif_accueil: { a_traiter: { total: 13, lignes: [ligne, { ...ligne, cle: "a" }, { ...ligne, cle: "b" }, { ...ligne, cle: "c" }, { ...ligne, cle: "d" }, { ...ligne, cle: "cotisations", ton: "urgent", libelle: "Cotisations en retard", nombre: 2, montant_cents: null }] } } }
                      : meLentilles,
            ),
            { status: 200 },
          ),
        ),
      ),
    );
    renderAccueil();
    const sessions = (await screen.findByRole("heading", { name: "Sessions Academy à venir" })).closest("section")!;
    expect(within(sessions).getByRole("link", { name: /Taille des fruitiers.*14 sur 16 places/ })).toHaveAttribute("href", "/academy/sessions/4");
    expect(within(sessions).queryByText("Annulée")).not.toBeInTheDocument();
    expect(within(sessions).queryByText("Octobre jamais clôturée")).not.toBeInTheDocument();
    const admin = (await screen.findByRole("heading", { name: "Administratif à traiter" })).closest("section")!;
    const liens = within(admin).getAllByRole("link").filter((l) => l.getAttribute("href") !== "/administratif");
    expect(liens[0]).toHaveAccessibleName(/^2 Cotisations en retard/);
    expect(liens).toHaveLength(4);
    expect(within(admin).getByText("Et 2 autres choses à traiter dans l'Administratif.")).toBeInTheDocument();
    expect(within(admin).getAllByRole("link", { name: /^7 Dépenses sans justificatif/ })[0]).toHaveTextContent("1 250,00 €");
  });

  it("coordination : sans lentille, aucun bloc ni requête", async () => {
    const fetch = stub(PLEIN);
    renderAccueil();
    await screen.findByRole("heading", { name: "Agenda" });
    expect(screen.queryByRole("heading", { name: "Sessions Academy à venir" })).not.toBeInTheDocument();
    expect(fetch).not.toHaveBeenCalledWith(expect.stringContaining("/my/academy"), expect.anything());
    expect(fetch).not.toHaveBeenCalledWith(expect.stringContaining("/my/administratif"), expect.anything());
  });

  it("dit quand l'accueil ne charge pas", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string) =>
        Promise.resolve(url.endsWith("/home") ? new Response(JSON.stringify({ error: { code: "forbidden" } }), { status: 403 }) : new Response(JSON.stringify(ME), { status: 200 })),
      ),
    );
    renderAccueil();
    expect(await screen.findByRole("alert")).toHaveTextContent("Impossible de charger ton accueil");
    expect(screen.getByRole("button", { name: "Réessayer" })).toBeInTheDocument();
  });
});
