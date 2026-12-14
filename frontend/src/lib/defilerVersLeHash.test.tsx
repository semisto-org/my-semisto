import { act, cleanup, render, waitFor } from "@testing-library/react";
import { useState } from "react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { useDefilerVersLeHash } from "./defilerVersLeHash";

let pretExterne: (v: boolean) => void = () => undefined;

function Page({ balise = "h2" }: { balise?: "h2" | "section" }) {
  const [pret, setPret] = useState(false);
  pretExterne = setPret;
  useDefilerVersLeHash(pret);
  const Cible = balise;
  return <div>{pret && <Cible id="cible">Réglages</Cible>}</div>;
}

function monter(entree: string, balise?: "h2" | "section") {
  const router = createMemoryRouter([{ path: "*", element: <Page balise={balise} /> }], { initialEntries: [entree] });
  render(<RouterProvider router={router} />);
  return router;
}

describe("useDefilerVersLeHash", () => {
  afterEach(() => {
    cleanup();
    vi.restoreAllMocks();
  });

  it("attend que l'élément existe, défile jusqu'à lui et donne le focus à un titre", () => {
    const defiler = vi.fn();
    window.HTMLElement.prototype.scrollIntoView = defiler;
    monter("/ici#cible");
    expect(defiler).not.toHaveBeenCalled();
    act(() => pretExterne(true));
    const titre = document.getElementById("cible")!;
    expect(defiler).toHaveBeenCalledTimes(1);
    expect(titre).toHaveAttribute("tabindex", "-1");
    expect(titre).toHaveFocus();
  });

  it("une seule fois par navigation : un nouveau rendu ne vole pas le focus", () => {
    const defiler = vi.fn();
    window.HTMLElement.prototype.scrollIntoView = defiler;
    monter("/ici#cible");
    act(() => pretExterne(true));
    const champ = document.createElement("input");
    document.body.appendChild(champ);
    champ.focus();
    act(() => pretExterne(false));
    act(() => pretExterne(true));
    expect(defiler).toHaveBeenCalledTimes(1);
    expect(champ).toHaveFocus();
    champ.remove();
  });

  it("un élément qui n'est pas un titre : défilement sans prise de focus", () => {
    const defiler = vi.fn();
    window.HTMLElement.prototype.scrollIntoView = defiler;
    monter("/ici#cible", "section");
    act(() => pretExterne(true));
    expect(defiler).toHaveBeenCalledTimes(1);
    expect(document.getElementById("cible")).not.toHaveFocus();
  });

  it("sans ancre, ou avec une ancre inconnue : rien ne bouge", () => {
    const defiler = vi.fn();
    window.HTMLElement.prototype.scrollIntoView = defiler;
    monter("/ici");
    act(() => pretExterne(true));
    cleanup();
    monter("/ici#absente");
    act(() => pretExterne(true));
    expect(defiler).not.toHaveBeenCalled();
  });

  it("un bloc qui arrive après la page (sa propre requête) : l'ancre le rejoint quand il paraît", async () => {
    const defiler = vi.fn();
    window.HTMLElement.prototype.scrollIntoView = defiler;
    monter("/ici#tardif");
    act(() => pretExterne(true));
    expect(defiler).not.toHaveBeenCalled();
    const bloc = document.createElement("section");
    bloc.id = "tardif";
    document.body.appendChild(bloc);
    await waitFor(() => expect(defiler).toHaveBeenCalledTimes(1));
    bloc.remove();
  });
});
