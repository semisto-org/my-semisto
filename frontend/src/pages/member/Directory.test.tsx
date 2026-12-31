import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Directory, MemberCard, MemberRecord } from "../../api/directory";
import { waitFocus } from "../../test/waitFor";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import { probeRetry, stubRetainedFailure } from "../../test/followUpFailure";

const ME = (member_space: boolean) => ({
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
    member_space: member_space,
  },
});

const card = (id: number, name: string, extra: Partial<MemberCard> = {}): MemberCard => ({
  id,
  name: name,
  letter: name[0]!.toUpperCase(),
  city: null,
  municipality: null,
  municipality_key: null,
  bio: null,
  skills: [],
  color: "#5b5781",
  initials: name.slice(0, 2).toUpperCase(),
  avatar_url: null,
  position: null,
  ...extra,
});

const DIRECTORY: Directory = {
  stats: { members: 3, municipalities: 2 },
  directory_invitation: false,
  me: { id: 1, municipality: "Namur", municipality_key: "namur", position: [50.46, 4.87] },
  popular: [
    { label: "Greffe", number: 2, key: "greffe" },
    { label: "Mares", number: 1, key: "mares" },
  ],
  members: [
    card(2, "Ali Exemple", { city: "Les 4 Sources, Yvoir", municipality: "Yvoir", skills: ["Greffe", "Mares", "Haies", "Taille"], bio: "Je greffe tout." }),
    card(3, "Bea Fictive", { city: "Namur", municipality: "Namur", skills: ["greffe"] }),
    card(4, "Zoé Essai", { city: "Liège", municipality: "Liège" }),
  ],
};

const RECORD: MemberRecord = {
  ...DIRECTORY.members[0]!,
  bio_html: "<p>Je greffe tout.</p>",
  email: "ali@exemple.org",
  phone: "0470 12 34 56",
  dialable: "0470123456",
  linkedin: "https://linkedin.com/in/ali",
  activities: [{ id: 9, name: "Taille douce des fruitiers", dates: "4 nov. 2026", color: "#b01a19" }],
  semos: true,
};

type Call = { method: string; url: string };

function stub({ directory = DIRECTORY as Directory | number, record_sheet: record = RECORD as MemberRecord | number, space = true } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      calls.push({ method: init.method ?? "GET", url });
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME(space)), { status: 200 }));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      const answer = (body: unknown, keyJson: string) =>
        typeof body === "number"
          ? Promise.resolve(new Response(JSON.stringify({ error: { code: body === 403 ? "not_a_member" : "not_found" } }), { status: body }))
          : Promise.resolve(new Response(JSON.stringify({ [keyJson]: structuredClone(body) }), { status: 200 }));
      if (/\/my\/directory\/\d+$/.test(url)) return answer(record, "member");
      if (url.endsWith("/my/directory")) return answer(directory, "directory");
      return Promise.resolve(new Response(JSON.stringify({}), { status: 200 }));
    }),
  );
  return calls;
}

