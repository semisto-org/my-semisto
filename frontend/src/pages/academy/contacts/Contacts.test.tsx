import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../../app/App";
import type { FicheContact, FormulaireContact, RegistreTva } from "../../../api/academyContact";
import { repondreSommaireVide } from "../../../test/sommaireVide";
import { attendreFocus } from "../../../test/attentes";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const ONGLETS = [
  { cle: "activities", libelle: "Activités", url: "/app/academy" },
  { cle: "contacts", libelle: "Annuaire", url: "/app/academy/directory" },
];

const fiche = (commentaires: FicheContact["commentaires"] = []): FicheContact => ({
  onglets: ONGLETS,
  contact: {
    id: 5, nom: "Alice EXEMPLE", initiales: "AE", organisation: false, email: "alice@exemple.org", telephone: "0470 00 00 00",
    tva: null, linkedin: null, region: "Namur", derniere_visite: { le: null, libelle: "Jamais" }, stage: null,
    adhesion_declinee: "A décliné l'adhésion le 3 oct. 2026", etiquettes: ["academy", "Botanique"],
    liees: { titre: "Organisations liées", contacts: [{ id: 8, nom: "Ferme Exemple", url: null }, { id: 9, nom: "Asbl Exemple", url: "/app/academy/contacts/9" }] },
    notes_html: "<div>Préfère le <strong>matin</strong></div>", modifier_url: "/app/academy/contacts/5/edit",
  },
  historique: {
    suivies: [
      {
        session: { id: 3, nom: "Concevoir sa forêt comestible", url: "/app/academy/sessions/30" }, du: "2026-12-12", au: "2026-12-13",
        statut: "registered", statut_libelle: "inscrit·e", retours: 2, paye_cents: 3000, reste_cents: 6000,
        echeancier: [
          { id: 1, montant_cents: 3000, echeance: "2026-11-20", libelle: "Acompte", etat: "paid", etat_libelle: "Payée" },
          { id: 2, montant_cents: 6000, echeance: "2027-01-10", libelle: "Solde", etat: "upcoming", etat_libelle: "À venir" },
        ],
        encaisser_url: "/participant_lists/30?collect=77#participant-77",
      },
      {
        session: { id: 4, nom: "Taille d'hiver", url: "/app/academy/sessions/40" }, du: null, au: null,
        statut: "confirmed", statut_libelle: "confirmé·e", retours: 0, paye_cents: 0, reste_cents: 4000, echeancier: null,
        encaisser_url: "/participant_lists/40?collect=78#participant-78",
      },
    ],
    animees: [{ id: 6, nom: "Greffe", url: "/app/academy/sessions/60", du: "2027-02-01", au: null }],
  },
  bookmarked: false,
  commentable: true,
  commentaires,
  activite: [{ id: 1, acteur: "Léa Martin", action: "a commenté", le: "2026-11-30T10:00:00Z" }],
});

const FORMULAIRE: FormulaireContact = {
  onglets: ONGLETS,
  titre: "Ajouter un·e formateur·rice",
  role: "facilitator",
  aide: "La fiche entre dans le Réseau Academy avec l'étiquette « formateur·rice » : elle apparaît tout de suite parmi les Formateur·rices.",
  retour: { libelle: "Formateur·rices", url: "/app/academy/directory/trainers" },
  valeurs: { kind: "person", organisation_name: "", first_name: "Zoé", last_name: "Exemple", email: "", phone: "", tag_list: "academy, formateur·rice" },
  etiquettes_du_hub: ["academy", "Botanique", "formateur·rice"],
};

const EDITION: FormulaireContact = {
  onglets: ONGLETS,
  titre: "Modifier le contact",
  role: null,
  aide: "",
  retour: { libelle: "Alice EXEMPLE", url: "/app/academy/contacts/5" },
  contact_id: 5,
  valeurs: {
    kind: "person", organisation_name: "", first_name: "Alice", last_name: "Exemple", email: "alice@exemple.org", phone: "0470 00 00 00",
    tag_list: "academy, Botanique", vat_number: "", street: "Rue Exemple 1", postal_code: "5000", city: "Namur", country: "BE",
    linkedin_url: "", region: "Namur", internship_invited: true, send_internship_invitation: false,
  },
  notes_html: "<div>Préfère le <strong>matin</strong></div>",
  organisations: [{ id: 8, nom: "Ferme Exemple" }, { id: 9, nom: "Asbl Exemple" }],
  organisations_liees: [8],
  etiquettes_du_hub: ["academy", "Botanique"],
};

