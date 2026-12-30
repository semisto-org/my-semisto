import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { EventRegistrations } from "../../api/eventRegistrations";
import { waitFocus } from "../../test/waitFor";
import { renderPage } from "../../test/hubSettings";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const ALICE = {
  id: 11,
  full_name: "Alice Exemple",
  email: "alice@exemple.org",
  phone: "0400 00 00 01",
  answers: [{ field_id: "f_repas01", label: "Repas", text: "Végé" }],
  registered_label: "1 déc., 10h05",
  attendance: "absent" as const,
  checked_in_label: null,
};
const BRUNO = { ...ALICE, id: 12, full_name: "Bruno Fictif", email: "bruno@exemple.org", phone: null, answers: [] };

const BASE: EventRegistrations = {
  event: { id: 5, title: "Chantier participatif", url: "/schedule_entries/5", hub_id: 1, cancelled: false },
  form: {
    enabled: true,
    open: true,
    closed_reason: null,
    status_label: "Inscriptions ouvertes",
    can_toggle: true,
    public_url: "http://localhost/events/jeton/register",
    edit_url: "/app/events/5/registration-form?hub=1",
    phone_shown: true,
    fields: [{ id: "f_repas01", label: "Repas" }],
  },
  can_open: false,
  impersonation: false,
  registrations: [ALICE, BRUNO],
  cancelled: [{ id: 13, full_name: "Chloé Partie", email: "chloe@exemple.org", cancelled_label: "2 déc." }],
  counts: { total: 2, present: 0, excused: 0, to_thank: 0 },
  emails: "alice@exemple.org, bruno@exemple.org",
  thanks: { default_subject: "Merci : Chantier participatif", default_body: "Merci d'avoir fait partie de la forêt comestible." },
};

type Call = { url: string; method: string; body?: Record<string, unknown>; hub?: string };

function stub(data: EventRegistrations, answers: Record<string, (b?: Record<string, unknown>) => { status: number; body: unknown }> = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      const body = init?.body ? (JSON.parse(init.body as string) as Record<string, unknown>) : undefined;
      calls.push({ url, method, body, hub: (init?.headers as Record<string, string> | undefined)?.["X-Hub-Id"] });
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) {
        return ok({ me: { id: 1, name: "Camille Essai", first_name: "Camille", last_name: "Essai", email: "camille@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [] } });
      }
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      const key = `${method} ${url.replace("/api/v1/my/events/5", "")}`;
      const r = answers[key];
      if (r) {
        const x = r(body);
        return ok(x.body, x.status);
      }
      if (key === "GET /registrations") return ok({ event_registrations: data });
      return ok({});
    }),
  );
  return { calls };
}

const renderScreen = (d: EventRegistrations, notice?: string) => () => ({ status: 200, body: { event_registrations: d, notice } });

