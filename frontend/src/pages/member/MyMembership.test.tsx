import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { MemberMembership } from "../../api/memberMembership";
import { waitFocus } from "../../test/waitFor";
import { renderPage } from "../../test/hubSettings";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const BASE: MemberMembership = {
  enrollments: [
    {
      id: 7,
      hub: null,
      type: "adherent",
      type_label: "Membre adhérent",
      joined_on: "10 janvier 2026",
      effectif_since: null,
      fee: "Ta cotisation 2026 (20,00 €) est à régler : tu recevras bientôt le lien de paiement par email.",
      pay: { url: "http://localhost/pay/jeton-fictif", label: "Régler ma cotisation (20,00 €)" },
      effectif_request: { pending: null },
    },
  ],
  assemblies: [],
  can_request: true,
};

const HEADCOUNT: MemberMembership = {
  enrollments: [{ ...BASE.enrollments[0]!, type: "effectif", type_label: "Membre effectif", effectif_since: "1 août 2026", pay: null, effectif_request: null }],
  assemblies: [{ id: 3, date: "12 septembre 2026", title: "AG d'automne", documents: "1 document", url: "/my/assemblies/3" }],
  can_request: true,
};

const PENDING = "Demande envoyée le 4 décembre 2026 : décision à l'AG du 12 janvier 2027.";

function stub(
  data: MemberMembership,
  { chargement: loading = 200, refus: refusal = null as null | { status: number; error: Record<string, unknown> }, apres: after = null as MemberMembership | null } = {},
) {
  const calls: { url: string; method: string; body?: Record<string, unknown> }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      const body = init?.body ? (JSON.parse(init.body as string) as Record<string, unknown>) : undefined;
      calls.push({ url, method, body });
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) {
        return ok({ me: { id: 1, name: "Camille Essai", first_name: "Camille", last_name: "Essai", email: "camille@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [] } });
      }
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url === "/api/v1/my/membership") {
        const reread = after && calls.some((c) => c.method === "POST") ? after : data;
        return loading === 200 ? ok({ member_membership: reread }) : ok({ error: { code: "not_a_member" } }, loading);
      }
      if (url === "/api/v1/my/membership/full_member_request") {
        if (refusal) return ok({ error: refusal.error }, refusal.status);
        const continuation = { ...data, enrollments: [{ ...data.enrollments[0]!, effectif_request: { pending: PENDING } }] };
        return ok({ member_membership: continuation, notice: "Demande enregistrée : la décision sera prise à l'AG du 12 janvier 2027." });
      }
      return ok({});
    }),
  );
  return { calls };
}

