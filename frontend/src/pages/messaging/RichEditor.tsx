import { forwardRef, useEffect, useImperativeHandle, useLayoutEffect, useRef, useState, type ClipboardEvent, type CSSProperties, type KeyboardEvent, type ReactNode } from "react";
import { createPortal } from "react-dom";
import type { Mentionable } from "../../api/messaging";
import { ApiError } from "../../api/client";
import { sanitize, emptyBody, fold } from "./rich";
import { loadEmojis, searchEmojis, nameEmoji, emojisCharges, type Emoji } from "../../lib/emojis";
import { editorContent, strip, isBlock, dressAll, recordName, newRecord, RECORD_SELECTOR as RECORD_SELECTOR_CLASS } from "./editorAttachments";

// The shared rich editor (Lexxy-equivalent): format bar, Ctrl/Cmd + B/I/U/K,
// and « @ » mentions. Long-form surfaces use `DocumentEditor` (fixed toolbar
// like meeting « Mes notes »). A conversation composer (`conversation`) is one
// bordered card: format bar on top, writing area in the middle, action row at
// the bottom. Other chat fields keep the « A » toggle, or `withoutBar`.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const toolClass = `inline-flex h-11 min-w-11 items-center justify-center rounded-md px-2 text-[15px] text-encre hover:bg-survol-liste aria-pressed:bg-tuile-lavande ${focus}`;
// Fixed document toolbar: denser so the full set stays on one row in a meeting column.
const fixedToolClass = `inline-flex h-9 min-w-8 shrink-0 items-center justify-center rounded-md px-1.5 text-sm text-encre hover:bg-survol-liste aria-pressed:bg-tuile-lavande ${focus}`;
const MAX_PROPOSALS = 8;
// La case d'une tâche vit dans les 28 premiers pixels de sa ligne (comme en v1).
const CHECKBOX_WIDTH = 28;
const HIGHLIGHT = "mark, span[style*='background-color']";
// Les cases à cocher, les tableaux et le surlignage d'une note.
const NOTE =
  "[&_li[role=checkbox]]:relative [&_li[role=checkbox]]:list-none [&_li[role=checkbox]]:pl-7 [&_li[role=checkbox]]:before:absolute [&_li[role=checkbox]]:before:left-1 [&_li[role=checkbox]]:before:cursor-pointer [&_li[role=checkbox]]:before:content-['☐'] [&_li[role=checkbox][aria-checked=true]]:text-texte-discret [&_li[role=checkbox][aria-checked=true]]:before:content-['☑'] " +
  "[&_table]:my-2 [&_table]:w-full [&_table]:border-collapse [&_td]:border [&_td]:border-encre/20 [&_td]:p-1.5 [&_th]:border [&_th]:border-encre/20 [&_th]:bg-fond-vide [&_th]:p-1.5 [&_th]:text-left [&_mark]:rounded-sm [&_mark]:px-0.5";
