import { act, cleanup, render, screen } from "@testing-library/react";
import { useEffect, useRef, useState } from "react";
import { afterEach, describe, expect, it } from "vitest";
import { SideDrawer } from "./Drawer";

// Le tiroir rend le focus une frame après sa fermeture. Si un autre tiroir
// s'est ouvert entre-temps (la pièce se remonte, ou on passe d'une pièce à
// l'autre), cette frame en retard ne doit pas lui reprendre le focus : c'est ce
// qui faisait échouer « Gouvernance › supprimer un mandat » sous la charge de la
// CI (le focus restait sur le lien « Modifier » de la rangée, pas sur le titre
// du tiroir ouvert).

function RecordItem({ name: name }: { name: string }) {
  const title = useRef<HTMLHeadingElement>(null);
  useEffect(() => title.current?.focus(), []);
  return (
    <h2 id={`t-${name}`} ref={title} tabIndex={-1}>
      {name}
    </h2>
  );
}

function Screen() {
  const [key, setKey] = useState(1);
  return (
    <main>
      <h1 tabIndex={-1}>Gouvernance</h1>
      <table>
        <tbody>
          <tr aria-current="true">
            <td>
              <a href="#1" data-opens-drawer="">
                Modifier
              </a>
            </td>
          </tr>
        </tbody>
      </table>
      <button type="button" onClick={() => setKey((c) => c + 1)}>
        Remonter
      </button>
      <SideDrawer key={key} titleId={`t-${key}`} onClose={() => {}}>
        <RecordItem name={`Pièce ${key}`} />
      </SideDrawer>
    </main>
  );
}

afterEach(cleanup);

describe("Tiroir", () => {
  it("une frame de retour en retard ne reprend pas le focus au tiroir qui s'est rouvert", async () => {
    const frames: FrameRequestCallback[] = [];
    const native = window.requestAnimationFrame;
    window.requestAnimationFrame = (cb) => frames.push(cb);
    try {
      render(<Screen />);
      expect(screen.getByRole("heading", { name: "Pièce 1" })).toHaveFocus();
      // Le tiroir se remonte : l'ancien demande sa frame de retour, le nouveau
      // pose le focus sur son titre avant qu'elle ne passe.
      act(() => screen.getByRole("button", { name: "Remonter", hidden: true }).click());
      expect(screen.getByRole("heading", { name: "Pièce 2", hidden: true })).toHaveFocus();
      await act(async () => frames.splice(0).forEach((cb) => cb(performance.now())));
      expect(screen.getByRole("heading", { name: "Pièce 2", hidden: true })).toHaveFocus();
    } finally {
      window.requestAnimationFrame = native;
    }
  });
});
