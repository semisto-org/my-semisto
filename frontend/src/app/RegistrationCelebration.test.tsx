import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { cleanup, render, screen } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it } from "vitest";
import type { NotifRow, ForYou } from "../api/myNotifications";
import { RegistrationCelebration } from "./RegistrationCelebration";

const row = (id: number, title: string, minutesAgo = 5): NotifRow => ({
  ids: [id], kind: "registration", sentence: "Nouvelle inscription :", complement: null, actors: [], actors_total: 0,
  title, recording_id: 900 + id, project: "Focus forêt comestible", hub_id: 1,
  created_at: new Date(Date.now() - minutesAgo * 60_000).toISOString(), count: 1,
});

function moveUp(fresh: NotifRow[], active = true) {
  const client = new QueryClient({ defaultOptions: { queries: { staleTime: Infinity, retry: false } } });
  const data: ForYou = { hubs: [{ id: 1, name: "Semisto Wallonie" }], is_yours: [], has_news: fresh };
  client.setQueryData(["my-notifications"], data);
  return render(
    <QueryClientProvider client={client}>
      <RegistrationCelebration userId={7} active={active} />
    </QueryClientProvider>,
  );
}

describe("FeteInscriptions", () => {
  beforeEach(() => window.localStorage.clear());
  afterEach(cleanup);

  it("fête une nouvelle inscription : pluie de fruits et annonce qui mène à la session", () => {
    moveUp([row(3, "Alice MARTIN")]);
    expect(screen.getByText("Nouvelle inscription")).toBeTruthy();
    expect(screen.getByText("Alice MARTIN · Focus forêt comestible")).toBeTruthy();
    expect(screen.getByRole("link", { name: "Voir" }).getAttribute("href")).toBe("/open/recording/903");
    expect(document.querySelector("[data-fruit-rain]")).toBeTruthy();
    expect(window.localStorage.getItem("semisto:inscriptions-fetees:7")).toBe("3");
  });

  it("une seule fête par inscription, sur cet appareil", () => {
    window.localStorage.setItem("semisto:inscriptions-fetees:7", "3");
    moveUp([row(3, "Alice MARTIN")]);
    expect(screen.queryByText("Nouvelle inscription")).toBeNull();
    expect(document.querySelector("[data-fruit-rain]")).toBeNull();
  });

  it("plusieurs inscriptions arrivées depuis : une annonce qui les compte", () => {
    window.localStorage.setItem("semisto:inscriptions-fetees:7", "3");
    moveUp([row(5, "Bob DURAND"), row(4, "Chloé PETIT"), row(3, "Alice MARTIN")]);
    expect(screen.getByText("2 nouvelles inscriptions")).toBeTruthy();
    expect(window.localStorage.getItem("semisto:inscriptions-fetees:7")).toBe("5");
  });

  it("première visite sur l'appareil : seules les inscriptions du jour sont fêtées", () => {
    moveUp([row(3, "Alice MARTIN", 60 * 30)]);
    expect(screen.queryByText("Nouvelle inscription")).toBeNull();
    expect(window.localStorage.getItem("semisto:inscriptions-fetees:7")).toBe("3");
  });

  it("hors équipe Academy : rien", () => {
    moveUp([row(3, "Alice MARTIN")], false);
    expect(screen.queryByText("Nouvelle inscription")).toBeNull();
  });
});
