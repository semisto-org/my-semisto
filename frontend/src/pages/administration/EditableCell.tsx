import { useEffect, useId, useLayoutEffect, useRef, useState, type FormEvent, type ReactNode } from "react";
import { refusalMessage, refusalOf, type Option } from "../../api/administration";
import { focus } from "../academy/AcademyLayout";
import { SearchedChoice, type Searcher } from "./SearchSelect";
import { Empty } from "../../ui/Empty";

// Une cellule du tableau qui se modifie sur place (v1 « façon Airtable »,
// `administratio/_cellule_editable`) : la valeur est un bouton ; il ouvre,
// juste sous la cellule, un petit panneau avec le champ, « Enregistrer » et
// « Annuler ». Rien ne part tant qu'on n'a pas enregistré (Entrée ou le
// bouton) ; Échap annule. Le focus revient à la cellule, l'enregistrement est
// annoncé par la page, un refus s'affiche dans le panneau, à côté du champ.
// Quand le focus quitte le panneau (Tab au-delà, clic ailleurs), il se ferme
// sans rien enregistrer : il ne reste jamais ouvert sur la barre du bas.
// Une liste ne s'enregistre pas au changement (les flèches la changent sous
// Windows et Linux) : Entrée ou « Enregistrer ».
//
// Le panneau est en position fixe : il sort de la zone qui défile du tableau
// sans être coupé, et suit la cellule quand la page défile.

export type Editor =
  | { type: "texte"; suggestions?: string[] }
  | { type: "date" }
  | { type: "montant" }
  | { type: "choix"; options: Option[]; vide?: string }
  // Une liste de données dynamiques (contacts, projets) : elle se cherche.
  | { type: "recherche"; search: Searcher; vide?: string }
  | { type: "multiple"; options: Option[] };

export type Value = string | string[];

const WIDTH = 320;

export function EditableCell({
  colonne: column,
  display,
  valeur: value,
  editor,
  ouvert: isOpen,
  onOpen,
  onClose,
  onSave,
  trigger = "cellule",
  valueLabel = null,
}: {
  colonne: string;
  display: ReactNode;
  valeur: Value;
  // null : les listes ne sont pas encore là ; le panneau le dit.
  editor: Editor | null;
  ouvert: boolean;
  onOpen: () => void;
  onClose: () => void;
  // Rejette avec l'erreur de l'API ; résout une fois la rangée à jour.
  onSave: (value: Value) => Promise<unknown>;
  // « cellule » : toute la valeur est le bouton ; « crayon » : un petit bouton
  // à côté de la valeur (quand la valeur est déjà un lien).
  trigger?: "cellule" | "crayon";
  // Le libellé de la valeur, pour un éditeur « recherche ».
  valueLabel?: string | null;
}) {
  const button = useRef<HTMLButtonElement>(null);
  // Le panneau fermé par un clic sur sa propre cellule ne se rouvre pas aussitôt.
  const closedByBlurred = useRef(0);
  const empty = display === null || display === "" || display === undefined;
  // Le focus revient à la cellule s'il n'est allé nulle part (le panneau
  // fermé l'a laissé sur la page) et si la cellule est encore là : une rangée
  // qui quitte la liste a déjà donné le focus à sa voisine.
  // Le retour se fait une fois le panneau retiré (effet après le rendu), pas
  // à l'image suivante : la rangée remplacée par l'enregistrement aurait pu
  // emporter le focus entre-temps.
  const render = useRef(false);
  const close = () => {
    render.current = true;
    onClose();
  };
  useEffect(() => {
    if (isOpen || !render.current) return;
    render.current = false;
    const active = document.activeElement;
    if (button.current?.isConnected && (!active || active === document.body)) button.current.focus();
  }, [isOpen]);
  // Le focus est parti ailleurs : on ferme sans le reprendre, sauf s'il est
  // tombé dans le vide (clic sur du texte), où il revient à la cellule.
  const leave = (to: Element | null) => {
    if (to === button.current) closedByBlurred.current = Date.now();
    if (to) onClose();
    else close();
  };
  const open = () => {
    if (Date.now() - closedByBlurred.current < 500) return;
    onOpen();
  };

  return (
    <>
      {trigger === "crayon" ? (
        <span className="flex min-w-0 items-center gap-1">
          <span className="min-w-0 truncate">{display}</span>
          <button
            ref={button}
            type="button"
            aria-expanded={isOpen}
            onClick={open}
            className={`inline-flex min-h-11 min-w-11 flex-none items-center justify-center rounded-lg text-texte-discret hover:bg-survol-liste hover:text-encre ${focus}`}
          >
            <Pencil />
            <span className="sr-only">Modifier {column.toLowerCase()}</span>
          </button>
        </span>
      ) : (
        <button
          ref={button}
          type="button"
          aria-expanded={isOpen}
          onClick={open}
          className={`-mx-2 flex min-h-11 w-[calc(100%+1rem)] min-w-11 items-center rounded-lg px-2 text-left hover:bg-survol-liste ${focus}`}
        >
          <span className="min-w-0 truncate">{empty ? <Empty /> : display}</span>
          <span className="sr-only">, modifier {column.toLowerCase()}</span>
        </button>
      )}
      {isOpen && (
        <Panel colonne={column} valeur={value} valueLabel={valueLabel} editor={editor} ancre={button} onCancel={close} onLeave={leave} onSave={onSave} onDone={close} />
      )}
    </>
  );
}

