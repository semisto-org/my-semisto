import { forwardRef, useEffect, useImperativeHandle, useLayoutEffect, useRef, useState, type ClipboardEvent, type CSSProperties, type KeyboardEvent, type ReactNode } from "react";
import { createPortal } from "react-dom";
import type { Mentionnable } from "../../api/messagerie";
import { ApiError } from "../../api/client";
import { assainir, corpsVide, plier } from "./riche";
import { chargerEmojis, chercherEmojis, emojiDuNom, emojisCharges, type Emoji } from "../../lib/emojis";
import { contenuDeLEditeur, depouiller, estBloc, habillerTout, nomDeLaPiece, nouvellePiece, SELECTEUR_PIECE } from "./piecesEditeur";

// The shared rich editor (Lexxy-equivalent): format bar, Ctrl/Cmd + B/I/U/K,
// and « @ » mentions. Long-form surfaces use `EditeurDocument` (fixed toolbar
// like meeting « Mes notes »). A conversation composer (`conversation`) is one
// bordered card: format bar on top, writing area in the middle, action row at
// the bottom. Other chat fields keep the « A » toggle, or `sansBarre`.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const outil = `inline-flex h-11 min-w-11 items-center justify-center rounded-md px-2 text-[15px] text-encre hover:bg-survol-liste aria-pressed:bg-tuile-lavande ${focus}`;
// Fixed document toolbar: denser so the full set stays on one row in a meeting column.
const outilFixe = `inline-flex h-9 min-w-8 shrink-0 items-center justify-center rounded-md px-1.5 text-sm text-encre hover:bg-survol-liste aria-pressed:bg-tuile-lavande ${focus}`;
const MAX_PROPOSITIONS = 8;
// La case d'une tâche vit dans les 28 premiers pixels de sa ligne (comme en v1).
const LARGEUR_CASE = 28;
const SURLIGNAGE = "mark, span[style*='background-color']";
// Les cases à cocher, les tableaux et le surlignage d'une note.
const NOTE =
  "[&_li[role=checkbox]]:relative [&_li[role=checkbox]]:list-none [&_li[role=checkbox]]:pl-7 [&_li[role=checkbox]]:before:absolute [&_li[role=checkbox]]:before:left-1 [&_li[role=checkbox]]:before:cursor-pointer [&_li[role=checkbox]]:before:content-['☐'] [&_li[role=checkbox][aria-checked=true]]:text-texte-discret [&_li[role=checkbox][aria-checked=true]]:before:content-['☑'] " +
  "[&_table]:my-2 [&_table]:w-full [&_table]:border-collapse [&_td]:border [&_td]:border-encre/20 [&_td]:p-1.5 [&_th]:border [&_th]:border-encre/20 [&_th]:bg-fond-vide [&_th]:p-1.5 [&_th]:text-left [&_mark]:rounded-sm [&_mark]:px-0.5";
