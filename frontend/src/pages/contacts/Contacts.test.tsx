import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { LigneContact, ListeContacts } from "../../api/contacts";
import { repondreSommaireVide } from "../../test/sommaireVide";

const me = (grants: string[]) => ({
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "admin", default: true }],
    grants,
  },
});

const ligne = (id: number, nom: string, reste: Partial<LigneContact> = {}): LigneContact => ({
  id,
  nom,
  initiales: nom
    .split(" ")
    .map((m) => m[0])
    .join(""),
  organisation: false,
  ligne: null,
  url: `/app/contacts/${id}`,
  organisations: [],
  etiquettes: [],
  acces: null,
  derniere_visite: null,
  jamais_venu: false,
  mis_a_jour: new Date().toISOString(),
  logo_url: null,
  site: null,
  ville: null,
  personnes: null,
  ...reste,
});
import { trouverDialogue } from "../../test/attentes";

function liste(
  p: URLSearchParams,
  { admin = true, promue = false, exportMax = 10000 }: { admin?: boolean; promue?: boolean; exportMax?: number } = {},
): ListeContacts {
  const type = p.get("type") === "organisation" ? "organisation" : "person";
  const q = p.get("q") ?? "";
  const tri = p.get("tri") === "nom" ? "nom" : "maj";
  const lignes =
    type === "organisation"
      ? [
          ligne(20, "Coopérative Exemple", {
            organisation: true,
            etiquettes: ["fournisseur"],
            logo_url: "/logo-exemple.png",
            site: "https://www.exemple.org/fr/",
            ville: "Namur",
            personnes: 2,
          }),
          ligne(21, "Ferme Exemple", { organisation: true, personnes: 0 }),
        ]
      : [
          ligne(5, "Alice EXEMPLE", {
            ligne: "alice@exemple.org",
            organisations: ["Coopérative Exemple"],
            etiquettes: ["bénévole", "forêt comestible", "pépinière", "presse"],
            acces: admin ? "membre" : null,
            derniere_visite: new Date(Date.now() - 2 * 86400000).toISOString(),
          }),
          ligne(6, "Bruno EXEMPLE", { ligne: "bruno@exemple.org", acces: admin ? (promue ? "membre" : "promouvoir") : null, jamais_venu: false }),
          ligne(7, "Chloé EXEMPLE", { acces: admin ? "sans_email" : null }),
        ];
  return {
    type,
    filtres: {
      q,
      tag_id: p.get("tag_id") ? Number(p.get("tag_id")) : null,
      acces: (p.get("acces") as "on" | "off" | null) ?? null,
      tri,
      sens: p.get("sens") === "asc" ? "asc" : "desc",
    },
    etiquettes: [
      { id: 3, nom: "bénévole" },
      { id: 4, nom: "fournisseur" },
    ],
    total: lignes.length,
    page: Number(p.get("page") ?? 1),
    pages: 2,
    par_page: 60,
    export_max: exportMax,
    autre_famille: q ? 2 : null,
    admin,
    liens: {
      nouveau: type === "organisation" ? "/app/contacts/nouveau?kind=organisation" : "/app/contacts/nouveau",
      doublons: "/app/contacts/doublons",
      fusion: "/app/contacts/fusion",
    },
    lignes,
  };
}

const ficheBruno = {
  contact: {
    id: 6,
    nom: "Bruno EXEMPLE",
    initiales: "BE",
    organisation: false,
    email: "bruno@exemple.org",
    autres_emails: [],
    telephone: "0470 00 00 00",
    tva: null,
    linkedin: null,
    site: null,
    logo_url: null,
    logo_cherchable: false,
    region: "Namur",
    derniere_visite: null,
    stage: null,
    adhesion_declinee: null,
    etiquettes: ["bénévole"],
    liees: { titre: "Organisations liées", contacts: [{ id: 20, nom: "Coopérative Exemple", url: "/app/contacts/20", logo_url: null }] },
    notes_html: "",
  },
  liens: { modifier: "/app/contacts/6/modifier", fusion: "/app/contacts/fusion?contact_id=6" },
  onglet_acces: true,
  academy: null,
  bookmarked: false,
  commentable: true,
  commentaires: [],
  activite: [],
};

