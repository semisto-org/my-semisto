import { act, cleanup, fireEvent, render, screen, within } from "@testing-library/react";
import { createRef } from "react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { Mentionable } from "../../api/messaging";
import { DocumentEditor, RichEditor, type EditorHandle } from "./RichEditor";
import { sanitize, textOf } from "./rich";

// L'éditeur riche, seul : la barre de mise en forme de la v1, la liste « @ »
// en combobox ARIA, le collage assaini. jsdom n'a pas `execCommand` : on
// l'espionne pour vérifier ce que chaque outil demande au navigateur.

const PEOPLE: Mentionable[] = [
  { nom: "@canal", inserer: "canal", cherche: "canal channel", nombre: 3, etiquette: "Tout le salon", genre: "canal" },
  { nom: "Julie Exemple", inserer: "Julie", cherche: "julie exemple", nombre: null, etiquette: null, genre: "personne" },
  { nom: "Jérôme Fictif", inserer: "Jérôme", cherche: "jerome fictif", nombre: null, etiquette: null, genre: "personne" },
];

// Le curseur en fin du dernier nœud texte, comme après une frappe.
const typeToCursor = (field: HTMLElement, html: string) => {
  field.innerHTML = html;
  const walker = document.createTreeWalker(field, NodeFilter.SHOW_TEXT);
  let last: Node | null = null;
  while (walker.nextNode()) last = walker.currentNode;
  const r = document.createRange();
  r.setStart(last!, last!.textContent!.length);
  r.collapse(true);
  act(() => {
    const sel = document.getSelection()!;
    sel.removeAllRanges();
    sel.addRange(r);
  });
  fireEvent.input(field);
};

function moveUp(props: Partial<Parameters<typeof RichEditor>[0]> = {}) {
  const ref = createRef<EditorHandle>();
  const onChange = vi.fn();
  const load = vi.fn();
  render(
    <RichEditor
      ref={ref}
      id="essai"
      label="Message à Verger"
      initial=""
      onChange={onChange}
      mentionnables={PEOPLE}
      loadMentionables={load}
      {...props}
    />,
  );
  return { ref, onChange, load, champ: screen.getByRole("textbox", { name: "Message à Verger" }) };
}

