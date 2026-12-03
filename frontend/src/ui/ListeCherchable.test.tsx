import { cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { useState } from "react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { ListeCherchable } from "./ListeCherchable";

const OPTIONS = [
  { valeur: "", libelle: "Personne" },
  { valeur: "1", libelle: "Léa Martin" },
  { valeur: "2", libelle: "Tom Exemple" },
];

function Formulaire({ onSubmit }: { onSubmit: () => void }) {
  const [v, setV] = useState("1");
  return (
    <form
      onSubmit={(e) => {
        e.preventDefault();
        onSubmit();
      }}
    >
      <ListeCherchable etiquette="Porteur" options={OPTIONS} valeur={v} onChoisir={setV} />
    </form>
  );
}

afterEach(cleanup);

describe("ListeCherchable", () => {
  it("an open list owns Enter, even with no result: the form is not submitted", () => {
    const submit = vi.fn();
    render(<Formulaire onSubmit={submit} />);
    const champ = screen.getByRole("combobox", { name: "Porteur" });
    fireEvent.change(champ, { target: { value: "zzz" } });
    expect(screen.getByText("Aucun résultat")).toBeInTheDocument();
    const evenement = fireEvent.keyDown(champ, { key: "Enter" });
    expect(evenement).toBe(false);
    expect(submit).not.toHaveBeenCalled();
  });

  it("Escape closes the list and gives back the chosen label, selected", async () => {
    render(<Formulaire onSubmit={() => undefined} />);
    const champ = screen.getByRole<HTMLInputElement>("combobox", { name: "Porteur" });
    champ.focus();
    fireEvent.change(champ, { target: { value: "To" } });
    fireEvent.keyDown(champ, { key: "Escape" });
    expect(champ).toHaveAttribute("aria-expanded", "false");
    expect(champ).toHaveValue("Léa Martin");
    await waitFor(() => expect([champ.selectionStart, champ.selectionEnd]).toEqual([0, "Léa Martin".length]));
  });
});