const HIGHLIGHTED = "rgba(229, 223, 6, 0.3)";
// « @ » en début de mot, puis ce qu'on a tapé du nom (sans espace).
const AT_SIGN = /(?:^|[\s(])@([\p{L}\p{N}._'-]{0,30})$/u;
// « : » en début de mot, puis au moins deux lettres du nom d'un emoji (comme
// Slack : « :th » propose 👍) ; et un nom refermé (« :wink: ») devient l'emoji.
const TWO_POINTS = /(?:^|[\s(]):([a-z0-9_+-]{2,40})$/i;
const CODE_CLOSED = /:([a-z0-9_+-]{1,40}):$/i;

export type EditorHandle = {
  focus: () => void;
  empty: () => void;
  // Put back what was written (a message taken back).
  remettre: (html: string) => void;
  html: () => string;
  // Insérer du texte là où était le curseur (le sélecteur d'emoji).
  inserer: (text: string) => void;
  // Insert « @ » at the caret and open the mention list.
  citer: () => void;
  // Un fichier est encore en cours d'envoi : l'enregistrer maintenant le perdrait.
  inProgress: () => boolean;
};

// What the conversation composer's « Aa » toggle needs.
export type ComposerShape = {
  open: boolean;
  toggle: () => void;
  barId: string;
};

type Props = {
  id: string;
  label: string;
  placeholder?: string;
  initial: string;
  describedBy?: string;
  // Un formulaire qui refuse le contenu (message vide) : la zone le dit.
  invalid?: boolean;
  // Un libellé visible ailleurs : il nomme la zone à la place de `label`.
  labelledBy?: string;
  onChange?: (html: string) => void;
  // Entrée (sans Maj) envoie ; absent, Entrée passe à la ligne (modifier un message).
  onEntry?: () => void;
  // Échap quand aucune liste n'est ouverte ; renvoie vrai s'il a servi.
  onEscape?: () => boolean;
  // Flèche haut dans un champ vide (modifier sa dernière ligne) ; vrai s'il a servi.
  onTopArrow?: () => boolean;
  mentionnables?: Mentionable[];
  loadMentionables?: () => void;
  // Les emojis « comme sur Slack » : « :nom » propose, « :nom: » remplace.
  emojis?: boolean;
  // Sans le bouton « A » : le composer d'un fil v1 n'a pas de barre (le clavier
  // garde ses raccourcis, Ctrl/Cmd + K compris).
  withoutBar?: boolean;
  // Des fichiers collés (une capture d'écran) : ils rejoignent les pièces jointes.
  onFiles?: (files: File[]) => void;
  // Les fichiers joints au texte : présent, la barre offre « Joindre un fichier » et
  // un fichier collé ou déposé se joint. Elle envoie le fichier (envoi direct) et rend
  // son `signed_id` ; le serveur le joint à l'enregistrement. Les fichiers déjà joints
  // du texte repris s'affichent toujours, avec « Retirer ».
  upload?: (file: File) => Promise<string>;
  // The height of the writing area (classes); a composer stays small by default.
  hauteur?: string;
  // Bold and italic only (the member bio, as the v1 reduced editor): no
  // headings, link or blocks in the bar, and Ctrl/Cmd + K does nothing.
  minimal?: boolean;
  // Le texte d'une note : en plus, des cases à cocher, du surlignage et des
  // tableaux (barre d'outils, et ce que l'éditeur relit et renvoie).
  advance?: boolean;
  // A document that fills its parent (the My Bar notes panel): the writing
  // area takes the remaining height, and « A » plus the paperclip sit in a
  // footer of the same card instead of beside a short composer.
  full?: boolean;
  // Format bar always visible above the writing area, no « A » toggle (meeting
  // notes): reads as a rich editor, not a one-line field.
  fixedBar?: boolean;
  // One bordered card for a conversation: toolbar on top (open at first),
  // borderless writing area, and `pied` as the action row: under the text, and
  // beside it only when the composer is wide (@xl), never in a side panel.
  conversation?: boolean;
  // The people a project is for read what is written here: the card changes colour,
  // and `pied` has its own line, wide enough to name them.
  withClient?: boolean;
  footer?: (shape: ComposerShape | null) => ReactNode;
  // Only what light Markdown keeps (a map's discussion, sent to Terranova): bold,
  // italic, strike, lists, quote and code; no underline, headings nor link tool.
  lightMarks?: boolean;
  // Hide the « Code » block tool (meeting notes).
  withoutCode?: boolean;
};

type Command = { cle: string; libelle: string; cmd: string; valeur?: string; etat?: string; icon: string };
const STYLES: Command[] = [
  { cle: "gras", libelle: "Gras", cmd: "bold", etat: "bold", icon: "G" },
  { cle: "italique", libelle: "Italique", cmd: "italic", etat: "italic", icon: "I" },
  { cle: "barre", libelle: "Barré", cmd: "strikeThrough", etat: "strikeThrough", icon: "S" },
  { cle: "souligne", libelle: "Souligné", cmd: "underline", etat: "underline", icon: "U" },
];
const TITLES: Command[] = [
  { cle: "paragraphe", libelle: "Paragraphe", cmd: "formatBlock", valeur: "p", icon: "" },
  { cle: "grand", libelle: "Grand titre", cmd: "formatBlock", valeur: "h2", icon: "" },
  { cle: "moyen", libelle: "Titre moyen", cmd: "formatBlock", valeur: "h3", icon: "" },
  { cle: "petit", libelle: "Petit titre", cmd: "formatBlock", valeur: "h4", icon: "" },
  { cle: "effacer", libelle: "Effacer la mise en forme", cmd: "removeFormat", icon: "" },
];
const BLOCKS: Command[] = [
  { cle: "citer", libelle: "Citer", cmd: "formatBlock", valeur: "blockquote", icon: "❝" },
  { cle: "code", libelle: "Code", cmd: "formatBlock", valeur: "pre", icon: "</>" },
  { cle: "puces", libelle: "Liste à puces", cmd: "insertUnorderedList", etat: "insertUnorderedList", icon: "•" },
  { cle: "numeros", libelle: "Liste numérotée", cmd: "insertOrderedList", etat: "insertOrderedList", icon: "1." },
];
// Conversation toolbar reads B I U S, like a writing bar, without changing the
// v1 order used by notes and the « A » toggle.
const CONVERSATION_GLYPHS: Record<string, string> = { gras: "B", italique: "I", souligne: "U", barre: "S" };
const CONVERSATION_STYLE_ORDER = ["gras", "italique", "souligne", "barre"];
const CONVERSATION_BLOCK_ORDER = ["puces", "numeros", "citer", "code"];

const runCommand = (cmd: string, value?: string) => {
  // `execCommand` reste le seul outil d'édition commun à tous les navigateurs.
  if (typeof document.execCommand === "function") document.execCommand(cmd, false, value);
};

const normalizeLink = (url: string) => {
  const u = url.trim();
  if (!u) return "";
  if (/^(https?:|mailto:)/i.test(u)) return u;
  if (/^[a-z][\w+.-]*:/i.test(u)) return "";
  return `https://${u}`;
};

export const RichEditor = forwardRef<EditorHandle, Props>(function RichEditor(
  { id, label, placeholder, initial, describedBy, invalid, labelledBy, onChange, onEntry, onEscape, onTopArrow, mentionnables: mentionables, loadMentionables, emojis = false, withoutBar, onFiles, upload, hauteur: height, minimal = false, advance = false, full = false, fixedBar = false, withoutCode = false, conversation = false, lightMarks = false, withClient = false, footer },
  ref,
) {
  const zone = useRef<HTMLDivElement>(null);
  const selection = useRef<Range | null>(null);
  // Latest mention scan, so `inserer` / `citer` can open the list after they run.
  const analyserMention = useRef<() => void>(() => {});
  const [empty, setEmpty] = useState(() => emptyBody(initial));
  // Les envois en cours (leurs noms), ce qui a échoué, et ce que le lecteur d'écran doit dire.
  const [sendings, setSendings] = useState<{ cle: number; nom: string }[]>([]);
  const [failures, setFailures] = useState<string[]>([]);
  const [says, setSays] = useState("");
  const nSendings = useRef(0);
  const counter = useRef(0);
  const fileChoice = useRef<HTMLInputElement>(null);
  // The conversation composer opens on one line, its format bar behind « Aa ».
  const [bar, setBar] = useState(fixedBar);
  const card = full || fixedBar;
  const visibleBar = !withoutBar && (fixedBar || bar);
  const onTopBar = fixedBar || !full || conversation;
  const barTool = fixedBar ? fixedToolClass : `${toolClass}${conversation ? " shrink-0" : ""}`;
  const panelMenu = onTopBar ? "absolute left-0 top-full z-30 mt-1" : "absolute bottom-full left-0 z-30 mb-1";
  const blocks = withoutCode ? BLOCKS.filter((c) => c.cle !== "code") : BLOCKS;
  const stylesBase = minimal ? STYLES.filter((c) => c.cle === "gras" || c.cle === "italique") : lightMarks ? STYLES.filter((c) => c.cle !== "souligne") : STYLES;
  const byKey = (source: Command[], order: string[]) => order.flatMap((key) => {
    const c = source.find((x) => x.cle === key);
    return c ? [c] : [];
  });
  const stylesPosters = conversation && !minimal ? byKey(stylesBase, CONVERSATION_STYLE_ORDER) : stylesBase;
  const posterBlocks = conversation ? byKey(blocks, CONVERSATION_BLOCK_ORDER) : blocks;
  const [titles, setTitles] = useState(false);
  const [linkTo, setLink] = useState<{ url: string; erreur: boolean } | null>(null);
  const [states, setStates] = useState<Record<string, boolean>>({});
  // Là où est le curseur d'une note : dans un tableau, sur une case, sur du surlignage.
  const [venue, setVenue] = useState({ tableau: false, tache: false, highlighted: false });
  const [query, setQuery] = useState<string | null>(null);
  const [emojiQuery, setEmojiQuery] = useState<string | null>(null);
  const [tableEmojis, setTableEmojis] = useState<Emoji[] | null>(emojisCharges);
  // Minuterie du blur : annulée au démontage, sinon elle touche un composant parti.
  const listClosing = useRef<number | undefined>(undefined);
  useEffect(() => () => window.clearTimeout(listClosing.current), []);
  const [isActive, setActive] = useState(0);
  const listId = `${id}-mentions`;

  useLayoutEffect(() => {
    if (zone.current) {
      zone.current.innerHTML = sanitize(initial, advance);
      dressAll(zone.current);
    }
    // Des paragraphes `<p>` comme Lexxy, pas les `<div>` par défaut de Chrome.
    runCommand("defaultParagraphSeparator", "p");
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  // Le HTML qui part : sans la parure des pièces ; pour une note, repassé par
  // l'assainisseur (un surlignage posé par le navigateur devient un `mark`).
  const readHtml = () => {
    if (!zone.current) return "";
    const raw = strip(zone.current);
    return advance ? sanitize(raw, true) : raw;
  };

  const report = () => {
    const html = readHtml();
    setEmpty(emptyBody(html));
    onChange?.(html);
  };

  // ── Les fichiers joints ─────────────────────────────────────────────────
  const insertRecord = (file: File, signedId: string) => {
    const z = zone.current;
    if (!z) return;
    const record = newRecord(file, signedId);
    const r = selection.current && z.contains(selection.current.startContainer) ? selection.current.cloneRange() : document.createRange();
    if (!z.contains(r.startContainer)) {
      r.selectNodeContents(z);
      r.collapse(false);
    }
    r.collapse(false);
    r.insertNode(record);
    const after = document.createTextNode("\u00a0");
    record.after(after);
    const continuation = document.createRange();
    continuation.setStartAfter(after);
    continuation.collapse(true);
    selection.current = continuation;
    report();
  };

  const attach = async (files: File[]) => {
    if (!upload) return;
    setFailures([]);
    await Promise.all(
      files.map(async (file) => {
        const key = ++counter.current;
        nSendings.current += 1;
        setSendings((e) => [...e, { cle: key, nom: file.name }]);
        try {
          const signedId = await upload(file);
          insertRecord(file, signedId);
          setSays(`Fichier joint : ${file.name}.`);
        } catch (err) {
          const too = err instanceof ApiError && err.code === "too_large";
          setFailures((e) => [...e, too ? `« ${file.name} » est trop lourd (100 Mo au plus).` : `« ${file.name} » n'a pas pu être envoyé. Réessaie.`]);
        } finally {
          nSendings.current -= 1;
          setSendings((e) => e.filter((x) => x.cle !== key));
        }
      }),
    );
  };

  const removeRecord = (button: HTMLElement) => {
    const record = button.closest(RECORD_SELECTOR_CLASS);
    if (!record) return;
    const name = recordName(record);
    const content = editorContent(record);
    record.remove();
    report();
    zone.current?.focus();
    setSays(content || isBlock(record) ? `Retiré : ${name}.` : `Fichier retiré : ${name}.`);
  };

  useImperativeHandle(ref, () => {
    const apply = (text: string) => {
      const z = zone.current;
      if (!z) return;
      z.focus();
      const sel = document.getSelection();
      if (sel && selection.current && z.contains(selection.current.startContainer)) {
        sel.removeAllRanges();
        sel.addRange(selection.current);
      }
      const before = z.textContent ?? "";
      let set = false;
      if (typeof document.execCommand === "function") {
        try {
          set = document.execCommand("insertText", false, text) && (z.textContent ?? "") !== before;
        } catch {
          set = false;
        }
      }
      if (!set) {
        const end = z.lastElementChild ?? z;
        const node = document.createTextNode(text);
        end.append(node);
        if (sel) {
          const r = document.createRange();
          r.setStart(node, node.length);
          r.collapse(true);
          sel.removeAllRanges();
          sel.addRange(r);
          selection.current = r.cloneRange();
        }
      }
      report();
      analyserMention.current();
    };
    return {
      focus: () => zone.current?.focus(),
      empty: () => {
        if (zone.current) zone.current.innerHTML = "";
        setEmpty(true);
        setQuery(null);
        setEmojiQuery(null);
      },
      remettre: (html) => {
        if (!zone.current) return;
        zone.current.innerHTML = html;
        setEmpty(!html);
        report();
      },
      html: readHtml,
      inProgress: () => nSendings.current > 0,
      inserer: apply,
      citer: () => {
        const z = zone.current;
        const raw = (z?.textContent ?? "").replace(/\u00a0/g, " ");
        apply(raw.length > 0 && !/[\s(]$/.test(raw) ? " @" : "@");
      },
    };
  });

  // La sélection dans l'éditeur, gardée pour qu'un outil de la barre (ou le
  // champ du lien) agisse là où l'on était.
  useEffect(() => {
    const keep = () => {
      const sel = document.getSelection();
      if (!sel || sel.rangeCount === 0 || !zone.current?.contains(sel.anchorNode)) return;
      selection.current = sel.getRangeAt(0).cloneRange();
      if (advance) {
        const either = (s: string) => Boolean(around(selection.current, s));
        setVenue({ tableau: either("td, th"), tache: either("li[role=checkbox]"), highlighted: either(HIGHLIGHT) });
      }
      if (typeof document.queryCommandState === "function") {
        const e: Record<string, boolean> = {};
        for (const c of [...STYLES, ...BLOCKS]) if (c.etat) e[c.cle] = safeState(c.etat);
        setStates(e);
      }
    };
    document.addEventListener("selectionchange", keep);
    return () => document.removeEventListener("selectionchange", keep);
  }, []);

  // L'élément de la zone qui entoure le curseur (ou la sélection).
  const around = (r: Range | null, selector: string): HTMLElement | null => {
    const n = r?.startContainer;
    const el = n && (n.nodeType === Node.ELEMENT_NODE ? (n as HTMLElement) : n.parentElement);
    const found = el ? el.closest<HTMLElement>(selector) : null;
    return found && zone.current?.contains(found) ? found : null;
  };

  const inAList = () => {
    const sel = document.getSelection();
    return Boolean(sel && sel.rangeCount > 0 && around(sel.getRangeAt(0), "li"));
  };

  // ── Les outils d'une note : cases à cocher, surlignage, tableaux ────────
  const toggleCheckbox = (li: HTMLElement) => {
    li.setAttribute("aria-checked", li.getAttribute("aria-checked") === "true" ? "false" : "true");
    setSays(li.getAttribute("aria-checked") === "true" ? "Tâche cochée." : "Tâche décochée.");
    report();
  };

  const taskList = () => {
    restore();
    let li = around(selection.current, "li");
    if (!li) {
      runCommand("insertUnorderedList");
      const sel = document.getSelection();
      const n = sel && sel.rangeCount > 0 ? sel.getRangeAt(0).startContainer : null;
      const el = n && (n.nodeType === Node.ELEMENT_NODE ? (n as HTMLElement) : n.parentElement);
      li = el && zone.current?.contains(el) ? el.closest("li") : null;
    }
    const list = li?.parentElement;
    if (!li || !list) return;
    const active = li.getAttribute("role") === "checkbox";
    if (active) list.removeAttribute("__lexicallisttype");
    else list.setAttribute("__lexicallisttype", "check");
    list.querySelectorAll(":scope > li").forEach((x) => {
      if (active) {
        x.removeAttribute("role");
        x.removeAttribute("aria-checked");
        x.removeAttribute("tabindex");
      } else {
        x.setAttribute("role", "checkbox");
        x.setAttribute("tabindex", "-1");
        x.setAttribute("aria-checked", x.getAttribute("aria-checked") === "true" ? "true" : "false");
      }
    });
    report();
  };

  const check = () => {
    const li = around(selection.current, "li[role=checkbox]");
    if (li) toggleCheckbox(li);
  };

  const highlight = () => {
    restore();
    const already = around(selection.current, HIGHLIGHT);
    if (already) {
      already.replaceWith(...already.childNodes);
    } else {
      runCommand("styleWithCSS", "true");
      runCommand("hiliteColor", HIGHLIGHTED);
      // Remis à faux aussitôt : sinon Gras, Italique, Souligné et Barré
      // écriraient des span style que assainir déballe (perte silencieuse).
      runCommand("styleWithCSS", "false");
    }
    report();
  };

  const emptyCell = (name: string) => {
    const c = document.createElement(name);
    c.appendChild(document.createElement("br"));
    return c;
  };

  const insertTable = () => {
    restore();
    const row = (name: string) => `<tr>${`<${name}><br></${name}>`.repeat(3)}</tr>`;
    runCommand("insertHTML", `<table><tbody>${row("th")}${row("td")}</tbody></table><p><br></p>`);
    report();
  };

  const rowInMore = () => {
    const cell = around(selection.current, "td, th");
    const row = cell?.closest("tr");
    if (!row) return;
    const fresh = document.createElement("tr");
    [...row.children].forEach(() => fresh.appendChild(emptyCell("td")));
    row.after(fresh);
    (fresh.firstElementChild as HTMLElement | null)?.focus?.();
    setSays("Ligne ajoutée au tableau.");
    report();
  };

  const columnInMore = () => {
    const cell = around(selection.current, "td, th");
    const table = cell?.closest("table");
    if (!cell || !table) return;
    const rank = [...(cell.parentElement?.children ?? [])].indexOf(cell);
    table.querySelectorAll("tr").forEach((tr) => {
      const neighbourRecord = tr.children[rank];
      const fresh = emptyCell(neighbourRecord?.tagName.toLowerCase() === "th" ? "th" : "td");
      if (neighbourRecord) neighbourRecord.after(fresh);
      else tr.appendChild(fresh);
    });
    setSays("Colonne ajoutée au tableau.");
    report();
  };

  const removeTable = () => {
    const table = around(selection.current, "table");
    if (!table) return;
    table.remove();
    zone.current?.focus();
    setSays("Tableau retiré.");
    report();
  };

  const restore = () => {
    zone.current?.focus();
    const sel = document.getSelection();
    if (sel && selection.current) {
      sel.removeAllRanges();
      sel.addRange(selection.current);
    }
  };

  // Turning a written line into a list, Chrome rebuilds its text node and sends
  // the caret back to the start of the line. The text itself does not change, so
  // the caret is found again by the number of characters before it. Null when the
  // caret does not follow a character (an empty line): Chrome keeps that one.
  const charactersBeforeCursor = () => {
    const sel = document.getSelection();
    const z = zone.current;
    if (!z || !sel?.isCollapsed || sel.anchorNode?.nodeType !== Node.TEXT_NODE || sel.anchorOffset === 0 || !z.contains(sel.anchorNode)) return null;
    const r = document.createRange();
    r.setStart(z, 0);
    r.setEnd(sel.anchorNode, sel.anchorOffset);
    return r.toString().length;
  };
  const setCursorAfter = (characters: number) => {
    if (!zone.current) return;
    const texts = document.createTreeWalker(zone.current, NodeFilter.SHOW_TEXT);
    let remainder = characters;
    while (texts.nextNode()) {
      const node = texts.currentNode as Text;
      if (remainder <= node.length) {
        document.getSelection()?.collapse(node, remainder);
        return;
      }
      remainder -= node.length;
    }
  };

  const applyMark = (c: Command) => {
    restore();
    // A title (or quote) asked for inside a list item: Chrome would wrap the
    // whole list in it (`<h2><ul>…`). Leave the list first, then format the line.
    if (c.cmd === "formatBlock") {
      const sel = document.getSelection();
      const departure = sel && sel.rangeCount > 0 ? sel.getRangeAt(0).startContainer : null;
      const el = departure && (departure.nodeType === Node.ELEMENT_NODE ? (departure as Element) : departure.parentElement);
      const list = el?.closest("li")?.closest("ul, ol");
      if (list && zone.current?.contains(list)) runCommand(list.tagName === "OL" ? "insertOrderedList" : "insertUnorderedList");
    }
    const place = /^insert(Un)?orderedList$/i.test(c.cmd) ? charactersBeforeCursor() : null;
    runCommand(c.cmd, c.valeur);
    if (place !== null) setCursorAfter(place);
    report();
  };

  // ── La liste « @ » ──────────────────────────────────────────────────────
  const analyser = () => {
    const sel = document.getSelection();
    const nothing = () => {
      setQuery(null);
      setEmojiQuery(null);
    };
    if (!sel || sel.rangeCount === 0 || !sel.isCollapsed) return nothing();
    const r = sel.getRangeAt(0);
    const node = r.startContainer;
    if (node.nodeType !== Node.TEXT_NODE || !zone.current?.contains(node)) return nothing();
    const before = (node.textContent ?? "").slice(0, r.startOffset);
    const m = before.match(AT_SIGN);
    if (m) {
      loadMentionables?.();
      if (m[1] !== query) setActive(0);
    }
    setQuery(m ? m[1]! : null);
    const e = !m && emojis ? before.match(TWO_POINTS) : null;
    if (e) {
      if (!tableEmojis) void loadEmojis().then(setTableEmojis);
      if (e[1] !== emojiQuery) setActive(0);
    }
    setEmojiQuery(e ? e[1]! : null);
  };

  // « :wink: » refermé juste avant le curseur : le nom devient son emoji.
  const replaceCode = () => {
    if (!emojis || !tableEmojis) return;
    const sel = document.getSelection();
    if (!sel || sel.rangeCount === 0 || !sel.isCollapsed) return;
    const r = sel.getRangeAt(0);
    const node = r.startContainer;
    if (node.nodeType !== Node.TEXT_NODE || !zone.current?.contains(node)) return;
    const before = (node.textContent ?? "").slice(0, r.startOffset);
    const m = before.match(CODE_CLOSED);
    const car = m ? nameEmoji(tableEmojis, m[1]!) : null;
    if (!m || !car) return;
    replaceBeforeCursor(node as Text, r.startOffset, m[0].length, car);
  };

  // Remplace les `longueur` caractères avant le curseur par `texte`, curseur après.
  const replaceBeforeCursor = (node: Text, end: number, length: number, text: string) => {
    const sel = document.getSelection();
    const all = node.textContent ?? "";
    const start = end - length;
    node.textContent = all.slice(0, start) + text + all.slice(end);
    const after = document.createRange();
    after.setStart(node, start + text.length);
    after.collapse(true);
    sel?.removeAllRanges();
    sel?.addRange(after);
    selection.current = after.cloneRange();
  };
  analyserMention.current = analyser;

  const proposals =
    query === null
      ? []
      : (mentionables ?? []).filter((p) => fold(`${p.cherche} ${p.nom}`).includes(fold(query))).slice(0, MAX_PROPOSALS);
  const open = query !== null && proposals.length > 0;
  const emojiProposals = !open && emojiQuery !== null && tableEmojis ? searchEmojis(tableEmojis, emojiQuery) : [];
  const openEmoji = emojiProposals.length > 0;
  const openList = open || openEmoji;
  const nOptions = open ? proposals.length : emojiProposals.length;

  // La liste s'ouvre là où il y a de la place, bornée à ce que l'écran visible
  // (clavier ouvert compris, d'où `visualViewport`) laisse au-dessus ou
  // au-dessous du champ ; l'option active reste toujours à l'écran.
  const [place, setPlace] = useState<{ above: boolean; hauteur: number }>({ above: true, hauteur: 288 });
  useLayoutEffect(() => {
    if (!openList) return;
    const measure = () => {
      const field = zone.current;
      if (!field) return;
      const vv = window.visualViewport;
      const top = vv?.offsetTop ?? 0;
      const bottom = vv ? vv.offsetTop + vv.height : window.innerHeight;
      let r = field.getBoundingClientRect();
      // Le clavier vient de s'ouvrir sur le champ et l'a caché : on le ramène,
      // comme le navigateur le fait pour un champ qui prend le focus.
      if (document.activeElement === field && (r.bottom > bottom || r.top < top)) {
        window.scrollBy(0, r.bottom > bottom ? r.bottom - bottom + 8 : r.top - top - 8);
        r = field.getBoundingClientRect();
      }
      const onTop = r.top - top - 8;
      const below = bottom - r.bottom - 8;
      const above = onTop >= below || onTop >= 288;
      setPlace({ above: above, hauteur: Math.max(44, Math.min(288, above ? onTop : below)) });
    };
    measure();
    const vv = window.visualViewport;
    vv?.addEventListener("resize", measure);
    vv?.addEventListener("scroll", measure);
    window.addEventListener("resize", measure);
    window.addEventListener("scroll", measure, true);
    return () => {
      vv?.removeEventListener("resize", measure);
      vv?.removeEventListener("scroll", measure);
      window.removeEventListener("resize", measure);
      window.removeEventListener("scroll", measure, true);
    };
  }, [openList]);
  // L'option active ramenée en vue en faisant défiler la LISTE seule : un
  // `scrollIntoView` ferait aussi défiler la page, et l'éditeur avec.
  useEffect(() => {
    if (!openList) return;
    const list = document.getElementById(listId);
    const option = document.getElementById(`${listId}-${Math.min(isActive, nOptions - 1)}`);
    if (!list || !option) return;
    if (option.offsetTop < list.scrollTop) list.scrollTop = option.offsetTop;
    else if (option.offsetTop + option.offsetHeight > list.scrollTop + list.clientHeight)
      list.scrollTop = option.offsetTop + option.offsetHeight - list.clientHeight;
  }, [openList, isActive, listId, nOptions, place.hauteur]);

  const choose = (p: Mentionable) => {
    const sel = document.getSelection();
    if (!sel || sel.rangeCount === 0) return;
    const r = sel.getRangeAt(0);
    const node = r.startContainer;
    if (node.nodeType !== Node.TEXT_NODE || query === null) return;
    const text = node.textContent ?? "";
    const start = r.startOffset - query.length - 1;
    const inserted = `@${p.inserer}\u00a0`;
    node.textContent = text.slice(0, start) + inserted + text.slice(r.startOffset);
    const after = document.createRange();
    after.setStart(node, start + inserted.length);
    after.collapse(true);
    sel.removeAllRanges();
    sel.addRange(after);
    setQuery(null);
    report();
  };

  const chooseEmoji = (emoji: Emoji) => {
    const sel = document.getSelection();
    if (!sel || sel.rangeCount === 0 || emojiQuery === null) return;
    const r = sel.getRangeAt(0);
    if (r.startContainer.nodeType !== Node.TEXT_NODE) return;
    replaceBeforeCursor(r.startContainer as Text, r.startOffset, emojiQuery.length + 1, emoji.car);
    setEmojiQuery(null);
    report();
  };

  const onKey = (e: KeyboardEvent<HTMLDivElement>) => {
    if (openList) {
      if (e.key === "ArrowDown" || e.key === "ArrowUp") {
        e.preventDefault();
        const n = nOptions;
        setActive((a) => (a + (e.key === "ArrowDown" ? 1 : -1) + n) % n);
        return;
      }
      if ((e.key === "Enter" && !e.metaKey && !e.ctrlKey) || e.key === "Tab") {
        e.preventDefault();
        const i = Math.min(isActive, nOptions - 1);
        if (open) choose(proposals[i]!);
        else chooseEmoji(emojiProposals[i]!);
        return;
      }
      if (e.key === "Escape") {
        e.preventDefault();
        e.stopPropagation();
        setQuery(null);
        setEmojiQuery(null);
        return;
      }
    }
    if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === "k") {
      e.preventDefault();
      if (minimal || lightMarks) return;
      openLink();
      return;
    }
    if (lightMarks && (e.metaKey || e.ctrlKey) && e.key.toLowerCase() === "u") return e.preventDefault();
    // Tab passe d'une cellule à la suivante ; dans la dernière, il ajoute une ligne.
    if (advance && e.key === "Tab" && !e.shiftKey && !e.altKey && !e.metaKey && !e.ctrlKey) {
      const sel = document.getSelection();
      const cell = sel && sel.rangeCount > 0 ? around(sel.getRangeAt(0), "td, th") : null;
      if (cell) {
        e.preventDefault();
        const all = [...(cell.closest("table")?.querySelectorAll("td, th") ?? [])];
        const next = all[all.indexOf(cell) + 1] as HTMLElement | undefined;
        if (!next) {
          selection.current = sel!.getRangeAt(0).cloneRange();
          return rowInMore();
        }
        const r = document.createRange();
        r.selectNodeContents(next);
        r.collapse(true);
        sel!.removeAllRanges();
        sel!.addRange(r);
        return;
      }
    }
    if (e.key === "Escape" && onEscape?.()) {
      e.preventDefault();
      return;
    }
    if (e.key === "ArrowUp" && !e.metaKey && !e.ctrlKey && !e.altKey && !e.shiftKey && emptyBody(zone.current?.innerHTML ?? "") && onTopArrow?.()) {
      e.preventDefault();
      return;
    }
    // Comme `chat_composer_controller.js` : Maj ou Alt + Entrée passent à la
    // ligne, une composition IME garde Entrée ; au doigt, Entrée passe à la
    // ligne ; Ctrl/Cmd + Entrée envoie toujours, partout.
    // Where Enter sends, Shift + Enter inside a list adds an item (as in Slack),
    // and leaves the list from an empty one: nothing else could add an item.
    const newItem = Boolean(onEntry) && e.shiftKey && !e.metaKey && !e.ctrlKey && inAList();
    if (e.key === "Enter" && (e.altKey || newItem) && !e.nativeEvent.isComposing) {
      // Le navigateur ne fait rien d'Alt + Entrée dans un contentEditable.
      e.preventDefault();
      runCommand("insertParagraph");
      report();
      return;
    }
    if (!onEntry || e.key !== "Enter" || e.shiftKey || e.nativeEvent.isComposing) return;
    if (e.metaKey || e.ctrlKey || !touch()) {
      e.preventDefault();
      onEntry();
    }
  };

  const paste = (e: ClipboardEvent<HTMLDivElement>) => {
    const files = [...(e.clipboardData.files ?? [])];
    if (files.length > 0 && upload) {
      e.preventDefault();
      void attach(files);
      return;
    }
    if (files.length > 0 && onFiles) {
      e.preventDefault();
      onFiles(files);
      return;
    }
    const html = e.clipboardData.getData("text/html");
    const text = e.clipboardData.getData("text/plain");
    e.preventDefault();
    if (html) runCommand("insertHTML", sanitize(html, advance));
    else runCommand("insertText", text);
    report();
  };

  // ── Le lien ─────────────────────────────────────────────────────────────
  const linkField = useRef<HTMLInputElement>(null);
  const linkButton = useRef<HTMLButtonElement>(null);
  const titleAnchor = useRef<HTMLButtonElement>(null);
  const scrollBar = useRef<HTMLDivElement>(null);
  const [anchors, setAnchors] = useState<{ titles: CSSProperties; lien: CSSProperties } | null>(null);
  const [barContinuation, setBarContinuation] = useState(false);
  const openLink = () => {
    const sel = document.getSelection();
    if (sel && sel.rangeCount > 0 && zone.current?.contains(sel.anchorNode)) selection.current = sel.getRangeAt(0).cloneRange();
    setBar(true);
    setLink({ url: "", erreur: false });
  };
  useEffect(() => {
    if (linkTo && document.activeElement !== linkField.current) linkField.current?.focus({ preventScroll: true });
  }, [linkTo !== null]); // eslint-disable-line react-hooks/exhaustive-deps
  // Conversation and document toolbars scroll sideways (and the document card
  // clips its overflow): their menus are portaled so they are not clipped.
  const floating = conversation || fixedBar;
  useLayoutEffect(() => {
    if (!floating || (!titles && !linkTo)) return;
    const box = (el: HTMLElement | null, width: number, height: number): CSSProperties => {
      const b = el?.getBoundingClientRect();
      if (!b) return { position: "fixed", visibility: "hidden" };
      const left = Math.min(Math.max(8, b.left), window.innerWidth - width - 8);
      const below = window.innerHeight - b.bottom;
      const top = below >= height + 8 || below >= b.top ? b.bottom + 4 : Math.max(8, b.top - height - 4);
      return { position: "fixed", top, left, width: width, zIndex: 50 };
    };
    const align = () => setAnchors({ titles: box(titleAnchor.current, 224, 248), lien: box(linkButton.current, 288, 220) });
    align();
    window.addEventListener("resize", align);
    window.addEventListener("scroll", align, true);
    return () => {
      window.removeEventListener("resize", align);
      window.removeEventListener("scroll", align, true);
    };
  }, [floating, titles, linkTo]);
  // A click outside the open menu (in the text, elsewhere on the page) closes it.
  useEffect(() => {
    if (!titles && !linkTo) return;
    const outside = (e: PointerEvent) => {
      const target = e.target as Node;
      if ((target as Element).closest?.("[data-panel]") || titleAnchor.current?.contains(target) || linkButton.current?.contains(target)) return;
      setTitles(false);
      setLink(null);
    };
    document.addEventListener("pointerdown", outside, true);
    return () => document.removeEventListener("pointerdown", outside, true);
  }, [titles, linkTo]);
  // Fade the format bar only while more tools sit off to the right.
  useLayoutEffect(() => {
    const el = scrollBar.current;
    if (!conversation || !el) return;
    const measure = () => setBarContinuation(el.scrollLeft + el.clientWidth < el.scrollWidth - 2);
    measure();
    const ro = typeof ResizeObserver === "function" ? new ResizeObserver(measure) : null;
    ro?.observe(el);
    el.addEventListener("scroll", measure, { passive: true });
    window.addEventListener("resize", measure);
    return () => {
      ro?.disconnect();
      el.removeEventListener("scroll", measure);
      window.removeEventListener("resize", measure);
    };
  }, [conversation, bar, withoutBar]);
  const closeLink = () => {
    setLink(null);
    restore();
  };
  const link = () => {
    const url = normalizeLink(linkTo?.url ?? "");
    if (!url) return setLink((l) => l && { ...l, erreur: true });
    setLink(null);
    restore();
    if (selection.current && !selection.current.collapsed) runCommand("createLink", url);
    else runCommand("insertHTML", `<a href="${url.replace(/"/g, "&quot;")}">${url.replace(/&/g, "&amp;").replace(/</g, "&lt;")}</a>`);
    report();
  };
  const unlink = () => {
    setLink(null);
    restore();
    runCommand("unlink");
    report();
  };

  // La barre : un seul arrêt de tabulation, les flèches passent d'un outil à l'autre.
  const onBarKey = (e: KeyboardEvent<HTMLDivElement>) => {
    if (!["ArrowLeft", "ArrowRight", "Home", "End"].includes(e.key) || (e.target as HTMLElement).closest("[data-panel]")) return;
    const tools = [...e.currentTarget.querySelectorAll<HTMLElement>("[data-tool]")];
    const i = tools.indexOf(document.activeElement as HTMLElement);
    const j = e.key === "Home" ? 0 : e.key === "End" ? tools.length - 1 : (i + (e.key === "ArrowRight" ? 1 : -1) + tools.length) % tools.length;
    e.preventDefault();
    tools.forEach((o, k) => (o.tabIndex = k === j ? 0 : -1));
    tools[j]?.focus();
  };
  const keepSelection = (e: React.MouseEvent) => e.preventDefault();

  const button = (c: Command, first = false) => (
    <button
      key={c.cle}
      type="button"
      data-tool
      tabIndex={first ? 0 : -1}
      aria-label={c.libelle}
      title={c.libelle}
      aria-pressed={c.etat ? Boolean(states[c.cle]) : undefined}
      onMouseDown={keepSelection}
      onClick={() => applyMark(c)}
      className={`${barTool} ${c.cle === "gras" ? "font-bold" : c.cle === "italique" ? "italic" : c.cle === "barre" ? "line-through" : c.cle === "souligne" ? "underline" : ""}`}
    >
      <span aria-hidden="true">{conversation ? (CONVERSATION_GLYPHS[c.cle] ?? c.icon) : c.icon}</span>
    </button>
  );

  const noteTool = (key: string, label: string, icon: string, action: () => void, presse?: boolean, inactive = false) => (
    <button
      key={key}
      type="button"
      data-tool
      tabIndex={-1}
      aria-label={label}
      title={label}
      aria-pressed={presse}
      aria-disabled={inactive || undefined}
      onMouseDown={keepSelection}
      onClick={inactive ? undefined : action}
      className={inactive ? `${barTool} opacity-40` : barTool}
    >
      <span aria-hidden="true">{icon}</span>
    </button>
  );

  const attachUi = upload && (
    <>
      <button
        type="button"
        data-tool={fixedBar ? true : undefined}
        tabIndex={fixedBar ? -1 : undefined}
        aria-label="Joindre un fichier"
        title="Joindre un fichier"
        onMouseDown={keepSelection}
        onClick={() => fileChoice.current?.click()}
        className={`${barTool} flex-none`}
      >
        <span aria-hidden="true">📎</span>
      </button>
      <input
        ref={fileChoice}
        type="file"
        multiple
        hidden
        tabIndex={-1}
        data-testid="joindre-fichier"
        onChange={(e) => {
          const files = [...(e.target.files ?? [])];
          e.target.value = "";
          if (files.length > 0) void attach(files);
        }}
      />
    </>
  );

  const buttons = (
    <>
      {!withoutBar && !fixedBar && !conversation && (
        <button
          type="button"
          aria-label="Mise en forme"
          title="Mise en forme"
          aria-expanded={bar}
          aria-controls={bar ? `${id}-barre` : undefined}
          onMouseDown={keepSelection}
          onClick={() => setBar((b) => !b)}
          className={`${toolClass} flex-none font-bold`}
        >
          <span aria-hidden="true">A</span>
        </button>
      )}
      {!fixedBar && !conversation && attachUi}
    </>
  );

  // Les paragraphes s'écartent comme à la lecture (`[&_p]:my-2` des corps rendus) :
  // on voit pendant l'écriture si Entrée ouvre un paragraphe ou si Maj + Entrée
  // passe à la ligne. La Messagerie (`emojis`) colle ses paragraphes, comme son fil.
  const paragraphs = emojis ? "" : "leading-relaxed [&_p]:my-2 [&>:first-child]:mt-0 [&>:last-child]:mb-0";
  const zoneClasse = `block w-full overflow-y-auto px-3 py-2 text-[15px] text-encre ${paragraphs} [overflow-wrap:anywhere] [&_blockquote]:border-l-4 [&_blockquote]:border-encre/15 [&_blockquote]:pl-3 [&_h2]:text-lg [&_h2]:font-bold [&_h3]:font-bold [&_h4]:font-bold [&_a]:text-prune [&_a]:underline [&_ol]:list-decimal [&_ol]:pl-6 [&_pre]:whitespace-pre-wrap [&_pre]:rounded [&_pre]:bg-fond-vide [&_pre]:p-2 [&_ul]:list-disc [&_ul]:pl-6 ${advance ? NOTE : ""} ${focus}`;

  const float = (node: ReactNode) => (floating ? createPortal(node, document.body) : node);

  const toolBar = visibleBar && (
        <div className={conversation ? "relative" : "contents"}>
        <div
          ref={scrollBar}
          role="toolbar"
          aria-label="Mise en forme"
          aria-controls={id}
          id={`${id}-barre`}
          onKeyDown={onBarKey}
          className={`relative flex items-center gap-0.5 ${fixedBar || conversation ? "flex-nowrap overflow-x-auto overscroll-x-contain [scrollbar-width:thin]" : "flex-wrap"} ${onTopBar ? "shrink-0 border-b border-encre/10 px-1 py-0.5" : "order-2 shrink-0 border-t border-encre/10 px-1 py-0.5"}`}
        >
          {stylesPosters.map((c, i) => button(c, i === 0))}
          {conversation && !minimal && <span aria-hidden="true" className="mx-1 h-5 w-px shrink-0 self-center bg-encre/15" />}
          {!minimal && (<>
          {!lightMarks && (<>
          <span className="shrink-0">
            <button
              ref={titleAnchor}
              type="button"
              data-tool
              tabIndex={-1}
              aria-label="Titres"
              title="Titres"
              aria-haspopup="menu"
              aria-expanded={titles}
              onMouseDown={keepSelection}
              onClick={() => setTitles((t) => !t)}
              className={`${barTool} gap-0.5`}
            >
              <span aria-hidden="true" className="text-[1.15em] leading-none">¶</span>
              <svg viewBox="0 0 24 24" className="h-3 w-3 shrink-0" fill="none" stroke="currentColor" strokeWidth={2.5} strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                <path d="m6 9 6 6 6-6" />
              </svg>
            </button>
            {titles && float(
              <span
                role="menu"
                data-panel
                aria-label="Titres"
                onKeyDown={(e) => {
                  const items = [...e.currentTarget.querySelectorAll<HTMLElement>("[role=menuitem]")];
                  const i = items.indexOf(document.activeElement as HTMLElement);
                  if (e.key === "Escape") {
                    e.preventDefault();
                    e.stopPropagation();
                    setTitles(false);
                    (floating ? titleAnchor.current : (e.currentTarget.previousElementSibling as HTMLElement | null))?.focus();
                  } else if (e.key === "ArrowDown" || e.key === "ArrowUp") {
                    e.preventDefault();
                    items[(i + (e.key === "ArrowDown" ? 1 : -1) + items.length) % items.length]?.focus();
                  }
                }}
                ref={(el) => {
                  if (el && !el.contains(document.activeElement)) el.querySelector<HTMLElement>("[role=menuitem]")?.focus({ preventScroll: true });
                }}
                style={floating ? (anchors?.titles ?? { position: "fixed", visibility: "hidden" }) : undefined}
                className={`${floating ? "flex max-w-56" : `${panelMenu} flex w-full max-w-56`} flex-col rounded-xl border border-encre/10 bg-white py-1 shadow-lg`}
              >
                {TITLES.map((c) => (
                  <button
                    key={c.cle}
                    type="button"
                    role="menuitem"
                    onMouseDown={keepSelection}
                    onClick={() => {
                      setTitles(false);
                      applyMark(c);
                    }}
                    className={`flex min-h-11 items-center px-4 text-left text-[15px] hover:bg-survol-liste ${focus}`}
                  >
                    {c.libelle}
                  </button>
                ))}
              </span>
            )}
          </span>
          {conversation && !minimal && <span aria-hidden="true" className="mx-1 h-5 w-px shrink-0 self-center bg-encre/15" />}
          <span className="shrink-0">
            <button
              ref={linkButton}
              type="button"
              data-tool
              tabIndex={-1}
              aria-label="Lien"
              title="Lien (Ctrl + K)"
              aria-haspopup="dialog"
              aria-expanded={linkTo !== null}
              onMouseDown={keepSelection}
              onClick={() => (linkTo ? closeLink() : openLink())}
              className={barTool}
            >
              {conversation ? (
                <svg viewBox="0 0 24 24" className="h-5 w-5" fill="none" stroke="currentColor" strokeWidth={2} strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                  <path d="M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71" />
                  <path d="M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71" />
                </svg>
              ) : (
                <span aria-hidden="true">🔗</span>
              )}
            </button>
            {linkTo && float(
              <span
                role="dialog"
                data-panel
                aria-label="Lien"
                onKeyDown={(e) => {
                  if (e.key === "Escape") {
                    e.preventDefault();
                    e.stopPropagation();
                    closeLink();
                  }
                }}
                style={floating ? (anchors?.lien ?? { position: "fixed", visibility: "hidden" }) : undefined}
                className={`${floating ? "flex w-72 max-w-[calc(100vw-1rem)]" : `${panelMenu} flex w-full max-w-72`} flex-col gap-2 rounded-xl border border-encre/10 bg-white p-3 shadow-lg`}
              >
                <label className="flex flex-col gap-1 text-sm font-bold text-encre">
                  Adresse du lien
                  <input
                    ref={linkField}
                    type="url"
                    value={linkTo.url}
                    aria-invalid={linkTo.erreur || undefined}
                    onChange={(e) => setLink({ url: e.target.value, erreur: false })}
                    onKeyDown={(e) => {
                      if (e.key === "Enter") {
                        e.preventDefault();
                        link();
                      }
                    }}
                    className={`min-h-11 rounded-lg border border-filet-champ px-3 text-[15px] font-normal ${focus}`}
                  />
                </label>
                {linkTo.erreur && (
                  <span role="alert" className="text-sm font-bold text-alerte">
                    Cette adresse n'est pas un lien web.
                  </span>
                )}
                <span className="flex justify-end gap-2">
                  <button type="button" onClick={unlink} className={`${barTool} underline`}>
                    Délier
                  </button>
                  <button type="button" onClick={link} className={`${barTool} bg-encre px-4 font-bold text-white hover:bg-encre-douce`}>
                    Lier
                  </button>
                </span>
              </span>
            )}
          </span>
          {conversation && !minimal && <span aria-hidden="true" className="mx-1 h-5 w-px shrink-0 self-center bg-encre/15" />}
          </>)}
          {posterBlocks.map((c) => button(c))}
          {advance && (
            <>
              {noteTool("taches", "Liste de tâches", "☑", taskList)}
              {noteTool("cocher", "Cocher ou décocher la tâche", "✓", check, undefined, !venue.tache)}
              {noteTool("surligner", "Surligner", "▰", highlight, venue.highlighted)}
              {noteTool("tableau", "Insérer un tableau", "▦", insertTable)}
              {noteTool("ligne", "Ajouter une ligne au tableau", "↧", rowInMore, undefined, !venue.tableau)}
              {noteTool("colonne", "Ajouter une colonne au tableau", "↦", columnInMore, undefined, !venue.tableau)}
              {noteTool("retirer-tableau", "Retirer le tableau", "⌫", removeTable, undefined, !venue.tableau)}
            </>
          )}
          </>)}
          {fixedBar && attachUi}
        </div>
        {conversation && barContinuation && <span aria-hidden="true" className="pointer-events-none absolute inset-y-0 right-0 z-10 w-8 bg-gradient-to-l from-white to-transparent" />}
        </div>
  );

  return (
    <div
      data-composer={conversation ? "conversation" : undefined}
      className={
        conversation
          ? `@container flex w-full min-w-0 flex-col rounded-[14px] border bg-white focus-within:ring-2 ${withClient ? "border-client focus-within:ring-client/25" : "border-filet-champ focus-within:border-prune focus-within:ring-prune/25"}`
          : card
            ? "flex min-h-0 min-w-0 flex-1 flex-col overflow-hidden rounded-lg border border-filet-champ bg-white"
            : "flex min-w-0 flex-1 flex-col gap-1"
      }
    >
      {onTopBar && toolBar}
      <div className={full && !fixedBar ? "order-1 flex min-h-0 flex-1 flex-col" : conversation ? `flex min-h-0 flex-1 flex-wrap items-end gap-x-1 ${withClient ? "" : "@xl:flex-nowrap"}` : "flex min-h-0 flex-1 items-stretch gap-1"}>
        {!card && buttons}
        <div className={card ? "relative min-h-0 min-w-0 flex-1" : conversation ? `relative min-w-full flex-1 ${withClient ? "" : "@xl:min-w-0"}` : "relative min-w-0 flex-1"}>
          {empty && placeholder && (
            <span aria-hidden="true" className={`pointer-events-none absolute left-3 right-3 top-2 truncate text-[15px] text-texte-discret ${emojis ? "" : "leading-relaxed"}`}>
              {placeholder}
            </span>
          )}
          <div
            ref={zone}
            id={id}
            role="textbox"
            aria-multiline="true"
            aria-label={labelledBy ? undefined : label}
            aria-labelledby={labelledBy}
            aria-placeholder={placeholder}
            aria-describedby={describedBy}
            aria-invalid={invalid || undefined}
            aria-autocomplete="list"
            aria-controls={openList ? listId : undefined}
            aria-activedescendant={openList ? `${listId}-${Math.min(isActive, nOptions - 1)}` : undefined}
            contentEditable
            suppressContentEditableWarning
            tabIndex={0}
            onInput={() => {
              replaceCode();
              report();
              analyser();
            }}
            onKeyDown={onKey}
            onKeyUp={(e) => {
              if (["ArrowLeft", "ArrowRight", "Home", "End"].includes(e.key)) analyser();
            }}
            onClick={(e) => {
              const remove = (e.target as HTMLElement).closest<HTMLElement>("[data-remove]");
              if (remove) return removeRecord(remove);
              // La case d'une tâche vit dans le retrait gauche de sa ligne : un clic
              // là coche, un clic sur le texte pose le curseur.
              const task = advance ? (e.target as HTMLElement).closest<HTMLElement>("li[role=checkbox]") : null;
              if (task && e.target === task && e.clientX - task.getBoundingClientRect().left < CHECKBOX_WIDTH) {
                e.preventDefault();
                return toggleCheckbox(task);
              }
              analyser();
            }}
            onDrop={(e) => {
              const files = [...(e.dataTransfer?.files ?? [])];
              if (files.length === 0 || !upload) return;
              e.preventDefault();
              void attach(files);
            }}
            onBlur={() => {
              window.clearTimeout(listClosing.current);
              listClosing.current = window.setTimeout(() => {
                setQuery(null);
                setEmojiQuery(null);
              }, 150);
            }}
            onPaste={paste}
            className={`${zoneClasse} ${conversation ? "max-h-48 min-h-10 scroll-py-[9px] bg-transparent py-[9px] focus-visible:outline-none!" : card ? (fixedBar ? `h-full min-h-0 ${height ?? (full ? "" : "min-h-32")}` : "h-full min-h-0") : `${height ?? "max-h-48 min-h-11"} rounded-lg border border-filet-champ bg-white`}`}
          />
          {open && (
            <ul
              id={listId}
              role="listbox"
              aria-label="Personnes à citer"
              style={{ maxHeight: place.hauteur }}
              className={`absolute left-0 z-30 w-72 max-w-full list-none overflow-y-auto rounded-xl border border-encre/10 bg-white p-1 shadow-lg ${place.above ? "bottom-full mb-1" : "top-full mt-1"}`}
            >
              {proposals.map((p, i) => (
                <li
                  key={`${p.genre}-${p.inserer}`}
                  id={`${listId}-${i}`}
                  role="option"
                  aria-selected={i === isActive}
                  onMouseDown={(e) => {
                    e.preventDefault();
                    choose(p);
                  }}
                  className="flex min-h-11 cursor-pointer items-center gap-2 rounded-lg px-3 text-[15px] text-encre aria-selected:bg-tuile-lavande"
                >
                  <span className="min-w-0 truncate font-bold">{p.nom}</span>
                  {p.nombre !== null && <span className="flex-none text-sm text-texte-discret">({p.nombre})</span>}
                  {p.etiquette && <span className="flex-none text-sm italic text-texte-discret">{p.etiquette}</span>}
                </li>
              ))}
            </ul>
          )}
          {openEmoji && (
            <ul
              id={listId}
              role="listbox"
              aria-label="Emojis proposés"
              style={{ maxHeight: place.hauteur }}
              className={`absolute left-0 z-30 w-72 max-w-full list-none overflow-y-auto rounded-xl border border-encre/10 bg-white p-1 shadow-lg ${place.above ? "bottom-full mb-1" : "top-full mt-1"}`}
            >
              {emojiProposals.map((p, i) => (
                <li
                  key={p.nom}
                  id={`${listId}-${i}`}
                  role="option"
                  aria-selected={i === isActive}
                  onMouseDown={(e) => {
                    e.preventDefault();
                    chooseEmoji(p);
                  }}
                  className="flex min-h-11 cursor-pointer items-center gap-2 rounded-lg px-3 text-[15px] text-encre aria-selected:bg-tuile-lavande"
                >
                  <span aria-hidden="true" className="flex-none text-xl leading-none">{p.car}</span>
                  <span className="min-w-0 truncate">:{p.nom}:</span>
                </li>
              ))}
            </ul>
          )}
          <p role="status" className="sr-only">
            {says}
            {open ? `${proposals.length} ${proposals.length > 1 ? "personnes proposées" : "personne proposée"} : flèches pour choisir, Entrée pour citer.` : ""}
            {openEmoji ? `${emojiProposals.length} ${emojiProposals.length > 1 ? "emojis proposés" : "emoji proposé"} : flèches pour choisir, Entrée pour l'insérer.` : ""}
          </p>
        </div>
        {conversation && (
          <div className={`flex items-center gap-0.5 py-1 pr-1 ${withClient ? "min-w-0 flex-1 pl-1" : "ml-auto flex-none"}`}>
            {footer?.(withoutBar ? null : { open: bar, toggle: () => setBar((b) => !b), barId: `${id}-barre` })}
          </div>
        )}
      </div>
      {!onTopBar && toolBar}
      {full && !fixedBar && (
        <div className="order-3 flex shrink-0 items-center gap-0.5 border-t border-encre/10 px-1">
          {buttons}
        </div>
      )}
      {sendings.map((e) => (
        <p key={e.cle} className="m-0 text-sm text-encre-douce">
          Envoi de « {e.nom} »…
        </p>
      ))}
      {failures.map((t) => (
        <p key={t} role="alert" className="m-0 text-sm font-bold text-alerte">
          {t}
        </p>
      ))}
    </div>
  );
});

function safeState(cmd: string) {
  try {
    return document.queryCommandState(cmd);
  } catch {
    return false;
  }
}

// Long-form notes and descriptions: same chrome as meeting « Mes notes »
// (fixed toolbar, checklists/tables, no Code block). Conversation composers
// use `conversation`; other chat fields keep the « A » toggle or `withoutBar`.
type PropsDocument = Omit<Props, "avance" | "barreFixe" | "sansCode" | "minimal" | "sansBarre">;

export const DocumentEditor = forwardRef<EditorHandle, PropsDocument>(function DocumentEditor(props, ref) {
  return <RichEditor ref={ref} {...props} advance fixedBar withoutCode />;
});

const touch = () => typeof window.matchMedia === "function" && window.matchMedia("(pointer: coarse)").matches;