describe("EditeurRiche", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it("les paragraphes s'écartent pendant l'écriture comme à la lecture, sauf dans la Messagerie", () => {
    const { champ: field } = moveUp();
    expect(field.className).toContain("[&_p]:my-2");
    cleanup();
    const { champ: chat } = moveUp({ emojis: true });
    expect(chat.className).not.toContain("[&_p]:my-2");
  });

  it("« A » déplie la barre de la v1, dans son ordre, et les flèches passent d'un outil à l'autre", () => {
    moveUp();
    const a = screen.getByRole("button", { name: "Mise en forme" });
    expect(a).toHaveAttribute("aria-expanded", "false");
    fireEvent.click(a);
    expect(a).toHaveAttribute("aria-expanded", "true");
    const bar = screen.getByRole("toolbar", { name: "Mise en forme" });
    const tools = within(bar).getAllByRole("button");
    expect(tools.map((o) => o.getAttribute("aria-label") ?? o.textContent?.trim())).toEqual([
      "Gras", "Italique", "Barré", "Souligné", "Titres", "Lien", "Citer", "Code", "Liste à puces", "Liste numérotée",
    ]);
    const titles = within(bar).getByRole("button", { name: "Titres" });
    expect(titles).toHaveTextContent("¶");
    expect(titles).not.toHaveTextContent("Titres");
    expect(tools.filter((o) => o.tabIndex === 0)).toHaveLength(1);
    tools[0]!.focus();
    fireEvent.keyDown(tools[0]!, { key: "ArrowRight" });
    expect(document.activeElement).toBe(tools[1]);
    fireEvent.keyDown(tools[1]!, { key: "End" });
    expect(document.activeElement).toBe(tools[9]);
    expect(tools[9]!.tabIndex).toBe(0);
  });

  it("chaque outil demande au navigateur la commande de la v1", () => {
    const exec = vi.fn().mockReturnValue(true);
    Object.defineProperty(document, "execCommand", { value: exec, configurable: true });
    moveUp();
    // Au montage, des paragraphes `<p>` comme Lexxy.
    expect(exec).toHaveBeenCalledWith("defaultParagraphSeparator", false, "p");
    exec.mockClear();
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
    const { champ: field } = moveUp();
    exec.mockClear();
    fireEvent.keyDown(field, { key: "k", ctrlKey: true });
    const address = screen.getByRole("textbox", { name: "Adresse du lien" });
    expect(document.activeElement).toBe(address);
    fireEvent.change(address, { target: { value: "javascript:alert(1)" } });
    fireEvent.click(screen.getByRole("button", { name: "Lier" }));
    expect(screen.getByRole("alert")).toHaveTextContent("Cette adresse n'est pas un lien web.");
    expect(exec).not.toHaveBeenCalled();
    fireEvent.change(address, { target: { value: "exemple.org/plan" } });
    fireEvent.keyDown(address, { key: "Enter" });
    expect(exec).toHaveBeenCalledWith("insertHTML", false, '<a href="https://exemple.org/plan">https://exemple.org/plan</a>');
    expect(screen.queryByRole("dialog")).toBeNull();
  });

  it("« @ » ouvre la liste des personnes : combobox, flèches, Entrée cite en texte", () => {
    const { champ: field, load, onChange } = moveUp();
    expect(field).toHaveAttribute("aria-autocomplete", "list");
    typeToCursor(field, "<p>Salut @j</p>");
    expect(load).toHaveBeenCalled();
    const list = screen.getByRole("listbox", { name: "Personnes à citer" });
    const options = within(list).getAllByRole("option");
    expect(options.map((o) => o.textContent)).toEqual(["Julie Exemple", "Jérôme Fictif"]);
    expect(field).toHaveAttribute("aria-controls", list.id);
    expect(field).toHaveAttribute("aria-activedescendant", options[0]!.id);
    expect(screen.getByText(/2 personnes proposées : flèches pour choisir, Entrée pour citer\./)).toBeInTheDocument();
    fireEvent.keyDown(field, { key: "ArrowDown" });
    expect(field).toHaveAttribute("aria-activedescendant", options[1]!.id);
    expect(options[1]).toHaveAttribute("aria-selected", "true");
    fireEvent.keyDown(field, { key: "Enter" });
    expect(field.textContent).toBe("Salut @Jérôme ");
    expect(screen.queryByRole("listbox")).toBeNull();
    expect(field).not.toHaveAttribute("aria-activedescendant");
    expect(onChange).toHaveBeenLastCalledWith("<p>Salut @Jérôme&nbsp;</p>");
  });

  it("« :nom » propose les emojis comme sur Slack ; Entrée insère, « :nom: » se remplace tout seul", async () => {
    const { champ: field, onChange } = moveUp({ emojis: true });
    typeToCursor(field, "<p>Bravo :tad</p>");
    const list = await screen.findByRole("listbox", { name: "Emojis proposés" });
    expect(within(list).getAllByRole("option")[0]).toHaveTextContent("🎉:tada:");
    fireEvent.keyDown(field, { key: "Enter" });
    expect(field.textContent).toBe("Bravo 🎉");
    expect(screen.queryByRole("listbox")).toBeNull();
    expect(onChange).toHaveBeenLastCalledWith("<p>Bravo 🎉</p>");

    typeToCursor(field, "<p>Merci :wink:</p>");
    expect(field.textContent).toBe("Merci 😉");
    // Une heure n'est pas un code : « 10:30 » reste tel quel.
    typeToCursor(field, "<p>À 10:30</p>");
    expect(field.textContent).toBe("À 10:30");
    expect(screen.queryByRole("listbox")).toBeNull();
  });

  it("sans `emojis`, « : » ne propose rien (les champs hors Messagerie)", () => {
    const { champ: field } = moveUp();
    typeToCursor(field, "<p>Merci :wink:</p>");
    expect(field.textContent).toBe("Merci :wink:");
    expect(screen.queryByRole("listbox")).toBeNull();
  });

  it("Échap ferme la liste sans rien d'autre ; @canal se propose aussi", () => {
    const onEscape = vi.fn().mockReturnValue(true);
    const onEntry = vi.fn();
    const { champ: field } = moveUp({ onEscape, onEntry });
    typeToCursor(field, "<p>@can</p>");
    expect(within(screen.getByRole("listbox")).getByRole("option")).toHaveTextContent("@canal(3)Tout le salon");
    fireEvent.keyDown(field, { key: "Escape" });
    expect(screen.queryByRole("listbox")).toBeNull();
    expect(onEscape).not.toHaveBeenCalled();
    fireEvent.keyDown(field, { key: "Escape" });
    expect(onEscape).toHaveBeenCalledTimes(1);
    fireEvent.keyDown(field, { key: "Enter", shiftKey: true });
    expect(onEntry).not.toHaveBeenCalled();
    fireEvent.keyDown(field, { key: "Enter" });
    expect(onEntry).toHaveBeenCalledTimes(1);
  });

  it("Entrée comme la v1 : Alt + Entrée passe à la ligne ; au doigt, Ctrl/Cmd + Entrée envoie quand même", () => {
    const onEntry = vi.fn();
    const { champ: field } = moveUp({ onEntry });
    fireEvent.keyDown(field, { key: "Enter", altKey: true });
    expect(onEntry).not.toHaveBeenCalled();
    vi.stubGlobal("matchMedia", (q: string) => ({ matches: q === "(pointer: coarse)", media: q, addEventListener() {}, removeEventListener() {} }));
    fireEvent.keyDown(field, { key: "Enter" });
    expect(onEntry).not.toHaveBeenCalled();
    fireEvent.keyDown(field, { key: "Enter", ctrlKey: true });
    fireEvent.keyDown(field, { key: "Enter", metaKey: true });
    expect(onEntry).toHaveBeenCalledTimes(2);
  });

  it("flèche haut ne sert qu'un champ vide", () => {
    const onTopArrow = vi.fn().mockReturnValue(true);
    const { champ: field } = moveUp({ onTopArrow });
    typeToCursor(field, "<p>Deux</p><p>lignes</p>");
    fireEvent.keyDown(field, { key: "ArrowUp" });
    expect(onTopArrow).not.toHaveBeenCalled();
    field.innerHTML = "<p><br></p>";
    fireEvent.input(field);
    fireEvent.keyDown(field, { key: "ArrowUp", altKey: true });
    expect(onTopArrow).not.toHaveBeenCalled();
    fireEvent.keyDown(field, { key: "ArrowUp" });
    expect(onTopArrow).toHaveBeenCalledTimes(1);
  });

  it("les panneaux Titres et Lien se calent sur la barre, jamais plus larges qu'elle", () => {
    moveUp();
    fireEvent.click(screen.getByRole("button", { name: "Mise en forme" }));
    const bar = screen.getByRole("toolbar");
    fireEvent.click(screen.getByRole("button", { name: /Titres/ }));
    const menu = screen.getByRole("menu");
    expect(menu.offsetParent ?? menu.parentElement?.parentElement).toBe(bar);
    expect(menu.className).toMatch(/\bw-full\b.*\bmax-w-56\b/);
    expect(menu.parentElement).not.toHaveClass("relative");
    fireEvent.click(screen.getByRole("button", { name: "Lien" }));
    const dialog = screen.getByRole("dialog", { name: "Lien" });
    expect(dialog.className).toMatch(/\bw-full\b.*\bmax-w-72\b/);
    expect(dialog.parentElement).not.toHaveClass("relative");
    expect(bar).toHaveClass("relative");
  });

  it("clavier ouvert : la liste « @ » tient dans la place visible et suit l'option active, sans faire défiler la page", () => {
    vi.stubGlobal("visualViewport", Object.assign(new EventTarget(), { offsetTop: 0, height: 300, width: 320 }));
    const scrolled = vi.fn();
    Element.prototype.scrollIntoView = scrolled;
    // jsdom ne mesure rien : chaque option fait 44 px, la liste en montre 142.
    const proto = HTMLElement.prototype;
    const origins = (["offsetTop", "offsetHeight", "clientHeight"] as const).map((k) => [k, Object.getOwnPropertyDescriptor(proto, k)] as const);
    const rank = (el: HTMLElement) => Number(el.id.match(/-(\d+)$/)?.[1] ?? 0);
    Object.defineProperty(proto, "offsetTop", { configurable: true, get(this: HTMLElement) { return this.getAttribute("role") === "option" ? rank(this) * 44 : 0; } });
    Object.defineProperty(proto, "offsetHeight", { configurable: true, get: () => 44 });
    Object.defineProperty(proto, "clientHeight", { configurable: true, get(this: HTMLElement) { return this.getAttribute("role") === "listbox" ? 142 : 0; } });
    try {
      const { champ: field } = moveUp({ mentionnables: Array.from({ length: 8 }, (_, i) => ({ nom: `Julie ${i}`, inserer: `Julie${i}`, cherche: `julie ${i}`, nombre: null, etiquette: null, genre: "personne" as const })) });
      vi.spyOn(field, "getBoundingClientRect").mockReturnValue({ top: 150, bottom: 194, left: 16, right: 304, width: 288, height: 44, x: 16, y: 150, toJSON() {} });
      typeToCursor(field, "<p>@ju</p>");
      const list = screen.getByRole("listbox");
      expect(list).toHaveClass("bottom-full");
      expect(list.style.maxHeight).toBe("142px");
      expect(list.scrollTop).toBe(0);
      fireEvent.keyDown(field, { key: "ArrowUp" });
      expect(field).toHaveAttribute("aria-activedescendant", within(list).getAllByRole("option")[7]!.id);
      expect(list.scrollTop).toBe(7 * 44 + 44 - 142);
      fireEvent.keyDown(field, { key: "ArrowDown" });
      expect(list.scrollTop).toBe(0);
      expect(scrolled).not.toHaveBeenCalled();
    } finally {
      origins.forEach(([k, d]) => (d ? Object.defineProperty(proto, k, d) : delete (proto as unknown as Record<string, unknown>)[k]));
      delete (Element.prototype as { scrollIntoView?: unknown }).scrollIntoView;
    }
  });

  it("Alt + Entrée insère une nouvelle ligne", () => {
    const exec = vi.fn().mockReturnValue(true);
    Object.defineProperty(document, "execCommand", { value: exec, configurable: true });
    const onEntry = vi.fn();
    const { champ: field } = moveUp({ onEntry });
    fireEvent.keyDown(field, { key: "Enter", altKey: true });
    expect(exec).toHaveBeenCalledWith("insertParagraph", false, undefined);
    expect(onEntry).not.toHaveBeenCalled();
  });

  it("dans une liste, Maj + Entrée ajoute un élément ; ailleurs elle passe à la ligne, et Entrée envoie toujours", () => {
    const exec = vi.fn().mockReturnValue(true);
    Object.defineProperty(document, "execCommand", { value: exec, configurable: true });
    const onEntry = vi.fn();
    const { champ: field } = moveUp({ onEntry });
    for (const list of ["<ul><li>Pommier</li></ul>", "<ol><li>Pommier</li></ol>"]) {
      exec.mockClear();
      typeToCursor(field, list);
      expect(fireEvent.keyDown(field, { key: "Enter", shiftKey: true })).toBe(false);
      expect(exec).toHaveBeenCalledWith("insertParagraph", false, undefined);
    }
    expect(onEntry).not.toHaveBeenCalled();
    fireEvent.keyDown(field, { key: "Enter" });
    expect(onEntry).toHaveBeenCalledTimes(1);
    exec.mockClear();
    typeToCursor(field, "<p>Pommier</p>");
    expect(fireEvent.keyDown(field, { key: "Enter", shiftKey: true })).toBe(true);
    expect(exec).not.toHaveBeenCalled();
  });

  it("mettre une ligne déjà écrite en liste garde le curseur où l'on écrivait", async () => {
    // Chrome rebuilds the text node, caret at the start of the line.
    const exec = vi.fn((cmd: string) => {
      if (cmd !== "insertUnorderedList") return true;
      field.innerHTML = "<p>Verger</p><ul><li>Pommier</li></ul>";
      document.getSelection()!.collapse(field.querySelector("li")!.firstChild, 0);
      return true;
    });
    Object.defineProperty(document, "execCommand", { value: exec, configurable: true });
    const { champ: field } = moveUp();
    typeToCursor(field, "<p>Verger</p><p>Pommier</p>");
    // `selectionchange` is queued: the editor then remembers the caret.
    await act(async () => { await new Promise((r) => setTimeout(r, 0)); });
    fireEvent.click(screen.getByRole("button", { name: "Mise en forme" }));
    fireEvent.click(screen.getByRole("button", { name: "Liste à puces" }));
    expect(exec).toHaveBeenCalledWith("insertUnorderedList", false, undefined);
    expect(document.getSelection()!.anchorNode).toBe(field.querySelector("li")!.firstChild);
    expect(document.getSelection()!.anchorOffset).toBe("Pommier".length);
  });

  it("sans place au-dessus, la liste s'ouvre en dessous du champ", () => {
    vi.stubGlobal("visualViewport", Object.assign(new EventTarget(), { offsetTop: 0, height: 600, width: 320 }));
    const { champ: field } = moveUp();
    vi.spyOn(field, "getBoundingClientRect").mockReturnValue({ top: 40, bottom: 84, left: 16, right: 304, width: 288, height: 44, x: 16, y: 40, toJSON() {} });
    typeToCursor(field, "<p>@ju</p>");
    const list = screen.getByRole("listbox");
    expect(list).toHaveClass("top-full");
    expect(list.style.maxHeight).toBe("288px");
  });

  it("un collage est assaini avant d'entrer", () => {
    const exec = vi.fn().mockReturnValue(true);
    Object.defineProperty(document, "execCommand", { value: exec, configurable: true });
    const { champ: field } = moveUp();
    const data = { getData: (t: string) => (t === "text/html" ? '<p style="color:red" onclick="x()">Bonjour <b>toi</b><script>alert(1)</script><a href="javascript:alert(2)">clic</a></p>' : "Bonjour toi") };
    fireEvent.paste(field, { clipboardData: data });
    expect(exec).toHaveBeenCalledWith("insertHTML", false, "<p>Bonjour <b>toi</b>clic</p>");
  });

  it("le HTML initial (brouillon v1, message à modifier) entre assaini", () => {
    const { champ: field, ref } = moveUp({ initial: '<p>À <strong>demain</strong><img src=x onerror="alert(1)"></p>' });
    expect(field.innerHTML).toBe("<p>À <strong>demain</strong></p>");
    ref.current!.empty();
    expect(field).toBeEmptyDOMElement();
  });
});

