import { cleanup, fireEvent, screen, waitFor } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { TimesheetLine } from "../api/myTimesheets";
import { renderPage } from "../test/hubSettings";
import { answerEmptyTableOfContents } from "../test/emptyTableOfContents";

const row = (extra: Partial<TimesheetLine> = {}): TimesheetLine => ({
  id: 31,
  project: { id: 4, name: "Verger" },
  worked_on: "2026-11-10",
  hours: 1.5,
  nature: "billable",
  kilometers: 12,
  kilometers_locked: false,
  description: "Taille",
  phase: "Plantation",
  trashable: true,
  ...extra,
});

type Call = { url: string; method: string; body?: Record<string, unknown> };

function stub(l: TimesheetLine | null, write?: (a: Call) => [number, unknown] | undefined) {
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
        return method === "DELETE" ? Promise.resolve(new Response(null, { status: 204 })) : ok({ recording: { id: 31 } });
      }
      if (url === "/api/v1/timesheets/31") return l ? ok({ timesheet: l }) : ok({ error: { code: "not_found" } }, 404);
      if (url === "/api/v1/my/timesheets/form") return ok({ timesheet_form: { today: "2026-11-18", note_max: 140, designer_url: "https://terranova.exemple.org/time_entries", groups: [], today_entries: [] } });
      return ok({});
    }),
  );
  return writings;
}

describe("Modifier un timesheet", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("montre la ligne, le projet figé et le message Terranova ; n'envoie que ce qui est saisi, phase comprise", async () => {
    const writings = stub(row());
    renderPage("/timesheets/31/edit");
    expect(await screen.findByRole("heading", { level: 1, name: "Modifier mes heures" })).toBeInTheDocument();
    expect(await screen.findByTestId("timesheet-projet")).toHaveTextContent("Verger");
    expect(await screen.findByTestId("timesheet-terranova")).toHaveTextContent("directement dans Terranova");
    expect(screen.getByLabelText("Phase")).toHaveValue("Plantation");
    fireEvent.change(screen.getByLabelText("Heures"), { target: { value: "2,5" } });
    fireEvent.change(screen.getByLabelText("Phase"), { target: { value: "Entretien" } });
    fireEvent.change(screen.getByLabelText("Nature"), { target: { value: "volunteer" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(writings).toHaveLength(1));
    expect(writings[0]).toMatchObject({ url: "/api/v1/timesheets/31", method: "PATCH" });
    expect(writings[0]!.body).toMatchObject({ hours: "2.5", phase: "Entretien", billable: false, beyond_package: false, kilometers: "12" });
  });

  it("des kilomètres déjà remboursés sont verrouillés et la corbeille est refusée en le disant", async () => {
    stub(row({ kilometers_locked: true, trashable: false }));
    renderPage("/timesheets/31/edit");
    expect(await screen.findByTestId("timesheet-km-verrou")).toHaveTextContent("Déjà remboursés");
    expect(screen.getByLabelText("Kilomètres")).toHaveAttribute("readonly");
    expect(screen.getByTestId("timesheet-delete-locked")).toBeInTheDocument();
    expect(screen.queryByTestId("timesheet-delete")).toBeNull();
  });

  it("des heures à zéro sont dites sur le champ, sans requête ; un refus du serveur aussi", async () => {
    const writings = stub(row(), () => [422, { error: { code: "invalid", messages: ["Heures : doit être supérieur à 0"], fields: ["hours"] } }]);
    renderPage("/timesheets/31/edit");
    const hours = await screen.findByLabelText("Heures");
    fireEvent.change(hours, { target: { value: "0" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("supérieur à 0");
    await waitFor(() => expect(hours).toHaveFocus());
    expect(hours).toHaveAttribute("aria-invalid", "true");
    expect(writings).toHaveLength(0);
    fireEvent.change(hours, { target: { value: "3" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Heures : doit être supérieur à 0");
    expect(hours).toHaveAttribute("aria-invalid", "true");
  });

  it("supprimer demande confirmation puis part à la corbeille", async () => {
    const writings = stub(row());
    renderPage("/timesheets/31/edit");
    fireEvent.click(await screen.findByTestId("timesheet-delete"));
    fireEvent.click(await screen.findByRole("button", { name: "Supprimer" }));
    await waitFor(() => expect(writings).toHaveLength(1));
    expect(writings[0]).toMatchObject({ url: "/api/v1/recordings/31", method: "DELETE" });
  });

  it("annuler la suppression (bouton ou Échap) rend le focus à « Supprimer ces heures »", async () => {
    const writings = stub(row());
    renderPage("/timesheets/31/edit");
    const open = await screen.findByTestId("timesheet-delete");
    fireEvent.click(open);
    expect(open).toHaveAttribute("aria-expanded", "true");
    fireEvent.click(await screen.findByRole("button", { name: "Annuler" }));
    expect(open).toHaveFocus();
    expect(open).toHaveAttribute("aria-expanded", "false");
    fireEvent.click(open);
    fireEvent.keyDown(await screen.findByRole("button", { name: "Supprimer" }), { key: "Escape" });
    expect(open).toHaveFocus();
    expect(writings).toHaveLength(0);
  });

  it("une suppression qui échoue met le focus sur l'alerte", async () => {
    stub(row(), (a) => (a.method === "DELETE" ? [500, { error: { code: "boom" } }] : undefined));
    renderPage("/timesheets/31/edit");
    fireEvent.click(await screen.findByTestId("timesheet-delete"));
    fireEvent.click(await screen.findByRole("button", { name: "Supprimer" }));
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("n'ont pas pu être supprimées");
    await waitFor(() => expect(alert).toHaveFocus());
  });

  it("une ligne qui n'est pas à moi est dite introuvable", async () => {
    stub(null);
    renderPage("/timesheets/31/edit");
    expect(await screen.findByRole("alert")).toHaveTextContent("Cette ligne n'existe pas");
  });
});
