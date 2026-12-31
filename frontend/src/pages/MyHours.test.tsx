import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { MyTimesheets, TimesheetEntry, TimesheetForm } from "../api/myTimesheets";
import { waitFocus } from "../test/waitFor";
import { renderPage } from "../test/hubSettings";
import { answerEmptyTableOfContents } from "../test/emptyTableOfContents";

const row = (id: number, worked_on: string, extra: Partial<TimesheetEntry> = {}): TimesheetEntry => ({
  id,
  worked_on,
  project: { id: 4, name: "Verger" },
  description: "Taille",
  hours: 2,
  nature: "billable",
  kilometers: 0,
  kilometers_locked: false,
  trashable: true,
  edit_url: `/timesheets/${id}/edit`,
  ...extra,
});

const year: MyTimesheets = {
  from: "2026-01-01",
  to: "2026-11-18",
  preset: "year",
  ratio: { share: 75, total_hours: 8, within_package_hours: 5, beyond_package_hours: 1, volunteer_hours: 2, billable_hours: 6, value_cents: 25000, valued_hours: 5 },
  by_project: [
    { project_id: 4, name: "Verger", hours: 6, within_package_hours: 5, beyond_package_hours: 1, volunteer_hours: 0, reporting_url: "/projects/4/reporting" },
    { project_id: 5, name: "Potager", hours: 2, within_package_hours: 0, beyond_package_hours: 0, volunteer_hours: 2, reporting_url: null },
  ],
  entries: [
    row(11, "2026-11-10", { nature: "beyond_package", hours: 1, kilometers: 12, kilometers_locked: true }),
    row(10, "2026-11-03", { hours: 5 }),
    row(9, "2026-06-01", { nature: "volunteer", project: { id: 5, name: "Potager" }, description: null }),
  ],
  csv_url: "/api/v1/my/timesheets/export?from=2026-01-01&preset=year&to=2026-11-18",
};

const formEl: TimesheetForm = {
  today: "2026-11-18",
  note_max: 140,
  designer_url: "https://terranova.exemple.org/time_entries",
  groups: [
    { label: "Cercle", projects: [{ id: 4, name: "Verger" }, { id: 6, name: "Pépinière" }] },
    { label: "Formation", projects: [{ id: 5, name: "Potager" }] },
  ],
  today_entries: [{ id: 30, project: "Verger", hours: 2, nature: "volunteer" }],
};

type Call = { url: string; method: string; body?: Record<string, unknown> };

// `ecrire` répond aux écritures (statut, corps) ; sans lui, tout réussit.
function stub(answer: (p: URLSearchParams) => MyTimesheets, write?: (a: Call) => [number, unknown] | undefined) {
  const calls: URLSearchParams[] = [];
  const writings: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      const method = init?.method ?? "GET";
      if (url.endsWith("/me")) {
        return ok({ me: { id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [] } });
      }
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (method !== "GET") {
        const a: Call = { url, method, body: init?.body ? JSON.parse(String(init.body)) : undefined };
        writings.push(a);
        const r = write?.(a);
        if (r) return ok(r[1], r[0]);
        return method === "DELETE" ? Promise.resolve(new Response(null, { status: 204 })) : ok({ recording: { id: 99 } }, method === "POST" ? 201 : 200);
      }
      if (url.startsWith("/api/v1/my/timesheets/report")) {
        const p = new URLSearchParams(url.split("?")[1] ?? "");
        calls.push(p);
        return ok({ my_timesheets: answer(p) });
      }
      if (url === "/api/v1/my/timesheets/form") return ok({ timesheet_form: formEl });
      return ok({});
    }),
  );
  return { calls, writings };
}

