import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { Reassignment } from "../../api/hubSettings";
import { renderPage, stub } from "../../test/hubSettings";

// Fictitious people.
const BASE = "/api/v1/my/hub/settings/reassign";
const frame = { hub: { id: 1, nom: "Semisto Wallonie" }, navigation: [] };

const page = (extra: Partial<Reassignment> = {}): Reassignment => ({
  ...frame,
  people: [
    { id: 7, name: "Tom Dupont" },
    { id: 8, name: "Zoé Leroy" },
  ],
  projects: [{ id: 3, name: "Verger", pole: "Pépinière" }],
  actions: [
    { key: "reassign", label: "Transférer à quelqu'un d'autre", hint: "La personne cesse d'être assignée ; la nouvelle prend sa place." },
    { key: "unassign", label: "Libérer les tâches", hint: "Elles ne sont plus assignées à personne." },
    { key: "add", label: "Ajouter quelqu'un à côté", hint: "La personne reste assignée ; on lui adjoint quelqu'un." },
  ],
  person_id: null,
  project_id: null,
  counts: null,
  ...extra,
});

const counted = (total: number, where = "tous ses projets", project_id: number | null = null) =>
  page({
    person_id: 7,
    project_id,
    counts: { todos: total, cards: 0, total, text: `${total} tâche(s) et 0 carte(s) sont assignées à Tom Dupont dans ${where}.` },
  });

const writes = <T extends { method: string }>(calls: T[]) => calls.filter((a) => a.method !== "GET");

function stubReassign(post: [unknown, number] = [{ hub_reassignment: { ...counted(0), touched: 2, message: "2 élément(s) mis à jour pour Tom Dupont." } }, 200]) {
  return stub({
    responses: {
      [`GET ${BASE}`]: [{ hub_reassignment: page() }, 200],
      [`GET ${BASE}?person_id=7`]: [{ hub_reassignment: counted(2) }, 200],
      [`GET ${BASE}?person_id=7&project_id=3`]: [{ hub_reassignment: counted(1, "Verger", 3) }, 200],
      [`GET ${BASE}?person_id=8`]: [{ hub_reassignment: { ...counted(0), person_id: 8 } }, 200],
      [`POST ${BASE}`]: post,
    },
  });
}

describe("Réglages du hub : réassigner le travail de quelqu'un", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("de qui, et où: the count is said before acting, bounded to a project when asked", async () => {
    stubReassign();
    renderPage("/hub/settings/reassign");
    const person = await screen.findByRole("combobox", { name: "Le travail de qui ?" });
    expect(screen.queryByTestId("reassign-step2")).toBeNull();
    fireEvent.change(person, { target: { value: "7" } });
    await waitFor(() => expect(screen.getByTestId("reassign-counts")).toHaveTextContent("2 tâche(s) et 0 carte(s) sont assignées à Tom Dupont dans tous ses projets."));
    expect(screen.getByTestId("reassign-counts")).toHaveAttribute("role", "status");
    fireEvent.change(screen.getByRole("combobox", { name: "Seulement dans un projet" }), { target: { value: "3" } });
    await waitFor(() => expect(screen.getByTestId("reassign-counts")).toHaveTextContent("dans Verger."));
    expect(screen.getByRole("option", { name: "Verger (Pépinière)" })).toBeInTheDocument();
  });

  it("nothing assigned: said, and no gesture offered", async () => {
    stubReassign();
    renderPage("/hub/settings/reassign");
    fireEvent.change(await screen.findByRole("combobox", { name: "Le travail de qui ?" }), { target: { value: "8" } });
    expect(await screen.findByTestId("reassign-nothing")).toHaveTextContent("Rien à réassigner ici.");
    expect(screen.queryByRole("button", { name: "Appliquer" })).toBeNull();
  });

  it("transfer without a target is refused on the field; then it asks first, and one call is announced", async () => {
    const { calls } = stubReassign();
    renderPage("/hub/settings/reassign");
    fireEvent.change(await screen.findByRole("combobox", { name: "Le travail de qui ?" }), { target: { value: "7" } });
    const step2 = await screen.findByTestId("reassign-step2");
    const transfer = within(step2).getByRole("radio", { name: "Transférer à quelqu'un d'autre" });
    expect(transfer).toBeChecked();
    expect(transfer).toHaveAccessibleDescription("La personne cesse d'être assignée ; la nouvelle prend sa place.");
    fireEvent.click(within(step2).getByRole("button", { name: "Appliquer" }));
    const target = within(step2).getByRole("combobox", { name: "Vers qui ?" });
    await waitFor(() => expect(target).toHaveFocus());
    expect(target).toHaveAttribute("aria-invalid", "true");
    expect(target).toHaveAccessibleDescription("Choisis la personne qui reprend le travail.");
    expect(within(target).queryByRole("option", { name: "Tom Dupont" })).toBeNull();

    fireEvent.change(target, { target: { value: "8" } });
    fireEvent.click(within(step2).getByRole("button", { name: "Appliquer" }));
    const confirm = await screen.findByTestId("reassign-confirm");
    expect(confirm).toHaveTextContent("Cette action touche 2 élément(s) et ne s'annule pas. Continuer ?");
    fireEvent.click(within(confirm).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(within(step2).getByRole("button", { name: "Appliquer" })).toHaveFocus());
    expect(writes(calls)).toHaveLength(0);

    fireEvent.click(within(step2).getByRole("button", { name: "Appliquer" }));
    fireEvent.click(within(await screen.findByTestId("reassign-confirm")).getByRole("button", { name: "Appliquer" }));
    await waitFor(() => expect(screen.getByTestId("settings-announcement")).toHaveTextContent("2 élément(s) mis à jour pour Tom Dupont."));
    expect(writes(calls)).toEqual([{ url: BASE, method: "POST", body: { person_id: 7, project_id: null, mass_action: "reassign", target_id: 8 } }]);
    await waitFor(() => expect(screen.getByRole("heading", { level: 2, name: "Étape 2 : ce qu'on en fait" })).toHaveFocus());
  });

  it("free needs no one; a refusal from the server is said in an alert that takes the focus", async () => {
    const { calls } = stubReassign([{ error: { code: "invalid_reassignment", message: "Il manque une information pour appliquer ce changement." } }, 422]);
    renderPage("/hub/settings/reassign");
    fireEvent.change(await screen.findByRole("combobox", { name: "Le travail de qui ?" }), { target: { value: "7" } });
    const step2 = await screen.findByTestId("reassign-step2");
    fireEvent.click(within(step2).getByRole("radio", { name: "Libérer les tâches" }));
    expect(within(step2).queryByRole("combobox", { name: "Vers qui ?" })).toBeNull();
    fireEvent.click(within(step2).getByRole("button", { name: "Appliquer" }));
    fireEvent.click(within(await screen.findByTestId("reassign-confirm")).getByRole("button", { name: "Appliquer" }));
    const alert = await screen.findByTestId("settings-refusal");
    expect(alert).toHaveTextContent("Il manque une information pour appliquer ce changement.");
    await waitFor(() => expect(alert).toHaveFocus());
    expect(writes(calls)[0]!.body).toEqual({ person_id: 7, project_id: null, mass_action: "unassign", target_id: null });
  });

  it("a member who is not admin: the reserved access, no request", async () => {
    const { calls } = stub({ role: "member" });
    renderPage("/hub/settings/reassign");
    expect(await screen.findByText("Accès réservé")).toBeInTheDocument();
    expect(calls.some((c) => c.url.startsWith(BASE))).toBe(false);
  });
});
