import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { AccessContact, CrmContactRecord } from "../../api/contacts";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

// v2 (C4) : l'onglet Accès de la fiche d'une personne. Les gestes repris des
// Réglages du hub partent vers leurs routes d'origine.

const me = {
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "admin", default: true }],
    grants: ["contacto"],
  },
};

const RECORD = {
  contact: {
    id: 5,
    nom: "Alice EXEMPLE",
    initiales: "AE",
    organisation: false,
    email: "alice@exemple.org",
    autres_emails: [],
    telephone: null,
    tva: null,
    linkedin: null,
    site: null,
    logo_url: null,
    logo_cherchable: false,
    region: null,
    derniere_visite: null,
    stage: null,
    adhesion_declinee: null,
    etiquettes: [],
    liees: { titre: "Organisations liées", contacts: [] },
    notes_html: null,
  },
  liens: { modifier: "/app/contacts/5/edit", fusion: "/contacto/merges/new?contact_id=5" },
  onglet_acces: true,
  academy: null,
  bookmarked: false,
  commentable: true,
  commentaires: [],
  activite: [],
} as CrmContactRecord;

const LENSES = [
  { cle: "contacto", libelle: "Contacts" },
  { cle: "academio", libelle: "Academy" },
];

const ACTIVE: AccessContact = {
  contact: { id: 5, nom: "Alice EXEMPLE", prenom: "Alice" },
  my_semisto: { etat: "membre" },
  compte: true,
  hub: {
    id: 1,
    nom: "Semisto Wallonie",
    actif: true,
    membership_id: 40,
    user_id: 9,
    role: "member",
    projects_access: "all",
    seul_admin: false,
    moi: false,
    lentilles: ["academio"],
  },
  lentilles: LENSES,
  projets: [
    { id: 70, nom: "Verger Exemple", url: "/app/projects/70", archive: false, role: "admin", dernier_humain: false, groupes: [] },
    { id: 71, nom: "Mare Exemple", url: "/app/projects/71", archive: false, role: "member", dernier_humain: true, groupes: [] },
  ],
  projets_ajoutables: [{ id: 72, nom: "Haie Exemple" }],
  activer: { possible: true, nouveau_compte: false },
  prise_identite: { possible: true, mode: "member", partielle: false },
  voit: { espace_membre: true, application: true, admin: false, projets: 2, projets_lisibles: 5, lentilles: ["Academy"] },
};

const INACTIVE: AccessContact = {
  ...ACTIVE,
  my_semisto: { etat: "promouvoir" },
  compte: false,
  hub: { id: 1, nom: "Semisto Wallonie", actif: false },
  projets: [],
  projets_ajoutables: [],
  activer: { possible: true, nouveau_compte: true },
  prise_identite: { possible: false, mode: "member", partielle: false },
  voit: { espace_membre: false, application: false, admin: false, projets: 0, projets_lisibles: 0, lentilles: [] },
};

type Call = { url: string; method: string; body: unknown };

function stub({ acces: access = ACTIVE, takeover = 201, apres: after = access }: { acces?: AccessContact; takeover?: number; apres?: AccessContact } = {}) {
  const calls: Call[] = [];
  let state = access;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      calls.push({ url, method, body: init?.body ? JSON.parse(String(init.body)) : null });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.endsWith("/access/impersonation"))
        return takeover === 201
          ? ok(
              state.prise_identite.mode === "team"
                ? { mode: "team", redirect: "/app", message: "Tu es maintenant connecté·e en tant que Bruno." }
                : { mode: "member", url: "https://membres.exemple.org/verify?token=abc", expire_dans: 300 },
              201,
            )
          : ok({ error: { code: "impersonation_unavailable" } }, takeover);
      if (method !== "GET") state = after;
      if (url.endsWith("/access/hub")) return ok({ contact_acces: after, invite: true }, 201);
      if (url.endsWith("/access/projects") && method === "POST") return ok({ contact_acces: after }, 201);
      if (url.includes("/access/projects/") && method === "DELETE") return ok({ contact_acces: after });
      if (url.endsWith("/my/contacts/5/access")) return ok({ contact_acces: state });
      if (url.endsWith("/my/contacts/5")) return ok({ contacts_fiche: RECORD });
      if (url.includes("/lenses") || url.includes("/hub_settings/") || url.includes("/login-link"))
        return ok({ envoye_a: "alice@exemple.org" }, method === "POST" ? 201 : 200);
      return ok({});
    }),
  );
  return calls;
}

