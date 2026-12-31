import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { PreviewPage } from "../../api/academyPreview";
import type { ClassSessionPage } from "../../api/academyClassSession";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import { waitFocus } from "../../test/waitFor";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const tab = (key: string, label: string, url: string) => ({ key: key, label: label, url, account: null, balance_cents: null });

const HEADER = {
  session: {
    project_id: 11, name: "Concevoir sa forêt comestible", track: { key: "preparing", label: "En préparation" }, type: null,
    from: "2027-03-15", until: "2027-03-17", location: null, facilitators: [], canceled: false, day_of: null,
  },
  tabs: [tab("overview", "Aperçu", "/app/academy/sessions/3/overview"), tab("inscrits", "Inscrit·es", "/app/academy/sessions/3")],
  settings: "/app/academy/sessions/3/settings",
};

const NEW: ClassSessionPage = {
  id: null,
  session_id: 3,
  project_id: 11,
  reading: false,
  calendar_id: 9,
  header: HEADER,
  return_to: "/app/academy/sessions/3/overview",
  links: { more_options: "/schedules/9/schedule_entries/new", record_sheet: null },
  fields: {
    title: "", start_date: "2027-03-15", start_time: "11:00", end_date: "2027-03-15", end_time: "12:00", all_day: false,
    meeting_point: "", unrolled: "", accommodation: "", meal: "", to_take: "", facilitators: [],
  },
  series: false,
  rule: false,
  cancellation: null,
  offerable_facilitators: [{ id: 21, name: "Fanny EXEMPLE" }, { id: 22, name: "Noé EXEMPLE" }],
};

const EXISTING: ClassSessionPage = {
  ...NEW,
  id: 42,
  links: { more_options: "/schedule_entries/42/edit", record_sheet: "/schedule_entries/42" },
  fields: {
    title: "Jour 1", start_date: "2027-03-15", start_time: "09:00", end_date: "2027-03-15", end_time: "17:00", all_day: false,
    meeting_point: "8h30 au parking", unrolled: "<p>9h accueil, 9h30 greffe</p>", accommodation: "<p>Gîte sur place</p>", meal: '<p>Voir <img src="x.png"></p>', to_take: "Bottes\nGants", facilitators: [21],
  },
  cancellation: { canceled: false, reason: null, possible: true, restore: false },
};

const PREVIEW: PreviewPage = {
  id: 3, project_id: 11, reading: false, header: HEADER,
  emails_auto: { planned: [], url: "/participant_lists/3/emails" },
  remaining: [],
  other_tasks: 0,
  seats: { taken: 7, capacity: 16, free: 9 },
  money: { paid_cents: 300000, expected_cents: 700000 },
  price: { cents: 90000, deposit_cents: 30000 },
  note: "", class_sessions: [], add_class_session: "/app/academy/sessions/3/classes/new",
  record_sheet: {
    name: "Concevoir sa forêt comestible", from: null, until: null, type: null, location: null, places: 0,
    mode: "closed", mode_label: "Fermée", status: "planned", status_label: "Planifiée", trainers: [],
  },
  form: null,
};

type Writing = { methode: string; url: string; body: unknown };

