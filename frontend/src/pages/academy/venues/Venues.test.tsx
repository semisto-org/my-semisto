import { QueryClientProvider } from "@tanstack/react-query";
import { act, cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { OpenSession, Venue, VenueCard } from "../../../api/academyVenues";
import { makeQueryClient, routes } from "../../../app/App";
import { answerEmptyTableOfContents } from "../../../test/emptyTableOfContents";

const card = (id: number, name: string, more: Partial<VenueCard> = {}): VenueCard => ({
  id, name, kind: "tiers-lieu", address: "Rue des Tilleuls 1, 5530 Yvoir", town: "Yvoir", point: null, capacity: null, pricing: "", cover_url: null,
  photos_count: 0, upcoming_count: 0, past_count: 0, next_session: null,
  has_room: null, has_forest_garden: null, has_accommodation: null, has_kitchen: null, has_public_transport: null,
  room_details: "", forest_garden_details: "", accommodation_details: "", kitchen_details: "", public_transport_details: "", ...more,
});
const complete = { capacity: 20, has_room: true, has_forest_garden: true, has_accommodation: false };
const VENUES = [
  card(1, "Le Verger", { ...complete, pricing: "Salle : 140 €", photos_count: 1 }),
  card(2, "La Grange", { ...complete, has_forest_garden: false }),
  card(3, "Le Moulin"),
  card(4, "La Source", complete),
  card(5, "Le Pré", { ...complete, capacity: 10 }),
];
const session = (id: number, name: string, more: Partial<OpenSession> = {}): OpenSession => ({
  id, name, starts_on: "2027-03-13", ends_on: "2027-03-13", url: `/app/academy/sessions/${id}`, people: 12, needs_accommodation: false, venue_id: null, ...more,
});
const SESSIONS = [session(70, "Taille des fruitiers"), session(71, "Greffe", { venue_id: 4 })];
const sheet = (c: VenueCard): Venue => ({
  ...c, country: "", website_url: "", day_notes_html: "", booking_contact: "", old_photo_urls: [], compatible_type_ids: [], history: [],
  photos: c.photos_count ? [{ id: 9, caption: "La salle du fond", thumb_url: "/t.jpg", url: "/p.jpg" }] : [],
});

type Call = { url: string; method: string; body: unknown };

const screenWidth = (wide: boolean) => vi.stubGlobal("matchMedia", (media: string) => ({ matches: wide, media, addEventListener() {}, removeEventListener() {} }));

function stub({ grants = ["academio"], sessions = SESSIONS, refuse = false, wide = true } = {}) {
  const calls: Call[] = [];
  screenWidth(wide);
  vi.stubGlobal("fetch", vi.fn().mockImplementation((url: string, init?: RequestInit) => {
    const method = init?.method ?? "GET";
    calls.push({ url, method, body: init?.body ? JSON.parse(String(init.body)) : undefined });
    const ok = (body: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(body), { status }));
    if (url.endsWith("/me")) return ok({ me: { id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }], grants } });
    const summary = answerEmptyTableOfContents(url);
    if (summary) return summary;
    const tabs = { onglets: [], sous_onglets: [] };
    if (method !== "GET" && refuse) return ok({ error: { code: "unprocessable", messages: ["Name est déjà pris"] } }, 422);
    if (/\/academio\/locations(\/\d+)?$/.test(url)) return ok({ location: { id: 1 } });
    if (/\/projects\/\d+\/training$/.test(url)) return ok({ training: {} });
    if (url.endsWith("/directory/venues/new")) return ok({ academy_venues: { types: [{ id: 5, name: "Focus", color: "#b01a19" }] } });
    const one = url.match(/\/directory\/venues\/(\d+)$/);
    if (one) return ok({ academy_venues: { ...tabs, venue: sheet(VENUES.find((v) => v.id === Number(one[1]))!), types: [{ id: 5, name: "Focus", color: "#b01a19" }], sessions, attached_sessions: 0 } });
    if (url.endsWith("/directory/venues")) return ok({ academy_venues: { ...tabs, venues: VENUES, sessions, locating: false } });
    return ok({ error: { code: "not_found" } }, 404);
  }));
  return calls;
}

