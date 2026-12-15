import { QueryClientProvider } from "@tanstack/react-query";
import { render, waitFor } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient } from "../app/App";
import { VisagesProvider } from "../app/Visages";
import { Avatar, AvatarStack, VisagesContext } from "../ui/Avatar";
import { indexDesVisages } from "./faces";

const visages = [
  { id: 1, name: "Léa Martin", display_name: "Léa", avatar_url: "/rails/active_storage/lea.png" },
  { id: 2, name: "Hugo Petit", display_name: "Hugo", avatar_url: "/rails/active_storage/hugo1.png" },
  { id: 3, name: "Hugo Grand", display_name: "Hugo", avatar_url: "/rails/active_storage/hugo2.png" },
  { id: 4, name: "Noa Blanc", display_name: "Noa", avatar_url: "/rails/active_storage/noa.png" },
  { id: 5, name: "Noa Noir", display_name: "Noa", avatar_url: null },
];

function avec(ui: React.ReactNode) {
  const index = indexDesVisages(visages);
  const trouver = (nom: string) => index.get(nom.trim().toLocaleLowerCase("fr")) ?? undefined;
  return render(<VisagesContext.Provider value={trouver}>{ui}</VisagesContext.Provider>);
}

describe("visages du hub", () => {
  it("le prénom affiché comme le nom complet mènent à la photo", () => {
    const { container } = avec(
      <>
        <Avatar name="Léa" />
        <Avatar name="Léa Martin" />
      </>,
    );
    const imgs = [...container.querySelectorAll("img")].map((i) => i.getAttribute("src"));
    expect(imgs).toEqual(["/rails/active_storage/lea.png", "/rails/active_storage/lea.png"]);
  });

  it("un prénom partagé par deux personnes garde les initiales, le nom complet trouve la bonne photo", () => {
    const { container } = avec(
      <>
        <Avatar name="Hugo" />
        <Avatar name="Hugo Grand" />
      </>,
    );
    const imgs = [...container.querySelectorAll("img")].map((i) => i.getAttribute("src"));
    expect(imgs).toEqual(["/rails/active_storage/hugo2.png"]);
  });

  it("un prénom partagé reste ambigu même si une seule des deux personnes a une photo", () => {
    const { container } = avec(
      <>
        <Avatar name="Noa" />
        <Avatar name="Noa Noir" />
        <Avatar name="Noa Blanc" />
      </>,
    );
    const imgs = [...container.querySelectorAll("img")].map((i) => i.getAttribute("src"));
    expect(imgs).toEqual(["/rails/active_storage/noa.png"]);
  });

  it("la pile d'avatars de l'agenda montre les photos", () => {
    const { container } = avec(<AvatarStack names={["Léa", "Inconnu"]} />);
    expect(container.querySelectorAll("img")).toHaveLength(1);
  });

  it("un src explicite l'emporte, null compris", () => {
    const { container } = avec(<Avatar name="Léa" src={null} />);
    expect(container.querySelector("img")).toBeNull();
  });

  it("sans fournisseur, personne n'a de photo", () => {
    const { container } = render(<Avatar name="Léa" />);
    expect(container.querySelector("img")).toBeNull();
  });

  afterEach(() => vi.unstubAllGlobals());

  it("le Shell d'équipe lit les visages du hub courant et les donne aux avatars", async () => {
    const appels: string[] = [];
    vi.stubGlobal(
      "fetch",
      vi.fn(async (url: string, init?: RequestInit) => {
        appels.push(`${url} ${new Headers(init?.headers).get("X-Hub-Id") ?? ""}`);
        const corps = url.includes("/people/faces")
          ? { faces: visages }
          : { me: { id: 1, name: "Léa Martin", current_hub: { id: 7, name: "Hub" }, hubs: [], grants: [] } };
        return new Response(JSON.stringify(corps), { status: 200, headers: { "Content-Type": "application/json" } });
      }),
    );
    const { container } = render(
      <QueryClientProvider client={makeQueryClient()}>
        <VisagesProvider>
          <Avatar name="Léa" />
        </VisagesProvider>
      </QueryClientProvider>,
    );
    await waitFor(() => expect(container.querySelector("img")?.getAttribute("src")).toBe("/rails/active_storage/lea.png"));
    expect(appels.some((a) => a.includes("/people/faces") && a.endsWith(" 7"))).toBe(true);
  });
});
