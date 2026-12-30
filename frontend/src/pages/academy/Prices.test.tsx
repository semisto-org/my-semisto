import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { PricePage } from "../../api/academyPrice";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const PAGE: PricePage = {
  id: 3,
  projet_id: 11,
  entete: {
    session: {
      projet_id: 11, nom: "Concevoir sa forêt comestible", parcours: { cle: "preparing", libelle: "En préparation" }, type: null,
      du: "2027-01-09", au: "2027-01-10", lieu: null, animateurs: [], annulee: false, jour_j: null,
    },
    onglets: [{ cle: "inscrits", libelle: "Inscrit·es", url: "/app/academy/sessions/3", compte: null, solde_cents: null }],
    reglages: "/app/academy/sessions/3/settings",
  },
  base: { id: 40, libelle: "Adulte", prix_cents: 25000, acompte_cents: 5000 },
  tva: 21,
  etalement: false,
  libelle_defaut: "Participation",
  autres_tarifs: [
    { id: 41, libelle: "Enfant", prix_cents: 12050, acompte_cents: 0, quota: 4, suppression: null },
    { id: 42, libelle: "Bourse", prix_cents: 0, acompte_cents: 0, quota: null, suppression: "Utilisé par 2 inscriptions : impossible à supprimer." },
  ],
  tarifs_pack: [
    { categorie_id: 140, libelle: "Adulte", prix_cents: 25000 },
    { categorie_id: 141, libelle: "Enfant", prix_cents: 12050 },
    { categorie_id: 142, libelle: "Bourse", prix_cents: 0 },
  ],
  packs: [
    {
      id: 50, nom: "Famille", prix_cents: 55000, acompte_cents: 10000, economie_cents: 7100, au_lieu_de_cents: 62100, places: 4,
      composition: [{ categorie_id: 140, libelle: "Adulte", quantite: 2 }, { categorie_id: 141, libelle: "Enfant", quantite: 1 }],
      ventes: 1, recette_cents: 55000, selections: [{ id: 70, nom: "Jeanne EXEMPLE" }],
    },
  ],
  participants: [{ id: 80, nom: "Jeanne EXEMPLE" }, { id: 81, nom: "Noé EXEMPLE" }],
  calcul: {
    estimation: {
      lines: [
        { kind: "trainer", label: "Animation", per: "session", quantity: "2", unit_cents: 40000 },
        { kind: "meals", label: "Repas", per: "participant", quantity: "2", unit_cents: 1500 },
      ],
      participants: 10,
      margin_percent: 20,
      source: "session",
      vat_rate: 21,
      price_incl_vat_cents: 16500,
    },
    source: "Calcul enregistré pour cette session.",
    repartir: true,
    taux_pot_commun: 15,
    genres: { trainer: { libelle: "Animation", unite: "jours" }, meals: { libelle: "Repas", unite: "repas" }, other: { libelle: "Autre coût", unite: "×" } },
  },
};

type Writing = { methode: string; url: string; corps: unknown };

function stub({ page = PAGE, reponse: answer = [{}, 200] as [unknown, number], apres: after = undefined as PricePage | undefined } = {}) {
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
      if (url.includes("/my/academy/sessions/3/pricing")) return ok({ academy_session_prix: page });
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return { writings };
}