const REGISTRE: RegistreTva = {
  vat_number: "BE0790631657", found: true, name: "Exemple SRL", street: "Rue du Registre 2", postal_code: "5530", city: "Yvoir", country: "BE",
  peppol: true, peppol_address: "0208:0790631657",
};

type Appel = { url: string; method: string; body: unknown };

function stub({
  grants = ["academio"],
  creer = 201,
  commenter = 201,
  statut = 200,
  modifier = 200,
  edition = EDITION,
  registre = REGISTRE,
}: { grants?: string[]; creer?: number; commenter?: number; statut?: number; modifier?: number; edition?: FormulaireContact; registre?: RegistreTva } = {}) {
  const appels: Appel[] = [];
  let commentaires: FicheContact["commentaires"] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      const body = init?.body ? JSON.parse(String(init.body)) : undefined;
      appels.push({ url, method, body });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (statut !== 200 && url.includes("/my/academy/contacts")) return ok({ error: { code: statut === 403 ? "insufficient_scope" : "not_found" } }, statut);
      if (url.includes("/my/academy/contacts/new")) return ok({ academy_contact_form: FORMULAIRE });
      if (url.includes("/my/academy/contacts/vat?")) return ok({ vat_lookup: registre });
      if (url.endsWith("/my/academy/contacts/5/edit")) return ok({ academy_contact_form: edition });
      if (url.endsWith("/my/academy/contacts/5") && method === "PATCH") {
        if (modifier === 422) return ok({ error: { code: "invalid", messages: ["Email n'est pas valide"], champs: { email: ["Email n'est pas valide"] } } }, 422);
        return ok({ contact: { id: 5, nom: "Alice EXEMPLE", url: "/app/academy/contacts/5" }, message: "Contact mis à jour." });
      }
      if (url.endsWith("/my/academy/contacts") && method === "POST") {
        if (creer === 4220) return ok({ error: { code: "invalid", messages: ["Organisation doit être rempli(e)"], champs: { organisation_name: ["Organisation doit être rempli(e)"] } } }, 422);
        if (creer === 422) return ok({ error: { code: "invalid", messages: ["Email est déjà utilisé"], champs: { email: ["Email est déjà utilisé"] } } }, 422);
        return ok({ contact: { id: 12, nom: "Zoé EXEMPLE", url: "/app/academy/contacts/12" }, message: "Contact créé." }, 201);
      }
      if (url.endsWith("/comments") && method === "POST") {
        if (commenter !== 201) return ok({ error: { code: "invalid" } }, commenter);
        commentaires = [{ id: 50, auteur: { id: 1, nom: "Léa Martin" }, cree_le: "2026-12-01T09:00:00Z", body_html: body.body }];
        return ok({ commentaire: commentaires[0], message: "Commentaire ajouté." }, 201);
      }
      const m = url.match(/\/my\/academy\/contacts\/(\d+)$/);
      if (m) {
        const f = fiche(commentaires);
        if (m[1] === "12") return ok({ academy_contact: { ...f, contact: { ...f.contact, id: 12, nom: "Zoé EXEMPLE" } } });
        return ok({ academy_contact: f });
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

describe("Academy, fiche d'un contact", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le fil d'Ariane, l'identité, les coordonnées et les liens de la v1", async () => {
    stub();
    renderPage("/academy/contacts/5");
    expect(await screen.findByRole("heading", { level: 1, name: "Alice EXEMPLE" })).toBeInTheDocument();
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: "Academy" })).toHaveAttribute("href", "/academy");
    expect(within(ariane).getByRole("link", { name: "Annuaire" })).toHaveAttribute("href", "/academy/directory");
    expect(within(ariane).getByText("Alice EXEMPLE")).toHaveAttribute("aria-current", "page");
    expect(screen.getByText("Personne")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "alice@exemple.org" })).toHaveAttribute("href", "mailto:alice@exemple.org");
    expect(screen.getByRole("link", { name: "0470 00 00 00" })).toHaveAttribute("href", "tel:0470000000");
    expect(screen.getByText("Namur")).toBeInTheDocument();
    expect(screen.getByTestId("derniere-visite")).toHaveTextContent("Dernière connexion à My SemistoJamais");
    expect(screen.getByText("A décliné l'adhésion le 3 oct. 2026")).toBeInTheDocument();
    expect(within(screen.getByRole("list", { name: "Étiquettes" })).getAllByRole("listitem").map((l) => l.textContent)).toEqual(["academy", "Botanique"]);
    expect(screen.getByText("Ferme Exemple").closest("a")).toBeNull();
    expect(screen.getByRole("link", { name: "Asbl Exemple" })).toHaveAttribute("href", "/academy/contacts/9");
    expect(screen.getByText("matin").tagName).toBe("STRONG");
    expect(screen.getByRole("link", { name: "Modifier" })).toHaveAttribute("href", "/academy/contacts/5/edit");
    expect(screen.queryByRole("button", { name: /Supprimer|Fusionner/ })).toBeNull();
  });

  it("l'historique : sessions suivies (statut, retours, payé, reste, échéancier) et animées", async () => {
    stub();
    renderPage("/academy/contacts/5");
    const suivies = await screen.findAllByTestId("suivie");
    expect(suivies).toHaveLength(2);
    const [focus, taille] = suivies as [HTMLElement, HTMLElement];
    expect(within(focus).getByRole("link", { name: "Concevoir sa forêt comestible" })).toHaveAttribute("href", "/academy/sessions/30");
    expect(focus).toHaveTextContent("inscrit·e · 2 retours");
    expect(focus).toHaveTextContent(/Payé 30,00\s€/);
    expect(focus).toHaveTextContent(/Reste 60,00\s€/);
    const echeances = within(within(focus).getByTestId("echeancier")).getAllByRole("listitem");
    expect(echeances[0]).toHaveTextContent(/30,00\s€ · 20 nov\. · Acompte, Payée/);
    expect(echeances[1]).toHaveTextContent(/À venir/);
    expect(within(focus).getByRole("link", { name: "Gérer dans la formation" })).toHaveAttribute("href", "/participant_lists/30?collect=77#participant-77");
    expect(taille).toHaveTextContent("date à fixer · confirmé·e");
    expect(within(taille).getByRole("link", { name: "Proposer un échéancier" })).toBeInTheDocument();
    expect(within(screen.getByTestId("animee")).getByRole("link", { name: "Greffe" })).toHaveAttribute("href", "/academy/sessions/60");
  });

  it("commenter : vide refusé sans appel, puis publié, annoncé, et le focus va au commentaire", async () => {
    const appels = stub();
    renderPage("/academy/contacts/5");
    await screen.findByRole("heading", { level: 1, name: "Alice EXEMPLE" });
    expect(screen.getByText("Aucun commentaire.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Commenter" }));
    expect(screen.getByRole("alert")).toHaveTextContent("Écris ton commentaire avant de le publier.");
    expect(document.activeElement).toBe(screen.getByLabelText("Ajouter un commentaire"));
    expect(appels.some((a) => a.method === "POST")).toBe(false);

    const champ = screen.getByLabelText("Ajouter un commentaire");
    champ.innerHTML = "<p>Rappeler en mars</p>";
    fireEvent.input(champ);
    fireEvent.click(screen.getByRole("button", { name: "Commenter" }));
    await waitFor(() => expect(screen.getByText("Rappeler en mars")).toBeInTheDocument());
    const post = appels.find((a) => a.method === "POST");
    expect(post?.url).toBe("/api/v1/my/academy/contacts/5/comments");
    expect(post?.body).toEqual({ body: "<p>Rappeler en mars</p>" });
    await waitFor(() => expect(document.activeElement).toBe(screen.getByText("Rappeler en mars").closest("li")));
    expect(screen.getByText("Commentaire ajouté.")).toBeInTheDocument();
    expect(screen.getByLabelText("Ajouter un commentaire").textContent).toBe("");
  });

  it("un échec de commentaire garde le texte et le dit", async () => {
    stub({ commenter: 500 });
    renderPage("/academy/contacts/5");
    await screen.findByRole("heading", { level: 1, name: "Alice EXEMPLE" });
    const champ = screen.getByLabelText("Ajouter un commentaire");
    champ.innerHTML = "<p>Un mot</p>";
    fireEvent.input(champ);
    fireEvent.click(screen.getByRole("button", { name: "Commenter" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Ton texte est gardé.");
    expect(screen.getByLabelText("Ajouter un commentaire")).toHaveTextContent("Un mot");
  });

  it("sans la lentille, ou un contact hors de l'Academy : un message, rien d'autre", async () => {
    const appels = stub({ grants: [] });
    renderPage("/academy/contacts/5");
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
    expect(appels.some((a) => a.url.includes("/my/academy/contacts"))).toBe(false);
    cleanup();
    vi.unstubAllGlobals();

    stub({ statut: 404 });
    renderPage("/academy/contacts/5");
    expect(await screen.findByRole("heading", { name: "Contact introuvable" })).toBeInTheDocument();
  });
});

describe("Academy, nouveau contact", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("« Ajouter un·e formateur·rice » : le fil, les étiquettes posées, la recherche reprise", async () => {
    const appels = stub();
    renderPage("/academy/contacts/new?role=facilitator&q=Zo%C3%A9+Exemple");
    expect(await screen.findByRole("heading", { level: 1, name: "Ajouter un·e formateur·rice" })).toBeInTheDocument();
    expect(appels.some((a) => a.url.includes("/my/academy/contacts/new?role=facilitator&q=Zo%C3%A9+Exemple"))).toBe(true);
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: "Formateur·rices" })).toHaveAttribute("href", "/academy/directory/trainers");
    expect(screen.getByLabelText("Prénom")).toHaveValue("Zoé");
    expect(screen.getByLabelText("Nom")).toHaveValue("Exemple");
    expect(screen.getByLabelText("Étiquettes")).toHaveValue("academy, formateur·rice");
    expect(screen.getByText(/elle apparaît tout de suite parmi les Formateur·rices/)).toBeInTheDocument();
    expect(screen.queryByLabelText("Organisation")).toBeNull();

    // Changer de type ne part pas au serveur : il montre les champs d'une organisation.
    fireEvent.change(screen.getByLabelText("Type de contact"), { target: { value: "organisation" } });
    expect(screen.getByLabelText("Organisation")).toBeInTheDocument();
    expect(screen.queryByLabelText("Prénom")).toBeNull();
    expect(appels.some((a) => a.method === "POST")).toBe(false);
  });

  it("créer : le corps de la v1, puis la fiche s'ouvre, annoncée, le focus au titre", async () => {
    const appels = stub();
    renderPage("/academy/contacts/new?role=facilitator");
    await screen.findByRole("heading", { level: 1, name: "Ajouter un·e formateur·rice" });
    fireEvent.change(screen.getByLabelText("Email"), { target: { value: "zoe@exemple.org" } });
    fireEvent.change(screen.getByLabelText("Notes"), { target: { value: "Vue au salon" } });
    fireEvent.click(screen.getByRole("button", { name: "Créer le contact" }));
    expect(await screen.findByRole("heading", { level: 1, name: "Zoé EXEMPLE" })).toBeInTheDocument();
    const post = appels.find((a) => a.method === "POST");
    expect(post?.url).toBe("/api/v1/my/academy/contacts");
    expect(post?.body).toMatchObject({
      contact: { kind: "person", first_name: "Zoé", last_name: "Exemple", email: "zoe@exemple.org", tag_list: "academy, formateur·rice", notes: "<p>Vue au salon</p>" },
    });
    expect((post?.body as { contact: Record<string, unknown> }).contact).not.toHaveProperty("organisation_name");
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { level: 1, name: "Zoé EXEMPLE" })));
    // Le Shell dit le message de la v1, une seule fois, et l'historique ne le garde pas.
    expect(screen.getByTestId("message-navigation")).toHaveTextContent("Contact créé.");
    expect(screen.getAllByText("Contact créé.")).toHaveLength(1);
  });

  it("un refus du serveur : l'erreur sous le champ, le focus sur lui, la saisie gardée", async () => {
    stub({ creer: 422 });
    renderPage("/academy/contacts/new");
    await screen.findByRole("heading", { level: 1 });
    fireEvent.change(screen.getByLabelText("Email"), { target: { value: "zoe@exemple.org" } });
    fireEvent.click(screen.getByRole("button", { name: "Créer le contact" }));
    expect(await screen.findByText("Le contact n'est pas créé : corrige ce qui est indiqué.")).toBeInTheDocument();
    const email = screen.getByLabelText("Email");
    await waitFor(() => expect(document.activeElement).toBe(email));
    expect(email).toHaveAttribute("aria-invalid", "true");
    expect(email).toHaveAccessibleDescription("Email est déjà utilisé");
    expect(email).toHaveValue("zoe@exemple.org");
  });

  it("une erreur sur un champ que l'écran ne montre pas se lit dans le résumé, qui prend le focus", async () => {
    stub({ creer: 4220 });
    renderPage("/academy/contacts/new");
    await screen.findByRole("heading", { level: 1 });
    fireEvent.click(screen.getByRole("button", { name: "Créer le contact" }));
    const resume = await screen.findByRole("alert");
    expect(resume).toHaveTextContent("Organisation doit être rempli(e)");
    await waitFor(() => expect(document.activeElement).toBe(resume));
    expect(screen.queryByLabelText("Organisation")).toBeNull();
  });

  it("modifier : le formulaire pré-rempli, rien ne part avant le bouton, puis la fiche s'ouvre et l'annonce", async () => {
    const appels = stub();
    const router = renderPage("/academy/contacts/5");
    fireEvent.click(await screen.findByRole("link", { name: "Modifier" }));
    expect(await screen.findByRole("heading", { level: 1, name: "Modifier le contact" })).toBeInTheDocument();
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: "Alice EXEMPLE" })).toHaveAttribute("href", "/academy/contacts/5");
    expect(screen.getByLabelText("Prénom")).toHaveValue("Alice");
    expect(screen.getByLabelText("Localité")).toHaveValue("Namur");
    expect(screen.getByLabelText("Étiquettes")).toHaveValue("academy, Botanique");
    expect(screen.getByRole("checkbox", { name: "Activer la possibilité de marquer son intérêt pour un stage" })).toBeChecked();
    const liees = screen.getByRole("group", { name: "Organisations liées" });
    expect(within(liees).getByRole("checkbox", { name: "Ferme Exemple" })).toBeChecked();
    expect(within(liees).getByText("1 organisation liée.")).toBeInTheDocument();

    fireEvent.change(screen.getByLabelText("Téléphone"), { target: { value: "0471 11 11 11" } });
    fireEvent.click(within(liees).getByRole("checkbox", { name: "Ferme Exemple" }));
    fireEvent.click(within(liees).getByRole("checkbox", { name: "Asbl Exemple" }));
    fireEvent.change(screen.getByLabelText("Nouvelles organisations"), { target: { value: "Coop Exemple" } });
    expect(appels.some((a) => a.method === "PATCH")).toBe(false);

    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/contacts/5"));
    const patch = appels.find((a) => a.method === "PATCH")!;
    expect(patch.url).toBe("/api/v1/my/academy/contacts/5");
    expect(patch.body).toMatchObject({
      contact: {
        kind: "person", first_name: "Alice", phone: "0471 11 11 11", street: "Rue Exemple 1", tag_list: "academy, Botanique",
        internship_invited: true, send_internship_invitation: false, organisation_ids: [9], new_organisation_names: "Coop Exemple",
        notes: "<div>Préfère le <strong>matin</strong></div>",
      },
    });
    expect(await screen.findByText("Contact mis à jour.")).toBeInTheDocument();
    await attendreFocus("heading", { level: 1, name: "Alice EXEMPLE" });
  });

  it("modifier : avec un filtre, décocher une organisation liée qui n'y correspond pas la garde sous le focus jusqu'au prochain filtre", async () => {
    const organisations = ["Ferme Exemple", "Asbl Exemple", "Coop Alpha", "Coop Beta", "Coop Gamma", "Coop Delta", "Coop Epsilon", "Coop Zeta", "Coop Eta"].map(
      (nom, i) => ({ id: 20 + i, nom }),
    );
    stub({ edition: { ...EDITION, organisations, organisations_liees: [20] } });
    renderPage("/academy/contacts/5/edit");
    const liees = await screen.findByRole("group", { name: "Organisations liées" });
    const filtre = within(liees).getByLabelText("Filtrer les organisations");
    fireEvent.change(filtre, { target: { value: "coop" } });
    // La liée reste visible malgré le filtre.
    const ferme = within(liees).getByRole("checkbox", { name: "Ferme Exemple" });
    ferme.focus();
    fireEvent.click(ferme);
    expect(ferme).not.toBeChecked();
    expect(ferme).toBeInTheDocument();
    expect(ferme).toHaveFocus();
    expect(document.activeElement).not.toBe(document.body);
    // Au changement suivant du filtre, elle s'en va.
    fireEvent.change(filtre, { target: { value: "coop a" } });
    expect(within(liees).queryByRole("checkbox", { name: "Ferme Exemple" })).toBeNull();
  });

  it("modifier une organisation : ni organisations liées, ni champs d'une personne qui partent (ils restent en base)", async () => {
    const appels = stub({ edition: { ...EDITION, valeurs: { ...EDITION.valeurs, kind: "organisation", organisation_name: "Ferme Exemple" }, organisations: [], organisations_liees: [] } });
    renderPage("/academy/contacts/5/edit");
    expect(await screen.findByLabelText("Organisation")).toHaveValue("Ferme Exemple");
    expect(screen.queryByRole("group", { name: "Organisations liées" })).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(appels.some((a) => a.method === "PATCH")).toBe(true));
    const corps = (appels.find((a) => a.method === "PATCH")!.body as { contact: Record<string, unknown> }).contact;
    expect(corps).toMatchObject({ kind: "organisation", organisation_name: "Ferme Exemple" });
    // Ni effacés ni envoyés : la v1 garde ce que l'écran ne montre pas.
    for (const champ of ["first_name", "last_name", "linkedin_url", "region", "internship_invited", "send_internship_invitation", "organisation_ids"]) {
      expect(corps).not.toHaveProperty(champ);
    }
  });

  it("modifier une personne : le nom d'organisation gardé en base ne part pas", async () => {
    const appels = stub({ edition: { ...EDITION, valeurs: { ...EDITION.valeurs, organisation_name: "Ancienne Raison Sociale" } } });
    renderPage("/academy/contacts/5/edit");
    await screen.findByLabelText("Prénom");
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(appels.some((a) => a.method === "PATCH")).toBe(true));
    const corps = (appels.find((a) => a.method === "PATCH")!.body as { contact: Record<string, unknown> }).contact;
    expect(corps).toMatchObject({ kind: "person", first_name: "Alice", region: "Namur" });
    expect(corps).not.toHaveProperty("organisation_name");
  });

  it("modifier : des notes avec une vidéo brute se lisent ici, restent telles quelles, et ne repartent pas", async () => {
    const appels = stub({ edition: { ...EDITION, notes_html: '<div>Plan <video src="https://exemple.org/v.mp4"></video></div>' } });
    renderPage("/academy/contacts/5/edit");
    expect(await screen.findByText(/elles restent telles quelles/)).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Modifier les notes dans l'ancienne interface" })).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(appels.some((a) => a.method === "PATCH")).toBe(true));
    expect((appels.find((a) => a.method === "PATCH")!.body as { contact: Record<string, unknown> }).contact).not.toHaveProperty("notes");
  });

  it("modifier : des notes avec un fichier joint se modifient ici, le fichier gardé repart avec son sgid", async () => {
    const source = '<div>Plan</div><action-text-attachment sgid="BAh7sgid" content-type="application/pdf" filename="plan.pdf" filesize="2048"></action-text-attachment>';
    const appels = stub({ edition: { ...EDITION, notes_html: "<div>Plan</div>", notes_editable: true, notes_source_html: source } });
    renderPage("/academy/contacts/5/edit");
    expect(await screen.findByRole("textbox", { name: "Notes" })).toBeInTheDocument();
    expect(screen.getByText("plan.pdf (2 Ko)")).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Modifier les notes dans l'ancienne interface" })).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(appels.some((a) => a.method === "PATCH")).toBe(true));
    const corps = (appels.find((a) => a.method === "PATCH")!.body as { contact: { notes: string } }).contact;
    expect(corps.notes).toContain('sgid="BAh7sgid"');
  });

  it("modifier : un refus du serveur, l'erreur sous le champ, le focus sur lui, la saisie gardée", async () => {
    stub({ modifier: 422 });
    renderPage("/academy/contacts/5/edit");
    fireEvent.change(await screen.findByLabelText("Email"), { target: { value: "alice@" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    const email = screen.getByLabelText("Email");
    await waitFor(() => expect(email).toHaveFocus());
    expect(email).toHaveAttribute("aria-invalid", "true");
    expect(email).toHaveValue("alice@");
    expect(screen.getByRole("alert")).toHaveTextContent("Le contact n'est pas enregistré");
  });

  it("modifier sans la lentille, ou hors de l'Academy : un message, pas de formulaire", async () => {
    stub({ grants: [] });
    renderPage("/academy/contacts/5/edit");
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
    expect(screen.queryByRole("form")).toBeNull();
    cleanup();
    vi.unstubAllGlobals();
    stub({ statut: 404 });
    renderPage("/academy/contacts/5/edit");
    expect(await screen.findByText("Contact introuvable")).toBeInTheDocument();
    expect(screen.queryByRole("form")).toBeNull();
  });
});

describe("Academy, le n° de TVA d'un contact et le registre (VIES)", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("un numéro mal tapé se dit sous le champ, et ne part pas au registre", async () => {
    const appels = stub();
    renderPage("/academy/contacts/new?role=facilitator");
    const tva = await screen.findByLabelText("N° de TVA");
    fireEvent.change(tva, { target: { value: "BE0790631658" } });
    expect(tva).toHaveAttribute("aria-invalid", "true");
    expect(tva).toHaveAccessibleDescription(/sa clé de contrôle ne tombe pas juste/);
    // Au milieu de la frappe, la forme belge ne se reproche pas encore :
    // seulement au départ du champ (ou une fois les 10 chiffres saisis).
    fireEvent.change(tva, { target: { value: "BE12" } });
    expect(tva).not.toHaveAttribute("aria-invalid");
    expect(tva).not.toHaveAccessibleDescription(/BE suivi de 10 chiffres/);
    fireEvent.blur(tva);
    expect(tva).toHaveAttribute("aria-invalid", "true");
    expect(tva).toHaveAccessibleDescription(/BE suivi de 10 chiffres/);
    await new Promise((r) => setTimeout(r, 500));
    expect(appels.some((a) => a.url.includes("/contacts/vat"))).toBe(false);
  });

  it("un numéro valable remplit les champs vides d'une organisation, dit Peppol, et se range au départ du champ", async () => {
    const appels = stub();
    renderPage("/academy/contacts/new?role=facilitator");
    fireEvent.change(await screen.findByLabelText("Type de contact"), { target: { value: "organisation" } });
    fireEvent.change(screen.getByLabelText("Localité"), { target: { value: "Namur" } });
    const tva = screen.getByLabelText("N° de TVA");
    const etat = screen.getByTestId("registre-tva");
    // Tout ce que le role=status a affiché : la réponse du registre arrive en
    // UNE fois, déjà avec « champs vides remplis », jamais sans puis avec.
    const vus: string[] = [];
    const observateur = new MutationObserver(() => vus.push(etat.textContent ?? ""));
    observateur.observe(etat, { childList: true, subtree: true, characterData: true });
    fireEvent.change(tva, { target: { value: "0790.631.657" } });
    expect(tva).toHaveAccessibleDescription(/Numéro valable : BE0790631657/);
    expect(tva).not.toHaveAttribute("aria-invalid");

    await waitFor(() => expect(etat).toHaveTextContent("Registre TVA : Exemple SRL · champs vides remplis"));
    observateur.disconnect();
    expect(vus.filter((t) => t.includes("Exemple SRL") && !t.includes("champs vides remplis"))).toEqual([]);
    expect(etat).toHaveAttribute("role", "status");
    expect(etat).toHaveTextContent("Sur Peppol (0208:0790631657)");
    // Le badge se détache de l'état pour un lecteur d'écran.
    expect(etat.textContent).toMatch(/champs vides remplis · Sur Peppol/);
    expect(appels.filter((a) => a.url.includes("/contacts/vat?number=BE0790631657"))).toHaveLength(1);
    expect(screen.getByLabelText("Organisation")).toHaveValue("Exemple SRL");
    expect(screen.getByLabelText("Rue et numéro")).toHaveValue("Rue du Registre 2");
    expect(screen.getByLabelText("Code postal")).toHaveValue("5530");
    // Ce qui était déjà saisi n'est pas écrasé ; le registre le propose.
    expect(screen.getByLabelText("Localité")).toHaveValue("Namur");
    const reprendre = screen.getByRole("button", { name: "Reprendre les données du registre" });
    reprendre.focus();
    fireEvent.click(reprendre);
    expect(screen.getByLabelText("Localité")).toHaveValue("Yvoir");
    expect(screen.queryByRole("button", { name: "Reprendre les données du registre" })).not.toBeInTheDocument();
    // Le bouton parti, le focus revient au n° de TVA et le statut le dit.
    expect(tva).toHaveFocus();
    expect(etat).toHaveTextContent("Données du registre reprises.");
    expect(etat).not.toHaveTextContent("champs vides remplis");

    fireEvent.blur(tva);
    expect(tva).toHaveValue("BE0790631657");
  });

  it("une personne ne reçoit pas le nom d'entreprise", async () => {
    stub();
    renderPage("/academy/contacts/new?role=facilitator");
    fireEvent.change(await screen.findByLabelText("N° de TVA"), { target: { value: "BE0790631657" } });
    await waitFor(() => expect(screen.getByLabelText("Rue et numéro")).toHaveValue("Rue du Registre 2"));
    expect(screen.getByLabelText("Prénom")).toHaveValue("Zoé");
    expect(screen.queryByLabelText("Organisation")).not.toBeInTheDocument();
  });

  it("à l'ouverture d'une fiche qui a déjà un numéro : rien ne se remplit, le registre se dit", async () => {
    stub({ edition: { ...EDITION, valeurs: { ...EDITION.valeurs, vat_number: "BE0790631657" } } });
    renderPage("/academy/contacts/5/edit");
    const etat = await screen.findByTestId("registre-tva");
    await waitFor(() => expect(etat).toHaveTextContent("Registre TVA : Exemple SRL"));
    expect(etat).not.toHaveTextContent("champs vides remplis");
    expect(screen.getByLabelText("Rue et numéro")).toHaveValue("Rue Exemple 1");
    expect(screen.getByRole("button", { name: "Reprendre les données du registre" })).toBeInTheDocument();
  });

  it("le registre absent, ou injoignable, le dit sans rien remplir", async () => {
    stub({ registre: { ...REGISTRE, found: false, name: null, street: null, postal_code: null, city: null, peppol: false, peppol_address: null } });
    renderPage("/academy/contacts/new?role=facilitator");
    fireEvent.change(await screen.findByLabelText("N° de TVA"), { target: { value: "BE0790631657" } });
    const etat = screen.getByTestId("registre-tva");
    await waitFor(() => expect(etat).toHaveTextContent("Ce numéro n'existe pas dans le registre TVA européen (VIES)."));
    expect(etat).toHaveTextContent("Pas sur Peppol");
    expect(screen.getByLabelText("Rue et numéro")).toHaveValue("");
    cleanup();
    vi.unstubAllGlobals();

    stub({ registre: { ...REGISTRE, found: null, name: null, peppol: null, peppol_address: null } });
    renderPage("/academy/contacts/new?role=facilitator");
    fireEvent.change(await screen.findByLabelText("N° de TVA"), { target: { value: "BE0790631657" } });
    await waitFor(() => expect(screen.getByTestId("registre-tva")).toHaveTextContent("Registre TVA injoignable pour l'instant : remplis l'adresse à la main."));
  });
});
