import { act, cleanup, fireEvent, render, screen, within } from "@testing-library/react";
import { createRef } from "react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { Mentionnable } from "../../api/messagerie";
import { EditeurRiche, type EditeurHandle } from "./EditeurRiche";
import { assainir, texteDe } from "./riche";

// L'éditeur riche, seul : la barre de mise en forme de la v1, la liste « @ »
// en combobox ARIA, le collage assaini. jsdom n'a pas `execCommand` : on
// l'espionne pour vérifier ce que chaque outil demande au navigateur.

const PERSONNES: Mentionnable[] = [
  { nom: "@canal", inserer: "canal", cherche: "canal channel", nombre: 3, etiquette: "Tout le salon", genre: "canal" },
  { nom: "Julie Exemple", inserer: "Julie", cherche: "julie exemple", nombre: null, etiquette: null, genre: "personne" },
  { nom: "Jérôme Fictif", inserer: "Jérôme", cherche: "jerome fictif", nombre: null, etiquette: null, genre: "personne" },
];

// Le curseur en fin du dernier nœud texte, comme après une frappe.
const taperAuCurseur = (champ: HTMLElement, html: string) => {
  champ.innerHTML = html;
  const marcheur = document.createTreeWalker(champ, NodeFilter.SHOW_TEXT);
  let dernier: Node | null = null;
  while (marcheur.nextNode()) dernier = marcheur.currentNode;
  const r = document.createRange();
  r.setStart(dernier!, dernier!.textContent!.length);
  r.collapse(true);
  act(() => {
    const sel = document.getSelection()!;
    sel.removeAllRanges();
    sel.addRange(r);
  });
  fireEvent.input(champ);
};

function monter(props: Partial<Parameters<typeof EditeurRiche>[0]> = {}) {
  const ref = createRef<EditeurHandle>();
  const onChange = vi.fn();
  const charger = vi.fn();
  render(
    <EditeurRiche
      ref={ref}
      id="essai"
      label="Message à Verger"
      initial=""
      onChange={onChange}
      mentionnables={PERSONNES}
      chargerMentionnables={charger}
      {...props}
    />,
  );
  return { ref, onChange, charger, champ: screen.getByRole("textbox", { name: "Message à Verger" }) };
}

