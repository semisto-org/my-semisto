import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../../app/App";
import type { FicheCodePromo, FicheIdee } from "../../../api/academyIdees";
import { repondreSommaireVide } from "../../../test/sommaireVide";

const me = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: ["academio"],
  },
};
const ONGLETS = [
  { cle: "activities", libelle: "Activités", url: "/app/academy" },
  { cle: "ideas", libelle: "Idées", url: "/app/academy/idees" },
  { cle: "settings", libelle: "Réglages", url: "/app/academy/reglages/codes-promo" },
];
const SOUS = [{ cle: "promo_codes", libelle: "Codes promo", url: "/app/academy/reglages/codes-promo" }];

const IDEE: FicheIdee = {
  onglets: ONGLETS, retour: "/app/academy/idees", categories: ["Atelier", "Visite"], tags_du_carnet: ["hiver"],
  idee: { id: 1, titre: "Atelier greffe", categorie: "Atelier", tags: ["hiver", "verger"], notes: "<p>Au verger</p>", notes_editable: true, notes_source_html: "<p>Au verger</p>" },
};
const IDEE_NEUVE: FicheIdee = { ...IDEE, idee: null };

const CODE: FicheCodePromo = {
  onglets: ONGLETS, sous_onglets: SOUS, retour: "/app/academy/reglages/codes-promo", utilisations: 0,
  activites_proposables: [{ id: 11, nom: "Focus forêt comestible" }, { id: 12, nom: "Greffe" }],
  code: { id: 4, code: "FOCUS790", libelle: "Anciens", genre: "price", pourcentage: "", montant_retire: "", prix_cible: "790", du: "", au: "2027-03-31", max_utilisations: "10", actif: true, activites: [11], supprimable: true },
};
const CODE_NEUF: FicheCodePromo = { ...CODE, code: null };
const CODE_SERVI: FicheCodePromo = { ...CODE, utilisations: 3, code: { ...CODE.code!, supprimable: false } };

function stub(reponses: Record<string, unknown>) {
  const ecritures: { url: string; methode: string; corps: unknown }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(s === 204 ? null : JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const methode = init?.method ?? "GET";
      if (methode !== "GET") {
        ecritures.push({ url: url.replace(/^.*\/api\/v1/, ""), methode, corps: init?.body ? JSON.parse(init.body as string) : null });
        return ok(methode === "DELETE" ? null : { idea: { id: 1 }, promo_code: { id: 4 } }, methode === "DELETE" ? 204 : 200);
      }
      for (const [fin, corps] of Object.entries(reponses)) if (url.includes(fin)) return ok(corps);
      return ok({});
    }),
  );
  return ecritures;
}

