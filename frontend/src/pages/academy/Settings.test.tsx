import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { SettingsPage } from "../../api/academySettings";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import { waitFocus } from "../../test/waitFor";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "admin", default: true }],
    grants: ["academio"],
  },
};

const tab = (key: string, label: string, url: string) => ({ cle: key, libelle: label, url, compte: null, balance_cents: null });

const PAGE: SettingsPage = {
  id: 3,
  projet_id: 11,
  entete: {
    session: {
      projet_id: 11, nom: "Concevoir sa forêt comestible", parcours: { cle: "preparing", libelle: "En préparation" }, type: null,
      du: "2027-01-09", au: "2027-01-10", lieu: null, animateurs: [], annulee: false, day_of: null,
    },
    onglets: [tab("inscrits", "Inscrit·es", "/app/academy/sessions/3")],
    reglages: "/app/academy/sessions/3/settings",
  },
  fields: {
    nom: "Concevoir sa forêt comestible", du: "2027-01-09", au: "2027-01-10", training_type_id: 5, training_location_id: null,
    academy_status: "planned", registration_mode: "closed", max_participants: 0,
    requires_accommodation: false, share_participant_directory: false, documents_sent: false, expenses_received: false,
    facilitator_ids: [21], access_contact_ids: [], checklist: "Salle", coordinator_note: "", photo_album_url: "", activity_feedback: "",
  },
  types: [{ id: 5, nom: "Concepteur·rice de forêts comestibles" }],
  lieux: [{ id: 7, nom: "Les 4 Sources" }],
  statuses: [
    { cle: "planned", libelle: "Planifiée" }, { cle: "published", libelle: "Publiée" }, { cle: "confirmed", libelle: "Confirmée" },
    { cle: "done", libelle: "Terminée" }, { cle: "cancelled", libelle: "Annulée" },
  ],
  modes: [{ cle: "open", libelle: "Ouverte" }, { cle: "invite", libelle: "Sur invitation" }, { cle: "closed", libelle: "Fermée" }],
  offerable_facilitators: [{ id: 21, nom: "Fanny EXEMPLE" }, { id: 22, nom: "Noé EXEMPLE" }],
  offerable_access: [{ id: 21, nom: "Fanny EXEMPLE" }, { id: 22, nom: "Noé EXEMPLE" }, { id: 23, nom: "Zoé EXEMPLE" }],
  gabarit: true,
  checklist_progress: { faits: 0, total: 1 },
  prix: { base_cents: 145000, deposit_cents: 30000, tva: null, other_rates: 1, packs: 0, modifier: "/app/academy/sessions/3/pricing" },
  class_sessions_url: "/app/academy/sessions/3/overview",
  suppression: { admin: true, inscrits: 0, possible: true, jours: 30 },
};

type Writing = { methode: string; url: string; corps: unknown };