function open(path: string) {
  const router = createMemoryRouter(routes, { initialEntries: [`/academy/directory/venues${path}`] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}
const writes = (calls: Call[]) => calls.filter((c) => c.method !== "GET").map(({ url, method, body }) => ({ url: url.replace(/^.*\/api\/v1/, ""), method, body }));

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Academy venues: the list", () => {
  it("sorts the venues by what one looks for, and an unknown fact is never a no", async () => {
    stub();
    const router = open("");
    const group = async (name: RegExp) => within(await screen.findByRole("region", { name }));
    expect((await group(/^Conviennent/)).getByText("Le Verger")).toBeTruthy();
    expect((await group(/^À vérifier/)).getAllByText("Le Moulin")[0]).toBeTruthy();
    const unfit = await group(/^Ne conviennent pas/);
    expect(unfit.getByText("La Grange")).toBeTruthy();
    expect(unfit.getByText("Le Pré")).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "Jardin-forêt" }));
    await waitFor(async () => expect((await group(/^Conviennent/)).getByText("La Grange")).toBeTruthy());
    expect(new URLSearchParams(router.state.location.search).get("needs")).toBe("room");
  });

  it("a session without a venue brings its own number of people", async () => {
    stub();
    const router = open("");
    fireEvent.click(await screen.findByRole("button", { name: /Taille des fruitiers/ }));
    await waitFor(() => expect(router.state.location.search).toContain("session=70"));
    expect(screen.getByLabelText<HTMLInputElement>("Participant·es").value).toBe("12");
  });

  it("compares three venues at most", async () => {
    stub();
    open("?compare=1,2,4,5");
    expect(await screen.findByText("3 lieux à comparer")).toBeTruthy();
    cleanup();
    open("/compare?compare=1,3");
    expect(await screen.findByRole("heading", { level: 1, name: "Comparer 2 lieux" })).toBeTruthy();
    expect(screen.getAllByRole("link", { name: /À compléter/ }).length).toBeGreaterThan(3);
  });

  it("on a phone, the list is one tap away from the map", async () => {
    stub({ wide: false });
    open("");
    fireEvent.click(await screen.findByRole("button", { name: "Liste" }));
    expect(within(await screen.findByRole("region", { name: /^Conviennent/ })).getByText("Le Verger")).toBeTruthy();
  });

  it("is closed without access to Academy", async () => {
    const calls = stub({ grants: [] });
    open("");
    await screen.findByText("Accès réservé");
    expect(calls.some((c) => c.url.includes("/directory/venues"))).toBe(false);
  });
});

describe("Academy venues: choosing one", () => {
  it("writes the venue on the session, and « Annuler » puts back what was there", async () => {
    const calls = stub();
    open("/1");
    fireEvent.click(await screen.findByRole("button", { name: "Choisir ce lieu" }));
    fireEvent.click(screen.getByRole("button", { name: /^Greffe/ }));
    expect(await screen.findByText("Le Verger : lieu de « Greffe ».")).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(writes(calls)).toEqual([
      { url: "/projects/71/training", method: "PATCH", body: { training_location_id: 1 } },
      { url: "/projects/71/training", method: "PATCH", body: { training_location_id: 4 } },
    ]));
  });

  it("a new activity opens its form with the venue", async () => {
    stub();
    const router = open("/1");
    fireEvent.click(await screen.findByRole("button", { name: "Choisir ce lieu" }));
    fireEvent.click(screen.getByRole("button", { name: "Une nouvelle activité" }));
    await waitFor(() => expect(router.state.location.pathname + router.state.location.search).toBe("/academy/sessions/new?venue=1"));
  });

  it("many sessions: the list can be searched, without accents", async () => {
    stub({ sessions: [...SESSIONS, ...[1, 2, 3, 4, 5].map((n) => session(80 + n, `Été ${n}`))] });
    open("/1");
    fireEvent.click(await screen.findByRole("button", { name: "Choisir ce lieu" }));
    fireEvent.change(screen.getByRole("searchbox", { name: "Chercher une session" }), { target: { value: "ete 3" } });
    expect(screen.getByRole("button", { name: /^Été 3/ })).toBeTruthy();
    expect(screen.queryByRole("button", { name: /^Greffe/ })).toBeNull();
  });

  it("says when it was not saved", async () => {
    stub({ refuse: true });
    open("/1?session=70");
    fireEvent.click(await screen.findByRole("button", { name: "Choisir ce lieu" }));
    expect(await screen.findByText("Le lieu n'a pas été enregistré. Réessaie.")).toBeTruthy();
  });
});

describe("Academy venues: the form", () => {
  it("saves the facts and the captions, then shows the sheet", async () => {
    const calls = stub();
    const router = open("/1/edit");
    fireEvent.change(await screen.findByLabelText("Places assises en salle"), { target: { value: "24" } });
    fireEvent.change(screen.getByLabelText("Légende"), { target: { value: "La salle, côté jardin" } });
    fireEvent.click(within(screen.getByRole("group", { name: "Cuisine équipée" })).getByText("Oui"));
    await act(async () => fireEvent.submit(screen.getByRole("form", { name: "Modifier le lieu" })));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/directory/venues/1"));
    const [write] = writes(calls);
    expect(write).toMatchObject({ url: "/academio/locations/1", method: "PATCH", body: { capacity: 24, has_kitchen: true, has_public_transport: null, photos: [{ id: 9, caption: "La salle, côté jardin" }] } });
    expect(await screen.findByRole("heading", { level: 1, name: "Le Verger" })).toBeTruthy();
  });

  it("a name is required, and a refusal keeps what was typed", async () => {
    const calls = stub({ refuse: true });
    open("/new");
    const form = await screen.findByRole("form", { name: "Nouveau lieu" });
    await act(async () => fireEvent.submit(form));
    expect(writes(calls)).toEqual([]);
    fireEvent.change(screen.getByLabelText(/^Nom/), { target: { value: "La Ferme" } });
    await act(async () => fireEvent.submit(form));
    expect(await screen.findByText("Name est déjà pris")).toBeTruthy();
    expect(screen.getByLabelText<HTMLInputElement>(/^Nom/).value).toBe("La Ferme");
  });
});

it("the addresses kept from « Réglages » lead to the same venue", async () => {
  stub();
  const router = createMemoryRouter(routes, { initialEntries: ["/academy/settings/venues/1"] });
  render(<QueryClientProvider client={makeQueryClient()}><RouterProvider router={router} /></QueryClientProvider>);
  expect(await screen.findByRole("heading", { level: 1, name: "Le Verger" })).toBeTruthy();
  expect(router.state.location.pathname).toBe("/academy/directory/venues/1");
});
