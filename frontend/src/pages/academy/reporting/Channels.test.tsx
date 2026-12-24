import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, render, screen, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../../app/App";
import type { ReferralChannelsReport } from "../../../api/academyReporting";
import { repondreSommaireVide } from "../../../test/sommaireVide";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: ["academio"],
  },
};

const channel = (key: string, label: string, count: number, share: number | null) => ({ key, label, count, share });

const REPORT: ReferralChannelsReport = {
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

function renderPage(report: ReferralChannelsReport) {
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      const ok = (body: unknown) => Promise.resolve(new Response(JSON.stringify(body), { status: 200 }));
      if (url.endsWith("/me")) return ok(ME);
      return repondreSommaireVide(url) ?? ok(url.includes("/my/academy/reporting/channels") ? { academy_channels: report } : {});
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
    renderPage(REPORT);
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
    renderPage({ ...REPORT, asked: 0, answered: 0, unanswered: 0, channels: [], others: [] });
    expect(await screen.findByTestId("channels-empty")).toHaveTextContent("dès la prochaine inscription en ligne");
  });
});
