import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ContactAcces, FicheContactCrm } from "../../api/contacts";
import { repondreSommaireVide } from "../../test/sommaireVide";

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

const FICHE = {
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
  liens: { modifier: "/app/contacts/5/modifier", fusion: "/contacto/merges/new?contact_id=5" },
  onglet_acces: true,
  academy: null,
  bookmarked: false,
  commentable: true,
  commentaires: [],
  activite: [],
} as FicheContactCrm;

const LENTILLES = [
  { cle: "contacto", libelle: "Contacts" },
  { cle: "academio", libelle: "Academy" },
];

const ACTIVE: ContactAcces = {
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
  lentilles: LENTILLES,
  projets: [
    { id: 70, nom: "Verger Exemple", url: "/app/projets/70", archive: false, role: "admin", dernier_humain: false, groupes: [] },
    { id: 71, nom: "Mare Exemple", url: "/app/projets/71", archive: false, role: "member", dernier_humain: true, groupes: [] },
  ],
  projets_ajoutables: [{ id: 72, nom: "Haie Exemple" }],
  activer: { possible: true, nouveau_compte: false },
  prise_identite: { possible: true, mode: "member", partielle: false },
  voit: { espace_membre: true, application: true, admin: false, projets: 2, projets_lisibles: 5, lentilles: ["Academy"] },
};

const INACTIVE: ContactAcces = {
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

type Appel = { url: string; method: string; body: unknown };

function stub({ acces = ACTIVE, prise = 201, apres = acces }: { acces?: ContactAcces; prise?: number; apres?: ContactAcces } = {}) {
  const appels: Appel[] = [];
  let etat = acces;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      appels.push({ url, method, body: init?.body ? JSON.parse(String(init.body)) : null });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.endsWith("/acces/prise-identite"))
        return prise === 201
          ? ok(
              etat.prise_identite.mode === "team"
                ? { mode: "team", redirect: "/app", message: "Tu es maintenant connecté·e en tant que Bruno." }
                : { mode: "member", url: "https://membres.exemple.org/verify?token=abc", expire_dans: 300 },
              201,
            )
          : ok({ error: { code: "impersonation_unavailable" } }, prise);
      if (method !== "GET") etat = apres;
      if (url.endsWith("/acces/hub")) return ok({ contact_acces: apres, invite: true }, 201);
      if (url.endsWith("/acces/projets") && method === "POST") return ok({ contact_acces: apres }, 201);
      if (url.includes("/acces/projets/") && method === "DELETE") return ok({ contact_acces: apres });
      if (url.endsWith("/my/contacts/5/acces")) return ok({ contact_acces: etat });
      if (url.endsWith("/my/contacts/5")) return ok({ contacts_fiche: FICHE });
      if (url.includes("/lentilles") || url.includes("/hub_settings/") || url.includes("/lien-connexion"))
        return ok({ envoye_a: "alice@exemple.org" }, method === "POST" ? 201 : 200);
      return ok({});
    }),
  );
  return appels;
}

