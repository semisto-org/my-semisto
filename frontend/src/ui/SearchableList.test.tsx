import { cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { useState } from "react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { SearchableList } from "./SearchableList";

const OPTIONS = [
  { valeur: "", libelle: "Personne" },
  { valeur: "1", libelle: "Léa Martin" },
  { valeur: "2", libelle: "Tom Exemple" },
];

function Form({ onSubmit }: { onSubmit: () => void }) {
  const [v, setV] = useState("1");
  return (
    <form
      onSubmit={(e) => {
        e.preventDefault();
        onSubmit();
      }}
    >
      <SearchableList etiquette="Porteur" options={OPTIONS} valeur={v} onChoose={setV} />
    </form>
  );
}

afterEach(cleanup);

describe("ListeCherchable", () => {
  it("an open list owns Enter, even with no result: the form is not submitted", () => {
    const submit = vi.fn();
    render(<Form onSubmit={submit} />);
    const field = screen.getByRole("combobox", { name: "Porteur" });
    fireEvent.change(field, { target: { value: "zzz" } });
    expect(screen.getByText("Aucun résultat")).toBeInTheDocument();
    const event = fireEvent.keyDown(field, { key: "Enter" });
    expect(event).toBe(false);
    expect(submit).not.toHaveBeenCalled();
  });

  it("Escape closes the list and gives back the chosen label, selected", async () => {
    render(<Form onSubmit={() => undefined} />);
    const field = screen.getByRole<HTMLInputElement>("combobox", { name: "Porteur" });
    field.focus();
    fireEvent.change(field, { target: { value: "To" } });
    fireEvent.keyDown(field, { key: "Escape" });
    expect(field).toHaveAttribute("aria-expanded", "false");
    expect(field).toHaveValue("Léa Martin");
    await waitFor(() => expect([field.selectionStart, field.selectionEnd]).toEqual([0, "Léa Martin".length]));
  });

  it("montre les titres de groupe et ne les rend pas sélectionnables", () => {
    const options = [
      { valeur: "", libelle: "Toutes" },
      { valeur: "1", libelle: "Prochaine", groupe: "À venir" },
      { valeur: "2", libelle: "Ancienne", groupe: "Passées" },
    ];
    function WithGroups() {
      const [v, setV] = useState("");
      return <SearchableList etiquette="Session" options={options} valeur={v} onChoose={setV} />;
    }
    render(<WithGroups />);
    fireEvent.click(screen.getByRole("combobox", { name: "Session" }));
    expect(screen.getByRole("group", { name: "À venir" })).toBeInTheDocument();
    expect(screen.getByRole("group", { name: "Passées" })).toBeInTheDocument();
    expect(screen.getByRole("option", { name: "Prochaine" })).toBeInTheDocument();
    expect(screen.queryByRole("option", { name: "À venir" })).toBeNull();
  });
});
