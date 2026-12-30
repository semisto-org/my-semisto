import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Bareme, ListeMembres, Promotion } from "../../api/administratifMembres";
import { repondreSommaireVide } from "../../test/sommaireVide";
import { attendreFocus } from "../../test/attentes";

// v2 (A17) : les gestes de masse des Membres. Les demandes « devenir effectif »
// et les envois groupés au-dessus de la liste, la page de promotion des
// contacts et le barème. Tout geste est réservé aux admins du hub.

const me = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "admin", default: true }],
    grants: ["administratio"],
  },
};

const CADRE = {
  contexte: { structures: [{ id: 1, nom: "Semisto ASBL" }], structure: null, exercice: 2026, exercices: [{ annee: 2026, cloture: false }], admin: true },
  barre: {
    accueil: { cle: "overview", libelle: "Accueil", url: "/app/administration" },
    groupes: [{ cle: "association", libelle: "Association", entrees: [{ cle: "members", libelle: "Membres", url: "/app/administration/members", badge: null }] }],
    reglages: [],
  },
};

const liste = (extra: Partial<ListeMembres> = {}): ListeMembres => ({
  ...CADRE,
  colonnes: { table: "members", ordre: ["member"], masquees: [], requises: ["member"], defaut: true, libelles: { member: "Membre" } },
  filtres: { membership_type: null, fee_status: null },
  compteurs: { types: {}, cotisations: {} },
  lignes: [],
  total: 0,
  totaux: { fee_due: 0 },
  aucun: true,
  options: { types: [{ cle: "adherent", libelle: "Adhérent" }, { cle: "effectif", libelle: "Effectif" }], cotisations: [], sorties: [] },
  admin: true,
  demandes: [
    { id: 11, nom: "Anna Exemple", demandee_le: "2026-10-02", motivation: "Je veux porter le projet de forêt comestible." },
    { id: 12, nom: "Bruno Exemple", demandee_le: "2026-10-05", motivation: null },
  ],
  prochaine_ag: "2027-03-20",
  envois: { campagne: { jusqu_au: "2026-12-31", nombre: 4 }, valeur: 3, invitation: 2, invitation_en_attente: 1 },
  liens: { nouveau: "/app/administration/members?piece=nouveau", promouvoir: "/app/administration/members/promote", bareme: "/app/administration/members/fee-scale" },
  ...extra,
});

const promotion = (extra: Partial<Promotion> = {}): Promotion => ({
  ...CADRE,
  admin: true,
  offerte_jusqu_au: "2026-12-31",
  contacts: [
    { id: 21, nom: "Léa EXEMPLE", email: "lea.contact@exemple.org" },
    { id: 22, nom: "Marc EXEMPLE", email: "marc@exemple.org" },
    { id: 23, nom: "Zoé ÉTÉ", email: "zoe@exemple.org" },
  ],
  ...extra,
});

const bareme = (extra: Partial<Bareme> = {}): Bareme => ({
  ...CADRE,
  admin: true,
  lignes: [
    { id: 31, type: { cle: "adherent", libelle: "Adhérent" }, structure: "Semisto ASBL", montant_cents: 25_00, du: "2027-01-01", au: null, commencee: false },
    { id: 32, type: { cle: "adherent", libelle: "Adhérent" }, structure: "Semisto ASBL", montant_cents: 20_00, du: "2026-01-01", au: "2026-12-31", commencee: true },
  ],
  options: { types: [{ cle: "adherent", libelle: "Adhérent" }, { cle: "effectif", libelle: "Effectif" }], structures: [{ cle: "1", libelle: "Semisto ASBL" }], structure_defaut: "1" },
  nouvelle: { type: "adherent", du: "2027-01-01" },
  ...extra,
});

type Appel = { url: string; method: string; body?: string };
type Reponse = { status?: number; corps: unknown };

