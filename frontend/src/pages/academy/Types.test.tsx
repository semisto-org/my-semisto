import { QueryClientProvider } from "@tanstack/react-query";
import { act, cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Catalogue, TypeRecord, NewType, PageType } from "../../api/academyTypes";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import { waitFocus } from "../../test/waitFor";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const tab = (key: string, label: string, url: string) => ({ cle: key, libelle: label, url });

const CATALOGUE: Catalogue = {
  onglets: [tab("activities", "Activités", "/app/academy"), tab("tasks", "Tâches", "/academio/tasks")],
  sous_onglets: [tab("activities", "Prochainement", "/app/academy"), tab("types", "Types d'activité", "/app/academy/types"), tab("experience", "Experience", "/academio/experience")],
  actions: { ajouter_type: "/app/academy/types/new" },
  types: [
    {
      id: 4, nom: "Concevoir sa forêt comestible", couleur: "#22C55E", couleur_nom: "Vert", description: "Formation longue", resume: "2 tarifs · 1 pack",
      prix_base: { libelle: "Participation", prix_cents: 145000, acompte_cents: 72500 }, etapes: 9, a_venir: 1,
      url: "/app/academy/types/4", url_workflow: "/app/academy/types/4/workflow", url_activite: "/app/academy/types/4/sessions",
    },
    {
      id: 5, nom: "Greffe de fruitiers", couleur: "#EF4444", couleur_nom: "Rouge", description: "", resume: "Gabarit vide",
      prix_base: null, etapes: 0, a_venir: 0,
      url: "/app/academy/types/5", url_workflow: "/app/academy/types/5/workflow", url_activite: "/app/academy/types/5/sessions",
    },
  ],
};

const RECORD: TypeRecord = {
  id: 4, nom: "Concevoir sa forêt comestible", description: "Formation longue", notes: "<p>Prévoir des bottes</p>", site_web: "",
  question: { texte: "", obligatoire: false }, experience: false, couleur: "#22C55E",
  couleurs: [{ hex: "#EF4444", nom: "Rouge" }, { hex: "#22C55E", nom: "Vert" }, { hex: "#3B82F6", nom: "Bleu" }],
  tarifs: [
    { libelle: "Participation", prix_cents: 145000, acompte_cents: 72500, places: null },
    { libelle: "Tarif réduit", prix_cents: 95050, acompte_cents: null, places: 4 },
  ],
  packs: [{ nom: "Duo", prix_cents: 270000, acompte_cents: 100000 }],
  formateurs: [7],
  formateurs_proposables: [{ id: 7, nom: "Fanny Exemple" }, { id: 8, nom: "Hugo Exemple" }],
  emails: [{ cle: "confirmation", libelle: "Confirmation d'inscription", actif: true }, { cle: "feedback", libelle: "Demande de retour après la séance", actif: false }],
  modele_couts: {
    renseigne: true, participants: 20, marge_pourcent: 20, cout_total_cents: 412000, cout_par_place_cents: 20600,
    prix_conseille_cents: 31000, prix_pratique_cents: null, seuil_participants: 12,
  },
  sessions_rattachees: 2,
  etapes: 9,
  liens: { catalogue: "/app/academy/types", workflow: "/app/academy/types/4/workflow", activite: "/app/academy/types/4/sessions", modele_couts: "/app/academy/types/4/costs" },
};

const NEW: NewType = {
  nom: "", description: "", notes: "", site_web: "", question: { texte: "", obligatoire: false }, experience: false, couleur: "#3B82F6",
  couleurs: RECORD.couleurs, tarifs: [], packs: [], formateurs: [], formateurs_proposables: RECORD.formateurs_proposables,
  emails: [{ cle: "confirmation", libelle: "Confirmation d'inscription", actif: true }, { cle: "feedback", libelle: "Demande de retour après la séance", actif: true }],
  liens: { catalogue: "/app/academy/types", activite: "/app/academy/types/:id/sessions" },
};

