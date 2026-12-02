import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../../app/App";
import type { CodesPromo, Idees } from "../../../api/academyIdees";
import type { PageType } from "../../../api/academyTypes";
import { repondreSommaireVide } from "../../../test/sommaireVide";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const onglet = (cle: string, libelle: string, url: string) => ({ cle, libelle, url });
const ONGLETS = [
  onglet("activities", "Activités", "/app/academy"),
  onglet("ideas", "Idées", "/app/academy/idees"),
  onglet("settings", "Réglages", "/academio/locations"),
];

const idee = (id: number, titre: string, x: Partial<Idees["idees"][number]> = {}) => ({
  id, titre, categorie: null, tags: [], apercu: null, modifier: `/academio/ideas/${id}/edit`, ...x,
});

function idees(params: URLSearchParams, supprimees: Set<number>): Idees {
  const q = params.get("q") ?? "";
  const toutes = [
    idee(1, "Visite d'une forêt comestible", { categorie: "Visite", tags: ["printemps"], apercu: "En mai, chez un voisin" }),
    idee(2, "Atelier greffe", { categorie: "Atelier", tags: ["hiver"] }),
    idee(3, "Taille douce"),
  ].filter((i) => !supprimees.has(i.id));
  const filtrees = q ? toutes.filter((i) => i.titre.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase().includes(q)) : toutes;
  return {
    onglets: ONGLETS,
    total: toutes.length,
    filtres: { q, categorie: params.get("category"), tag: params.get("tag"), categories: ["Atelier", "Visite"], tags: ["hiver", "printemps"] },
    mots: q ? q.split(" ") : [],
    actions: { nouvelle: "/academio/ideas?nouveau=1", activite: "/app/academy/types/{id}/sessions" },
    idees: filtrees,
  };
}

// La page de l'activité née de l'idée, vide.
const PAGE_GREFFE: PageType = {
  onglets: [], sous_onglets: [],
  type: { id: 77, nom: "Greffe", couleur: "#EF4444", description: "", site_web: null, notes_html: null, etapes: 0 },
  modele_couts: { prix_cents: null },
  liens: { catalogue: "/app/academy/types", fiche: "/app/academy/types/77", workflow: "/app/academy/types/77/workflow", modele_couts: "/academio/types/77/edit#price-calculator", organiser: "/app/academy/nouvelle?type=77" },
  a_venir: [], passees: [], prochaines_seances: [],
};

const CODES: CodesPromo = {
  onglets: ONGLETS,
  sous_onglets: [onglet("locations", "Lieux", "/academio/locations"), onglet("promo_codes", "Codes promo", "/app/academy/reglages/codes-promo")],
  actions: { nouveau: "/academio/promo_codes?nouveau=1" },
  codes: [
    { id: 4, code: "FOCUS790", reduction: "Prix 790,00 €", etat: "valid", etat_libelle: "Actif", activites: ["Focus forêt comestible", "Greffe"], libelle: "Anciens",
      validite: "jusqu'au 31 mars", utilisations: 1, utilisations_libelle: "1 / 10 utilisations", modifier: "/academio/promo_codes/4/edit" },
    { id: 5, code: "VIEUX", reduction: "−10 %", etat: "inactive", etat_libelle: "Désactivé", activites: [], libelle: null,
      validite: null, utilisations: 0, utilisations_libelle: "Jamais utilisé", modifier: "/academio/promo_codes/5/edit" },
  ],
};

function stub({ grants = ["academio"], statut = 200 }: { grants?: string[]; statut?: number } = {}) {
  const appels: { url: string; method: string; body?: string }[] = [];
  const supprimees = new Set<number>();
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      appels.push({ url, method: init?.method ?? "GET", body: init?.body as string | undefined });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(s === 204 ? null : JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (statut !== 200 && url.includes("/my/academy/")) return ok({ error: { code: "insufficient_scope" } }, statut);
      const m = url.match(/\/academio\/ideas\/(\d+)$/);
      if (m && init?.method === "DELETE") {
        supprimees.add(Number(m[1]));
        return ok(null, 204);
      }
      if (url.includes("/academio/ideas/2/promote")) return ok({ activity_type: { id: 77, name: "Greffe" } }, 201);
      if (url.endsWith("/my/academy/types/77/sessions")) return ok({ academy_type_sessions: PAGE_GREFFE });
      if (url.includes("/my/academy/idees")) return ok({ academy_idees: idees(new URL(url, "http://x").searchParams, supprimees) });
      if (url.includes("/my/academy/codes-promo")) return ok({ academy_codes_promo: CODES });
      return ok({});
    }),
  );
  return appels;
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

