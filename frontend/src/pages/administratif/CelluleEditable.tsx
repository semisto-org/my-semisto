import { useEffect, useId, useLayoutEffect, useRef, useState, type FormEvent, type ReactNode } from "react";
import { messageRefus, refusDe, type Option } from "../../api/administratif";
import { focus } from "../academy/CadreAcademy";
import { ChoixCherche, type Chercheur } from "./ChoixCherche";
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

export type Editeur =
  | { type: "texte"; suggestions?: string[] }
  | { type: "date" }
  | { type: "montant" }
  | { type: "choix"; options: Option[]; vide?: string }
  // Une liste de données dynamiques (contacts, projets) : elle se cherche.
  | { type: "recherche"; chercher: Chercheur; vide?: string }
  | { type: "multiple"; options: Option[] };

export type Valeur = string | string[];

const LARGEUR = 320;

export function CelluleEditable({
  colonne,
  affichage,
  valeur,
  editeur,
  ouvert,
  onOuvrir,
  onFermer,
  onEnregistrer,
  declencheur = "cellule",
  libelleValeur = null,
}: {
  colonne: string;
  affichage: ReactNode;
  valeur: Valeur;
  // null : les listes ne sont pas encore là ; le panneau le dit.
  editeur: Editeur | null;
  ouvert: boolean;
  onOuvrir: () => void;
  onFermer: () => void;
  // Rejette avec l'erreur de l'API ; résout une fois la rangée à jour.
  onEnregistrer: (valeur: Valeur) => Promise<unknown>;
  // « cellule » : toute la valeur est le bouton ; « crayon » : un petit bouton
  // à côté de la valeur (quand la valeur est déjà un lien).
  declencheur?: "cellule" | "crayon";
  // Le libellé de la valeur, pour un éditeur « recherche ».
  libelleValeur?: string | null;
}) {
  const bouton = useRef<HTMLButtonElement>(null);
  // Le panneau fermé par un clic sur sa propre cellule ne se rouvre pas aussitôt.
  const fermeParFlou = useRef(0);
  const vide = affichage === null || affichage === "" || affichage === undefined;
  // Le focus revient à la cellule s'il n'est allé nulle part (le panneau
  // fermé l'a laissé sur la page) et si la cellule est encore là : une rangée
  // qui quitte la liste a déjà donné le focus à sa voisine.
  // Le retour se fait une fois le panneau retiré (effet après le rendu), pas
  // à l'image suivante : la rangée remplacée par l'enregistrement aurait pu
  // emporter le focus entre-temps.
  const rendre = useRef(false);
  const fermer = () => {
    rendre.current = true;
    onFermer();
  };
  useEffect(() => {
    if (ouvert || !rendre.current) return;
    rendre.current = false;
    const actif = document.activeElement;
    if (bouton.current?.isConnected && (!actif || actif === document.body)) bouton.current.focus();
  }, [ouvert]);
  // Le focus est parti ailleurs : on ferme sans le reprendre, sauf s'il est
  // tombé dans le vide (clic sur du texte), où il revient à la cellule.
  const quitter = (vers: Element | null) => {
    if (vers === bouton.current) fermeParFlou.current = Date.now();
    if (vers) onFermer();
    else fermer();
  };
  const ouvrir = () => {
    if (Date.now() - fermeParFlou.current < 500) return;
    onOuvrir();
  };

  return (
    <>
      {declencheur === "crayon" ? (
        <span className="flex min-w-0 items-center gap-1">
          <span className="min-w-0 truncate">{affichage}</span>
          <button
            ref={bouton}
            type="button"
            aria-expanded={ouvert}
            onClick={ouvrir}
            className={`inline-flex min-h-11 min-w-11 flex-none items-center justify-center rounded-lg text-texte-discret hover:bg-loam-900/5 hover:text-encre ${focus}`}
          >
            <Crayon />
            <span className="sr-only">Modifier {colonne.toLowerCase()}</span>
          </button>
        </span>
      ) : (
        <button
          ref={bouton}
          type="button"
          aria-expanded={ouvert}
          onClick={ouvrir}
          className={`-mx-2 flex min-h-11 w-[calc(100%+1rem)] min-w-11 items-center rounded-lg px-2 text-left hover:bg-loam-900/5 ${focus}`}
        >
          <span className="min-w-0 truncate">{vide ? <Empty /> : affichage}</span>
          <span className="sr-only">, modifier {colonne.toLowerCase()}</span>
        </button>
      )}
      {ouvert && (
        <Panneau colonne={colonne} valeur={valeur} libelleValeur={libelleValeur} editeur={editeur} ancre={bouton} onAnnuler={fermer} onQuitter={quitter} onEnregistrer={onEnregistrer} onFait={fermer} />
      )}
    </>
  );
}

