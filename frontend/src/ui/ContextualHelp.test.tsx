import { cleanup, fireEvent, render, screen } from "@testing-library/react";
import { afterEach, describe, expect, it } from "vitest";
import { ContextualHelp } from "./ContextualHelp";

afterEach(cleanup);

describe("AideContextuelle", () => {
  it("ouvre et ferme le texte d'aide, Échap rend le focus au bouton", () => {
    render(<ContextualHelp label="À propos des notes">Visible par les participants.</ContextualHelp>);
    const button = screen.getByRole("button", { name: "À propos des notes" });
    expect(button).toHaveAttribute("aria-expanded", "false");
    expect(screen.queryByTestId("aide-contextuelle-contenu")).not.toBeInTheDocument();

    fireEvent.click(button);
    expect(button).toHaveAttribute("aria-expanded", "true");
    expect(screen.getByTestId("aide-contextuelle-contenu")).toHaveTextContent("Visible par les participants.");

    fireEvent.keyDown(document, { key: "Escape" });
    expect(screen.queryByTestId("aide-contextuelle-contenu")).not.toBeInTheDocument();
    expect(document.activeElement).toBe(button);
  });

  it("un clic dehors ferme l'aide", () => {
    render(
      <div>
        <button type="button">Ailleurs</button>
        <ContextualHelp>Texte d'aide</ContextualHelp>
      </div>,
    );
    fireEvent.click(screen.getByRole("button", { name: "Aide" }));
    expect(screen.getByTestId("aide-contextuelle-contenu")).toBeInTheDocument();
    fireEvent.mouseDown(screen.getByRole("button", { name: "Ailleurs" }));
    expect(screen.queryByTestId("aide-contextuelle-contenu")).not.toBeInTheDocument();
  });
});
