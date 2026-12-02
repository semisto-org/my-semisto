import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { PagePrix } from "../../api/academyPrix";
import { repondreSommaireVide } from "../../test/sommaireVide";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const PAGE: PagePrix = {
  id: 3,
  projet_id: 11,
  entete: {
    session: {
      projet_id: 11, nom: "Concevoir sa forêt comestible", parcours: { cle: "preparing", libelle: "En préparation" }, type: null,
      du: "2027-01-09", au: "2027-01-10", lieu: null, animateurs: [], annulee: false, jour_j: null,
    },
    onglets: [{ cle: "inscrits", libelle: "Inscrit·es", url: "/app/academy/sessions/3", compte: null, solde_cents: null }],
    reglages: "/app/academy/sessions/3/reglages",
  },
  base: { id: 40, libelle: "Adulte", prix_cents: 25000, acompte_cents: 5000 },
  tva: 21,
  libelle_defaut: "Participation",
  autres_tarifs: [
    { id: 41, libelle: "Enfant", prix_cents: 12050, acompte_cents: 0, quota: 4, suppression: null },
    { id: 42, libelle: "Bourse", prix_cents: 0, acompte_cents: 0, quota: null, suppression: "Utilisé par 2 inscriptions : impossible à supprimer." },
  ],
  packs: 1,
  packs_url: "/projects/11/training/edit#activity-packs",
  calcul_url: "/projects/11/training/edit#price-calculator",
};

type Ecriture = { methode: string; url: string; corps: unknown };

function stub({ page = PAGE, reponse = [{}, 200] as [unknown, number], apres = undefined as PagePrix | undefined } = {}) {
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
      if (url.includes("/my/academy/sessions/3/prix")) return ok({ academy_session_prix: page });
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return { ecritures };
}