function stub({
  membres = () => liste(),
  promo = () => promotion(),
  bar = () => bareme(),
  ecrire = () => ({ corps: {} }),
}: {
  membres?: () => ListeMembres;
  promo?: () => Promotion;
  bar?: () => Bareme;
  ecrire?: (url: string, method: string) => Reponse;
} = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      appels.push({ url, method, body: init?.body as string | undefined });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (method !== "GET") {
        const r = ecrire(url, method);
        return ok(r.corps, r.status ?? 200);
      }
      if (url.includes("/my/administration/members/contacts")) return ok({ administratif_promotion: promo() });
      if (url.includes("/my/administration/members/fee-scale")) return ok({ administratif_bareme: bar() });
      if (url.includes("/my/administration/members")) return ok({ administratif_membres: membres() });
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

const ecritures = (appels: Appel[]) => appels.filter((a) => a.method !== "GET");

describe("Administratif, Membres : gestes de masse", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("une demande s'accepte à la date de la prochaine AG ; le focus passe à la demande suivante", async () => {
    let decidees = 0;
    const appels = stub({
      membres: () => liste({ demandes: liste().demandes.slice(decidees) }),
      ecrire: () => (decidees++, { corps: { effectif_request: {} } }),
    });
    renderPage("/administration/members");
    const section = await screen.findByTestId("demandes-effectif");
    expect(within(section).getByRole("heading", { name: "2 demandes pour devenir membre effectif" })).toBeInTheDocument();
    expect(within(section).getByText("« Je veux porter le projet de forêt comestible. »")).toBeInTheDocument();
    const [anna] = within(section).getAllByTestId("demande");
    expect(within(anna!).getByLabelText("Effectif à partir du")).toHaveValue("2027-03-20");

    fireEvent.click(within(anna!).getByRole("button", { name: "Accepter" }));
    expect(await within(section).findByRole("status")).toHaveTextContent("Demande acceptée : Anna Exemple devient membre effectif à partir du 20/03/2027.");
    expect(ecritures(appels)).toEqual([expect.objectContaining({ url: "/api/v1/administratio/full-member-requests/11/accept", method: "PATCH" })]);
    expect(JSON.parse(ecritures(appels)[0]!.body!)).toEqual({ effective_on: "2027-03-20" });
    await waitFor(() => expect(screen.getAllByTestId("demande")).toHaveLength(1));
    await waitFor(() => expect(within(screen.getByTestId("demande")).getByLabelText("Effectif à partir du")).toHaveFocus());
  });

  it("accepter sans date : alerte qui prend le focus, champ marqué, rien d'envoyé", async () => {
    const appels = stub();
    renderPage("/administration/members");
    const section = await screen.findByTestId("demandes-effectif");
    const [anna] = within(section).getAllByTestId("demande");
    const date = within(anna!).getByLabelText("Effectif à partir du");
    fireEvent.change(date, { target: { value: "" } });
    fireEvent.click(within(anna!).getByRole("button", { name: "Accepter" }));
    const alerte = await within(section).findByRole("alert");
    expect(alerte).toHaveTextContent("Choisis la date à partir de laquelle Anna Exemple devient membre effectif.");
    await waitFor(() => expect(alerte).toHaveFocus());
    expect(date).toHaveAttribute("aria-invalid", "true");
    expect(date).toHaveAttribute("aria-describedby", alerte.id);
    expect(ecritures(appels)).toEqual([]);
  });

  it("décliner demande une confirmation ; Annuler rend le focus à « Décliner »", async () => {
    let decidees = 0;
    const appels = stub({
      membres: () => liste({ demandes: liste().demandes.slice(0, 1).slice(decidees) }),
      ecrire: () => (decidees++, { corps: {} }),
    });
    renderPage("/administration/members");
    const section = await screen.findByTestId("demandes-effectif");
    fireEvent.click(within(section).getByRole("button", { name: "Décliner" }));
    const groupe = within(section).getByRole("group", { name: "Décliner la demande de Anna Exemple" });
    expect(within(groupe).getByRole("button", { name: "Décliner la demande" })).toHaveFocus();
    fireEvent.click(within(groupe).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(within(section).getByRole("button", { name: "Décliner" })).toHaveFocus());
    expect(ecritures(appels)).toEqual([]);

    fireEvent.click(within(section).getByRole("button", { name: "Décliner" }));
    fireEvent.click(within(section).getByRole("button", { name: "Décliner la demande" }));
    expect(await within(section).findByText("Demande déclinée : Anna Exemple reste membre adhérent.")).toBeInTheDocument();
    expect(ecritures(appels)).toEqual([expect.objectContaining({ url: "/api/v1/administratio/full-member-requests/11/decline", method: "PATCH" })]);
    // Plus aucune demande : la section le dit et son titre reçoit le focus.
    await waitFor(() => expect(within(section).getByRole("heading", { name: "Demandes pour devenir membre effectif" })).toHaveFocus());
    expect(within(section).getByText("Toutes les demandes sont décidées.")).toBeInTheDocument();
  });

  it("un membre non admin voit les demandes sans pouvoir les décider, ni les envois", async () => {
    stub({ membres: () => liste({ admin: false, envois: null }) });
    renderPage("/administration/members");
    const section = await screen.findByTestId("demandes-effectif");
    expect(within(section).queryByRole("button")).not.toBeInTheDocument();
    expect(within(section).getByText("Seul·e un·e admin du hub décide ces demandes.")).toBeInTheDocument();
    expect(screen.queryByTestId("envois-groupes")).not.toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Promouvoir des contacts" })).not.toBeInTheDocument();
  });

  it("un envoi groupé se confirme, dit combien sont partis et rend le focus à son bouton", async () => {
    const appels = stub({ ecrire: () => ({ corps: { sent: 3 } }) });
    renderPage("/administration/members");
    const section = await screen.findByTestId("envois-groupes");
    const ouvrir = within(section).getByRole("button", { name: "Envois groupés" });
    expect(ouvrir).toHaveAttribute("aria-expanded", "false");
    fireEvent.click(ouvrir);
    expect(within(section).getByText("2 membres prêts (e-mail de valeur reçu il y a au moins 7 jours) ; 1 autre attend encore la fin du délai.")).toBeInTheDocument();

    fireEvent.click(within(section).getByRole("button", { name: "Envoyer l'e-mail de valeur (3)" }));
    const groupe = within(section).getByRole("group", { name: "Adhésions offertes · 1. E-mail de valeur" });
    expect(groupe).toHaveTextContent("Envoyer l'e-mail de valeur à 3 membres dont l'adhésion a été offerte ?");
    fireEvent.click(within(groupe).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(within(section).getByRole("button", { name: "Envoyer l'e-mail de valeur (3)" })).toHaveFocus());
    expect(ecritures(appels)).toEqual([]);

    fireEvent.click(within(section).getByRole("button", { name: "Envoyer l'e-mail de valeur (3)" }));
    fireEvent.click(within(section).getByRole("button", { name: "Envoyer" }));
    expect(await within(section).findByText("3 e-mails de valeur envoyés.")).toBeInTheDocument();
    expect(ecritures(appels)).toEqual([expect.objectContaining({ url: "/api/v1/administratio/members/conversion_value_emails", method: "POST" })]);
    await waitFor(() => expect(within(section).getByRole("button", { name: "Envoyer l'e-mail de valeur (3)" })).toHaveFocus());
  });

  it("un envoi refusé le dit dans une alerte qui prend le focus", async () => {
    stub({ ecrire: () => ({ status: 403, corps: { error: { code: "forbidden" } } }) });
    renderPage("/administration/members");
    const section = await screen.findByTestId("envois-groupes");
    fireEvent.click(within(section).getByRole("button", { name: "Envois groupés" }));
    fireEvent.click(within(section).getByRole("button", { name: "Envoyer la demande de cotisation 2026 (4)" }));
    expect(within(section).getByRole("group")).toHaveTextContent("Envoyer la demande de cotisation 2026 à 4 membres qui ne sont pas en ordre jusqu'au 31/12/2026 ? Chaque membre ne la reçoit qu'une fois");
    fireEvent.click(within(section).getByRole("button", { name: "Envoyer" }));
    const alerte = await within(section).findByRole("alert");
    expect(alerte).toHaveTextContent("L'envoi n'a pas abouti. Réessaie.");
    await waitFor(() => expect(alerte).toHaveFocus());
  });

  it("promouvoir : chercher, tout sélectionner parmi les affichés, promouvoir avec ou sans bienvenue", async () => {
    let promus: number[] = [];
    const appels = stub({
      promo: () => promotion({ contacts: promotion().contacts!.filter((c) => !promus.includes(c.id)) }),
      ecrire: (_u) => ({ corps: { promoted: 2 } }),
    });
    renderPage("/administration/members/promote");
    expect(await screen.findByRole("heading", { level: 1, name: "Promouvoir des contacts" })).toBeInTheDocument();
    expect(await screen.findByRole("link", { name: "Retour aux membres" })).toHaveAttribute("href", "/administration/members");
    expect(screen.getByText(/valable jusqu'au 31\/12\/2026/)).toBeInTheDocument();

    fireEvent.click(screen.getByRole("button", { name: "Promouvoir en membres adhérents" }));
    const alerte = await screen.findByRole("alert");
    expect(alerte).toHaveTextContent("Choisis au moins un contact à promouvoir.");
    await waitFor(() => expect(alerte).toHaveFocus());
    expect(ecritures(appels)).toEqual([]);

    fireEvent.change(screen.getByLabelText("Chercher un contact (nom ou e-mail)"), { target: { value: "ete" } });
    expect(within(screen.getByTestId("contacts")).getAllByRole("checkbox")).toHaveLength(1);
    fireEvent.change(screen.getByLabelText("Chercher un contact (nom ou e-mail)"), { target: { value: "a" } });
    expect(within(screen.getByTestId("contacts")).getAllByRole("checkbox")).toHaveLength(2);
    fireEvent.click(screen.getByLabelText("Tout sélectionner parmi les contacts affichés (2)"));
    expect(screen.getByTestId("compte")).toHaveTextContent("2 contacts sélectionnés");
    fireEvent.click(screen.getByLabelText("Envoyer l'e-mail de bienvenue"));
    promus = [21, 22];
    fireEvent.click(screen.getByRole("button", { name: "Promouvoir en membres adhérents" }));
    expect(await screen.findByText("2 contacts promus en membres adhérents.")).toBeInTheDocument();
    const ecrit = ecritures(appels)[0]!;
    expect(ecrit.url).toBe("/api/v1/administratio/members/promote_contacts");
    expect(JSON.parse(ecrit.body!)).toEqual({ contact_ids: [21, 22], send_welcome: false });
    await attendreFocus("heading", { name: "Contacts à promouvoir" });
    expect(screen.getByTestId("compte")).toHaveTextContent("Aucun contact sélectionné");
  });

  it("promouvoir sans être admin : la page le dit, sans liste", async () => {
    stub({ promo: () => promotion({ admin: false, contacts: null }) });
    renderPage("/administration/members/promote");
    expect(await screen.findByRole("heading", { name: "Réservé aux admins du hub" })).toBeInTheDocument();
    expect(screen.queryByRole("checkbox")).not.toBeInTheDocument();
  });

  it("le barème : périodes lisibles, une période commencée ne se supprime pas, un montant illisible marque le champ", async () => {
    let ajoutee = false;
    const appels = stub({
      bar: () => bareme(ajoutee ? { lignes: [{ id: 33, type: { cle: "effectif", libelle: "Effectif" }, structure: null, montant_cents: 60_50, du: "2027-01-01", au: null, commencee: false }, ...bareme().lignes] } : {}),
      ecrire: (_u, m) =>
        m === "POST" && !ajoutee
          ? { status: 422, corps: { error: { code: "invalid_amount", field: "amount", messages: ["Montant illisible : écris-le en euros, par exemple 20 ou 20,50."] } } }
          : { status: 201, corps: { rate: { id: 33 } } },
    });
    renderPage("/administration/members/fee-scale");
    const periodes = await screen.findAllByTestId("periode");
    expect(periodes[0]).toHaveTextContent("à partir du 01/01/2027, sans échéance");
    expect(periodes[1]).toHaveTextContent("du 01/01/2026 au 31/12/2026");
    expect(within(periodes[1]!).queryByRole("button")).not.toBeInTheDocument();
    expect(within(periodes[1]!).getByText("Commencée : ne se supprime plus")).toBeInTheDocument();

    fireEvent.click(screen.getByRole("button", { name: "Nouvelle période tarifaire" }));
    const form = screen.getByRole("form", { name: "Nouvelle période tarifaire" });
    expect(within(form).getByLabelText("Type d'adhésion")).toHaveFocus();
    expect(within(form).getByLabelText("Valable du")).toHaveValue("2027-01-01");
    const montant = within(form).getByLabelText("Montant (€ par an)");
    expect(montant).toHaveAttribute("inputmode", "decimal");
    fireEvent.change(montant, { target: { value: "soixante" } });
    fireEvent.click(within(form).getByRole("button", { name: "Ajouter la période" }));
    const alerte = await screen.findByRole("alert");
    expect(alerte).toHaveTextContent("Montant illisible");
    // Le champ fautif reçoit le focus, décrit par l'alerte.
    await waitFor(() => expect(montant).toHaveFocus());
    expect(montant).toHaveAttribute("aria-invalid", "true");
    expect(montant.getAttribute("aria-describedby")).toContain(alerte.id);
    expect(within(form).getByLabelText("Valable du")).not.toHaveAttribute("aria-invalid");

    ajoutee = true;
    fireEvent.change(within(form).getByLabelText("Type d'adhésion"), { target: { value: "effectif" } });
    fireEvent.change(montant, { target: { value: "60,50" } });
    fireEvent.click(within(form).getByRole("button", { name: "Ajouter la période" }));
    expect(await screen.findByText("Période tarifaire ajoutée.")).toBeInTheDocument();
    expect(JSON.parse(ecritures(appels)[1]!.body!)).toEqual({ membership_type: "effectif", amount_euros: "60,50", valid_from: "2027-01-01", structure_id: "1" });
    await attendreFocus("button", { name: "Nouvelle période tarifaire" });
    expect(screen.getAllByTestId("periode")[0]).toHaveTextContent("Effectif");
  });

  it("le barème : supprimer une période à venir se confirme, puis le focus va à la ligne voisine", async () => {
    let supprimee = false;
    const appels = stub({ bar: () => bareme(supprimee ? { lignes: bareme().lignes.slice(1) } : {}), ecrire: () => ((supprimee = true), { corps: {} }) });
    renderPage("/administration/members/fee-scale");
    await screen.findAllByTestId("periode");
    fireEvent.click(screen.getByRole("button", { name: "Supprimer la période Adhérent du 01/01/2027" }));
    const groupe = screen.getByRole("group", { name: "Supprimer la période Adhérent du 01/01/2027" });
    fireEvent.click(within(groupe).getByRole("button", { name: "Annuler" }));
    await attendreFocus("button", { name: "Supprimer la période Adhérent du 01/01/2027" });

    fireEvent.click(screen.getByRole("button", { name: "Supprimer la période Adhérent du 01/01/2027" }));
    fireEvent.click(screen.getByRole("button", { name: "Supprimer la période" }));
    expect(await screen.findByText("Période tarifaire supprimée.")).toBeInTheDocument();
    expect(ecritures(appels)).toEqual([expect.objectContaining({ url: "/api/v1/administratio/membership_fee_rates/31", method: "DELETE" })]);
    // La voisine est commencée (pas de « Supprimer ») : le focus va au titre de la liste.
    await attendreFocus("heading", { name: "Périodes tarifaires" });
  });

  // « Nouvelle période » de la v1 (`membership_fee_rates#new`) redirige ici avec `?nouvelle=1`.
  it("?nouvelle=1 ouvre le formulaire d'une période pour un admin, puis quitte l'adresse", async () => {
    stub();
    const router = renderPage("/administration/members/fee-scale?nouvelle=1");
    const form = await screen.findByRole("form", { name: "Nouvelle période tarifaire" });
    expect(within(form).getByLabelText("Type d'adhésion")).toHaveFocus();
    await waitFor(() => expect(router.state.location.search).toBe(""));
  });

  it("?nouvelle=1 sans être admin : la liste reste en lecture seule, sans formulaire", async () => {
    stub({ bar: () => bareme({ admin: false }) });
    renderPage("/administration/members/fee-scale?nouvelle=1");
    await screen.findAllByTestId("periode");
    expect(screen.queryByRole("form", { name: "Nouvelle période tarifaire" })).not.toBeInTheDocument();
  });

  it("le barème sans être admin : lecture seule", async () => {
    stub({ bar: () => bareme({ admin: false }) });
    renderPage("/administration/members/fee-scale");
    await screen.findAllByTestId("periode");
    expect(screen.queryByRole("button", { name: "Nouvelle période tarifaire" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /Supprimer/ })).not.toBeInTheDocument();
  });
});
