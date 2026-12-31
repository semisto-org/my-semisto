import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../../app/App";
import type { Trainers, Identity, Participants, Network } from "../../../api/academyDirectory";
import { answerEmptyTableOfContents } from "../../../test/emptyTableOfContents";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const tab = (key: string, label: string, url: string) => ({ key: key, label: label, url });
const FRAME = {
  tabs: [
    tab("activities", "Activités", "/app/academy"),
    tab("tasks", "Tâches", "/academio/tasks"),
    tab("contacts", "Annuaire", "/app/academy/directory"),
  ],
  subtabs: [
    tab("participants", "Participant·es", "/app/academy/directory"),
    tab("facilitators", "Formateur·rices", "/app/academy/directory/trainers"),
    tab("venues", "Lieux", "/app/academy/directory/venues"),
    tab("directory", "Réseau Academy", "/app/academy/directory/network"),
  ],
};

const identity = (id: number, name: string, row: string | null = null): Identity => ({
  id, name: name, initials: name.split(" ").map((m) => m[0]).join(""), organisation: false, row: row, url: `/app/academy/contacts/${id}`,
});

const PARTICIPANTS: Participants = {
  ...FRAME, total: 2, page: 1, pages: 2,
  filters: {
    q: "", type_id: null, session_id: null,
    types: [{ id: 1, name: "Taille" }, { id: 2, name: "Greffe" }],
    sessions: [
      { id: 10, name: "Concevoir sa forêt comestible", from: "2027-03-06" },
      { id: 11, name: "Taille d'hiver", from: null },
      { id: 12, name: "Greffe de printemps", from: "2027-04-10" },
    ],
  },
  people: [
    {
      contact: identity(5, "Alice EXEMPLE", "alice@exemple.org"),
      activities: [{ id: 10, name: "Concevoir sa forêt comestible", url: "/participant_lists/3/overview" }, { id: 11, name: "Taille d'hiver", url: "/participant_lists/4/overview" }],
      more_activities: 2, feedbacks: 3, balance_due_cents: 6000, asbl_member: true, last_visit: "2026-09-14",
    },
    { contact: identity(6, "Bruno EXEMPLE"), activities: [], more_activities: 0, feedbacks: 0, balance_due_cents: 0, asbl_member: false, last_visit: null },
  ],
};

const TRAINERS: Trainers = {
  ...FRAME, total: 1, page: 1, pages: 1, actions: { add: "/app/academy/contacts/new?role=facilitator" },
  people: [{
    contact: identity(7, "Chloé EXEMPLE"),
    next_one: { id: 10, name: "Concevoir sa forêt comestible", url: "/participant_lists/3/overview", from: "2027-03-06", until: "2027-03-07" },
    upcoming: 1, past: 2, types: [{ id: 1, name: "Taille", color: "#EF4444" }],
  }],
};

const network = (q = ""): Network => ({
  ...FRAME, total: 1, page: 1, pages: 1, actions: { add: "/app/academy/contacts/new" },
  filters: { q, tag_id: null, labels: [{ id: 4, name: "lieu de formation" }] },
  contacts: [{ contact: identity(8, "Denis EXEMPLE"), labels: ["lieu de formation"], asbl_member: false, last_visit: null, comments: 2 }],
  outside_directory: q
    ? { total: 1, contacts: [{ id: 9, name: "Eva EXEMPLE", initials: "EE", organisation: false, email: "eva@exemple.org", phone: null, labels: [] }], create_url: `/app/academy/contacts/new?q=${q}` }
    : null,
});

