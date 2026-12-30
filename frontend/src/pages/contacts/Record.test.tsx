import { QueryClientProvider } from "@tanstack/react-query";
import {
  cleanup,
  fireEvent,
  render,
  screen,
  waitFor,
  within,
} from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ContactForm } from "../../api/academyContact";
import type { CrmContactRecord } from "../../api/contacts";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

// v2 (C2) : la fiche d'un contact de la lentille Contacts, ses onglets, ses
// gestes, et son formulaire (Nouveau contact, Modifier le contact).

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

const RECORD: CrmContactRecord = {
  contact: {
    id: 5,
    nom: "Alice EXEMPLE",
    initiales: "AE",
    organisation: false,
    email: "alice@exemple.org",
    autres_emails: [{ id: 5, email: "lea@travail.exemple.org" }],
    telephone: "0470 00 00 00",
    tva: null,
    linkedin: "https://www.linkedin.com/in/exemple",
    site: null,
    logo_url: null,
    logo_cherchable: false,
    region: "Namur",
    derniere_visite: null,
    stage: null,
    adhesion_declinee: null,
    etiquettes: ["Botanique"],
    liees: {
      titre: "Organisations liées",
      contacts: [{ id: 20, nom: "Ferme Exemple", url: "/app/contacts/20", logo_url: null }],
    },
    notes_html: "<div>Préfère le <strong>matin</strong></div>",
  },
  liens: {
    modifier: "/app/contacts/5/edit",
    fusion: "/app/contacts/merge?contact_id=5",
  },
  onglet_acces: true,
  academy: null,
  bookmarked: false,
  commentable: true,
  commentaires: [],
  activite: [],
} as CrmContactRecord;

const NEW: ContactForm = {
  onglets: [],
  titre: "Nouveau contact",
  role: null,
  aide: "",
  retour: { libelle: "Contacts", url: "/app/contacts" },
  valeurs: {
    kind: "organisation",
    organisation_name: "",
    first_name: "",
    last_name: "",
    email: "",
    phone: "",
    tag_list: "",
  },
  etiquettes_du_hub: ["Botanique"],
  notes_html: "",
};

const EDITING: ContactForm = {
  ...NEW,
  titre: "Modifier le contact",
  retour: { libelle: "Alice EXEMPLE", url: "/app/contacts/5" },
  contact_id: 5,
  valeurs: {
    kind: "person",
    organisation_name: "",
    first_name: "Alice",
    last_name: "Exemple",
    email: "alice@exemple.org",
    phone: "",
    tag_list: "Botanique",
    vat_number: "",
    street: "Rue Exemple 1",
    postal_code: "5000",
    city: "Namur",
    country: "BE",
    linkedin_url: "",
    region: "Namur",
    internship_invited: false,
    send_internship_invitation: false,
  },
  notes_html: "<div>Préfère le matin</div>",
  organisations: [{ id: 20, nom: "Ferme Exemple" }],
  organisations_liees: [20],
};

const ACCESS = {
  contact: { id: 5, nom: "Alice EXEMPLE", prenom: "Alice" },
  my_semisto: { etat: "promouvoir" },
  compte: false,
  hub: { id: 1, nom: "Semisto Wallonie", actif: false },
  lentilles: [],
  projets: [],
  projets_ajoutables: [],
  activer: { possible: true, nouveau_compte: true },
  prise_identite: { possible: false },
  voit: {
    espace_membre: false,
    application: false,
    admin: false,
    projets: 0,
    projets_lisibles: 0,
    lentilles: [],
  },
};

