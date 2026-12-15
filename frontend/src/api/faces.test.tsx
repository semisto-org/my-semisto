import { render } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { Avatar, AvatarStack, VisagesContext } from "../ui/Avatar";
import { indexDesVisages } from "./faces";

const visages = [
  { id: 1, name: "Léa Martin", display_name: "Léa", avatar_url: "/rails/active_storage/lea.png" },
  { id: 2, name: "Hugo Petit", display_name: "Hugo", avatar_url: "/rails/active_storage/hugo1.png" },
  { id: 3, name: "Hugo Grand", display_name: "Hugo", avatar_url: "/rails/active_storage/hugo2.png" },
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
});