function stub({ grants = ["academio"], status: status = 200 }: { grants?: string[]; status?: number } = {}) {
  const calls: { url: string; method: string }[] = [];
  let added = false;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      calls.push({ url, method: init?.method ?? "GET" });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (status !== 200 && url.includes("/my/academy/directory/")) return ok({ error: { code: "insufficient_scope" } }, status);
      if (url.includes("/network/9/add")) {
        added = true;
        return ok({ contact: { id: 9, name: "Eva EXEMPLE" }, message: "Eva EXEMPLE est maintenant dans le Réseau Academy." });
      }
      if (url.includes("/directory/participants")) {
        const p = new URL(url, "http://x").searchParams;
        const number = (key: string) => (p.get(key) ? Number(p.get(key)) : null);
        return ok({ academy_directory: { ...PARTICIPANTS, page: number("page") ?? 1, filters: { ...PARTICIPANTS.filters, q: p.get("q") ?? "", type_id: number("type_id"), session_id: number("session_id") } } });
      }
      if (url.includes("/directory/trainers")) return ok({ academy_directory: TRAINERS });
      if (url.includes("/directory/network")) {
        const q = new URL(url, "http://x").searchParams.get("q") ?? "";
        const r = network(q);
        if (added) r.contacts.push({ contact: identity(9, "Eva EXEMPLE", "eva@exemple.org"), labels: [], asbl_member: false, last_visit: null, comments: 0 });
        return ok({ academy_directory: r });
      }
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

describe("Academy, Annuaire", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("Participant·es : pas de fil d'Ariane, onglets, et les champs de la v1 sur chaque ligne", async () => {
    stub();
    renderPage("/academy/directory");
    const rows = await screen.findAllByTestId("participant");
    expect(screen.queryByRole("navigation", { name: "Fil d'Ariane" })).not.toBeInTheDocument();
    expect(within(screen.getByRole("navigation", { name: "Sections de l'Academy" })).getByRole("link", { name: "Annuaire" })).toHaveAttribute("aria-current", "page");
    const under = screen.getByRole("navigation", { name: "Annuaire" });
    expect(within(under).getAllByRole("link").map((l) => l.textContent)).toEqual(["Participant·es", "Formateur·rices", "Lieux", "Réseau Academy"]);
    expect(within(under).getByRole("link", { name: "Participant·es" })).toHaveAttribute("aria-current", "page");

    const alice = rows[0]!;
    expect(within(alice).getByRole("link", { name: "Alice EXEMPLE" })).toHaveAttribute("href", "/academy/contacts/5");
    expect(alice).toHaveTextContent("alice@exemple.org");
    expect(within(alice).getByRole("link", { name: "Taille d'hiver" })).toHaveAttribute("href", "/participant_lists/4/overview");
    expect(within(alice).getByTestId("participant-activites")).toHaveTextContent("+2 autres");
    expect(within(alice).getByTestId("participant-retours")).toHaveTextContent("3");
    expect(within(alice).getByTestId("participant-solde").textContent).toMatch(/60,00\s€/);
    expect(within(alice).getByTestId("contact-asbl")).toHaveTextContent("Membre");
    expect(within(alice).getByTestId("contact-my-semisto")).toHaveTextContent("14 sept. 2026");
    const bruno = rows[1]!;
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
    const after = screen.getByRole("navigation", { name: "Pagination" });
    expect(within(after).getByText("Suivant")).toHaveAttribute("aria-disabled", "true");
    expect(within(after).getByRole("link", { name: "Précédent" })).toHaveAttribute("href", "/academy/directory");
  });

  it("le filtre par session se cherche en tapant, se choisit au clavier, et part dans la requête", async () => {
    const calls = stub();
    const router = renderPage("/academy/directory?page=2");
    await screen.findAllByTestId("participant");
    const field = screen.getByRole("combobox", { name: "Filtrer par session" });
    expect(field).toHaveValue("Toutes les sessions");
    field.focus();
    fireEvent.change(field, { target: { value: "greffe" } });
    const list = screen.getByRole("listbox", { name: "Filtrer par session" });
    expect(within(list).getAllByRole("option").map((o) => o.textContent)).toEqual(["Greffe de printemps · 10 avr. 2027"]);
    fireEvent.keyDown(field, { key: "Enter" });
    await waitFor(() => expect(router.state.location.search).toBe("?session_id=12"));
    await waitFor(() => expect(calls.some((a) => a.url.includes("/directory/participants?session_id=12"))).toBe(true));
    expect(document.activeElement).toBe(field);

    // Sans accents ni majuscules : « foret » trouve « forêt comestible ».
    fireEvent.change(field, { target: { value: "FORET" } });
    expect(within(list).getAllByRole("option")).toHaveLength(1);
    fireEvent.keyDown(field, { key: "Escape" });
    expect(list).not.toBeVisible();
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
    const calls = stub({ grants: [] });
    renderPage("/academy/directory/network");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
    expect(calls.some((a) => a.url.includes("/directory/"))).toBe(false);
    cleanup();
    vi.unstubAllGlobals();

    stub({ status: 403 });
    renderPage("/academy/directory/venues");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
  });

  it("Formateur·rices : prochaine session, sessions animées, types ; l'ajout ouvre le formulaire React", async () => {
    stub();
    renderPage("/academy/directory/trainers");
    const row = (await screen.findAllByTestId("formateur"))[0]!;
    expect(within(row).getByRole("link", { name: "Concevoir sa forêt comestible" })).toHaveAttribute("href", "/participant_lists/3/overview");
    expect(within(row).getByTestId("formateur-prochaine")).toHaveTextContent("6 au 7 mars 2027");
    expect(within(row).getByTestId("formateur-animees")).toHaveTextContent("1 à venir · 2 passées");
    expect(row).toHaveTextContent("Taille");
    expect(screen.getByRole("link", { name: "Ajouter un·e formateur·rice" })).toHaveAttribute("href", "/academy/contacts/new?role=facilitator");
    expect(screen.getByTestId("formateurs-compte")).toHaveTextContent("1 formateur·rice");
  });

  it("Réseau Academy : la recherche montre les autres contacts du hub ; Ajouter à Academy annonce et place le focus sur la personne", async () => {
    const calls = stub();
    renderPage("/academy/directory/network?q=eva");
    const section = await screen.findByTestId("hors-annuaire");
    const denis = screen.getAllByTestId("reseau-contact")[0]!;
    expect(within(denis).getByTestId("contact-commentaires")).toHaveTextContent("2");
    expect(denis).toHaveTextContent("lieu de formation");
    expect(within(section).getByText("eva@exemple.org")).toBeInTheDocument();
    const fresh = screen.getByRole("link", { name: "Nouveau contact" });
    expect(fresh).toHaveAttribute("href", "/academy/contacts/new");
    expect(fresh).toHaveClass("bg-vert-action", "rounded-icone");
    expect(fresh).not.toHaveClass("bg-encre");
    expect(within(section).getByRole("link", { name: "Créer « eva »" })).toHaveAttribute("href", "/academy/contacts/new?q=eva");

    const button = within(section).getByRole("button", { name: /Ajouter à Academy\s*: Eva EXEMPLE/ });
    fireEvent.click(button);
    await waitFor(() => expect(screen.getByTestId("reseau-annonce")).toHaveTextContent("Eva EXEMPLE est maintenant dans le Réseau Academy."));
    expect(calls.some((a) => a.url.endsWith("/my/academy/directory/network/9/add") && a.method === "POST")).toBe(true);
    await waitFor(() => expect(document.activeElement?.closest("[data-testid=reseau-contact]")).not.toBeNull());
    expect(document.activeElement).toHaveTextContent("Eva EXEMPLE");

  });
});