describe("Mon adhésion (Espace Membre v2)", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("l'onglet, le statut, les dates, la cotisation et son lien de paiement", async () => {
    stub(BASE);
    renderPage("/member/membership");
    await waitFocus("heading", { level: 1, name: "Mon Profil" });
    expect(within(screen.getByRole("navigation", { name: "Mon profil" })).getByRole("link", { name: "Mon adhésion" })).toHaveAttribute("aria-current", "page");
    expect(screen.getByTestId("membership-type")).toHaveTextContent("Membre adhérent");
    expect(screen.getByTestId("member-since")).toHaveTextContent("Membre depuis le10 janvier 2026");
    expect(screen.getByTestId("membership-fee")).toHaveTextContent("est à régler");
    expect(screen.getByRole("link", { name: "Régler ma cotisation (20,00 €)" })).toHaveAttribute("href", "http://localhost/pay/jeton-fictif");
    expect(screen.queryByTestId("assemblies-card")).toBeNull();
  });

  it("devenir effectif : la motivation part, l'avis le dit, la demande en attente remplace le formulaire", async () => {
    const { calls } = stub(BASE);
    renderPage("/member/membership");
    fireEvent.change(await screen.findByRole("textbox", { name: "Ta motivation (facultatif)" }), { target: { value: "Je veux voter." } });
    fireEvent.click(screen.getByRole("button", { name: "Devenir membre effectif" }));
    await waitFor(() =>
      expect(calls.find((c) => c.method === "POST")).toEqual({ url: "/api/v1/my/membership/full_member_request", method: "POST", body: { enrollment_id: 7, motivation: "Je veux voter." } }),
    );
    expect(await screen.findByTestId("effectif-pending")).toHaveTextContent("décision à l'AG du 12 janvier 2027");
    await waitFor(() => expect(screen.getByTestId("effectif-annonce")).toHaveTextContent("Demande enregistrée"));
    // Le formulaire s'en va : le focus passe à la demande en attente, pas à la page.
    await waitFor(() => expect(document.activeElement).toBe(screen.getByTestId("effectif-pending")));
  });

  it("un refus se dit et prend le focus du bouton", async () => {
    stub(BASE, { refus: { status: 422, error: { code: "enrollment_not_found", message: "Cette adhésion n'est pas la tienne." } } });
    renderPage("/member/membership");
    fireEvent.click(await screen.findByRole("button", { name: "Devenir membre effectif" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Cette adhésion n'est pas la tienne.");
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Devenir membre effectif" })));
  });

  it("une demande déjà enregistrée : l'adhésion se relit, la demande en attente s'affiche et prend le focus", async () => {
    const message = "Ta demande est déjà enregistrée : décision à la prochaine AG.";
    const after = { ...BASE, enrollments: [{ ...BASE.enrollments[0]!, effectif_request: { pending: PENDING } }] };
    const { calls } = stub(BASE, { refus: { status: 422, error: { code: "request_pending", message } }, apres: after });
    renderPage("/member/membership");
    fireEvent.click(await screen.findByRole("button", { name: "Devenir membre effectif" }));
    expect(await screen.findByTestId("effectif-pending")).toHaveTextContent("décision à l'AG du 12 janvier 2027");
    expect(calls.filter((c) => c.url === "/api/v1/my/membership").length).toBeGreaterThan(1);
    await waitFor(() => expect(document.activeElement).toBe(screen.getByTestId("effectif-pending")));
    await waitFor(() => expect(screen.getByTestId("effectif-annonce")).toHaveTextContent(message));
    expect(screen.queryByRole("alert")).toBeNull();
  });

  it("déjà effectif : le bloc de demande s'en va, le titre de la carte prend le focus et l'avis le dit", async () => {
    const message = "Tu es déjà membre effectif.";
    const { calls } = stub(BASE, { refus: { status: 422, error: { code: "already_effectif", message } }, apres: HEADCOUNT });
    renderPage("/member/membership");
    fireEvent.click(await screen.findByRole("button", { name: "Devenir membre effectif" }));
    expect(await screen.findByTestId("effectif-since")).toHaveTextContent("1 août 2026");
    expect(calls.filter((c) => c.url === "/api/v1/my/membership").length).toBeGreaterThan(1);
    expect(screen.queryByRole("button", { name: "Devenir membre effectif" })).toBeNull();
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { level: 2, name: "Mon adhésion" })));
    await waitFor(() => expect(screen.getByTestId("effectif-annonce")).toHaveTextContent(message));
    expect(screen.queryByRole("alert")).toBeNull();
  });

  it("la motivation : un compteur visible, et son refus porté par le champ, qui prend le focus", async () => {
    const text = "Ta motivation fait 2000 caractères au plus.";
    stub(BASE, { refus: { status: 422, error: { code: "invalid", message: text, fields: { motivation: [text] } } } });
    renderPage("/member/membership");
    const field = await screen.findByRole("textbox", { name: "Ta motivation (facultatif)" });
    expect(field).toHaveAttribute("maxlength", "2000");
    fireEvent.change(field, { target: { value: "Je veux voter." } });
    expect(screen.getByText("14 / 2000 caractères")).toBeInTheDocument();
    expect(field).toHaveAccessibleDescription(/14 \/ 2000 caractères/);
    fireEvent.click(screen.getByRole("button", { name: "Devenir membre effectif" }));
    expect(await screen.findByTestId("effectif-motivation-erreur")).toHaveTextContent(text);
    expect(field).toHaveAttribute("aria-invalid", "true");
    expect(field).toHaveAccessibleDescription(new RegExp(text));
    await waitFor(() => expect(document.activeElement).toBe(field));
  });

  it("plusieurs adhésions : le titre de chaque carte nomme son hub", async () => {
    const two = { ...BASE, enrollments: [{ ...BASE.enrollments[0]!, hub: "Semisto Wallonie" }, { ...BASE.enrollments[0]!, id: 8, hub: "Semisto Bruxelles" }] };
    stub(two);
    renderPage("/member/membership");
    expect(await screen.findByRole("heading", { level: 2, name: "Mon adhésion · Semisto Wallonie" })).toBeInTheDocument();
    expect(screen.getByRole("heading", { level: 2, name: "Mon adhésion · Semisto Bruxelles" })).toBeInTheDocument();
  });

  it("un effectif : effectif depuis, pas de demande, les AG de ses périodes ; en prise d'identité, pas de formulaire", async () => {
    stub(HEADCOUNT);
    renderPage("/member/membership");
    expect(await screen.findByTestId("effectif-since")).toHaveTextContent("1 août 2026");
    expect(screen.queryByRole("button", { name: "Devenir membre effectif" })).toBeNull();
    expect(screen.getByRole("link", { name: /12 septembre 2026 · AG d'automne/ })).toHaveAttribute("href", "/member/assemblies/3");
    cleanup();
    stub({ ...BASE, can_request: false });
    renderPage("/member/membership");
    expect(await screen.findByTestId("effectif-impersonation")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Devenir membre effectif" })).toBeNull();
  });

  it("hors de l'association, la page le dit", async () => {
    stub(BASE, { chargement: 403 });
    renderPage("/member/membership");
    expect(await screen.findByTestId("profile-reserve")).toHaveTextContent("réservé aux membres de l'association");
  });
});