function renderPage(path = "/member/directory") {
  const router = createMemoryRouter(routes, { initialEntries: [path] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const names = () => screen.queryAllByTestId("dir-card").map((c) => c.querySelector(".an-card__name")?.textContent);

describe("Annuaire de l'Espace Membre", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("l'en-tête, les visages A→Z groupés par lettre, et le titre prend le focus", async () => {
    stub();
    renderPage();
    await waitFocus("heading", { level: 1, name: "Notre annuaire de la forêt comestible" });
    expect(screen.getByTestId("dir-stat-members").textContent).toBe("3 membres");
    expect(screen.getByTestId("dir-stat-cities").textContent).toBe("2 communes");
    expect(screen.getAllByTestId("dir-group").map((g) => g.getAttribute("aria-label"))).toEqual(["Lettre A", "Lettre B", "Lettre Z"]);
    expect(names()).toEqual(["Ali Exemple", "Bea Fictive", "Zoé Essai"]);
    const ali = screen.getAllByTestId("dir-card")[0]!;
    expect(
      within(ali)
        .getByRole("link", { name: /^Ali Exemple ?, ouvrir sa fiche$/ })
        .getAttribute("href"),
    ).toBe("/member/directory/2");
    // Trois compétences au plus, puis « +1 ».
    expect(
      within(ali)
        .getAllByRole("button")
        .map((b) => b.textContent),
    ).toEqual(["Greffe", "Mares", "Haies"]);
    expect(within(ali).getByText("+1").textContent).toBe("+1 autre compétence");
  });

  it("la recherche porte sur le nom, la ville, la bio et les compétences, et dit quand rien ne répond", async () => {
    stub();
    renderPage();
    const field = await screen.findByRole("searchbox", { name: "Rechercher un membre" });
    fireEvent.change(field, { target: { value: "liège" } });
    await waitFor(() => expect(names()).toEqual(["Zoé Essai"]));
    expect(screen.getByTestId("dir-count").textContent).toBe("1 membre pour « liège »");
    fireEvent.change(field, { target: { value: "greffe" } });
    await waitFor(() => expect(names()).toEqual(["Ali Exemple", "Bea Fictive"]));
    fireEvent.change(field, { target: { value: "personne" } });
    expect((await screen.findByTestId("dir-no-results")).textContent).toBe("Aucun résultat pour « personne »");
  });

  it("une compétence (populaire ou sur un visage) filtre, se combine à la recherche, et se retire", async () => {
    stub();
    renderPage();
    const popular = await screen.findByTestId("dir-popular-skills");
    const registry = within(popular).getByRole("button", { name: /Greffe/ });
    fireEvent.click(registry);
    expect(registry.getAttribute("aria-pressed")).toBe("true");
    await waitFor(() => expect(names()).toEqual(["Ali Exemple", "Bea Fictive"]));
    // Le tag « greffe » de Bea (casse différente) est aussi pressé.
    expect(within(screen.getAllByTestId("dir-card")[1]!).getByRole("button", { name: "greffe" }).getAttribute("aria-pressed")).toBe("true");
    fireEvent.change(screen.getByRole("searchbox"), { target: { value: "namur" } });
    await waitFor(() => expect(names()).toEqual(["Bea Fictive"]));
    fireEvent.change(screen.getByRole("searchbox"), { target: { value: "" } });
    await waitFor(() => expect(screen.getByTestId("dir-count").textContent).toBe("2 membres pour « Greffe »"));
    // Le bouton retiré disparaît : le focus revient à la compétence populaire.
    fireEvent.click(screen.getByRole("button", { name: "Retirer le filtre : Greffe" }));
    await waitFor(() => expect(names()).toHaveLength(3));
    await waitFor(() => expect(document.activeElement).toBe(registry));

    // Depuis un visage : « Mares » ne garde qu'Ali.
    fireEvent.click(within(screen.getAllByTestId("dir-card")[0]!).getByRole("button", { name: "Mares" }));
    await waitFor(() => expect(names()).toEqual(["Ali Exemple"]));
  });

  it("la fiche s'ouvre par-dessus : coordonnées, Semos, LinkedIn, compétences, activités ; Fermer revient à la liste", async () => {
    const calls = stub();
    const router = renderPage("/member/directory/2");
    const record = await screen.findByTestId("dir-fiche");
    await within(record).findByRole("heading", { level: 2, name: "Ali Exemple" });
    await waitFocus("heading", { level: 2, name: "Ali Exemple" });
    expect(calls.some((a) => a.url.endsWith("/api/v1/my/directory/2"))).toBe(true);
    expect(within(record).getByTestId("dir-fiche-email").getAttribute("href")).toBe("mailto:ali@exemple.org");
    expect(within(record).getByTestId("dir-fiche-phone").getAttribute("href")).toBe("tel:0470123456");
    expect(within(record).getByRole("link", { name: "Envoyer des Semos" }).getAttribute("href")).toBe("/semos/send?to=2");
    expect(within(record).getByTestId("dir-fiche-linkedin").getAttribute("target")).toBe("_blank");
    expect(within(record).getByTestId("dir-fiche-linkedin").textContent).toBe("LinkedIn (nouvel onglet)");
    expect(within(record).getByTestId("dir-fiche-activities").textContent).toContain("Taille douce des fruitiers");
    fireEvent.click(within(record).getByRole("button", { name: "Fermer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/member/directory"));
    expect(screen.queryByTestId("dir-fiche")).toBeNull();
  });

  it("une compétence de la fiche ferme la fiche et filtre la liste", async () => {
    stub();
    const router = renderPage("/member/directory/2");
    const record = await screen.findByTestId("dir-fiche");
    fireEvent.click(await within(record).findByRole("button", { name: "Mares" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/member/directory"));
    await waitFor(() => expect(names()).toEqual(["Ali Exemple"]));
    expect(screen.getByTestId("dir-active-filter").textContent).toContain("Mares");
    // Le focus revient à « Mares » parmi les compétences populaires.
    fireEvent.click(screen.getByRole("button", { name: "Retirer le filtre : Mares" }));
    await waitFor(() => expect(document.activeElement).toBe(within(screen.getByTestId("dir-popular-skills")).getByRole("button", { name: /Mares/ })));
    // « Haies » ne l'est pas : le focus revient au champ de recherche.
    fireEvent.click(within(screen.getAllByTestId("dir-card")[0]!).getByRole("button", { name: "Haies" }));
    fireEvent.click(await screen.findByRole("button", { name: "Retirer le filtre : Haies" }));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("searchbox")));
  });

  it("sans Semos ni téléphone ni activités, la fiche le dit ; un membre hors annuaire répond 404", async () => {
    stub({ record_sheet: { ...RECORD, semos: false, phone: null, dialable: null, linkedin: null, activities: [] } });
    renderPage("/member/directory/2");
    const record = await screen.findByTestId("dir-fiche");
    await within(record).findByRole("heading", { name: "Ali Exemple" });
    expect(within(record).queryByTestId("dir-fiche-semos")).toBeNull();
    expect(within(record).queryByTestId("dir-fiche-phone")).toBeNull();
    expect(within(record).getByTestId("dir-fiche-no-activities").textContent).toBe("Aucune activité enregistrée pour le moment.");
    cleanup();
    vi.unstubAllGlobals();

    stub({ record_sheet: 404 });
    renderPage("/member/directory/77");
    expect(await screen.findByRole("heading", { name: "Ce membre n'est pas dans l'annuaire" })).toBeTruthy();
  });

  it("réservé aux membres de l'association ; une invitation pour qui n'y figure pas", async () => {
    stub({ directory: 403 });
    renderPage();
    expect((await screen.findByTestId("dir-reserve")).textContent).toContain("L'annuaire est réservé aux membres de l'association.");
    cleanup();
    vi.unstubAllGlobals();

    stub({ directory: { ...DIRECTORY, directory_invitation: true } });
    renderPage();
    expect(await screen.findByTestId("directory-invite")).toBeTruthy();
  });

  it("un annuaire vide le dit", async () => {
    stub({ directory: { ...DIRECTORY, stats: { members: 0, municipalities: 0 }, popular: [], members: [] } });
    renderPage();
    expect((await screen.findByTestId("dir-empty")).textContent).toContain("Aucun contact pour le moment");
    expect(screen.queryByRole("searchbox")).toBeNull();
  });

  it("page principale : pas de fil d'Ariane", async () => {
    stub({ space: false });
    renderPage();
    await screen.findByTestId("annuaire");
    expect(screen.queryByRole("navigation", { name: "Fil d'Ariane" })).not.toBeInTheDocument();
  });

  it("un échec garde « Réessayer » monté pendant le nouvel essai, et le focus dessus", async () => {
    const { relacher } = stubRetainedFailure(ME(true));
    renderPage();
    await probeRetry({ alert: "Impossible de charger l'annuaire.", loading: "Chargement de l'annuaire…", relacher });
  });
});
