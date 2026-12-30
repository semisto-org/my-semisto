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
import type {
  ContactRequestDetail,
  RequestList,
} from "../../api/contactRequests";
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
const lea = { id: 1, name: "Léa Martin", short_name: "Léa", handle: "lea" };
const theo = {
  id: 2,
  name: "Théo Exemple",
  short_name: "Théo",
  handle: "theo",
};

const request = (
  over: Partial<ContactRequestDetail> = {},
): ContactRequestDetail => ({
  id: 7,
  title: "Formation pour l'équipe des espaces verts",
  status: "offer_sent",
  origin: "email",
  pole: { id: 3, key: "academy", label: "Academy" },
  amount_cents: 290000,
  contact: {
    id: 11,
    name: "Marc Exemple",
    url: "/app/contacts/11",
    person: true,
  },
  organisation: { id: 12, name: "Ville d'Exemple", role: "Responsable" },
  owner: lea,
  interested: [],
  interested_by_me: false,
  offer_sent_at: "2026-12-06T10:00:00Z",
  follow_up_on: null,
  follow_up_due: true,
  days_without_news: 18,
  reminded_at: "2026-12-20T07:15:00Z",
  loss_reason: null,
  created_at: "2026-11-14T10:00:00Z",
  closed_at: null,
  exchanges: [
    {
      id: 1,
      kind: "meeting",
      at: "2026-11-28T10:00:00Z",
      author: theo,
      text: "Rencontre au service",
    },
  ],
  ...over,
});

const list = (rows: ContactRequestDetail[]): RequestList => ({
  view: "open",
  counts: { open: rows.length, won: 4, closed: 2, all: rows.length + 6 },
  follow_ups: 1,
  rows,
  options: {
    statuses: [
      { value: "new", label: "Nouvelle" },
      { value: "first_contact", label: "Premier contact fait" },
      { value: "offer_sent", label: "Offre envoyée" },
      { value: "won", label: "Gagnée" },
      { value: "lost", label: "Perdue" },
      { value: "dropped", label: "Sans suite" },
    ],
    origins: [{ value: "email", label: "E-mail" }],
    poles: [{ id: 3, key: "academy", label: "Academy" }],
    people: [lea, theo],
    me: 1,
  },
});

function stub() {
  const calls: {
    url: string;
    method: string;
    body: Record<string, unknown> | null;
  }[] = [];
  let current = request();
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      const body = init?.body ? JSON.parse(String(init.body)) : null;
      calls.push({ url, method, body });
      const ok = (body: unknown, s = 200) =>
        Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.includes("/my/contact-requests/follow-ups"))
        return ok({
          contact_follow_ups: {
            mine: 1,
            all: 1,
            rows: [current],
            postpone_days: [3, 7, 14, 30],
          },
        });
      if (/\/my\/contact-requests\/7\/postpone$/.test(url)) {
        current = request({ follow_up_on: "2027-01-01", follow_up_due: false });
        return ok({ contact_request: current });
      }
      if (/\/my\/contact-requests\/7$/.test(url)) {
        if (method === "PATCH")
          current = request({ ...body, status: body.status ?? current.status });
        return ok({ contact_request: current, options: list([]).options });
      }
      if (url.includes("/my/contact-requests"))
        return ok({
          contact_requests: list([
            current,
            request({
              id: 8,
              title: "Terrain à confier",
              status: "new",
              owner: null,
              follow_up_due: false,
              amount_cents: null,
              pole: null,
            }),
          ]),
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
  return router;
}

describe("Contacts, les demandes", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it("la liste : statut, porteur·euse, relance, montant, et le total en pied", async () => {
    stub();
    renderPage("/contacts/requests");
    expect(
      await screen.findByRole("heading", { level: 1, name: "Demandes" }),
    ).toBeInTheDocument();
    const table = await screen.findByRole("table");
    expect(
      within(table).getAllByText(
        "Formation pour l'équipe des espaces verts",
      )[0],
    ).toBeInTheDocument();
    expect(within(table).getByText("Offre du 6 déc")).toBeInTheDocument();
    expect(within(table).getByText("Sans porteur·euse")).toBeInTheDocument();
    expect(
      screen.getByText(/2 demandes, dont 1 sans porteur·euse/),
    ).toBeInTheDocument();
    expect(screen.getByRole("button", { name: /En cours/ })).toHaveAttribute(
      "aria-pressed",
      "true",
    );
    expect(
      screen.getAllByRole("link", { name: /À relancer/ })[0],
    ).toHaveAttribute("href", "/contacts/follow-ups");
  });

  it("le tiroir : l'alerte de l'offre sans nouvelles, les derniers échanges, et « Perdue… » qui demande la raison", async () => {
    const calls = stub();
    renderPage("/contacts/requests?request=7");
    const drawer = await screen.findByRole("dialog");
    expect(
      await within(drawer).findByText("18 jours sans nouvelles de l'offre"),
    ).toBeInTheDocument();
    expect(
      within(drawer).getByText(/Rien ne part tout seul vers Ville d'Exemple/),
    ).toBeInTheDocument();
    expect(
      within(drawer).getByText(/Rencontre au service/),
    ).toBeInTheDocument();
    fireEvent.click(within(drawer).getByRole("button", { name: "Perdue…" }));
    fireEvent.click(
      within(drawer).getByRole("button", { name: "Classer perdue" }),
    );
    expect(within(drawer).getByText(/Donne la raison/)).toBeInTheDocument();
    fireEvent.change(
      within(drawer).getByLabelText("Pourquoi est-elle perdue ?"),
      { target: { value: "Budget" } },
    );
    fireEvent.click(
      within(drawer).getByRole("button", { name: "Classer perdue" }),
    );
    await waitFor(() =>
      expect(
        calls.some(
          (c) =>
            c.method === "PATCH" &&
            c.body?.status === "lost" &&
            c.body?.loss_reason === "Budget",
        ),
      ).toBe(true),
    );
  });

  it("« À relancer » : les jours sans nouvelles, et « Reporter » qui la renvoie à plus tard", async () => {
    const calls = stub();
    renderPage("/contacts/follow-ups");
    expect(
      await screen.findByRole("heading", { level: 1, name: "À relancer" }),
    ).toBeInTheDocument();
    expect(await screen.findByText("18")).toBeInTheDocument();
    expect(screen.getByText("Toi")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Reporter" }));
    const field = screen.getByRole("combobox", { name: "Reporter de" });
    fireEvent.change(field, { target: { value: "7" } });
    fireEvent.keyDown(field, { key: "ArrowDown" });
    fireEvent.keyDown(field, { key: "Enter" });
    await waitFor(() =>
      expect(
        calls.some((c) => c.url.endsWith("/postpone") && c.body?.days === 7),
      ).toBe(true),
    );
  });
});