function stub({ class_session: classSession = EXISTING, reply: answer = [{}, 200] as [unknown, number], after: after = undefined as ClassSessionPage | undefined } = {}) {
  const writings: Writing[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (init?.method && init.method !== "GET") {
        writings.push({ methode: init.method, url: url.replace(/^\/api\/v1/, ""), body: init.body ? JSON.parse(String(init.body)) : null });
        if (after && answer[1] < 300) classSession = after;
        return answer[1] === 204 ? Promise.resolve(new Response(null, { status: 204 })) : ok(answer[0], answer[1]);
      }
      if (url.includes("/my/academy/sessions/3/classes/new")) return ok({ academy_class_session: NEW });
      if (url.includes("/my/academy/sessions/3/classes/42")) return ok({ academy_class_session: classSession });
      if (url.includes("/my/academy/sessions/3/overview")) return ok({ academy_session_preview: PREVIEW });
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return { writings };
}

function renderPage(entry = "/academy/sessions/3/classes/42") {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Academy, ajouter ou modifier une séance", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("une nouvelle séance : le fil passe par l'Aperçu, les défauts du composer, « Plus d'options » en v1", async () => {
    stub();
    renderPage("/academy/sessions/3/classes/new");
    expect(await screen.findByRole("heading", { level: 2, name: "Nouvelle séance" })).toBeInTheDocument();
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: "Vue d'ensemble" })).toHaveAttribute("href", "/academy/sessions/3/overview");
    expect(within(ariane).getByText("Nouvelle séance")).toHaveAttribute("aria-current", "page");
    expect(screen.getByLabelText("Début")).toHaveValue("2027-03-15");
    expect(screen.getByLabelText("Heure de début")).toHaveValue("11:00");
    expect(screen.getByLabelText("Heure de fin")).toHaveValue("12:00");
    expect(screen.queryByLabelText("Fin")).not.toBeInTheDocument();
    expect(screen.getByRole("link", { name: /Plus d'options/ })).toHaveAttribute("href", "/schedules/9/schedule_entries/new");
    expect(screen.getByRole("link", { name: /Plus d'options/ })).toHaveAccessibleName(
      "Plus d'options : répétition, réunion, organisateurs et participants, dans le Calendrier",
    );
    expect(screen.queryByRole("heading", { name: "Annuler ou supprimer" })).not.toBeInTheDocument();
    expect(screen.queryByRole("group", { name: "Appliquer la modification à" })).not.toBeInTheDocument();
  });

  it("sans titre : rien ne part, le champ le dit et garde le focus", async () => {
    const { writings } = stub();
    renderPage("/academy/sessions/3/classes/new");
    fireEvent.click(await screen.findByRole("button", { name: "Ajouter la séance" }));
    const title = screen.getByLabelText("Titre");
    expect(title).toHaveAttribute("aria-invalid", "true");
    expect(title).toHaveAccessibleDescription("Donne un titre à la séance.");
    expect(title).toHaveFocus();
    expect(writings).toEqual([]);
  });

  it("ajouter : la fin suit le début, la séance part au Calendrier, et l'Aperçu l'annonce", async () => {
    const { writings } = stub({ reply: [{ recording: { id: 50 } }, 201] });
    const router = renderPage("/academy/sessions/3/classes/new");
    fireEvent.change(await screen.findByLabelText("Titre"), { target: { value: "Jour 1" } });
    fireEvent.change(screen.getByLabelText("Début"), { target: { value: "2027-03-20" } });
    fireEvent.change(screen.getByLabelText("Heure de début"), { target: { value: "09:30" } });
    expect(screen.getByLabelText("Heure de fin")).toHaveValue("10:30");
    fireEvent.change(screen.getByLabelText("Point de rendez-vous"), { target: { value: "Gare" } });
    fireEvent.change(screen.getByLabelText("À emporter"), { target: { value: "Bottes\nGants" } });
    fireEvent.click(screen.getByRole("button", { name: "Ajouter la séance" }));

    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/sessions/3/overview"));
    expect(writings).toEqual([
      {
        methode: "POST",
        url: "/recordings/9/schedule_entries",
        body: {
          schedule_entry: {
            title: "Jour 1", starts_at: "2027-03-20T09:30", ends_at: "2027-03-20T10:30", all_day: false,
            meeting_point: "Gare", packing_list: "Bottes\nGants", facilitator_ids: [], day_program: "", accommodation_info: "", meals_info: "",
          },
        },
      },
    ]);
    await waitFor(() => expect(screen.getByText("Séance ajoutée.")).toBeInTheDocument());
    expect(screen.getByText("Aucune séance pour l'instant.")).toHaveFocus();
    // Lue une fois, l'annonce quitte l'historique : un rechargement ne la redit pas.
    await waitFor(() => expect(router.state.location.state).toBeNull());
    expect(router.state.location.pathname).toBe("/academy/sessions/3/overview");
    expect(screen.getByText("Séance ajoutée.")).toBeInTheDocument();
  });

  it("toute la journée sur plusieurs jours : ni heure, la date de fin apparaît", async () => {
    const { writings } = stub({ reply: [{ recording: { id: 50 } }, 201] });
    renderPage("/academy/sessions/3/classes/new");
    fireEvent.change(await screen.findByLabelText("Titre"), { target: { value: "Stage" } });
    fireEvent.click(screen.getByRole("checkbox", { name: "Toute la journée" }));
    expect(screen.queryByLabelText("Heure de début")).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "+ Sur plusieurs jours" }));
    const end = screen.getByLabelText("Fin");
    await waitFor(() => expect(end).toHaveFocus());
    fireEvent.change(end, { target: { value: "2027-03-17" } });
    fireEvent.click(screen.getByRole("button", { name: "Ajouter la séance" }));
    await waitFor(() => expect(writings).toHaveLength(1));
    expect(writings[0]!.body).toMatchObject({ schedule_entry: { starts_at: "2027-03-15", ends_at: "2027-03-17", all_day: true } });
  });

  it("sur plusieurs jours, un début vidé puis retapé déplace encore la fin", async () => {
    const { writings } = stub({ reply: [{ recording: { id: 50 } }, 201] });
    renderPage("/academy/sessions/3/classes/new");
    fireEvent.change(await screen.findByLabelText("Titre"), { target: { value: "Stage" } });
    fireEvent.click(screen.getByRole("button", { name: "+ Sur plusieurs jours" }));
    fireEvent.change(screen.getByLabelText("Fin"), { target: { value: "2027-03-16" } });
    fireEvent.change(screen.getByLabelText("Début"), { target: { value: "" } });
    fireEvent.change(screen.getByLabelText("Début"), { target: { value: "2027-03-20" } });
    expect(screen.getByLabelText("Fin")).toHaveValue("2027-03-21");
    fireEvent.click(screen.getByRole("button", { name: "Ajouter la séance" }));
    await waitFor(() => expect(writings).toHaveLength(1));
    expect(writings[0]!.body).toMatchObject({ schedule_entry: { starts_at: "2027-03-20T11:00", ends_at: "2027-03-21T12:00" } });
  });

  it("supprimer une séance d'une série : les mêmes libellés de portée qu'à la modification", async () => {
    stub({ class_session: { ...EXISTING, series: true } });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Supprimer la séance…" }));
    const panel = screen.getByRole("group", { name: "Supprimer cette séance ?" });
    expect(within(panel).getAllByRole("radio").map((r) => r.closest("label")?.textContent)).toEqual([
      "Cet événement",
      "Cet événement et les suivants",
      "Toute la série",
    ]);
  });

  it("modifier : les champs de la séance ; un texte riche que l'éditeur ne sait pas garder ne repart pas", async () => {
    const { writings } = stub();
    const router = renderPage();
    expect(await screen.findByRole("heading", { level: 2, name: "Modifier la séance" })).toBeInTheDocument();
    expect(screen.getByLabelText("Titre")).toHaveValue("Jour 1");
    expect(screen.getByLabelText("Point de rendez-vous")).toHaveValue("8h30 au parking");
    expect(screen.getByLabelText("À emporter")).toHaveValue("Bottes\nGants");
    expect(screen.getByText("Fanny EXEMPLE")).toBeInTheDocument();
    expect(screen.getByRole("textbox", { name: "Hébergement" })).toBeInTheDocument();
    expect(screen.getByRole("group", { name: "Repas" })).toBeInTheDocument();
    // Plus de détour par la page v1 : « Plus d'options » mène au composer de l'agenda, et le texte non relisible se lit seul.
    expect(screen.queryByRole("link", { name: "Le modifier dans le Calendrier" })).toBeNull();
    expect(screen.getByRole("link", { name: /Plus d'options/ })).toHaveAttribute("href", "/schedule_entries/42/edit");
    expect(document.body.innerHTML).not.toContain("ancienne=1");

    fireEvent.change(screen.getByLabelText("Titre"), { target: { value: "Jour un" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/sessions/3/overview"));
    expect(writings).toHaveLength(1);
    expect(writings[0]).toMatchObject({ methode: "PATCH", url: "/recordings/42/schedule_entry" });
    const body = (writings[0]!.body as { schedule_entry: Record<string, unknown>; recurring_scope?: string });
    expect(body.schedule_entry).toMatchObject({ title: "Jour un", starts_at: "2027-03-15T09:00", ends_at: "2027-03-15T17:00", facilitator_ids: [21] });
    expect(body.schedule_entry).toHaveProperty("accommodation_info");
    expect(body.schedule_entry).not.toHaveProperty("meals_info");
    expect(body).not.toHaveProperty("recurring_scope");
    expect(await screen.findByText("Séance mise à jour.")).toBeInTheDocument();
  });

  it("une vidéo ou un cadre intégré de l'hébergement et des repas : un bloc gardé, éditable, qui repart tel quel", async () => {
    const key = `bloc:${"a".repeat(64)}`;
    const token = (c: string, kind: string) => `<bloc-garde cle="${c}" genre="${kind}"></bloc-garde>`;
    const { writings } = stub({
      class_session: {
        ...EXISTING,
        fields: {
          ...EXISTING.fields,
          accommodation: `<p>Gîte sur place</p>${token(key, "cadre")}`, accommodation_editable: true,
          meal: `<p>Buffet</p>${token(`bloc:${"b".repeat(64)}`, "video")}`, meal_editable: true,
        },
      },
    });
    renderPage();
    const accommodation = await screen.findByRole("textbox", { name: "Hébergement" });
    expect(within(accommodation).getByRole("group", { name: "Cadre intégré, conservé tel quel" })).toBeInTheDocument();
    expect(screen.getByRole("textbox", { name: "Repas" })).toBeInTheDocument();
    expect(accommodation.querySelector("iframe, video")).toBeNull();
    expect(screen.queryByRole("link", { name: "Le modifier dans le Calendrier" })).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(writings).toHaveLength(1));
    const body = writings[0]!.body as { schedule_entry: Record<string, string> };
    expect(body.schedule_entry.accommodation_info).toContain(token(key, "cadre"));
    expect(body.schedule_entry.meals_info).toContain(token(`bloc:${"b".repeat(64)}`, "video"));
  });

  it("une séance d'une série : la portée s'offre et part avec la modification", async () => {
    const { writings } = stub({ class_session: { ...EXISTING, series: true } });
    renderPage();
    const reach = await screen.findByRole("group", { name: "Appliquer la modification à" });
    expect(within(reach).getByRole("radio", { name: "Cet événement" })).toBeChecked();
    fireEvent.click(within(reach).getByRole("radio", { name: "Cet événement et les suivants" }));
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(writings).toHaveLength(1));
    expect(writings[0]!.body).toMatchObject({ recurring_scope: "following" });
  });

  it("un refus du serveur reste sur la page, dit et focalisé", async () => {
    stub({ reply: [{ error: { code: "invalid", messages: ["Fin doit être après le début"] } }, 422] });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Enregistrer" }));
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("Pas enregistré : Fin doit être après le début.");
    await waitFor(() => expect(alert).toHaveFocus());
  });

  it("annuler avec un motif, puis rétablir : chaque geste se dit, le focus passe au geste d'en face", async () => {
    const cancelled: ClassSessionPage = { ...EXISTING, cancellation: { canceled: true, reason: "Météo", possible: false, restore: true } };
    const { writings } = stub({ after: cancelled });
    renderPage();
    const open = await screen.findByRole("button", { name: "Annuler la séance…" });
    expect(open).toHaveAttribute("aria-expanded", "false");
    fireEvent.click(open);
    const panel = screen.getByRole("group", { name: "Annuler cette séance ?" });
    fireEvent.change(within(panel).getByLabelText("Motif (facultatif)"), { target: { value: " Météo " } });
    fireEvent.click(within(panel).getByRole("button", { name: "Oui, annuler la séance" }));

    await waitFocus("button", { name: "Rétablir la séance" });
    expect(writings).toEqual([{ methode: "POST", url: "/recordings/42/cancel", body: { reason: "Météo" } }]);
    expect(await screen.findByText("Séance annulée.")).toBeInTheDocument();
    expect(screen.getByTestId("seance-annulee")).toHaveTextContent("Cette séance est annulée.Motif : Météo");

    fireEvent.click(screen.getByRole("button", { name: "Rétablir la séance" }));
    fireEvent.click(within(screen.getByRole("group", { name: "Rétablir cette séance ?" })).getByRole("button", { name: "Oui, rétablir" }));
    await waitFor(() => expect(writings).toHaveLength(2));
    expect(writings[1]).toMatchObject({ methode: "DELETE", url: "/recordings/42/cancel" });
  });

  it("un refus d'annulation dit sa raison", async () => {
    stub({ reply: [{ error: { code: "meeting_state", reason: "la réunion est terminée" } }, 422] });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Annuler la séance…" }));
    fireEvent.click(screen.getByRole("button", { name: "Oui, annuler la séance" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Impossible : la réunion est terminée.");
  });

  it("« Non, la garder » referme et rend le focus", async () => {
    stub();
    renderPage();
    const open = await screen.findByRole("button", { name: "Annuler la séance…" });
    fireEvent.click(open);
    fireEvent.click(screen.getByRole("button", { name: "Non, la garder" }));
    expect(screen.queryByRole("group", { name: "Annuler cette séance ?" })).not.toBeInTheDocument();
    await waitFor(() => expect(open).toHaveFocus());
  });

  it("la règle d'une série ne s'annule pas ; supprimer toute la série", async () => {
    const { writings } = stub({ class_session: { ...EXISTING, series: true, rule: true, cancellation: { canceled: false, reason: null, possible: false, restore: false } }, reply: [null, 204] });
    const router = renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Supprimer la séance…" }));
    expect(screen.queryByRole("button", { name: "Annuler la séance…" })).not.toBeInTheDocument();
    const panel = screen.getByRole("group", { name: "Supprimer toute la série ?" });
    expect(within(panel).getByRole("radio", { name: "Toute la série" })).toBeChecked();
    fireEvent.click(within(panel).getByRole("button", { name: "Oui, supprimer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/sessions/3/overview"));
    expect(writings).toEqual([{ methode: "DELETE", url: "/recordings/42/schedule_entry?recurring_scope=all", body: null }]);
    expect(await screen.findByText("Séance supprimée.")).toBeInTheDocument();
  });

  it("en lecture seule : pas de formulaire, la séance s'ouvre dans le Calendrier", async () => {
    stub({ class_session: { ...EXISTING, reading: true, offerable_facilitators: [], cancellation: { canceled: false, reason: null, possible: false, restore: false } } });
    renderPage();
    expect(await screen.findByText(/Tu ne fais que lire cette session/)).toBeInTheDocument();
    expect(screen.queryByRole("form")).not.toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Voir la séance dans le Calendrier" })).toHaveAttribute("href", "/schedule_entries/42");
  });

  it("une séance introuvable le dit, avec le chemin du retour", async () => {
    stub();
    renderPage("/academy/sessions/3/classes/99");
    expect(await screen.findByText(/Cette séance est introuvable/)).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Revenir à l'aperçu" })).toHaveAttribute("href", "/academy/sessions/3/overview");
  });
});
