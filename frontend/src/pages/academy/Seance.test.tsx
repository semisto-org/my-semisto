import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { PageApercu } from "../../api/academyApercu";
import type { PageSeance } from "../../api/academySeance";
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

const ENTETE = {
  session: {
    projet_id: 11, nom: "Concevoir sa forêt comestible", parcours: { cle: "preparing", libelle: "En préparation" }, type: null,
    du: "2027-03-15", au: "2027-03-17", lieu: null, animateurs: [], annulee: false, jour_j: null,
  },
  onglets: [onglet("overview", "Aperçu", "/app/academy/sessions/3/overview"), onglet("inscrits", "Inscrit·es", "/app/academy/sessions/3")],
  reglages: "/app/academy/sessions/3/settings",
};

const NOUVELLE: PageSeance = {
  id: null,
  session_id: 3,
  projet_id: 11,
  lecture: false,
  calendrier_id: 9,
  entete: ENTETE,
  retour: "/app/academy/sessions/3/overview",
  liens: { plus_options: "/schedules/9/schedule_entries/new", fiche: null },
  champs: {
    titre: "", debut_date: "2027-03-15", debut_heure: "11:00", fin_date: "2027-03-15", fin_heure: "12:00", journee: false,
    point_rdv: "", deroule: "", hebergement: "", repas: "", a_emporter: "", animateurs: [],
  },
  serie: false,
  regle: false,
  annulation: null,
  animateurs_proposables: [{ id: 21, nom: "Fanny EXEMPLE" }, { id: 22, nom: "Noé EXEMPLE" }],
};

const EXISTANTE: PageSeance = {
  ...NOUVELLE,
  id: 42,
  liens: { plus_options: "/schedule_entries/42/edit", fiche: "/schedule_entries/42" },
  champs: {
    titre: "Jour 1", debut_date: "2027-03-15", debut_heure: "09:00", fin_date: "2027-03-15", fin_heure: "17:00", journee: false,
    point_rdv: "8h30 au parking", deroule: "<p>9h accueil, 9h30 greffe</p>", hebergement: "<p>Gîte sur place</p>", repas: '<p>Voir <img src="x.png"></p>', a_emporter: "Bottes\nGants", animateurs: [21],
  },
  annulation: { annulee: false, motif: null, possible: true, retablir: false },
};

const APERCU: PageApercu = {
  id: 3, projet_id: 11, lecture: false, entete: ENTETE,
  emails_auto: { prevus: [], url: "/participant_lists/3/emails" },
  remaining: [],
  other_tasks: 0,
  seats: { taken: 7, capacity: 16, free: 9 },
  money: { paid_cents: 300000, expected_cents: 700000 },
  price: { cents: 90000, deposit_cents: 30000 },
  note: "", seances: [], ajouter_seance: "/app/academy/sessions/3/classes/new",
  fiche: {
    nom: "Concevoir sa forêt comestible", du: null, au: null, type: null, lieu: null, places: 0,
    mode: "closed", mode_libelle: "Fermée", statut: "planned", statut_libelle: "Planifiée", formateurs: [],
  },
  formulaire: null,
};

type Ecriture = { methode: string; url: string; corps: unknown };

function stub({ seance = EXISTANTE, reponse = [{}, 200] as [unknown, number], apres = undefined as PageSeance | undefined } = {}) {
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
        if (apres && reponse[1] < 300) seance = apres;
        return reponse[1] === 204 ? Promise.resolve(new Response(null, { status: 204 })) : ok(reponse[0], reponse[1]);
      }
      if (url.includes("/my/academy/sessions/3/classes/new")) return ok({ academy_seance: NOUVELLE });
      if (url.includes("/my/academy/sessions/3/classes/42")) return ok({ academy_seance: seance });
      if (url.includes("/my/academy/sessions/3/overview")) return ok({ academy_session_apercu: APERCU });
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return { ecritures };
}

