import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { PageReglages } from "../../api/academyReglages";
import { repondreSommaireVide } from "../../test/sommaireVide";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "admin", default: true }],
    grants: ["academio"],
  },
};

const onglet = (cle: string, libelle: string, url: string) => ({ cle, libelle, url, compte: null, solde_cents: null });

const PAGE: PageReglages = {
  id: 3,
  projet_id: 11,
  entete: {
    session: {
      projet_id: 11, nom: "Concevoir sa forêt comestible", parcours: { cle: "preparing", libelle: "En préparation" }, type: null,
      du: "2027-01-09", au: "2027-01-10", lieu: null, animateurs: [], annulee: false, jour_j: null,
    },
    onglets: [onglet("inscrits", "Inscrit·es", "/app/academy/sessions/3")],
    reglages: "/app/academy/sessions/3/reglages",
  },
  champs: {
    nom: "Concevoir sa forêt comestible", du: "2027-01-09", au: "2027-01-10", training_type_id: 5, training_location_id: null,
    academy_status: "planned", registration_mode: "closed", max_participants: 0,
    requires_accommodation: false, share_participant_directory: false, documents_sent: false, expenses_received: false,
    facilitator_ids: [21], access_contact_ids: [], checklist: "Salle", coordinator_note: "", photo_album_url: "", activity_feedback: "",
  },
  types: [{ id: 5, nom: "Concepteur·rice de forêts comestibles" }],
  lieux: [{ id: 7, nom: "Les 4 Sources" }],
  statuts: [
    { cle: "planned", libelle: "Planifiée" }, { cle: "published", libelle: "Publiée" }, { cle: "confirmed", libelle: "Confirmée" },
    { cle: "done", libelle: "Terminée" }, { cle: "cancelled", libelle: "Annulée" },
  ],
  modes: [{ cle: "open", libelle: "Ouverte" }, { cle: "invite", libelle: "Sur invitation" }, { cle: "closed", libelle: "Fermée" }],
  animateurs_proposables: [{ id: 21, nom: "Fanny EXEMPLE" }, { id: 22, nom: "Noé EXEMPLE" }],
  acces_proposables: [{ id: 21, nom: "Fanny EXEMPLE" }, { id: 22, nom: "Noé EXEMPLE" }, { id: 23, nom: "Zoé EXEMPLE" }],
  gabarit: true,
  checklist_progression: { faits: 0, total: 1 },
  prix: { base_cents: 145000, acompte_cents: 30000, tva: null, autres_tarifs: 1, packs: 0, modifier: "/projects/11/training/edit#activity-price" },
  seances_url: "/participant_lists/3/overview",
  suppression: { admin: true, inscrits: 0, possible: true, jours: 30 },
};

type Ecriture = { methode: string; url: string; corps: unknown };

function stub({ page = PAGE, reponse = [{}, 200] as [unknown, number] } = {}) {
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
        return ok(reponse[0], reponse[1]);
      }
      if (url.includes("/my/academy/sessions/3/reglages")) return ok({ academy_session_reglages: page });
      if (url.includes("/my/academy/activities")) return ok({ error: { code: "x" } }, 500);
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return { ecritures };
}

