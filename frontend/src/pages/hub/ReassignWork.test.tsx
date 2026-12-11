import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { Reassignment } from "../../api/hubSettings";
import { renderPage, stub } from "../../test/hubSettings";
import { question } from "./ReassignWork";
import { attendreFocus } from "../../test/attentes";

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
    counts: { todos: total, cards: 0, total, text: `${total} tâches et 0 carte sont assignées à Tom Dupont dans ${where}.` },
  });

// A searchable list: open it, then pick the option.
function choose(name: string, option: string, scope: HTMLElement = document.body) {
  fireEvent.click(within(scope).getByRole("combobox", { name }));
  fireEvent.click(within(scope).getByRole("option", { name: option }));
}

const writes = <T extends { method: string }>(calls: T[]) => calls.filter((a) => a.method !== "GET");

function stubReassign(post: [unknown, number] = [{ hub_reassignment: { ...counted(0), touched: 2, message: "2 éléments mis à jour pour Tom Dupont." } }, 200]) {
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
    await screen.findByRole("combobox", { name: "Le travail de qui ?" });
    expect(screen.queryByTestId("reassign-step2")).toBeNull();
    // The list is searched by typing.
    const person = screen.getByRole("combobox", { name: "Le travail de qui ?" });
    fireEvent.change(person, { target: { value: "tom" } });
    expect(screen.getAllByRole("option").map((o) => o.textContent)).toEqual(["Tom Dupont"]);
    fireEvent.click(screen.getByRole("option", { name: "Tom Dupont" }));
    await waitFor(() => expect(screen.getByTestId("reassign-counts")).toHaveTextContent("2 tâches et 0 carte sont assignées à Tom Dupont dans tous ses projets."));
    expect(screen.getByTestId("reassign-counts")).toHaveAttribute("role", "status");
    choose("Seulement dans un projet", "Verger (Pépinière)");
    await waitFor(() => expect(screen.getByTestId("reassign-counts")).toHaveTextContent("dans Verger."));
  });

  it("l'adresse de la v1 (?person_id=&project_id=) préchoisit la personne et le projet, et le décompte se lit d'emblée", async () => {
    const { calls } = stubReassign();
    renderPage("/hub/settings/reassign?person_id=7&project_id=3");
    await waitFor(() => expect(screen.getByTestId("reassign-counts")).toHaveTextContent("1 tâches et 0 carte sont assignées à Tom Dupont dans Verger."));
    expect(calls.map((a) => a.url)).toContain(`${BASE}?person_id=7&project_id=3`);
    expect(calls.map((a) => a.url)).not.toContain(BASE);
  });

  it("une adresse forgée (id non numérique, zéro) ne préchoisit rien", async () => {
    const { calls } = stubReassign();
    renderPage("/hub/settings/reassign?person_id=abc&project_id=0");
    await screen.findByRole("combobox", { name: "Le travail de qui ?" });
    expect(screen.queryByTestId("reassign-step2")).toBeNull();
    expect(calls.map((a) => a.url).filter((u) => u.startsWith(BASE))).toEqual([BASE]);
  });

  it("nothing assigned: said, and no gesture offered", async () => {
    stubReassign();
    renderPage("/hub/settings/reassign");
    await screen.findByRole("combobox", { name: "Le travail de qui ?" });
    choose("Le travail de qui ?", "Zoé Leroy");
    expect(await screen.findByTestId("reassign-nothing")).toHaveTextContent("Rien à réassigner ici.");
    expect(screen.queryByRole("button", { name: "Appliquer" })).toBeNull();
  });

  it("transfer without a target is refused on the field; then it asks first, and one call is announced", async () => {
    const { calls } = stubReassign();
    renderPage("/hub/settings/reassign");
    await screen.findByRole("combobox", { name: "Le travail de qui ?" });
    choose("Le travail de qui ?", "Tom Dupont");
    const step2 = await screen.findByTestId("reassign-step2");
    const transfer = within(step2).getByRole("radio", { name: "Transférer à quelqu'un d'autre" });
    expect(transfer).toBeChecked();
    expect(transfer).toHaveAccessibleDescription("La personne cesse d'être assignée ; la nouvelle prend sa place.");
    fireEvent.click(within(step2).getByRole("button", { name: "Appliquer" }));
    const target = within(step2).getByRole("combobox", { name: "Vers qui ?" });
    await waitFor(() => expect(target).toHaveFocus());
    expect(target).toHaveAttribute("aria-invalid", "true");
    expect(target).toHaveAccessibleDescription("Choisis la personne qui reprend le travail.");
    fireEvent.click(target);
    expect(within(step2).queryByRole("option", { name: "Tom Dupont" })).toBeNull();
    fireEvent.click(within(step2).getByRole("option", { name: "Zoé Leroy" }));
    fireEvent.click(within(step2).getByRole("button", { name: "Appliquer" }));
    const confirm = await screen.findByTestId("reassign-confirm");
    // The confirmation is named by its question: the gesture, the people, how much.
    expect(screen.getByRole("group", { name: "Transférer les 2 éléments de Tom Dupont à Zoé Leroy ? Ça ne s'annule pas." })).toBe(confirm);
    fireEvent.click(within(confirm).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(within(step2).getByRole("button", { name: "Appliquer" })).toHaveFocus());
    expect(writes(calls)).toHaveLength(0);

    fireEvent.click(within(step2).getByRole("button", { name: "Appliquer" }));
    fireEvent.click(within(await screen.findByTestId("reassign-confirm")).getByRole("button", { name: "Appliquer" }));
    await waitFor(() => expect(screen.getByTestId("settings-announcement")).toHaveTextContent("2 éléments mis à jour pour Tom Dupont."));
    // One status at a time: the count goes quiet once the gesture is said.
    expect(screen.getByTestId("reassign-counts")).toBeEmptyDOMElement();
    expect(writes(calls)).toEqual([{ url: BASE, method: "POST", body: { person_id: 7, project_id: null, mass_action: "reassign", target_id: 8 } }]);
    await attendreFocus("heading", { level: 2, name: "Étape 2 : ce qu'on en fait" });
  });

  it("free needs no one; a refusal from the server is said in an alert that takes the focus", async () => {
    const { calls } = stubReassign([{ error: { code: "invalid_reassignment", message: "Il manque une information pour appliquer ce changement." } }, 422]);
    renderPage("/hub/settings/reassign");
    await screen.findByRole("combobox", { name: "Le travail de qui ?" });
    choose("Le travail de qui ?", "Tom Dupont");
    const step2 = await screen.findByTestId("reassign-step2");
    fireEvent.click(within(step2).getByRole("radio", { name: "Libérer les tâches" }));
    expect(within(step2).queryByRole("combobox", { name: "Vers qui ?" })).toBeNull();
    fireEvent.click(within(step2).getByRole("button", { name: "Appliquer" }));
    expect(await screen.findByRole("group", { name: "Libérer les 2 éléments de Tom Dupont ? Ça ne s'annule pas." })).toBeInTheDocument();
    fireEvent.click(within(screen.getByTestId("reassign-confirm")).getByRole("button", { name: "Appliquer" }));
    const alert = await screen.findByTestId("settings-refusal");
    expect(alert).toHaveTextContent("Il manque une information pour appliquer ce changement.");
    await waitFor(() => expect(alert).toHaveFocus());
    expect(writes(calls)[0]!.body).toEqual({ person_id: 7, project_id: null, mass_action: "unassign", target_id: null });
  });

  it("the question names each gesture, in one place or everywhere", () => {
    expect(question("add", 1, "Tom Dupont", "Alice Exemple", "Verger")).toBe("Ajouter Alice Exemple à côté de Tom Dupont sur l'élément dans Verger ? Ça ne s'annule pas.");
    expect(question("reassign", 3, "Alice Exemple", "Tom Dupont")).toBe("Transférer les 3 éléments d'Alice Exemple à Tom Dupont ? Ça ne s'annule pas.");
  });

  it("a member who is not admin: the reserved access, no request", async () => {
    const { calls } = stub({ role: "member" });
    renderPage("/hub/settings/reassign");
    expect(await screen.findByText("Accès réservé")).toBeInTheDocument();
    expect(calls.some((c) => c.url.startsWith(BASE))).toBe(false);
  });
});