function renderPage(entree = "/academy/sessions/3/classes/42") {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Academy, ajouter ou modifier une séance", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("une nouvelle séance : le fil passe par l'Aperçu, les défauts du composer, « Plus d'options » en v1", async () => {
    stub();
    renderPage("/academy/sessions/3/classes/new");
    expect(await screen.findByRole("heading", { level: 2, name: "Nouvelle séance" })).toBeInTheDocument();
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: "Vue d'ensemble" })).toHaveAttribute("href", "/academy/sessions/3/overview");
    expect(within(ariane).getByText("Nouvelle séance")).toHaveAttribute("aria-current", "page");
    expect(screen.getByLabelText("Début")).toHaveValue("2027-03-15");
    expect(screen.getByLabelText("Heure de début")).toHaveValue("11:00");
    expect(screen.getByLabelText("Heure de fin")).toHaveValue("12:00");
    expect(screen.queryByLabelText("Fin")).not.toBeInTheDocument();
    expect(screen.getByRole("link", { name: /Plus d'options/ })).toHaveAttribute("href", "/schedules/9/schedule_entries/new");
    expect(screen.getByRole("link", { name: /Plus d'options/ })).toHaveAccessibleName(
      "Plus d'options : répétition, réunion, organisateurs et participants, dans le Calendrier",
    );
    expect(screen.queryByRole("heading", { name: "Annuler ou supprimer" })).not.toBeInTheDocument();
    expect(screen.queryByRole("group", { name: "Appliquer la modification à" })).not.toBeInTheDocument();
  });

  it("sans titre : rien ne part, le champ le dit et garde le focus", async () => {
    const { ecritures } = stub();
    renderPage("/academy/sessions/3/classes/new");
    fireEvent.click(await screen.findByRole("button", { name: "Ajouter la séance" }));
    const titre = screen.getByLabelText("Titre");
    expect(titre).toHaveAttribute("aria-invalid", "true");
    expect(titre).toHaveAccessibleDescription("Donne un titre à la séance.");
    expect(titre).toHaveFocus();
    expect(ecritures).toEqual([]);
  });

  it("ajouter : la fin suit le début, la séance part au Calendrier, et l'Aperçu l'annonce", async () => {
    const { ecritures } = stub({ reponse: [{ recording: { id: 50 } }, 201] });
    const router = renderPage("/academy/sessions/3/classes/new");
    fireEvent.change(await screen.findByLabelText("Titre"), { target: { value: "Jour 1" } });
    fireEvent.change(screen.getByLabelText("Début"), { target: { value: "2027-03-20" } });
    fireEvent.change(screen.getByLabelText("Heure de début"), { target: { value: "09:30" } });
    expect(screen.getByLabelText("Heure de fin")).toHaveValue("10:30");
    fireEvent.change(screen.getByLabelText("Point de rendez-vous"), { target: { value: "Gare" } });
    fireEvent.change(screen.getByLabelText("À emporter"), { target: { value: "Bottes\nGants" } });
    fireEvent.click(screen.getByRole("button", { name: "Ajouter la séance" }));

    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/sessions/3/overview"));
    expect(ecritures).toEqual([
      {
        methode: "POST",
        url: "/recordings/9/schedule_entries",
        corps: {
          schedule_entry: {
            title: "Jour 1", starts_at: "2027-03-20T09:30", ends_at: "2027-03-20T10:30", all_day: false,
            meeting_point: "Gare", packing_list: "Bottes\nGants", facilitator_ids: [], day_program: "", accommodation_info: "", meals_info: "",
          },
        },
      },
    ]);
    await waitFor(() => expect(screen.getByText("Séance ajoutée.")).toBeInTheDocument());
    expect(screen.getByText("Aucune séance pour l'instant.")).toHaveFocus();
    // Lue une fois, l'annonce quitte l'historique : un rechargement ne la redit pas.
    await waitFor(() => expect(router.state.location.state).toBeNull());
    expect(router.state.location.pathname).toBe("/academy/sessions/3/overview");
    expect(screen.getByText("Séance ajoutée.")).toBeInTheDocument();
  });

  it("toute la journée sur plusieurs jours : ni heure, la date de fin apparaît", async () => {
    const { ecritures } = stub({ reponse: [{ recording: { id: 50 } }, 201] });
    renderPage("/academy/sessions/3/classes/new");
    fireEvent.change(await screen.findByLabelText("Titre"), { target: { value: "Stage" } });
    fireEvent.click(screen.getByRole("checkbox", { name: "Toute la journée" }));
    expect(screen.queryByLabelText("Heure de début")).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "+ Sur plusieurs jours" }));
    const fin = screen.getByLabelText("Fin");
    await waitFor(() => expect(fin).toHaveFocus());
    fireEvent.change(fin, { target: { value: "2027-03-17" } });
    fireEvent.click(screen.getByRole("button", { name: "Ajouter la séance" }));
    await waitFor(() => expect(ecritures).toHaveLength(1));
    expect(ecritures[0]!.corps).toMatchObject({ schedule_entry: { starts_at: "2027-03-15", ends_at: "2027-03-17", all_day: true } });
  });

  it("sur plusieurs jours, un début vidé puis retapé déplace encore la fin", async () => {
    const { ecritures } = stub({ reponse: [{ recording: { id: 50 } }, 201] });
    renderPage("/academy/sessions/3/classes/new");
    fireEvent.change(await screen.findByLabelText("Titre"), { target: { value: "Stage" } });
    fireEvent.click(screen.getByRole("button", { name: "+ Sur plusieurs jours" }));
    fireEvent.change(screen.getByLabelText("Fin"), { target: { value: "2027-03-16" } });
    fireEvent.change(screen.getByLabelText("Début"), { target: { value: "" } });
    fireEvent.change(screen.getByLabelText("Début"), { target: { value: "2027-03-20" } });
    expect(screen.getByLabelText("Fin")).toHaveValue("2027-03-21");
    fireEvent.click(screen.getByRole("button", { name: "Ajouter la séance" }));
    await waitFor(() => expect(ecritures).toHaveLength(1));
    expect(ecritures[0]!.corps).toMatchObject({ schedule_entry: { starts_at: "2027-03-20T11:00", ends_at: "2027-03-21T12:00" } });
  });

  it("supprimer une séance d'une série : les mêmes libellés de portée qu'à la modification", async () => {
    stub({ seance: { ...EXISTANTE, serie: true } });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Supprimer la séance…" }));
    const panneau = screen.getByRole("group", { name: "Supprimer cette séance ?" });
    expect(within(panneau).getAllByRole("radio").map((r) => r.closest("label")?.textContent)).toEqual([
      "Cet événement",
      "Cet événement et les suivants",
      "Toute la série",
    ]);
  });

  it("modifier : les champs de la séance ; un texte riche que l'éditeur ne sait pas garder ne repart pas", async () => {
    const { ecritures } = stub();
    const router = renderPage();
    expect(await screen.findByRole("heading", { level: 2, name: "Modifier la séance" })).toBeInTheDocument();
    expect(screen.getByLabelText("Titre")).toHaveValue("Jour 1");
    expect(screen.getByLabelText("Point de rendez-vous")).toHaveValue("8h30 au parking");
    expect(screen.getByLabelText("À emporter")).toHaveValue("Bottes\nGants");
    expect(screen.getByText("Fanny EXEMPLE")).toBeInTheDocument();
    expect(screen.getByRole("textbox", { name: "Hébergement" })).toBeInTheDocument();
    expect(screen.getByRole("group", { name: "Repas" })).toBeInTheDocument();
    // Plus de détour par la page v1 : « Plus d'options » mène au composer de l'agenda, et le texte non relisible se lit seul.
    expect(screen.queryByRole("link", { name: "Le modifier dans le Calendrier" })).toBeNull();
    expect(screen.getByRole("link", { name: /Plus d'options/ })).toHaveAttribute("href", "/schedule_entries/42/edit");
    expect(document.body.innerHTML).not.toContain("ancienne=1");

    fireEvent.change(screen.getByLabelText("Titre"), { target: { value: "Jour un" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/sessions/3/overview"));
    expect(ecritures).toHaveLength(1);
    expect(ecritures[0]).toMatchObject({ methode: "PATCH", url: "/recordings/42/schedule_entry" });
    const corps = (ecritures[0]!.corps as { schedule_entry: Record<string, unknown>; recurring_scope?: string });
    expect(corps.schedule_entry).toMatchObject({ title: "Jour un", starts_at: "2027-03-15T09:00", ends_at: "2027-03-15T17:00", facilitator_ids: [21] });
    expect(corps.schedule_entry).toHaveProperty("accommodation_info");
    expect(corps.schedule_entry).not.toHaveProperty("meals_info");
    expect(corps).not.toHaveProperty("recurring_scope");
    expect(await screen.findByText("Séance mise à jour.")).toBeInTheDocument();
  });

  it("une vidéo ou un cadre intégré de l'hébergement et des repas : un bloc gardé, éditable, qui repart tel quel", async () => {
    const cle = `bloc:${"a".repeat(64)}`;
    const jeton = (c: string, genre: string) => `<bloc-garde cle="${c}" genre="${genre}"></bloc-garde>`;
    const { ecritures } = stub({
      seance: {
        ...EXISTANTE,
        champs: {
          ...EXISTANTE.champs,
          hebergement: `<p>Gîte sur place</p>${jeton(cle, "cadre")}`, hebergement_editable: true,
          repas: `<p>Buffet</p>${jeton(`bloc:${"b".repeat(64)}`, "video")}`, repas_editable: true,
        },
      },
    });
    renderPage();
    const heberg = await screen.findByRole("textbox", { name: "Hébergement" });
    expect(within(heberg).getByRole("group", { name: "Cadre intégré, conservé tel quel" })).toBeInTheDocument();
    expect(screen.getByRole("textbox", { name: "Repas" })).toBeInTheDocument();
    expect(heberg.querySelector("iframe, video")).toBeNull();
    expect(screen.queryByRole("link", { name: "Le modifier dans le Calendrier" })).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(ecritures).toHaveLength(1));
    const corps = ecritures[0]!.corps as { schedule_entry: Record<string, string> };
    expect(corps.schedule_entry.accommodation_info).toContain(jeton(cle, "cadre"));
    expect(corps.schedule_entry.meals_info).toContain(jeton(`bloc:${"b".repeat(64)}`, "video"));
  });

  it("une séance d'une série : la portée s'offre et part avec la modification", async () => {
    const { ecritures } = stub({ seance: { ...EXISTANTE, serie: true } });
    renderPage();
    const portee = await screen.findByRole("group", { name: "Appliquer la modification à" });
    expect(within(portee).getByRole("radio", { name: "Cet événement" })).toBeChecked();
    fireEvent.click(within(portee).getByRole("radio", { name: "Cet événement et les suivants" }));
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(ecritures).toHaveLength(1));
    expect(ecritures[0]!.corps).toMatchObject({ recurring_scope: "following" });
  });

  it("un refus du serveur reste sur la page, dit et focalisé", async () => {
    stub({ reponse: [{ error: { code: "invalid", messages: ["Fin doit être après le début"] } }, 422] });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Enregistrer" }));
    const alerte = await screen.findByRole("alert");
    expect(alerte).toHaveTextContent("Pas enregistré : Fin doit être après le début.");
    await waitFor(() => expect(alerte).toHaveFocus());
  });

  it("annuler avec un motif, puis rétablir : chaque geste se dit, le focus passe au geste d'en face", async () => {
    const annulee: PageSeance = { ...EXISTANTE, annulation: { annulee: true, motif: "Météo", possible: false, retablir: true } };
    const { ecritures } = stub({ apres: annulee });
    renderPage();
    const ouvrir = await screen.findByRole("button", { name: "Annuler la séance…" });
    expect(ouvrir).toHaveAttribute("aria-expanded", "false");
    fireEvent.click(ouvrir);
    const panneau = screen.getByRole("group", { name: "Annuler cette séance ?" });
    fireEvent.change(within(panneau).getByLabelText("Motif (facultatif)"), { target: { value: " Météo " } });
    fireEvent.click(within(panneau).getByRole("button", { name: "Oui, annuler la séance" }));

    await attendreFocus("button", { name: "Rétablir la séance" });
    expect(ecritures).toEqual([{ methode: "POST", url: "/recordings/42/cancel", corps: { reason: "Météo" } }]);
    expect(await screen.findByText("Séance annulée.")).toBeInTheDocument();
    expect(screen.getByTestId("seance-annulee")).toHaveTextContent("Cette séance est annulée.Motif : Météo");

    fireEvent.click(screen.getByRole("button", { name: "Rétablir la séance" }));
    fireEvent.click(within(screen.getByRole("group", { name: "Rétablir cette séance ?" })).getByRole("button", { name: "Oui, rétablir" }));
    await waitFor(() => expect(ecritures).toHaveLength(2));
    expect(ecritures[1]).toMatchObject({ methode: "DELETE", url: "/recordings/42/cancel" });
  });

  it("un refus d'annulation dit sa raison", async () => {
    stub({ reponse: [{ error: { code: "meeting_state", reason: "la réunion est terminée" } }, 422] });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Annuler la séance…" }));
    fireEvent.click(screen.getByRole("button", { name: "Oui, annuler la séance" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Impossible : la réunion est terminée.");
  });

  it("« Non, la garder » referme et rend le focus", async () => {
    stub();
    renderPage();
    const ouvrir = await screen.findByRole("button", { name: "Annuler la séance…" });
    fireEvent.click(ouvrir);
    fireEvent.click(screen.getByRole("button", { name: "Non, la garder" }));
    expect(screen.queryByRole("group", { name: "Annuler cette séance ?" })).not.toBeInTheDocument();
    await waitFor(() => expect(ouvrir).toHaveFocus());
  });

  it("la règle d'une série ne s'annule pas ; supprimer toute la série", async () => {
    const { ecritures } = stub({ seance: { ...EXISTANTE, serie: true, regle: true, annulation: { annulee: false, motif: null, possible: false, retablir: false } }, reponse: [null, 204] });
    const router = renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Supprimer la séance…" }));
    expect(screen.queryByRole("button", { name: "Annuler la séance…" })).not.toBeInTheDocument();
    const panneau = screen.getByRole("group", { name: "Supprimer toute la série ?" });
    expect(within(panneau).getByRole("radio", { name: "Toute la série" })).toBeChecked();
    fireEvent.click(within(panneau).getByRole("button", { name: "Oui, supprimer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/sessions/3/overview"));
    expect(ecritures).toEqual([{ methode: "DELETE", url: "/recordings/42/schedule_entry?recurring_scope=all", corps: null }]);
    expect(await screen.findByText("Séance supprimée.")).toBeInTheDocument();
  });

  it("en lecture seule : pas de formulaire, la séance s'ouvre dans le Calendrier", async () => {
    stub({ seance: { ...EXISTANTE, lecture: true, animateurs_proposables: [], annulation: { annulee: false, motif: null, possible: false, retablir: false } } });
    renderPage();
    expect(await screen.findByText(/Tu ne fais que lire cette session/)).toBeInTheDocument();
    expect(screen.queryByRole("form")).not.toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Voir la séance dans le Calendrier" })).toHaveAttribute("href", "/schedule_entries/42");
  });

  it("une séance introuvable le dit, avec le chemin du retour", async () => {
    stub();
    renderPage("/academy/sessions/3/classes/99");
    expect(await screen.findByText(/Cette séance est introuvable/)).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Revenir à l'aperçu" })).toHaveAttribute("href", "/academy/sessions/3/overview");
  });
});