// La page du type créé, vide : celle où mène la création.
const PAGE: PageType = {
  onglets: CATALOGUE.onglets, sous_onglets: CATALOGUE.sous_onglets,
  type: { id: 4, nom: "Taille douce", couleur: "#EF4444", description: "", site_web: null, notes_html: null, etapes: 0 },
  modele_couts: { prix_cents: null },
  liens: { catalogue: "/app/academy/types", fiche: "/app/academy/types/4", workflow: "/app/academy/types/4/workflow", modele_couts: "/app/academy/types/4/costs", organiser: "/app/academy/sessions/new?type=4" },
  a_venir: [], passees: [], prochaines_seances: [],
};

type Call = { url: string; method: string; body?: unknown };

function stub({
  grants = ["academio"],
  statut: status = 200,
  patch = 200,
  suppression: deletion = 204,
  fiche: record = RECORD,
  creation = 201,
}: { grants?: string[]; statut?: number; patch?: number; suppression?: number; fiche?: TypeRecord; creation?: number } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      calls.push({ url, method, body: init?.body ? JSON.parse(String(init.body)) : undefined });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(s === 204 ? null : JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (status !== 200) return ok({ error: { code: status === 403 ? "insufficient_scope" : "not_found" } }, status);
      if (url.endsWith("/academio/types/4") && method === "PATCH")
        return patch === 200 ? ok({ type: {} }) : ok({ error: { code: "invalid", messages: ["Nom doit être rempli(e)"] } }, patch);
      if (url.endsWith("/academio/types/4") && method === "DELETE")
        return deletion === 204 ? ok(null, 204) : ok({ error: { code: "training_type_has_experience_slots" } }, deletion);
      if (url.endsWith("/academio/types") && method === "POST")
        return creation === 201 ? ok({ type: { id: 4 } }, 201) : ok({ error: { code: "invalid", messages: ["Nom est déjà utilisé"] } }, creation);
      if (url.endsWith("/my/academy/types/new")) return ok({ academy_type_nouveau: NEW });
      if (url.endsWith("/my/academy/types")) return ok({ academy_types: CATALOGUE });
      if (url.endsWith("/my/academy/types/4")) return ok({ academy_type: record });
      if (url.endsWith("/my/academy/types/4/sessions")) return ok({ academy_type_sessions: PAGE });
      return ok({});
    }),
  );
  return calls;
}

