import { act, cleanup, render, waitFor } from "@testing-library/react";
import { useState } from "react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { useScrollToHash } from "./scrollToHash";

let externalReady: (v: boolean) => void = () => undefined;

function Page({ tag = "h2" }: { tag?: "h2" | "section" }) {
  const [ready, setReady] = useState(false);
  externalReady = setReady;
  useScrollToHash(ready);
  const Target = tag;
  return <div>{ready && <Target id="cible">Réglages</Target>}</div>;
}

function moveUp(entry: string, tag?: "h2" | "section") {
  const router = createMemoryRouter([{ path: "*", element: <Page tag={tag} /> }], { initialEntries: [entry] });
  render(<RouterProvider router={router} />);
  return router;
}

describe("useDefilerVersLeHash", () => {
  afterEach(() => {
    cleanup();
    vi.restoreAllMocks();
  });

  it("attend que l'élément existe, défile jusqu'à lui et donne le focus à un titre", () => {
    const scroll = vi.fn();
    window.HTMLElement.prototype.scrollIntoView = scroll;
    moveUp("/ici#cible");
    expect(scroll).not.toHaveBeenCalled();
    act(() => externalReady(true));
    const title = document.getElementById("cible")!;
    expect(scroll).toHaveBeenCalledTimes(1);
    expect(title).toHaveAttribute("tabindex", "-1");
    expect(title).toHaveFocus();
  });

  it("une seule fois par navigation : un nouveau rendu ne vole pas le focus", () => {
    const scroll = vi.fn();
    window.HTMLElement.prototype.scrollIntoView = scroll;
    moveUp("/ici#cible");
    act(() => externalReady(true));
    const field = document.createElement("input");
    document.body.appendChild(field);
    field.focus();
    act(() => externalReady(false));
    act(() => externalReady(true));
    expect(scroll).toHaveBeenCalledTimes(1);
    expect(field).toHaveFocus();
    field.remove();
  });

  it("un élément qui n'est pas un titre : défilement sans prise de focus", () => {
    const scroll = vi.fn();
    window.HTMLElement.prototype.scrollIntoView = scroll;
    moveUp("/ici#cible", "section");
    act(() => externalReady(true));
    expect(scroll).toHaveBeenCalledTimes(1);
    expect(document.getElementById("cible")).not.toHaveFocus();
  });

  it("sans ancre, ou avec une ancre inconnue : rien ne bouge", () => {
    const scroll = vi.fn();
    window.HTMLElement.prototype.scrollIntoView = scroll;
    moveUp("/ici");
    act(() => externalReady(true));
    cleanup();
    moveUp("/ici#absente");
    act(() => externalReady(true));
    expect(scroll).not.toHaveBeenCalled();
  });

  it("un bloc qui arrive après la page (sa propre requête) : l'ancre le rejoint quand il paraît", async () => {
    const scroll = vi.fn();
    window.HTMLElement.prototype.scrollIntoView = scroll;
    moveUp("/ici#tardif");
    act(() => externalReady(true));
    expect(scroll).not.toHaveBeenCalled();
    const block = document.createElement("section");
    block.id = "tardif";
    document.body.appendChild(block);
    await waitFor(() => expect(scroll).toHaveBeenCalledTimes(1));
    block.remove();
  });
});