function renderPage() {
  const router = createMemoryRouter(routes, { initialEntries: ["/contacts/5?onglet=acces"] });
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
    expect(screen.getByRole("link", { name: "Verger Exemple" })).toHaveAttribute("href", "/projets/70");
    const voit = screen.getByTestId("acces-voit");
    expect(within(voit).getByRole("heading", { name: "Ce que Alice voit" })).toBeInTheDocument();
    expect(voit).toHaveTextContent("2 projets comme membre");
    expect(voit).toHaveTextContent("5 projets du hub en lecture");
    expect(voit).toHaveTextContent("La lentille Academy");
  });

  it("les gestes des Réglages : lentille, rôle et lien de connexion partent vers leurs routes", async () => {
    const appels = stub();
    renderPage();
    const hub = await screen.findByTestId("acces-hub");
    fireEvent.click(within(hub).getByRole("checkbox", { name: /Contacts/ }));
    await waitFor(() =>
      expect(
        appels.some(
          (a) => a.method === "POST" && a.url.endsWith("/my/hub/reglages/personnes/40/lentilles") && (a.body as { lentille: string }).lentille === "contacto",
        ),
      ).toBe(true),
    );
    fireEvent.click(within(hub).getByRole("checkbox", { name: "Admin du hub" }));
    await waitFor(() =>
      expect(appels.some((a) => a.method === "PATCH" && a.url.endsWith("/hub_settings/people/40/role") && (a.body as { role: string }).role === "admin")).toBe(
        true,
      ),
    );
    fireEvent.click(screen.getByTestId("lien-connexion"));
    await waitFor(() => expect(appels.some((a) => a.method === "POST" && a.url.endsWith("/my/hub/reglages/personnes/40/lien-connexion"))).toBe(true));
    expect(await screen.findByText("Lien de connexion envoyé à Alice EXEMPLE.")).toBeInTheDocument();
  });

  it("niveau Projets et rôle dans un projet : les deux listes partent vers les routes des Réglages", async () => {
    const appels = stub();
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
        appels.some(
          (a) =>
            a.method === "PATCH" &&
            a.url.endsWith("/my/hub/reglages/personnes/40/projects_access") &&
            (a.body as { projects_access: string }).projects_access === "own",
        ),
      ).toBe(true),
    );
    expect(await screen.findByText("Projets de Alice EXEMPLE : Ses projets.")).toBeInTheDocument();

    const projets = screen.getByTestId("acces-projets");
    const verger = within(projets).getByRole("combobox", { name: "Rôle dans Verger Exemple" });
    expect(verger).toHaveValue("admin");
    expect(within(projets).getByRole("combobox", { name: "Rôle dans Mare Exemple" })).toHaveValue("member");
    expect(
      within(verger)
        .getAllByRole("option")
        .map((o) => o.textContent),
    ).toEqual(["Membre", "Admin du projet"]);
    fireEvent.change(verger, { target: { value: "member" } });
    await waitFor(() =>
      expect(
        appels.some(
          (a) => a.method === "PATCH" && a.url.endsWith("/my/hub/reglages/projets/70/members/9/role") && (a.body as { role: string }).role === "member",
        ),
      ).toBe(true),
    );
    expect(await screen.findByText("Alice EXEMPLE : Membre de « Verger Exemple ».")).toBeInTheDocument();
  });

  it("seul·e admin : la case du rôle est bloquée et dit pourquoi, aucune requête", async () => {
    const appels = stub({ acces: { ...ACTIVE, hub: { ...ACTIVE.hub, role: "admin", seul_admin: true } } });
    renderPage();
    const role = await screen.findByRole("checkbox", { name: "Admin du hub" });
    expect(role).toHaveAttribute("aria-disabled", "true");
    expect(role).toHaveAccessibleDescription("Seul·e admin du hub : ce rôle reste tant qu'il n'y a pas d'autre admin.");
    fireEvent.click(role);
    expect(appels.some((a) => a.url.includes("/role"))).toBe(false);
  });

  it("retirer du hub : confirmé dans la page, par la route des Réglages", async () => {
    const appels = stub();
    renderPage();
    fireEvent.click(await screen.findByTestId("retirer-du-hub"));
    fireEvent.click(within(screen.getByTestId("confirmer-retrait-hub")).getByRole("button", { name: "Retirer du hub" }));
    await waitFor(() => expect(appels.some((a) => a.method === "DELETE" && a.url.endsWith("/hub_settings/people/40"))).toBe(true));
  });

  it("projets : ajouter par la liste cherchable, retirer ; le dernier humain ne part pas", async () => {
    const appels = stub();
    renderPage();
    const bloc = await screen.findByTestId("acces-projets");
    fireEvent.click(within(bloc).getByTestId("ajouter-projet"));
    expect(await within(bloc).findByRole("alert")).toHaveTextContent("Choisis d'abord un projet.");

    const champ = within(screen.getByTestId("projet-a-ajouter")).getByRole("combobox", { name: "Ajouter à un projet" });
    fireEvent.click(champ);
    fireEvent.click(screen.getByRole("option", { name: "Haie Exemple" }));
    fireEvent.click(within(bloc).getByTestId("ajouter-projet"));
    await waitFor(() =>
      expect(
        appels.some((a) => a.method === "POST" && a.url.endsWith("/my/contacts/5/acces/projets") && (a.body as { project_id: number }).project_id === 72),
      ).toBe(true),
    );

    fireEvent.click(within(bloc).getByRole("button", { name: "Retirer du projet Verger Exemple" }));
    await waitFor(() => expect(appels.some((a) => a.method === "DELETE" && a.url.endsWith("/my/contacts/5/acces/projets/70"))).toBe(true));

    const dernier = within(bloc).getByRole("button", { name: "Retirer du projet Mare Exemple" });
    expect(dernier).toHaveAttribute("aria-disabled", "true");
    expect(dernier).toHaveAccessibleDescription("Dernière personne du projet.");
    fireEvent.click(dernier);
    expect(appels.some((a) => a.url.endsWith("/acces/projets/71"))).toBe(false);
    await waitFor(() => expect(document.activeElement).toHaveAttribute("role", "alert"));
  });

  it("promouvoir en membre : confirmé dans la page, puis le focus va au titre du bloc", async () => {
    const appels = stub({ acces: INACTIVE, apres: { ...INACTIVE, my_semisto: { etat: "membre" } } });
    renderPage();
    fireEvent.click(await screen.findByTestId("promouvoir"));
    fireEvent.click(within(screen.getByTestId("confirmer-promotion")).getByRole("button", { name: "Promouvoir" }));
    await waitFor(() => expect(appels.some((a) => a.method === "POST" && a.url.endsWith("/contacto/contacts/5/portal_access"))).toBe(true));
    await waitFor(() => expect(document.activeElement).toHaveTextContent("Espace membre My Semisto"));
    expect(document.activeElement?.tagName).toBe("H2");
    expect(await screen.findByText("Membre de l'ASBL.")).toBeInTheDocument();
  });

  it("pas dans le hub : sans compte, l'activation crée et invite après confirmation", async () => {
    const appels = stub({ acces: INACTIVE, apres: ACTIVE });
    renderPage();
    const hub = await screen.findByTestId("acces-hub");
    expect(hub).toHaveTextContent("Pas encore de compte My Semisto.");
    expect(screen.getByTestId("acces-projets")).toHaveTextContent("Active la personne dans le hub");
    expect(screen.queryByTestId("prise-identite")).not.toBeInTheDocument();
    fireEvent.click(screen.getByTestId("activer"));
    expect(appels.some((a) => a.url.endsWith("/acces/hub"))).toBe(false);
    fireEvent.click(within(screen.getByTestId("confirmer-activation")).getByRole("button", { name: "Créer et inviter" }));
    await waitFor(() => expect(appels.some((a) => a.method === "POST" && a.url.endsWith("/my/contacts/5/acces/hub"))).toBe(true));
    expect(await screen.findByText("Actif·ve dans le hub.", { exact: false })).toBeInTheDocument();
    expect(document.activeElement).toHaveTextContent("Hub Semisto Wallonie");
  });

  it("ouvrir My Semisto au nom de : l'onglet s'ouvre dans le geste, puis reçoit l'adresse ; un refus le referme", async () => {
    const onglet = { opener: {} as unknown, location: { href: "" }, close: vi.fn() };
    const open = vi.spyOn(window, "open").mockReturnValue(onglet as unknown as Window);
    const appels = stub();
    renderPage();
    fireEvent.click(await screen.findByTestId("prise-identite"));
    expect(open).toHaveBeenCalledWith("about:blank", "_blank");
    expect(onglet.opener).toBeNull();
    await waitFor(() => expect(onglet.location.href).toBe("https://membres.exemple.org/verify?token=abc"));
    expect(appels.some((a) => a.method === "POST" && a.url.endsWith("/my/contacts/5/acces/prise-identite"))).toBe(true);

    cleanup();
    vi.unstubAllGlobals();
    stub({ prise: 422 });
    renderPage();
    fireEvent.click(await screen.findByTestId("prise-identite"));
    await waitFor(() => expect(onglet.close).toHaveBeenCalled());
    expect(await screen.findByRole("alert")).toHaveTextContent("Il faut une adresse e-mail et une fiche membre reliée");
  });

  it("une personne active, pour un superadmin : la prise d'identité d'équipe recharge l'app ici, sans onglet", async () => {
    const open = vi.spyOn(window, "open");
    const assign = vi.fn();
    vi.stubGlobal("location", { ...window.location, assign });
    const appels = stub({ acces: { ...ACTIVE, prise_identite: { possible: true, mode: "team", partielle: false } } });
    renderPage();
    expect(await screen.findByTestId("prise-identite-aide")).toHaveTextContent("tu agis à sa place");
    fireEvent.click(screen.getByTestId("prise-identite"));
    await waitFor(() => expect(assign).toHaveBeenCalledWith("/app"));
    expect(open).not.toHaveBeenCalled();
    expect(appels.some((a) => a.method === "POST" && a.url.endsWith("/my/contacts/5/acces/prise-identite"))).toBe(true);
  });

  it("une personne active, pour un admin non superadmin : l'écran dit que seul son espace membre s'ouvre", async () => {
    stub({ acces: { ...ACTIVE, prise_identite: { possible: true, mode: "member", partielle: true } } });
    renderPage();
    expect(await screen.findByTestId("prise-identite-aide")).toHaveTextContent("Son espace membre seulement");
  });
});
