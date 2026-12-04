import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { MemberMembership } from "../../api/memberMembership";
import { attendreFocus } from "../../test/attentes";
import { renderPage } from "../../test/hubSettings";
import { repondreSommaireVide } from "../../test/sommaireVide";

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

const EFFECTIF: MemberMembership = {
  enrollments: [{ ...BASE.enrollments[0]!, type: "effectif", type_label: "Membre effectif", effectif_since: "1 août 2026", pay: null, effectif_request: null }],
  assemblies: [{ id: 3, date: "12 septembre 2026", title: "AG d'automne", documents: "1 document", url: "/my/assemblies/3" }],
  can_request: true,
};

function stub(donnees: MemberMembership, { chargement = 200, refus = null as null | { status: number; error: Record<string, unknown> } } = {}) {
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
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url === "/api/v1/my/membership") return chargement === 200 ? ok({ member_membership: donnees }) : ok({ error: { code: "not_a_member" } }, chargement);
      if (url === "/api/v1/my/membership/full_member_request") {
        if (refus) return ok({ error: refus.error }, refus.status);
        const suite = { ...donnees, enrollments: [{ ...donnees.enrollments[0]!, effectif_request: { pending: "Demande envoyée le 4 décembre 2026 : décision à l'AG du 12 janvier 2027." } }] };
        return ok({ member_membership: suite, notice: "Demande enregistrée : la décision sera prise à l'AG du 12 janvier 2027." });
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
    await attendreFocus("heading", { level: 1, name: "Mon Profil" });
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
  });

  it("un refus se dit et prend le focus du bouton", async () => {
    stub(BASE, { refus: { status: 422, error: { code: "request_pending", message: "Ta demande est déjà enregistrée : décision à la prochaine AG." } } });
    renderPage("/member/membership");
    fireEvent.click(await screen.findByRole("button", { name: "Devenir membre effectif" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Ta demande est déjà enregistrée");
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Devenir membre effectif" })));
  });

  it("un effectif : effectif depuis, pas de demande, les AG de ses périodes ; en prise d'identité, pas de formulaire", async () => {
    stub(EFFECTIF);
    renderPage("/member/membership");
    expect(await screen.findByTestId("effectif-since")).toHaveTextContent("1 août 2026");
    expect(screen.queryByRole("button", { name: "Devenir membre effectif" })).toBeNull();
    expect(screen.getByRole("link", { name: /12 septembre 2026 · AG d'automne/ })).toHaveAttribute("href", "/my/assemblies/3");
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