function renderPage(entree = "/academy/sessions/3/prix") {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const region = (nom: string) => screen.getByRole("region", { name: nom });

describe("Academy, le prix d'une session", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("lit le prix de base, les autres tarifs et pourquoi l'un ne se supprime pas ; packs et calcul restent en v1", async () => {
    stub();
    renderPage();
    expect(await screen.findByRole("heading", { level: 2, name: "Prix" })).toBeInTheDocument();
    const fil = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(fil).getByRole("link", { name: "Réglages" })).toHaveAttribute("href", "/academy/sessions/3/reglages");
    expect(within(screen.getByRole("navigation", { name: "Pages de la session" })).getByRole("link", { name: "Réglages" })).toHaveAttribute("aria-current", "true");
    const prix = region("Prix");
    expect(within(prix).getByLabelText("Prix (€)")).toHaveValue("250");
    expect(within(prix).getByLabelText("Acompte (€)")).toHaveValue("50");
    expect(within(prix).getByLabelText("Taux de TVA (%)")).toHaveValue("21");
    expect(within(prix).getByRole("textbox", { name: "Intitulé sur le formulaire d'inscription" })).toHaveValue("Adulte");

    const enfant = screen.getByRole("listitem", { name: "Enfant" });
    expect(within(enfant).getByLabelText("Prix (€)")).toHaveValue("120,5");
    expect(within(enfant).getByLabelText("Acompte (€)")).toHaveValue("");
    expect(within(enfant).getByLabelText("Places max.")).toHaveValue("4");
    expect(within(enfant).getByRole("button", { name: "Supprimer" })).toBeInTheDocument();
    const bourse = screen.getByRole("listitem", { name: "Bourse" });
    expect(within(bourse).queryByRole("button", { name: "Supprimer" })).toBeNull();
    expect(within(bourse).getByText("Utilisé par 2 inscriptions : impossible à supprimer.")).toBeVisible();

    expect(screen.getByRole("link", { name: "Régler les packs" })).toHaveAttribute("href", "/projects/11/training/edit#activity-packs");
    expect(screen.getByRole("link", { name: "Calculer le prix depuis les coûts" })).toHaveAttribute("href", "/projects/11/training/edit#price-calculator");
    expect(document.body.textContent).not.toContain("—");
  });

  it("le prix part par PATCH /projects/:id/training, au bouton seulement, et se confirme près du bouton", async () => {
    const { ecritures } = stub();
    renderPage();
    const prix = await screen.findByRole("region", { name: "Prix" });
    fireEvent.change(within(prix).getByLabelText("Prix (€)"), { target: { value: "260,5" } });
    fireEvent.change(within(prix).getByLabelText("Acompte (€)"), { target: { value: "" } });
    expect(ecritures).toEqual([]);
    fireEvent.click(within(prix).getByRole("button", { name: "Enregistrer le prix" }));
    await waitFor(() =>
      expect(ecritures).toEqual([
        { methode: "PATCH", url: "/projects/11/training", corps: { price_euros: "260.5", deposit_euros: "", vat_rate: "21", price_label: "Adulte" } },
      ]),
    );
    expect(await within(prix).findByText("Activité mise à jour.")).toHaveAttribute("role", "status");
  });

  it("sans prix : pas d'ajout de tarif, l'intitulé propose celui par défaut", async () => {
    stub({ page: { ...PAGE, base: null, tva: null, autres_tarifs: [] } });
    renderPage();
    const prix = await screen.findByRole("region", { name: "Prix" });
    expect(within(prix).getByText("Pas encore de prix")).toBeInTheDocument();
    expect(within(prix).getByRole("textbox", { name: "Intitulé sur le formulaire d'inscription" })).toHaveAttribute("placeholder", "Participation");
    expect(screen.queryByRole("button", { name: "Ajouter un tarif" })).toBeNull();
  });

  it("ajouter un tarif : le formulaire se déplie, part par POST, se replie et rend le focus à son bouton", async () => {
    const { ecritures } = stub({ reponse: [{ participant_category: { recording_id: 43 } }, 201] });
    renderPage();
    const ajouter = await screen.findByRole("button", { name: "Ajouter un tarif" });
    expect(ajouter).toHaveAttribute("aria-expanded", "false");
    fireEvent.click(ajouter);
    expect(ajouter).toHaveAttribute("aria-expanded", "true");
    const form = document.getElementById("prix-nouveau")!;
    fireEvent.change(within(form).getByRole("textbox", { name: "Intitulé" }), { target: { value: "Étudiant·e" } });
    fireEvent.change(within(form).getByLabelText("Prix (€)"), { target: { value: "180" } });
    ajouter.focus();
    fireEvent.click(within(form).getByRole("button", { name: "Ajouter le tarif" }));
    await waitFor(() =>
      expect(ecritures).toEqual([
        { methode: "POST", url: "/participant_lists/3/participant_categories", corps: { label: "Étudiant·e", price_euros: "180", deposit_euros: "", quota: "" } },
      ]),
    );
    expect(await screen.findByText("Catégorie ajoutée.")).toBeInTheDocument();
    expect(document.getElementById("prix-nouveau")).toBeNull();
    expect(document.activeElement).toBe(ajouter);
  });

  it("corriger un tarif part par PATCH /participant_categories/:id", async () => {
    const { ecritures } = stub();
    renderPage();
    const enfant = await screen.findByRole("listitem", { name: "Enfant" });
    fireEvent.change(within(enfant).getByLabelText("Places max."), { target: { value: "" } });
    fireEvent.click(within(enfant).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() =>
      expect(ecritures).toEqual([{ methode: "PATCH", url: "/participant_categories/41", corps: { label: "Enfant", price_euros: "120.5", deposit_euros: "", quota: "" } }]),
    );
    expect(await within(enfant).findByText("Tarif mis à jour.")).toBeInTheDocument();
  });

  it("supprimer demande confirmation sur place ; Annuler rend le focus ; le refus du serveur se lit", async () => {
    const { ecritures } = stub({
      reponse: [{ error: { code: "tariff_not_removable", reason: "packs", count: 1, message: "Le tarif « Enfant » fait partie de 1 pack : retire-le du pack avant de le supprimer." } }, 422],
    });
    renderPage();
    const enfant = await screen.findByRole("listitem", { name: "Enfant" });
    const declencheur = within(enfant).getByRole("button", { name: "Supprimer" });
    fireEvent.click(declencheur);
    const question = await within(enfant).findByText("Supprimer le tarif « Enfant » ? Il ira dans la corbeille du projet.");
    await waitFor(() => expect(document.activeElement).toBe(question));
    fireEvent.click(within(enfant).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(document.activeElement).toBe(within(enfant).getByRole("button", { name: "Supprimer" })));
    expect(ecritures).toEqual([]);

    fireEvent.click(within(enfant).getByRole("button", { name: "Supprimer" }));
    fireEvent.click(await within(enfant).findByRole("button", { name: "Supprimer" }));
    await waitFor(() => expect(ecritures).toEqual([{ methode: "DELETE", url: "/participant_categories/41", corps: null }]));
    expect(await screen.findByRole("alert")).toHaveTextContent("Le tarif « Enfant » fait partie de 1 pack : retire-le du pack avant de le supprimer.");
  });

  it("une suppression réussie se confirme et le focus va au titre des autres tarifs", async () => {
    const message = "Tarif « Enfant » supprimé (il est dans la corbeille du projet).";
    stub({ reponse: [{ trashed: true, message }, 200], apres: { ...PAGE, autres_tarifs: PAGE.autres_tarifs.slice(1) } });
    renderPage();
    const enfant = await screen.findByRole("listitem", { name: "Enfant" });
    fireEvent.click(within(enfant).getByRole("button", { name: "Supprimer" }));
    const confirmer = await within(enfant).findByRole("button", { name: "Supprimer" });
    confirmer.focus();
    fireEvent.click(confirmer);
    expect(await screen.findByText(message)).toHaveAttribute("role", "status");
    await waitFor(() => expect(screen.queryByRole("listitem", { name: "Enfant" })).toBeNull());
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { level: 2, name: "Autres tarifs" })));
  });

  it("un montant qui n'est pas un nombre est refusé sur place : aria-invalid, erreur liée, focus, rien ne part ; corriger l'efface", async () => {
    const { ecritures } = stub();
    renderPage();
    const prix = await screen.findByRole("region", { name: "Prix" });
    const acompte = within(prix).getByLabelText("Acompte (€)");
    fireEvent.change(acompte, { target: { value: "50 euros" } });
    fireEvent.click(within(prix).getByRole("button", { name: "Enregistrer le prix" }));
    expect(acompte).toHaveAttribute("aria-invalid", "true");
    expect(acompte).toHaveAccessibleDescription(/Vide = paiement intégral.*Indique un montant en euros, par exemple 260,50\./);
    expect(document.activeElement).toBe(acompte);
    expect(ecritures).toEqual([]);
    fireEvent.change(acompte, { target: { value: "50" } });
    expect(acompte).not.toHaveAttribute("aria-invalid");
    expect(within(prix).queryByText("Indique un montant en euros, par exemple 260,50.")).toBeNull();
  });

  it("une TVA à 0 se lit 0 et part « 0 » ; vidée, elle part « 0 » aussi", async () => {
    const { ecritures } = stub({ page: { ...PAGE, tva: 0 } });
    renderPage();
    const prix = await screen.findByRole("region", { name: "Prix" });
    const tva = within(prix).getByLabelText("Taux de TVA (%)");
    expect(tva).toHaveValue("0");
    fireEvent.change(tva, { target: { value: "" } });
    fireEvent.click(within(prix).getByRole("button", { name: "Enregistrer le prix" }));
    await waitFor(() => expect(ecritures).toEqual([{ methode: "PATCH", url: "/projects/11/training", corps: { price_euros: "250", deposit_euros: "50", vat_rate: "0", price_label: "Adulte" } }]));
  });

  it("un tarif : la virgule devient un point, l'intitulé vide et un quota non entier sont refusés sur place", async () => {
    const { ecritures } = stub();
    renderPage();
    const enfant = await screen.findByRole("form", { name: "Tarif Enfant" });
    const intitule = within(enfant).getByLabelText("Intitulé");
    fireEvent.change(intitule, { target: { value: " " } });
    fireEvent.change(within(enfant).getByLabelText("Places max."), { target: { value: "2,5" } });
    fireEvent.click(within(enfant).getByRole("button", { name: "Enregistrer" }));
    expect(intitule).toHaveAttribute("aria-invalid", "true");
    expect(within(enfant).getByLabelText("Places max.")).toHaveAttribute("aria-invalid", "true");
    expect(document.activeElement).toBe(intitule);
    expect(ecritures).toEqual([]);
    fireEvent.change(intitule, { target: { value: "Enfant" } });
    fireEvent.change(within(enfant).getByLabelText("Places max."), { target: { value: "3" } });
    fireEvent.change(within(enfant).getByLabelText("Acompte (€)"), { target: { value: "30,5" } });
    fireEvent.click(within(enfant).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() =>
      expect(ecritures).toEqual([{ methode: "PATCH", url: "/participant_categories/41", corps: { label: "Enfant", price_euros: "120.5", deposit_euros: "30.5", quota: "3" } }]),
    );
  });
});