function Panel({
  colonne: column,
  valeur: value,
  valueLabel,
  editor,
  ancre: anchor,
  onCancel,
  onLeave,
  onSave,
  onDone,
}: {
  colonne: string;
  valeur: Value;
  valueLabel: string | null;
  editor: Editor | null;
  ancre: React.RefObject<HTMLButtonElement | null>;
  onCancel: () => void;
  onLeave: (to: Element | null) => void;
  onSave: (value: Value) => Promise<unknown>;
  onDone: () => void;
}) {
  const id = useId();
  const [v, setV] = useState<Value>(value);
  const [label, setLabel] = useState<string | null>(valueLabel);
  const [sending, setSending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [place, setPlace] = useState<{ top: number; left: number; width: number } | null>(null);
  const panel = useRef<HTMLFormElement>(null);

  useLayoutEffect(() => {
    const placeEvent = () => {
      const r = anchor.current?.getBoundingClientRect();
      if (!r) return;
      const width = Math.min(WIDTH, window.innerWidth - 16);
      const left = Math.max(8, Math.min(r.left, window.innerWidth - width - 8));
      setPlace({ top: r.bottom + 4, left, width });
    };
    placeEvent();
    window.addEventListener("scroll", placeEvent, { passive: true, capture: true });
    window.addEventListener("resize", placeEvent);
    return () => {
      window.removeEventListener("scroll", placeEvent, { capture: true });
      window.removeEventListener("resize", placeEvent);
    };
  }, [anchor]);

  // Le champ prend le focus dès que le panneau est placé (caché avant, il ne
  // peut pas le prendre) : la première case pour une liste.
  const ready = place !== null && editor !== null;
  useEffect(() => {
    if (ready) panel.current?.querySelector<HTMLElement>("input, select")?.focus();
  }, [ready]);

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (sending || !editor) return;
    setSending(true);
    setError(null);
    onSave(v).then(
      () => onDone(),
      (err) => {
        setSending(false);
        setError(refusalMessage(refusalOf(err)));
        panel.current?.querySelector<HTMLElement>("input, select")?.focus();
      },
    );
  };

  const field = `min-h-11 w-full rounded-xl border bg-white px-3 text-[15px] text-encre ${error ? "border-alerte" : "border-filet-champ"} ${focus}`;
  const described = error ? `${id}-erreur` : undefined;

  return (
    <form
      ref={panel}
      role="group"
      tabIndex={-1}
      aria-label={`Modifier ${column.toLowerCase()}`}
      onSubmit={send}
      onBlur={(e) => {
        const to = e.relatedTarget as Element | null;
        if (sending || (to && e.currentTarget.contains(to))) return;
        onLeave(to);
      }}
      onClick={(e) => e.stopPropagation()}
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.stopPropagation();
          e.preventDefault();
          onCancel();
        }
      }}
      style={place ? { top: place.top, left: place.left, width: place.width } : { visibility: "hidden" }}
      className="fixed z-30 flex flex-col gap-2 focus:outline-none whitespace-normal rounded-2xl border border-encre/10 bg-white p-3 text-left text-sm font-normal text-encre shadow-[var(--shadow-panel)]"
      data-testid="panneau-cellule"
    >
      {editor === null ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des choix…
        </p>
      ) : editor.type === "multiple" ? (
        <fieldset className="m-0 border-0 p-0" aria-describedby={described}>
          <legend className="mb-1 p-0 text-xs font-bold text-texte-discret">{column}</legend>
          <ul className="m-0 flex max-h-56 list-none flex-col overflow-y-auto p-0">
            {editor.options.map((o) => {
              const checkmark = (v as string[]).includes(o.cle);
              return (
                <li key={o.cle}>
                  <label className="flex min-h-11 items-center gap-2">
                    <input
                      type="checkbox"
                      checked={checkmark}
                      onChange={() => setV(checkmark ? (v as string[]).filter((x) => x !== o.cle) : [...(v as string[]), o.cle])}
                      className="h-5 w-5 flex-none accent-prune"
                    />
                    {o.libelle}
                  </label>
                </li>
              );
            })}
          </ul>
        </fieldset>
      ) : (
        <label className="flex flex-col gap-1 text-xs font-bold text-texte-discret">
          {column}
          {editor.type === "recherche" ? (
            <SearchedChoice
              valeur={v as string}
              libelle={label}
              search={editor.search}
              vide={editor.vide}
              etiquette={column}
              openToDeparture
              invalid={!!error}
              describedBy={described}
              onChoose={(key, l) => {
                setV(key);
                setLabel(l);
              }}
            />
          ) : editor.type === "choix" ? (
            <select
              value={v as string}
              onChange={(e) => setV(e.target.value)}
              onKeyDown={(e) => {
                if (e.key === "Enter") {
                  e.preventDefault();
                  e.currentTarget.form?.requestSubmit();
                }
              }}
              aria-describedby={described} aria-invalid={error ? true : undefined} className={field}>
              {editor.vide !== undefined && <option value="">{editor.vide}</option>}
              {editor.options.map((o) => (
                <option key={o.cle} value={o.cle}>
                  {o.libelle}
                </option>
              ))}
            </select>
          ) : (
            <input
              type={editor.type === "date" ? "date" : "text"}
              inputMode={editor.type === "montant" ? "decimal" : undefined}
              autoComplete="off"
              list={editor.type === "texte" && editor.suggestions?.length ? `${id}-suggestions` : undefined}
              value={v as string}
              onChange={(e) => setV(e.target.value)}
              aria-describedby={described}
              aria-invalid={error ? true : undefined}
              className={`${field} ${editor.type === "montant" ? "tabular-nums" : ""}`}
            />
          )}
          {editor.type === "texte" && editor.suggestions?.length ? (
            <datalist id={`${id}-suggestions`}>
              {editor.suggestions.map((s) => (
                <option key={s} value={s} />
              ))}
            </datalist>
          ) : null}
        </label>
      )}
      {error && (
        <p id={`${id}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button
          type="submit"
          aria-disabled={sending || editor === null || undefined}
          className={`inline-flex min-h-11 items-center rounded-full bg-encre px-4 text-sm font-bold text-white aria-disabled:opacity-50 ${focus}`}
        >
          {sending ? "Enregistrement…" : "Enregistrer"}
        </button>
        <button type="button" onClick={onCancel} className={`inline-flex min-h-11 items-center rounded-full border border-encre/10 bg-white px-4 text-sm font-bold text-encre ${focus}`}>
          Annuler
        </button>
      </div>
    </form>
  );
}

function Pencil() {
  return (
    <svg aria-hidden="true" viewBox="0 0 24 24" className="h-4 w-4" fill="none" stroke="currentColor" strokeWidth="2">
      <path d="M12 20h9" />
      <path d="M16.5 3.5a2.12 2.12 0 0 1 3 3L7 19l-4 1 1-4Z" />
    </svg>
  );
}
