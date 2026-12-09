import { cleanup, fireEvent, render, screen } from "@testing-library/react";
import { createRef } from "react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { EditeurRiche, type EditeurHandle } from "./EditeurRiche";
import { assainir } from "./riche";

// Le texte d'une note (`avance`) : cases à cocher, surlignage et tableaux
// traversent l'éditeur sans perte ; ailleurs (un message) ils restent écartés.

afterEach(cleanup);

const CASES = `<ul><li role="checkbox" aria-checked="true">Pailler</li><li role="checkbox" aria-checked="false">Tailler</li></ul>`;
const TABLEAU = `<table><tbody><tr><th>Arbre</th><th>Nombre</th></tr><tr><td colspan="2">Pommier</td></tr></tbody></table>`;
const MARK = `<p><mark style="color: var(--highlight-1); background-color: var(--highlight-bg-1)">vu</mark></p>`;

function monter(initial: string) {
  const ref = createRef<EditeurHandle>();
  const onChange = vi.fn();
  render(<EditeurRiche ref={ref} id="n" label="Note" initial={initial} onChange={onChange} avance />);
  return { ref, onChange, zone: screen.getByRole("textbox", { name: "Note" }) };
}

describe("assainir en mode avancé", () => {
  it("garde cases, tableau et surlignage sûrs ; sans le mode, tout part", () => {
    const html = CASES + TABLEAU + MARK;
    expect(assainir(html, true)).toBe(html);
    const simple = assainir(html);
    expect(simple).not.toContain("table");
    expect(simple).not.toContain("mark");
    expect(simple).not.toContain("role");
  });

  it("garde la liste de tâches telle que Lexical la sérialise (marqueur de liste, tabindex)", () => {
    const lexical = `<ul __lexicallisttype="check"><li role="checkbox" tabindex="-1" aria-checked="true">Semer les fèves</li><li role="checkbox" tabindex="-1" aria-checked="false">Pailler</li></ul>`;
    expect(assainir(lexical, true)).toBe(lexical);
    // Un marqueur ou un tabindex d'une autre valeur ne passe pas.
    expect(assainir(`<ul __lexicallisttype="autre"><li role="checkbox" tabindex="3" aria-checked="true">x</li></ul>`, true)).toBe(
      `<ul><li role="checkbox" aria-checked="true">x</li></ul>`,
    );
  });

  it("déballe ce que Lexxy écrit autour (figure de tableau, span de surlignage, numéro de ligne) sans perdre le contenu", () => {
    const lexxy =
      `<figure class="lexxy-content__table-wrapper"><table class="lexxy-content__table"><tbody><tr><th class="lexxy-content__table-cell--header">A</th><td>b</td></tr></tbody></table></figure>` +
      `<p><mark><span class="lexxy-content__highlight">vu</span></mark></p>` +
      `<ul __lexicallisttype="check"><li value="1" role="checkbox" tabindex="-1" aria-checked="true">Semer</li></ul><ol><li value="1">un</li></ol>`;
    const sortie = assainir(lexxy, true);
    expect(sortie).toContain("<table><tbody><tr><th>A</th><td>b</td></tr></tbody></table>");
    expect(sortie).not.toContain("figure");
    expect(sortie).toContain('<mark style="background-color: rgba(229, 223, 6, 0.3)">vu</mark>');
    expect(sortie).not.toContain("span");
    expect(sortie).toContain('<li role="checkbox" tabindex="-1" aria-checked="true">Semer</li>');
    expect(sortie).toContain("<ol><li>un</li></ol>");
    expect(sortie).not.toContain("value=");
  });

  it("écarte ce qui n'est pas sûr : style piégé, attributs inconnus, rôle étranger", () => {
    const sale = assainir(
      `<mark style="background-image: url(javascript:alert(1))">a</mark><table onclick="x()" class="t"><tr><td onmouseover="y()" colspan="zz" rowspan="2">b</td></tr></table><ul><li role="button" aria-checked="true">c</li></ul>`,
      true,
    );
    expect(sale).not.toContain("javascript");
    expect(sale).not.toContain("onclick");
    expect(sale).not.toContain("onmouseover");
    expect(sale).not.toContain("class=");
    expect(sale).not.toContain("colspan");
    expect(sale).toContain('rowspan="2"');
    expect(sale).not.toContain("button");
    expect(sale).toContain("<mark ");
  });

  it("un span à fond coloré (surlignage du navigateur) devient un mark", () => {
    expect(assainir(`<p><span style="background-color: rgba(229, 223, 6, 0.3)">x</span></p>`, true)).toBe(
      `<p><mark style="background-color: rgba(229, 223, 6, 0.3)">x</mark></p>`,
    );
  });
});

