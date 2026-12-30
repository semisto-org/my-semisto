import { QueryClientProvider } from "@tanstack/react-query";
import { render, waitFor } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient } from "../app/App";
import { FacesProvider } from "../app/Faces";
import { Avatar, AvatarStack, FacesContext } from "../ui/Avatar";
import { faceIndex } from "./faces";

const faces = [
  { id: 1, name: "Léa Martin", display_name: "Léa", avatar_url: "/rails/active_storage/lea.png" },
  { id: 2, name: "Hugo Petit", display_name: "Hugo", avatar_url: "/rails/active_storage/hugo1.png" },
  { id: 3, name: "Hugo Grand", display_name: "Hugo", avatar_url: "/rails/active_storage/hugo2.png" },
  { id: 4, name: "Noa Blanc", display_name: "Noa", avatar_url: "/rails/active_storage/noa.png" },
  { id: 5, name: "Noa Noir", display_name: "Noa", avatar_url: null },
];

function withIt(ui: React.ReactNode) {
  const index = faceIndex(faces);
  const find = (name: string) => index.get(name.trim().toLocaleLowerCase("fr")) ?? undefined;
  return render(<FacesContext.Provider value={find}>{ui}</FacesContext.Provider>);
}

describe("visages du hub", () => {
  it("le prénom affiché comme le nom complet mènent à la photo", () => {
    const { container } = withIt(
      <>
        <Avatar name="Léa" />
        <Avatar name="Léa Martin" />
      </>,
    );
    const imgs = [...container.querySelectorAll("img")].map((i) => i.getAttribute("src"));
    expect(imgs).toEqual(["/rails/active_storage/lea.png", "/rails/active_storage/lea.png"]);
  });

  it("un prénom partagé par deux personnes garde les initiales, le nom complet trouve la bonne photo", () => {
    const { container } = withIt(
      <>
        <Avatar name="Hugo" />
        <Avatar name="Hugo Grand" />
      </>,
    );
    const imgs = [...container.querySelectorAll("img")].map((i) => i.getAttribute("src"));
    expect(imgs).toEqual(["/rails/active_storage/hugo2.png"]);
  });

  it("un prénom partagé reste ambigu même si une seule des deux personnes a une photo", () => {
    const { container } = withIt(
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
    const { container } = withIt(<AvatarStack names={["Léa", "Inconnu"]} />);
    expect(container.querySelectorAll("img")).toHaveLength(1);
  });

  it("un src explicite l'emporte, null compris", () => {
    const { container } = withIt(<Avatar name="Léa" src={null} />);
    expect(container.querySelector("img")).toBeNull();
  });

  it("sans fournisseur, personne n'a de photo", () => {
    const { container } = render(<Avatar name="Léa" />);
    expect(container.querySelector("img")).toBeNull();
  });

  afterEach(() => vi.unstubAllGlobals());

  it("le Shell d'équipe lit les visages du hub courant et les donne aux avatars", async () => {
    const calls: string[] = [];
    vi.stubGlobal(
      "fetch",
      vi.fn(async (url: string, init?: RequestInit) => {
        calls.push(`${url} ${new Headers(init?.headers).get("X-Hub-Id") ?? ""}`);
        const body = url.includes("/people/faces")
          ? { faces: faces }
          : { me: { id: 1, name: "Léa Martin", current_hub: { id: 7, name: "Hub" }, hubs: [], grants: [] } };
        return new Response(JSON.stringify(body), { status: 200, headers: { "Content-Type": "application/json" } });
      }),
    );
    const { container } = render(
      <QueryClientProvider client={makeQueryClient()}>
        <FacesProvider>
          <Avatar name="Léa" />
        </FacesProvider>
      </QueryClientProvider>,
    );
    await waitFor(() => expect(container.querySelector("img")?.getAttribute("src")).toBe("/rails/active_storage/lea.png"));
    expect(calls.some((a) => a.includes("/people/faces") && a.endsWith(" 7"))).toBe(true);
  });
});