const SURLIGNE = "rgba(229, 223, 6, 0.3)";
// « @ » en début de mot, puis ce qu'on a tapé du nom (sans espace).
const ARROBASE = /(?:^|[\s(])@([\p{L}\p{N}._'-]{0,30})$/u;
// « : » en début de mot, puis au moins deux lettres du nom d'un emoji (comme
// Slack : « :th » propose 👍) ; et un nom refermé (« :wink: ») devient l'emoji.
const DEUX_POINTS = /(?:^|[\s(]):([a-z0-9_+-]{2,40})$/i;
const CODE_FERME = /:([a-z0-9_+-]{1,40}):$/i;

export type EditeurHandle = {
  focus: () => void;
  vider: () => void;
  // Put back what was written (a message taken back).
  remettre: (html: string) => void;
  html: () => string;
  // Insérer du texte là où était le curseur (le sélecteur d'emoji).
  inserer: (texte: string) => void;
  // Insert « @ » at the caret and open the mention list.
  citer: () => void;
  // Un fichier est encore en cours d'envoi : l'enregistrer maintenant le perdrait.
  enCours: () => boolean;
};

// What the conversation composer's « Aa » toggle needs.
export type FormeComposer = {
  ouverte: boolean;
  basculer: () => void;
  idBarre: string;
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
  onEntree?: () => void;
  // Échap quand aucune liste n'est ouverte ; renvoie vrai s'il a servi.
  onEchap?: () => boolean;
  // Flèche haut dans un champ vide (modifier sa dernière ligne) ; vrai s'il a servi.
  onFlecheHaut?: () => boolean;
  mentionnables?: Mentionnable[];
  chargerMentionnables?: () => void;
  // Les emojis « comme sur Slack » : « :nom » propose, « :nom: » remplace.
  emojis?: boolean;
  // Sans le bouton « A » : le composer d'un fil v1 n'a pas de barre (le clavier
  // garde ses raccourcis, Ctrl/Cmd + K compris).
  sansBarre?: boolean;
  // Des fichiers collés (une capture d'écran) : ils rejoignent les pièces jointes.
  onFichiers?: (fichiers: File[]) => void;
  // Les fichiers joints au texte : présent, la barre offre « Joindre un fichier » et
  // un fichier collé ou déposé se joint. Elle envoie le fichier (envoi direct) et rend
  // son `signed_id` ; le serveur le joint à l'enregistrement. Les fichiers déjà joints
  // du texte repris s'affichent toujours, avec « Retirer ».
  televerser?: (fichier: File) => Promise<string>;
  // The height of the writing area (classes); a composer stays small by default.
  hauteur?: string;
  // Bold and italic only (the member bio, as the v1 reduced editor): no
  // headings, link or blocks in the bar, and Ctrl/Cmd + K does nothing.
  minimal?: boolean;
  // Le texte d'une note : en plus, des cases à cocher, du surlignage et des
  // tableaux (barre d'outils, et ce que l'éditeur relit et renvoie).
  avance?: boolean;
  // A document that fills its parent (the My Bar notes panel): the writing
  // area takes the remaining height, and « A » plus the paperclip sit in a
  // footer of the same card instead of beside a short composer.
  plein?: boolean;
  // Format bar always visible above the writing area, no « A » toggle (meeting
  // notes): reads as a rich editor, not a one-line field.
  barreFixe?: boolean;
  // One bordered card for a conversation: toolbar on top (open at first),
  // borderless writing area, and `pied` as the action row: under the text, and
  // beside it only when the composer is wide (@xl), never in a side panel.
  conversation?: boolean;
  // The people a project is for read what is written here: the card changes colour,
  // and `pied` has its own line, wide enough to name them.
  withClient?: boolean;
  pied?: (forme: FormeComposer | null) => ReactNode;
  // Only what light Markdown keeps (a map's discussion, sent to Terranova): bold,
  // italic, strike, lists, quote and code; no underline, headings nor link tool.
  lightMarks?: boolean;
  // Hide the « Code » block tool (meeting notes).
  sansCode?: boolean;
};

type Commande = { cle: string; libelle: string; cmd: string; valeur?: string; etat?: string; icone: string };
const STYLES: Commande[] = [
  { cle: "gras", libelle: "Gras", cmd: "bold", etat: "bold", icone: "G" },
  { cle: "italique", libelle: "Italique", cmd: "italic", etat: "italic", icone: "I" },
  { cle: "barre", libelle: "Barré", cmd: "strikeThrough", etat: "strikeThrough", icone: "S" },
  { cle: "souligne", libelle: "Souligné", cmd: "underline", etat: "underline", icone: "U" },
];
const TITRES: Commande[] = [
  { cle: "paragraphe", libelle: "Paragraphe", cmd: "formatBlock", valeur: "p", icone: "" },
  { cle: "grand", libelle: "Grand titre", cmd: "formatBlock", valeur: "h2", icone: "" },
  { cle: "moyen", libelle: "Titre moyen", cmd: "formatBlock", valeur: "h3", icone: "" },
  { cle: "petit", libelle: "Petit titre", cmd: "formatBlock", valeur: "h4", icone: "" },
  { cle: "effacer", libelle: "Effacer la mise en forme", cmd: "removeFormat", icone: "" },
];
const BLOCS: Commande[] = [
  { cle: "citer", libelle: "Citer", cmd: "formatBlock", valeur: "blockquote", icone: "❝" },
  { cle: "code", libelle: "Code", cmd: "formatBlock", valeur: "pre", icone: "</>" },
  { cle: "puces", libelle: "Liste à puces", cmd: "insertUnorderedList", etat: "insertUnorderedList", icone: "•" },
  { cle: "numeros", libelle: "Liste numérotée", cmd: "insertOrderedList", etat: "insertOrderedList", icone: "1." },
];
// Conversation toolbar reads B I U S, like a writing bar, without changing the
// v1 order used by notes and the « A » toggle.
const GLYPHES_CONVERSATION: Record<string, string> = { gras: "B", italique: "I", souligne: "U", barre: "S" };
const ORDRE_STYLES_CONVERSATION = ["gras", "italique", "souligne", "barre"];
const ORDRE_BLOCS_CONVERSATION = ["puces", "numeros", "citer", "code"];

const commander = (cmd: string, valeur?: string) => {
  // `execCommand` reste le seul outil d'édition commun à tous les navigateurs.
  if (typeof document.execCommand === "function") document.execCommand(cmd, false, valeur);
};

const normaliserLien = (url: string) => {
  const u = url.trim();
  if (!u) return "";
  if (/^(https?:|mailto:)/i.test(u)) return u;
  if (/^[a-z][\w+.-]*:/i.test(u)) return "";
  return `https://${u}`;
};

export const EditeurRiche = forwardRef<EditeurHandle, Props>(function EditeurRiche(
  { id, label, placeholder, initial, describedBy, invalid, labelledBy, onChange, onEntree, onEchap, onFlecheHaut, mentionnables, chargerMentionnables, emojis = false, sansBarre, onFichiers, televerser, hauteur, minimal = false, avance = false, plein = false, barreFixe = false, sansCode = false, conversation = false, lightMarks = false, withClient = false, pied },
  ref,
) {
  const zone = useRef<HTMLDivElement>(null);
  const selection = useRef<Range | null>(null);
  // Latest mention scan, so `inserer` / `citer` can open the list after they run.
  const analyserMention = useRef<() => void>(() => {});
  const [vide, setVide] = useState(() => corpsVide(initial));
  // Les envois en cours (leurs noms), ce qui a échoué, et ce que le lecteur d'écran doit dire.
  const [envois, setEnvois] = useState<{ cle: number; nom: string }[]>([]);
  const [echecs, setEchecs] = useState<string[]>([]);
  const [dit, setDit] = useState("");
  const nEnvois = useRef(0);
  const compteur = useRef(0);
  const choixFichier = useRef<HTMLInputElement>(null);
  // The conversation composer opens on one line, its format bar behind « Aa ».
  const [barre, setBarre] = useState(barreFixe);
  const carte = plein || barreFixe;
  const barreVisible = !sansBarre && (barreFixe || barre);
  const barreEnHaut = barreFixe || !plein || conversation;
  const outilBarre = barreFixe ? outilFixe : `${outil}${conversation ? " shrink-0" : ""}`;
  const menuPanneau = barreEnHaut ? "absolute left-0 top-full z-30 mt-1" : "absolute bottom-full left-0 z-30 mb-1";
  const blocs = sansCode ? BLOCS.filter((c) => c.cle !== "code") : BLOCS;
  const stylesBase = minimal ? STYLES.filter((c) => c.cle === "gras" || c.cle === "italique") : lightMarks ? STYLES.filter((c) => c.cle !== "souligne") : STYLES;
  const parCle = (source: Commande[], ordre: string[]) => ordre.flatMap((cle) => {
    const c = source.find((x) => x.cle === cle);
    return c ? [c] : [];
  });
  const stylesAffiches = conversation && !minimal ? parCle(stylesBase, ORDRE_STYLES_CONVERSATION) : stylesBase;
  const blocsAffiches = conversation ? parCle(blocs, ORDRE_BLOCS_CONVERSATION) : blocs;
  const [titres, setTitres] = useState(false);
  const [lien, setLien] = useState<{ url: string; erreur: boolean } | null>(null);
  const [etats, setEtats] = useState<Record<string, boolean>>({});
  // Là où est le curseur d'une note : dans un tableau, sur une case, sur du surlignage.
  const [lieu, setLieu] = useState({ tableau: false, tache: false, surligne: false });
  const [requete, setRequete] = useState<string | null>(null);
  const [requeteEmoji, setRequeteEmoji] = useState<string | null>(null);
  const [tableEmojis, setTableEmojis] = useState<Emoji[] | null>(emojisCharges);
  // Minuterie du blur : annulée au démontage, sinon elle touche un composant parti.
  const fermetureListe = useRef<number | undefined>(undefined);
  useEffect(() => () => window.clearTimeout(fermetureListe.current), []);
  const [actif, setActif] = useState(0);
  const listeId = `${id}-mentions`;

  useLayoutEffect(() => {
    if (zone.current) {
      zone.current.innerHTML = assainir(initial, avance);
      habillerTout(zone.current);
    }
    // Des paragraphes `<p>` comme Lexxy, pas les `<div>` par défaut de Chrome.
    commander("defaultParagraphSeparator", "p");
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  // Le HTML qui part : sans la parure des pièces ; pour une note, repassé par
  // l'assainisseur (un surlignage posé par le navigateur devient un `mark`).
  const lireHtml = () => {
    if (!zone.current) return "";
    const brut = depouiller(zone.current);
    return avance ? assainir(brut, true) : brut;
  };

  const signaler = () => {
    const html = lireHtml();
    setVide(corpsVide(html));
    onChange?.(html);
  };

  // ── Les fichiers joints ─────────────────────────────────────────────────
  const insererPiece = (fichier: File, signedId: string) => {
    const z = zone.current;
    if (!z) return;
    const piece = nouvellePiece(fichier, signedId);
    const r = selection.current && z.contains(selection.current.startContainer) ? selection.current.cloneRange() : document.createRange();
    if (!z.contains(r.startContainer)) {
      r.selectNodeContents(z);
      r.collapse(false);
    }
    r.collapse(false);
    r.insertNode(piece);
    const apres = document.createTextNode("\u00a0");
    piece.after(apres);
    const suite = document.createRange();
    suite.setStartAfter(apres);
    suite.collapse(true);
    selection.current = suite;
    signaler();
  };

  const joindre = async (fichiers: File[]) => {
    if (!televerser) return;
    setEchecs([]);
    await Promise.all(
      fichiers.map(async (fichier) => {
        const cle = ++compteur.current;
        nEnvois.current += 1;
        setEnvois((e) => [...e, { cle, nom: fichier.name }]);
        try {
          const signedId = await televerser(fichier);
          insererPiece(fichier, signedId);
          setDit(`Fichier joint : ${fichier.name}.`);
        } catch (err) {
          const trop = err instanceof ApiError && err.code === "too_large";
          setEchecs((e) => [...e, trop ? `« ${fichier.name} » est trop lourd (100 Mo au plus).` : `« ${fichier.name} » n'a pas pu être envoyé. Réessaie.`]);
        } finally {
          nEnvois.current -= 1;
          setEnvois((e) => e.filter((x) => x.cle !== cle));
        }
      }),
    );
  };

  const retirerPiece = (bouton: HTMLElement) => {
    const piece = bouton.closest(SELECTEUR_PIECE);
    if (!piece) return;
    const nom = nomDeLaPiece(piece);
    const contenu = contenuDeLEditeur(piece);
    piece.remove();
    signaler();
    zone.current?.focus();
    setDit(contenu || estBloc(piece) ? `Retiré : ${nom}.` : `Fichier retiré : ${nom}.`);
  };

  useImperativeHandle(ref, () => {
    const poser = (texte: string) => {
      const z = zone.current;
      if (!z) return;
      z.focus();
      const sel = document.getSelection();
      if (sel && selection.current && z.contains(selection.current.startContainer)) {
        sel.removeAllRanges();
        sel.addRange(selection.current);
      }
      const avant = z.textContent ?? "";
      let pose = false;
      if (typeof document.execCommand === "function") {
        try {
          pose = document.execCommand("insertText", false, texte) && (z.textContent ?? "") !== avant;
        } catch {
          pose = false;
        }
      }
      if (!pose) {
        const fin = z.lastElementChild ?? z;
        const noeud = document.createTextNode(texte);
        fin.append(noeud);
        if (sel) {
          const r = document.createRange();
          r.setStart(noeud, noeud.length);
          r.collapse(true);
          sel.removeAllRanges();
          sel.addRange(r);
          selection.current = r.cloneRange();
        }
      }
      signaler();
      analyserMention.current();
    };
    return {
      focus: () => zone.current?.focus(),
      vider: () => {
        if (zone.current) zone.current.innerHTML = "";
        setVide(true);
        setRequete(null);
        setRequeteEmoji(null);
      },
      remettre: (html) => {
        if (!zone.current) return;
        zone.current.innerHTML = html;
        setVide(!html);
        signaler();
      },
      html: lireHtml,
      enCours: () => nEnvois.current > 0,
      inserer: poser,
      citer: () => {
        const z = zone.current;
        const brut = (z?.textContent ?? "").replace(/\u00a0/g, " ");
        poser(brut.length > 0 && !/[\s(]$/.test(brut) ? " @" : "@");
      },
    };
  });

  // La sélection dans l'éditeur, gardée pour qu'un outil de la barre (ou le
  // champ du lien) agisse là où l'on était.
  useEffect(() => {
    const garder = () => {
      const sel = document.getSelection();
      if (!sel || sel.rangeCount === 0 || !zone.current?.contains(sel.anchorNode)) return;
      selection.current = sel.getRangeAt(0).cloneRange();
      if (avance) {
        const ou = (s: string) => Boolean(autour(selection.current, s));
        setLieu({ tableau: ou("td, th"), tache: ou("li[role=checkbox]"), surligne: ou(SURLIGNAGE) });
      }
      if (typeof document.queryCommandState === "function") {
        const e: Record<string, boolean> = {};
        for (const c of [...STYLES, ...BLOCS]) if (c.etat) e[c.cle] = safeState(c.etat);
        setEtats(e);
      }
    };
    document.addEventListener("selectionchange", garder);
    return () => document.removeEventListener("selectionchange", garder);
  }, []);

  // L'élément de la zone qui entoure le curseur (ou la sélection).
  const autour = (r: Range | null, selecteur: string): HTMLElement | null => {
    const n = r?.startContainer;
    const el = n && (n.nodeType === Node.ELEMENT_NODE ? (n as HTMLElement) : n.parentElement);
    const trouve = el ? el.closest<HTMLElement>(selecteur) : null;
    return trouve && zone.current?.contains(trouve) ? trouve : null;
  };

  const dansUneListe = () => {
    const sel = document.getSelection();
    return Boolean(sel && sel.rangeCount > 0 && autour(sel.getRangeAt(0), "li"));
  };

  // ── Les outils d'une note : cases à cocher, surlignage, tableaux ────────
  const basculerCase = (li: HTMLElement) => {
    li.setAttribute("aria-checked", li.getAttribute("aria-checked") === "true" ? "false" : "true");
    setDit(li.getAttribute("aria-checked") === "true" ? "Tâche cochée." : "Tâche décochée.");
    signaler();
  };

  const listeDeTaches = () => {
    restaurer();
    let li = autour(selection.current, "li");
    if (!li) {
      commander("insertUnorderedList");
      const sel = document.getSelection();
      const n = sel && sel.rangeCount > 0 ? sel.getRangeAt(0).startContainer : null;
      const el = n && (n.nodeType === Node.ELEMENT_NODE ? (n as HTMLElement) : n.parentElement);
      li = el && zone.current?.contains(el) ? el.closest("li") : null;
    }
    const liste = li?.parentElement;
    if (!li || !liste) return;
    const active = li.getAttribute("role") === "checkbox";
    if (active) liste.removeAttribute("__lexicallisttype");
    else liste.setAttribute("__lexicallisttype", "check");
    liste.querySelectorAll(":scope > li").forEach((x) => {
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
    signaler();
  };

  const cocher = () => {
    const li = autour(selection.current, "li[role=checkbox]");
    if (li) basculerCase(li);
  };

  const surligner = () => {
    restaurer();
    const deja = autour(selection.current, SURLIGNAGE);
    if (deja) {
      deja.replaceWith(...deja.childNodes);
    } else {
      commander("styleWithCSS", "true");
      commander("hiliteColor", SURLIGNE);
      // Remis à faux aussitôt : sinon Gras, Italique, Souligné et Barré
      // écriraient des span style que assainir déballe (perte silencieuse).
      commander("styleWithCSS", "false");
    }
    signaler();
  };

  const celluleVide = (nom: string) => {
    const c = document.createElement(nom);
    c.appendChild(document.createElement("br"));
    return c;
  };

  const insererTableau = () => {
    restaurer();
    const ligne = (nom: string) => `<tr>${`<${nom}><br></${nom}>`.repeat(3)}</tr>`;
    commander("insertHTML", `<table><tbody>${ligne("th")}${ligne("td")}</tbody></table><p><br></p>`);
    signaler();
  };

  const ligneEnPlus = () => {
    const cellule = autour(selection.current, "td, th");
    const ligne = cellule?.closest("tr");
    if (!ligne) return;
    const neuve = document.createElement("tr");
    [...ligne.children].forEach(() => neuve.appendChild(celluleVide("td")));
    ligne.after(neuve);
    (neuve.firstElementChild as HTMLElement | null)?.focus?.();
    setDit("Ligne ajoutée au tableau.");
    signaler();
  };

  const colonneEnPlus = () => {
    const cellule = autour(selection.current, "td, th");
    const tableau = cellule?.closest("table");
    if (!cellule || !tableau) return;
    const rang = [...(cellule.parentElement?.children ?? [])].indexOf(cellule);
    tableau.querySelectorAll("tr").forEach((tr) => {
      const voisine = tr.children[rang];
      const neuve = celluleVide(voisine?.tagName.toLowerCase() === "th" ? "th" : "td");
      if (voisine) voisine.after(neuve);
      else tr.appendChild(neuve);
    });
    setDit("Colonne ajoutée au tableau.");
    signaler();
  };

  const retirerTableau = () => {
    const tableau = autour(selection.current, "table");
    if (!tableau) return;
    tableau.remove();
    zone.current?.focus();
    setDit("Tableau retiré.");
    signaler();
  };

  const restaurer = () => {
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
  const caracteresAvantCurseur = () => {
    const sel = document.getSelection();
    const z = zone.current;
    if (!z || !sel?.isCollapsed || sel.anchorNode?.nodeType !== Node.TEXT_NODE || sel.anchorOffset === 0 || !z.contains(sel.anchorNode)) return null;
    const r = document.createRange();
    r.setStart(z, 0);
    r.setEnd(sel.anchorNode, sel.anchorOffset);
    return r.toString().length;
  };
  const poserCurseurApres = (caracteres: number) => {
    if (!zone.current) return;
    const textes = document.createTreeWalker(zone.current, NodeFilter.SHOW_TEXT);
    let reste = caracteres;
    while (textes.nextNode()) {
      const noeud = textes.currentNode as Text;
      if (reste <= noeud.length) {
        document.getSelection()?.collapse(noeud, reste);
        return;
      }
      reste -= noeud.length;
    }
  };

  const appliquer = (c: Commande) => {
    restaurer();
    // A title (or quote) asked for inside a list item: Chrome would wrap the
    // whole list in it (`<h2><ul>…`). Leave the list first, then format the line.
    if (c.cmd === "formatBlock") {
      const sel = document.getSelection();
      const depart = sel && sel.rangeCount > 0 ? sel.getRangeAt(0).startContainer : null;
      const el = depart && (depart.nodeType === Node.ELEMENT_NODE ? (depart as Element) : depart.parentElement);
      const liste = el?.closest("li")?.closest("ul, ol");
      if (liste && zone.current?.contains(liste)) commander(liste.tagName === "OL" ? "insertOrderedList" : "insertUnorderedList");
    }
    const place = /^insert(Un)?orderedList$/i.test(c.cmd) ? caracteresAvantCurseur() : null;
    commander(c.cmd, c.valeur);
    if (place !== null) poserCurseurApres(place);
    signaler();
  };

  // ── La liste « @ » ──────────────────────────────────────────────────────
  const analyser = () => {
    const sel = document.getSelection();
    const rien = () => {
      setRequete(null);
      setRequeteEmoji(null);
    };
    if (!sel || sel.rangeCount === 0 || !sel.isCollapsed) return rien();
    const r = sel.getRangeAt(0);
    const noeud = r.startContainer;
    if (noeud.nodeType !== Node.TEXT_NODE || !zone.current?.contains(noeud)) return rien();
    const avant = (noeud.textContent ?? "").slice(0, r.startOffset);
    const m = avant.match(ARROBASE);
    if (m) {
      chargerMentionnables?.();
      if (m[1] !== requete) setActif(0);
    }
    setRequete(m ? m[1]! : null);
    const e = !m && emojis ? avant.match(DEUX_POINTS) : null;
    if (e) {
      if (!tableEmojis) void chargerEmojis().then(setTableEmojis);
      if (e[1] !== requeteEmoji) setActif(0);
    }
    setRequeteEmoji(e ? e[1]! : null);
  };

  // « :wink: » refermé juste avant le curseur : le nom devient son emoji.
  const remplacerCode = () => {
    if (!emojis || !tableEmojis) return;
    const sel = document.getSelection();
    if (!sel || sel.rangeCount === 0 || !sel.isCollapsed) return;
    const r = sel.getRangeAt(0);
    const noeud = r.startContainer;
    if (noeud.nodeType !== Node.TEXT_NODE || !zone.current?.contains(noeud)) return;
    const avant = (noeud.textContent ?? "").slice(0, r.startOffset);
    const m = avant.match(CODE_FERME);
    const car = m ? emojiDuNom(tableEmojis, m[1]!) : null;
    if (!m || !car) return;
    remplacerAvantCurseur(noeud as Text, r.startOffset, m[0].length, car);
  };

  // Remplace les `longueur` caractères avant le curseur par `texte`, curseur après.
  const remplacerAvantCurseur = (noeud: Text, fin: number, longueur: number, texte: string) => {
    const sel = document.getSelection();
    const tout = noeud.textContent ?? "";
    const debut = fin - longueur;
    noeud.textContent = tout.slice(0, debut) + texte + tout.slice(fin);
    const apres = document.createRange();
    apres.setStart(noeud, debut + texte.length);
    apres.collapse(true);
    sel?.removeAllRanges();
    sel?.addRange(apres);
    selection.current = apres.cloneRange();
  };
  analyserMention.current = analyser;

  const propositions =
    requete === null
      ? []
      : (mentionnables ?? []).filter((p) => plier(`${p.cherche} ${p.nom}`).includes(plier(requete))).slice(0, MAX_PROPOSITIONS);
  const ouverte = requete !== null && propositions.length > 0;
  const propositionsEmoji = !ouverte && requeteEmoji !== null && tableEmojis ? chercherEmojis(tableEmojis, requeteEmoji) : [];
  const ouverteEmoji = propositionsEmoji.length > 0;
  const listeOuverte = ouverte || ouverteEmoji;
  const nOptions = ouverte ? propositions.length : propositionsEmoji.length;

  // La liste s'ouvre là où il y a de la place, bornée à ce que l'écran visible
  // (clavier ouvert compris, d'où `visualViewport`) laisse au-dessus ou
  // au-dessous du champ ; l'option active reste toujours à l'écran.
  const [place, setPlace] = useState<{ dessus: boolean; hauteur: number }>({ dessus: true, hauteur: 288 });
  useLayoutEffect(() => {
    if (!listeOuverte) return;
    const mesurer = () => {
      const champ = zone.current;
      if (!champ) return;
      const vv = window.visualViewport;
      const haut = vv?.offsetTop ?? 0;
      const bas = vv ? vv.offsetTop + vv.height : window.innerHeight;
      let r = champ.getBoundingClientRect();
      // Le clavier vient de s'ouvrir sur le champ et l'a caché : on le ramène,
      // comme le navigateur le fait pour un champ qui prend le focus.
      if (document.activeElement === champ && (r.bottom > bas || r.top < haut)) {
        window.scrollBy(0, r.bottom > bas ? r.bottom - bas + 8 : r.top - haut - 8);
        r = champ.getBoundingClientRect();
      }
      const dessus = r.top - haut - 8;
      const dessous = bas - r.bottom - 8;
      const auDessus = dessus >= dessous || dessus >= 288;
      setPlace({ dessus: auDessus, hauteur: Math.max(44, Math.min(288, auDessus ? dessus : dessous)) });
    };
    mesurer();
    const vv = window.visualViewport;
    vv?.addEventListener("resize", mesurer);
    vv?.addEventListener("scroll", mesurer);
    window.addEventListener("resize", mesurer);
    window.addEventListener("scroll", mesurer, true);
    return () => {
      vv?.removeEventListener("resize", mesurer);
      vv?.removeEventListener("scroll", mesurer);
      window.removeEventListener("resize", mesurer);
      window.removeEventListener("scroll", mesurer, true);
    };
  }, [listeOuverte]);
  // L'option active ramenée en vue en faisant défiler la LISTE seule : un
  // `scrollIntoView` ferait aussi défiler la page, et l'éditeur avec.
  useEffect(() => {
    if (!listeOuverte) return;
    const liste = document.getElementById(listeId);
    const option = document.getElementById(`${listeId}-${Math.min(actif, nOptions - 1)}`);
    if (!liste || !option) return;
    if (option.offsetTop < liste.scrollTop) liste.scrollTop = option.offsetTop;
    else if (option.offsetTop + option.offsetHeight > liste.scrollTop + liste.clientHeight)
      liste.scrollTop = option.offsetTop + option.offsetHeight - liste.clientHeight;
  }, [listeOuverte, actif, listeId, nOptions, place.hauteur]);

  const choisir = (p: Mentionnable) => {
    const sel = document.getSelection();
    if (!sel || sel.rangeCount === 0) return;
    const r = sel.getRangeAt(0);
    const noeud = r.startContainer;
    if (noeud.nodeType !== Node.TEXT_NODE || requete === null) return;
    const texte = noeud.textContent ?? "";
    const debut = r.startOffset - requete.length - 1;
    const insere = `@${p.inserer}\u00a0`;
    noeud.textContent = texte.slice(0, debut) + insere + texte.slice(r.startOffset);
    const apres = document.createRange();
    apres.setStart(noeud, debut + insere.length);
    apres.collapse(true);
    sel.removeAllRanges();
    sel.addRange(apres);
    setRequete(null);
    signaler();
  };

  const choisirEmoji = (emoji: Emoji) => {
    const sel = document.getSelection();
    if (!sel || sel.rangeCount === 0 || requeteEmoji === null) return;
    const r = sel.getRangeAt(0);
    if (r.startContainer.nodeType !== Node.TEXT_NODE) return;
    remplacerAvantCurseur(r.startContainer as Text, r.startOffset, requeteEmoji.length + 1, emoji.car);
    setRequeteEmoji(null);
    signaler();
  };

  const surTouche = (e: KeyboardEvent<HTMLDivElement>) => {
    if (listeOuverte) {
      if (e.key === "ArrowDown" || e.key === "ArrowUp") {
        e.preventDefault();
        const n = nOptions;
        setActif((a) => (a + (e.key === "ArrowDown" ? 1 : -1) + n) % n);
        return;
      }
      if ((e.key === "Enter" && !e.metaKey && !e.ctrlKey) || e.key === "Tab") {
        e.preventDefault();
        const i = Math.min(actif, nOptions - 1);
        if (ouverte) choisir(propositions[i]!);
        else choisirEmoji(propositionsEmoji[i]!);
        return;
      }
      if (e.key === "Escape") {
        e.preventDefault();
        e.stopPropagation();
        setRequete(null);
        setRequeteEmoji(null);
        return;
      }
    }
    if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === "k") {
      e.preventDefault();
      if (minimal || lightMarks) return;
      ouvrirLien();
      return;
    }
    if (lightMarks && (e.metaKey || e.ctrlKey) && e.key.toLowerCase() === "u") return e.preventDefault();
    // Tab passe d'une cellule à la suivante ; dans la dernière, il ajoute une ligne.
    if (avance && e.key === "Tab" && !e.shiftKey && !e.altKey && !e.metaKey && !e.ctrlKey) {
      const sel = document.getSelection();
      const cellule = sel && sel.rangeCount > 0 ? autour(sel.getRangeAt(0), "td, th") : null;
      if (cellule) {
        e.preventDefault();
        const toutes = [...(cellule.closest("table")?.querySelectorAll("td, th") ?? [])];
        const suivante = toutes[toutes.indexOf(cellule) + 1] as HTMLElement | undefined;
        if (!suivante) {
          selection.current = sel!.getRangeAt(0).cloneRange();
          return ligneEnPlus();
        }
        const r = document.createRange();
        r.selectNodeContents(suivante);
        r.collapse(true);
        sel!.removeAllRanges();
        sel!.addRange(r);
        return;
      }
    }
    if (e.key === "Escape" && onEchap?.()) {
      e.preventDefault();
      return;
    }
    if (e.key === "ArrowUp" && !e.metaKey && !e.ctrlKey && !e.altKey && !e.shiftKey && corpsVide(zone.current?.innerHTML ?? "") && onFlecheHaut?.()) {
      e.preventDefault();
      return;
    }
    // Comme `chat_composer_controller.js` : Maj ou Alt + Entrée passent à la
    // ligne, une composition IME garde Entrée ; au doigt, Entrée passe à la
    // ligne ; Ctrl/Cmd + Entrée envoie toujours, partout.
    // Where Enter sends, Shift + Enter inside a list adds an item (as in Slack),
    // and leaves the list from an empty one: nothing else could add an item.
    const nouvelElement = Boolean(onEntree) && e.shiftKey && !e.metaKey && !e.ctrlKey && dansUneListe();
    if (e.key === "Enter" && (e.altKey || nouvelElement) && !e.nativeEvent.isComposing) {
      // Le navigateur ne fait rien d'Alt + Entrée dans un contentEditable.
      e.preventDefault();
      commander("insertParagraph");
      signaler();
      return;
    }
    if (!onEntree || e.key !== "Enter" || e.shiftKey || e.nativeEvent.isComposing) return;
    if (e.metaKey || e.ctrlKey || !tactile()) {
      e.preventDefault();
      onEntree();
    }
  };

  const coller = (e: ClipboardEvent<HTMLDivElement>) => {
    const fichiers = [...(e.clipboardData.files ?? [])];
    if (fichiers.length > 0 && televerser) {
      e.preventDefault();
      void joindre(fichiers);
      return;
    }
    if (fichiers.length > 0 && onFichiers) {
      e.preventDefault();
      onFichiers(fichiers);
      return;
    }
    const html = e.clipboardData.getData("text/html");
    const texte = e.clipboardData.getData("text/plain");
    e.preventDefault();
    if (html) commander("insertHTML", assainir(html, avance));
    else commander("insertText", texte);
    signaler();
  };

  // ── Le lien ─────────────────────────────────────────────────────────────
  const champLien = useRef<HTMLInputElement>(null);
  const boutonLien = useRef<HTMLButtonElement>(null);
  const ancreTitres = useRef<HTMLButtonElement>(null);
  const barreDefil = useRef<HTMLDivElement>(null);
  const [ancres, setAncres] = useState<{ titres: CSSProperties; lien: CSSProperties } | null>(null);
  const [suiteBarre, setSuiteBarre] = useState(false);
  const ouvrirLien = () => {
    const sel = document.getSelection();
    if (sel && sel.rangeCount > 0 && zone.current?.contains(sel.anchorNode)) selection.current = sel.getRangeAt(0).cloneRange();
    setBarre(true);
    setLien({ url: "", erreur: false });
  };
  useEffect(() => {
    if (lien && document.activeElement !== champLien.current) champLien.current?.focus({ preventScroll: true });
  }, [lien !== null]); // eslint-disable-line react-hooks/exhaustive-deps
  // Conversation and document toolbars scroll sideways (and the document card
  // clips its overflow): their menus are portaled so they are not clipped.
  const flottant = conversation || barreFixe;
  useLayoutEffect(() => {
    if (!flottant || (!titres && !lien)) return;
    const boite = (el: HTMLElement | null, largeur: number, hauteur: number): CSSProperties => {
      const b = el?.getBoundingClientRect();
      if (!b) return { position: "fixed", visibility: "hidden" };
      const left = Math.min(Math.max(8, b.left), window.innerWidth - largeur - 8);
      const dessous = window.innerHeight - b.bottom;
      const top = dessous >= hauteur + 8 || dessous >= b.top ? b.bottom + 4 : Math.max(8, b.top - hauteur - 4);
      return { position: "fixed", top, left, width: largeur, zIndex: 50 };
    };
    const caler = () => setAncres({ titres: boite(ancreTitres.current, 224, 248), lien: boite(boutonLien.current, 288, 220) });
    caler();
    window.addEventListener("resize", caler);
    window.addEventListener("scroll", caler, true);
    return () => {
      window.removeEventListener("resize", caler);
      window.removeEventListener("scroll", caler, true);
    };
  }, [flottant, titres, lien]);
  // A click outside the open menu (in the text, elsewhere on the page) closes it.
  useEffect(() => {
    if (!titres && !lien) return;
    const dehors = (e: PointerEvent) => {
      const cible = e.target as Node;
      if ((cible as Element).closest?.("[data-panneau]") || ancreTitres.current?.contains(cible) || boutonLien.current?.contains(cible)) return;
      setTitres(false);
      setLien(null);
    };
    document.addEventListener("pointerdown", dehors, true);
    return () => document.removeEventListener("pointerdown", dehors, true);
  }, [titres, lien]);
  // Fade the format bar only while more tools sit off to the right.
  useLayoutEffect(() => {
    const el = barreDefil.current;
    if (!conversation || !el) return;
    const mesurer = () => setSuiteBarre(el.scrollLeft + el.clientWidth < el.scrollWidth - 2);
    mesurer();
    const ro = typeof ResizeObserver === "function" ? new ResizeObserver(mesurer) : null;
    ro?.observe(el);
    el.addEventListener("scroll", mesurer, { passive: true });
    window.addEventListener("resize", mesurer);
    return () => {
      ro?.disconnect();
      el.removeEventListener("scroll", mesurer);
      window.removeEventListener("resize", mesurer);
    };
  }, [conversation, barre, sansBarre]);
  const fermerLien = () => {
    setLien(null);
    restaurer();
  };
  const lier = () => {
    const url = normaliserLien(lien?.url ?? "");
    if (!url) return setLien((l) => l && { ...l, erreur: true });
    setLien(null);
    restaurer();
    if (selection.current && !selection.current.collapsed) commander("createLink", url);
    else commander("insertHTML", `<a href="${url.replace(/"/g, "&quot;")}">${url.replace(/&/g, "&amp;").replace(/</g, "&lt;")}</a>`);
    signaler();
  };
  const delier = () => {
    setLien(null);
    restaurer();
    commander("unlink");
    signaler();
  };

  // La barre : un seul arrêt de tabulation, les flèches passent d'un outil à l'autre.
  const surToucheBarre = (e: KeyboardEvent<HTMLDivElement>) => {
    if (!["ArrowLeft", "ArrowRight", "Home", "End"].includes(e.key) || (e.target as HTMLElement).closest("[data-panneau]")) return;
    const outils = [...e.currentTarget.querySelectorAll<HTMLElement>("[data-outil]")];
    const i = outils.indexOf(document.activeElement as HTMLElement);
    const j = e.key === "Home" ? 0 : e.key === "End" ? outils.length - 1 : (i + (e.key === "ArrowRight" ? 1 : -1) + outils.length) % outils.length;
    e.preventDefault();
    outils.forEach((o, k) => (o.tabIndex = k === j ? 0 : -1));
    outils[j]?.focus();
  };
  const garderSelection = (e: React.MouseEvent) => e.preventDefault();

  const bouton = (c: Commande, premier = false) => (
    <button
      key={c.cle}
      type="button"
      data-outil
      tabIndex={premier ? 0 : -1}
      aria-label={c.libelle}
      title={c.libelle}
      aria-pressed={c.etat ? Boolean(etats[c.cle]) : undefined}
      onMouseDown={garderSelection}
      onClick={() => appliquer(c)}
      className={`${outilBarre} ${c.cle === "gras" ? "font-bold" : c.cle === "italique" ? "italic" : c.cle === "barre" ? "line-through" : c.cle === "souligne" ? "underline" : ""}`}
    >
      <span aria-hidden="true">{conversation ? (GLYPHES_CONVERSATION[c.cle] ?? c.icone) : c.icone}</span>
    </button>
  );

  const outilNote = (cle: string, libelle: string, icone: string, action: () => void, presse?: boolean, inactif = false) => (
    <button
      key={cle}
      type="button"
      data-outil
      tabIndex={-1}
      aria-label={libelle}
      title={libelle}
      aria-pressed={presse}
      aria-disabled={inactif || undefined}
      onMouseDown={garderSelection}
      onClick={inactif ? undefined : action}
      className={inactif ? `${outilBarre} opacity-40` : outilBarre}
    >
      <span aria-hidden="true">{icone}</span>
    </button>
  );

  const joindreUi = televerser && (
    <>
      <button
        type="button"
        data-outil={barreFixe ? true : undefined}
        tabIndex={barreFixe ? -1 : undefined}
        aria-label="Joindre un fichier"
        title="Joindre un fichier"
        onMouseDown={garderSelection}
        onClick={() => choixFichier.current?.click()}
        className={`${outilBarre} flex-none`}
      >
        <span aria-hidden="true">📎</span>
      </button>
      <input
        ref={choixFichier}
        type="file"
        multiple
        hidden
        tabIndex={-1}
        data-testid="joindre-fichier"
        onChange={(e) => {
          const fichiers = [...(e.target.files ?? [])];
          e.target.value = "";
          if (fichiers.length > 0) void joindre(fichiers);
        }}
      />
    </>
  );

  const boutons = (
    <>
      {!sansBarre && !barreFixe && !conversation && (
        <button
          type="button"
          aria-label="Mise en forme"
          title="Mise en forme"
          aria-expanded={barre}
          aria-controls={barre ? `${id}-barre` : undefined}
          onMouseDown={garderSelection}
          onClick={() => setBarre((b) => !b)}
          className={`${outil} flex-none font-bold`}
        >
          <span aria-hidden="true">A</span>
        </button>
      )}
      {!barreFixe && !conversation && joindreUi}
    </>
  );

  // Les paragraphes s'écartent comme à la lecture (`[&_p]:my-2` des corps rendus) :
  // on voit pendant l'écriture si Entrée ouvre un paragraphe ou si Maj + Entrée
  // passe à la ligne. La Messagerie (`emojis`) colle ses paragraphes, comme son fil.
  const paragraphes = emojis ? "" : "leading-relaxed [&_p]:my-2 [&>:first-child]:mt-0 [&>:last-child]:mb-0";
  const zoneClasse = `block w-full overflow-y-auto px-3 py-2 text-[15px] text-encre ${paragraphes} [overflow-wrap:anywhere] [&_blockquote]:border-l-4 [&_blockquote]:border-encre/15 [&_blockquote]:pl-3 [&_h2]:text-lg [&_h2]:font-bold [&_h3]:font-bold [&_h4]:font-bold [&_a]:text-prune [&_a]:underline [&_ol]:list-decimal [&_ol]:pl-6 [&_pre]:whitespace-pre-wrap [&_pre]:rounded [&_pre]:bg-fond-vide [&_pre]:p-2 [&_ul]:list-disc [&_ul]:pl-6 ${avance ? NOTE : ""} ${focus}`;

  const flotter = (noeud: ReactNode) => (flottant ? createPortal(noeud, document.body) : noeud);

  const barreOutils = barreVisible && (
        <div className={conversation ? "relative" : "contents"}>
        <div
          ref={barreDefil}
          role="toolbar"
          aria-label="Mise en forme"
          aria-controls={id}
          id={`${id}-barre`}
          onKeyDown={surToucheBarre}
          className={`relative flex items-center gap-0.5 ${barreFixe || conversation ? "flex-nowrap overflow-x-auto overscroll-x-contain [scrollbar-width:thin]" : "flex-wrap"} ${barreEnHaut ? "shrink-0 border-b border-encre/10 px-1 py-0.5" : "order-2 shrink-0 border-t border-encre/10 px-1 py-0.5"}`}
        >
          {stylesAffiches.map((c, i) => bouton(c, i === 0))}
          {conversation && !minimal && <span aria-hidden="true" className="mx-1 h-5 w-px shrink-0 self-center bg-encre/15" />}
          {!minimal && (<>
          {!lightMarks && (<>
          <span className="shrink-0">
            <button
              ref={ancreTitres}
              type="button"
              data-outil
              tabIndex={-1}
              aria-label="Titres"
              title="Titres"
              aria-haspopup="menu"
              aria-expanded={titres}
              onMouseDown={garderSelection}
              onClick={() => setTitres((t) => !t)}
              className={`${outilBarre} gap-0.5`}
            >
              <span aria-hidden="true" className="text-[1.15em] leading-none">¶</span>
              <svg viewBox="0 0 24 24" className="h-3 w-3 shrink-0" fill="none" stroke="currentColor" strokeWidth={2.5} strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                <path d="m6 9 6 6 6-6" />
              </svg>
            </button>
            {titres && flotter(
              <span
                role="menu"
                data-panneau
                aria-label="Titres"
                onKeyDown={(e) => {
                  const items = [...e.currentTarget.querySelectorAll<HTMLElement>("[role=menuitem]")];
                  const i = items.indexOf(document.activeElement as HTMLElement);
                  if (e.key === "Escape") {
                    e.preventDefault();
                    e.stopPropagation();
                    setTitres(false);
                    (flottant ? ancreTitres.current : (e.currentTarget.previousElementSibling as HTMLElement | null))?.focus();
                  } else if (e.key === "ArrowDown" || e.key === "ArrowUp") {
                    e.preventDefault();
                    items[(i + (e.key === "ArrowDown" ? 1 : -1) + items.length) % items.length]?.focus();
                  }
                }}
                ref={(el) => {
                  if (el && !el.contains(document.activeElement)) el.querySelector<HTMLElement>("[role=menuitem]")?.focus({ preventScroll: true });
                }}
                style={flottant ? (ancres?.titres ?? { position: "fixed", visibility: "hidden" }) : undefined}
                className={`${flottant ? "flex max-w-56" : `${menuPanneau} flex w-full max-w-56`} flex-col rounded-xl border border-encre/10 bg-white py-1 shadow-lg`}
              >
                {TITRES.map((c) => (
                  <button
                    key={c.cle}
                    type="button"
                    role="menuitem"
                    onMouseDown={garderSelection}
                    onClick={() => {
                      setTitres(false);
                      appliquer(c);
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
              ref={boutonLien}
              type="button"
              data-outil
              tabIndex={-1}
              aria-label="Lien"
              title="Lien (Ctrl + K)"
              aria-haspopup="dialog"
              aria-expanded={lien !== null}
              onMouseDown={garderSelection}
              onClick={() => (lien ? fermerLien() : ouvrirLien())}
              className={outilBarre}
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
            {lien && flotter(
              <span
                role="dialog"
                data-panneau
                aria-label="Lien"
                onKeyDown={(e) => {
                  if (e.key === "Escape") {
                    e.preventDefault();
                    e.stopPropagation();
                    fermerLien();
                  }
                }}
                style={flottant ? (ancres?.lien ?? { position: "fixed", visibility: "hidden" }) : undefined}
                className={`${flottant ? "flex w-72 max-w-[calc(100vw-1rem)]" : `${menuPanneau} flex w-full max-w-72`} flex-col gap-2 rounded-xl border border-encre/10 bg-white p-3 shadow-lg`}
              >
                <label className="flex flex-col gap-1 text-sm font-bold text-encre">
                  Adresse du lien
                  <input
                    ref={champLien}
                    type="url"
                    value={lien.url}
                    aria-invalid={lien.erreur || undefined}
                    onChange={(e) => setLien({ url: e.target.value, erreur: false })}
                    onKeyDown={(e) => {
                      if (e.key === "Enter") {
                        e.preventDefault();
                        lier();
                      }
                    }}
                    className={`min-h-11 rounded-lg border border-filet-champ px-3 text-[15px] font-normal ${focus}`}
                  />
                </label>
                {lien.erreur && (
                  <span role="alert" className="text-sm font-bold text-alerte">
                    Cette adresse n'est pas un lien web.
                  </span>
                )}
                <span className="flex justify-end gap-2">
                  <button type="button" onClick={delier} className={`${outilBarre} underline`}>
                    Délier
                  </button>
                  <button type="button" onClick={lier} className={`${outilBarre} bg-encre px-4 font-bold text-white hover:bg-encre-douce`}>
                    Lier
                  </button>
                </span>
              </span>
            )}
          </span>
          {conversation && !minimal && <span aria-hidden="true" className="mx-1 h-5 w-px shrink-0 self-center bg-encre/15" />}
          </>)}
          {blocsAffiches.map((c) => bouton(c))}
          {avance && (
            <>
              {outilNote("taches", "Liste de tâches", "☑", listeDeTaches)}
              {outilNote("cocher", "Cocher ou décocher la tâche", "✓", cocher, undefined, !lieu.tache)}
              {outilNote("surligner", "Surligner", "▰", surligner, lieu.surligne)}
              {outilNote("tableau", "Insérer un tableau", "▦", insererTableau)}
              {outilNote("ligne", "Ajouter une ligne au tableau", "↧", ligneEnPlus, undefined, !lieu.tableau)}
              {outilNote("colonne", "Ajouter une colonne au tableau", "↦", colonneEnPlus, undefined, !lieu.tableau)}
              {outilNote("retirer-tableau", "Retirer le tableau", "⌫", retirerTableau, undefined, !lieu.tableau)}
            </>
          )}
          </>)}
          {barreFixe && joindreUi}
        </div>
        {conversation && suiteBarre && <span aria-hidden="true" className="pointer-events-none absolute inset-y-0 right-0 z-10 w-8 bg-gradient-to-l from-white to-transparent" />}
        </div>
  );

  return (
    <div
      data-composer={conversation ? "conversation" : undefined}
      className={
        conversation
          ? `@container flex w-full min-w-0 flex-col rounded-[14px] border bg-white focus-within:ring-2 ${withClient ? "border-client focus-within:ring-client/25" : "border-filet-champ focus-within:border-prune focus-within:ring-prune/25"}`
          : carte
            ? "flex min-h-0 min-w-0 flex-1 flex-col overflow-hidden rounded-lg border border-filet-champ bg-white"
            : "flex min-w-0 flex-1 flex-col gap-1"
      }
    >
      {barreEnHaut && barreOutils}
      <div className={plein && !barreFixe ? "order-1 flex min-h-0 flex-1 flex-col" : conversation ? `flex min-h-0 flex-1 flex-wrap items-end gap-x-1 ${withClient ? "" : "@xl:flex-nowrap"}` : "flex min-h-0 flex-1 items-stretch gap-1"}>
        {!carte && boutons}
        <div className={carte ? "relative min-h-0 min-w-0 flex-1" : conversation ? `relative min-w-full flex-1 ${withClient ? "" : "@xl:min-w-0"}` : "relative min-w-0 flex-1"}>
          {vide && placeholder && (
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
            aria-controls={listeOuverte ? listeId : undefined}
            aria-activedescendant={listeOuverte ? `${listeId}-${Math.min(actif, nOptions - 1)}` : undefined}
            contentEditable
            suppressContentEditableWarning
            tabIndex={0}
            onInput={() => {
              remplacerCode();
              signaler();
              analyser();
            }}
            onKeyDown={surTouche}
            onKeyUp={(e) => {
              if (["ArrowLeft", "ArrowRight", "Home", "End"].includes(e.key)) analyser();
            }}
            onClick={(e) => {
              const retirer = (e.target as HTMLElement).closest<HTMLElement>("[data-retirer]");
              if (retirer) return retirerPiece(retirer);
              // La case d'une tâche vit dans le retrait gauche de sa ligne : un clic
              // là coche, un clic sur le texte pose le curseur.
              const tache = avance ? (e.target as HTMLElement).closest<HTMLElement>("li[role=checkbox]") : null;
              if (tache && e.target === tache && e.clientX - tache.getBoundingClientRect().left < LARGEUR_CASE) {
                e.preventDefault();
                return basculerCase(tache);
              }
              analyser();
            }}
            onDrop={(e) => {
              const fichiers = [...(e.dataTransfer?.files ?? [])];
              if (fichiers.length === 0 || !televerser) return;
              e.preventDefault();
              void joindre(fichiers);
            }}
            onBlur={() => {
              window.clearTimeout(fermetureListe.current);
              fermetureListe.current = window.setTimeout(() => {
                setRequete(null);
                setRequeteEmoji(null);
              }, 150);
            }}
            onPaste={coller}
            className={`${zoneClasse} ${conversation ? "max-h-48 min-h-10 scroll-py-[9px] bg-transparent py-[9px] focus-visible:outline-none!" : carte ? (barreFixe ? `h-full min-h-0 ${hauteur ?? (plein ? "" : "min-h-32")}` : "h-full min-h-0") : `${hauteur ?? "max-h-48 min-h-11"} rounded-lg border border-filet-champ bg-white`}`}
          />
          {ouverte && (
            <ul
              id={listeId}
              role="listbox"
              aria-label="Personnes à citer"
              style={{ maxHeight: place.hauteur }}
              className={`absolute left-0 z-30 w-72 max-w-full list-none overflow-y-auto rounded-xl border border-encre/10 bg-white p-1 shadow-lg ${place.dessus ? "bottom-full mb-1" : "top-full mt-1"}`}
            >
              {propositions.map((p, i) => (
                <li
                  key={`${p.genre}-${p.inserer}`}
                  id={`${listeId}-${i}`}
                  role="option"
                  aria-selected={i === actif}
                  onMouseDown={(e) => {
                    e.preventDefault();
                    choisir(p);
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
          {ouverteEmoji && (
            <ul
              id={listeId}
              role="listbox"
              aria-label="Emojis proposés"
              style={{ maxHeight: place.hauteur }}
              className={`absolute left-0 z-30 w-72 max-w-full list-none overflow-y-auto rounded-xl border border-encre/10 bg-white p-1 shadow-lg ${place.dessus ? "bottom-full mb-1" : "top-full mt-1"}`}
            >
              {propositionsEmoji.map((p, i) => (
                <li
                  key={p.nom}
                  id={`${listeId}-${i}`}
                  role="option"
                  aria-selected={i === actif}
                  onMouseDown={(e) => {
                    e.preventDefault();
                    choisirEmoji(p);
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
            {dit}
            {ouverte ? `${propositions.length} ${propositions.length > 1 ? "personnes proposées" : "personne proposée"} : flèches pour choisir, Entrée pour citer.` : ""}
            {ouverteEmoji ? `${propositionsEmoji.length} ${propositionsEmoji.length > 1 ? "emojis proposés" : "emoji proposé"} : flèches pour choisir, Entrée pour l'insérer.` : ""}
          </p>
        </div>
        {conversation && (
          <div className={`flex items-center gap-0.5 py-1 pr-1 ${withClient ? "min-w-0 flex-1 pl-1" : "ml-auto flex-none"}`}>
            {pied?.(sansBarre ? null : { ouverte: barre, basculer: () => setBarre((b) => !b), idBarre: `${id}-barre` })}
          </div>
        )}
      </div>
      {!barreEnHaut && barreOutils}
      {plein && !barreFixe && (
        <div className="order-3 flex shrink-0 items-center gap-0.5 border-t border-encre/10 px-1">
          {boutons}
        </div>
      )}
      {envois.map((e) => (
        <p key={e.cle} className="m-0 text-sm text-encre-douce">
          Envoi de « {e.nom} »…
        </p>
      ))}
      {echecs.map((t) => (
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
// use `conversation`; other chat fields keep the « A » toggle or `sansBarre`.
type PropsDocument = Omit<Props, "avance" | "barreFixe" | "sansCode" | "minimal" | "sansBarre">;

export const EditeurDocument = forwardRef<EditeurHandle, PropsDocument>(function EditeurDocument(props, ref) {
  return <EditeurRiche ref={ref} {...props} avance barreFixe sansCode />;
});

const tactile = () => typeof window.matchMedia === "function" && window.matchMedia("(pointer: coarse)").matches;