const RELATION = {
  contact: { id: 5, first_name: "Alice", person: true },
  referent: {
    id: 2,
    name: "Camille Exemple",
    short_name: "Camille",
    handle: "camille",
  },
  people: [
    { id: 1, name: "Léa Martin", short_name: "Léa", handle: "lea" },
    {
      id: 2,
      name: "Camille Exemple",
      short_name: "Camille",
      handle: "camille",
    },
  ],
  me: 1,
  organisations: [
    {
      id: 20,
      name: "Ferme Exemple",
      url: "/app/contacts/20",
      logo_url: "/logo-ferme.png",
      role: "Directrice",
      people: 2,
    },
  ],
  tasks: [
    {
      id: 7,
      title: "Rappeler Alice pour fixer une visite",
      done: false,
      due_on: "2027-01-08",
      url: "/app/my/tasks",
      place: null,
      assignee: { id: 1, name: "Léa Martin", short_name: "Léa", handle: "lea" },
      created_at: "2026-12-20T10:00:00Z",
    },
  ],
  feed: [
    {
      id: "email-3",
      type: "email",
      kind: "email",
      at: "2026-12-12T15:42:00Z",
      title: "Notre cour d'école",
      snippet: "140 élèves, plantation à l'automne",
      mailbox: "Wallonie",
      messages: 2,
      url: "/app/mail/conversations/3",
      automatic: true,
    },
    {
      id: "interaction-4",
      interaction_id: 4,
      type: "interaction",
      kind: "call",
      at: "2026-12-10T11:00:00Z",
      author: { id: 1, name: "Léa Martin", short_name: "Léa", handle: "lea" },
      body_html: "<p>Budget de 3 000 €</p>",
      body_source_html: "<p>Budget de 3 000 €</p>",
      mine: true,
      automatic: false,
    },
    {
      id: "created",
      type: "created",
      kind: "created",
      at: "2026-11-02T09:00:00Z",
      automatic: true,
    },
  ],
  kinds: ["call", "meeting", "email", "visit", "note"],
  sources: { mail: true, academy: false },
};

type Call = { url: string; method: string; body: unknown };

let nova: Record<string, unknown> = { state: null, available: true };

function stub({
  grants = ["contacto"],
  fiche: record = 200,
  deleteStatus = 200,
  commentaires: comments = [],
  contact = {},
  logo = 200,
}: {
  contact?: Partial<CrmContactRecord["contact"]>;
  logo?: number;
  grants?: string[];
  fiche?: number;
  deleteStatus?: number;
  commentaires?: CrmContactRecord["commentaires"];
} = {}) {
  const calls: Call[] = [];
  nova = { state: null, available: true };
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      calls.push({
        url,
        method,
        body: init?.body ? JSON.parse(String(init.body)) : null,
      });
      const ok = (body: unknown, s = 200) =>
        Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.includes("/my/contacts/new"))
        return ok({ contacts_formulaire: NEW });
      if (url.endsWith("/my/contacts/5/edit"))
        return ok({ contacts_formulaire: EDITING });
      if (url.endsWith("/my/contacts/5") && method === "DELETE")
        return deleteStatus === 200
          ? ok({ message: "Contact supprimé." })
          : ok({ error: { code: "insufficient_scope" } }, deleteStatus);
      if (url.endsWith("/my/contacts/5") && method === "PATCH")
        return ok({
          contact: { id: 5, nom: "Alice EXEMPLE", url: "/app/contacts/5" },
          message: "Contact mis à jour.",
        });
      if (url.endsWith("/my/contacts") && method === "POST")
        return ok(
          {
            contact: { id: 9, nom: "Ferme Nouvelle", url: "/app/contacts/9" },
            message: "Contact créé.",
          },
          201,
        );
      if (url.endsWith("/my/contacts/5/bookmark"))
        return ok({ bookmarked: method === "POST" });
      if (url.includes("/my/contacts/5/logo"))
        return logo === 200
          ? ok({ logo_url: "/logo-trouve.png" })
          : ok({ error: { code: "logo_not_found" } }, logo);
      if (url.endsWith("/my/contacts/5/access"))
        return ok({ contact_acces: ACCESS });
      if (url.endsWith("/my/contacts/5/relationship"))
        return ok({ contact_relationship: RELATION });
      if (url.endsWith("/my/contacts/5/nova-summary") && method === "POST") {
        nova = {
          state: "ready",
          body: "Alice a appelé en décembre, une visite reste à fixer.",
          at: new Date().toISOString(),
          asker: null,
          outdated: false,
          available: true,
        };
        return ok({ nova_summary: { state: "working", available: true } }, 202);
      }
      if (url.endsWith("/my/contacts/5/nova-summary"))
        return ok({ nova_summary: nova });
      if (url.endsWith("/my/contacts/5/interactions") && method === "POST")
        return ok({ interaction: RELATION.feed[1] }, 201);
      if (url.endsWith("/my/contacts/5/tasks/7/done"))
        return ok({ task: { ...RELATION.tasks[0], done: true } });
      if (url.endsWith("/my/contacts/5"))
        return record === 200
          ? ok({
              contacts_fiche: {
                ...RECORD,
                contact: { ...RECORD.contact, ...contact },
                commentaires: comments,
              },
            })
          : ok({ error: { code: "not_found" } }, record);
      if (url.endsWith("/my/contacts/9"))
        return ok({
          contacts_fiche: {
            ...RECORD,
            contact: { ...RECORD.contact, id: 9, nom: "Ferme Nouvelle" },
          },
        });
      if (url.includes("/my/contacts"))
        return ok({ contacts_liste: null }, 500);
      return ok({});
    }),
  );
  return calls;
}

