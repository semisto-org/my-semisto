import { act, cleanup, render, screen } from "@testing-library/react";
import { useEffect, useRef, useState } from "react";
import { afterEach, describe, expect, it } from "vitest";
import { Tiroir } from "./Tiroir";

// Le tiroir rend le focus une frame après sa fermeture. Si un autre tiroir
// s'est ouvert entre-temps (la pièce se remonte, ou on passe d'une pièce à
// l'autre), cette frame en retard ne doit pas lui reprendre le focus : c'est ce
// qui faisait échouer « Gouvernance › supprimer un mandat » sous la charge de la
// CI (le focus restait sur le lien « Modifier » de la rangée, pas sur le titre
// du tiroir ouvert).

function Piece({ nom }: { nom: string }) {
  const titre = useRef<HTMLHeadingElement>(null);
  useEffect(() => titre.current?.focus(), []);
  return (
    <h2 id={`t-${nom}`} ref={titre} tabIndex={-1}>
      {nom}
    </h2>
  );
}

function Ecran() {
  const [cle, setCle] = useState(1);
  return (
    <main>
      <h1 tabIndex={-1}>Gouvernance</h1>
      <table>
        <tbody>
          <tr aria-current="true">
            <td>
              <a href="#1" data-ouvre-tiroir="">
                Modifier
              </a>
            </td>
          </tr>
        </tbody>
      </table>
      <button type="button" onClick={() => setCle((c) => c + 1)}>
        Remonter
      </button>
      <Tiroir key={cle} titreId={`t-${cle}`} onFermer={() => {}}>
        <Piece nom={`Pièce ${cle}`} />
      </Tiroir>
    </main>
  );
}

afterEach(cleanup);

describe("Tiroir", () => {
  it("une frame de retour en retard ne reprend pas le focus au tiroir qui s'est rouvert", async () => {
    const frames: FrameRequestCallback[] = [];
    const natif = window.requestAnimationFrame;
    window.requestAnimationFrame = (cb) => frames.push(cb);
    try {
      render(<Ecran />);
      expect(screen.getByRole("heading", { name: "Pièce 1" })).toHaveFocus();
      // Le tiroir se remonte : l'ancien demande sa frame de retour, le nouveau
      // pose le focus sur son titre avant qu'elle ne passe.
      act(() => screen.getByRole("button", { name: "Remonter", hidden: true }).click());
      expect(screen.getByRole("heading", { name: "Pièce 2", hidden: true })).toHaveFocus();
      await act(async () => frames.splice(0).forEach((cb) => cb(performance.now())));
      expect(screen.getByRole("heading", { name: "Pièce 2", hidden: true })).toHaveFocus();
    } finally {
      window.requestAnimationFrame = natif;
    }
  });
});
