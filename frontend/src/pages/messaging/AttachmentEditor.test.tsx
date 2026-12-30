import { act, cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { createRef } from "react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { ApiError } from "../../api/client";
import { RichEditor, type EditorHandle } from "./RichEditor";
import { sanitize, emptyBody } from "./rich";

// Les fichiers joints du texte riche : les pièces déjà jointes se gardent (et se
// retirent), un fichier neuf part par l'envoi direct et rejoint le texte sous
// `signed-id`, sans jamais de parure de l'éditeur dans le HTML envoyé.

afterEach(cleanup);

const SGID = `<action-text-attachment sgid="BAh7sgid" content-type="image/png" filename="plan.png" filesize="2048" url="/rails/active_storage/blobs/redirect/abc/plan.png"></action-text-attachment>`;

function moveUp(initial: string, upload?: (f: File) => Promise<string>) {
  const ref = createRef<EditorHandle>();
  const onChange = vi.fn();
  render(<RichEditor ref={ref} id="e" label="Message" initial={initial} onChange={onChange} upload={upload} />);
  return { ref, onChange };
}

describe("rich.ts : les pièces jointes traversent l'assainissement", () => {
  it("garde une pièce par sgid ou signed-id, sans content ni adresse douteuse", () => {
    const html = sanitize(
      `<p>Voici</p>${SGID}<action-text-attachment signed-id="neuf" filename="a.txt" content="&lt;script&gt;" url="javascript:alert(1)"></action-text-attachment><action-text-attachment content-type="x"></action-text-attachment>`,
    );
    const doc = new DOMParser().parseFromString(html, "text/html");
    const records = [...doc.querySelectorAll("action-text-attachment")];
    expect(records).toHaveLength(2);
    expect(records[0]!.getAttribute("url")).toBe("/rails/active_storage/blobs/redirect/abc/plan.png");
    expect(records[1]!.getAttribute("signed-id")).toBe("neuf");
    expect(records[1]!.hasAttribute("content")).toBe(false);
    expect(records[1]!.hasAttribute("url")).toBe(false);
  });

  it("un corps qui ne porte qu'un fichier n'est pas vide", () => {
    expect(emptyBody("<p><br></p>")).toBe(true);
    expect(emptyBody(SGID)).toBe(false);
  });
});

describe("EditeurRiche : fichiers joints", () => {
  it("montre le fichier déjà joint, le renvoie tel quel, et le retire", () => {
    const { ref, onChange } = moveUp(`<p>Voici</p>${SGID}`);
    expect(screen.getByText("plan.png (2 Ko)")).toBeInTheDocument();
    // Le HTML envoyé n'a aucune parure.
    const sent = ref.current!.html();
    expect(sent).toContain(`sgid="BAh7sgid"`);
    expect(sent).not.toContain("contenteditable");
    expect(sent).not.toContain("data-remove");
    expect(sent).not.toContain("Retirer");

    const remove = screen.getByRole("button", { name: "Retirer le fichier plan.png" });
    fireEvent.click(remove);
    expect(screen.queryByText("plan.png (2 Ko)")).not.toBeInTheDocument();
    expect(ref.current!.html()).not.toContain("action-text-attachment");
    expect(onChange).toHaveBeenCalled();
    expect(screen.getByRole("status")).toHaveTextContent("Fichier retiré : plan.png.");
    expect(screen.getByRole("textbox")).toHaveFocus();
  });

  it("sans televerser, pas de bouton « Joindre un fichier »", () => {
    moveUp("<p>x</p>");
    expect(screen.queryByRole("button", { name: "Joindre un fichier" })).not.toBeInTheDocument();
  });

  it("joint un fichier neuf : envoi direct, puis la pièce porte son signed-id", async () => {
    const upload = vi.fn().mockResolvedValue("signe-123");
    const { ref } = moveUp("<p>Texte</p>", upload);
    const entry = screen.getByTestId("joindre-fichier") as HTMLInputElement;
    const file = new File(["abc"], "carte.txt", { type: "text/plain" });
    await act(async () => {
      fireEvent.change(entry, { target: { files: [file] } });
    });
    await waitFor(() => expect(ref.current!.html()).toContain(`signed-id="signe-123"`));
    expect(upload).toHaveBeenCalledWith(file);
    expect(ref.current!.html()).toContain(`filename="carte.txt"`);
    expect(screen.getByRole("button", { name: "Retirer le fichier carte.txt" })).toBeInTheDocument();
    expect(ref.current!.inProgress()).toBe(false);
  });

  it("dit l'échec d'un envoi sans rien joindre", async () => {
    const upload = vi.fn().mockRejectedValue(new ApiError(422, "too_large"));
    const { ref } = moveUp("<p>Texte</p>", upload);
    await act(async () => {
      fireEvent.change(screen.getByTestId("joindre-fichier"), { target: { files: [new File(["abc"], "gros.bin")] } });
    });
    expect(await screen.findByRole("alert")).toHaveTextContent("« gros.bin » est trop lourd (100 Mo au plus).");
    expect(ref.current!.html()).not.toContain("action-text-attachment");
  });

  it("signale un envoi en cours tant que le fichier n'est pas parti", async () => {
    let end: (id: string) => void = () => {};
    const upload = vi.fn().mockReturnValue(new Promise<string>((ok) => (end = ok)));
    const { ref } = moveUp("<p>Texte</p>", upload);
    await act(async () => {
      fireEvent.change(screen.getByTestId("joindre-fichier"), { target: { files: [new File(["abc"], "lent.txt")] } });
    });
    expect(ref.current!.inProgress()).toBe(true);
    expect(screen.getByText("Envoi de « lent.txt »…")).toBeInTheDocument();
    await act(async () => end("s1"));
    expect(ref.current!.inProgress()).toBe(false);
  });
});
