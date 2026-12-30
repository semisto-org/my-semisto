import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { MeetingPage } from "../../api/meetings";
import { makeQueryClient } from "../../app/App";
import { HeaderSummary } from "./RecapSummary";

// The minutes' summary at the top of the event page: read it, and correct it when you write to the project.

const summary = { text: "On a voté le budget.\n\nLe chantier est fixé.", paragraphs: ["On a voté le budget.", "Le chantier est fixé."], by_hand: false, edited_by: null, written_at: null };
const m = (extra: Partial<MeetingPage> = {}) => ({ id: 40, recap_summary: summary, can_edit_summary: true, ...extra }) as MeetingPage;
const feedback = { announce: vi.fn(), fail: vi.fn(), refuse: vi.fn(), clear: vi.fn(), focus: vi.fn() };

function renderView(page: MeetingPage) {
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <HeaderSummary m={page} feedback={feedback} />
    </QueryClientProvider>,
  );
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Résumé du compte rendu", () => {
  it("rien sans résumé", () => {
    renderView(m({ recap_summary: null }));
    expect(screen.queryByTestId("meeting-resume")).toBeNull();
  });

  it("se lit en paragraphes ; sans droit d'écrire, pas de « Corriger »", () => {
    renderView(m({ can_edit_summary: false, recap_summary: { ...summary, by_hand: true, edited_by: "Julie Collin" } }));
    expect(screen.getByRole("heading", { name: "Résumé du compte rendu" })).toBeInTheDocument();
    expect(screen.getByText("Le chantier est fixé.")).toBeInTheDocument();
    expect(screen.getByText("Corrigé par Julie Collin")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Corriger" })).toBeNull();
  });

  it("« Corriger » envoie le texte et referme ; un refus se dit sous le champ", async () => {
    const calls: { url: string; body: string }[] = [];
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
        calls.push({ url, body: String(init.body ?? "") });
        return Promise.resolve(new Response(JSON.stringify({ recap_summary: summary }), { status: 200 }));
      }),
    );
    renderView(m());
    fireEvent.click(screen.getByRole("button", { name: "Corriger" }));
    const field = screen.getByRole("textbox", { name: "Résumé du compte rendu" });
    expect(field).toHaveValue(summary.text);
    fireEvent.change(field, { target: { value: "Ma version." } });
    expect(screen.getByText(/2 mots, environ 150 visés/)).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(feedback.announce).toHaveBeenCalledWith("Résumé corrigé."));
    expect(calls[0]!.url).toContain("/recordings/40/recap_summary");
    expect(JSON.parse(calls[0]!.body)).toEqual({ summary: "Ma version." });
    await waitFor(() => expect(screen.queryByRole("textbox")).toBeNull());

    fireEvent.click(screen.getByRole("button", { name: "Corriger" }));
    fireEvent.change(screen.getByRole("textbox"), { target: { value: "a".repeat(1501) } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("dépasse 1500 caractères");
  });
});