function renderPage(entry = "/academy/sessions/3/pricing") {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const region = (name: string) => screen.getByRole("region", { name: name });

describe("Academy, le prix d'une session", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("lit le prix de base, les autres tarifs et pourquoi l'un ne se supprime pas", async () => {
    stub();
    renderPage();
    expect(await screen.findByRole("heading", { level: 2, name: "Prix" })).toBeInTheDocument();
    const thread = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(thread).getByRole("link", { name: "Réglages" })).toHaveAttribute("href", "/academy/sessions/3/settings");
    expect(within(screen.getByRole("navigation", { name: "Pages de la session" })).getByRole("link", { name: "Réglages" })).toHaveAttribute("aria-current", "true");
    const price = region("Prix");
    expect(within(price).getByLabelText("Prix (€)")).toHaveValue("250");
    expect(within(price).getByLabelText("Acompte (€)")).toHaveValue("50");
    expect(within(price).getByLabelText("Taux de TVA (%)")).toHaveValue("21");
    expect(within(price).getByRole("textbox", { name: "Intitulé sur le formulaire d'inscription" })).toHaveValue("Adulte");

    const child = screen.getByRole("listitem", { name: "Enfant" });
    expect(within(child).getByLabelText("Prix (€)")).toHaveValue("120,5");
    expect(within(child).getByLabelText("Acompte (€)")).toHaveValue("");
    expect(within(child).getByLabelText("Places max.")).toHaveValue("4");
    expect(within(child).getByRole("button", { name: "Supprimer" })).toBeInTheDocument();
    const purse = screen.getByRole("listitem", { name: "Bourse" });
    expect(within(purse).queryByRole("button", { name: "Supprimer" })).toBeNull();
    expect(within(purse).getByText("Utilisé par 2 inscriptions : impossible à supprimer.")).toBeVisible();

  });

  it("le prix part par PATCH /projects/:id/training, au bouton seulement, et se confirme près du bouton", async () => {
    const { writings } = stub();
    renderPage();
    const price = await screen.findByRole("region", { name: "Prix" });
    fireEvent.change(within(price).getByLabelText("Prix (€)"), { target: { value: "260,5" } });
    fireEvent.change(within(price).getByLabelText("Acompte (€)"), { target: { value: "" } });
    expect(writings).toEqual([]);
    fireEvent.click(within(price).getByRole("button", { name: "Enregistrer le prix" }));
    await waitFor(() =>
      expect(writings).toEqual([
        { methode: "PATCH", url: "/projects/11/training", corps: { price_euros: "260.5", deposit_euros: "", vat_rate: "21", price_label: "Adulte", installments_allowed: false } },
      ]),
    );
    expect(await within(price).findByText("Activité mise à jour.")).toHaveAttribute("role", "status");
  });

  it("sans prix : pas d'ajout de tarif, l'intitulé propose celui par défaut", async () => {
    stub({ page: { ...PAGE, base: null, tva: null, autres_tarifs: [] } });
    renderPage();
    const price = await screen.findByRole("region", { name: "Prix" });
    expect(within(price).getByText("Pas encore de prix")).toBeInTheDocument();
    expect(within(price).getByRole("textbox", { name: "Intitulé sur le formulaire d'inscription" })).toHaveAttribute("placeholder", "Participation");
    expect(screen.queryByRole("button", { name: "Ajouter un tarif" })).toBeNull();
  });

  it("ajouter un tarif : le formulaire se déplie, part par POST, se replie et rend le focus à son bouton", async () => {
    const { writings } = stub({ reponse: [{ participant_category: { recording_id: 43 } }, 201] });
    renderPage();
    const add = await screen.findByRole("button", { name: "Ajouter un tarif" });
    expect(add).toHaveAttribute("aria-expanded", "false");
    fireEvent.click(add);
    expect(add).toHaveAttribute("aria-expanded", "true");
    const form = document.getElementById("prix-nouveau")!;
    fireEvent.change(within(form).getByRole("textbox", { name: "Intitulé" }), { target: { value: "Étudiant·e" } });
    fireEvent.change(within(form).getByLabelText("Prix (€)"), { target: { value: "180" } });
    add.focus();
    fireEvent.click(within(form).getByRole("button", { name: "Ajouter le tarif" }));
    await waitFor(() =>
      expect(writings).toEqual([
        { methode: "POST", url: "/participant_lists/3/participant_categories", corps: { label: "Étudiant·e", price_euros: "180", deposit_euros: "", quota: "" } },
      ]),
    );
    expect(await screen.findByText("Catégorie ajoutée.")).toBeInTheDocument();
    expect(document.getElementById("prix-nouveau")).toBeNull();
    expect(document.activeElement).toBe(add);
  });

  it("corriger un tarif part par PATCH /participant_categories/:id", async () => {
    const { writings } = stub();
    renderPage();
    const child = await screen.findByRole("listitem", { name: "Enfant" });
    fireEvent.change(within(child).getByLabelText("Places max."), { target: { value: "" } });
    fireEvent.click(within(child).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() =>
      expect(writings).toEqual([{ methode: "PATCH", url: "/participant_categories/41", corps: { label: "Enfant", price_euros: "120.5", deposit_euros: "", quota: "" } }]),
    );
    expect(await within(child).findByText("Tarif mis à jour.")).toBeInTheDocument();
  });

  it("supprimer demande confirmation sur place ; Annuler rend le focus ; le refus du serveur se lit", async () => {
    const { writings } = stub({
      reponse: [{ error: { code: "tariff_not_removable", reason: "packs", count: 1, message: "Le tarif « Enfant » fait partie de 1 pack : retire-le du pack avant de le supprimer." } }, 422],
    });
    renderPage();
    const child = await screen.findByRole("listitem", { name: "Enfant" });
    const trigger = within(child).getByRole("button", { name: "Supprimer" });
    fireEvent.click(trigger);
    const question = await within(child).findByText("Supprimer le tarif « Enfant » ? Il ira dans la corbeille du projet.");
    await waitFor(() => expect(document.activeElement).toBe(question));
    fireEvent.click(within(child).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(document.activeElement).toBe(within(child).getByRole("button", { name: "Supprimer" })));
    expect(writings).toEqual([]);

    fireEvent.click(within(child).getByRole("button", { name: "Supprimer" }));
    fireEvent.click(await within(child).findByRole("button", { name: "Supprimer" }));
    await waitFor(() => expect(writings).toEqual([{ methode: "DELETE", url: "/participant_categories/41", corps: null }]));
    expect(await screen.findByRole("alert")).toHaveTextContent("Le tarif « Enfant » fait partie de 1 pack : retire-le du pack avant de le supprimer.");
  });

  it("une suppression réussie se confirme et le focus va au titre des autres tarifs", async () => {
    const message = "Tarif « Enfant » supprimé (il est dans la corbeille du projet).";
    stub({ reponse: [{ trashed: true, message }, 200], apres: { ...PAGE, autres_tarifs: PAGE.autres_tarifs.slice(1) } });
    renderPage();
    const child = await screen.findByRole("listitem", { name: "Enfant" });
    fireEvent.click(within(child).getByRole("button", { name: "Supprimer" }));
    const confirm = await within(child).findByRole("button", { name: "Supprimer" });
    confirm.focus();
    fireEvent.click(confirm);
    expect(await screen.findByText(message)).toHaveAttribute("role", "status");
    await waitFor(() => expect(screen.queryByRole("listitem", { name: "Enfant" })).toBeNull());
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { level: 2, name: "Autres tarifs" })));
  });

  it("les packs : prix, acompte, économie, composition, ventes et sélections se lisent", async () => {
    stub();
    renderPage();
    const family = await screen.findByRole("listitem", { name: "Famille" });
    const text = (family.textContent ?? "").replace(/\s/g, " ");
    for (const expected of ["550 €", "· acompte 100 €", "Économie de 71 €", "2 × Adulte · 1 × Enfant", "1 sélection · 550 €"]) expect(text).toContain(expected);
    expect(within(family).getByRole("button", { name: "Retirer la sélection de Jeanne EXEMPLE" })).toBeInTheDocument();
  });

  it("un seul tarif : la composition se dit en personnes, au lieu du total ; aucun pack : on le dit", async () => {
    const single = { ...PAGE, tarifs_pack: [PAGE.tarifs_pack[0]!], packs: [{ ...PAGE.packs[0]!, composition: [{ categorie_id: 140, libelle: "Adulte", quantite: 2 }], places: 2, au_lieu_de_cents: 50000 }] };
    stub({ page: single });
    renderPage();
    const family = await screen.findByRole("listitem", { name: "Famille" });
    expect((family.textContent ?? "").replace(/\s/g, " ")).toContain("2 personnes · au lieu de 500 €");
    cleanup();
    stub({ page: { ...PAGE, packs: [] } });
    renderPage();
    expect(await screen.findByText("Aucun pack sur cette formation.")).toBeInTheDocument();
  });

  it("nouveau pack : le nombre de personnes au prix de base, par POST, puis le focus revient au bouton", async () => {
    const { writings } = stub({ reponse: [{ training_pack: { recording_id: 51 } }, 201] });
    renderPage();
    const fresh = await screen.findByRole("button", { name: "Nouveau pack" });
    fireEvent.click(fresh);
    const form = document.getElementById("pack-nouveau")!;
    expect(within(form).getByLabelText("Nombre de personnes")).toHaveValue("2");
    fireEvent.change(within(form).getByRole("textbox", { name: "Nom du pack" }), { target: { value: "Duo" } });
    fireEvent.change(within(form).getByLabelText("Prix groupé (€)"), { target: { value: "450" } });
    fresh.focus();
    fireEvent.click(within(form).getByRole("button", { name: "Créer le pack" }));
    await waitFor(() =>
      expect(writings).toEqual([
        { methode: "POST", url: "/participant_lists/3/training_packs", corps: { name: "Duo", price_euros: "450", deposit_euros: "", items: { "140": 2 } } },
      ]),
    );
    expect(await screen.findByText("Pack d'inscription créé.")).toHaveAttribute("role", "status");
    expect(document.getElementById("pack-nouveau")).toBeNull();
    expect(document.activeElement).toBe(fresh);
  });

  it("pack : un prix à virgule part avec un point ; une saisie invalide est refusée, signalée et reçoit le focus", async () => {
    const { writings } = stub({ reponse: [{ training_pack: { recording_id: 51 } }, 201] });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Nouveau pack" }));
    const form = document.getElementById("pack-nouveau")!;
    fireEvent.change(within(form).getByRole("textbox", { name: "Nom du pack" }), { target: { value: "Duo" } });
    const price = within(form).getByLabelText("Prix groupé (€)");
    expect(price).not.toHaveAttribute("type", "number");
    fireEvent.change(price, { target: { value: "45O" } });
    fireEvent.change(within(form).getByLabelText("Nombre de personnes"), { target: { value: "0" } });
    fireEvent.click(within(form).getByRole("button", { name: "Créer le pack" }));
    await waitFor(() => expect(document.activeElement).toBe(price));
    expect(price).toHaveAttribute("aria-invalid", "true");
    expect(price).toHaveAccessibleDescription(/Indique un montant en euros/);
    expect(within(form).getByLabelText("Nombre de personnes")).toHaveAccessibleDescription(/au moins 1/);
    expect(writings).toEqual([]);

    fireEvent.change(price, { target: { value: "450,5" } });
    expect(price).not.toHaveAttribute("aria-invalid");
    fireEvent.change(within(form).getByLabelText("Nombre de personnes"), { target: { value: "2" } });
    fireEvent.click(within(form).getByRole("button", { name: "Créer le pack" }));
    await waitFor(() => expect(writings).toEqual([{ methode: "POST", url: "/participant_lists/3/training_packs", corps: { name: "Duo", price_euros: "450.5", deposit_euros: "", items: { "140": 2 } } }]));
  });

  it("modifier un pack : une quantité par tarif, par PATCH", async () => {
    const { writings } = stub();
    renderPage();
    const family = await screen.findByRole("listitem", { name: "Famille" });
    fireEvent.click(within(family).getByRole("button", { name: "Modifier le pack" }));
    const rates = within(family).getByRole("group", { name: "Tarifs inclus" });
    expect(within(rates).getByLabelText(/^Adulte · 250/)).toHaveValue("2");
    fireEvent.change(within(rates).getByLabelText(/^Enfant · 120,50/), { target: { value: "2" } });
    fireEvent.click(within(family).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() =>
      expect(writings).toEqual([
        { methode: "PATCH", url: "/participant_lists/3/training_packs/50", corps: { name: "Famille", price_euros: "550", deposit_euros: "100", items: { "140": 2, "141": 2, "142": 0 } } },
      ]),
    );
    expect(await within(family).findByText("Pack d'inscription mis à jour.")).toBeInTheDocument();
  });

  it("une sélection s'ajoute au bouton, jamais au choix ; elle se retire après confirmation", async () => {
    const { writings } = stub();
    renderPage();
    const family = await screen.findByRole("listitem", { name: "Famille" });
    fireEvent.change(within(family).getByRole("combobox", { name: "Participant" }), { target: { value: "81" } });
    expect(writings).toEqual([]);
    fireEvent.click(within(family).getByRole("button", { name: "Ajouter au participant" }));
    await waitFor(() => expect(writings).toEqual([{ methode: "POST", url: "/participant_lists/3/training_packs/50/selections", corps: { participant_id: 81 } }]));
    expect(await within(family).findByText("Pack ajouté au participant.")).toBeInTheDocument();

    fireEvent.click(within(family).getByRole("button", { name: "Retirer la sélection de Jeanne EXEMPLE" }));
    const question = await within(family).findByText("Retirer ce pack de ce participant ?");
    await waitFor(() => expect(document.activeElement).toBe(question));
    fireEvent.click(within(family).getByRole("button", { name: "Retirer" }));
    await waitFor(() => expect(writings.at(-1)).toEqual({ methode: "DELETE", url: "/participant_lists/3/training_packs/50/selections/70", corps: null }));
    expect(await within(family).findByText("Sélection de pack retirée.")).toBeInTheDocument();
  });

  it("supprimer un pack : confirmation, Annuler rend le focus, puis DELETE et focus au titre des packs", async () => {
    const { writings } = stub({ apres: { ...PAGE, packs: [] } });
    renderPage();
    const family = await screen.findByRole("listitem", { name: "Famille" });
    fireEvent.click(within(family).getByRole("button", { name: "Supprimer" }));
    const question = await within(family).findByText("Supprimer ce pack d'inscription ?");
    await waitFor(() => expect(document.activeElement).toBe(question));
    fireEvent.click(within(family).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(document.activeElement).toBe(within(family).getByRole("button", { name: "Supprimer" })));

    fireEvent.click(within(family).getByRole("button", { name: "Supprimer" }));
    const confirm = await within(family).findByRole("button", { name: "Supprimer" });
    confirm.focus();
    fireEvent.click(confirm);
    await waitFor(() => expect(writings).toEqual([{ methode: "DELETE", url: "/participant_lists/3/training_packs/50", corps: null }]));
    expect(await screen.findByText("Pack d'inscription supprimé.")).toHaveAttribute("role", "status");
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { level: 2, name: "Packs d'inscription" })));
  });

  it("un montant qui n'est pas un nombre est refusé sur place : aria-invalid, erreur liée, focus, rien ne part ; corriger l'efface", async () => {
    const { writings } = stub();
    renderPage();
    const price = await screen.findByRole("region", { name: "Prix" });
    const deposit = within(price).getByLabelText("Acompte (€)");
    fireEvent.change(deposit, { target: { value: "50 euros" } });
    fireEvent.click(within(price).getByRole("button", { name: "Enregistrer le prix" }));
    expect(deposit).toHaveAttribute("aria-invalid", "true");
    expect(deposit).toHaveAccessibleDescription(/Vide = paiement intégral.*Indique un montant en euros, par exemple 260,50\./);
    expect(document.activeElement).toBe(deposit);
    expect(writings).toEqual([]);
    fireEvent.change(deposit, { target: { value: "50" } });
    expect(deposit).not.toHaveAttribute("aria-invalid");
    expect(within(price).queryByText("Indique un montant en euros, par exemple 260,50.")).toBeNull();
  });

  it("une TVA à 0 se lit 0 et part « 0 » ; vidée, elle part « 0 » aussi", async () => {
    const { writings } = stub({ page: { ...PAGE, tva: 0 } });
    renderPage();
    const price = await screen.findByRole("region", { name: "Prix" });
    const vat = within(price).getByLabelText("Taux de TVA (%)");
    expect(vat).toHaveValue("0");
    fireEvent.change(vat, { target: { value: "" } });
    fireEvent.click(within(price).getByRole("button", { name: "Enregistrer le prix" }));
    await waitFor(() => expect(writings).toEqual([{ methode: "PATCH", url: "/projects/11/training", corps: { price_euros: "250", deposit_euros: "50", vat_rate: "0", price_label: "Adulte", installments_allowed: false } }]));
  });

  it("un tarif : la virgule devient un point, l'intitulé vide et un quota non entier sont refusés sur place", async () => {
    const { writings } = stub();
    renderPage();
    const child = await screen.findByRole("form", { name: "Tarif Enfant" });
    const title = within(child).getByLabelText("Intitulé");
    fireEvent.change(title, { target: { value: " " } });
    fireEvent.change(within(child).getByLabelText("Places max."), { target: { value: "2,5" } });
    fireEvent.click(within(child).getByRole("button", { name: "Enregistrer" }));
    expect(title).toHaveAttribute("aria-invalid", "true");
    expect(within(child).getByLabelText("Places max.")).toHaveAttribute("aria-invalid", "true");
    expect(document.activeElement).toBe(title);
    expect(writings).toEqual([]);
    fireEvent.change(title, { target: { value: "Enfant" } });
    fireEvent.change(within(child).getByLabelText("Places max."), { target: { value: "3" } });
    fireEvent.change(within(child).getByLabelText("Acompte (€)"), { target: { value: "30,5" } });
    fireEvent.click(within(child).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() =>
      expect(writings).toEqual([{ methode: "PATCH", url: "/participant_categories/41", corps: { label: "Enfant", price_euros: "120.5", deposit_euros: "30.5", quota: "3" } }]),
    );
  });

  const calculation = () => region("Calcul du prix");
  const text = (el: HTMLElement) => (el.textContent ?? "").replace(/\s/g, " ");

  it("le calcul : les coûts se lisent en français et le prix conseillé se recalcule en tapant, sans rien envoyer", async () => {
    const { writings } = stub();
    renderPage();
    await screen.findByRole("heading", { level: 2, name: "Calcul du prix" });
    const block = calculation();
    const session = within(block).getByRole("group", { name: "Coûts de la session" });
    expect(within(session).getByRole("textbox", { name: "Poste" })).toHaveValue("Animation");
    expect(within(session).getByRole("textbox", { name: "Quantité, Animation" })).toHaveValue("2");
    expect(within(session).getByRole("textbox", { name: "Montant unitaire HTVA (€), Animation" })).toHaveValue("400,00");
    expect(within(block).getByLabelText("Marge visée (%)")).toHaveValue("20");
    for (const expected of ["Calcul enregistré pour cette session.", "Prix conseillé165,00 €TVAC", "8 inscrit·es", "Dont pot commun (15 %)", "39,54 €", "19,3 %"]) expect(text(block)).toContain(expected);
    for (const field of within(block).getAllByRole("textbox")) expect(field).not.toHaveAttribute("type", "number");

    fireEvent.change(within(session).getByRole("textbox", { name: "Montant unitaire HTVA (€), Animation" }), { target: { value: "500,5" } });
    expect(text(block)).toContain("1 001,00 €");
    fireEvent.change(within(block).getByLabelText("Participant·es visé·es"), { target: { value: "20" } });
    expect(text(block)).toContain("20 inscrit·es");
    expect(writings).toEqual([]);
  });

  it("le calcul s'enregistre à son bouton, montants avec un point ; une saisie invalide est refusée et reçoit le focus", async () => {
    const { writings } = stub();
    renderPage();
    await screen.findByRole("heading", { level: 2, name: "Calcul du prix" });
    const block = calculation();
    const amount = within(within(block).getByRole("group", { name: "Coûts de la session" })).getByRole("textbox", { name: "Montant unitaire HTVA (€), Animation" });
    fireEvent.change(amount, { target: { value: "4OO" } });
    fireEvent.change(within(block).getByLabelText("Marge visée (%)"), { target: { value: "120" } });
    fireEvent.click(within(block).getByRole("button", { name: "Enregistrer le calcul" }));
    await waitFor(() => expect(document.activeElement).toBe(amount));
    expect(amount).toHaveAttribute("aria-invalid", "true");
    expect(amount).toHaveAccessibleDescription(/Indique un montant en euros/);
    expect(within(block).getByLabelText("Marge visée (%)")).toHaveAccessibleDescription(/de 0 à 95/);
    expect(writings).toEqual([]);

    fireEvent.change(amount, { target: { value: "400,5" } });
    expect(amount).not.toHaveAttribute("aria-invalid");
    fireEvent.change(within(block).getByLabelText("Marge visée (%)"), { target: { value: "22,5" } });
    fireEvent.change(within(block).getByLabelText("Prix pratiqué TVAC (€)"), { target: { value: "170" } });
    fireEvent.click(within(block).getByRole("button", { name: "Enregistrer le calcul" }));
    await waitFor(() =>
      expect(writings).toEqual([
        {
          methode: "PATCH",
          url: "/projects/11/training/price_estimate",
          corps: {
            participants: "10",
            margin_percent: "22.5",
            practiced_price_euros: "170",
            lines: [
              { kind: "trainer", per: "session", label: "Animation", quantity: "2", unit_euros: "400.5" },
              { kind: "meals", per: "participant", label: "Repas", quantity: "2", unit_euros: "15.00" },
            ],
          },
        },
      ]),
    );
    expect(await within(block).findByText("Calcul du prix enregistré.")).toHaveAttribute("role", "status");
  });

  it("Appliquer ce prix enregistre le calcul puis l'applique, et dit le nouveau prix", async () => {
    const { writings } = stub({ reponse: [{ applied: { price_cents: 16500, vat_rate: 21 } }, 200] });
    renderPage();
    await screen.findByRole("heading", { level: 2, name: "Calcul du prix" });
    fireEvent.click(within(calculation()).getByRole("button", { name: "Appliquer ce prix" }));
    await waitFor(() => expect(writings.map((e) => `${e.methode} ${e.url}`)).toEqual(["PATCH /projects/11/training/price_estimate", "POST /projects/11/training/price_estimate/apply"]));
    const message = await within(calculation()).findByText(/^Prix de la session mis à 165/);
    expect(message).toHaveAttribute("role", "status");
  });

  it("après « Appliquer ce prix », le bloc Prix montre le prix appliqué et « Enregistrer le prix » ne le défait pas", async () => {
    const after = { ...PAGE, base: { ...PAGE.base!, prix_cents: 16500 } };
    const { writings } = stub({ reponse: [{ applied: { price_cents: 16500, vat_rate: 21 } }, 200], apres: after });
    renderPage();
    await screen.findByRole("heading", { level: 2, name: "Calcul du prix" });
    expect(within(region("Prix")).getByLabelText("Prix (€)")).toHaveValue("250");
    fireEvent.click(within(calculation()).getByRole("button", { name: "Appliquer ce prix" }));
    await waitFor(() => expect(within(region("Prix")).getByLabelText("Prix (€)")).toHaveValue("165"));
    fireEvent.click(within(region("Prix")).getByRole("button", { name: "Enregistrer le prix" }));
    await waitFor(() => expect(writings.at(-1)?.url).toBe("/projects/11/training"));
    expect((writings.at(-1)?.corps as { price_euros: string }).price_euros).toBe("165");
  });

  it("le prix conseillé recalculé s'annonce après une pause, dans une région discrète ; un coût unitaire prend 4 décimales", async () => {
    const { writings } = stub();
    renderPage();
    await screen.findByRole("heading", { level: 2, name: "Calcul du prix" });
    const block = calculation();
    const status = within(block).getAllByRole("status").find((n) => n.classList.contains("sr-only"))!;
    expect(status).toHaveTextContent(/^$/);
    expect(within(block).getByRole("complementary")).not.toHaveAttribute("aria-live");
    fireEvent.change(within(block).getByLabelText("Participant·es visé·es"), { target: { value: "8" } });
    await waitFor(() => expect(status).toHaveTextContent(/^Prix conseillé : 195,00\s€ TVAC\.$/), { timeout: 2000 });
    fireEvent.change(within(block).getByLabelText("Participant·es visé·es"), { target: { value: "" } });
    await waitFor(() => expect(status).toHaveTextContent("Pas encore de prix."), { timeout: 2000 });

    fireEvent.change(within(block).getByLabelText("Participant·es visé·es"), { target: { value: "10" } });
    fireEvent.change(within(block).getByRole("textbox", { name: "Montant unitaire HTVA (€), Repas" }), { target: { value: "0,4269" } });
    fireEvent.click(within(block).getByRole("button", { name: "Enregistrer le calcul" }));
    await waitFor(() => expect((writings[0]?.corps as { lines: { unit_euros: string }[] }).lines[1]?.unit_euros).toBe("0.4269"));
  });

  it("Appliquer sans prix calculable : le refus du serveur se lit près du bouton", async () => {
    stub({ reponse: [{ error: { code: "price_estimate_incomplete" } }, 422] });
    renderPage();
    await screen.findByRole("heading", { level: 2, name: "Calcul du prix" });
    fireEvent.click(within(calculation()).getByRole("button", { name: "Appliquer ce prix" }));
    expect(await within(calculation()).findByRole("alert")).toHaveTextContent("Le calcul ne donne pas encore de prix");
  });

  it("une ligne s'ajoute et se retire, le focus suit ; un autre coût sans poste est refusé", async () => {
    const { writings } = stub();
    renderPage();
    await screen.findByRole("heading", { level: 2, name: "Calcul du prix" });
    const group = within(calculation()).getByRole("group", { name: "Coûts par participant·e" });
    fireEvent.click(within(group).getByRole("button", { name: "Ajouter un coût par participant·e" }));
    const lineItems = within(group).getAllByRole("textbox", { name: "Poste" });
    await waitFor(() => expect(document.activeElement).toBe(lineItems[1]));
    fireEvent.click(within(calculation()).getByRole("button", { name: "Enregistrer le calcul" }));
    await waitFor(() => expect(lineItems[1]).toHaveAttribute("aria-invalid", "true"));
    expect(document.activeElement).toBe(lineItems[1]);
    expect(writings).toEqual([]);
    fireEvent.click(within(group).getByRole("button", { name: "Retirer la ligne Autre coût" }));
    await waitFor(() => expect(document.activeElement).toBe(lineItems[0]));
    fireEvent.click(within(group).getByRole("button", { name: "Retirer la ligne Repas" }));
    await waitFor(() => expect(document.activeElement).toBe(within(group).getByRole("button", { name: "Ajouter un coût par participant·e" })));
    expect(within(group).queryAllByRole("textbox", { name: "Poste" })).toEqual([]);
  });

  it("repartir du modèle demande confirmation, puis DELETE", async () => {
    const { writings } = stub();
    renderPage();
    await screen.findByRole("heading", { level: 2, name: "Calcul du prix" });
    fireEvent.click(within(calculation()).getByRole("button", { name: "Repartir du modèle du type" }));
    const question = await within(calculation()).findByText(/repartir du modèle de coûts du type \?/);
    await waitFor(() => expect(document.activeElement).toBe(question));
    fireEvent.click(within(calculation()).getByRole("button", { name: "Repartir du modèle" }));
    await waitFor(() => expect(writings).toEqual([{ methode: "DELETE", url: "/projects/11/training/price_estimate", corps: null }]));
    expect(await within(calculation()).findByText("Le calcul repart du modèle de coûts du type.")).toBeInTheDocument();
  });
});
