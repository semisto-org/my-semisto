import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { PageApercu } from "../../api/academyApercu";
import { repondreSommaireVide } from "../../test/sommaireVide";
import { attendreFocus } from "../../test/attentes";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const onglet = (cle: string, libelle: string, url: string) => ({ cle, libelle, url, compte: null, solde_cents: null });

const PAGE: PageApercu = {
  id: 3,
  projet_id: 11,
  lecture: false,
  entete: {
    session: {
      projet_id: 11, nom: "Concevoir sa forêt comestible", parcours: { cle: "preparing", libelle: "En préparation" }, type: null,
      du: "2027-03-15", au: "2027-03-17", lieu: null, animateurs: [], annulee: false, jour_j: null,
    },
    onglets: [
      onglet("overview", "Aperçu", "/app/academy/sessions/3/overview"), onglet("inscrits", "Inscrit·es", "/app/academy/sessions/3"),
      onglet("attendance", "Présences", "/app/academy/sessions/3/attendance"), onglet("tasks", "Tâches", "/app/academy/sessions/3/tasks"),
    ],
    reglages: "/app/academy/sessions/3/settings",
  },
  emails_auto: { prevus: [{ genre: "reminder", libelle: "Rappel", date: "2027-03-08" }], url: "/participant_lists/3/emails" },
  remaining: [],
  other_tasks: 0,
  seats: { taken: 7, capacity: 16, free: 9 },
  money: { paid_cents: 300000, expected_cents: 700000 },
  price: { cents: 90000, deposit_cents: 30000 },
  note: "Prévoir les bottes",
  seances: [
    { id: 41, titre: "Jour 0", lieu: null, point_rdv: null, annulee: true, logistique: false, debut: "2027-03-14T08:00:00Z", fin: null, journee: false, url: "/app/academy/sessions/3/classes/41" },
    { id: 42, titre: "Jour 1, lecture du terrain", lieu: "Verger du haut", point_rdv: "8h30 au parking", annulee: false, logistique: true, debut: "2027-03-15T08:30:00Z", fin: "2027-03-15T16:00:00Z", journee: false, url: "/app/academy/sessions/3/classes/42" },
    { id: 43, titre: "Jour 2", lieu: null, point_rdv: null, annulee: false, logistique: false, debut: "2027-03-16T00:00:00+01:00", fin: null, journee: true, url: "/app/academy/sessions/3/classes/43" },
  ],
  ajouter_seance: "/app/academy/sessions/3/classes/new",
  fiche: {
    nom: "Concevoir sa forêt comestible", du: "2027-03-15", au: "2027-03-17",
    type: { id: 5, nom: "Forêt comestible", couleur: "#22C55E" }, lieu: null, places: 0,
    mode: "closed", mode_libelle: "Fermée", statut: "planned", statut_libelle: "Planifiée",
    formateurs: [{ id: 21, nom: "Fanny EXEMPLE" }],
  },
  formulaire: {
    types: [{ id: 5, nom: "Forêt comestible" }, { id: 6, nom: "Taille" }],
    lieux: [{ id: 7, nom: "Les 4 Sources" }],
    statuts: [{ cle: "planned", libelle: "Planifiée" }, { cle: "confirmed", libelle: "Confirmée" }, { cle: "cancelled", libelle: "Annulée" }],
    modes: [{ cle: "open", libelle: "Ouverte" }, { cle: "closed", libelle: "Fermée" }],
    formateurs_proposables: [{ id: 21, nom: "Fanny EXEMPLE" }, { id: 22, nom: "Noé EXEMPLE" }],
  },
};

type Ecriture = { methode: string; url: string; corps: unknown };