describe("Inscriptions d'un événement (v2)", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la page : le titre prend le focus, le lien public, la liste avec les réponses, les désinscriptions, le hub de ?hub=", async () => {
    const { calls } = stub(BASE);
    renderPage("/events/5/registrations?hub=1");
    await waitFocus("heading", { level: 1, name: "Inscriptions, Chantier participatif" });
    expect(calls.find((c) => c.url === "/api/v1/my/events/5/registrations")?.hub).toBe("1");
    expect(screen.getByTestId("event-registrations-state")).toHaveTextContent("Inscriptions ouvertes");
    expect(screen.getByTestId("event-registrations-public-link")).toHaveAttribute("href", "http://localhost/events/jeton/register");
    expect(screen.getByRole("link", { name: "Configurer le formulaire" })).toHaveAttribute("href", "/events/5/registration-form?hub=1");
    const rows = screen.getAllByTestId("check-in-row");
    expect(rows).toHaveLength(2);
    expect(within(rows[0]!).getByText("Végé")).toBeInTheDocument();
    expect(within(rows[0]!).getByText(/0400 00 00 01/)).toBeInTheDocument();
    expect(screen.getByTestId("check-in-counter")).toHaveTextContent("0 présent·es sur 2 inscrit·es");
    expect(screen.getByTestId("event-registrations-cancelled")).toHaveTextContent("1 désinscription");
    expect(screen.getByRole("button", { name: "Copier les 2 e-mails" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Envoyer" })).toHaveAttribute("aria-disabled", "true");
  });

  it("pointer : la valeur voulue part, le bouton dit son état (aria-pressed) et garde le focus", async () => {
    const clocked = { ...BASE, registrations: [{ ...ALICE, attendance: "present" as const, checked_in_label: "14h05" }, BRUNO], counts: { ...BASE.counts, present: 1, to_thank: 1 } };
    const { calls } = stub(BASE, { "PATCH /registrations/11/attendance": renderScreen(clocked) });
    renderPage("/events/5/registrations");
    const present = await screen.findByRole("button", { name: "Présent·e, Alice Exemple" });
    expect(present).toHaveAttribute("aria-pressed", "false");
    present.focus();
    fireEvent.click(present);
    await waitFor(() => expect(screen.getByRole("button", { name: "Présent·e, Alice Exemple" })).toHaveAttribute("aria-pressed", "true"));
    expect(calls.find((c) => c.method === "PATCH")?.body).toEqual({ status: "present" });
    expect(screen.getAllByTestId("check-in-status")[0]).toHaveTextContent("Présent·e · 14h05");
    expect(screen.getByTestId("check-in-counter")).toHaveTextContent("1 présent·es sur 2 inscrit·es");
    expect(document.activeElement).toBe(screen.getByRole("button", { name: "Présent·e, Alice Exemple" }));
  });

  it("excusé·e : un refus se dit dans une alerte qui prend le focus", async () => {
    stub(BASE, { "PATCH /registrations/12/attendance": () => ({ status: 403, body: { error: { code: "impersonation_refused", message: "En prise d'identité, non." } } }) });
    renderPage("/events/5/registrations");
    fireEvent.click(await screen.findByRole("button", { name: "Excusé·e, Bruno Fictif" }));
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("En prise d'identité, non.");
    await waitFor(() => expect(document.activeElement).toBe(alert));
  });

  it("désinscrire : confirmation en ligne, puis la liste prend le focus et l'avis le dit", async () => {
    const after = { ...BASE, registrations: [ALICE], counts: { ...BASE.counts, total: 1 } };
    const { calls } = stub(BASE, { "DELETE /registrations/12": renderScreen(after, "Bruno Fictif est désinscrit·e.") });
    renderPage("/events/5/registrations");
    fireEvent.click(await screen.findByRole("button", { name: "Désinscrire Bruno Fictif" }));
    const confirmation = screen.getByTestId("event-registration-remove-confirm");
    expect(confirmation).toHaveTextContent("Désinscrire Bruno Fictif ?");
    // Annuler rend le focus au bouton d'origine.
    fireEvent.click(within(confirmation).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Désinscrire Bruno Fictif" })));
    fireEvent.click(screen.getByRole("button", { name: "Désinscrire Bruno Fictif" }));
    fireEvent.click(within(screen.getByTestId("event-registration-remove-confirm")).getByRole("button", { name: "Désinscrire" }));
    await waitFor(() => expect(screen.getAllByTestId("check-in-row")).toHaveLength(1));
    expect(calls.some((c) => c.method === "DELETE")).toBe(true);
    await waitFocus("heading", { level: 2, name: /Présences/ });
    await waitFor(() => expect(screen.getByTestId("event-registrations-notice")).toHaveTextContent("Bruno Fictif est désinscrit·e."));
  });

  it("copier les e-mails et le lien : le presse-papiers reçoit le texte et la page le dit", async () => {
    const write = vi.fn().mockResolvedValue(undefined);
    Object.defineProperty(navigator, "clipboard", { value: { writeText: write }, configurable: true });
    stub(BASE);
    renderPage("/events/5/registrations");
    fireEvent.click(await screen.findByRole("button", { name: "Copier les 2 e-mails" }));
    await waitFor(() => expect(write).toHaveBeenCalledWith("alice@exemple.org, bruno@exemple.org"));
    expect(await screen.findByText("E-mails copiés.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Copier le lien" }));
    await waitFor(() => expect(write).toHaveBeenCalledWith("http://localhost/events/jeton/register"));
    expect(await screen.findByText("Lien copié.")).toBeInTheDocument();
    // Un second clic redit le succès : la région se vide puis se remplit.
    fireEvent.click(screen.getByRole("button", { name: "Copier les 2 e-mails" }));
    await waitFor(() => expect(screen.getByTestId("event-registrations-copied")).toBeEmptyDOMElement());
    await waitFor(() => expect(screen.getByTestId("event-registrations-copied")).toHaveTextContent("E-mails copiés."));
    expect(write).toHaveBeenCalledTimes(3);
  });

  it("fermer les inscriptions : la valeur voulue part et le bouton devient « Rouvrir »", async () => {
    const closed = { ...BASE, form: { ...BASE.form!, enabled: false, open: false, closed_reason: "disabled" as const, status_label: "Inscriptions fermées" } };
    const { calls } = stub(BASE, { "PATCH /registration_form": renderScreen(closed, "Les inscriptions publiques sont fermées.") });
    renderPage("/events/5/registrations");
    fireEvent.click(await screen.findByRole("button", { name: "Fermer les inscriptions" }));
    expect(await screen.findByRole("button", { name: "Rouvrir les inscriptions" })).toBeInTheDocument();
    expect(calls.find((c) => c.method === "PATCH")?.body).toEqual({ enabled: false });
    expect(screen.queryByTestId("event-registrations-public-link")).toBeNull();
    await waitFor(() => expect(screen.getByTestId("event-registrations-notice")).toHaveTextContent("fermées"));
  });

  it("sans formulaire : « Ouvrir les inscriptions publiques », puis le titre de la carte prend le focus", async () => {
    const without = { ...BASE, form: null, can_open: true, registrations: [], cancelled: [], counts: { total: 0, present: 0, excused: 0, to_thank: 0 }, emails: "" };
    stub(without, { "POST /registration_form": renderScreen({ ...BASE, registrations: [], cancelled: [], counts: without.counts }, "Les inscriptions publiques sont ouvertes.") });
    renderPage("/events/5/registrations");
    fireEvent.click(await screen.findByRole("button", { name: "Ouvrir les inscriptions publiques" }));
    await waitFocus("heading", { level: 2, name: "Le formulaire public" });
    expect(screen.getByTestId("event-registrations-empty")).toBeInTheDocument();
  });

  it("remercier : confirmation, puis l'envoi et l'avis ; un objet vide est porté par son champ", async () => {
    const tips = { ...BASE, counts: { ...BASE.counts, present: 2, to_thank: 2 } };
    const { calls } = stub(tips, {
      "POST /registrations/thank": (b) =>
        b?.subject === "  "
          ? { status: 422, body: { error: { code: "thanks_missing", message: "x", fields: { subject: true, body: false } } } }
          : { status: 200, body: { event_registrations: { ...tips, counts: { ...tips.counts, to_thank: 0 } }, notice: "Message de remerciement envoyé à 2 personnes." } },
    });
    renderPage("/events/5/registrations");
    const object = await screen.findByRole("textbox", { name: "Objet" });
    fireEvent.change(object, { target: { value: "" } });
    fireEvent.click(screen.getByRole("button", { name: "Envoyer aux 2 personnes" }));
    await waitFor(() => expect(document.activeElement).toBe(object));
    expect(object).toHaveAttribute("aria-invalid", "true");
    expect(object).toHaveAccessibleDescription("Le message de remerciement a besoin d'un objet et d'un texte.");
    expect(calls.some((c) => c.method === "POST")).toBe(false);

    fireEvent.change(object, { target: { value: "Merci à vous" } });
    fireEvent.click(screen.getByRole("button", { name: "Envoyer aux 2 personnes" }));
    const confirmation = screen.getByTestId("thank-confirm");
    expect(confirmation).toHaveTextContent("Envoyer le message aux 2 personnes ?");
    fireEvent.click(within(confirmation).getByRole("button", { name: "Envoyer" }));
    await waitFor(() => expect(screen.getByTestId("event-registrations-notice")).toHaveTextContent("Message de remerciement envoyé à 2 personnes."));
    expect(calls.find((c) => c.method === "POST")?.body).toEqual({ subject: "Merci à vous", body: "Merci d'avoir fait partie de la forêt comestible." });
    expect(screen.getByRole("button", { name: "Envoyer" })).toHaveAttribute("aria-disabled", "true");
  });

  it("en prise d'identité : la page se lit, sans geste", async () => {
    stub({ ...BASE, impersonation: true });
    renderPage("/events/5/registrations");
    expect(await screen.findByTestId("event-registrations-impersonation")).toBeInTheDocument();
    expect(screen.queryByTestId("check-in-toggle")).toBeNull();
    expect(screen.queryByTestId("thank-attendees")).toBeNull();
    expect(screen.queryByRole("button", { name: "Fermer les inscriptions" })).toBeNull();
  });

  it("un échec de chargement propose « Réessayer » ; un 404 dit l'accès", async () => {
    stub(BASE, { "GET /registrations": () => ({ status: 500, body: { error: { code: "boom" } } }) });
    renderPage("/events/5/registrations");
    expect(await screen.findByRole("button", { name: "Réessayer" })).toBeInTheDocument();
    cleanup();
    vi.unstubAllGlobals();
    stub(BASE, { "GET /registrations": () => ({ status: 404, body: { error: { code: "not_found" } } }) });
    renderPage("/events/5/registrations");
    expect(await screen.findByText("Cet événement est introuvable, ou tu n'y as pas accès.")).toBeInTheDocument();
  });
});