function stub({
  grants = ["contacto"],
  admin = true,
  promotion = 200,
  exportMax = 10000,
}: { grants?: string[]; admin?: boolean; promotion?: number; exportMax?: number } = {}) {
  const appels: { url: string; method: string }[] = [];
  let promue = false;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      appels.push({ url, method: init?.method ?? "GET" });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.includes("/portal_access")) {
        if (promotion !== 200) return ok({ error: { code: promotion === 422 ? "email_required" : "forbidden" } }, promotion);
        promue = true;
        return ok({ id: 6, already_member: false });
      }
      if (/\/my\/contacts\/6$/.test(url)) return ok({ contacts_fiche: ficheBruno });
      if (url.includes("/my/contacts")) return ok({ contacts_liste: liste(new URL(url, "http://x").searchParams, { admin, promue, exportMax }) });
      return ok({});
    }),
  );
  return appels;
}

function renderPage(entree: string, state?: unknown) {
  const router = createMemoryRouter(routes, { initialEntries: [state ? { pathname: entree, state } : entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Contacts, la liste", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it("les personnes : les champs de la v1 sur chaque ligne, les liens de la lentille et l'entrée du shell", async () => {
    stub();
    renderPage("/contacts");
    const lignes = await screen.findAllByTestId("contacts-ligne");
    expect(screen.getByRole("heading", { level: 1 })).toHaveTextContent("Contacts");
    expect(screen.getAllByRole("link", { name: "Contacts" })[0]).toHaveAttribute("href", "/contacts");
    expect(within(screen.getByRole("navigation", { name: "Type de contact" })).getByRole("link", { name: "Personnes" })).toHaveAttribute(
      "aria-current",
      "page",
    );

    const alice = lignes[0]!;
    expect(within(alice).getByRole("link", { name: "Alice EXEMPLE" })).toHaveAttribute("href", "/contacts/5");
    expect(alice).toHaveTextContent("alice@exemple.org");
    expect(within(alice).getByTestId("contact-organisations")).toHaveTextContent("Coopérative Exemple");
    const etiquettes = within(alice).getByTestId("contact-etiquettes");
    expect(etiquettes).toHaveTextContent("bénévole");
    expect(etiquettes).toHaveTextContent("+2");
    expect(etiquettes).toHaveTextContent("pépinière, presse");
    expect(within(alice).getByTestId("contact-acces")).toHaveTextContent("Membre ASBL");
    expect(within(alice).getByTestId("contact-connexion")).toHaveTextContent("il y a 2 jours");
    expect(within(lignes[1]!).getByRole("button", { name: /Promouvoir en membre.*Bruno EXEMPLE/ })).toBeInTheDocument();
    expect(within(lignes[2]!).getByTestId("contact-acces")).toHaveTextContent("Pas d'e-mail");

    expect(screen.getByTestId("contacts-compte")).toHaveTextContent("3 personnes");
    expect(screen.getByRole("link", { name: "Nouveau contact" })).toHaveAttribute("href", "/contacts/nouveau");
    expect(screen.getByRole("link", { name: "Doublons" })).toHaveAttribute("href", "/contacts/doublons");
    expect(screen.getByRole("link", { name: "Fusionner" })).toHaveAttribute("href", "/contacts/fusion");
    expect(screen.getByRole("link", { name: "Exporter en CSV" })).toHaveAttribute("href", "/api/v1/my/contacts/export");
    expect(screen.getByRole("region", { name: "Personnes" })).toHaveAttribute("tabindex", "0");
  });

  it("après une suppression (location.state.message) : le focus va au titre de la liste", async () => {
    stub();
    renderPage("/contacts", { message: "Contact supprimé." });
    const heading = await screen.findByRole("heading", { level: 1, name: "Contacts" });
    await screen.findAllByTestId("contacts-ligne");
    await waitFor(() => expect(heading).toHaveFocus());
  });

  it("sans message d'arrivée, le focus ne bouge pas", async () => {
    stub();
    renderPage("/contacts");
    await screen.findAllByTestId("contacts-ligne");
    expect(screen.getByRole("heading", { level: 1, name: "Contacts" })).not.toHaveFocus();
  });

  it("l'aperçu sur téléphone : un bouton à côté du nom, masqué dès sm ; celui de la colonne, masqué sur téléphone", async () => {
    stub();
    renderPage("/contacts");
    const row = (await screen.findAllByTestId("contacts-ligne"))[0]!;
    const nameCell = within(row).getByTestId("contact-nom").closest("td")!;
    const mobile = within(nameCell).getByTestId("contact-apercu-mobile");
    expect(mobile).toHaveAccessibleName("Aperçu de Alice EXEMPLE");
    expect(mobile.className).toContain("sm:hidden");
    expect(within(row).getByTestId("contact-apercu").className).toContain("max-sm:hidden");
    fireEvent.click(mobile);
    expect(await screen.findByTestId("contacts-apercu")).toBeInTheDocument();
  });

  it("une personne qui n'est pas admin du hub ne voit pas la cellule Accès", async () => {
    stub({ admin: false });
    renderPage("/contacts");
    const lignes = await screen.findAllByTestId("contacts-ligne");
    expect(within(lignes[0]!).getByTestId("contact-acces")).toHaveTextContent("réservé aux admins du hub");
    expect(screen.queryByRole("button", { name: /Promouvoir/ })).toBeNull();
  });

  it("sans la lentille contacto : accès réservé, aucune requête, pas d'entrée dans le shell", async () => {
    const appels = stub({ grants: [] });
    renderPage("/contacts");
    expect(await screen.findByText("Accès réservé")).toBeInTheDocument();
    expect(appels.some((a) => a.url.includes("/my/contacts"))).toBe(false);
    expect(screen.queryByRole("link", { name: "Contacts" })).toBeNull();
  });

  it("les organisations : la famille change dans l'adresse, le filtre Accès disparaît, les colonnes suivent", async () => {
    stub();
    const router = renderPage("/contacts?acces=on&q=exemple");
    await screen.findAllByTestId("contacts-ligne");
    expect(screen.getByRole("combobox", { name: "Filtrer par accès à My Semisto" })).toHaveValue("Accès activé");
    const autre = screen.getByTestId("contacts-autre-famille");
    expect(autre).toHaveTextContent("2 organisations correspondent aussi à « exemple »");
    fireEvent.click(within(screen.getByRole("navigation", { name: "Type de contact" })).getByRole("link", { name: "Organisations" }));
    await waitFor(() => expect(router.state.location.search).toBe("?q=exemple&type=organisation"));
    await screen.findByText("Coopérative Exemple");
    expect(screen.queryByRole("combobox", { name: "Filtrer par accès à My Semisto" })).toBeNull();
    expect(screen.getByTestId("contacts-compte")).toHaveTextContent("2 organisations");
    expect(screen.getByRole("link", { name: "Nouveau contact" })).toHaveAttribute("href", "/contacts/nouveau?kind=organisation");
    fireEvent.click(screen.getByRole("button", { name: "Liste" }));
    const entetes = within(screen.getByRole("region", { name: "Organisations" }))
      .getAllByRole("columnheader")
      .map((t) => t.textContent);
    expect(entetes).toEqual(["Contact", "Site web", "Personnes", "Étiquettes", "Mise à jour▾, tri décroissant", "Aperçu"]);
    expect(screen.getByRole("link", { name: "Exporter en CSV" })).toHaveAttribute("href", "/api/v1/my/contacts/export?q=exemple&type=organisation");
  });

  it("les filtres partent dans la requête ; Réinitialiser garde la famille et rend le focus à la recherche", async () => {
    const appels = stub();
    const router = renderPage("/contacts?type=organisation&page=2");
    await screen.findAllByTestId("organisation-card");
    const champ = screen.getByRole("combobox", { name: "Filtrer par étiquette" });
    champ.focus();
    fireEvent.change(champ, { target: { value: "fourn" } });
    fireEvent.keyDown(champ, { key: "Enter" });
    await waitFor(() => expect(router.state.location.search).toBe("?type=organisation&tag_id=4"));
    await waitFor(() => expect(appels.some((a) => a.url.includes("/my/contacts?type=organisation&tag_id=4"))).toBe(true));
    expect(screen.getByRole("link", { name: "Exporter en CSV" })).toHaveAttribute("href", "/api/v1/my/contacts/export?type=organisation&tag_id=4");

    fireEvent.click(await screen.findByRole("button", { name: "Réinitialiser" }));
    await waitFor(() => expect(router.state.location.search).toBe("?type=organisation"));
    expect(document.activeElement).toBe(screen.getByRole("searchbox", { name: "Rechercher dans tous les champs" }));
  });

  it("les organisations s'ouvrent en cartes, leur logo d'abord ; la liste est à un clic et reste dans l'adresse", async () => {
    const appels = stub();
    const router = renderPage("/contacts?type=organisation");
    const [avec, sans] = await screen.findAllByTestId("organisation-card");
    expect(avec!.querySelector("img")).toHaveAttribute("src", "/logo-exemple.png");
    expect(within(avec!).getByRole("link", { name: "Coopérative Exemple" })).toHaveAttribute("href", "/contacts/20");
    expect(avec).toHaveTextContent("Namur · 2 personnes");
    expect(within(avec!).getByRole("link", { name: "exemple.org/fr" })).toHaveAttribute("href", "https://www.exemple.org/fr/");
    expect(sans!.querySelector("img")).toBeNull();
    expect(sans).toHaveTextContent("FE");
    expect(sans).not.toHaveTextContent("personne");

    const lectures = appels.filter((a) => a.url.includes("/my/contacts?")).length;
    fireEvent.click(screen.getByRole("button", { name: "Liste" }));
    await waitFor(() => expect(router.state.location.search).toBe("?type=organisation&display=list"));
    const [rang] = await screen.findAllByTestId("contacts-ligne");
    expect(rang!.querySelector("img")).toHaveAttribute("src", "/logo-exemple.png");
    expect(screen.queryByTestId("organisation-card")).toBeNull();
    expect(appels.filter((a) => a.url.includes("/my/contacts?")).length).toBe(lectures);
    // A sort keeps the table.
    expect(screen.getByTestId("contacts-tri-nom").getAttribute("href")).toContain("display=list");
  });

  it("un logo qui ne se charge pas laisse la place aux initiales", async () => {
    stub();
    renderPage("/contacts?type=organisation");
    const [carte] = await screen.findAllByTestId("organisation-card");
    fireEvent.error(carte!.querySelector("img")!);
    expect(carte!.querySelector("img")).toBeNull();
    expect(carte).toHaveTextContent("CE");
  });

  it("deux tris : l'en-tête dit son ordre (aria-sort) et le lien inverse le sens", async () => {
    stub();
    const router = renderPage("/contacts");
    await screen.findAllByTestId("contacts-ligne");
    const [contact, , , , , maj] = within(screen.getByRole("region", { name: "Personnes" })).getAllByRole("columnheader");
    expect(maj).toHaveAttribute("aria-sort", "descending");
    expect(contact).toHaveAttribute("aria-sort", "none");
    expect(within(maj!).getByRole("link")).toHaveTextContent("Mise à jour▾, tri décroissant");
    fireEvent.click(within(contact!).getByRole("link", { name: "Contact" }));
    await waitFor(() => expect(router.state.location.search).toBe("?tri=nom&sens=asc"));
    await waitFor(() =>
      expect(within(screen.getByRole("region", { name: "Personnes" })).getAllByRole("columnheader")[0]).toHaveAttribute("aria-sort", "ascending"),
    );
    expect(screen.getByTestId("contacts-tri-nom")).toHaveAttribute("href", "/contacts?tri=nom&sens=desc");
  });

  it("promouvoir en membre : confirmation dans la page, appel, liste relue, annonce, focus sur la personne", async () => {
    const appels = stub();
    renderPage("/contacts");
    await screen.findAllByTestId("contacts-ligne");
    const confirmer = vi.spyOn(window, "confirm");
    const bouton = screen.getByRole("button", { name: /Promouvoir en membre.*Bruno EXEMPLE/ });
    // Annuler (puis Échap) referme et rend le focus au bouton, sans appel.
    fireEvent.click(bouton);
    expect(bouton).toHaveAttribute("aria-expanded", "true");
    let groupe = screen.getByTestId("contact-promouvoir-confirmer");
    expect(groupe).toHaveTextContent("Promouvoir Bruno EXEMPLE en membre adhérent ?");
    expect(document.activeElement).toBe(within(groupe).getByRole("button", { name: "Promouvoir" }));
    fireEvent.click(within(groupe).getByRole("button", { name: "Annuler" }));
    expect(screen.queryByTestId("contact-promouvoir-confirmer")).toBeNull();
    expect(document.activeElement).toBe(bouton);
    fireEvent.click(bouton);
    fireEvent.keyDown(screen.getByTestId("contact-promouvoir-confirmer"), { key: "Escape" });
    expect(document.activeElement).toBe(bouton);
    expect(appels.some((a) => a.url.includes("/portal_access"))).toBe(false);

    fireEvent.click(bouton);
    groupe = screen.getByTestId("contact-promouvoir-confirmer");
    fireEvent.click(within(groupe).getByRole("button", { name: "Promouvoir" }));
    expect(confirmer).not.toHaveBeenCalled();
    await waitFor(() => expect(appels.some((a) => a.url === "/api/v1/contacto/contacts/6/portal_access" && a.method === "POST")).toBe(true));
    expect(await screen.findByTestId("contacts-annonce")).toHaveTextContent("Bruno EXEMPLE est maintenant membre de l'ASBL.");
    await waitFor(() => expect(document.activeElement).toBe(within(screen.getAllByTestId("contacts-ligne")[1]!).getByRole("link", { name: "Bruno EXEMPLE" })));
    expect(within(screen.getAllByTestId("contacts-ligne")[1]!).getByTestId("contact-acces")).toHaveTextContent("Membre ASBL");
  });

  it("une promotion refusée le dit dans une alerte qui prend le focus", async () => {
    stub({ promotion: 422 });
    renderPage("/contacts");
    await screen.findAllByTestId("contacts-ligne");
    fireEvent.click(screen.getByRole("button", { name: /Promouvoir en membre.*Bruno EXEMPLE/ }));
    fireEvent.click(within(screen.getByTestId("contact-promouvoir-confirmer")).getByRole("button", { name: "Promouvoir" }));
    const alerte = await screen.findByRole("alert");
    expect(alerte).toHaveTextContent("Bruno EXEMPLE n'a pas d'e-mail");
    await waitFor(() => expect(document.activeElement).toBe(alerte));
  });

  it("le lien vers l'autre famille rend le focus à l'onglet de la famille ouverte", async () => {
    stub();
    const router = renderPage("/contacts?q=exemple");
    await screen.findAllByTestId("contacts-ligne");
    fireEvent.click(screen.getByTestId("contacts-autre-famille"));
    await waitFor(() => expect(router.state.location.search).toBe("?q=exemple&type=organisation"));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByTestId("contacts-type-organisation")));
  });

  it("l'aperçu : un tiroir sur la liste (?apercu=), la fiche à un clic, fermé il rend le focus", async () => {
    const appels = stub();
    const router = renderPage("/contacts?page=2");
    const lignes = await screen.findAllByTestId("contacts-ligne");
    const oeil = within(lignes[1]!).getByTestId("contact-apercu");
    oeil.focus();
    fireEvent.click(oeil);
    await waitFor(() => expect(router.state.location.search).toBe("?page=2&apercu=6"));
    const tiroir = await trouverDialogue("Bruno EXEMPLE");
    expect(tiroir).toHaveTextContent("bruno@exemple.org");
    expect(tiroir).toHaveTextContent("bénévole");
    expect(within(tiroir).getByRole("link", { name: "Coopérative Exemple" })).toHaveAttribute("href", "/contacts/20");
    expect(within(tiroir).getByRole("link", { name: "Ouvrir la fiche" })).toHaveAttribute("href", "/contacts/6");
    expect(within(tiroir).getByRole("link", { name: "Modifier" })).toHaveAttribute("href", "/contacts/6/modifier");
    // La liste n'est pas relue pour l'aperçu.
    expect(appels.filter((a) => a.url.includes("apercu"))).toHaveLength(0);

    fireEvent.click(within(tiroir).getByRole("button", { name: "Fermer l'aperçu" }));
    await waitFor(() => expect(router.state.location.search).toBe("?page=2"));
    expect(screen.queryByRole("dialog")).toBeNull();
    await waitFor(() => expect(document.activeElement).toBe(oeil));
  });

  it("au-delà du plafond de l'export, l'écran le dit au lieu d'offrir le lien", async () => {
    stub({ exportMax: 2 });
    renderPage("/contacts");
    await screen.findAllByTestId("contacts-ligne");
    expect(screen.queryByRole("link", { name: "Exporter en CSV" })).toBeNull();
    expect(screen.getByTestId("contacts-export-limite")).toHaveTextContent("L'export CSV est limité à 2 contacts");
  });
});