describe("EditeurDocument", () => {
  afterEach(() => {
    cleanup();
    vi.restoreAllMocks();
  });

  it("montre la barre Mes notes dès le montage, sans « A » ni Code", () => {
    render(<DocumentEditor id="doc" label="Notes" initial="" />);
    expect(screen.queryByRole("button", { name: "Mise en forme" })).toBeNull();
    const bar = screen.getByRole("toolbar", { name: "Mise en forme" });
    const tools = within(bar).getAllByRole("button").map((o) => o.getAttribute("aria-label") ?? o.textContent?.trim());
    expect(tools).toEqual([
      "Gras",
      "Italique",
      "Barré",
      "Souligné",
      "Titres",
      "Lien",
      "Citer",
      "Liste à puces",
      "Liste numérotée",
      "Liste de tâches",
      "Cocher ou décocher la tâche",
      "Surligner",
      "Insérer un tableau",
      "Ajouter une ligne au tableau",
      "Ajouter une colonne au tableau",
      "Retirer le tableau",
    ]);
    const titles = within(bar).getByRole("button", { name: "Titres" });
    expect(titles).toHaveTextContent("¶");
    expect(titles).not.toHaveTextContent("Titres");
    expect(screen.queryByRole("button", { name: "Code" })).toBeNull();
  });

  it("le menu Titres sort de la barre qui défile (portail fixe) et se ferme d'un clic dans le texte", () => {
    render(<DocumentEditor id="doc" label="Notes" initial="" />);
    const bar = screen.getByRole("toolbar", { name: "Mise en forme" });
    fireEvent.click(within(bar).getByRole("button", { name: "Titres" }));
    const menu = screen.getByRole("menu", { name: "Titres" });
    expect(bar.contains(menu)).toBe(false);
    expect(menu.parentElement).toBe(document.body);
    expect(menu.style.position).toBe("fixed");
    expect(within(menu).getAllByRole("menuitem").map((m) => m.textContent)).toEqual(["Paragraphe", "Grand titre", "Titre moyen", "Petit titre", "Effacer la mise en forme"]);
    fireEvent.pointerDown(screen.getByRole("textbox", { name: "Notes" }));
    expect(screen.queryByRole("menu", { name: "Titres" })).toBeNull();
  });

  it("un titre demandé dans une liste sort d'abord de la liste (pas de <h2><ul>)", () => {
    const exec = vi.fn();
    Object.defineProperty(document, "execCommand", { value: exec, configurable: true });
    render(<DocumentEditor id="doc" label="Notes" initial="<ul><li>un</li></ul>" />);
    const field = screen.getByRole("textbox", { name: "Notes" });
    fireEvent.click(screen.getByRole("button", { name: "Titres" }));
    typeToCursor(field, "<ul><li>un</li></ul>");
    act(() => void document.dispatchEvent(new Event("selectionchange")));
    exec.mockClear();
    fireEvent.click(screen.getByRole("menuitem", { name: "Grand titre" }));
    expect(exec.mock.calls.map((c) => c[0])).toEqual(["insertUnorderedList", "formatBlock"]);
  });

  it("le panneau Lien sort aussi de la barre", () => {
    render(<DocumentEditor id="doc" label="Notes" initial="" />);
    fireEvent.click(screen.getByRole("button", { name: "Lien" }));
    const dialog = screen.getByRole("dialog", { name: "Lien" });
    expect(dialog.parentElement).toBe(document.body);
    fireEvent.pointerDown(within(dialog).getByLabelText("Adresse du lien"));
    expect(screen.getByRole("dialog", { name: "Lien" })).toBeInTheDocument();
  });
});

describe("assainir", () => {
  it("garde la mise en forme de la v1, jette le reste", () => {
    expect(sanitize('<h2 class="x">Titre</h2><ul><li><em>un</em></li></ul><strike>barré</strike><pre><code>a &lt; b</code></pre>')).toBe(
      "<h2>Titre</h2><ul><li><em>un</em></li></ul><s>barré</s><pre><code>a &lt; b</code></pre>",
    );
    expect(sanitize('<a href="mailto:julie@exemple.org" target="_top">écrire</a><a href="data:text/html,x">x</a>')).toBe('<a href="mailto:julie@exemple.org">écrire</a>x');
    expect(sanitize("<style>p{}</style><iframe src=x></iframe><span>texte</span>")).toBe("texte");
  });

  it("texteDe ignore les balises et les espaces insécables", () => {
    expect(textOf("<p><br></p>")).toBe("");
    expect(textOf("<p> </p>")).toBe("");
    expect(textOf("<p>@Julie </p>")).toBe("@Julie");
  });
});
