import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { MemberCard } from "../../api/memberProfile";
import { waitFocus } from "../../test/waitFor";
import { renderPage } from "../../test/hubSettings";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const BASE: MemberCard = {
  name: "Camille Essai",
  initials: "CE",
  color: "#5B5781",
  avatar_url: null,
  plant: "pommier",
  fruit: "plum",
  sentence: null,
  show_stamps: true,
  show_semos: false,
  status: "Membre adhérent",
  since: "Depuis 2025",
  number: "N° 0004",
  hubs: ["Semisto Wallonie"],
  valid: "valable jusqu'au 31 décembre 2026",
  semos: "12,50 Semos",
  qr_svg: '<svg class="mc-qr" role="img" aria-label="QR code de ta fiche dans l\'annuaire" viewBox="0 0 10 10"><path d="M0 0h1v1H0z" fill="currentColor"/></svg>',
  stamps: [{ pole: "academy", label: "Taille douce" }],
  choices: {
    plants: [
      { key: "pommier", label: "Le pommier" },
      { key: "alisma", label: "Le plantain d'eau" },
      { key: "oxalis", label: "L'oxalis" },
      { key: "foret", label: "La forêt comestible" },
    ],
    fruits: [
      { key: "plum", label: "Prune" },
      { key: "greengage", label: "Reine-claude" },
    ],
    max_sentence: 90,
  },
  can_edit: true,
};

function stub(card: MemberCard, { chargement: loading = 200, phraseRefusee: refusedSentence = false } = {}) {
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
      if (url === "/api/v1/my/card" && method === "GET") return loading === 200 ? ok({ member_card: card }) : ok({ error: { code: "not_a_member" } }, loading);
      if (url === "/api/v1/my/card" && method === "PATCH") {
        if (refusedSentence) return ok({ error: { code: "invalid", message: "x", fields: { card_phrase: ["Ta phrase fait 90 caractères au plus."] } } }, 422);
        return ok({
          member_card: { ...card, plant: body!.card_plant, fruit: body!.card_fruit, sentence: body!.card_phrase, show_stamps: body!.card_show_stamps, show_semos: body!.card_show_semos },
          notice: "Ta carte est enregistrée.",
        });
      }
      return ok({});
    }),
  );
  return { calls };
}

describe("Ma carte de membre (Espace Membre v2)", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le recto et le verso, le QR, les tampons ; « Retourner » est un bouton à bascule", async () => {
    stub(BASE);
    renderPage("/member/card");
    await waitFocus("heading", { level: 1, name: "Mon Profil" });
    expect(within(screen.getByRole("navigation", { name: "Mon profil" })).getByRole("link", { name: "Ma carte" })).toHaveAttribute("aria-current", "page");
    expect(screen.getByTestId("carte-nom")).toHaveTextContent("Camille Essai");
    expect(screen.getByTestId("carte-recto")).toHaveTextContent("N° 0004");
    expect(screen.getByTestId("carte-qr").querySelector("svg")).not.toBeNull();
    expect(screen.getByTestId("carte-tampons").querySelector('[aria-label="Taille douce"]')).not.toBeNull();
    expect(screen.queryByTestId("carte-semos")).toBeNull();
    expect(screen.getByTestId("carte-verso")).toHaveAttribute("aria-hidden", "true");
    const back = screen.getByRole("button", { name: "Retourner la carte" });
    expect(back).toHaveAttribute("aria-pressed", "false");
    fireEvent.click(back);
    expect(back).toHaveAttribute("aria-pressed", "true");
    expect(screen.getByTestId("carte-recto")).toHaveAttribute("aria-hidden", "true");
    expect(screen.getByTestId("carte-verso")).not.toHaveAttribute("aria-hidden");
  });

  it("à ton image en direct, puis Enregistrer : plante, fruit, phrase, verso ; l'annonce le dit", async () => {
    const { calls } = stub(BASE);
    renderPage("/member/card");
    fireEvent.click(await screen.findByRole("radio", { name: "La forêt comestible" }));
    fireEvent.click(screen.getByRole("radio", { name: "Reine-claude" }));
    expect(screen.getByTestId("carte-recto")).toHaveClass("mc-fruit--greengage");
    fireEvent.change(screen.getByRole("textbox", { name: "Ta phrase" }), { target: { value: "Je plante pour demain" } });
    expect(screen.getByTestId("carte-phrase")).toHaveTextContent("« Je plante pour demain »");
    fireEvent.click(screen.getByRole("switch", { name: "Mon nombre de Semos" }));
    expect(screen.getByTestId("carte-semos")).toHaveTextContent("12,50 Semos");
    expect(screen.getByRole("button", { name: "Retourner la carte" })).toHaveAttribute("aria-pressed", "true");
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() =>
      expect(calls.find((c) => c.method === "PATCH")?.body).toEqual({
        card_plant: "foret",
        card_fruit: "greengage",
        card_phrase: "Je plante pour demain",
        card_show_stamps: true,
        card_show_semos: true,
      }),
    );
    await waitFor(() => expect(screen.getByTestId("carte-annonce")).toHaveTextContent("Ta carte est enregistrée."));
  });

  it("sans annuaire pas de QR, sans portefeuille pas de Semos ; en prise d'identité, pas d'Enregistrer", async () => {
    stub({ ...BASE, qr_svg: null, semos: null, can_edit: false });
    renderPage("/member/card");
    expect(await screen.findByTestId("carte-qr-off")).toHaveTextContent("quand tu figures dans l'annuaire");
    expect(screen.queryByRole("switch", { name: "Mon nombre de Semos" })).toBeNull();
    expect(screen.queryByRole("button", { name: "Enregistrer" })).toBeNull();
    expect(screen.getByTestId("carte-prise-identite")).toBeInTheDocument();
  });

  it("une phrase refusée : le champ le dit, le décrit et prend le focus, à chaque refus", async () => {
    stub(BASE, { phraseRefusee: true });
    renderPage("/member/card");
    const sentence = await screen.findByRole("textbox", { name: "Ta phrase" });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(sentence).toHaveAttribute("aria-invalid", "true"));
    expect(sentence).toHaveAccessibleDescription(expect.stringContaining("Ta phrase fait 90 caractères au plus."));
    await waitFor(() => expect(document.activeElement).toBe(sentence));
    screen.getByRole("button", { name: "Enregistrer" }).focus();
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(document.activeElement).toBe(sentence));
    expect(screen.getByTestId("carte-annonce")).toHaveClass("sr-only");
  });

  it("hors de l'association, la page le dit et mène aux designs", async () => {
    stub(BASE, { chargement: 403 });
    renderPage("/member/card");
    expect(await screen.findByTestId("profile-reserve")).toHaveTextContent("La carte de membre est réservée aux membres de l'association.");
  });
});
