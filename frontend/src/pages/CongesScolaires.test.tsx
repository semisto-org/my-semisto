import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import type { CongesScolaires } from "../api/congesScolaires";
import { repondreSommaireVide } from "../test/sommaireVide";

const me = (role: string) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role, default: true }, { id: 2, name: "Autre hub", role: "admin", default: false }],
    grants: [],
  },
});

const BASE: CongesScolaires = {
  a_venir: [
    { id: 10, du: "2026-12-21", au: "2027-01-03", libelle: "Vacances d'hiver", jours: 14, jours_libelle: "14 jours" },
    { id: 20, du: "2027-02-15", au: "2027-02-15", libelle: null, jours: 1, jours_libelle: "1 jour" },
  ],
  passees: [{ id: 30, du: "2026-10-19", au: "2026-10-30", libelle: "Toussaint", jours: 12, jours_libelle: "12 jours" }],
  resume: "3 périodes · 27 jours",
  liens: { parametres: "/hub_settings" },
};

type Appel = { url: string; method: string; body?: unknown };

function stub({ role = "admin", etat = structuredClone(BASE), reponses = {} as Record<string, [unknown, number, ((e: CongesScolaires) => void)?]> } = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      appels.push({ url, method, body: init?.body ? JSON.parse(String(init.body)) : undefined });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(role));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const r = reponses[`${method} ${url}`];
      if (r) {
        if (r[1] < 300) r[2]?.(etat);
        return ok(r[0], r[1]);
      }
      if (url === "/api/v1/hub_settings/school_holidays") return ok({ conges_scolaires: etat });
      return ok({});
    }),
  );
  return appels;
}