function renderPage() {
  const router = createMemoryRouter(routes, { initialEntries: ["/contacts/5?tab=access"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Contacts, l'onglet Accès", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it("l'état : espace membre, hub, lentilles d'ici, projets et « Ce que Alice voit »", async () => {
    stub();
    renderPage();
    const hub = await screen.findByTestId("acces-hub");
    expect(hub).toHaveTextContent("Actif·ve dans le hub.");
    expect(within(hub).getByRole("checkbox", { name: "Admin du hub" })).not.toBeChecked();
    expect(within(hub).getByRole("checkbox", { name: /Academy/ })).toBeChecked();
    expect(within(hub).getByRole("checkbox", { name: /Contacts/ })).not.toBeChecked();
    expect(screen.getByTestId("acces-my-semisto")).toHaveTextContent("Membre de l'ASBL.");
    expect(screen.getByRole("link", { name: "Verger Exemple" })).toHaveAttribute("href", "/projects/70");
    const sees = screen.getByTestId("acces-voit");
    expect(within(sees).getByRole("heading", { name: "Ce que Alice voit" })).toBeInTheDocument();
    expect(sees).toHaveTextContent("2 projets comme membre");
    expect(sees).toHaveTextContent("5 projets du hub en lecture");
    expect(sees).toHaveTextContent("La lentille Academy");
  });

  it("les gestes des Réglages : lentille, rôle et lien de connexion partent vers leurs routes", async () => {
    const calls = stub();
    renderPage();
    const hub = await screen.findByTestId("acces-hub");
    fireEvent.click(within(hub).getByRole("checkbox", { name: /Contacts/ }));
    await waitFor(() =>
      expect(
        calls.some(
          (a) => a.method === "POST" && a.url.endsWith("/my/hub/settings/people/40/lenses") && (a.body as { lentille: string }).lentille === "contacto",
        ),
      ).toBe(true),
    );
    fireEvent.click(within(hub).getByRole("checkbox", { name: "Admin du hub" }));
    await waitFor(() =>
      expect(calls.some((a) => a.method === "PATCH" && a.url.endsWith("/hub_settings/people/40/role") && (a.body as { role: string }).role === "admin")).toBe(
        true,
      ),
    );
    fireEvent.click(screen.getByTestId("lien-connexion"));
    await waitFor(() => expect(calls.some((a) => a.method === "POST" && a.url.endsWith("/my/hub/settings/people/40/login-link"))).toBe(true));
    expect(await screen.findByText("Lien de connexion envoyé à Alice EXEMPLE.")).toBeInTheDocument();
  });

  it("niveau Projets et rôle dans un projet : les deux listes partent vers les routes des Réglages", async () => {
    const calls = stub();
    renderPage();
    const hub = await screen.findByTestId("acces-hub");
    const level = within(hub).getByRole("group", { name: "Niveau Projets" });
    expect(within(level).getByRole("radio", { name: "Tous les projets" })).toBeChecked();
    expect(
      within(level)
        .getAllByRole("radio")
        .map((r) => r.closest("label")?.textContent),
    ).toEqual(["Ses projets", "Tous les projets"]);
    fireEvent.click(within(level).getByRole("radio", { name: "Ses projets" }));
    await waitFor(() =>
      expect(
        calls.some(
          (a) =>
            a.method === "PATCH" &&
            a.url.endsWith("/my/hub/settings/people/40/projects_access") &&
            (a.body as { projects_access: string }).projects_access === "own",
        ),
      ).toBe(true),
    );
    expect(await screen.findByText("Projets de Alice EXEMPLE : Ses projets.")).toBeInTheDocument();

    const projects = screen.getByTestId("acces-projets");
    const orchard = within(projects).getByRole("combobox", { name: "Rôle dans Verger Exemple" });
    expect(orchard).toHaveValue("admin");
    expect(within(projects).getByRole("combobox", { name: "Rôle dans Mare Exemple" })).toHaveValue("member");
    expect(
      within(orchard)
        .getAllByRole("option")
        .map((o) => o.textContent),
    ).toEqual(["Membre", "Admin du projet"]);
    fireEvent.change(orchard, { target: { value: "member" } });
    await waitFor(() =>
      expect(
        calls.some(
          (a) => a.method === "PATCH" && a.url.endsWith("/my/hub/settings/projects/70/members/9/role") && (a.body as { role: string }).role === "member",
        ),
      ).toBe(true),
    );
    expect(await screen.findByText("Alice EXEMPLE : Membre de « Verger Exemple ».")).toBeInTheDocument();
  });

  it("seul·e admin : la case du rôle est bloquée et dit pourquoi, aucune requête", async () => {
    const calls = stub({ acces: { ...ACTIVE, hub: { ...ACTIVE.hub, role: "admin", seul_admin: true } } });
    renderPage();
    const role = await screen.findByRole("checkbox", { name: "Admin du hub" });
    expect(role).toHaveAttribute("aria-disabled", "true");
    expect(role).toHaveAccessibleDescription("Seul·e admin du hub : ce rôle reste tant qu'il n'y a pas d'autre admin.");
    fireEvent.click(role);
    expect(calls.some((a) => a.url.includes("/role"))).toBe(false);
  });

  it("retirer du hub : confirmé dans la page, par la route des Réglages", async () => {
    const calls = stub();
    renderPage();
    fireEvent.click(await screen.findByTestId("retirer-du-hub"));
    fireEvent.click(within(screen.getByTestId("confirmer-retrait-hub")).getByRole("button", { name: "Retirer du hub" }));
    await waitFor(() => expect(calls.some((a) => a.method === "DELETE" && a.url.endsWith("/hub_settings/people/40"))).toBe(true));
  });

  it("projets : ajouter par la liste cherchable, retirer ; le dernier humain ne part pas", async () => {
    const calls = stub();
    renderPage();
    const block = await screen.findByTestId("acces-projets");
    fireEvent.click(within(block).getByTestId("ajouter-projet"));
    expect(await within(block).findByRole("alert")).toHaveTextContent("Choisis d'abord un projet.");

    const field = within(screen.getByTestId("projet-a-ajouter")).getByRole("combobox", { name: "Ajouter à un projet" });
    fireEvent.click(field);
    fireEvent.click(screen.getByRole("option", { name: "Haie Exemple" }));
    fireEvent.click(within(block).getByTestId("ajouter-projet"));
    await waitFor(() =>
      expect(
        calls.some((a) => a.method === "POST" && a.url.endsWith("/my/contacts/5/access/projects") && (a.body as { project_id: number }).project_id === 72),
      ).toBe(true),
    );

    fireEvent.click(within(block).getByRole("button", { name: "Retirer du projet Verger Exemple" }));
    await waitFor(() => expect(calls.some((a) => a.method === "DELETE" && a.url.endsWith("/my/contacts/5/access/projects/70"))).toBe(true));

    const last = within(block).getByRole("button", { name: "Retirer du projet Mare Exemple" });
    expect(last).toHaveAttribute("aria-disabled", "true");
    expect(last).toHaveAccessibleDescription("Dernière personne du projet.");
    fireEvent.click(last);
    expect(calls.some((a) => a.url.endsWith("/access/projects/71"))).toBe(false);
    await waitFor(() => expect(document.activeElement).toHaveAttribute("role", "alert"));
  });

  it("promouvoir en membre : confirmé dans la page, puis le focus va au titre du bloc", async () => {
    const calls = stub({ acces: INACTIVE, apres: { ...INACTIVE, my_semisto: { etat: "membre" } } });
    renderPage();
    fireEvent.click(await screen.findByTestId("promouvoir"));
    fireEvent.click(within(screen.getByTestId("confirmer-promotion")).getByRole("button", { name: "Promouvoir" }));
    await waitFor(() => expect(calls.some((a) => a.method === "POST" && a.url.endsWith("/contacto/contacts/5/portal_access"))).toBe(true));
    await waitFor(() => expect(document.activeElement).toHaveTextContent("Espace membre My Semisto"));
    expect(document.activeElement?.tagName).toBe("H2");
    expect(await screen.findByText("Membre de l'ASBL.")).toBeInTheDocument();
  });

  it("pas dans le hub : sans compte, l'activation crée et invite après confirmation", async () => {
    const calls = stub({ acces: INACTIVE, apres: ACTIVE });
    renderPage();
    const hub = await screen.findByTestId("acces-hub");
    expect(hub).toHaveTextContent("Pas encore de compte My Semisto.");
    expect(screen.getByTestId("acces-projets")).toHaveTextContent("Active la personne dans le hub");
    expect(screen.queryByTestId("prise-identite")).not.toBeInTheDocument();
    fireEvent.click(screen.getByTestId("activer"));
    expect(calls.some((a) => a.url.endsWith("/access/hub"))).toBe(false);
    fireEvent.click(within(screen.getByTestId("confirmer-activation")).getByRole("button", { name: "Créer et inviter" }));
    await waitFor(() => expect(calls.some((a) => a.method === "POST" && a.url.endsWith("/my/contacts/5/access/hub"))).toBe(true));
    expect(await screen.findByText("Actif·ve dans le hub.", { exact: false })).toBeInTheDocument();
    expect(document.activeElement).toHaveTextContent("Hub Semisto Wallonie");
  });

  it("ouvrir My Semisto au nom de : l'onglet s'ouvre dans le geste, puis reçoit l'adresse ; un refus le referme", async () => {
    const tab = { opener: {} as unknown, location: { href: "" }, close: vi.fn() };
    const open = vi.spyOn(window, "open").mockReturnValue(tab as unknown as Window);
    const calls = stub();
    renderPage();
    fireEvent.click(await screen.findByTestId("prise-identite"));
    expect(open).toHaveBeenCalledWith("about:blank", "_blank");
    expect(tab.opener).toBeNull();
    await waitFor(() => expect(tab.location.href).toBe("https://membres.exemple.org/verify?token=abc"));
    expect(calls.some((a) => a.method === "POST" && a.url.endsWith("/my/contacts/5/access/impersonation"))).toBe(true);

    cleanup();
    vi.unstubAllGlobals();
    stub({ takeover: 422 });
    renderPage();
    fireEvent.click(await screen.findByTestId("prise-identite"));
    await waitFor(() => expect(tab.close).toHaveBeenCalled());
    expect(await screen.findByRole("alert")).toHaveTextContent("Il faut une adresse e-mail et une fiche membre reliée");
  });

  it("une personne active, pour un superadmin : la prise d'identité d'équipe recharge l'app ici, sans onglet", async () => {
    const open = vi.spyOn(window, "open");
    const assign = vi.fn();
    vi.stubGlobal("location", { ...window.location, assign });
    const calls = stub({ acces: { ...ACTIVE, prise_identite: { possible: true, mode: "team", partielle: false } } });
    renderPage();
    expect(await screen.findByTestId("prise-identite-aide")).toHaveTextContent("tu agis à sa place");
    fireEvent.click(screen.getByTestId("prise-identite"));
    await waitFor(() => expect(assign).toHaveBeenCalledWith("/app"));
    expect(open).not.toHaveBeenCalled();
    expect(calls.some((a) => a.method === "POST" && a.url.endsWith("/my/contacts/5/access/impersonation"))).toBe(true);
  });

  it("une personne active, pour un admin non superadmin : l'écran dit que seul son espace membre s'ouvre", async () => {
    stub({ acces: { ...ACTIVE, prise_identite: { possible: true, mode: "member", partielle: true } } });
    renderPage();
    expect(await screen.findByTestId("prise-identite-aide")).toHaveTextContent("Son espace membre seulement");
  });
});