describe("EditeurRiche : une note", () => {
  it("rouvre et renvoie son contenu tel quel", () => {
    const html = CASES + TABLEAU + MARK;
    const { ref } = monter(html);
    expect(ref.current!.html()).toBe(html);
  });

  it("cliquer la case d'une tâche la coche ; le texte, lui, pose le curseur", () => {
    const { zone, onChange } = monter(CASES);
    const tache = zone.querySelectorAll("li")[1]!;
    fireEvent.click(tache);
    expect(tache).toHaveAttribute("aria-checked", "true");
    expect(onChange).toHaveBeenLastCalledWith(expect.stringContaining('<li role="checkbox" aria-checked="true">Tailler</li>'));
    // « Tâche cochée. » est annoncé.
    expect(screen.getByRole("status")).toHaveTextContent("Tâche cochée.");
  });

  it("la barre d'une note offre tâches, surlignage et tableau ; les outils du tableau suivent le curseur", () => {
    const { zone } = monter(TABLEAU);
    fireEvent.click(screen.getByRole("button", { name: "Mise en forme" }));
    expect(screen.getByRole("button", { name: "Liste de tâches" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Surligner" })).toHaveAttribute("aria-pressed", "false");
    expect(screen.getByRole("button", { name: "Insérer un tableau" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Ajouter une ligne au tableau" })).toHaveAttribute("aria-disabled", "true");

    const cellule = zone.querySelector("td")!;
    const r = document.createRange();
    r.selectNodeContents(cellule);
    document.getSelection()!.removeAllRanges();
    document.getSelection()!.addRange(r);
    fireEvent(document, new Event("selectionchange"));
    fireEvent.click(screen.getByRole("button", { name: "Ajouter une ligne au tableau" }));
    expect(zone.querySelectorAll("tr")).toHaveLength(3);
    fireEvent.click(screen.getByRole("button", { name: "Ajouter une colonne au tableau" }));
    expect([...zone.querySelectorAll("tr")].map((tr) => tr.children.length)).toEqual([3, 2, 2]);
    fireEvent.click(screen.getByRole("button", { name: "Retirer le tableau" }));
    expect(zone.querySelector("table")).toBeNull();
  });

  it("surligner sur du texte surligné retire le surlignage sans toucher au texte", () => {
    const { zone, ref } = monter(MARK);
    fireEvent.click(screen.getByRole("button", { name: "Mise en forme" }));
    const r = document.createRange();
    r.selectNodeContents(zone.querySelector("mark")!);
    document.getSelection()!.removeAllRanges();
    document.getSelection()!.addRange(r);
    fireEvent(document, new Event("selectionchange"));
    fireEvent.click(screen.getByRole("button", { name: "Surligner" }));
    expect(zone.querySelector("mark")).toBeNull();
    expect(ref.current!.html()).toBe("<p>vu</p>");
  });

  it("surligner remet styleWithCSS à faux, pour que Gras et Italique ne produisent pas de span style", () => {
    const exec = vi.fn().mockReturnValue(true);
    Object.defineProperty(document, "execCommand", { value: exec, configurable: true });
    const { zone } = monter("<p>vu</p>");
    fireEvent.click(screen.getByRole("button", { name: "Mise en forme" }));
    const r = document.createRange();
    r.selectNodeContents(zone.querySelector("p")!);
    document.getSelection()!.removeAllRanges();
    document.getSelection()!.addRange(r);
    fireEvent(document, new Event("selectionchange"));
    fireEvent.click(screen.getByRole("button", { name: "Surligner" }));
    const css = exec.mock.calls.filter((c) => c[0] === "styleWithCSS").map((c) => c[2]);
    expect(css).toEqual(["true", "false"]);
    expect(exec.mock.calls.findIndex((c) => c[0] === "hiliteColor")).toBeLessThan(exec.mock.calls.map((c) => c[0]).lastIndexOf("styleWithCSS"));
  });

  it("la barre garde son arrêt de tabulation quand on sort d'un tableau ou d'une case", () => {
    const { zone } = monter(TABLEAU + CASES);
    fireEvent.click(screen.getByRole("button", { name: "Mise en forme" }));
    const barre = screen.getByRole("toolbar", { name: "Mise en forme" });
    const dans = (el: Element) => {
      const r = document.createRange();
      r.selectNodeContents(el);
      document.getSelection()!.removeAllRanges();
      document.getSelection()!.addRange(r);
      fireEvent(document, new Event("selectionchange"));
    };
    dans(zone.querySelector("td")!);
    const retirer = screen.getByRole("button", { name: "Retirer le tableau" });
    expect(retirer).not.toHaveAttribute("aria-disabled");
    // Flèche Fin : l'arrêt de tabulation passe sur le dernier outil, qui est conditionnel.
    fireEvent.keyDown(screen.getByRole("button", { name: "Gras" }), { key: "End" });
    expect(retirer.tabIndex).toBe(0);
    dans(zone.querySelector("li")!);
    const retirerApres = screen.getByRole("button", { name: "Retirer le tableau" });
    expect(retirerApres).toHaveAttribute("aria-disabled", "true");
    expect(retirerApres.tabIndex).toBe(0);
    expect(barre.querySelectorAll("[data-outil][tabindex='0']")).toHaveLength(1);
  });
});