function renderPage(entry: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Contacts, la fiche et son formulaire", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it("la fiche : fil d'Ariane, coordonnées, liens, onglets dans l'adresse, l'onglet Accès", async () => {
    stub();
    const router = renderPage("/contacts/5?tab=fiche");
    expect(
      await screen.findByRole("heading", { level: 1, name: "Alice EXEMPLE" }),
    ).toBeInTheDocument();
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(
      within(ariane).getByRole("link", { name: "Contacts" }),
    ).toHaveAttribute("href", "/contacts");
    expect(within(ariane).getByText("Alice EXEMPLE")).toHaveAttribute(
      "aria-current",
      "page",
    );
    expect(
      screen.getByRole("link", { name: "alice@exemple.org" }),
    ).toHaveAttribute("href", "mailto:alice@exemple.org");
    expect(screen.getByRole("link", { name: "Ferme Exemple" })).toHaveAttribute(
      "href",
      "/contacts/20",
    );
    expect(screen.getByRole("link", { name: "Modifier" })).toHaveAttribute(
      "href",
      "/contacts/5/edit",
    );
    expect(screen.getByRole("link", { name: "Fusionner" })).toHaveAttribute(
      "href",
      "/contacts/merge?contact_id=5",
    );
    expect(document.body.textContent).toContain("Préfère le matin");

    const tabs = within(
      screen.getByRole("navigation", { name: "Sections de la fiche" }),
    ).getAllByRole("link");
    expect(tabs.map((o) => o.textContent)).toEqual([
      "Relation",
      "Fiche",
      "Commentaires",
      "Activité",
      "Accès",
    ]);
    expect(tabs[1]).toHaveAttribute("aria-current", "true");
    fireEvent.click(tabs[4]!);
    await waitFor(() =>
      expect(router.state.location.search).toBe("?tab=acces"),
    );
    expect(await screen.findByTestId("acces-hub")).toHaveTextContent(
      "Hub Semisto Wallonie",
    );
  });

  it("la relation, onglet par défaut : le fil, la prochaine action faite d'ici, noter un appel daté", async () => {
    const calls = stub();
    renderPage("/contacts/5");
    expect(
      await screen.findByText("Rappeler Alice pour fixer une visite"),
    ).toBeInTheDocument();
    expect(screen.getByText(/Directrice,/)).toBeInTheDocument();
    expect(
      screen.getByRole("link", { name: "Ouvrir la conversation dans Mail" }),
    ).toHaveAttribute("href", "/mail/conversations/3");
    expect(screen.getByText("Appel, par Léa")).toBeInTheDocument();
    expect(screen.getByText("Camille Exemple")).toBeInTheDocument();
    expect(
      screen.getByText("Directrice · 2 autres personnes"),
    ).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Faite" }));
    await waitFor(() =>
      expect(
        calls.some(
          (a) =>
            a.method === "POST" &&
            a.url.endsWith("/my/contacts/5/tasks/7/done"),
        ),
      ).toBe(true),
    );
    expect(screen.getByRole("radio", { name: "LinkedIn" })).toBeInTheDocument();
    fireEvent.click(screen.getByRole("radio", { name: "Visite" }));
    fireEvent.click(screen.getByRole("button", { name: "Noter" }));
    expect(
      await screen.findByText("Écris ce qui s'est dit avant de le noter."),
    ).toBeInTheDocument();
    expect(calls.some((a) => a.url.endsWith("/interactions"))).toBe(false);
  });

  it("sans la lentille contacto : accès réservé, aucune requête ; un contact absent est introuvable", async () => {
    const calls = stub({ grants: [] });
    renderPage("/contacts/5");
    expect(await screen.findByText("Accès réservé")).toBeInTheDocument();
    expect(calls.some((a) => a.url.includes("/my/contacts"))).toBe(false);
    cleanup();
    vi.unstubAllGlobals();
    stub({ fiche: 404 });
    renderPage("/contacts/5");
    expect(await screen.findByText("Contact introuvable")).toBeInTheDocument();
  });

  it("« Où en est-on » : Nova résume la fiche à la demande, marqué comme le sien, à relire", async () => {
    const calls = stub();
    renderPage("/contacts/5");
    const card = await screen.findByRole("region", {
      name: /Où en est-on avec/,
    });
    fireEvent.click(
      within(card).getByRole("button", { name: "Demander à Nova" }),
    );
    expect(
      await within(card).findByText(
        "Alice a appelé en décembre, une visite reste à fixer.",
        {},
        { timeout: 6000 },
      ),
    ).toBeInTheDocument();
    expect(
      within(card).getByText(/Résumé de Nova, .*à relire/),
    ).toBeInTheDocument();
    expect(
      calls.some(
        (a) => a.url.endsWith("/nova-summary") && a.method === "POST",
      ),
    ).toBe(true);
  }, 10000);

  it("le logo d'une organisation : cherché sur son site, retiré, et le refus se dit", async () => {
    const organisation = {
      nom: "Ferme Exemple",
      organisation: true,
      site: "https://ferme.exemple.org",
      logo_url: "/logo-ferme.png",
      logo_cherchable: true,
    };
    const calls = stub({ contact: organisation });
    renderPage("/contacts/5");
    const button = await screen.findByRole("button", {
      name: "Changer le logo",
    });
    expect(button.querySelector("img")).toHaveAttribute(
      "src",
      "/logo-ferme.png",
    );
    fireEvent.click(button);
    const drawer = await screen.findByRole("dialog", { name: "Logo" });
    fireEvent.click(
      within(drawer).getByRole("button", { name: "Chercher sur le site" }),
    );
    await waitFor(() =>
      expect(within(drawer).getByRole("status")).toHaveTextContent(
        "Logo trouvé sur le site.",
      ),
    );
    fireEvent.click(within(drawer).getByRole("button", { name: "Retirer" }));
    await waitFor(() =>
      expect(within(drawer).getByRole("status")).toHaveTextContent(
        "Logo retiré.",
      ),
    );
    expect(
      calls
        .filter((a) => a.url.includes("/logo"))
        .map((a) => `${a.method} ${a.url}`),
    ).toEqual([
      "POST /api/v1/my/contacts/5/logo/search",
      "DELETE /api/v1/my/contacts/5/logo",
    ]);
    cleanup();

    stub({ contact: organisation, logo: 422 });
    renderPage("/contacts/5");
    fireEvent.click(
      await screen.findByRole("button", { name: "Changer le logo" }),
    );
    fireEvent.click(
      await screen.findByRole("button", { name: "Chercher sur le site" }),
    );
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Aucun logo trouvé sur le site.",
    );
  });

  it("le signet se pose et se retire depuis l'en-tête, et le dit", async () => {
    const calls = stub();
    renderPage("/contacts/5");
    const button = await screen.findByRole("button", { name: "Signet" });
    expect(button).toHaveAttribute("aria-pressed", "false");
    fireEvent.click(button);
    expect(await screen.findByText("Signet posé.")).toBeInTheDocument();
    expect(button).toHaveAttribute("aria-pressed", "true");
    fireEvent.click(button);
    expect(await screen.findByText("Signet retiré.")).toBeInTheDocument();
    expect(button).toHaveAttribute("aria-pressed", "false");
    expect(
      calls.filter((a) => a.url.endsWith("/bookmark")).map((a) => a.method),
    ).toEqual(["POST", "DELETE"]);
  });

  it("une autre adresse se retire après confirmation", async () => {
    const calls = stub();
    renderPage("/contacts/5?tab=fiche");
    expect(
      await screen.findByRole("link", { name: "lea@travail.exemple.org" }),
    ).toBeInTheDocument();
    fireEvent.click(
      screen.getByRole("button", { name: "Retirer lea@travail.exemple.org" }),
    );
    expect(calls.some((a) => a.method === "DELETE")).toBe(false);
    fireEvent.click(
      within(await screen.findByRole("alertdialog")).getByRole("button", {
        name: "Retirer",
      }),
    );
    await waitFor(() =>
      expect(
        calls.some(
          (a) =>
            a.method === "DELETE" &&
            a.url.endsWith("/api/v1/my/contacts/5/emails/5"),
        ),
      ).toBe(true),
    );
  });

  it("supprimer : confirmé dans la page, Annuler rend le focus, puis la liste", async () => {
    const calls = stub();
    const router = renderPage("/contacts/5");
    const button = await screen.findByTestId("supprimer");
    fireEvent.click(button);
    expect(button).toHaveAttribute("aria-expanded", "true");
    const group = screen.getByTestId("confirmer-suppression");
    expect(group).toHaveTextContent("Supprimer la fiche de Alice EXEMPLE ?");
    fireEvent.click(within(group).getByRole("button", { name: "Annuler" }));
    expect(document.activeElement).toBe(button);
    expect(calls.some((a) => a.method === "DELETE")).toBe(false);

    fireEvent.click(button);
    fireEvent.click(
      within(screen.getByTestId("confirmer-suppression")).getByRole("button", {
        name: "Supprimer la fiche",
      }),
    );
    await waitFor(() =>
      expect(
        calls.some(
          (a) =>
            a.method === "DELETE" && a.url.endsWith("/api/v1/my/contacts/5"),
        ),
      ).toBe(true),
    );
    await waitFor(() =>
      expect(router.state.location.pathname).toBe("/contacts"),
    );
  });

  it("supprimer refusé (403) : l'alerte dit qu'il faut l'accès aux Contacts, et prend le focus", async () => {
    stub({ deleteStatus: 403 });
    const router = renderPage("/contacts/5");
    fireEvent.click(await screen.findByTestId("supprimer"));
    fireEvent.click(
      within(screen.getByTestId("confirmer-suppression")).getByRole("button", {
        name: "Supprimer la fiche",
      }),
    );
    const alert = await screen.findByText(
      /demande l'accès aux Contacts dans ce hub/,
    );
    await waitFor(() => expect(alert).toHaveFocus());
    expect(alert).not.toHaveTextContent("Réessaie");
    expect(router.state.location.pathname).toBe("/contacts/5");
  });

  it("commenter vide deux fois : l'alerte est un nouveau nœud, relu à chaque fois", async () => {
    stub();
    renderPage("/contacts/5?tab=commentaires");
    fireEvent.click(await screen.findByRole("button", { name: "Commenter" }));
    const first = await screen.findByRole("alert");
    fireEvent.click(screen.getByRole("button", { name: "Commenter" }));
    await waitFor(() => expect(screen.getByRole("alert")).not.toBe(first));
    expect(screen.getByRole("alert")).toHaveTextContent(
      "Écris ton commentaire avant de le publier.",
    );
  });

  it("#comment-<id> : l'onglet Commentaires s'ouvre sans ?onglet, défile jusqu'au commentaire et lui donne le focus", async () => {
    const scrolled = vi.fn();
    Element.prototype.scrollIntoView = scrolled;
    stub({
      commentaires: [
        {
          id: 301,
          auteur: { id: 1, nom: "Julie Exemple" },
          cree_le: "2026-12-01T10:00:00Z",
          body_html: "<div>Premier</div>",
        },
        {
          id: 302,
          auteur: { id: 2, nom: "Léa Martin" },
          cree_le: "2026-12-02T10:00:00Z",
          body_html: "<div>Second</div>",
        },
      ],
    });
    renderPage("/contacts/5#comment-302");
    await waitFor(() => expect(document.activeElement?.id).toBe("comment-302"));
    expect(scrolled).toHaveBeenCalledTimes(1);
    expect(document.getElementById("comment-301")).not.toBeNull();
  });

  it("commenter : un commentaire vide n'est pas envoyé", async () => {
    const calls = stub();
    renderPage("/contacts/5?tab=commentaires");
    fireEvent.click(await screen.findByRole("button", { name: "Commenter" }));
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Écris ton commentaire avant de le publier.",
    );
    expect(calls.some((a) => a.url.endsWith("/comments"))).toBe(false);
  });

  it("nouveau contact : ?kind=organisation, l'API de la lentille Contacts, puis la fiche", async () => {
    const calls = stub();
    const router = renderPage("/contacts/new?kind=organisation");
    expect(
      await screen.findByRole("heading", { level: 1, name: "Nouveau contact" }),
    ).toBeInTheDocument();
    expect(
      calls.some((a) =>
        a.url.endsWith("/api/v1/my/contacts/new?kind=organisation"),
      ),
    ).toBe(true);
    expect(
      within(
        screen.getByRole("navigation", { name: "Fil d'Ariane" }),
      ).getByRole("link", { name: "Contacts" }),
    ).toHaveAttribute("href", "/contacts");
    fireEvent.change(screen.getByLabelText("Organisation"), {
      target: { value: "Ferme Nouvelle" },
    });
    fireEvent.change(screen.getByLabelText("Site web"), {
      target: { value: "https://ferme.exemple.org" },
    });
    fireEvent.click(screen.getByRole("button", { name: "Créer le contact" }));
    await waitFor(() =>
      expect(router.state.location.pathname).toBe("/contacts/9"),
    );
    const sending = calls.find((a) => a.method === "POST")!;
    expect(sending.url).toBe("/api/v1/my/contacts");
    expect(
      (sending.body as { contact: Record<string, unknown> }).contact,
    ).toMatchObject({
      kind: "organisation",
      organisation_name: "Ferme Nouvelle",
      website_url: "https://ferme.exemple.org",
    });
    // Les champs d'une personne ne partent pas pour une organisation.
    expect(
      (sending.body as { contact: Record<string, unknown> }).contact,
    ).not.toHaveProperty("first_name");
    // Pas d'organisations liées à la création, comme en v1.
    expect(
      (sending.body as { contact: Record<string, unknown> }).contact,
    ).not.toHaveProperty("organisation_ids");
  });

  it("modifier : le fil passe par la fiche, l'enregistrement part en PATCH avec les organisations liées", async () => {
    const calls = stub();
    const router = renderPage("/contacts/5/edit");
    expect(
      await screen.findByRole("heading", {
        level: 1,
        name: "Modifier le contact",
      }),
    ).toBeInTheDocument();
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(
      within(ariane).getByRole("link", { name: "Alice EXEMPLE" }),
    ).toHaveAttribute("href", "/contacts/5");
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() =>
      expect(router.state.location.pathname).toBe("/contacts/5"),
    );
    const sending = calls.find((a) => a.method === "PATCH")!;
    expect(sending.url).toBe("/api/v1/my/contacts/5");
    expect(
      (sending.body as { contact: Record<string, unknown> }).contact,
    ).toMatchObject({ region: "Namur", organisation_ids: [20] });
  });
});
