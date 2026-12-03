import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { ChoixCherche } from "./ChoixCherche";

const chercher = () => Promise.resolve([{ libelle: null, options: [{ cle: "1", libelle: "Ferme Exemple" }] }]);

function place(top: number, hauteur: number) {
  vi.spyOn(HTMLElement.prototype, "getBoundingClientRect").mockReturnValue({ top, bottom: top + 44, left: 0, right: 200, width: 200, height: 44, x: 0, y: top, toJSON: () => ({}) } as DOMRect);
  Object.defineProperty(window, "innerHeight", { configurable: true, value: hauteur });
}

describe("ChoixCherche, la liste tient dans la fenêtre", () => {
  afterEach(() => vi.restoreAllMocks());

  it("assez de place dessous : la liste s'ouvre dessous, bornée à la fenêtre", async () => {
    place(100, 700);
    render(<ChoixCherche valeur="" libelle={null} chercher={chercher} onChoisir={() => {}} etiquette="Client" />);
    fireEvent.click(screen.getByRole("combobox", { name: "Client" }));
    const liste = await screen.findByRole("listbox", { name: "Client" });
    await waitFor(() => expect(liste.dataset.sens).toBe("bas"));
    expect(liste.style.maxHeight).toBe("288px");
  });

  it("au bas de la fenêtre (dernière rangée) : elle s'ouvre au-dessus du champ", async () => {
    place(600, 700);
    render(<ChoixCherche valeur="" libelle={null} chercher={chercher} onChoisir={() => {}} etiquette="Client" />);
    fireEvent.click(screen.getByRole("combobox", { name: "Client" }));
    const liste = await screen.findByRole("listbox", { name: "Client" });
    await waitFor(() => expect(liste.dataset.sens).toBe("haut"));
    expect(liste.className).toContain("bottom-full");
    expect(liste.style.maxHeight).toBe("288px");
  });
});