function renderPage(entree: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Academy, fiches d'une idée et d'un code promo", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("noter une idée : titre obligatoire, focus sur le champ fautif, puis POST et retour au carnet qui annonce", async () => {
    const ecritures = stub({ "/my/academy/idees/nouvelle": { academy_idee: IDEE_NEUVE } });
    const router = renderPage("/academy/idees/nouvelle");
    const titre = await screen.findByLabelText("Titre");
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    expect(titre).toHaveAttribute("aria-invalid", "true");
    expect(titre).toHaveAttribute("aria-describedby", "idee-titre-erreur");
    expect(document.activeElement).toBe(titre);
    expect(ecritures).toHaveLength(0);

    fireEvent.change(titre, { target: { value: "  Visite d'une forêt comestible " } });
    fireEvent.change(screen.getByLabelText("Catégorie"), { target: { value: "Visite" } });
    fireEvent.change(screen.getByLabelText("Tags"), { target: { value: "printemps, #verger ,," } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/idees"));
    expect(ecritures).toEqual([
      { url: "/academio/ideas", methode: "POST", corps: { title: "Visite d'une forêt comestible", category: "Visite", tags: ["printemps", "verger"], notes: "" } },
    ]);
    expect(router.state.location.state).toEqual({ annonce: "Idée notée dans le carnet." });
  });

  it("modifier une idée : le formulaire reprend l'idée, PATCH avec les notes d'origine, lien de retour en React", async () => {
    const ecritures = stub({ "/my/academy/idees/1": { academy_idee: IDEE } });
    const router = renderPage("/academy/idees/1");
    expect(await screen.findByLabelText("Titre")).toHaveValue("Atelier greffe");
    expect(screen.getByLabelText("Tags")).toHaveValue("hiver, verger");
    expect(within(screen.getByRole("navigation", { name: "Fil d'Ariane" })).getByRole("link", { name: "Idées" })).toHaveAttribute("href", "/academy/idees");
    fireEvent.change(screen.getByLabelText("Titre"), { target: { value: "Atelier greffe d'hiver" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/idees"));
    expect(ecritures).toHaveLength(1);
    expect(ecritures[0]).toMatchObject({ url: "/academio/ideas/1", methode: "PATCH", corps: { title: "Atelier greffe d'hiver", category: "Atelier", tags: ["hiver", "verger"] } });
  });

  it("des notes que l'éditeur ne sait pas garder ne sont pas renvoyées", async () => {
    const fiche: FicheIdee = { ...IDEE, idee: { ...IDEE.idee!, notes: "<p>Une vidéo</p>", notes_editable: false, notes_source_html: null } };
    const ecritures = stub({ "/my/academy/idees/1": { academy_idee: fiche } });
    renderPage("/academy/idees/1");
    await screen.findByLabelText("Titre");
    expect(screen.getByText(/ne sait pas garder/)).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(ecritures).toHaveLength(1));
    expect(ecritures[0]!.corps).not.toHaveProperty("notes");
  });

  it("nouveau code promo : trois façons de réduire, validation, POST avec les activités choisies", async () => {
    const ecritures = stub({ "/my/academy/codes-promo/nouveau": { academy_code_promo: CODE_NEUF } });
    const router = renderPage("/academy/reglages/codes-promo/nouveau");
    const champCode = await screen.findByLabelText("Code");
    expect(screen.queryByRole("button", { name: "Supprimer" })).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    expect(champCode).toHaveAttribute("aria-invalid", "true");
    expect(document.activeElement).toBe(champCode);

    fireEvent.change(champCode, { target: { value: "PRINTEMPS25" } });
    fireEvent.click(screen.getByLabelText("Pourcentage de réduction"));
    fireEvent.change(screen.getByLabelText("Pourcentage"), { target: { value: "150" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    expect(screen.getByLabelText("Pourcentage")).toHaveAttribute("aria-invalid", "true");
    expect(ecritures).toHaveLength(0);

    fireEvent.change(screen.getByLabelText("Pourcentage"), { target: { value: "20" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/reglages/codes-promo"));
    expect(ecritures).toEqual([
      {
        url: "/academio/promo_codes",
        methode: "POST",
        corps: { code: "PRINTEMPS25", label: "", discount_kind: "percent", percent_off: "20", amount_euros: "", starts_on: "", ends_on: "", max_uses: "", active: true, activity_ids: [] },
      },
    ]);
    expect(router.state.location.state).toEqual({ annonce: "Code promo créé." });
  });

  it("modifier un code à prix final : montant en euros, PATCH, puis suppression confirmée", async () => {
    const ecritures = stub({ "/my/academy/codes-promo/4": { academy_code_promo: CODE } });
    const router = renderPage("/academy/reglages/codes-promo/4");
    expect(await screen.findByLabelText("Code")).toHaveValue("FOCUS790");
    expect(screen.getByLabelText("Prix final (euros)")).toHaveValue("790");
    expect(screen.getByLabelText("Jusqu'au")).toHaveValue("2027-03-31");
    fireEvent.change(screen.getByLabelText("Prix final (euros)"), { target: { value: "790,50" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/reglages/codes-promo"));
    expect(ecritures[0]).toMatchObject({ url: "/academio/promo_codes/4", methode: "PATCH", corps: { discount_kind: "price", amount_euros: "790,50", percent_off: "", max_uses: "10", activity_ids: [11] } });
  });

  it("supprimer un code jamais servi demande confirmation, un code servi ne se supprime pas", async () => {
    const ecritures = stub({ "/my/academy/codes-promo/4": { academy_code_promo: CODE } });
    const router = renderPage("/academy/reglages/codes-promo/4");
    await screen.findByLabelText("Code");
    fireEvent.click(screen.getByRole("button", { name: "Supprimer" }));
    expect(await screen.findByRole("heading", { name: /Supprimer le code « FOCUS790 »/ })).toBeInTheDocument();
    expect(ecritures).toHaveLength(0);
    fireEvent.click(screen.getByRole("button", { name: "Supprimer le code" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/reglages/codes-promo"));
    expect(ecritures).toEqual([{ url: "/academio/promo_codes/4", methode: "DELETE", corps: null }]);
    cleanup();

    stub({ "/my/academy/codes-promo/4": { academy_code_promo: CODE_SERVI } });
    renderPage("/academy/reglages/codes-promo/4");
    await screen.findByLabelText("Code");
    expect(screen.queryByRole("button", { name: "Supprimer" })).toBeNull();
    expect(screen.getByText(/déjà servi 3 fois/)).toBeInTheDocument();
  });
});