function renderPage() {
  const router = createMemoryRouter(routes, { initialEntries: ["/conges-scolaires"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const annonce = () => screen.getAllByRole("status").find((n) => n.className.includes("empty:sr-only"))!;

describe("Congés scolaires du hub", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("les périodes à venir, le résumé, les passées repliées, le lien vers les Paramètres du hub", async () => {
    stub();
    renderPage();
    const aVenir = await screen.findByRole("region", { name: "À venir" });
    expect(screen.getByRole("heading", { level: 1, name: "Congés scolaires" })).toBeInTheDocument();
    expect(screen.getByText(/^Les vacances et congés scolaires du hub\. Ils s'affichent sur le calendrier/)).toBeInTheDocument();
    expect(within(screen.getByRole("navigation", { name: "Fil d'Ariane" })).getByRole("link", { name: "Paramètres du hub" })).toHaveAttribute("href", "/hub_settings");
    expect(within(aVenir).getByText("3 périodes · 27 jours")).toBeInTheDocument();
    const lignes = within(aVenir).getAllByRole("listitem");
    expect(lignes[0]).toHaveTextContent("21 déc. – 3 janv. 2027");
    expect(lignes[0]).toHaveTextContent("Vacances d'hiver");
    expect(lignes[0]).toHaveTextContent("14 jours");
    expect(lignes[1]).toHaveTextContent("15 févr. 2027");
    expect(within(lignes[1]!).getByRole("button", { name: "Supprimer 15 févr. 2027" })).toBeInTheDocument();
    expect(screen.getByText("Voir la période passée")).toBeInTheDocument();
  });

  it("poser une période : Du est requis, la fin ne précède pas le début, l'ajout s'annonce et vide le formulaire", async () => {
    const appels = stub({
      reponses: {
        "POST /api/v1/hub_settings/school_holidays": [{ created_count: 6 }, 201, (e) => e.a_venir.push({ id: 40, du: "2027-04-05", au: "2027-04-10", libelle: "Printemps", jours: 6, jours_libelle: "6 jours" })],
      },
    });
    renderPage();
    const form = await screen.findByRole("form", { name: "Ajouter une période" });
    fireEvent.click(within(form).getByRole("button", { name: "Ajouter la période" }));
    expect(within(form).getByLabelText("Du")).toHaveFocus();
    expect(within(form).getByText("Du : à remplir.")).toBeInTheDocument();
    expect(within(form).getByLabelText("Du")).toHaveAttribute("aria-invalid", "true");
    fireEvent.change(within(form).getByLabelText("Du"), { target: { value: "2027-04-10" } });
    expect(within(form).queryByText("Du : à remplir.")).toBeNull();
    expect(within(form).getByLabelText("Du")).not.toHaveAttribute("aria-invalid");
    fireEvent.change(within(form).getByLabelText("Au"), { target: { value: "2027-04-05" } });
    fireEvent.click(within(form).getByRole("button", { name: "Ajouter la période" }));
    expect(within(form).getByLabelText("Au")).toHaveFocus();
    expect(within(form).getByText("La date de fin doit suivre la date de début.")).toBeInTheDocument();
    fireEvent.change(within(form).getByLabelText("Libellé"), { target: { value: "x" } });
    expect(within(form).getByText("La date de fin doit suivre la date de début.")).toBeInTheDocument();
    fireEvent.change(within(form).getByLabelText("Au"), { target: { value: "2028-04-11" } });
    expect(within(form).queryByText("La date de fin doit suivre la date de début.")).toBeNull();
    fireEvent.click(within(form).getByRole("button", { name: "Ajouter la période" }));
    expect(within(form).getByText("Une période ne dépasse pas 366 jours.")).toBeInTheDocument();
    expect(within(form).getByLabelText("Au")).toHaveFocus();
    expect(appels.some((a) => a.method === "POST")).toBe(false);
    fireEvent.change(within(form).getByLabelText("Du"), { target: { value: "2027-04-05" } });
    fireEvent.change(within(form).getByLabelText("Au"), { target: { value: "2027-04-10" } });
    fireEvent.change(within(form).getByLabelText("Libellé"), { target: { value: " Printemps " } });
    fireEvent.click(within(form).getByRole("button", { name: "Ajouter la période" }));
    await waitFor(() =>
      expect(appels.find((a) => a.method === "POST")?.body).toEqual({ starts_on: "2027-04-05", ends_on: "2027-04-10", label: "Printemps" }),
    );
    expect(await screen.findByText("Période posée : 6 jours ajoutés.")).toBe(annonce());
    expect(within(form).getByLabelText("Du")).toHaveValue("");
    expect(await screen.findByText("Printemps")).toBeInTheDocument();
  });

  it("des jours déjà posés le disent ; un refus du serveur s'affiche à côté du bouton", async () => {
    stub({ reponses: { "POST /api/v1/hub_settings/school_holidays": [{ created_count: 0 }, 201] } });
    renderPage();
    let form = await screen.findByRole("form", { name: "Ajouter une période" });
    fireEvent.change(within(form).getByLabelText("Du"), { target: { value: "2026-12-24" } });
    fireEvent.click(within(form).getByRole("button", { name: "Ajouter la période" }));
    expect(await screen.findByText("Ces jours étaient déjà posés.")).toBe(annonce());
    cleanup();
    vi.unstubAllGlobals();
    stub({ reponses: { "POST /api/v1/hub_settings/school_holidays": [{ error: { code: "invalid_range" } }, 422] } });
    renderPage();
    form = await screen.findByRole("form", { name: "Ajouter une période" });
    fireEvent.change(within(form).getByLabelText("Du"), { target: { value: "2026-12-24" } });
    fireEvent.click(within(form).getByRole("button", { name: "Ajouter la période" }));
    expect(await within(form).findByRole("alert")).toHaveTextContent("Pas ajoutée : la date de fin doit suivre la date de début, et une période ne dépasse pas 366 jours.");
  });

  it("supprimer une période se confirme avec son coût ; Annuler rend le focus ; après, le focus va au titre", async () => {
    const appels = stub({
      reponses: { "DELETE /api/v1/hub_settings/school_holidays/10": [{ deleted_count: 14 }, 200, (e) => e.a_venir.shift()] },
    });
    renderPage();
    const bouton = await screen.findByRole("button", { name: "Supprimer Vacances d'hiver" });
    fireEvent.click(bouton);
    const question = await screen.findByText("Supprimer « Vacances d'hiver » ? 14 jours seront retirés du calendrier.");
    await waitFor(() => expect(question).toHaveFocus());
    fireEvent.click(screen.getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(screen.getByRole("button", { name: "Supprimer Vacances d'hiver" })).toHaveFocus());
    expect(appels.some((a) => a.method === "DELETE")).toBe(false);
    fireEvent.click(screen.getByRole("button", { name: "Supprimer Vacances d'hiver" }));
    const ligne = (await screen.findByText(/14 jours seront retirés/)).closest("li")!;
    fireEvent.click(within(ligne).getByRole("button", { name: "Supprimer" }));
    expect(await screen.findByText("Période supprimée : 14 jours retirés.")).toBe(annonce());
    await waitFor(() => expect(screen.getByRole("heading", { name: "À venir" })).toHaveFocus());
    expect(screen.queryByText("Vacances d'hiver")).toBeNull();
  });

  it("sans congé : la phrase d'état vide", async () => {
    stub({ etat: { a_venir: [], passees: [], resume: null, liens: { parametres: "/hub_settings" } } });
    renderPage();
    expect(await screen.findByText("Aucun congé scolaire pour l'instant. Ajoute les vacances de l'année pour les voir sur le calendrier.")).toBeInTheDocument();
  });

  it("un membre qui n'est pas admin de CE hub : accès réservé, rien n'est lu", async () => {
    const appels = stub({ role: "member" });
    renderPage();
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
    expect(appels.some((a) => a.url.includes("school_holidays"))).toBe(false);
    expect(screen.queryByRole("form")).toBeNull();
  });
});
