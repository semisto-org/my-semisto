import { QueryClientProvider } from "@tanstack/react-query";
import {
  cleanup,
  fireEvent,
  render,
  screen,
  waitFor,
  within,
} from "@testing-library/react";
import { MemoryRouter } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient } from "../../app/App";
import type { MeetingPage } from "../../api/meetings";
import { MeetingContacts } from "./MeetingContacts";

const me = (grants: string[]) => ({
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "member",
    current_hub: { id: 1, name: "Hub" },
    hubs: [],
    grants,
  },
});
const CITED = [
  {
    id: 7,
    name: "Hélène MARCHAL",
    kind: "person",
    url: "/app/contacts/7",
    excerpt: "Hélène Marchal attend notre visite.",
    attached: false,
  },
  {
    id: 8,
    name: "Ferme du Bois",
    kind: "organisation",
    url: "/app/contacts/8",
    excerpt: "La Ferme du Bois a rappelé.",
    attached: true,
  },
];
const feedback = { clear: vi.fn(), announce: vi.fn(), fail: vi.fn() } as never;

function stub(grants: string[]) {
  const calls: { url: string; method: string }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      calls.push({ url, method: init?.method ?? "GET" });
      const ok = (b: unknown, s = 200) =>
        Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      if (url.endsWith("/my/meetings/3/contacts"))
        return ok({ meeting_contacts: CITED });
      if (url.endsWith("/attach"))
        return ok({ meeting_contact: { ...CITED[0], attached: true } }, 201);
      return ok({});
    }),
  );
  return calls;
}

const page = () =>
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <MemoryRouter>
        <MeetingContacts m={{ id: 3 } as MeetingPage} feedback={feedback} />
      </MemoryRouter>
    </QueryClientProvider>,
  );

describe("Cités dans cette réunion", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("les contacts cités, la phrase, et la réunion rattachée en un clic", async () => {
    const calls = stub(["contacto"]);
    page();
    const card = await screen.findByRole("region", {
      name: "Cités dans cette réunion",
    });
    expect(
      within(card).getByRole("link", { name: "Hélène MARCHAL" }),
    ).toHaveAttribute("href", "/contacts/7");
    expect(
      within(card).getByText("« Hélène Marchal attend notre visite. »"),
    ).toBeInTheDocument();
    expect(within(card).getAllByText("Sur sa fiche")).toHaveLength(1);
    fireEvent.click(
      within(card).getByRole("button", { name: "Rattacher à sa fiche" }),
    );
    await waitFor(() =>
      expect(within(card).getAllByText("Sur sa fiche")).toHaveLength(2),
    );
    expect(
      calls.some(
        (c) =>
          c.method === "POST" &&
          c.url.endsWith("/my/meetings/3/contacts/7/attach"),
      ),
    ).toBe(true);
  });

  it("sans la lentille Contacts, rien n'est demandé ni montré", async () => {
    const calls = stub([]);
    page();
    await waitFor(() =>
      expect(calls.some((c) => c.url.endsWith("/me"))).toBe(true),
    );
    expect(screen.queryByRole("region")).toBeNull();
    expect(calls.some((c) => c.url.includes("/contacts"))).toBe(false);
  });
});