describe("EditeurRiche", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it("« A » déplie la barre de la v1, dans son ordre, et les flèches passent d'un outil à l'autre", () => {
    monter();
    const a = screen.getByRole("button", { name: "Mise en forme" });
    expect(a).toHaveAttribute("aria-expanded", "false");
    fireEvent.click(a);
    expect(a).toHaveAttribute("aria-expanded", "true");
    const barre = screen.getByRole("toolbar", { name: "Mise en forme" });
    const outils = within(barre).getAllByRole("button");
    expect(outils.map((o) => o.getAttribute("aria-label") ?? o.textContent?.replace("▾", "").trim())).toEqual([
      "Gras", "Italique", "Barré", "Souligné", "Titres", "Lien", "Citer", "Code", "Liste à puces", "Liste numérotée",
    ]);
    expect(outils.filter((o) => o.tabIndex === 0)).toHaveLength(1);
    outils[0]!.focus();
    fireEvent.keyDown(outils[0]!, { key: "ArrowRight" });
    expect(document.activeElement).toBe(outils[1]);
    fireEvent.keyDown(outils[1]!, { key: "End" });
    expect(document.activeElement).toBe(outils[9]);
    expect(outils[9]!.tabIndex).toBe(0);
  });

  it("chaque outil demande au navigateur la commande de la v1", () => {
    const exec = vi.fn().mockReturnValue(true);
    Object.defineProperty(document, "execCommand", { value: exec, configurable: true });
    monter();
    fireEvent.click(screen.getByRole("button", { name: "Mise en forme" }));
    fireEvent.click(screen.getByRole("button", { name: "Gras" }));
    fireEvent.click(screen.getByRole("button", { name: "Citer" }));
    fireEvent.click(screen.getByRole("button", { name: "Liste numérotée" }));
    fireEvent.click(screen.getByRole("button", { name: /Titres/ }));
    const menu = screen.getByRole("menu", { name: "Titres" });
    expect(document.activeElement).toBe(within(menu).getByRole("menuitem", { name: "Paragraphe" }));
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Titre moyen" }));
    expect(exec.mock.calls.map((c) => [c[0], c[2]])).toEqual([
      ["bold", undefined],
      ["formatBlock", "blockquote"],
      ["insertOrderedList", undefined],
      ["formatBlock", "h3"],
    ]);
  });

  it("le lien : Ctrl + K ouvre le champ, une adresse javascript est refusée, une adresse web passe", () => {
    const exec = vi.fn().mockReturnValue(true);
    Object.defineProperty(document, "execCommand", { value: exec, configurable: true });
    const { champ } = monter();
    fireEvent.keyDown(champ, { key: "k", ctrlKey: true });
    const adresse = screen.getByRole("textbox", { name: "Adresse du lien" });
    expect(document.activeElement).toBe(adresse);
    fireEvent.change(adresse, { target: { value: "javascript:alert(1)" } });
    fireEvent.click(screen.getByRole("button", { name: "Lier" }));
    expect(screen.getByRole("alert")).toHaveTextContent("Cette adresse n'est pas un lien web.");
    expect(exec).not.toHaveBeenCalled();
    fireEvent.change(adresse, { target: { value: "exemple.org/plan" } });
    fireEvent.keyDown(adresse, { key: "Enter" });
    expect(exec).toHaveBeenCalledWith("insertHTML", false, '<a href="https://exemple.org/plan">https://exemple.org/plan</a>');
    expect(screen.queryByRole("dialog")).toBeNull();
  });

  it("« @ » ouvre la liste des personnes : combobox, flèches, Entrée cite en texte", () => {
    const { champ, charger, onChange } = monter();
    expect(champ).toHaveAttribute("aria-autocomplete", "list");
    taperAuCurseur(champ, "<p>Salut @j</p>");
    expect(charger).toHaveBeenCalled();
    const liste = screen.getByRole("listbox", { name: "Personnes à citer" });
    const options = within(liste).getAllByRole("option");
    expect(options.map((o) => o.textContent)).toEqual(["Julie Exemple", "Jérôme Fictif"]);
    expect(champ).toHaveAttribute("aria-controls", liste.id);
    expect(champ).toHaveAttribute("aria-activedescendant", options[0]!.id);
    expect(screen.getByText(/2 personnes proposées : flèches pour choisir, Entrée pour citer\./)).toBeInTheDocument();
    fireEvent.keyDown(champ, { key: "ArrowDown" });
    expect(champ).toHaveAttribute("aria-activedescendant", options[1]!.id);
    expect(options[1]).toHaveAttribute("aria-selected", "true");
    fireEvent.keyDown(champ, { key: "Enter" });
    expect(champ.textContent).toBe("Salut @Jérôme ");
    expect(screen.queryByRole("listbox")).toBeNull();
    expect(champ).not.toHaveAttribute("aria-activedescendant");
    expect(onChange).toHaveBeenLastCalledWith("<p>Salut @Jérôme&nbsp;</p>");
  });

  it("Échap ferme la liste sans rien d'autre ; @canal se propose aussi", () => {
    const onEchap = vi.fn().mockReturnValue(true);
    const onEntree = vi.fn();
    const { champ } = monter({ onEchap, onEntree });
    taperAuCurseur(champ, "<p>@can</p>");
    expect(within(screen.getByRole("listbox")).getByRole("option")).toHaveTextContent("@canal(3)Tout le salon");
    fireEvent.keyDown(champ, { key: "Escape" });
    expect(screen.queryByRole("listbox")).toBeNull();
    expect(onEchap).not.toHaveBeenCalled();
    fireEvent.keyDown(champ, { key: "Escape" });
    expect(onEchap).toHaveBeenCalledTimes(1);
    fireEvent.keyDown(champ, { key: "Enter", shiftKey: true });
    expect(onEntree).not.toHaveBeenCalled();
    fireEvent.keyDown(champ, { key: "Enter" });
    expect(onEntree).toHaveBeenCalledTimes(1);
  });

  it("un collage est assaini avant d'entrer", () => {
    const exec = vi.fn().mockReturnValue(true);
    Object.defineProperty(document, "execCommand", { value: exec, configurable: true });
    const { champ } = monter();
    const donnees = { getData: (t: string) => (t === "text/html" ? '<p style="color:red" onclick="x()">Bonjour <b>toi</b><script>alert(1)</script><a href="javascript:alert(2)">clic</a></p>' : "Bonjour toi") };
    fireEvent.paste(champ, { clipboardData: donnees });
    expect(exec).toHaveBeenCalledWith("insertHTML", false, "<p>Bonjour <b>toi</b>clic</p>");
  });

  it("le HTML initial (brouillon v1, message à modifier) entre assaini", () => {
    const { champ, ref } = monter({ initial: '<p>À <strong>demain</strong><img src=x onerror="alert(1)"></p>' });
    expect(champ.innerHTML).toBe("<p>À <strong>demain</strong></p>");
    ref.current!.vider();
    expect(champ).toBeEmptyDOMElement();
  });
});

describe("assainir", () => {
  it("garde la mise en forme de la v1, jette le reste", () => {
    expect(assainir('<h2 class="x">Titre</h2><ul><li><em>un</em></li></ul><strike>barré</strike><pre><code>a &lt; b</code></pre>')).toBe(
      "<h2>Titre</h2><ul><li><em>un</em></li></ul><s>barré</s><pre><code>a &lt; b</code></pre>",
    );
    expect(assainir('<a href="mailto:julie@exemple.org" target="_top">écrire</a><a href="data:text/html,x">x</a>')).toBe('<a href="mailto:julie@exemple.org">écrire</a>x');
    expect(assainir("<style>p{}</style><iframe src=x></iframe><span>texte</span>")).toBe("texte");
  });

  it("texteDe ignore les balises et les espaces insécables", () => {
    expect(texteDe("<p><br></p>")).toBe("");
    expect(texteDe("<p> </p>")).toBe("");
    expect(texteDe("<p>@Julie </p>")).toBe("@Julie");
  });
});
