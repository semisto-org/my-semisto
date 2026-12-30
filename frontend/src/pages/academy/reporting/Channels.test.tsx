import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../../app/App";
import type { ReferralChannelsPostponement, TrafficSourcesPostponement } from "../../../api/academyReporting";
import { answerEmptyTableOfContents } from "../../../test/emptyTableOfContents";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: ["academio"],
  },
};

const channel = (key: string, label: string, count: number, share: number | null) => ({ key, label, count, share });

const POSTPONEMENT: ReferralChannelsPostponement = {
  onglets: [{ cle: "reporting", libelle: "Reporting", url: "/app/academy/reporting/finances" }],
  sous_onglets: [{ cle: "channels", libelle: "Canaux", url: "/app/academy/reporting/channels" }],
  question: "Comment as-tu connu cette formation ?",
  asked: 5,
  answered: 4,
  unanswered: 1,
  channels: [
    channel("social_media", "Réseaux sociaux", 1, 0.25),
    channel("newsletter", "Newsletter Semisto", 3, 0.75),
    channel("other", "Autre", 2, 0.5),
    channel("website", "Site web Semisto", 0, 0),
  ],
  others: [{ text: "Foire de Libramont", count: 2 }],
};

const TRAFFIC: TrafficSourcesPostponement = {
  configured: true,
  since: "2026-12-17",
  online_registrations: 9,
  sources: [
    { name: "Direct / None", visitors: 40, registrations: 1, campaigns: [] },
    { name: "quefaire.be", visitors: 12, registrations: 3, campaigns: [{ name: "greffe-2027", visitors: 9, registrations: 2 }] },
  ],
  payment_return_registrations: 2,
  error: null,
};

function renderPage(report: ReferralChannelsPostponement, traffic: TrafficSourcesPostponement = TRAFFIC) {
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      const ok = (body: unknown) => Promise.resolve(new Response(JSON.stringify(body), { status: 200 }));
      if (url.endsWith("/me")) return ok(ME);
      if (url.includes("/my/academy/reporting/traffic_sources")) return ok({ academy_traffic_sources: traffic });
      return answerEmptyTableOfContents(url) ?? ok(url.includes("/my/academy/reporting/channels") ? { academy_channels: report } : {});
    }),
  );
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={createMemoryRouter(routes, { initialEntries: ["/academy/reporting/channels"] })} />
    </QueryClientProvider>,
  );
}

describe("Academy, Reporting › Canaux", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("ranks the channels, « Autre » last, and spells out what it meant", async () => {
    renderPage(POSTPONEMENT);
    const rows = await screen.findAllByTestId("channel");
    expect(rows.map((r) => r.textContent)).toEqual([
      "Newsletter Semisto3 personnes75\u202f%",
      "Réseaux sociaux1 personne25\u202f%",
      "Site web Semisto0 personne0\u202f%",
      "Autre2 personnes50\u202f%",
    ]);
    expect(screen.getByTestId("channels-totals")).toHaveTextContent("sur 5 inscriptions en ligne");
    expect(within(screen.getByTestId("channels-others")).getByText("Foire de Libramont")).toBeInTheDocument();
  });

  it("nobody asked yet: says when the figures will come", async () => {
    renderPage({ ...POSTPONEMENT, asked: 0, answered: 0, unanswered: 0, channels: [], others: [] });
    expect(await screen.findByTestId("channels-empty")).toHaveTextContent("dès la prochaine inscription en ligne");
  });

  it("lists where the visits come from, with campaigns, even before any answer", async () => {
    renderPage({ ...POSTPONEMENT, asked: 0, answered: 0, unanswered: 0, channels: [], others: [] });
    const rows = await screen.findAllByTestId("traffic-source");
    expect(rows[0]).toHaveTextContent("Accès direct ou email40 visiteurs1 inscription");
    expect(rows[1]).toHaveTextContent("quefaire.be12 visiteurs3 inscriptionsgreffe-20279 visiteurs2 inscriptions");
    const card = screen.getByTestId("traffic-sources");
    expect(card).toHaveTextContent("depuis le 17 décembre 2026");
    expect(card).toHaveTextContent("Plausible a vu 6 inscriptions sur 9 en ligne. Pour 2 d'entre elles, la source s'est perdue au retour du paiement.");
  });

  it("keeps the long tail of sources folded", async () => {
    const sources = Array.from({ length: 11 }, (_, i) => ({ name: `site${i}.example`, visitors: 20 - i, registrations: 0, campaigns: [] }));
    renderPage(POSTPONEMENT, { ...TRAFFIC, sources });
    expect(await screen.findAllByTestId("traffic-source")).toHaveLength(8);
    fireEvent.click(screen.getByRole("button", { name: "Voir les 11 sources" }));
    expect(screen.getAllByTestId("traffic-source")).toHaveLength(11);
  });

  it("Plausible down: the answers stay, the card says so", async () => {
    renderPage(POSTPONEMENT, { ...TRAFFIC, sources: [], error: "unavailable" });
    expect(await screen.findByText(/Plausible ne répond pas/)).toBeInTheDocument();
    expect(screen.getAllByTestId("channel")).toHaveLength(4);
  });
});
