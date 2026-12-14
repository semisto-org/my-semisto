import { useId, useLayoutEffect, useRef, useState, type ReactNode } from "react";
import { enregistrerColonnes, type Colonnes } from "../../api/administratif";
import { focus } from "../academy/CadreAcademy";
import { Empty } from "../../ui/Empty";

// Le tableau d'Administratif (v1 « façon Airtable », 2026-11-01) : les
// colonnes que la personne choisit et ordonne (retenues pour elle, comme en
// v1), toutes les lignes du filtre sur une page avec leurs totaux en pied, et
// une ligne qui s'ouvre dans le tiroir. Au-delà de quelques centaines de
// lignes, seules celles qui sont à l'écran sont dessinées : les rangées ont
// une hauteur fixe, et `aria-rowcount` / `aria-rowindex` disent aux lecteurs
// d'écran la place de chacune dans le tout.

export type DefinitionColonne<T> = {
  // Le contenu de la cellule ; une chaîne vide ou null affiche un tiret court.
  rendu: (ligne: T) => ReactNode;
  droite?: boolean;
  // Le total du pied, déjà formaté (sur tout le filtre, pas seulement les lignes dessinées).
  total?: string;
};

const HAUTEUR = 44;
const SEUIL_VIRTUEL = 200;
const MARGE = 15;