// `apres` : la page que relit l'écran une fois un geste réussi.
function stub({ page = PAGE, reponse: answer = [{}, 200] as [unknown, number], apres: after = undefined as SettingsPage | undefined } = {}) {
  const writings: Writing[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (init?.method && init.method !== "GET") {
        writings.push({ methode: init.method, url: url.replace(/^\/api\/v1/, ""), corps: init.body ? JSON.parse(String(init.body)) : null });
        if (after && answer[1] < 300) page = after;
        return ok(answer[0], answer[1]);
      }
      if (url.includes("/my/academy/sessions/3/settings")) return ok({ academy_session_reglages: page });
      if (url.includes("/my/academy/activities")) return ok({ error: { code: "x" } }, 500);
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return { writings };
}

function renderPage(entry = "/academy/sessions/3/settings") {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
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

  it("l'en-tête marque Réglages, chaque bloc lit la v1, le prix mène à son écran v2", async () => {
    stub();
    renderPage();
    expect(await screen.findByRole("heading", { level: 2, name: "La session" })).toBeInTheDocument();
    const tabs = screen.getByRole("navigation", { name: "Pages de la session" });
    expect(within(tabs).getByRole("link", { name: "Réglages" })).toHaveAttribute("aria-current", "page");
    expect(screen.getByRole("textbox", { name: "Nom" })).toHaveValue("Concevoir sa forêt comestible");
    expect(screen.getByRole("combobox", { name: "Type d'activité" })).toHaveValue("5");
    expect(screen.getByRole("combobox", { name: "Statut" })).toHaveValue("planned");
    expect(within(screen.getByRole("combobox", { name: "Statut" })).getByRole("option", { name: "Publiée" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Régler le prix, les tarifs et les packs" })).toHaveAttribute("href", "/academy/sessions/3/pricing");
    expect(screen.getByText((_, el) => el?.tagName === "DD" && el.textContent === "1\u202f450\u00a0€")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Gérer les séances" })).toHaveAttribute("href", "/academy/sessions/3/overview");
    expect(screen.getByRole("button", { name: "Retirer Fanny EXEMPLE" })).toBeInTheDocument();
  });

  it("le nom et les dates partent par PATCH /projects/:id, au bouton seulement", async () => {
    const { writings } = stub();
    renderPage();
    fireEvent.change(await screen.findByRole("textbox", { name: "Nom" }), { target: { value: "CFC printemps 2027" } });
    fireEvent.change(screen.getByLabelText("Au"), { target: { value: "" } });
    expect(writings).toEqual([]);
    fireEvent.click(within(screen.getByRole("region", { name: "La session" })).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() =>
      expect(writings).toEqual([{ methode: "PATCH", url: "/projects/11", corps: { name: "CFC printemps 2027", starts_on: "2027-01-09", ends_on: "" } }]),
    );
    expect(await screen.findByText("Activité mise à jour.")).toBeInTheDocument();
  });

  it("les détails : statut « Publiée », inscription, animateurs ajoutés et retirés, tout part au bouton", async () => {
    const { writings } = stub();
    renderPage();
    fireEvent.change(await screen.findByRole("combobox", { name: "Statut" }), { target: { value: "published" } });
    fireEvent.change(screen.getByRole("combobox", { name: "Inscription" }), { target: { value: "open" } });
    fireEvent.click(screen.getByRole("checkbox", { name: "Documents envoyés" }));
    const facilitators = screen.getByRole("group", { name: "Animateurs" });
    fireEvent.click(within(facilitators).getByRole("button", { name: "Retirer Fanny EXEMPLE" }));
    expect(within(facilitators).getByRole("searchbox")).toHaveFocus();
    fireEvent.change(within(facilitators).getByRole("searchbox"), { target: { value: "noe" } });
    fireEvent.click(within(facilitators).getByRole("button", { name: "Ajouter Noé EXEMPLE" }));
    expect(writings).toEqual([]);
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer les détails" }));
    await waitFor(() => expect(writings).toHaveLength(1));
    expect(writings[0]).toMatchObject({
      methode: "PATCH",
      url: "/projects/11/training",
      corps: { academy_status: "published", registration_mode: "open", documents_sent: true, facilitator_ids: [22], max_participants: 0, checklist: "Salle" },
    });
  });

  it("« Appliquer le gabarit » dit ce qu'il a fait", async () => {
    const { writings } = stub({ reponse: [{ applied: false }, 200] });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Appliquer le gabarit" }));
    expect(await screen.findByText(/Rien à appliquer/)).toBeInTheDocument();
    expect(writings).toEqual([{ methode: "POST", url: "/projects/11/training/apply_template", corps: null }]);
  });

  it("supprimer demande confirmation, puis part par la porte de l'API et quitte la session", async () => {
    const { writings } = stub({ reponse: [{ trashed: true }, 200] });
    const router = renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Supprimer la session" }));
    expect(screen.getByText(/quittent My Semisto pour toute l'équipe/)).toHaveFocus();
    fireEvent.click(screen.getByRole("button", { name: "Annuler" }));
    await waitFocus("button", { name: "Supprimer la session" });
    fireEvent.click(screen.getByRole("button", { name: "Supprimer la session" }));
    fireEvent.click(screen.getByRole("button", { name: "Oui, supprimer la session" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy"));
    expect(writings).toEqual([{ methode: "PATCH", url: "/projects/11/training/trash", corps: null }]);
    // Le flash de la v1, annoncé à l'arrivée, puis retiré de l'historique.
    expect(
      await screen.findByText("« Concevoir sa forêt comestible » est à la corbeille du hub. Un admin peut l'en ressortir depuis l'Adminland."),
    ).toHaveAttribute("aria-live", "polite");
    await waitFor(() => expect(router.state.location.state).toBeNull());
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

  it("un refus du serveur se dit, en clair, dans le bloc qui a agi", async () => {
    stub({ reponse: [{ error: { code: "invalid", messages: ["Nom doit être rempli(e)"] } }, 422] });
    renderPage();
    const block = await screen.findByRole("region", { name: "Type et lieu" });
    fireEvent.click(within(block).getByRole("button", { name: "Enregistrer" }));
    expect(await within(block).findByRole("alert")).toHaveTextContent("Pas enregistré : Nom doit être rempli(e).");
    expect(screen.getAllByRole("alert")).toHaveLength(1);
  });

  it("« Appliquer le gabarit » disparaît à la relecture : le focus va au titre des détails, jamais sur la page", async () => {
    stub({ reponse: [{ applied: true }, 200], apres: { ...PAGE, gabarit: false } });
    renderPage();
    const template = await screen.findByRole("button", { name: "Appliquer le gabarit" });
    template.focus();
    fireEvent.click(template);
    await waitFor(() => expect(screen.queryByRole("button", { name: "Appliquer le gabarit" })).toBeNull());
    await waitFocus("heading", { level: 2, name: "Détails de la formation" });
  });

  it("une suppression refusée se dit « Pas supprimée », dans son bloc", async () => {
    stub({ reponse: [{ error: { code: "invalid", messages: ["Projet est protégé"] } }, 422] });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Supprimer la session" }));
    fireEvent.click(screen.getByRole("button", { name: "Oui, supprimer la session" }));
    const block = screen.getByRole("region", { name: "Supprimer la session" });
    expect(await within(block).findByRole("alert")).toHaveTextContent("Pas supprimée : Projet est protégé.");
  });

  it("chercher une personne : Entrée avec plusieurs résultats le dit", async () => {
    stub();
    renderPage();
    const access = await screen.findByRole("group", { name: "Accès My Semisto" });
    const field = within(access).getByRole("searchbox");
    fireEvent.change(field, { target: { value: "exemple" } });
    fireEvent.keyDown(field, { key: "Enter" });
    expect(await within(access).findByText("3 personnes correspondent : choisis dans la liste.")).toHaveAttribute("role", "status");
  });

  it("une session introuvable", async () => {
    stub();
    renderPage("/academy/sessions/8/settings");
    expect(await screen.findByText("Cette session est introuvable, ou tu n'y as pas accès.")).toBeInTheDocument();
  });
});
