import { cleanup, fireEvent, render, screen, within } from "@testing-library/react";
import { afterEach, describe, expect, it } from "vitest";
import { VisionneuseImages } from "./VisionneuseImages";
import { RichText } from "../components/RichText";

// Deux formes : le corps rendu par le serveur (pièce jointe image : lien vers le fichier en
// taille réelle autour de l'aperçu) et le texte assaini par l'écran (image nue).
const serveur =
  "<p>Ordre du jour :</p>" +
  '<figure class="attachment attachment--preview"><a class="attachment__preview-link" href="/rails/active_storage/blobs/odj.png"><img class="attachment__image" src="/rails/active_storage/representations/odj.png" alt="odj.png"></a></figure>' +
  '<figure class="attachment attachment--preview"><a class="attachment__preview-link" href="/rails/active_storage/blobs/tableau.png"><img class="attachment__image" src="/rails/active_storage/representations/tableau.png" alt="tableau.png"></a></figure>' +
  '<figure class="attachment attachment--preview attachment--pdf"><a class="attachment__preview-link" href="/rails/active_storage/blobs/cr.pdf"><img class="attachment__pdf-page" src="/rails/active_storage/representations/cr.png"></a></figure>' +
  '<p><a href="https://semisto.org">Un lien simple</a></p>';

afterEach(cleanup);

describe("VisionneuseImages", () => {
  it("une pièce jointe image s'ouvre en grand (le fichier réel), flèches entre les images, Fermer rend le focus", () => {
    render(
      <>
        <VisionneuseImages />
        <div dangerouslySetInnerHTML={{ __html: serveur }} />
      </>,
    );
    const lien = screen.getByRole("link", { name: "odj.png" });
    fireEvent.click(lien);
    const dialogue = screen.getByRole("dialog", { name: "odj.png" });
    expect(within(dialogue).getByRole("img", { name: "odj.png" })).toHaveAttribute("src", "/rails/active_storage/blobs/odj.png");
    expect(within(dialogue).getByText("1 / 2")).toBeInTheDocument();
    fireEvent.click(within(dialogue).getByRole("button", { name: "Aperçu suivant" }));
    expect(screen.getByRole("dialog", { name: "tableau.png" })).toBeInTheDocument();
    fireEvent.click(within(screen.getByRole("dialog")).getByRole("button", { name: "Fermer" }));
    expect(screen.queryByRole("dialog")).toBeNull();
    expect(lien).toHaveFocus();
  });

  it("un clic à côté ferme ; Cmd+clic, l'aperçu d'un PDF et un lien simple gardent leur lien", () => {
    render(
      <>
        <VisionneuseImages />
        <div dangerouslySetInnerHTML={{ __html: serveur }} />
      </>,
    );
    fireEvent.click(screen.getByRole("link", { name: "tableau.png" }));
    fireEvent.click(screen.getByRole("dialog").parentElement!);
    expect(screen.queryByRole("dialog")).toBeNull();
    fireEvent.click(screen.getByRole("link", { name: "tableau.png" }), { metaKey: true });
    fireEvent.click(document.querySelector("img.attachment__pdf-page")!);
    fireEvent.click(screen.getByRole("link", { name: "Un lien simple" }));
    expect(screen.queryByRole("dialog")).toBeNull();
  });

  it("dans un texte assaini (RichText), l'image se prend au clavier : Entrée l'ouvre", () => {
    render(
      <>
        <VisionneuseImages />
        <RichText html={'<p>Photo :</p><img src="/rails/active_storage/representations/odj.png" alt="Photo de l\'odj">'} />
      </>,
    );
    const image = screen.getByRole("button", { name: "Agrandir l'image « Photo de l'odj »" });
    expect(image).toHaveAttribute("tabindex", "0");
    fireEvent.keyDown(image, { key: "Enter" });
    expect(screen.getByRole("dialog", { name: "Photo de l'odj" })).toBeInTheDocument();
  });
});