describe("Academy, Idées et Codes promo", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("Idées : fil d'Ariane, onglet actif, cartes, liens v1, filtres cherchables", async () => {
    stub();
    renderPage("/academy/idees");
    const cartes = await screen.findAllByTestId("idee");
    expect(cartes).toHaveLength(3);
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByText("Idées")).toHaveAttribute("aria-current", "page");
    expect(within(screen.getByRole("navigation", { name: "Sections de l'Academy" })).getByRole("link", { name: "Idées" })).toHaveAttribute("aria-current", "page");
    expect(screen.getByTestId("nouvelle-idee")).toHaveAttribute("href", "/academio/ideas?nouveau=1");

    const visite = cartes[0]!;
    expect(within(visite).getByRole("heading", { name: "Visite d'une forêt comestible" })).toBeInTheDocument();
    expect(visite).toHaveTextContent("En mai, chez un voisin");
    expect(within(visite).getByRole("link", { name: /Voir les idées\s*Visite/ })).toHaveAttribute("href", "/academy/idees?category=Visite");
    expect(within(visite).getByRole("link", { name: /Voir les idées\s*#printemps/ })).toHaveAttribute("href", "/academy/idees?tag=printemps");
    expect(within(visite).getByRole("link", { name: /Modifier/ })).toHaveAttribute("href", "/academio/ideas/1/edit");

    expect(screen.getByRole("combobox", { name: "Filtrer par catégorie" })).toHaveValue("Toutes les catégories");
    expect(screen.getByRole("combobox", { name: "Filtrer par tag" })).toHaveValue("Tous les tags");
    expect(screen.queryByTestId("idees-compte")).toHaveTextContent("");
    expect(document.body.textContent).not.toContain("—");
  });

  it("la recherche surligne les mots trouvés, sans accents, et dit le compte", async () => {
    stub();
    const router = renderPage("/academy/idees?q=foret");
    await waitFor(() => expect(screen.getAllByTestId("idee")).toHaveLength(1));
    expect(screen.getByTestId("idees-compte")).toHaveTextContent("1 idée sur 3");
    const marque = screen.getByTestId("idee-titre").querySelector("mark");
    expect(marque?.textContent).toBe("forêt");
    expect(screen.getByTestId("idees-q")).toHaveValue("foret");

    fireEvent.click(screen.getByRole("button", { name: "Réinitialiser" }));
    await waitFor(() => expect(router.state.location.search).toBe(""));
    expect(document.activeElement).toBe(screen.getByTestId("idees-q"));
  });

  it("le filtre par tag se cherche en tapant et part dans l'adresse", async () => {
    const appels = stub();
    const router = renderPage("/academy/idees");
    await screen.findAllByTestId("idee");
    const champ = screen.getByRole("combobox", { name: "Filtrer par tag" });
    champ.focus();
    fireEvent.change(champ, { target: { value: "HIV" } });
    expect(within(screen.getByRole("listbox", { name: "Filtrer par tag" })).getAllByRole("option").map((o) => o.textContent)).toEqual(["#hiver"]);
    fireEvent.keyDown(champ, { key: "Enter" });
    await waitFor(() => expect(router.state.location.search).toBe("?tag=hiver"));
    await waitFor(() => expect(appels.some((a) => a.url.includes("/my/academy/idees?tag=hiver"))).toBe(true));
  });

  it("supprimer : confirmation, DELETE, annonce, et le focus va à l'idée suivante", async () => {
    const appels = stub();
    renderPage("/academy/idees");
    const cartes = await screen.findAllByTestId("idee");
    const bouton = within(cartes[1]!).getByRole("button", { name: /Supprimer\s*« Atelier greffe »/ });
    fireEvent.click(bouton);
    const dialogue = screen.getByRole("dialog", { name: "Supprimer cette idée ?" });
    // Annuler rend le focus au bouton.
    fireEvent.click(within(dialogue).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(document.activeElement).toBe(bouton));

    fireEvent.click(bouton);
    fireEvent.click(within(screen.getByRole("dialog")).getByTestId("idee-supprimer-confirmer"));
    await waitFor(() => expect(screen.getAllByTestId("idee")).toHaveLength(2));
    expect(appels.some((a) => a.method === "DELETE" && a.url.endsWith("/academio/ideas/2"))).toBe(true);
    expect(screen.getByTestId("idees-annonce")).toHaveTextContent("Idée supprimée.");
    await waitFor(() => expect(document.activeElement).toHaveTextContent("Taille douce"));
  });

  it("en faire une activité : la modale propose le titre, refuse un nom vide, puis ouvre la page de l'activité", async () => {
    const appels = stub();
    const router = renderPage("/academy/idees");
    const cartes = await screen.findAllByTestId("idee");
    fireEvent.click(within(cartes[1]!).getByTestId("idee-promouvoir"));
    const dialogue = screen.getByRole("dialog", { name: "En faire une activité" });
    const nom = within(dialogue).getByRole("textbox", { name: "Nom de l'activité" });
    expect(nom).toHaveValue("Atelier greffe");
    expect(document.activeElement).toBe(nom);

    fireEvent.change(nom, { target: { value: "  " } });
    fireEvent.click(within(dialogue).getByTestId("idee-promouvoir-confirmer"));
    expect(within(dialogue).getByRole("alert")).toHaveTextContent("Donne un nom à l'activité.");
    expect(appels.some((a) => a.url.includes("/promote"))).toBe(false);

    fireEvent.change(nom, { target: { value: "Greffe" } });
    fireEvent.click(within(dialogue).getByTestId("idee-promouvoir-confirmer"));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/types/77/sessions"));
    expect(await screen.findByText("« Greffe » est entrée au catalogue. Organise sa première session quand tu veux.")).toHaveAttribute("role", "status");
    const appel = appels.find((a) => a.url.includes("/academio/ideas/2/promote"))!;
    expect(appel.method).toBe("POST");
    expect(JSON.parse(appel.body!)).toEqual({ name: "Greffe" });

  });

  it("Échap ferme la modale et rend le focus au bouton", async () => {
    stub();
    renderPage("/academy/idees");
    const cartes = await screen.findAllByTestId("idee");
    const bouton = within(cartes[0]!).getByTestId("idee-promouvoir");
    fireEvent.click(bouton);
    fireEvent.keyDown(screen.getByRole("dialog"), { key: "Escape" });
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
    await waitFor(() => expect(document.activeElement).toBe(bouton));
  });

  it("sans la lentille : ni requête ni carnet ; un 403 du serveur aussi", async () => {
    const appels = stub({ grants: [] });
    renderPage("/academy/idees");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
    expect(appels.some((a) => a.url.includes("/my/academy/"))).toBe(false);
    cleanup();
    vi.unstubAllGlobals();

    stub({ statut: 403 });
    renderPage("/academy/reglages/codes-promo");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
  });

  it("Codes promo : sous-onglets de Réglages, état, activités, validité, utilisations, lien d'édition v1", async () => {
    stub();
    renderPage("/academy/reglages/codes-promo");
    const codes = await screen.findAllByTestId("code");
    expect(within(screen.getByRole("navigation", { name: "Fil d'Ariane" })).getByText("Réglages")).toHaveAttribute("aria-current", "page");
    const sous = screen.getByRole("navigation", { name: "Réglages" });
    expect(within(sous).getByRole("link", { name: "Codes promo" })).toHaveAttribute("aria-current", "page");
    expect(within(sous).getByRole("link", { name: "Lieux" })).toHaveAttribute("href", "/academio/locations");

    const focusCode = codes[0]!;
    expect(within(focusCode).getByRole("link")).toHaveAttribute("href", "/academio/promo_codes/4/edit");
    expect(focusCode).toHaveTextContent("FOCUS790");
    expect(within(focusCode).getByTestId("code-etat")).toHaveTextContent("Actif");
    expect(focusCode).toHaveTextContent("Focus forêt comestible et Greffe · Anciens");
    expect(within(focusCode).getByTestId("code-validite")).toHaveTextContent("jusqu'au 31 mars");
    expect(within(focusCode).getByTestId("code-utilisations")).toHaveTextContent("1 / 10 utilisations");
    expect(codes[1]!).toHaveTextContent("Aucune activité cochée : le code ne sert nulle part.");
    expect(screen.getByTestId("codes-compte")).toHaveTextContent("2 codes");
    expect(screen.getByTestId("nouveau-code")).toHaveAttribute("href", "/academio/promo_codes?nouveau=1");
  });
});
