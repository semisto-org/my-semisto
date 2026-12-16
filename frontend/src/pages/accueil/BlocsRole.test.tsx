import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, render, screen } from "@testing-library/react";
import { MemoryRouter } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient } from "../../app/App";
import { BlocsRole } from "./BlocsRole";

const BASE = { id: 7, name: "Camille Portail", first_name: "Camille", email: "camille@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" } };
const PORTAIL = { ...BASE, session_kind: "member_only", hubs: [], grants: [], espace_membre: true, active_member: false };
const ESPACE = {
  resources: [],
  several_hubs: false,
  sections: [
    {
      key: "upcoming",
      label: "À venir",
      count: "1",
      activities: [
        { id: 12, name: "Taille des fruitiers", type: null, status: { key: "confirmed", label: "Confirmée", color: "#2f855a" }, dates: "sam. 17 janv.", sessions: null, place: "Gembloux", confirmed: "14 inscrit·es", href: "/app/member/trainer/12" },
      ],
    },
    { key: "past", label: "Passées", count: "0", activities: [] },
  ],
};

function repondre(me: object, appels: string[] = []) {
  return vi.fn().mockImplementation((url: string) => {
    appels.push(String(url));
    if (String(url).endsWith("/me")) return Promise.resolve(new Response(JSON.stringify({ me }), { status: 200 }));
    if (String(url).endsWith("/my/trainer")) return Promise.resolve(new Response(JSON.stringify({ trainer_space: ESPACE }), { status: 200 }));
    return Promise.resolve(new Response("{}", { status: 404 }));
  });
}

function rendre() {
  return render(
    <QueryClientProvider client={makeQueryClient()}>
      <MemoryRouter>
        <BlocsRole />
      </MemoryRouter>
    </QueryClientProvider>,
  );
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("BlocsRole", () => {
  it("un formateur voit « Tu animes bientôt » avec ses prochaines activités", async () => {
    vi.stubGlobal("fetch", repondre({ ...PORTAIL, asbl_member: true, espace_formateur: true }));
    rendre();
    expect(await screen.findByRole("heading", { name: "Tu animes bientôt" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: /Taille des fruitiers/ })).toHaveAttribute("href", "/member/trainer/12");
    expect(screen.getByText("14 inscrit·es")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Mon espace formateur" })).toHaveAttribute("href", "/member/trainer");
    expect(screen.queryByRole("heading", { name: "Rejoins l'aventure" })).toBeNull();
  });

  it("une personne qui n'est pas membre de l'association est invitée à rejoindre l'aventure, sans appel à l'espace formateur", async () => {
    const appels: string[] = [];
    vi.stubGlobal("fetch", repondre({ ...PORTAIL, asbl_member: false, espace_formateur: false }, appels));
    rendre();
    expect(await screen.findByRole("heading", { name: "Rejoins l'aventure" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: /Deviens membre de l'association/ })).toHaveAttribute("href", "https://www.semisto.org/fr/contribuer");
    expect(screen.getByRole("link", { name: /Le catalogue de l'Academy/ })).toHaveAttribute("href", "https://www.semisto.org/fr/formations");
    expect(appels.some((u) => u.endsWith("/my/trainer"))).toBe(false);
  });

  it("un membre de l'association qui n'anime rien ne voit aucun bloc", async () => {
    const appels: string[] = [];
    vi.stubGlobal("fetch", repondre({ ...PORTAIL, asbl_member: true, espace_formateur: false }, appels));
    const { container } = rendre();
    await vi.waitFor(() => expect(appels.some((u) => u.endsWith("/me"))).toBe(true));
    await new Promise((r) => setTimeout(r, 20));
    expect(container).toBeEmptyDOMElement();
  });
});
