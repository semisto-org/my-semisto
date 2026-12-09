import { act, cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { createRef } from "react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { ApiError } from "../../api/client";
import { EditeurRiche, type EditeurHandle } from "./EditeurRiche";
import { assainir, corpsVide } from "./riche";

// Les fichiers joints du texte riche : les pièces déjà jointes se gardent (et se
// retirent), un fichier neuf part par l'envoi direct et rejoint le texte sous
// `signed-id`, sans jamais de parure de l'éditeur dans le HTML envoyé.

afterEach(cleanup);

const SGID = `<action-text-attachment sgid="BAh7sgid" content-type="image/png" filename="plan.png" filesize="2048" url="/rails/active_storage/blobs/redirect/abc/plan.png"></action-text-attachment>`;

function monter(initial: string, televerser?: (f: File) => Promise<string>) {
  const ref = createRef<EditeurHandle>();
  const onChange = vi.fn();
  render(<EditeurRiche ref={ref} id="e" label="Message" initial={initial} onChange={onChange} televerser={televerser} />);
  return { ref, onChange };
}

describe("riche.ts : les pièces jointes traversent l'assainissement", () => {
  it("garde une pièce par sgid ou signed-id, sans content ni adresse douteuse", () => {
    const html = assainir(
      `<p>Voici</p>${SGID}<action-text-attachment signed-id="neuf" filename="a.txt" content="&lt;script&gt;" url="javascript:alert(1)"></action-text-attachment><action-text-attachment content-type="x"></action-text-attachment>`,
    );
    const doc = new DOMParser().parseFromString(html, "text/html");
    const pieces = [...doc.querySelectorAll("action-text-attachment")];
    expect(pieces).toHaveLength(2);
    expect(pieces[0]!.getAttribute("url")).toBe("/rails/active_storage/blobs/redirect/abc/plan.png");
    expect(pieces[1]!.getAttribute("signed-id")).toBe("neuf");
    expect(pieces[1]!.hasAttribute("content")).toBe(false);
    expect(pieces[1]!.hasAttribute("url")).toBe(false);
  });

  it("un corps qui ne porte qu'un fichier n'est pas vide", () => {
    expect(corpsVide("<p><br></p>")).toBe(true);
    expect(corpsVide(SGID)).toBe(false);
  });
});

describe("EditeurRiche : fichiers joints", () => {
  it("montre le fichier déjà joint, le renvoie tel quel, et le retire", () => {
    const { ref, onChange } = monter(`<p>Voici</p>${SGID}`);
    expect(screen.getByText("plan.png (2 Ko)")).toBeInTheDocument();
    // Le HTML envoyé n'a aucune parure.
    const envoye = ref.current!.html();
    expect(envoye).toContain(`sgid="BAh7sgid"`);
    expect(envoye).not.toContain("contenteditable");
    expect(envoye).not.toContain("data-retirer");
    expect(envoye).not.toContain("Retirer");

    const retirer = screen.getByRole("button", { name: "Retirer le fichier plan.png" });
    fireEvent.click(retirer);
    expect(screen.queryByText("plan.png (2 Ko)")).not.toBeInTheDocument();
    expect(ref.current!.html()).not.toContain("action-text-attachment");
    expect(onChange).toHaveBeenCalled();
    expect(screen.getByRole("status")).toHaveTextContent("Fichier retiré : plan.png.");
    expect(screen.getByRole("textbox")).toHaveFocus();
  });

  it("sans televerser, pas de bouton « Joindre un fichier »", () => {
    monter("<p>x</p>");
    expect(screen.queryByRole("button", { name: "Joindre un fichier" })).not.toBeInTheDocument();
  });

  it("joint un fichier neuf : envoi direct, puis la pièce porte son signed-id", async () => {
    const televerser = vi.fn().mockResolvedValue("signe-123");
    const { ref } = monter("<p>Texte</p>", televerser);
    const entree = screen.getByTestId("joindre-fichier") as HTMLInputElement;
    const fichier = new File(["abc"], "carte.txt", { type: "text/plain" });
    await act(async () => {
      fireEvent.change(entree, { target: { files: [fichier] } });
    });
    await waitFor(() => expect(ref.current!.html()).toContain(`signed-id="signe-123"`));
    expect(televerser).toHaveBeenCalledWith(fichier);
    expect(ref.current!.html()).toContain(`filename="carte.txt"`);
    expect(screen.getByRole("button", { name: "Retirer le fichier carte.txt" })).toBeInTheDocument();
    expect(ref.current!.enCours()).toBe(false);
  });

  it("dit l'échec d'un envoi sans rien joindre", async () => {
    const televerser = vi.fn().mockRejectedValue(new ApiError(422, "too_large"));
    const { ref } = monter("<p>Texte</p>", televerser);
    await act(async () => {
      fireEvent.change(screen.getByTestId("joindre-fichier"), { target: { files: [new File(["abc"], "gros.bin")] } });
    });
    expect(await screen.findByRole("alert")).toHaveTextContent("« gros.bin » est trop lourd (100 Mo au plus).");
    expect(ref.current!.html()).not.toContain("action-text-attachment");
  });

  it("signale un envoi en cours tant que le fichier n'est pas parti", async () => {
    let fin: (id: string) => void = () => {};
    const televerser = vi.fn().mockReturnValue(new Promise<string>((ok) => (fin = ok)));
    const { ref } = monter("<p>Texte</p>", televerser);
    await act(async () => {
      fireEvent.change(screen.getByTestId("joindre-fichier"), { target: { files: [new File(["abc"], "lent.txt")] } });
    });
    expect(ref.current!.enCours()).toBe(true);
    expect(screen.getByText("Envoi de « lent.txt »…")).toBeInTheDocument();
    await act(async () => fin("s1"));
    expect(ref.current!.enCours()).toBe(false);
  });
});
