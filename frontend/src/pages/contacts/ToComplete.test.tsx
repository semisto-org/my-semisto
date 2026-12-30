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
import type { Suggestion } from "../../api/contactSuggestions";
import { makeQueryClient, routes } from "../../app/App";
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
const card = (id: number, name: string, person = true) => ({
  id,
  name,
  email: null,
  person,
  url: `/app/contacts/${id}`,
});
const row = (over: Partial<Suggestion>): Suggestion => ({
  id: 1,
  kind: "organisation",
  source: "domain",
  evidence: "ecole.exemple.org",
  seen_on: null,
  details: {},
  contact: card(11, "Marc Exemple"),
  organisation: card(20, "École Exemple", false),
  own: false,
  ...over,
});
const unnamed = row({
  id: 2,
  contact: card(12, "Zoé Exemple"),
  organisation: null,
  details: { name: "" },
});

function serve(rows: Suggestion[], refused: { id: number; reason: string }[] = []) {
  const sent: { url: string; body: unknown }[] = [];
  const suggestions = {
    contact_suggestions: {
      rows,
      coverage: {
        people: 4,
        with_organisation: 1,
        with_email: 4,
        with_phone: 2,
        with_city: 3,
        organisations: 2,
        with_people: 1,
      },
      mail: true,
      own_mailbox: "lea@exemple.org",
      looked_at: null,
    },
  };
  vi.stubGlobal(
    "fetch",
    vi.fn((url: string, options?: RequestInit) => {
      const json = (body: unknown) =>
        Promise.resolve(new Response(JSON.stringify(body), { status: 200 }));
      if (options?.method === "POST") {
        sent.push({ url, body: JSON.parse(String(options.body ?? "null")) });
        if (url.endsWith("/refresh")) return json(suggestions);
        return json({ accepted: 1, refused, dismissed: 1 });
      }
      if (url.includes("/my/contacts/suggestions"))
        return json(suggestions);
      if (url.endsWith("/me")) return json(me);
      return answerEmptyTableOfContents(url) ?? json({});
    }),
  );
  return sent;
}

function open() {
  const router = createMemoryRouter(routes, {
    initialEntries: ["/contacts/to-complete"],
  });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("À compléter", () => {
  it("shows how complete the cards are, and adds a suggestion", async () => {
    const sent = serve([row({})]);
    open();
    const cards = await screen.findByRole("region", {
      name: "Où en sont les fiches",
    });
    expect(within(cards).getByText("25 %")).toBeInTheDocument();
    expect(screen.getByText("École Exemple")).toBeInTheDocument();
    expect(
      screen.getByText("D'après son adresse en @ecole.exemple.org"),
    ).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: /Ajouter$/ }));
    await waitFor(() =>
      expect(sent[0]).toMatchObject({ body: { items: [{ id: 1 }] } }),
    );
  });

  it("asks for the name of an organisation nobody knows, and says what is missing", async () => {
    const sent = serve(
      [unnamed],
      [{ id: 2, reason: "organisation_name_missing" }],
    );
    open();
    fireEvent.change(await screen.findByLabelText("Nom de l'organisation"), {
      target: { value: "Ferme Exemple" },
    });
    fireEvent.click(screen.getByRole("button", { name: /Ajouter$/ }));
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Écris le nom de l'organisation.",
    );
    expect(sent[0]!.body).toEqual({
      items: [{ id: 2, details: { name: "Ferme Exemple" } }],
    });
  });

  it("adds a whole kind at once, without the lines still to name", async () => {
    const sent = serve([
      row({}),
      row({ id: 3, contact: card(13, "Ana Exemple") }),
      unnamed,
      row({ id: 4, kind: "phone", details: { phone: "0470 00 00 00" } }),
    ]);
    open();
    fireEvent.click(await screen.findByRole("button", { name: /^Organisations/ }));
    fireEvent.click(screen.getByRole("button", { name: "Ajouter les 2" }));
    await waitFor(() =>
      expect(sent[0]!.body).toEqual({ items: [{ id: 1 }, { id: 3 }] }),
    );
  });

  it("looks in one's own mailbox only when asked, and says nobody else sees it", async () => {
    const sent = serve([
      row({
        id: 5,
        kind: "phone",
        source: "mail",
        seen_on: "2026-12-01",
        details: { phone: "0470 00 00 00" },
        own: true,
      }),
    ]);
    open();
    expect(await screen.findByText(/Personne d'autre ne voit cette ligne/)).toBeVisible();
    fireEvent.click(screen.getByRole("button", { name: "Chercher dans ma boîte" }));
    expect(await screen.findByText("1 proposition de ta boîte")).toBeInTheDocument();
    expect(sent[0]!.body).toEqual({ own_mailbox: true });
  });
});
