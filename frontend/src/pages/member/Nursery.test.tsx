import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Nursery } from "../../api/nursery";

// The « Pépinière » page: the list and its filters, ticking plants into the
// request, sending it, and the refusals. Fictitious people.

const ME = {
  me: {
    id: 7, session_kind: "member_only", name: "Camille Portail", first_name: "Camille", last_name: "Portail", email: "camille@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [], espace_membre: true, asbl_member: true, membership_in_order: true,
  },
};

const NURSERY: Nursery = {
  list: {
    id: 1,
    name: "Pépinière d'essai",
    published_on: "2026-04-02",
    sections: [
      {
        name: "Légumes vivaces",
        price_note: "3 €",
        plants: [
          { name: "Ail des ours", latin: "Allium ursinum", quantity: 50, status: "available" },
          { name: "Rhubarbe", variety: "Géante", status: "growing" },
        ],
      },
      { name: "Lianes", plants: [{ name: "Vigne", variety: "Noa", status: "growing" }, { name: "Houblon", latin: "Humulus lupulus", quantity: 10, status: "available" }] },
    ],
  },
  contact: { email: "contact@exemple.org", member: { id: 3, name: "Robin Serre", city: "Namur", avatar_url: null } },
  reply_to: "camille@exemple.org",
};

type Answer = { status: number; body: unknown };
const answer = ({ status, body }: Answer) => Promise.resolve(new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } }));

function open({ nursery = { status: 200, body: { nursery: NURSERY } } as Answer, post = { status: 201, body: { notice: "Ta demande est partie à la pépinière." } } as Answer } = {}) {
  const sent: unknown[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn((url: string, init: RequestInit = {}) => {
      if (url.includes("/my/nursery/requests")) {
        sent.push(JSON.parse(String(init.body)));
        return answer(post);
      }
      if (url.includes("/my/nursery")) return answer(nursery);
      if (url.endsWith("/me")) return answer({ status: 200, body: ME });
      return answer({ status: 200, body: {} });
    }),
  );
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={createMemoryRouter(routes, { initialEntries: ["/member/nursery"] })} />
    </QueryClientProvider>,
  );
  return sent;
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

const plant = (name: RegExp) => screen.findByRole("checkbox", { name });

describe("Pépinière", () => {
  it("shows the available plants, the date of the list and the contact", async () => {
    open();
    expect(await plant(/Ail des ours.*50 en stock/)).toBeInTheDocument();
    expect(screen.queryByRole("checkbox", { name: /Rhubarbe/ })).toBeNull();
    expect(screen.getByText(/liste du 2 avril 2026/)).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "contact@exemple.org" })).toHaveAttribute("href", "mailto:contact@exemple.org");
    expect(screen.getByRole("link", { name: "Voir sa carte dans l'annuaire" })).toHaveAttribute("href", "/member/directory/3");
  });

  it("finds a plant without accents, and points to the ones still growing", async () => {
    open();
    await plant(/Ail des ours/);
    fireEvent.change(screen.getByRole("searchbox", { name: "Chercher un plant" }), { target: { value: "geante" } });
    fireEvent.click(await screen.findByRole("button", { name: "Voir en production" }));
    expect(await plant(/Rhubarbe/)).toBeInTheDocument();
    expect(screen.queryByRole("checkbox", { name: /Vigne/ })).toBeNull();
  });

  it("sends the ticked plants with their quantity and the message, then empties the form", async () => {
    const sent = open();
    fireEvent.click(await plant(/Ail des ours/));
    fireEvent.click(await plant(/Houblon/));
    const request = screen.getByTestId("nursery-request");
    fireEvent.change(within(request).getByRole("spinbutton", { name: "Quantité : Ail des ours" }), { target: { value: "3" } });
    fireEvent.click(within(request).getByRole("button", { name: "Retirer Houblon" }));
    expect(await plant(/Houblon/)).not.toBeChecked();
    fireEvent.click(screen.getByRole("button", { name: /En production/ }));
    fireEvent.click(await plant(/Vigne/));
    fireEvent.change(within(request).getByRole("textbox", { name: "Ton message" }), { target: { value: "Je passe samedi." } });
    fireEvent.click(within(request).getByRole("button", { name: "Envoyer ma demande" }));
    expect(await screen.findByText("Ta demande est partie à la pépinière.")).toBeInTheDocument();
    expect(sent).toEqual([{ message: "Je passe samedi.", plants: ["3 × Ail des ours", "1 × Vigne, Noa (en production)"] }]);
    expect(within(request).queryByRole("list")).toBeNull();
    expect(within(request).getByRole("textbox", { name: "Ton message" })).toHaveValue("");
  });

  it("asks for a plant or a message before sending, and says why the server refused", async () => {
    const sent = open({ post: { status: 429, body: { error: { code: "rate_limited", message: "Réessaie dans une heure." } } } });
    await plant(/Ail des ours/);
    const button = screen.getByRole("button", { name: "Envoyer ma demande" });
    fireEvent.click(button);
    expect(screen.getByRole("alert")).toHaveTextContent("Coche au moins un plant ou écris un message.");
    expect(sent).toEqual([]);
    fireEvent.click(await plant(/Ail des ours/));
    fireEvent.click(button);
    await waitFor(() => expect(screen.getByRole("alert")).toHaveTextContent("Réessaie dans une heure."));
    expect(await plant(/Ail des ours/)).toBeChecked();
  });

  it("tells a member whose membership is not in order where to look", async () => {
    open({ nursery: { status: 403, body: { error: { code: "not_in_good_standing" } } } });
    expect(await screen.findByRole("link", { name: "Voir mon adhésion" })).toHaveAttribute("href", "/member/membership");
  });

  it("says when no list is published yet", async () => {
    open({ nursery: { status: 200, body: { nursery: { list: null, contact: null, reply_to: "camille@exemple.org" } } } });
    expect(await screen.findByText("Pas encore de liste")).toBeInTheDocument();
  });
});
