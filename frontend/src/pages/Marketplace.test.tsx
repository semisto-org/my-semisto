import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import type { Annonce, MaMarketplace } from "../api/myMarketplace";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const annonce = (id: number, title: string, extra: Partial<Annonce> = {}): Annonce => ({
  id, hub_id: 1, kind: "product", kind_label: "Produit", title,
  author: { id: 9, name: "Tom Exemple" }, mine: false, validated: true, status: "published",
  price: "0,5 Semos le pot ou 20 € de don à Semisto", location: "Retrait à Yvoir", online: false, stock: "5 disponibles",
  photo_url: null, ...extra,
});

const TOUT: MaMarketplace = {
  filtres: { kind: null, semisto: false, q: null },
  hubs: [{ id: 1, name: "Semisto Wallonie" }, { id: 2, name: "Semisto Catalunya" }],
  moderation: null,
  debouches: [{ id: 7, hub_id: 1, title: "Godet", description: "Un plant de la pépinière-école.", pole: "Pépinière-école", price: "1 Semos", details: ["Il t'en reste 30 cette année"] }],
  annonces: [
    annonce(1, "Confiture de cornouilles", { mine: true, validated: false, author: { id: 1, name: "Léa Martin" }, photo_url: "/rails/active_storage/x.jpg" }),
    annonce(2, "Taille-haie", { kind: "rental", kind_label: "Location", price: "3 Semos par journée", hub_id: 2 }),
  ],
};

type Reponse = MaMarketplace | "erreur";