export function Tableau<T>({
  legende,
  colonnes,
  definitions,
  lignes,
  cle,
  courante,
  piedLibelle,
  onColonnes,
  onOuvrir,
  ouvrir,
}: {
  legende: string;
  colonnes: Colonnes;
  definitions: Record<string, DefinitionColonne<T>>;
  lignes: T[];
  cle: (ligne: T) => number;
  courante?: number | null;
  piedLibelle: string;
  onColonnes: (c: Colonnes) => void;
  // Un clic dans la rangée (hors lien ou bouton) l'ouvre, pour la souris ; au
  // clavier, c'est le lien de la colonne requise.
  onOuvrir?: (ligne: T) => void;
  // L'icône d'ouverture du tiroir en tête de chaque rangée (v1 `table_open_cell`,
  // règle de tous les tableaux Administratif).
  ouvrir?: (ligne: T) => ReactNode;
}) {
  const visibles = colonnes.ordre.filter((c) => !colonnes.masquees.includes(c) && definitions[c]);
  const fenetre = useFenetre(lignes.length);
  const virtuel = lignes.length > SEUIL_VIRTUEL;
  const [debut, fin] = virtuel ? fenetre.plage : [0, lignes.length];
  const largeur = visibles.length + (ouvrir ? 1 : 0);

  return (
    <div className="flex min-w-0 flex-col gap-2">
      <div className="flex justify-end">
        <MenuColonnes colonnes={colonnes} onColonnes={onColonnes} />
      </div>
      {/* `relative` : les textes pour lecteur d'écran (absolus) restent dans la zone qui défile. */}
      <div className="relative -mx-4 overflow-x-auto px-4 lg:mx-0 lg:px-0">
        <table ref={fenetre.ref} aria-rowcount={lignes.length + 2} className="min-w-full border-separate border-spacing-0 text-sm" data-testid="tableau">
          <caption className="sr-only">{legende}</caption>
          <thead>
            <tr aria-rowindex={1}>
              {ouvrir && (
                <th scope="col" className="sticky top-0 z-[1] w-px border-b border-encre/10 bg-canevas py-2 pl-1 pr-0">
                  <span className="sr-only">Ouvrir</span>
                </th>
              )}
              {visibles.map((c) => (
                <th
                  key={c}
                  scope="col"
                  className={`sticky top-0 z-[1] whitespace-nowrap border-b border-encre/10 bg-canevas px-3 py-2 text-xs font-bold text-texte-discret ${definitions[c]!.droite ? "text-right" : "text-left"}`}
                >
                  {colonnes.libelles[c] ?? c}
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {debut > 0 && (
              <tr aria-hidden="true" style={{ height: debut * HAUTEUR }}>
                <td colSpan={largeur} />
              </tr>
            )}
            {lignes.slice(debut, fin).map((ligne, i) => {
              const id = cle(ligne);
              return (
                <tr
                  key={id}
                  aria-rowindex={debut + i + 2}
                  aria-current={courante === id ? "true" : undefined}
                  data-testid="rangee"
                  data-cle={String(id)}
                  onClick={(e) => {
                    if (onOuvrir && !(e.target as HTMLElement).closest("a, button, input, label")) onOuvrir(ligne);
                  }}
                  className="bg-white hover:bg-survol-liste aria-[current=true]:bg-[var(--color-pole-heroes-teinte)]"
                  style={{ height: HAUTEUR }}
                >
                  {ouvrir && <td className="w-px whitespace-nowrap border-b border-encre/7 py-0 pl-1 pr-0 align-middle">{ouvrir(ligne)}</td>}
                  {visibles.map((c) => {
                    const def = definitions[c]!;
                    const contenu = def.rendu(ligne);
                    return (
                      <td
                        key={c}
                        data-col={c}
                        className={`max-w-64 truncate whitespace-nowrap border-b border-encre/7 px-3 align-middle ${def.droite ? "text-right tabular-nums" : ""}`}
                      >
                        {contenu === null || contenu === "" ? <Empty /> : contenu}
                      </td>
                    );
                  })}
                </tr>
              );
            })}
            {fin < lignes.length && (
              <tr aria-hidden="true" style={{ height: (lignes.length - fin) * HAUTEUR }}>
                <td colSpan={largeur} />
              </tr>
            )}
          </tbody>
          <tfoot>
            <tr aria-rowindex={lignes.length + 2} data-testid="pied">
              {ouvrir && <td className="border-t-2 border-encre/10" />}
              {visibles.map((c, i) => {
                const def = definitions[c]!;
                const classes = `whitespace-nowrap border-t-2 border-encre/10 px-3 py-2 font-bold text-encre ${def.droite ? "text-right tabular-nums" : ""}`;
                // La première cellule nomme la rangée ; si sa colonne a un total,
                // le libellé et le total y vont ensemble (aucun n'efface l'autre).
                if (i === 0)
                  return (
                    <th key={c} scope="row" className={`${classes} text-left`}>
                      <span className="flex items-baseline justify-between gap-3">
                        <span>{piedLibelle}</span>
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
function useFenetre(nombre: number) {
  const ref = useRef<HTMLTableElement>(null);
  const [plage, setPlage] = useState<[number, number]>([0, Math.min(nombre, 60)]);
  useLayoutEffect(() => {
    if (nombre <= SEUIL_VIRTUEL) return;
    const calculer = () => {
      const table = ref.current;
      if (!table) return;
      const haut = table.getBoundingClientRect().top + 40; // l'en-tête
      const premier = Math.max(0, Math.floor(-haut / HAUTEUR) - MARGE);
      const dernier = Math.min(nombre, Math.ceil((window.innerHeight - haut) / HAUTEUR) + MARGE);
      setPlage((p) => (p[0] === premier && p[1] === Math.max(dernier, premier) ? p : [premier, Math.max(dernier, premier)]));
    };
    calculer();
    window.addEventListener("scroll", calculer, { passive: true });
    window.addEventListener("resize", calculer);
    return () => {
      window.removeEventListener("scroll", calculer);
      window.removeEventListener("resize", calculer);
    };
  }, [nombre]);
  return { ref, plage };
}

// ── Le menu « Colonnes » ──────────────────────────────────────────────────────
// Cocher montre ou masque, « Monter » et « Descendre » changent l'ordre : le
// tableau suit tout de suite, et le choix part en arrière-plan (retenu pour la
// personne, comme le menu de la v1). Une colonne requise reste affichée.

function MenuColonnes({ colonnes, onColonnes }: { colonnes: Colonnes; onColonnes: (c: Colonnes) => void }) {
  const [ouvert, setOuvert] = useState(false);
  const [annonce, setAnnonce] = useState("");
  const declencheur = useRef<HTMLButtonElement>(null);
  const id = useId();
  const envoi = useRef(0);
  const masquees = colonnes.masquees.length;

  const enregistrer = (suivant: Colonnes, choix: { ordre: string[]; masquees: string[] } | null) => {
    onColonnes(suivant);
    const n = ++envoi.current;
    setAnnonce("");
    enregistrerColonnes(colonnes.table, choix).then(
      (serveur) => {
        if (n !== envoi.current) return; // un geste plus récent fait foi
        onColonnes(serveur);
        setAnnonce("Colonnes enregistrées.");
      },
      () => n === envoi.current && setAnnonce("Les colonnes n'ont pas pu être enregistrées. Réessaie."),
    );
  };

  const changer = (ordre: string[], cachees: string[]) => enregistrer({ ...colonnes, ordre, masquees: cachees, defaut: false }, { ordre, masquees: cachees });

  const deplacer = (c: string, sens: -1 | 1) => {
    const i = colonnes.ordre.indexOf(c);
    const j = i + sens;
    if (j < 0 || j >= colonnes.ordre.length) return;
    const ordre = [...colonnes.ordre];
    [ordre[i], ordre[j]] = [ordre[j]!, ordre[i]!];
    changer(ordre, colonnes.masquees);
  };

  const petit = `inline-flex min-h-11 min-w-11 items-center justify-center rounded-lg text-encre-douce hover:bg-survol-liste aria-disabled:opacity-40 ${focus}`;

  return (
    <div
      className="relative"
      // Le focus qui quitte le menu (Tab, clic ailleurs) le referme, sans le reprendre.
      onBlur={(e) => {
        if (ouvert && !e.currentTarget.contains(e.relatedTarget as Node | null)) setOuvert(false);
      }}
      // Échap referme le menu seul (pas le tiroir ni la page) et rend le focus au bouton.
      onKeyDown={(e) => {
        if (e.key === "Escape" && ouvert) {
          e.stopPropagation();
          setOuvert(false);
          declencheur.current?.focus();
        }
      }}
    >
      <button
        ref={declencheur}
        type="button"
        aria-expanded={ouvert}
        aria-controls={id}
        onClick={() => setOuvert((o) => !o)}
        className={`inline-flex min-h-11 items-center gap-2 rounded-full border border-encre/10 bg-white px-4 text-sm font-bold text-encre ${focus}`}
      >
        Colonnes{" "}
        {masquees > 0 && <span className="text-xs font-normal text-texte-discret">{masquees === 1 ? "1 masquée" : `${masquees} masquées`}</span>}
      </button>
      <p role="status" className="sr-only">
        {annonce}
      </p>
      {ouvert && (
        // `tabIndex={-1}` : un clic sur un libellé (Safari ne donne pas le focus
        // aux cases) garde le focus dans le panneau, et le menu reste ouvert.
        <div
          id={id}
          tabIndex={-1}
          className="absolute right-0 top-full z-20 mt-2 w-[min(22rem,calc(100vw-2rem))] rounded-2xl border border-encre/10 bg-white p-3 shadow-[var(--shadow-panel)] focus:outline-none"
        >
          <h2 className="m-0 px-1 text-sm font-black text-encre">Colonnes du tableau</h2>
          <ul className="m-0 mt-2 flex max-h-[60vh] list-none flex-col overflow-y-auto p-0">
            {colonnes.ordre.map((c, i) => {
              const libelle = colonnes.libelles[c] ?? c;
              const requise = colonnes.requises.includes(c);
              const visible = !colonnes.masquees.includes(c);
              return (
                <li key={c} className="flex items-center gap-1">
                  <label className="flex min-h-11 min-w-0 flex-1 items-center gap-2 px-1 text-sm text-encre">
                    <input
                      type="checkbox"
                      checked={visible}
                      disabled={requise}
                      onChange={() => changer(colonnes.ordre, visible ? [...colonnes.masquees, c] : colonnes.masquees.filter((m) => m !== c))}
                      className="h-5 w-5 flex-none accent-[var(--color-pole-heroes)]"
                    />
                    <span className="min-w-0 truncate">{libelle}</span>
                    {requise && <span className="flex-none text-xs text-texte-discret">Toujours affichée</span>}
                  </label>
                  <button type="button" aria-label={`Monter ${libelle}`} aria-disabled={i === 0 || undefined} onClick={() => deplacer(c, -1)} className={petit}>
                    <span aria-hidden="true">↑</span>
                  </button>
                  <button
                    type="button"
                    aria-label={`Descendre ${libelle}`}
                    aria-disabled={i === colonnes.ordre.length - 1 || undefined}
                    onClick={() => deplacer(c, 1)}
                    className={petit}
                  >
                    <span aria-hidden="true">↓</span>
                  </button>
                </li>
              );
            })}
          </ul>
          {!colonnes.defaut && (
            <button
              type="button"
              onClick={() => {
                enregistrer(colonnes, null);
                declencheur.current?.focus();
              }}
              className={`mt-2 inline-flex min-h-11 items-center px-1 text-sm font-bold text-[var(--color-pole-heroes)] underline ${focus}`}
            >
              Revenir aux colonnes par défaut
            </button>
          )}
        </div>
      )}
    </div>
  );
}