function renderPage(entry: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const eur = (n: string) => new RegExp(n.replace(/\s/g, "\\s"));

describe("Academy, Types d'activité", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le catalogue : pas de fil d'Ariane, onglets, une ligne par type avec prix, acompte, workflow, sessions à venir", async () => {
    stub();
    renderPage("/academy/types");
    const rows = await screen.findAllByTestId("type");
    expect(screen.queryByRole("navigation", { name: "Fil d'Ariane" })).not.toBeInTheDocument();
    const under = screen.getByRole("navigation", { name: "Activités" });
    expect(within(under).getByRole("link", { name: "Types d'activité" })).toHaveAttribute("aria-current", "page");
    expect(within(under).getByRole("link", { name: "Types d'activité" })).toHaveAttribute("href", "/academy/types");
    expect(screen.getByText("2 types")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Nouveau type d'activité" })).toHaveAttribute("href", "/academy/types/new");

    const forest = rows[0]!;
    expect(within(forest).getByRole("link", { name: "Concevoir sa forêt comestible" })).toHaveAttribute("href", "/academy/types/4");
    expect(forest).toHaveTextContent(eur("1 450 €"));
    expect(forest).toHaveTextContent(eur("725 €"));
    expect(forest).toHaveTextContent("2 tarifs · 1 pack");
    expect(within(forest).getByRole("link", { name: /Workflow, 9 étapes/ })).toHaveAttribute("href", "/academy/types/4/workflow");
    expect(within(forest).getByRole("link", { name: /1 session à venir/ })).toHaveAttribute("href", "/academy/types/4/sessions");
    const registry = rows[1]!;
    expect(registry).toHaveTextContent("à fixer");
    expect(within(registry).getByRole("link", { name: /Workflow à définir/ })).toBeInTheDocument();
    expect(registry).toHaveTextContent("0 session à venir");
  });

  it("la fiche : le gabarit pré-rempli, tarifs et packs en lignes, enregistré d'un bouton", async () => {
    const calls = stub();
    renderPage("/academy/types/4");
    expect(await screen.findByRole("heading", { level: 1, name: "Concevoir sa forêt comestible" })).toBeInTheDocument();
    expect(within(screen.getByRole("navigation", { name: "Fil d'Ariane" })).getByRole("link", { name: "Types d'activité" })).toHaveAttribute("href", "/academy/types");
    expect(screen.getByRole("link", { name: "Workflow, 9 étapes" })).toHaveAttribute("href", "/academy/types/4/workflow");
    expect(screen.getByRole("link", { name: "Voir les sessions" })).toHaveAttribute("href", "/academy/types/4/sessions");
    expect(screen.getByLabelText("Nom")).toHaveValue("Concevoir sa forêt comestible");
    expect(screen.getByLabelText("Prix (€)", { selector: "#base-prix" })).toHaveValue("1450");
    expect(screen.getByLabelText("Acompte (€)", { selector: "#base-acompte" })).toHaveValue("725");
    expect(screen.getByLabelText("Intitulé du tarif 1")).toHaveValue("Tarif réduit");
    expect(screen.getByLabelText("Nom du pack 1")).toHaveValue("Duo");
    expect(screen.getByRole("radio", { name: "Vert" })).toBeChecked();
    expect(screen.getByText("Couleur choisie : Vert")).toBeInTheDocument();
    expect(screen.getByRole("checkbox", { name: "Fanny Exemple" })).toBeChecked();
    expect(screen.getByRole("checkbox", { name: "Demande de retour après la séance" })).not.toBeChecked();
    expect(screen.getByRole("link", { name: "Régler le modèle de coûts" })).toHaveAttribute("href", "/academy/types/4/costs");
    expect(screen.getByText("12 inscrit·es")).toBeInTheDocument();

    // Changer une couleur n'enregistre rien : seul le bouton enregistre.
    fireEvent.click(screen.getByRole("radio", { name: "Bleu" }));
    expect(calls.some((a) => a.method === "PATCH")).toBe(false);

    fireEvent.change(screen.getByLabelText("Prix (€)", { selector: "#base-prix" }), { target: { value: "1500" } });
    const addition = screen.getByRole("button", { name: "Ajouter un tarif" });
    fireEvent.click(addition);
    await waitFor(() => expect(screen.getByLabelText("Intitulé du tarif 2")).toHaveFocus());
    fireEvent.change(screen.getByLabelText("Intitulé du tarif 2"), { target: { value: "Enfant | moins de 12 ans" } });
    fireEvent.click(screen.getByRole("button", { name: "Retirer le pack Duo" }));
    expect(screen.getByRole("button", { name: "Ajouter un pack" })).toHaveFocus();
    fireEvent.click(screen.getByRole("checkbox", { name: "Hugo Exemple" }));
    fireEvent.click(screen.getByRole("checkbox", { name: "Demande de retour après la séance" }));

    const save = screen.getByRole("button", { name: "Enregistrer" });
    fireEvent.click(save);
    expect(await screen.findByText("Type d'activité enregistré.")).toHaveAttribute("role", "status");
    const patch = calls.find((a) => a.method === "PATCH")!;
    expect(patch.url).toBe("/api/v1/academio/types/4");
    expect(patch.body).toMatchObject({
      name: "Concevoir sa forêt comestible",
      color: "#3B82F6",
      notes: "<p>Prévoir des bottes</p>",
      default_categories: "Participation | 1500 | 725 | \nTarif réduit | 950,5 |  | 4\nEnfant moins de 12 ans |  |  | ",
      default_packs: "",
      trainer_ids: [7, 8],
      email_settings: { confirmation: true, feedback: true },
    });
  });

  it("la fiche : des notes avec une vidéo brute se lisent ici, restent telles quelles, et ne repartent pas", async () => {
    const notes = '<div>Plan du site</div><video src="https://exemple.org/v.mp4"></video>';
    const calls = stub({ fiche: { ...RECORD, notes } });
    renderPage("/academy/types/4");
    expect(await screen.findByRole("group", { name: "Notes" })).toHaveTextContent("Plan du site");
    expect(screen.queryByRole("textbox", { name: "Notes" })).not.toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Modifier les notes dans l'ancienne interface" })).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await screen.findByText("Type d'activité enregistré.");
    const patch = calls.find((a) => a.method === "PATCH")!;
    expect(patch.body).not.toHaveProperty("notes");
    expect(patch.body).toHaveProperty("name", "Concevoir sa forêt comestible");
  });

  it("la fiche : des notes avec un fichier joint se modifient ici, le fichier gardé repart avec son sgid", async () => {
    const source = '<div>Plan du site</div><action-text-attachment sgid="BAh7sgid" content-type="application/pdf" filename="plan.pdf" filesize="2048"></action-text-attachment>';
    const calls = stub({ fiche: { ...RECORD, notes: "<div>Plan du site</div>", notes_editable: true, notes_source_html: source } });
    renderPage("/academy/types/4");
    expect(await screen.findByRole("textbox", { name: "Notes" })).toBeInTheDocument();
    expect(screen.getByText("plan.pdf (2 Ko)")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Joindre un fichier" })).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Modifier les notes dans l'ancienne interface" })).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await screen.findByText("Type d'activité enregistré.");
    const patch = calls.find((a) => a.method === "PATCH")!;
    expect((patch.body as { notes: string }).notes).toContain('sgid="BAh7sgid"');
  });

  it("la fiche : des notes que le serveur dit illisibles pour l'éditeur restent telles quelles", async () => {
    const calls = stub({ fiche: { ...RECORD, notes: "<table><tr><td>x</td></tr></table>", notes_editable: false, notes_source_html: null } });
    renderPage("/academy/types/4");
    expect(await screen.findByText(/elles restent telles quelles/)).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Modifier les notes dans l'ancienne interface" })).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await screen.findByText("Type d'activité enregistré.");
    expect(calls.find((a) => a.method === "PATCH")!.body).not.toHaveProperty("notes");
  });

  it("la fiche : des notes simples restent éditables, nommées par leur libellé", async () => {
    stub();
    renderPage("/academy/types/4");
    expect(await screen.findByRole("textbox", { name: "Notes" })).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Modifier les notes dans l'ancienne interface" })).not.toBeInTheDocument();
  });

  it("la fiche sans tarif : pas de ligne de base fantôme, 0 place reste 0, le nom vide est dit et reçoit le focus", async () => {
    const calls = stub({ fiche: { ...RECORD, tarifs: [], packs: [] } });
    renderPage("/academy/types/4");
    expect(await screen.findByLabelText("Places max.", { selector: "#base-places" })).toHaveValue("");
    fireEvent.click(screen.getByRole("button", { name: "Ajouter un tarif" }));
    await waitFor(() => expect(screen.getByLabelText("Intitulé du tarif 1")).toHaveFocus());
    fireEvent.change(screen.getByLabelText("Intitulé du tarif 1"), { target: { value: "Bourse" } });
    fireEvent.change(screen.getByLabelText("Prix du tarif 1 (€)"), { target: { value: "0" } });
    fireEvent.change(screen.getByLabelText("Places max. du tarif 1"), { target: { value: "0" } });

    const name = screen.getByLabelText("Nom");
    fireEvent.change(name, { target: { value: "  " } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(name).toHaveFocus());
    expect(name).toHaveAttribute("aria-invalid", "true");
    expect(name).toHaveAccessibleDescription("Le nom est obligatoire.");
    expect(calls.some((a) => a.method === "PATCH")).toBe(false);

    fireEvent.change(name, { target: { value: "Greffe" } });
    expect(name).not.toHaveAttribute("aria-invalid");
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await screen.findByText("Type d'activité enregistré.");
    expect(calls.find((a) => a.method === "PATCH")!.body).toMatchObject({ default_categories: "Bourse | 0 |  | 0" });

    fireEvent.click(screen.getByRole("button", { name: "Retirer le tarif Bourse" }));
    expect(await screen.findByText("Tarif retiré.")).toHaveAttribute("role", "status");
    expect(screen.getByRole("button", { name: "Ajouter un tarif" })).toHaveFocus();
  });

  it("la fiche : les places du prix de base partent dans sa ligne, et 0 place se relit 0", async () => {
    const calls = stub({ fiche: { ...RECORD, tarifs: [{ libelle: "Participation", prix_cents: 2000, acompte_cents: null, places: 0 }], packs: [] } });
    renderPage("/academy/types/4");
    const seats = await screen.findByLabelText("Places max.", { selector: "#base-places" });
    expect(seats).toHaveValue("0");
    fireEvent.change(seats, { target: { value: "12" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await screen.findByText("Type d'activité enregistré.");
    expect(calls.find((a) => a.method === "PATCH")!.body).toMatchObject({ default_categories: "Participation | 20 |  | 12" });
  });

  it("ajouter un type : le formulaire vide, la couleur libre choisie, rien ne part avant le bouton, puis la page v1 de l'activité du type", async () => {
    const calls = stub();
    const router = renderPage("/academy/types");
    const [add] = await screen.findAllByRole("link", { name: "Nouveau type d'activité" });
    fireEvent.click(add!);
    expect(await screen.findByRole("heading", { level: 1, name: "Ajouter un type d'activité" })).toBeInTheDocument();
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: "Types d'activité" })).toHaveAttribute("href", "/academy/types");
    const form = await screen.findByRole("form", { name: "Ajouter un type d'activité" });
    expect(within(form).getByLabelText("Nom")).toHaveValue("");
    expect(screen.getByRole("radio", { name: "Bleu" })).toBeChecked();
    expect(screen.getByRole("checkbox", { name: "Fanny Exemple" })).not.toBeChecked();
    expect(screen.getByRole("checkbox", { name: "Demande de retour après la séance" })).toBeChecked();

    // Le nom manque : dit, focalisé, rien ne part.
    const create = screen.getByRole("button", { name: "Créer le type d'activité" });
    fireEvent.click(create);
    expect(screen.getByLabelText("Nom")).toHaveFocus();
    expect(screen.getByLabelText("Nom")).toHaveAttribute("aria-invalid", "true");
    expect(calls.some((a) => a.method === "POST")).toBe(false);

    fireEvent.change(screen.getByLabelText("Nom"), { target: { value: "Taille douce" } });
    fireEvent.click(screen.getByRole("radio", { name: "Rouge" }));
    fireEvent.click(screen.getByRole("checkbox", { name: "Hugo Exemple" }));
    expect(calls.some((a) => a.method === "POST")).toBe(false);
    fireEvent.click(create);

    // Comme en v1 : la page de l'activité du type créé, avec « Type d'activité ajouté. »
    const title = await screen.findByRole("heading", { level: 1, name: "Taille douce" });
    expect(router.state.location.pathname).toBe("/academy/types/4/sessions");
    await waitFor(() => expect(screen.getByText("Type d'activité ajouté.")).toHaveAttribute("role", "status"));
    expect(title).toHaveFocus();
    // L'annonce n'est pas redite au retour : l'état de navigation est effacé.
    await waitFor(() => expect(router.state.location.state).toBeNull());
    const post = calls.find((a) => a.method === "POST")!;
    expect(post.url).toBe("/api/v1/academio/types");
    expect(post.body).toMatchObject({ name: "Taille douce", color: "#EF4444", default_categories: "", default_packs: "", trainer_ids: [8] });
  });

  it("ajouter un type : un refus du serveur est dit, on reste sur le formulaire", async () => {
    stub({ creation: 422 });
    renderPage("/academy/types/new");
    fireEvent.change(await screen.findByLabelText("Nom"), { target: { value: "Greffe de fruitiers" } });
    fireEvent.click(screen.getByRole("button", { name: "Créer le type d'activité" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Nom est déjà utilisé");
    expect(screen.getByRole("heading", { level: 1, name: "Ajouter un type d'activité" })).toBeInTheDocument();
  });

  it("ajouter un type sans la lentille : ni requête ni formulaire", async () => {
    const calls = stub({ grants: [] });
    renderPage("/academy/types/new");
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
    expect(screen.queryByRole("form")).toBeNull();
    expect(calls.some((a) => a.url.includes("/my/academy/types"))).toBe(false);
  });

  it("la fiche : avec un filtre, décocher un·e formateur·rice qui n'y correspond pas garde sa case sous le focus jusqu'au prochain filtre", async () => {
    const proposable_trainers = ["Fanny Exemple", "Hugo Exemple", "Inès Alpha", "Jules Alpha", "Karim Alpha", "Lina Alpha", "Marc Alpha", "Nora Alpha", "Oscar Alpha"].map(
      (name, i) => ({ id: 7 + i, nom: name }),
    );
    stub({ fiche: { ...RECORD, formateurs: [7], formateurs_proposables: proposable_trainers } });
    renderPage("/academy/types/4");
    const filter = await screen.findByLabelText("Filtrer les formateur·rices");
    fireEvent.change(filter, { target: { value: "alpha" } });
    const fanny = screen.getByRole("checkbox", { name: "Fanny Exemple" });
    fanny.focus();
    fireEvent.click(fanny);
    expect(fanny).not.toBeChecked();
    expect(fanny).toBeInTheDocument();
    expect(fanny).toHaveFocus();
    expect(document.activeElement).not.toBe(document.body);
    fireEvent.change(filter, { target: { value: "alpha i" } });
    expect(screen.queryByRole("checkbox", { name: "Fanny Exemple" })).toBeNull();
  });

  it("la fiche : une erreur du serveur est dite, le bouton reste là", async () => {
    stub({ patch: 422 });
    renderPage("/academy/types/4");
    fireEvent.click(await screen.findByRole("button", { name: "Enregistrer" }));
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("Nom doit être rempli(e)");
  });

  it("supprimer : la confirmation annonce le prix, Annuler rend le focus, confirmer revient au catalogue", async () => {
    const calls = stub();
    const router = renderPage("/academy/types/4");
    const remove = await screen.findByRole("button", { name: "Supprimer" });
    fireEvent.click(remove);
    const title = await screen.findByRole("heading", { name: "Supprimer « Concevoir sa forêt comestible » ?" });
    await waitFor(() => expect(title).toHaveFocus());
    expect(screen.getByText(/2 sessions portent ce type/)).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Annuler" }));
    await waitFocus("button", { name: "Supprimer" });

    fireEvent.click(screen.getByRole("button", { name: "Supprimer" }));
    fireEvent.click(await screen.findByRole("button", { name: "Supprimer le type" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/types"));
    expect(calls.some((a) => a.method === "DELETE" && a.url === "/api/v1/academio/types/4")).toBe(true);
    expect(await screen.findByText("« Concevoir sa forêt comestible » est supprimé.")).toHaveAttribute("role", "status");
    await waitFocus("heading", { level: 1, name: "Academy" });
  });

  it("supprimer un type qui porte des dates Experience : refusé, et dit pourquoi", async () => {
    stub({ suppression: 409 });
    renderPage("/academy/types/4");
    fireEvent.click(await screen.findByRole("button", { name: "Supprimer" }));
    fireEvent.click(await screen.findByRole("button", { name: "Supprimer le type" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Ce type porte des dates Semisto Experience : supprime-les d'abord.");
  });

  it("sans la lentille : ni requête ni écran, l'accès est dit réservé", async () => {
    const calls = stub({ grants: [] });
    renderPage("/academy/types/4");
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
    expect(calls.some((a) => a.url.includes("/my/academy"))).toBe(false);
  });

  it("le serveur refuse (403) ou ne trouve pas le type (404)", async () => {
    stub({ statut: 403 });
    renderPage("/academy/types");
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
    cleanup();
    vi.unstubAllGlobals();
    stub({ statut: 404 });
    renderPage("/academy/types/99/workflow");
    expect(await screen.findByRole("heading", { name: "Type d'activité introuvable" })).toBeInTheDocument();
    await act(async () => {});
  });
});
