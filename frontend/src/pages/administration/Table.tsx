import { useId, useLayoutEffect, useRef, useState, type ReactNode } from "react";
import { saveColumns, type Columns } from "../../api/administration";
import { focus } from "../academy/AcademyLayout";
import { Empty } from "../../ui/Empty";

// Le tableau d'Administratif (v1 « façon Airtable », 2026-11-01) : les
// colonnes que la personne choisit et ordonne (retenues pour elle, comme en
// v1), toutes les lignes du filtre sur une page avec leurs totaux en pied, et
// une ligne qui s'ouvre dans le tiroir. Au-delà de quelques centaines de
// lignes, seules celles qui sont à l'écran sont dessinées : les rangées ont
// une hauteur fixe, et `aria-rowcount` / `aria-rowindex` disent aux lecteurs
// d'écran la place de chacune dans le tout.

export type DefinitionColumn<T> = {
  // Le contenu de la cellule ; une chaîne vide ou null affiche un tiret court.
  render: (row: T) => ReactNode;
  right?: boolean;
  // Le total du pied, déjà formaté (sur tout le filtre, pas seulement les lignes dessinées).
  total?: string;
};

const HEIGHT = 44;
const VIRTUAL_THRESHOLD = 200;
const MARGIN = 15;

export function Table<T>({
  legende: caption,
  colonnes: columns,
  definitions,
  lignes: rows,
  cle: key,
  current,
  labelFooter,
  onColumns,
  onOpen,
  ouvrir: open,
}: {
  legende: string;
  colonnes: Columns;
  definitions: Record<string, DefinitionColumn<T>>;
  lignes: T[];
  cle: (row: T) => number;
  current?: number | null;
  labelFooter: string;
  onColumns: (c: Columns) => void;
  // Un clic dans la rangée (hors lien ou bouton) l'ouvre, pour la souris ; au
  // clavier, c'est le lien de la colonne requise.
  onOpen?: (row: T) => void;
  // L'icône d'ouverture du tiroir en tête de chaque rangée (v1 `table_open_cell`,
  // règle de tous les tableaux Administratif).
  ouvrir?: (row: T) => ReactNode;
}) {
  const visible = columns.ordre.filter((c) => !columns.masquees.includes(c) && definitions[c]);
  const pane = usePane(rows.length);
  const virtual = rows.length > VIRTUAL_THRESHOLD;
  const [start, end] = virtual ? pane.range : [0, rows.length];
  const width = visible.length + (open ? 1 : 0);

  return (
    <div className="flex min-w-0 flex-col gap-2">
      <div className="flex justify-end">
        <ColumnMenu colonnes={columns} onColumns={onColumns} />
      </div>
      {/* `relative` : les textes pour lecteur d'écran (absolus) restent dans la zone qui défile. */}
      <div className="relative -mx-4 overflow-x-auto px-4 lg:mx-0 lg:px-0">
        <table ref={pane.ref} aria-rowcount={rows.length + 2} className="min-w-full border-separate border-spacing-0 text-sm" data-testid="tableau">
          <caption className="sr-only">{caption}</caption>
          <thead>
            <tr aria-rowindex={1}>
              {open && (
                <th scope="col" className="sticky top-0 z-[1] w-px border-b border-encre/10 bg-canevas py-2 pl-1 pr-0">
                  <span className="sr-only">Ouvrir</span>
                </th>
              )}
              {visible.map((c) => (
                <th
                  key={c}
                  scope="col"
                  className={`sticky top-0 z-[1] whitespace-nowrap border-b border-encre/10 bg-canevas px-3 py-2 text-xs font-bold text-texte-discret ${definitions[c]!.right ? "text-right" : "text-left"}`}
                >
                  {columns.libelles[c] ?? c}
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {start > 0 && (
              <tr aria-hidden="true" style={{ height: start * HEIGHT }}>
                <td colSpan={width} />
              </tr>
            )}
            {rows.slice(start, end).map((row, i) => {
              const id = key(row);
              return (
                <tr
                  key={id}
                  aria-rowindex={start + i + 2}
                  aria-current={current === id ? "true" : undefined}
                  data-testid="rangee"
                  data-cle={String(id)}
                  onClick={(e) => {
                    if (onOpen && !(e.target as HTMLElement).closest("a, button, input, label")) onOpen(row);
                  }}
                  className="bg-white hover:bg-survol-liste aria-[current=true]:bg-tuile-lavande"
                  style={{ height: HEIGHT }}
                >
                  {open && <td className="w-px whitespace-nowrap border-b border-encre/7 py-0 pl-1 pr-0 align-middle">{open(row)}</td>}
                  {visible.map((c) => {
                    const def = definitions[c]!;
                    const content = def.render(row);
                    return (
                      <td
                        key={c}
                        data-col={c}
                        className={`max-w-64 truncate whitespace-nowrap border-b border-encre/7 px-3 align-middle ${def.right ? "text-right tabular-nums" : ""}`}
                      >
                        {content === null || content === "" ? <Empty /> : content}
                      </td>
                    );
                  })}
                </tr>
              );
            })}
            {end < rows.length && (
              <tr aria-hidden="true" style={{ height: (rows.length - end) * HEIGHT }}>
                <td colSpan={width} />
              </tr>
            )}
          </tbody>
          <tfoot>
            <tr aria-rowindex={rows.length + 2} data-testid="pied">
              {open && <td className="border-t-2 border-encre/10" />}
              {visible.map((c, i) => {
                const def = definitions[c]!;
                const classes = `whitespace-nowrap border-t-2 border-encre/10 px-3 py-2 font-bold text-encre ${def.right ? "text-right tabular-nums" : ""}`;
                // La première cellule nomme la rangée ; si sa colonne a un total,
                // le libellé et le total y vont ensemble (aucun n'efface l'autre).
                if (i === 0)
                  return (
                    <th key={c} scope="row" className={`${classes} text-left`}>
                      <span className="flex items-baseline justify-between gap-3">
                        <span>{labelFooter}</span>
                        {def.total && <span className="tabular-nums">{def.total}</span>}
                      </span>
                    </th>
                  );
                return (
                  <td key={c} className={classes}>
                    {def.total ?? ""}
                  </td>
                );
              })}
            </tr>
          </tfoot>
        </table>
      </div>
    </div>
  );
}

// Les rangées à l'écran (plus une marge) quand le tableau est long : la page
// défile, le tableau calcule sa fenêtre d'après sa position.
function usePane(number: number) {
  const ref = useRef<HTMLTableElement>(null);
  const [range, setRange] = useState<[number, number]>([0, Math.min(number, 60)]);
  useLayoutEffect(() => {
    if (number <= VIRTUAL_THRESHOLD) return;
    const compute = () => {
      const table = ref.current;
      if (!table) return;
      const top = table.getBoundingClientRect().top + 40; // l'en-tête
      const first = Math.max(0, Math.floor(-top / HEIGHT) - MARGIN);
      const last = Math.min(number, Math.ceil((window.innerHeight - top) / HEIGHT) + MARGIN);
      setRange((p) => (p[0] === first && p[1] === Math.max(last, first) ? p : [first, Math.max(last, first)]));
    };
    compute();
    window.addEventListener("scroll", compute, { passive: true });
    window.addEventListener("resize", compute);
    return () => {
      window.removeEventListener("scroll", compute);
      window.removeEventListener("resize", compute);
    };
  }, [number]);
  return { ref, range };
}

// ── Le menu « Colonnes » ──────────────────────────────────────────────────────
// Cocher montre ou masque, « Monter » et « Descendre » changent l'ordre : le
// tableau suit tout de suite, et le choix part en arrière-plan (retenu pour la
// personne, comme le menu de la v1). Une colonne requise reste affichée.

function ColumnMenu({ colonnes: columns, onColumns }: { colonnes: Columns; onColumns: (c: Columns) => void }) {
  const [open, setOpen] = useState(false);
  const [announcement, setAnnouncement] = useState("");
  const trigger = useRef<HTMLButtonElement>(null);
  const id = useId();
  const sending = useRef(0);
  const hiddenColumns = columns.masquees.length;

  const save = (next: Columns, choice: { ordre: string[]; masquees: string[] } | null) => {
    onColumns(next);
    const n = ++sending.current;
    setAnnouncement("");
    saveColumns(columns.table, choice).then(
      (server) => {
        if (n !== sending.current) return; // un geste plus récent fait foi
        onColumns(server);
        setAnnouncement("Colonnes enregistrées.");
      },
      () => n === sending.current && setAnnouncement("Les colonnes n'ont pas pu être enregistrées. Réessaie."),
    );
  };

  const change = (order: string[], hidden: string[]) => save({ ...columns, ordre: order, masquees: hidden, defaut: false }, { ordre: order, masquees: hidden });

  const move = (c: string, direction: -1 | 1) => {
    const i = columns.ordre.indexOf(c);
    const j = i + direction;
    if (j < 0 || j >= columns.ordre.length) return;
    const order = [...columns.ordre];
    [order[i], order[j]] = [order[j]!, order[i]!];
    change(order, columns.masquees);
  };

  const small = `inline-flex min-h-11 min-w-11 items-center justify-center rounded-lg text-encre-douce hover:bg-survol-liste aria-disabled:opacity-40 ${focus}`;

  return (
    <div
      className="relative"
      // Le focus qui quitte le menu (Tab, clic ailleurs) le referme, sans le reprendre.
      onBlur={(e) => {
        if (open && !e.currentTarget.contains(e.relatedTarget as Node | null)) setOpen(false);
      }}
      // Échap referme le menu seul (pas le tiroir ni la page) et rend le focus au bouton.
      onKeyDown={(e) => {
        if (e.key === "Escape" && open) {
          e.stopPropagation();
          setOpen(false);
          trigger.current?.focus();
        }
      }}
    >
      <button
        ref={trigger}
        type="button"
        aria-expanded={open}
        aria-controls={id}
        onClick={() => setOpen((o) => !o)}
        className={`inline-flex min-h-11 items-center gap-2 rounded-full border border-encre/10 bg-white px-4 text-sm font-bold text-encre ${focus}`}
      >
        Colonnes{" "}
        {hiddenColumns > 0 && <span className="text-xs font-normal text-texte-discret">{hiddenColumns === 1 ? "1 masquée" : `${hiddenColumns} masquées`}</span>}
      </button>
      <p role="status" className="sr-only">
        {announcement}
      </p>
      {open && (
        // `tabIndex={-1}` : un clic sur un libellé (Safari ne donne pas le focus
        // aux cases) garde le focus dans le panneau, et le menu reste ouvert.
        <div
          id={id}
          tabIndex={-1}
          className="absolute right-0 top-full z-20 mt-2 w-[min(22rem,calc(100vw-2rem))] rounded-2xl border border-encre/10 bg-white p-3 shadow-[var(--shadow-panel)] focus:outline-none"
        >
          <h2 className="m-0 px-1 text-sm font-black text-encre">Colonnes du tableau</h2>
          <ul className="m-0 mt-2 flex max-h-[60vh] list-none flex-col overflow-y-auto p-0">
            {columns.ordre.map((c, i) => {
              const label = columns.libelles[c] ?? c;
              const required = columns.requises.includes(c);
              const visible = !columns.masquees.includes(c);
              return (
                <li key={c} className="flex items-center gap-1">
                  <label className="flex min-h-11 min-w-0 flex-1 items-center gap-2 px-1 text-sm text-encre">
                    <input
                      type="checkbox"
                      checked={visible}
                      disabled={required}
                      onChange={() => change(columns.ordre, visible ? [...columns.masquees, c] : columns.masquees.filter((m) => m !== c))}
                      className="h-5 w-5 flex-none accent-prune"
                    />
                    <span className="min-w-0 truncate">{label}</span>
                    {required && <span className="flex-none text-xs text-texte-discret">Toujours affichée</span>}
                  </label>
                  <button type="button" aria-label={`Monter ${label}`} aria-disabled={i === 0 || undefined} onClick={() => move(c, -1)} className={small}>
                    <span aria-hidden="true">↑</span>
                  </button>
                  <button
                    type="button"
                    aria-label={`Descendre ${label}`}
                    aria-disabled={i === columns.ordre.length - 1 || undefined}
                    onClick={() => move(c, 1)}
                    className={small}
                  >
                    <span aria-hidden="true">↓</span>
                  </button>
                </li>
              );
            })}
          </ul>
          {!columns.defaut && (
            <button
              type="button"
              onClick={() => {
                save(columns, null);
                trigger.current?.focus();
              }}
              className={`mt-2 inline-flex min-h-11 items-center px-1 text-sm font-bold text-prune underline ${focus}`}
            >
              Revenir aux colonnes par défaut
            </button>
          )}
        </div>
      )}
    </div>
  );
}
