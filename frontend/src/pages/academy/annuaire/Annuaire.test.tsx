import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../../app/App";
import type { Formateurs, Identite, Lieux, Participants, Reseau } from "../../../api/academyAnnuaire";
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
const CADRE = {
  onglets: [
    onglet("activities", "Activités", "/app/academy"),
    onglet("tasks", "Tâches", "/academio/tasks"),
    onglet("contacts", "Annuaire", "/app/academy/directory"),
  ],
  sous_onglets: [
    onglet("participants", "Participant·es", "/app/academy/directory"),
    onglet("facilitators", "Formateur·rices", "/app/academy/directory/trainers"),
    onglet("venues", "Lieux", "/app/academy/directory/venues"),
    onglet("directory", "Réseau Academy", "/app/academy/directory/network"),
  ],
};

const identite = (id: number, nom: string, ligne: string | null = null): Identite => ({
  id, nom, initiales: nom.split(" ").map((m) => m[0]).join(""), organisation: false, ligne, url: `/app/academy/contacts/${id}`,
});

const PARTICIPANTS: Participants = {
  ...CADRE, total: 2, page: 1, pages: 2,
  filtres: {
    q: "", type_id: null, session_id: null,
    types: [{ id: 1, nom: "Taille" }, { id: 2, nom: "Greffe" }],
    sessions: [
      { id: 10, nom: "Concevoir sa forêt comestible", du: "2027-03-06" },
      { id: 11, nom: "Taille d'hiver", du: null },
      { id: 12, nom: "Greffe de printemps", du: "2027-04-10" },
    ],
  },
  personnes: [
    {
      contact: identite(5, "Alice EXEMPLE", "alice@exemple.org"),
      activites: [{ id: 10, nom: "Concevoir sa forêt comestible", url: "/participant_lists/3/overview" }, { id: 11, nom: "Taille d'hiver", url: "/participant_lists/4/overview" }],
      activites_en_plus: 2, retours: 3, solde_du_cents: 6000, membre_asbl: true, derniere_visite: "2026-09-14",
    },
    { contact: identite(6, "Bruno EXEMPLE"), activites: [], activites_en_plus: 0, retours: 0, solde_du_cents: 0, membre_asbl: false, derniere_visite: null },
  ],
};

const FORMATEURS: Formateurs = {
  ...CADRE, total: 1, page: 1, pages: 1, actions: { ajouter: "/app/academy/contacts/new?role=facilitator" },
  personnes: [{
    contact: identite(7, "Chloé EXEMPLE"),
    prochaine: { id: 10, nom: "Concevoir sa forêt comestible", url: "/participant_lists/3/overview", du: "2027-03-06", au: "2027-03-07" },
    a_venir: 1, passees: 2, types: [{ id: 1, nom: "Taille", couleur: "#EF4444" }],
  }],
};

const LIEUX: Lieux = {
  ...CADRE, actions: { ajouter: "/app/academy/settings/venues?new=1" },
  lieux: [{ id: 3, nom: "Ferme d'Ahinvaux", prochaine: null, a_venir: 0, passees: 1, fiche_url: "/app/academy/settings/venues/3" }],
};

const reseau = (q = ""): Reseau => ({
  ...CADRE, total: 1, page: 1, pages: 1, actions: { ajouter: "/app/academy/contacts/new" },
  filtres: { q, tag_id: null, etiquettes: [{ id: 4, nom: "lieu de formation" }] },
  contacts: [{ contact: identite(8, "Denis EXEMPLE"), etiquettes: ["lieu de formation"], membre_asbl: false, derniere_visite: null, commentaires: 2 }],
  hors_annuaire: q
    ? { total: 1, contacts: [{ id: 9, nom: "Eva EXEMPLE", initiales: "EE", organisation: false, email: "eva@exemple.org", telephone: null, etiquettes: [] }], creer_url: `/app/academy/contacts/new?q=${q}` }
    : null,
});

