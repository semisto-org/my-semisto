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
import type { ContactListPage, ListEntry } from "../../api/contactLists";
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

const summary = {
  id: 4,
  name: "Entrepreneurs de jardin",
  description: "Ceux qui plantent avec nous.",
  color: "lime" as const,
  skills: ["Plantation", "Taille"],
  count: 2,
  url: "/app/contacts/lists/4",
};
const entry = (over: Partial<ListEntry>): ListEntry => ({
  id: 1,
  skills: ["Plantation"],
  note: "Partenaire depuis 2023",
  contact: {
    id: 11,
    name: "Antoine EXEMPLE",
    url: "/app/contacts/11",
    person: true,
  },
  organisation: { id: 12, name: "Jardins Exemple", role: null },
  city: "Gembloux",
  province: "Namur",
  point: [50.56, 4.69],
  km: null,
  ...over,
});

function stub() {
  const calls: {
    url: string;
    method: string;
    body: Record<string, unknown> | null;
  }[] = [];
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
      if (url.includes("/my/contact-requests/9/propose"))
        return ok({ proposed: true }, 201);
      if (/\/my\/contact-lists\/4(\?|$)/.test(url)) {
        const near = url.includes("request_id=9");
        const page: ContactListPage = {
          list: summary,
          admin: true,
          provinces: ["Hainaut", "Namur"],
          rows: [
            entry({ km: near ? 16 : null }),
            entry({
              id: 2,
              contact: {
                id: 13,
                name: "Julie EXEMPLE",
                url: "/app/contacts/13",
                person: true,
              },
              city: "Mons",
              province: "Hainaut",
              point: [50.45, 3.95],
              km: near ? 55 : null,
              note: "",
            }),
          ],
          request: near
            ? {
                id: 9,
                title: "Forêt comestible dans la cour",
                contact: "École Exemple",
                point: [50.47, 4.87],
              }
            : null,
          requests: [
            {
              id: 9,
              title: "Forêt comestible dans la cour",
              contact: "École Exemple",
            },
          ],
        };
        return ok({ contact_list: page });
      }
      if (url.includes("/my/contact-lists"))
        return ok({
          contact_lists: {
            admin: true,
            colors: ["lime"],
            lists: [
              summary,
              {
                ...summary,
                id: 5,
                name: "Relais",
                color: "red",
                skills: [],
                count: 0,
                url: "/app/contacts/lists/5",
              },
            ],
          },
        });
      if (url.includes("/my/contact-requests"))
        return ok({
          contact_requests: {
            view: "open",
            counts: { open: 1, won: 0, closed: 0, all: 1 },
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
  return router;
}

describe("Contacts, les listes réseau", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it("la liste : ses membres, leur savoir-faire et leur commune, la carte, et les listes dans la lentille", async () => {
    stub();
    renderPage("/contacts/lists/4");
    expect(
      await screen.findByRole("heading", {
        level: 1,
        name: /Entrepreneurs de jardin/,
      }),
    ).toBeInTheDocument();
    const members = screen.getByRole("list", {
      name: "Membres : Entrepreneurs de jardin",
    });
    expect(
      within(members).getByText("Jardins Exemple · Gembloux"),
    ).toBeInTheDocument();
    expect(within(members).getAllByText("Plantation")).toHaveLength(2);
    const map = screen.getByTestId("network-map");
    await waitFor(() => expect(map).toHaveClass("leaflet-container"));
    expect(screen.getAllByRole("link", { name: /Relais/ })[0]).toHaveAttribute(
      "href",
      "/contacts/lists/5",
    );
    expect(
      screen.getByRole("link", { name: /Nouvelle liste/ }),
    ).toBeInTheDocument();
  });

  it("près d'une demande : la distance, puis « Ajouter à la demande », qui n'envoie rien à personne", async () => {
    const calls = stub();
    renderPage("/contacts/lists/4?request_id=9");
    expect(
      await screen.findByText("Antoine est à 16 km de École Exemple."),
    ).toBeInTheDocument();
    expect(
      screen.getByText(/rien n'est envoyé à personne/),
    ).toBeInTheDocument();
    expect(screen.getByText("16 km")).toBeInTheDocument();
    fireEvent.click(
      screen.getByRole("button", { name: "Ajouter à la demande" }),
    );
    await waitFor(() =>
      expect(calls.find((c) => c.url.includes("/propose"))?.body).toEqual({
        contact_id: 11,
      }),
    );
    expect(
      await screen.findByRole("button", { name: "Ajouté à la demande" }),
    ).toBeInTheDocument();
  });

  it("« Ajouter » : choisir le savoir-faire parmi ceux de la liste", async () => {
    stub();
    renderPage("/contacts/lists/4?edit=add");
    const drawer = await screen.findByRole("dialog", {
      name: "Ajouter à « Entrepreneurs de jardin »",
    });
    const size = within(drawer).getByRole("button", { name: "Taille" });
    fireEvent.click(size);
    expect(size).toHaveAttribute("aria-pressed", "true");
    fireEvent.click(within(drawer).getByRole("button", { name: "Ajouter" }));
    expect(
      await within(drawer).findByText("Choisis la personne ou l'organisation."),
    ).toBeInTheDocument();
  });
});