function stub({ page = PAGE, reponse = [{}, 200] as [unknown, number], apres = undefined as PageApercu | undefined } = {}) {
  const ecritures: Ecriture[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (init?.method && init.method !== "GET") {
        ecritures.push({ methode: init.method, url: url.replace(/^\/api\/v1/, ""), corps: init.body ? JSON.parse(String(init.body)) : null });
        if (apres && reponse[1] < 300) page = apres;
        return ok(reponse[0], reponse[1]);
      }
      if (url.includes("/my/academy/sessions/3/overview")) return ok({ academy_session_apercu: page });
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return { ecritures };
}

async function edit() {
  fireEvent.click(await screen.findByRole("button", { name: "Modifier les infos pratiques" }));
}

function renderPage(entree = "/academy/sessions/3/overview") {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Academy, la vue d'ensemble d'une session", () => {
  beforeEach(() => vi.useFakeTimers({ toFake: ["Date"], now: new Date("2027-03-01T10:00:00Z") }));
  afterEach(() => {
    cleanup();
    vi.useRealTimers();
    vi.unstubAllGlobals();
  });

  it("l'en-tête : l'étape, les onglets groupés, « Inscrire quelqu'un » ; les infos, les jauges, les e-mails prévus", async () => {
    stub();
    renderPage();
    expect(await screen.findByRole("heading", { level: 2, name: "Infos pratiques" })).toBeInTheDocument();
    expect(screen.getByTestId("parcours")).toHaveTextContent("Étape 1 sur 5 : préparation");
    const onglets = screen.getByRole("navigation", { name: "Pages de la session" });
    expect(within(onglets).getAllByRole("link").map((l) => l.textContent)).toEqual(["Vue d'ensemble", "Participant·es", "Organisation", "Réglages"]);
    expect(within(onglets).getByRole("link", { name: "Vue d'ensemble" })).toHaveAttribute("aria-current", "page");
    expect(screen.getByRole("link", { name: "Inscrire quelqu'un" })).toHaveAttribute("href", "/academy/sessions/3?register=1");
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: "Academy" })).toHaveAttribute("href", "/academy");
    expect(screen.getByTestId("emails-auto")).toHaveTextContent("Rappel8 mars");
    expect(screen.getByRole("link", { name: "Voir" })).toHaveAttribute("href", "/participant_lists/3/emails");
    expect(screen.getByTestId("infos")).toHaveTextContent("Prévoir les bottes");
    expect(screen.getByTestId("infos")).toHaveTextContent(/900\s€, acompte 300\s€/);
    expect(screen.getByTestId("gauge-seats")).toHaveTextContent("7 sur 16");
    expect(screen.getByTestId("gauge-seats")).toHaveTextContent("9 places libres");
    expect(screen.getByTestId("gauge-money")).toHaveTextContent(/sur 7\s000\s€ attendus/);
  });

  it("ce qu'il reste à faire : une phrase, un geste et sa page ; le reste des tâches est compté", async () => {
    const ligne = { late: false, count: null, cents: null, date: null, title: null, people: [], url: "/app/academy/sessions/3" };
    stub({
      page: {
        ...PAGE,
        remaining: [
          { ...ligne, kind: "confirm_registrations", count: 3, date: "2027-02-24", url: "/app/academy/sessions/3?filter=confirm" },
          { ...ligne, kind: "late_payments", late: true, count: 1, cents: 60000 },
          { ...ligne, kind: "task", title: "Réserver la salle", date: "2027-03-10", people: ["Fanny"], url: "/app/tasks/9" },
        ],
        other_tasks: 2,
      },
    });
    renderPage();
    const reste = await screen.findByRole("region", { name: "Ce qu'il reste à faire pour cette étape" });
    expect(within(reste).getByTestId("remaining-confirm_registrations")).toHaveTextContent("Confirmer 3 inscriptionsLa plus ancienne date du 24 février");
    expect(within(reste).getByRole("link", { name: "Confirmer : Confirmer 3 inscriptions" })).toHaveAttribute("href", "/academy/sessions/3?filter=confirm");
    expect(within(reste).getByTestId("remaining-late_payments")).toHaveTextContent(/Relancer 1 paiement en retard600\s€ à recevoir/);
    expect(within(reste).getByTestId("remaining-task")).toHaveTextContent("Réserver la sallePour le 10 mars");
    expect(within(reste).getByTestId("remaining-task")).toHaveTextContent("Fanny");
    expect(within(reste).getByRole("link", { name: "Et 2 autres tâches" })).toHaveAttribute("href", "/academy/sessions/3/tasks");
  });

  it("plus rien à faire : une ligne le dit, sans titre de liste vide", async () => {
    stub();
    renderPage();
    expect(await screen.findByText("Tout est fait pour cette étape.")).toBeInTheDocument();
    expect(screen.queryByRole("heading", { name: /reste à faire/ })).not.toBeInTheDocument();
  });

  it("les prochaines séances : l'annulée barrée et dite, heures, lieu, liens ; les passées à un clic", async () => {
    vi.setSystemTime(new Date("2027-03-15T06:00:00Z"));
    stub();
    renderPage();
    const seances = await screen.findByRole("region", { name: "Prochaines séances" });
    const [jour1, jour2] = within(seances).getAllByTestId("seance");
    expect(jour1).toHaveAttribute("href", "/academy/sessions/3/classes/42");
    expect(jour1).toHaveTextContent("15mars");
    expect(jour1).toHaveTextContent("9h30 à 17h, Verger du haut");
    expect(jour1).toHaveTextContent("8h30 au parking");
    expect(jour2).toHaveTextContent("Toute la journée");
    expect(within(seances).getByRole("link", { name: "Ajouter une séance" })).toHaveAttribute("href", "/academy/sessions/3/classes/new");
    fireEvent.click(within(seances).getByRole("button", { name: "Voir les 3 séances" }));
    const annulee = screen.getAllByTestId("seance")[0]!;
    expect(annulee).toHaveTextContent("Annulée");
    expect(within(annulee).getByText("Jour 0")).toHaveClass("line-through");
  });

  it("une séance de plusieurs jours affiche la plage ; une fois toutes passées, elles se lisent toutes", async () => {
    stub({
      page: {
        ...PAGE,
        seances: [
          { ...PAGE.seances[2]!, id: 44, titre: "Semaine au verger", debut: "2025-03-03T00:00:00+01:00", fin: "2025-03-07T00:00:00+01:00" },
          { ...PAGE.seances[1]!, id: 45, titre: "Une journée", debut: "2025-03-10T08:00:00Z", fin: "2025-03-10T16:00:00Z" },
        ],
      },
    });
    renderPage();
    const seances = await screen.findByRole("region", { name: "Séances" });
    const [semaine, jour] = within(seances).getAllByTestId("seance");
    expect(semaine).toHaveTextContent("3 au 7 mars 2025");
    expect(jour).toHaveTextContent("9h à 17h");
  });

  it("sans séance : une ligne et son geste, ou rien pour qui ne peut pas en ajouter", async () => {
    stub({ page: { ...PAGE, seances: [] } });
    renderPage();
    expect(await screen.findByText("Aucune séance pour l'instant.")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Ajouter une séance" })).toBeInTheDocument();
  });

  it("« Modifier » ouvre la fiche ligne à ligne, et renvoie aux Réglages pour le reste", async () => {
    stub();
    renderPage();
    await edit();
    const fiche = await screen.findByTestId("fiche");
    expect(within(fiche).getByTestId("fiche-dates")).toHaveTextContent(/15.*17 mars 2027/);
    expect(within(fiche).getByTestId("fiche-type")).toHaveTextContent("Forêt comestible");
    expect(within(fiche).getByTestId("fiche-lieu")).toHaveTextContent("Non renseigné");
    expect(within(fiche).getByTestId("fiche-places")).toHaveTextContent("Sans limite");
    expect(within(fiche).getByTestId("fiche-formateurs")).toHaveTextContent("Fanny EXEMPLE");
    expect(screen.getByRole("link", { name: "Prix, packs, accès et checklist : dans les Réglages." })).toHaveAttribute("href", "/academy/sessions/3/settings");
    fireEvent.click(screen.getByRole("button", { name: "Terminer les infos pratiques" }));
    expect(screen.queryByTestId("fiche")).not.toBeInTheDocument();
  });

  it("modifier la note : rien ne part avant « Enregistrer », puis l'annonce et le focus rendu au bouton", async () => {
    const apres = { ...PAGE, note: "Prévoir les bottes et les gants" };
    const { ecritures } = stub({ apres });
    renderPage();
    await edit();
    const bouton = await screen.findByRole("button", { name: "Modifier la note" });
    fireEvent.click(bouton);
    expect(bouton).toHaveAttribute("aria-expanded", "true");
    const zone = screen.getByRole("textbox", { name: "Note du coordinateur" });
    expect(zone).toHaveFocus();
    fireEvent.change(zone, { target: { value: "Prévoir les bottes et les gants" } });
    expect(ecritures).toHaveLength(0);
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(screen.getByText("Activité mise à jour.")).toHaveAttribute("role", "status"));
    expect(ecritures).toEqual([{ methode: "PATCH", url: "/projects/11/training", corps: { coordinator_note: "Prévoir les bottes et les gants" } }]);
    await attendreFocus("button", { name: "Modifier la note" });
    expect(screen.getByTestId("note")).toHaveTextContent("Prévoir les bottes et les gants");
  });

  it("modifier une ligne de la fiche : changer le choix n'enregistre pas, « Enregistrer » le fait", async () => {
    const { ecritures } = stub();
    renderPage();
    await edit();
    fireEvent.click(await screen.findByRole("button", { name: "Modifier : Statut" }));
    const choix = screen.getByRole("combobox", { name: "Statut" });
    expect(choix).toHaveFocus();
    fireEvent.change(choix, { target: { value: "confirmed" } });
    expect(ecritures).toHaveLength(0);
    fireEvent.click(within(screen.getByRole("form", { name: "Modifier : Statut" })).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(ecritures).toEqual([{ methode: "PATCH", url: "/projects/11/training", corps: { academy_status: "confirmed" } }]));
    await attendreFocus("button", { name: "Modifier : Statut" });
  });

  it("le nom et les dates passent par la porte du projet ; un nom vide est refusé sur place", async () => {
    const { ecritures } = stub();
    renderPage();
    await edit();
    fireEvent.click(await screen.findByRole("button", { name: "Modifier : Nom" }));
    const nom = screen.getByRole("textbox", { name: "Nom" });
    fireEvent.change(nom, { target: { value: "  " } });
    fireEvent.click(within(screen.getByRole("form", { name: "Modifier : Nom" })).getByRole("button", { name: "Enregistrer" }));
    expect(nom).toHaveAttribute("aria-invalid", "true");
    expect(nom).toHaveFocus();
    expect(ecritures).toHaveLength(0);
    fireEvent.change(nom, { target: { value: "Forêt comestible, printemps" } });
    fireEvent.click(within(screen.getByRole("form", { name: "Modifier : Nom" })).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(ecritures).toEqual([{ methode: "PATCH", url: "/projects/11", corps: { name: "Forêt comestible, printemps" } }]));

    fireEvent.click(screen.getByRole("button", { name: "Modifier : Dates" }));
    fireEvent.change(screen.getByLabelText("Fin"), { target: { value: "2027-03-18" } });
    fireEvent.click(within(screen.getByRole("form", { name: "Modifier : Dates" })).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(ecritures[1]).toEqual({ methode: "PATCH", url: "/projects/11", corps: { starts_on: "2027-03-15", ends_on: "2027-03-18" } }));
  });

  it("le type peut redevenir « Aucun » ; les formateur·rices se choisissent par la recherche", async () => {
    const { ecritures } = stub();
    renderPage();
    await edit();
    fireEvent.click(await screen.findByRole("button", { name: "Modifier : Activité" }));
    fireEvent.change(screen.getByRole("combobox", { name: "Activité" }), { target: { value: "" } });
    fireEvent.click(within(screen.getByRole("form", { name: "Modifier : Activité" })).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(ecritures[0]?.corps).toEqual({ training_type_id: null }));

    await waitFor(() => expect(screen.getByRole("button", { name: "Modifier : Formateur·rices" })).toBeInTheDocument());
    fireEvent.click(screen.getByRole("button", { name: "Modifier : Formateur·rices" }));
    fireEvent.change(screen.getByRole("searchbox", { name: /Ajouter quelqu'un/ }), { target: { value: "noe" } });
    fireEvent.click(screen.getByRole("button", { name: "Ajouter Noé EXEMPLE" }));
    fireEvent.click(within(screen.getByRole("form", { name: "Modifier : Formateur·rices" })).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(ecritures[1]?.corps).toEqual({ facilitator_ids: [21, 22] }));
  });

  it("un refus du serveur est dit dans la ligne, le formulaire reste ouvert", async () => {
    stub({ reponse: [{ error: { code: "invalid", messages: ["Places doit être supérieur ou égal à 0"] } }, 422] });
    renderPage();
    await edit();
    fireEvent.click(await screen.findByRole("button", { name: "Modifier : Places" }));
    fireEvent.click(within(screen.getByRole("form", { name: "Modifier : Places" })).getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Pas enregistré : Places doit être supérieur ou égal à 0.");
    expect(screen.getByRole("form", { name: "Modifier : Places" })).toBeInTheDocument();
  });

  it("les places : « 12,5 » ne devient pas 125, le champ le dit ; un entier part tel quel", async () => {
    const { ecritures } = stub();
    renderPage();
    await edit();
    fireEvent.click(await screen.findByRole("button", { name: "Modifier : Places" }));
    const places = screen.getByRole("textbox", { name: "Places" });
    expect(places).toHaveAttribute("inputmode", "numeric");
    fireEvent.change(places, { target: { value: "12,5" } });
    fireEvent.click(within(screen.getByRole("form", { name: "Modifier : Places" })).getByRole("button", { name: "Enregistrer" }));
    expect(places).toHaveAttribute("aria-invalid", "true");
    expect(places).toHaveAccessibleDescription(/Écris un nombre entier de places, sans virgule\./);
    expect(places).toHaveFocus();
    expect(ecritures).toEqual([]);

    fireEvent.change(places, { target: { value: " 14 " } });
    expect(places).not.toHaveAttribute("aria-invalid");
    fireEvent.click(within(screen.getByRole("form", { name: "Modifier : Places" })).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(ecritures).toHaveLength(1));
    expect(ecritures[0]).toMatchObject({ methode: "PATCH", url: "/projects/11/training", corps: { max_participants: 14 } });
  });

  it("les places : vide vaut 0, sans limite, comme en v1", async () => {
    const { ecritures } = stub();
    renderPage();
    await edit();
    fireEvent.click(await screen.findByRole("button", { name: "Modifier : Places" }));
    fireEvent.change(screen.getByRole("textbox", { name: "Places" }), { target: { value: "  " } });
    fireEvent.click(within(screen.getByRole("form", { name: "Modifier : Places" })).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(ecritures).toHaveLength(1));
    expect(ecritures[0]).toMatchObject({ methode: "PATCH", url: "/projects/11/training", corps: { max_participants: 0 } });
  });

  it("la fiche est une liste de définitions valide : chaque groupe ne porte que dt et dd, le bouton vit dans le dd", async () => {
    stub();
    renderPage();
    await edit();
    const fiche = await screen.findByTestId("fiche");
    const groupes = Array.from(fiche.querySelectorAll(":scope > div"));
    expect(groupes).toHaveLength(8);
    for (const g of groupes) expect(Array.from(g.children).map((c) => c.tagName)).toEqual(["DT", "DD"]);
    fireEvent.click(screen.getByRole("button", { name: "Modifier : Places" }));
    expect(screen.getByRole("form", { name: "Modifier : Places" }).closest("dd")).not.toBeNull();
    expect(screen.getByRole("button", { name: "Modifier : Places" }).closest("dd")).not.toBeNull();
  });

  it("en lecture seule : aucun « Modifier », ni « Ajouter une séance »", async () => {
    stub({ page: { ...PAGE, lecture: true, formulaire: null, ajouter_seance: null, entete: { ...PAGE.entete, reglages: null } } });
    renderPage();
    await screen.findByTestId("infos");
    expect(screen.queryByTestId("remaining")).not.toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Inscrire quelqu'un" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /Modifier/ })).not.toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Ajouter une séance" })).not.toBeInTheDocument();
    expect(screen.queryByRole("link", { name: /dans les Réglages/ })).not.toBeInTheDocument();
  });

  it("une session introuvable le dit", async () => {
    stub();
    renderPage("/academy/sessions/99/overview");
    expect(await screen.findByText("Cette session est introuvable, ou tu n'y as pas accès.")).toBeInTheDocument();
  });
});
