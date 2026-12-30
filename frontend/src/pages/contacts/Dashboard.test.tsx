import { QueryClientProvider } from "@tanstack/react-query";
import {
  cleanup,
  fireEvent,
  render,
  screen,
  waitFor,
  within,
} from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ContactDashboard } from "../../api/contactDashboard";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const me = {
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "admin", default: true }],
    grants: ["contacto"],
  },
};

const zero = { received: 0, won: 0, lost: 0, dropped: 0, open: 0 };
const board: ContactDashboard = {
  year: 2026,
  years: [2026, 2025],
  poles: [{ id: 3, key: "academy", label: "Academy" }],
  totals: {
    received: 5,
    won: 1,
    lost: 2,
    dropped: 0,
    open: 2,
    won_rate: 33,
    median_days_to_first_contact: 3,
    waiting_first_contact: 1,
    amount_won_cents: 290000,
  },
  months: Array.from({ length: 12 }, (_, i) => ({
    month: `2026-${String(i + 1).padStart(2, "0")}`,
    ...(i === 2 ? { received: 2, won: 1, lost: 1, dropped: 0, open: 0 } : zero),
  })),
  by_pole: [
    {
      pole: { id: 3, key: "academy", label: "Academy" },
      received: 5,
      won: 1,
      lost: 2,
      dropped: 0,
      open: 2,
      won_rate: 33,
      median_days_to_first_contact: 3,
      waiting_first_contact: 1,
    },
  ],
  origins: [{ value: "email", label: "E-mail", count: 5 }],
  loss_reasons: [{ reason: "Prix", count: 2 }],
};

function stub() {
  const calls: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      calls.push(url);
      const ok = (body: unknown) =>
        Promise.resolve(new Response(JSON.stringify(body), { status: 200 }));
      if (url.endsWith("/me")) return ok(me);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.includes("/my/contact-requests/dashboard"))
        return ok({ contact_dashboard: board });
      if (url.includes("/my/contact-lists"))
        return ok({ contact_lists: { admin: false, colors: [], lists: [] } });
      if (url.includes("/my/contact-requests"))
        return ok({
          contact_requests: {
            view: "open",
            counts: { open: 2, won: 1, closed: 2, all: 5 },
            follow_ups: 0,
            rows: [],
            options: {
              statuses: [],
              origins: [],
              poles: [],
              people: [],
              me: 1,
            },
          },
        });
      return ok({});
    }),
  );
  return calls;
}

function renderPage(entry: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

describe("Contacts, le tableau de bord", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it("les chiffres de l'année, par mois, par pôle, et pourquoi on perd", async () => {
    stub();
    renderPage("/contacts/dashboard");
    expect(
      await screen.findByRole("heading", { level: 1, name: "Tableau de bord" }),
    ).toBeInTheDocument();
    expect(
      await screen.findByText("gagnées, 33 % des 3 demandes tranchées"),
    ).toBeInTheDocument();
    expect(screen.getAllByText("3 jours")).toHaveLength(2);
    const months = screen.getByRole("list", {
      name: "Demandes reçues par mois",
    });
    const march = within(months).getByLabelText(
      /^mars : 2 demandes reçues, 1 gagnée, 1 perdue, 0 en cours/,
    );
    fireEvent.mouseEnter(march);
    expect(within(march).getByRole("tooltip")).toBeInTheDocument();
    expect(
      within(screen.getByRole("table")).getByText("33 %"),
    ).toBeInTheDocument();
    expect(
      within(screen.getByRole("list", { name: "Raisons de perte" })).getByText(
        "Prix",
      ),
    ).toBeInTheDocument();
    expect(
      screen.getAllByRole("link", { name: /Tableau de bord/ })[0],
    ).toHaveAttribute("href", "/contacts/dashboard");
  });

  it("une autre année se demande au serveur", async () => {
    const calls = stub();
    renderPage("/contacts/dashboard?year=2025");
    await screen.findByRole("heading", { level: 1, name: "Tableau de bord" });
    await waitFor(() =>
      expect(calls.some((u) => u.includes("dashboard?year=2025"))).toBe(true),
    );
  });
});