function stub({ grants = ["academio"], statut = 200 }: { grants?: string[]; statut?: number } = {}) {
  const appels: { url: string; method: string }[] = [];
  let ajoute = false;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      appels.push({ url, method: init?.method ?? "GET" });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (statut !== 200 && url.includes("/my/academy/directory/")) return ok({ error: { code: "insufficient_scope" } }, statut);
      if (url.includes("/network/9/add")) {
        ajoute = true;
        return ok({ contact: { id: 9, nom: "Eva EXEMPLE" }, message: "Eva EXEMPLE est maintenant dans le Réseau Academy." });
      }
      if (url.includes("/directory/participants")) {
        const p = new URL(url, "http://x").searchParams;
        const nombre = (cle: string) => (p.get(cle) ? Number(p.get(cle)) : null);
        return ok({ academy_annuaire: { ...PARTICIPANTS, page: nombre("page") ?? 1, filtres: { ...PARTICIPANTS.filtres, q: p.get("q") ?? "", type_id: nombre("type_id"), session_id: nombre("session_id") } } });
      }
      if (url.includes("/directory/trainers")) return ok({ academy_annuaire: FORMATEURS });
      if (url.includes("/directory/venues")) return ok({ academy_annuaire: LIEUX });
      if (url.includes("/directory/network")) {
        const q = new URL(url, "http://x").searchParams.get("q") ?? "";
        const r = reseau(q);
        if (ajoute) r.contacts.push({ contact: identite(9, "Eva EXEMPLE", "eva@exemple.org"), etiquettes: [], membre_asbl: false, derniere_visite: null, commentaires: 0 });
        return ok({ academy_annuaire: r });
      }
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

describe("Academy, Annuaire", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("Participant·es : pas de fil d'Ariane, onglets, et les champs de la v1 sur chaque ligne", async () => {
    stub();
    renderPage("/academy/directory");
    const lignes = await screen.findAllByTestId("participant");
    expect(screen.queryByRole("navigation", { name: "Fil d'Ariane" })).not.toBeInTheDocument();
    expect(within(screen.getByRole("navigation", { name: "Sections de l'Academy" })).getByRole("link", { name: "Annuaire" })).toHaveAttribute("aria-current", "page");
    const sous = screen.getByRole("navigation", { name: "Annuaire" });
    expect(within(sous).getAllByRole("link").map((l) => l.textContent)).toEqual(["Participant·es", "Formateur·rices", "Lieux", "Réseau Academy"]);
    expect(within(sous).getByRole("link", { name: "Participant·es" })).toHaveAttribute("aria-current", "page");

    const alice = lignes[0]!;
    expect(within(alice).getByRole("link", { name: "Alice EXEMPLE" })).toHaveAttribute("href", "/academy/contacts/5");
    expect(alice).toHaveTextContent("alice@exemple.org");
    expect(within(alice).getByRole("link", { name: "Taille d'hiver" })).toHaveAttribute("href", "/participant_lists/4/overview");
    expect(within(alice).getByTestId("participant-activites")).toHaveTextContent("+2 autres");
    expect(within(alice).getByTestId("participant-retours")).toHaveTextContent("3");
    expect(within(alice).getByTestId("participant-solde").textContent).toMatch(/60,00\s€/);
    expect(within(alice).getByTestId("contact-asbl")).toHaveTextContent("Membre");
    expect(within(alice).getByTestId("contact-my-semisto")).toHaveTextContent("14 sept. 2026");
    const bruno = lignes[1]!;
    expect(within(bruno).getByTestId("participant-solde")).toHaveTextContent("Rien");
    expect(within(bruno).getByTestId("contact-asbl")).toHaveTextContent("Non");
    expect(within(bruno).getByTestId("contact-my-semisto")).toHaveTextContent("Jamais connecté·e");

    expect(screen.getByTestId("participants-compte")).toHaveTextContent("2 personnes");
    expect(screen.getByRole("link", { name: "Suivant" })).toHaveAttribute("href", "/academy/directory?page=2");
    expect(screen.getByRole("region", { name: "Participant·es" })).toHaveAttribute("tabindex", "0");
  });

  it("la pagination garde ses deux gestes ; changer de page met le focus au tableau et annonce la page", async () => {
    stub();
    const router = renderPage("/academy/directory");
    await screen.findAllByTestId("participant");
    const pagination = screen.getByRole("navigation", { name: "Pagination" });
    expect(within(pagination).getByText("Précédent")).toHaveAttribute("aria-disabled", "true");
    expect(within(pagination).queryByRole("link", { name: "Précédent" })).toBeNull();

    fireEvent.click(within(pagination).getByRole("link", { name: "Suivant" }));
    await waitFor(() => expect(router.state.location.search).toBe("?page=2"));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("region", { name: "Participant·es" })));
    expect(screen.getByTestId("pagination-annonce")).toHaveTextContent("Page 2 sur 2");
    const apres = screen.getByRole("navigation", { name: "Pagination" });
    expect(within(apres).getByText("Suivant")).toHaveAttribute("aria-disabled", "true");
    expect(within(apres).getByRole("link", { name: "Précédent" })).toHaveAttribute("href", "/academy/directory");
  });

  it("le filtre par session se cherche en tapant, se choisit au clavier, et part dans la requête", async () => {
    const appels = stub();
    const router = renderPage("/academy/directory?page=2");
    await screen.findAllByTestId("participant");
    const champ = screen.getByRole("combobox", { name: "Filtrer par session" });
    expect(champ).toHaveValue("Toutes les sessions");
    champ.focus();
    fireEvent.change(champ, { target: { value: "greffe" } });
    const liste = screen.getByRole("listbox", { name: "Filtrer par session" });
    expect(within(liste).getAllByRole("option").map((o) => o.textContent)).toEqual(["Greffe de printemps · 10 avr. 2027"]);
    fireEvent.keyDown(champ, { key: "Enter" });
    await waitFor(() => expect(router.state.location.search).toBe("?session_id=12"));
    await waitFor(() => expect(appels.some((a) => a.url.includes("/directory/participants?session_id=12"))).toBe(true));
    expect(document.activeElement).toBe(champ);

    // Sans accents ni majuscules : « foret » trouve « forêt comestible ».
    fireEvent.change(champ, { target: { value: "FORET" } });
    expect(within(liste).getAllByRole("option")).toHaveLength(1);
    fireEvent.keyDown(champ, { key: "Escape" });
    expect(liste).not.toBeVisible();
  });

  it("la recherche part en tapant ; Réinitialiser vide les filtres et rend le focus à la recherche", async () => {
    stub();
    const router = renderPage("/academy/directory?type_id=1");
    await screen.findAllByTestId("participant");
    expect(screen.getByRole("combobox", { name: "Filtrer par type d'activité" })).toHaveValue("Taille");
    fireEvent.change(screen.getByTestId("participants-q"), { target: { value: "alice" } });
    await waitFor(() => expect(router.state.location.search).toBe("?type_id=1&q=alice"), { timeout: 4000 });

    fireEvent.click(await screen.findByRole("button", { name: "Réinitialiser" }, { timeout: 4000 }));
    await waitFor(() => expect(router.state.location.search).toBe(""));
    expect(document.activeElement).toBe(screen.getByTestId("participants-q"));
    await waitFor(() => expect(screen.queryByRole("button", { name: "Réinitialiser" })).toBeNull());
    expect((screen.getByTestId("participants-q") as HTMLInputElement).value).toBe("");
  });

  it("sans la lentille : ni requête ni liste, l'accès est réservé ; un 403 du serveur aussi", async () => {
    const appels = stub({ grants: [] });
    renderPage("/academy/directory/network");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
    expect(appels.some((a) => a.url.includes("/directory/"))).toBe(false);
    cleanup();
    vi.unstubAllGlobals();

    stub({ statut: 403 });
    renderPage("/academy/directory/venues");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
  });

  it("Formateur·rices : prochaine session, sessions animées, types ; l'ajout ouvre le formulaire React", async () => {
    stub();
    renderPage("/academy/directory/trainers");
    const ligne = (await screen.findAllByTestId("formateur"))[0]!;
    expect(within(ligne).getByRole("link", { name: "Concevoir sa forêt comestible" })).toHaveAttribute("href", "/participant_lists/3/overview");
    expect(within(ligne).getByTestId("formateur-prochaine")).toHaveTextContent("6 au 7 mars 2027");
    expect(within(ligne).getByTestId("formateur-animees")).toHaveTextContent("1 à venir · 2 passées");
    expect(ligne).toHaveTextContent("Taille");
    expect(screen.getByRole("link", { name: "Ajouter un·e formateur·rice" })).toHaveAttribute("href", "/academy/contacts/new?role=facilitator");
    expect(screen.getByTestId("formateurs-compte")).toHaveTextContent("1 formateur·rice");
  });

  it("Lieux : la prochaine session, l'historique et la fiche du lieu (v1)", async () => {
    stub();
    renderPage("/academy/directory/venues");
    const ligne = (await screen.findAllByTestId("lieu"))[0]!;
    expect(within(ligne).getByTestId("lieu-prochaine")).toHaveTextContent("Aucune à venir");
    expect(within(ligne).getByTestId("lieu-sessions")).toHaveTextContent("rien à venir · 1 passée");
    expect(within(ligne).getByRole("link", { name: /Fiche du lieu\s*Ferme d'Ahinvaux/ })).toHaveAttribute("href", "/academy/settings/venues/3");
    expect(screen.getByRole("link", { name: "Nouveau lieu" })).toHaveAttribute("href", "/academy/settings/venues?new=1");
  });

  it("Réseau Academy : la recherche montre les autres contacts du hub ; Ajouter à Academy annonce et place le focus sur la personne", async () => {
    const appels = stub();
    renderPage("/academy/directory/network?q=eva");
    const section = await screen.findByTestId("hors-annuaire");
    const denis = screen.getAllByTestId("reseau-contact")[0]!;
    expect(within(denis).getByTestId("contact-commentaires")).toHaveTextContent("2");
    expect(denis).toHaveTextContent("lieu de formation");
    expect(within(section).getByText("eva@exemple.org")).toBeInTheDocument();
    const nouveau = screen.getByRole("link", { name: "Nouveau contact" });
    expect(nouveau).toHaveAttribute("href", "/academy/contacts/new");
    expect(nouveau).toHaveClass("bg-vert-action", "rounded-icone");
    expect(nouveau).not.toHaveClass("bg-encre");
    expect(within(section).getByRole("link", { name: "Créer « eva »" })).toHaveAttribute("href", "/academy/contacts/new?q=eva");

    const bouton = within(section).getByRole("button", { name: /Ajouter à Academy\s*: Eva EXEMPLE/ });
    fireEvent.click(bouton);
    await waitFor(() => expect(screen.getByTestId("reseau-annonce")).toHaveTextContent("Eva EXEMPLE est maintenant dans le Réseau Academy."));
    expect(appels.some((a) => a.url.endsWith("/my/academy/directory/network/9/add") && a.method === "POST")).toBe(true);
    await waitFor(() => expect(document.activeElement?.closest("[data-testid=reseau-contact]")).not.toBeNull());
    expect(document.activeElement).toHaveTextContent("Eva EXEMPLE");

  });
});