function stub(repondre: (url: string) => Reponse = () => structuredClone(TOUT)) {
  const appels: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      appels.push(url);
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const r = repondre(url);
      if (r === "erreur") return Promise.resolve(new Response("{}", { status: 500 }));
      return Promise.resolve(new Response(JSON.stringify({ my_marketplace: r }), { status: 200 }));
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

describe("Marketplace", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    window.history.replaceState(null, "", "/");
  });

  it("la grille : cartes en liens étirés vers la page v2 de l'annonce, prix, photo, état de modération, hub quand j'en ai plusieurs", async () => {
    const appels = stub();
    renderPage("/marketplace");
    const annonces = await screen.findByRole("region", { name: "Annonces des membres" });
    expect(appels.some((u) => u.endsWith("/api/v1/my/marketplace"))).toBe(true);
    const confiture = within(annonces).getByRole("link", { name: "Confiture de cornouilles" });
    expect(confiture).toHaveAttribute("href", "/marketplace/1");
    const carte = confiture.closest("li")!;
    expect(within(carte).getByText("Pas encore validée")).toBeInTheDocument();
    expect(within(carte).getByText("0,5 Semos le pot ou 20 € de don à Semisto")).toBeInTheDocument();
    // Comme la v1 : la photo est décorative, le lien du titre nomme déjà la carte.
    expect(carte.querySelector("img")).toHaveAttribute("alt", "");
    expect(within(annonces).getByText("2 annonces")).toBeInTheDocument();
    expect(within(carte).getByText("par Léa Martin")).toBeInTheDocument();
    const haie = within(annonces).getByRole("link", { name: "Taille-haie" }).closest("li")!;
    expect(within(haie).getByText("Location")).toBeInTheDocument();
    expect(within(haie).getByText("Validée")).toBeInTheDocument();
    expect(within(haie).getByText("Semisto Catalunya")).toBeInTheDocument();
    const semisto = screen.getByRole("region", { name: "Proposé par Semisto" });
    expect(within(semisto).getByRole("link", { name: "Godet" })).toHaveAttribute("href", "/marketplace/semisto/7");
    expect(within(semisto).getByText("Il t'en reste 30 cette année")).toBeInTheDocument();
  });

  it("un seul hub : pas de pastille de hub", async () => {
    stub(() => ({ ...structuredClone(TOUT), hubs: [{ id: 1, name: "Semisto Wallonie" }] }));
    renderPage("/marketplace");
    await screen.findByRole("region", { name: "Annonces des membres" });
    expect(screen.queryByText("Semisto Catalunya")).not.toBeInTheDocument();
    expect(screen.queryByText("Semisto Wallonie")).not.toBeInTheDocument();
  });

  it("publier, les échanges et la modération en v2 ; « Modération » seulement pour qui modère", async () => {
    stub();
    renderPage("/marketplace");
    await screen.findByRole("region", { name: "Annonces des membres" });
    expect(screen.getByRole("link", { name: /Proposer une annonce/ })).toHaveAttribute("href", "/marketplace/new");
    expect(screen.getByRole("link", { name: "Mes échanges" })).toHaveAttribute("href", "/marketplace/orders");
    expect(screen.queryByRole("link", { name: /Modération/ })).not.toBeInTheDocument();
    cleanup();
    vi.unstubAllGlobals();

    stub(() => ({ ...structuredClone(TOUT), moderation: { a_relire: 2 } }));
    renderPage("/marketplace");
    expect(await screen.findByRole("link", { name: "Modération (2 à relire)" })).toHaveAttribute("href", "/marketplace/review");
  });

  it("les filtres et la recherche vont dans l'URL et à l'API", async () => {
    const appels = stub();
    renderPage("/marketplace?kind=rental&q=haie");
    await screen.findByRole("region", { name: "Annonces des membres" });
    expect(appels.some((u) => u.endsWith("/my/marketplace?kind=rental&q=haie"))).toBe(true);
    expect(screen.getByRole("button", { name: "Locations" })).toHaveAttribute("aria-pressed", "true");
    expect(screen.getByRole("searchbox", { name: "Chercher dans la marketplace" })).toHaveValue("haie");

    fireEvent.click(screen.getByRole("button", { name: "Proposé par Semisto" }));
    await waitFor(() => expect(appels.some((u) => u.endsWith("/my/marketplace?filter=semisto&q=haie"))).toBe(true));
    expect(window.location.search).toBe("?filter=semisto&q=haie");
    expect(screen.getByRole("button", { name: "Proposé par Semisto" })).toHaveAttribute("aria-pressed", "true");

    fireEvent.change(screen.getByRole("searchbox"), { target: { value: "figue" } });
    fireEvent.submit(screen.getByRole("search"));
    await waitFor(() => expect(appels.some((u) => u.endsWith("/my/marketplace?filter=semisto&q=figue"))).toBe(true));
    expect(window.location.search).toBe("?filter=semisto&q=figue");
  });

  it("le mode de paiement et « Validées seulement » (filtres de la v1) vont dans l'URL et à l'API", async () => {
    const appels = stub();
    renderPage("/marketplace?pay=donation&validated=1&q=haie");
    await screen.findByRole("region", { name: "Annonces des membres" });
    expect(appels.some((u) => u.endsWith("/my/marketplace?q=haie&pay=donation&validated=1"))).toBe(true);
    expect(screen.getByRole("combobox", { name: "Mode de paiement" })).toHaveValue("donation");
    expect(screen.getByRole("checkbox", { name: "Validées seulement" })).toBeChecked();

    fireEvent.change(screen.getByRole("combobox", { name: "Mode de paiement" }), { target: { value: "semos" } });
    await waitFor(() => expect(appels.some((u) => u.endsWith("/my/marketplace?q=haie&pay=semos&validated=1"))).toBe(true));
    expect(window.location.search).toBe("?q=haie&pay=semos&validated=1");

    fireEvent.click(screen.getByRole("checkbox", { name: "Validées seulement" }));
    await waitFor(() => expect(appels.some((u) => u.endsWith("/my/marketplace?q=haie&pay=semos"))).toBe(true));
    expect(window.location.search).toBe("?q=haie&pay=semos");

    fireEvent.change(screen.getByRole("combobox", { name: "Mode de paiement" }), { target: { value: "" } });
    await waitFor(() => expect(appels.some((u) => u.endsWith("/my/marketplace?q=haie"))).toBe(true));
    // Un onglet garde la recherche, le paiement et la validation.
    fireEvent.click(screen.getByRole("checkbox", { name: "Validées seulement" }));
    fireEvent.click(screen.getByRole("button", { name: "Locations" }));
    await waitFor(() => expect(appels.some((u) => u.endsWith("/my/marketplace?kind=rental&q=haie&validated=1"))).toBe(true));
  });

  it("changer le paiement ou la validation garde l'onglet actif (genre, puis Mes annonces)", async () => {
    const appels = stub();
    renderPage("/marketplace?kind=rental");
    await screen.findByRole("region", { name: "Annonces des membres" });
    fireEvent.change(screen.getByRole("combobox", { name: "Mode de paiement" }), { target: { value: "donation" } });
    await waitFor(() => expect(appels.some((u) => u.endsWith("/my/marketplace?kind=rental&pay=donation"))).toBe(true));
    expect(window.location.search).toBe("?kind=rental&pay=donation");
    expect(screen.getByRole("button", { name: "Locations" })).toHaveAttribute("aria-pressed", "true");
    cleanup();

    window.history.replaceState(null, "", "/");
    renderPage("/marketplace?filter=mine");
    await screen.findByRole("region", { name: "Annonces des membres" });
    fireEvent.click(screen.getByRole("checkbox", { name: "Validées seulement" }));
    await waitFor(() => expect(appels.some((u) => u.endsWith("/my/marketplace?filter=mine&validated=1"))).toBe(true));
    expect(window.location.search).toBe("?filter=mine&validated=1");
    expect(screen.getByRole("button", { name: "Mes annonces" })).toHaveAttribute("aria-pressed", "true");
  });

  it("un paiement ou une validation inconnus dans l'adresse sont ignorés", async () => {
    const appels = stub();
    renderPage("/marketplace?pay=cheque&validated=peut-etre");
    await screen.findByRole("region", { name: "Annonces des membres" });
    expect(appels.some((u) => u.endsWith("/api/v1/my/marketplace"))).toBe(true);
    expect(screen.getByRole("combobox", { name: "Mode de paiement" })).toHaveValue("");
    expect(screen.getByRole("checkbox", { name: "Validées seulement" })).not.toBeChecked();
  });

  it("aucun résultat avec un paiement ou une validation : ils sont nommés et « Retirer les filtres » les efface", async () => {
    const appels = stub((url) => (url.includes("pay=") ? { ...structuredClone(TOUT), annonces: [], debouches: [] } : structuredClone(TOUT)));
    renderPage("/marketplace?filter=mine&pay=donation&validated=1");
    expect(await screen.findByText(/Aucune annonce pour ces filtres : Mes annonces, Don à Semisto, Validées seulement\./)).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Retirer les filtres" }));
    await waitFor(() => expect(appels.some((u) => u.endsWith("/api/v1/my/marketplace"))).toBe(true));
    expect(window.location.search).toBe("");
    expect(screen.getByRole("combobox", { name: "Mode de paiement" })).toHaveValue("");
    expect(screen.getByRole("checkbox", { name: "Validées seulement" })).not.toBeChecked();
  });

  it("« Mes annonces » : le filtre va dans l'URL et à l'API, chaque état a sa pastille", async () => {
    const appels = stub((url) =>
      url.includes("filter=mine")
        ? {
            ...structuredClone(TOUT),
            filtres: { kind: null, semisto: false, mine: true, q: null },
            debouches: [],
            annonces: [
              annonce(1, "Confiture de cornouilles", { mine: true, status: "archived" }),
              annonce(3, "Cours de djembé", { mine: true, status: "withdrawn", validated: false }),
            ],
          }
        : structuredClone(TOUT),
    );
    renderPage("/marketplace");
    await screen.findByRole("region", { name: "Annonces des membres" });
    fireEvent.click(screen.getByRole("button", { name: "Mes annonces" }));
    await waitFor(() => expect(appels.some((u) => u.endsWith("/my/marketplace?filter=mine"))).toBe(true));
    expect(window.location.search).toBe("?filter=mine");
    expect(screen.getByRole("button", { name: "Mes annonces" })).toHaveAttribute("aria-pressed", "true");
    const archivee = (await screen.findByRole("link", { name: "Confiture de cornouilles" })).closest("li")!;
    expect(within(archivee).getByText("Retirée")).toBeInTheDocument();
    const retiree = screen.getByRole("link", { name: "Cours de djembé" }).closest("li")!;
    expect(within(retiree).getByText("Retirée par la modération")).toBeInTheDocument();
    expect(screen.queryByRole("region", { name: "Proposé par Semisto" })).not.toBeInTheDocument();
    await waitFor(() => expect(screen.getAllByRole("status").some((s) => s.textContent === "Mes annonces : 2 annonces.")).toBe(true));
  });

  it("« Mes annonces » sans annonce : le texte de la v1", async () => {
    stub(() => ({ ...structuredClone(TOUT), filtres: { kind: null, semisto: false, mine: true, q: null }, annonces: [], debouches: [] }));
    renderPage("/marketplace?filter=mine");
    expect(await screen.findByText("Tu n'as encore publié aucune annonce.")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Retirer les filtres" })).not.toBeInTheDocument();
  });

  it("sur « Proposé par Semisto », les débouchés seuls", async () => {
    stub(() => ({ ...structuredClone(TOUT), filtres: { kind: null, semisto: true, q: null }, annonces: [] }));
    renderPage("/marketplace?filter=semisto");
    await screen.findByRole("link", { name: "Godet" });
    expect(screen.queryByRole("region", { name: "Annonces des membres" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Tout ce que propose Semisto" })).not.toBeInTheDocument();
  });

  it("sur « Proposé par Semisto », le solde et mes bons, comme la v1", async () => {
    stub(() => ({
      ...structuredClone(TOUT), filtres: { kind: null, semisto: true, q: null }, annonces: [],
      semos: {
        wallet: { status: "active", balance_cents: 1000, spendable_cents: 1500 },
        vouchers: [{
          code: "AB12CD", title: "Godet", quantity: 1, pole: "Pépinière-école", outlet_id: 7, created_on: "2026-10-20", date_text: "20 octobre 2026",
          amount_cents: 100, status: "honored", status_label: "Remis",
          promo_codes: [{ code: "VISITE-1", used: true, label: "Code promo pour Visite du jardin (15,00 € de réduction)" }],
        }],
      },
    }));
    renderPage("/marketplace?filter=semisto");
    expect(await screen.findByTestId("semos-outlets-spendable")).toHaveTextContent("Ton solde : 10 Semos. Avec le découvert, tu peux dépenser jusqu'à 15 Semos.");
    const bons = screen.getByRole("region", { name: "Mes bons" });
    const bon = within(bons).getByTestId("semos-redemption");
    expect(bon).toHaveTextContent("1 × Godet");
    expect(bon).toHaveTextContent("Remis");
    expect(within(bon).getByTestId("semos-redemption-promo")).toHaveTextContent("Code promo pour Visite du jardin (15,00 € de réduction) : VISITE-1 (déjà utilisé)");
    expect(screen.getByRole("link", { name: "Lire le guide des Semos" })).toHaveAttribute("href", "/semos/guide");
  });

  it("sur « Proposé par Semisto » sans portefeuille : l'activer mène à la charte", async () => {
    stub(() => ({ ...structuredClone(TOUT), filtres: { kind: null, semisto: true, q: null }, annonces: [], semos: { wallet: null, vouchers: [] } }));
    renderPage("/marketplace?filter=semisto");
    const ligne = await screen.findByTestId("semos-outlets-spendable");
    expect(ligne).toHaveTextContent("Pour dépenser des Semos, active d'abord ton portefeuille.");
    expect(within(ligne).getByRole("link", { name: "Activer mon portefeuille" })).toHaveAttribute("href", "/semos/charter");
    expect(within(screen.getByRole("region", { name: "Mes bons" })).getByText("Tu n'as encore rien acheté en Semos.")).toBeInTheDocument();
  });

  it("« Proposé par Semisto » sans recherche ni débouché : le texte vide de la section, comme en v1", async () => {
    stub(() => ({ ...structuredClone(TOUT), filtres: { kind: null, semisto: true, q: null }, annonces: [], debouches: [] }));
    renderPage("/marketplace?filter=semisto");
    const semisto = await screen.findByRole("region", { name: "Proposé par Semisto" });
    expect(within(semisto).getByText("Aucun pôle ne propose encore de débouché en Semos. Ils apparaîtront ici dès qu'un pôle en ouvre un.")).toBeInTheDocument();
    expect(screen.queryByText(/pour ces filtres/)).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Retirer les filtres" })).not.toBeInTheDocument();
  });

  it("aucun résultat : les filtres actifs sont nommés, et on peut les retirer", async () => {
    const appels = stub((url) => (url.includes("q=") ? { ...structuredClone(TOUT), annonces: [], debouches: [] } : structuredClone(TOUT)));
    renderPage("/marketplace?kind=service&q=figue");
    expect(await screen.findByText("Aucune annonce pour ces filtres : Services, « figue ». Essaie un autre mot, ou retire un filtre.")).toBeInTheDocument();
    await waitFor(() => expect(screen.getAllByRole("status").some((s) => s.textContent === "Services, «\u00a0figue\u00a0» : 0 annonce.")).toBe(true));
    fireEvent.click(screen.getByRole("button", { name: "Retirer les filtres" }));
    await waitFor(() => expect(appels.some((u) => u.endsWith("/api/v1/my/marketplace"))).toBe(true));
    expect(window.location.search).toBe("");
    expect(document.activeElement).toBe(screen.getByRole("heading", { level: 1, name: "Marketplace" }));
    expect(await screen.findByRole("link", { name: "Taille-haie" })).toBeInTheDocument();
    expect(screen.getByRole("searchbox")).toHaveValue("");
  });

  it("« Réessayer » qui échoue encore : le focus reste sur le bouton, l'alerte le dit", async () => {
    stub(() => "erreur");
    renderPage("/marketplace");
    await screen.findByText("Impossible de charger la marketplace.", {}, { timeout: 5000 });
    const bouton = screen.getByRole("button", { name: "Réessayer" });
    bouton.focus();
    fireEvent.click(bouton);
    await waitFor(() => expect(screen.getByRole("button", { name: "Réessayer" })).toHaveAttribute("aria-busy", "true"));
    // Les nouvelles tentatives de TanStack Query (500) prennent quelques secondes.
    await waitFor(() => expect(screen.getByRole("button", { name: "Réessayer" })).toHaveAttribute("aria-busy", "false"), { timeout: 10000 });
    expect(screen.getByText("Toujours impossible de charger la marketplace.")).toBeInTheDocument();
    expect(document.activeElement).toBe(screen.getByRole("button", { name: "Réessayer" }));
  }, 20000);

  it("choisir « Tout » s'annonce aussi", async () => {
    stub();
    renderPage("/marketplace?kind=rental");
    await screen.findByRole("region", { name: "Annonces des membres" });
    fireEvent.click(screen.getByRole("button", { name: "Tout" }));
    await waitFor(() => expect(screen.getAllByRole("status").some((s) => s.textContent === "Tout : 2 annonces.")).toBe(true));
  });

  it("chargement, puis erreur et « Réessayer » qui rend le focus au titre", async () => {
    let echoue = true;
    stub(() => (echoue ? "erreur" : structuredClone(TOUT)));
    renderPage("/marketplace");
    expect(screen.getByText("Chargement de la marketplace…")).toBeInTheDocument();
    expect(await screen.findByText("Impossible de charger la marketplace.", {}, { timeout: 5000 })).toBeInTheDocument();
    echoue = false;
    fireEvent.click(screen.getByRole("button", { name: "Réessayer" }));
    expect(await screen.findByRole("link", { name: "Taille-haie" })).toBeInTheDocument();
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { level: 1, name: "Marketplace" })));
  });
});