describe("Mes heures", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le résumé par projet et son total, puis la part facturée ; le détail par mois avec son sous-total ; l'export", async () => {
    stub(() => year);
    renderPage("/my/timesheets");
    await waitFocus("heading", { level: 1, name: "Mes heures" });
    expect(screen.getByRole("link", { name: "Cette année" })).toHaveAttribute("aria-current", "page");
    expect(screen.getByTestId("mes-heures-etat")).toHaveTextContent("3 lignes du 1 janvier 2026 au 18 novembre 2026");
    const ratio = screen.getByRole("region", { name: "Facturé vs bénévole" });
    expect(within(ratio).getByTestId("ratio-part")).toHaveTextContent("75 % facturé");
    expect(within(ratio).getByTestId("ratio-valeur")).toHaveTextContent("250,00 €");

    const projects = screen.getAllByTestId("mes-heures-projet");
    expect(projects.map((p) => within(p).getByRole("heading").textContent)).toEqual(["Verger", "Potager"]);
    expect(within(projects[0]!).getByRole("link", { name: "Reporting du projet Verger" })).toHaveAttribute("href", "/projects/4/reporting");
    expect(within(projects[1]!).queryByRole("link")).toBeNull();
    // Le total en pied, à partir de deux projets ; le ratio vient APRÈS, comme en v1.
    const total = screen.getByTestId("mes-heures-total");
    expect(total).toHaveTextContent("Total8 h");
    expect(total).toHaveTextContent("Dans le forfait5 hHors forfait1 hBénévole2 h");
    expect(total.compareDocumentPosition(ratio) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();

    const month = screen.getAllByTestId("mes-heures-mois");
    expect(month.map((m) => within(m).getByRole("heading").textContent)).toEqual(["novembre 2026 · 2 lignes", "juin 2026 · 1 ligne"]);
    expect(within(month[0]!).getByTestId("mes-heures-sous-total")).toHaveTextContent("6 h facturables · 0 h bénévoles · 12 km");
    expect(within(month[0]!).getByText("Facturable · hors forfait")).toBeInTheDocument();
    expect(within(month[0]!).getByText(/déjà remboursés dans une note de frais/)).toBeInTheDocument();
    // Les kilomètres du mois se disent même à 0, comme en v1.
    expect(within(month[1]!).getByTestId("mes-heures-sous-total")).toHaveTextContent("0 h facturables · 2 h bénévoles · 0 km");
    expect(screen.getByRole("button", { name: "Modifier la ligne du 10 novembre 2026, Verger" })).toHaveAttribute("aria-expanded", "false");
    expect(screen.getByRole("link", { name: "Exporter en CSV" })).toHaveAttribute("href", year.csv_url);
  });

  it("un preset et des dates libres changent la plage dans l'adresse ; une plage à l'envers est dite sur son champ, sans requête", async () => {
    const { calls } = stub((p) => (p.get("preset") === "month" ? { ...year, from: "2026-11-01", preset: "month" } : p.get("from") ? { ...year, from: p.get("from")!, to: p.get("to")!, preset: null } : year));
    renderPage("/my/timesheets");
    fireEvent.click(await screen.findByRole("link", { name: "Ce mois-ci" }));
    await waitFor(() => expect(screen.getByRole("link", { name: "Ce mois-ci" })).toHaveAttribute("aria-current", "page"));
    const from = screen.getByLabelText("Du");
    await waitFor(() => expect(from).toHaveValue("2026-11-01"));

    const to = screen.getByLabelText("Au");
    fireEvent.change(from, { target: { value: "2026-11-10" } });
    fireEvent.change(to, { target: { value: "2026-11-02" } });
    const before = calls.length;
    fireEvent.click(screen.getByRole("button", { name: "Afficher" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Le dernier jour ne peut pas précéder le premier.");
    await waitFor(() => expect(to).toHaveFocus());
    expect(to).toHaveAttribute("aria-invalid", "true");
    expect(to).toHaveAccessibleDescription("Le dernier jour ne peut pas précéder le premier.");
    expect(calls.length).toBe(before);

    fireEvent.change(to, { target: { value: "2026-11-15" } });
    expect(to).not.toHaveAttribute("aria-invalid");
    fireEvent.click(screen.getByRole("button", { name: "Afficher" }));
    await waitFor(() => expect(Object.fromEntries(calls[calls.length - 1] ?? [])).toEqual({ from: "2026-11-10", to: "2026-11-15" }));
    await waitFor(() => expect(screen.getByRole("link", { name: "Ce mois-ci" })).not.toHaveAttribute("aria-current"));
  });

  it("un seul projet : pas de total en pied", async () => {
    stub(() => ({ ...year, by_project: year.by_project.slice(0, 1) }));
    renderPage("/my/timesheets");
    expect(await screen.findAllByTestId("mes-heures-projet")).toHaveLength(1);
    expect(screen.queryByTestId("mes-heures-total")).toBeNull();
  });

  it("corriger une ligne sur place : seul ce qui change part, l'annonce, puis le focus revient au bouton", async () => {
    let list = [...year.entries];
    const { writings } = stub(
      () => ({ ...year, entries: list }),
      (a) => {
        if (a.method === "PATCH") list = list.map((l) => (l.id === 10 ? { ...l, hours: 1.5, nature: "volunteer" } : l));
        return undefined;
      },
    );
    renderPage("/my/timesheets");
    const button = await screen.findByRole("button", { name: "Modifier la ligne du 3 novembre 2026, Verger" });
    fireEvent.click(button);
    const form = screen.getByRole("form", { name: "Modifier la ligne du 3 novembre 2026" });
    await waitFor(() => expect(within(form).getByLabelText("Date")).toHaveFocus());
    fireEvent.change(within(form).getByLabelText("Heures"), { target: { value: "1,5" } });
    fireEvent.change(within(form).getByLabelText("Nature"), { target: { value: "volunteer" } });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(screen.getByTestId("mes-heures-annonce")).toHaveTextContent("Ligne du 3 novembre 2026 modifiée."));
    expect(writings).toEqual([{ url: "/api/v1/timesheets/10", method: "PATCH", body: { hours: "1.5", billable: false, beyond_package: false } }]);
    await waitFocus("button", { name: "Modifier la ligne du 3 novembre 2026, Verger" });
    expect(screen.queryByRole("form", { name: "Modifier la ligne du 3 novembre 2026" })).toBeNull();
  });

  it("des kilomètres remboursés restent verrouillés, et un refus du serveur se pose sur le champ qu'il nomme", async () => {
    const { writings } = stub(
      () => year,
      () => [422, { error: { code: "invalid", messages: ["Date doit être rempli(e)"], fields: ["worked_on"] } }],
    );
    renderPage("/my/timesheets");
    fireEvent.click(await screen.findByRole("button", { name: "Modifier la ligne du 10 novembre 2026, Verger" }));
    const form = screen.getByRole("form", { name: "Modifier la ligne du 10 novembre 2026" });
    expect(within(form).getByLabelText("Notes ou phase")).toHaveValue("Taille");
    const km = within(form).getByLabelText("Kilomètres");
    expect(km).toHaveAttribute("readonly");
    expect(km).toHaveAccessibleDescription("Déjà remboursés dans une note de frais : ils ne peuvent plus être modifiés.");
    fireEvent.change(within(form).getByLabelText("Heures"), { target: { value: "0" } });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    const fieldHours = within(form).getByLabelText("Heures");
    await waitFor(() => expect(fieldHours).toHaveFocus());
    expect(fieldHours).toHaveAccessibleDescription("Indique un nombre d'heures supérieur à 0 (ex. 1,5).");
    expect(writings).toHaveLength(0);

    fireEvent.change(fieldHours, { target: { value: "3" } });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    const date = within(form).getByLabelText("Date");
    await waitFor(() => expect(date).toHaveFocus());
    expect(date).toHaveAttribute("aria-invalid", "true");
    expect(within(form).getByRole("alert")).toHaveTextContent("Date doit être rempli(e)");
    expect(writings[0]?.body).toEqual({ hours: "3" });
  });

  it("supprimer une ligne demande confirmation, l'annonce et pose le focus sur la voisine ; un refus le dit", async () => {
    let list = [...year.entries];
    const { writings } = stub(
      () => ({ ...year, entries: list }),
      (a) => {
        if (a.url.endsWith("/11")) return [403, { error: { code: "not_trashable" } }];
        list = list.filter((l) => l.id !== 10);
        return undefined;
      },
    );
    renderPage("/my/timesheets");
    fireEvent.click(await screen.findByRole("button", { name: "Supprimer la ligne du 3 novembre 2026, Verger" }));
    const confirmation = screen.getByRole("group", { name: "Supprimer ces heures (5 h, 3 novembre 2026) ?" });
    fireEvent.click(within(confirmation).getByRole("button", { name: "Supprimer" }));
    await waitFor(() => expect(screen.getByTestId("mes-heures-annonce")).toHaveTextContent("Ligne du 3 novembre 2026 supprimée."));
    await waitFor(() => expect(screen.queryByRole("button", { name: /3 novembre 2026/ })).toBeNull());
    await waitFocus("button", { name: "Modifier la ligne du 1 juin 2026, Potager" });
    expect(writings[0]).toEqual({ url: "/api/v1/recordings/10", method: "DELETE", body: undefined });

    fireEvent.click(screen.getByRole("button", { name: "Supprimer la ligne du 10 novembre 2026, Verger" }));
    fireEvent.click(within(screen.getByRole("group", { name: /Supprimer ces heures \(1 h/ })).getByRole("button", { name: "Supprimer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Ces heures sont reprises dans une note de frais : elles ne peuvent plus être supprimées.");
    await waitFocus("button", { name: "Supprimer la ligne du 10 novembre 2026, Verger" });
  });

  it("une ligne que le serveur ne jetterait pas n'offre pas « Supprimer »", async () => {
    stub(() => ({ ...year, entries: [row(12, "2026-11-12", { trashable: false })] }));
    renderPage("/my/timesheets");
    expect(await screen.findByRole("button", { name: /Modifier la ligne du 12 novembre/ })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /Supprimer/ })).toBeNull();
  });

  it("« Nouveau timesheet » : Semos par défaut, un projet à choisir (la liste se filtre), le hors forfait seulement sur du facturable", async () => {
    const { writings } = stub(() => year);
    renderPage("/my/timesheets");
    const open = await screen.findByRole("button", { name: "Nouveau timesheet" });
    fireEvent.click(open);
    expect(open).toHaveAttribute("aria-expanded", "true");
    const section = await screen.findByTestId("nouveau-timesheet-formulaire");
    await waitFor(() => expect(within(section).getByLabelText("Date")).toHaveFocus());
    expect(within(section).getByLabelText("Date")).toHaveValue("2026-11-18");
    const terranova = screen.getByRole("link", { name: /^Pointer dans Terranova ?\(nouvel onglet\)$/ });
    expect(terranova).toHaveAttribute("href", formEl.designer_url);
    expect(terranova).toHaveAttribute("target", "_blank");
    expect(terranova).toHaveAttribute("rel", "noopener");
    expect(screen.getByTestId("nouveau-timesheet-aujourdhui")).toHaveTextContent("Verger2 hSemos");
    expect(within(section).getByRole("button", { name: "Semos" })).toHaveAttribute("aria-pressed", "true");
    expect(within(section).queryByRole("checkbox")).toBeNull();

    fireEvent.change(within(section).getByLabelText("Heures"), { target: { value: "2,5" } });
    fireEvent.click(within(section).getByRole("button", { name: "Enregistrer mon timesheet" }));
    const project = within(section).getByRole("combobox", { name: "Projet" });
    await waitFor(() => expect(project).toHaveFocus());
    expect(project).toHaveAccessibleDescription("Choisis un projet avant d'enregistrer.");
    expect(writings).toHaveLength(0);

    fireEvent.change(project, { target: { value: "pepi" } });
    await waitFor(() => expect(within(section).getAllByRole("option").map((o) => o.textContent)).toEqual(["Pépinière"]));
    fireEvent.click(within(section).getByRole("option", { name: "Pépinière" }));
    fireEvent.click(within(section).getByRole("button", { name: "Facturable" }));
    fireEvent.click(within(section).getByRole("checkbox", { name: /Heures hors forfait client/ }));
    fireEvent.change(within(section).getByLabelText("Kilomètres"), { target: { value: "14" } });
    fireEvent.click(within(section).getByRole("button", { name: "Enregistrer mon timesheet" }));
    await waitFor(() => expect(screen.getByTestId("mes-heures-annonce")).toHaveTextContent("Merci, ton timesheet est enregistré."));
    expect(writings).toEqual([
      { url: "/api/v1/timesheets", method: "POST", body: { project_id: 6, worked_on: "2026-11-18", hours: "2.5", kilometers: "14", description: "", billable: true, beyond_package: true } },
    ]);
    // La saisie suivante repart vide, sur Semos ; le projet et la date restent.
    expect(within(section).getByLabelText("Heures")).toHaveValue("");
    expect(within(section).getByRole("button", { name: "Semos" })).toHaveAttribute("aria-pressed", "true");
    expect(project).toHaveValue("Pépinière");
    await waitFor(() => expect(within(section).getByLabelText("Date")).toHaveFocus());

    fireEvent.click(screen.getByRole("button", { name: "Fermer" }));
    expect(screen.queryByTestId("nouveau-timesheet")).toBeNull();
    await waitFocus("button", { name: "Nouveau timesheet" });
  });

  it("?project= ouvre « Nouveau timesheet » déjà réglé sur ce projet (le Reporting du projet y mène) ; un projet sans suivi du temps n'est pas retenu", async () => {
    const { writings } = stub(() => year);
    renderPage("/my/timesheets?project=6");
    const section = await screen.findByTestId("nouveau-timesheet-formulaire");
    expect(within(section).getByRole("combobox", { name: "Projet" })).toHaveValue("Pépinière");
    await waitFor(() => expect(within(section).getByLabelText("Date")).toHaveFocus());
    fireEvent.change(within(section).getByLabelText("Heures"), { target: { value: "1" } });
    fireEvent.click(within(section).getByRole("button", { name: "Enregistrer mon timesheet" }));
    await waitFor(() => expect(writings).toHaveLength(1));
    expect(writings[0]!.body).toMatchObject({ project_id: 6, hours: "1" });
    cleanup();

    renderPage("/my/timesheets?project=999");
    const other = await screen.findByTestId("nouveau-timesheet-formulaire");
    expect(within(other).getByRole("combobox", { name: "Projet" })).toHaveValue("");
    expect(within(other).getByTestId("nouveau-timesheet-projet-introuvable")).toHaveTextContent(/pas dans ce hub|suivi du temps/);
  });

  it("deux timesheets identiques de suite : le second « enregistré » est redit, la région se vide puis se remplit", async () => {
    const { writings } = stub(() => year);
    renderPage("/my/timesheets");
    fireEvent.click(await screen.findByRole("button", { name: "Nouveau timesheet" }));
    const section = await screen.findByTestId("nouveau-timesheet-formulaire");
    const announcement = screen.getByTestId("mes-heures-annonce");
    fireEvent.change(within(section).getByRole("combobox", { name: "Projet" }), { target: { value: "verg" } });
    fireEvent.click(await within(section).findByRole("option", { name: "Verger" }));
    for (const tour of [1, 2]) {
      fireEvent.change(within(section).getByLabelText("Heures"), { target: { value: "1" } });
      fireEvent.click(within(section).getByRole("button", { name: "Enregistrer mon timesheet" }));
      await waitFor(() => expect(writings).toHaveLength(tour));
      if (tour === 2) await waitFor(() => expect(announcement).toBeEmptyDOMElement());
      await waitFor(() => expect(announcement).toHaveTextContent("Merci, ton timesheet est enregistré."));
    }
  });

  it("Échap referme la correction sans rien écrire et rend le focus à « Modifier »", async () => {
    const { writings } = stub(() => year);
    renderPage("/my/timesheets");
    fireEvent.click(await screen.findByRole("button", { name: "Modifier la ligne du 3 novembre 2026, Verger" }));
    const form = screen.getByRole("form", { name: "Modifier la ligne du 3 novembre 2026" });
    fireEvent.change(within(form).getByLabelText("Heures"), { target: { value: "9" } });
    fireEvent.keyDown(within(form).getByLabelText("Heures"), { key: "Escape" });
    expect(screen.queryByRole("form", { name: "Modifier la ligne du 3 novembre 2026" })).toBeNull();
    await waitFocus("button", { name: "Modifier la ligne du 3 novembre 2026, Verger" });
    expect(writings).toHaveLength(0);
  });

  it("un projet archivé entre-temps : le refus du serveur se pose sur le projet", async () => {
    stub(
      () => year,
      () => [422, { error: { code: "project_archived" } }],
    );
    renderPage("/my/timesheets");
    fireEvent.click(await screen.findByRole("button", { name: "Nouveau timesheet" }));
    const section = await screen.findByTestId("nouveau-timesheet-formulaire");
    fireEvent.change(within(section).getByRole("combobox", { name: "Projet" }), { target: { value: "verg" } });
    fireEvent.click(await within(section).findByRole("option", { name: "Verger" }));
    fireEvent.change(within(section).getByLabelText("Heures"), { target: { value: "1" } });
    fireEvent.click(within(section).getByRole("button", { name: "Enregistrer mon timesheet" }));
    const project = within(section).getByRole("combobox", { name: "Projet" });
    await waitFor(() => expect(project).toHaveFocus());
    expect(project).toHaveAccessibleDescription("Ce projet est archivé : on n'y pointe plus d'heures.");
  });

  it("une période vide : ni « 0 % », ni export, et le détail le dit", async () => {
    stub(() => ({ ...year, ratio: { ...year.ratio, share: null, total_hours: 0, value_cents: null, valued_hours: null }, by_project: [], entries: [] }));
    renderPage("/my/timesheets");
    expect(await screen.findByTestId("mes-heures-vide")).toHaveTextContent("Aucun temps enregistré sur cette période.");
    expect(screen.getByTestId("ratio-vide")).toHaveTextContent("Aucune heure sur cette période.");
    expect(screen.queryByRole("link", { name: "Exporter en CSV" })).toBeNull();
    expect(screen.queryByText(/%/)).toBeNull();
  });
});