function renderPage(entree = "/academy/sessions/3/reglages") {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Academy, l'onglet Réglages d'une session", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("l'en-tête marque Réglages, chaque bloc lit la v1, le prix renvoie à la v1", async () => {
    stub();
    renderPage();
    expect(await screen.findByRole("heading", { level: 2, name: "La session" })).toBeInTheDocument();
    const onglets = screen.getByRole("navigation", { name: "Pages de la session" });
    expect(within(onglets).getByRole("link", { name: "Réglages" })).toHaveAttribute("aria-current", "page");
    expect(screen.getByRole("textbox", { name: "Nom" })).toHaveValue("Concevoir sa forêt comestible");
    expect(screen.getByRole("combobox", { name: "Type d'activité" })).toHaveValue("5");
    expect(screen.getByRole("combobox", { name: "Statut" })).toHaveValue("planned");
    expect(within(screen.getByRole("combobox", { name: "Statut" })).getByRole("option", { name: "Publiée" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Régler le prix, les tarifs et les packs" })).toHaveAttribute("href", "/projects/11/training/edit#activity-price");
    expect(screen.getByText((_, el) => el?.tagName === "DD" && el.textContent === "1\u202f450\u00a0€")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Gérer les séances" })).toHaveAttribute("href", "/participant_lists/3/overview");
    expect(screen.getByRole("button", { name: "Retirer Fanny EXEMPLE" })).toBeInTheDocument();
    expect(document.body.textContent).not.toContain("\u2014");
  });

  it("le nom et les dates partent par PATCH /projects/:id, au bouton seulement", async () => {
    const { ecritures } = stub();
    renderPage();
    fireEvent.change(await screen.findByRole("textbox", { name: "Nom" }), { target: { value: "CFC printemps 2027" } });
    fireEvent.change(screen.getByLabelText("Au"), { target: { value: "" } });
    expect(ecritures).toEqual([]);
    fireEvent.click(within(screen.getByRole("region", { name: "La session" })).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() =>
      expect(ecritures).toEqual([{ methode: "PATCH", url: "/projects/11", corps: { name: "CFC printemps 2027", starts_on: "2027-01-09", ends_on: "" } }]),
    );
    expect(await screen.findByText("Activité mise à jour.")).toBeInTheDocument();
  });

  it("les détails : statut « Publiée », inscription, animateurs ajoutés et retirés, tout part au bouton", async () => {
    const { ecritures } = stub();
    renderPage();
    fireEvent.change(await screen.findByRole("combobox", { name: "Statut" }), { target: { value: "published" } });
    fireEvent.change(screen.getByRole("combobox", { name: "Inscription" }), { target: { value: "open" } });
    fireEvent.click(screen.getByRole("checkbox", { name: "Documents envoyés" }));
    const animateurs = screen.getByRole("group", { name: "Animateurs" });
    fireEvent.click(within(animateurs).getByRole("button", { name: "Retirer Fanny EXEMPLE" }));
    expect(within(animateurs).getByRole("searchbox")).toHaveFocus();
    fireEvent.change(within(animateurs).getByRole("searchbox"), { target: { value: "noe" } });
    fireEvent.click(within(animateurs).getByRole("button", { name: "Ajouter Noé EXEMPLE" }));
    expect(ecritures).toEqual([]);
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer les détails" }));
    await waitFor(() => expect(ecritures).toHaveLength(1));
    expect(ecritures[0]).toMatchObject({
      methode: "PATCH",
      url: "/projects/11/training",
      corps: { academy_status: "published", registration_mode: "open", documents_sent: true, facilitator_ids: [22], max_participants: 0, checklist: "Salle" },
    });
  });

  it("« Appliquer le gabarit » dit ce qu'il a fait", async () => {
    const { ecritures } = stub({ reponse: [{ applied: false }, 200] });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Appliquer le gabarit" }));
    expect(await screen.findByText(/Rien à appliquer/)).toBeInTheDocument();
    expect(ecritures).toEqual([{ methode: "POST", url: "/projects/11/training/apply_template", corps: null }]);
  });

  it("supprimer demande confirmation, puis part par la porte de l'API et quitte la session", async () => {
    const { ecritures } = stub({ reponse: [{ trashed: true }, 200] });
    const router = renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Supprimer la session" }));
    expect(screen.getByText(/quittent My Semisto pour toute l'équipe/)).toHaveFocus();
    fireEvent.click(screen.getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(screen.getByRole("button", { name: "Supprimer la session" })).toHaveFocus());
    fireEvent.click(screen.getByRole("button", { name: "Supprimer la session" }));
    fireEvent.click(screen.getByRole("button", { name: "Oui, supprimer la session" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy"));
    expect(ecritures).toEqual([{ methode: "PATCH", url: "/projects/11/training/trash", corps: null }]);
  });

  it("supprimer : pas pour une session qui a des inscrit·es, ni pour qui n'est pas admin", async () => {
    stub({ page: { ...PAGE, suppression: { admin: true, inscrits: 2, possible: false, jours: 30 } } });
    renderPage();
    expect(await screen.findByText(/Cette session a 2 inscrit·es : elle ne peut pas être supprimée/)).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Supprimer la session" })).toBeNull();
    cleanup();
    stub({ page: { ...PAGE, suppression: { admin: false, inscrits: 0, possible: false, jours: 30 } } });
    renderPage();
    expect(await screen.findByText("Seul·e un·e admin du hub peut supprimer une session.")).toBeInTheDocument();
  });

  it("un refus du serveur se dit, en clair", async () => {
    stub({ reponse: [{ error: { code: "invalid", messages: ["Nom doit être rempli(e)"] } }, 422] });
    renderPage();
    fireEvent.click(within(await screen.findByRole("region", { name: "Type et lieu" })).getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Pas enregistré : Nom doit être rempli(e).");
  });

  it("une session introuvable", async () => {
    stub();
    renderPage("/academy/sessions/8/reglages");
    expect(await screen.findByText("Cette session est introuvable, ou tu n'y as pas accès.")).toBeInTheDocument();
  });
});