function Panneau({
  colonne,
  valeur,
  libelleValeur,
  editeur,
  ancre,
  onAnnuler,
  onQuitter,
  onEnregistrer,
  onFait,
}: {
  colonne: string;
  valeur: Valeur;
  libelleValeur: string | null;
  editeur: Editeur | null;
  ancre: React.RefObject<HTMLButtonElement | null>;
  onAnnuler: () => void;
  onQuitter: (vers: Element | null) => void;
  onEnregistrer: (valeur: Valeur) => Promise<unknown>;
  onFait: () => void;
}) {
  const id = useId();
  const [v, setV] = useState<Valeur>(valeur);
  const [libelle, setLibelle] = useState<string | null>(libelleValeur);
  const [envoi, setEnvoi] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const [place, setPlace] = useState<{ top: number; left: number; width: number } | null>(null);
  const panneau = useRef<HTMLFormElement>(null);

  useLayoutEffect(() => {
    const placer = () => {
      const r = ancre.current?.getBoundingClientRect();
      if (!r) return;
      const width = Math.min(LARGEUR, window.innerWidth - 16);
      const left = Math.max(8, Math.min(r.left, window.innerWidth - width - 8));
      setPlace({ top: r.bottom + 4, left, width });
    };
    placer();
    window.addEventListener("scroll", placer, { passive: true, capture: true });
    window.addEventListener("resize", placer);
    return () => {
      window.removeEventListener("scroll", placer, { capture: true });
      window.removeEventListener("resize", placer);
    };
  }, [ancre]);

  // Le champ prend le focus dès que le panneau est placé (caché avant, il ne
  // peut pas le prendre) : la première case pour une liste.
  const pret = place !== null && editeur !== null;
  useEffect(() => {
    if (pret) panneau.current?.querySelector<HTMLElement>("input, select")?.focus();
  }, [pret]);

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (envoi || !editeur) return;
    setEnvoi(true);
    setErreur(null);
    onEnregistrer(v).then(
      () => onFait(),
      (err) => {
        setEnvoi(false);
        setErreur(messageRefus(refusDe(err)));
        panneau.current?.querySelector<HTMLElement>("input, select")?.focus();
      },
    );
  };

  const champ = `min-h-11 w-full rounded-xl border bg-white px-3 text-[15px] text-encre ${erreur ? "border-danger-500" : "border-filet-champ"} ${focus}`;
  const decrit = erreur ? `${id}-erreur` : undefined;

  return (
    <form
      ref={panneau}
      role="group"
      tabIndex={-1}
      aria-label={`Modifier ${colonne.toLowerCase()}`}
      onSubmit={envoyer}
      onBlur={(e) => {
        const vers = e.relatedTarget as Element | null;
        if (envoi || (vers && e.currentTarget.contains(vers))) return;
        onQuitter(vers);
      }}
      onClick={(e) => e.stopPropagation()}
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.stopPropagation();
          e.preventDefault();
          onAnnuler();
        }
      }}
      style={place ? { top: place.top, left: place.left, width: place.width } : { visibility: "hidden" }}
      className="fixed z-30 flex flex-col gap-2 focus:outline-none whitespace-normal rounded-2xl border border-encre/10 bg-white p-3 text-left text-sm font-normal text-encre shadow-[var(--shadow-panel)]"
      data-testid="panneau-cellule"
    >
      {editeur === null ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des choix…
        </p>
      ) : editeur.type === "multiple" ? (
        <fieldset className="m-0 border-0 p-0" aria-describedby={decrit}>
          <legend className="mb-1 p-0 text-xs font-bold text-texte-discret">{colonne}</legend>
          <ul className="m-0 flex max-h-56 list-none flex-col overflow-y-auto p-0">
            {editeur.options.map((o) => {
              const coche = (v as string[]).includes(o.cle);
              return (
                <li key={o.cle}>
                  <label className="flex min-h-11 items-center gap-2">
                    <input
                      type="checkbox"
                      checked={coche}
                      onChange={() => setV(coche ? (v as string[]).filter((x) => x !== o.cle) : [...(v as string[]), o.cle])}
                      className="h-5 w-5 flex-none accent-[var(--color-pole-heroes)]"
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
          {colonne}
          {editeur.type === "recherche" ? (
            <ChoixCherche
              valeur={v as string}
              libelle={libelle}
              chercher={editeur.chercher}
              vide={editeur.vide}
              etiquette={colonne}
              ouvrirAuDepart
              invalide={!!erreur}
              decritPar={decrit}
              onChoisir={(cle, l) => {
                setV(cle);
                setLibelle(l);
              }}
            />
          ) : editeur.type === "choix" ? (
            <select
              value={v as string}
              onChange={(e) => setV(e.target.value)}
              onKeyDown={(e) => {
                if (e.key === "Enter") {
                  e.preventDefault();
                  e.currentTarget.form?.requestSubmit();
                }
              }}
              aria-describedby={decrit} aria-invalid={erreur ? true : undefined} className={champ}>
              {editeur.vide !== undefined && <option value="">{editeur.vide}</option>}
              {editeur.options.map((o) => (
                <option key={o.cle} value={o.cle}>
                  {o.libelle}
                </option>
              ))}
            </select>
          ) : (
            <input
              type={editeur.type === "date" ? "date" : "text"}
              inputMode={editeur.type === "montant" ? "decimal" : undefined}
              autoComplete="off"
              list={editeur.type === "texte" && editeur.suggestions?.length ? `${id}-suggestions` : undefined}
              value={v as string}
              onChange={(e) => setV(e.target.value)}
              aria-describedby={decrit}
              aria-invalid={erreur ? true : undefined}
              className={`${champ} ${editeur.type === "montant" ? "tabular-nums" : ""}`}
            />
          )}
          {editeur.type === "texte" && editeur.suggestions?.length ? (
            <datalist id={`${id}-suggestions`}>
              {editeur.suggestions.map((s) => (
                <option key={s} value={s} />
              ))}
            </datalist>
          ) : null}
        </label>
      )}
      {erreur && (
        <p id={`${id}-erreur`} role="alert" className="m-0 text-sm font-bold text-ton-erreur">
          {erreur}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button
          type="submit"
          aria-disabled={envoi || editeur === null || undefined}
          className={`inline-flex min-h-11 items-center rounded-full bg-encre px-4 text-sm font-bold text-white aria-disabled:opacity-50 ${focus}`}
        >
          {envoi ? "Enregistrement…" : "Enregistrer"}
        </button>
        <button type="button" onClick={onAnnuler} className={`inline-flex min-h-11 items-center rounded-full border border-encre/10 bg-white px-4 text-sm font-bold text-encre ${focus}`}>
          Annuler
        </button>
      </div>
    </form>
  );
}

function Crayon() {
  return (
    <svg aria-hidden="true" viewBox="0 0 24 24" className="h-4 w-4" fill="none" stroke="currentColor" strokeWidth="2">
      <path d="M12 20h9" />
      <path d="M16.5 3.5a2.12 2.12 0 0 1 3 3L7 19l-4 1 1-4Z" />
    </svg>
  );
}
