import type { InputHTMLAttributes, ReactNode } from "react";
import type { GestePrix } from "../../api/academyPrix";

// Ce que partagent les blocs de l'écran « Prix » (prix et tarifs, packs) :
// styles, champs validés, bloc, refus et confirmation.

export const focus = "focus-visible:outline-2 focus-visible:outline-prune";
export const bouton = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focus}`;
export const principal = `${bouton} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`;
export const secondaire = `${bouton} border border-encre/20 bg-white text-encre aria-disabled:cursor-wait aria-disabled:opacity-70`;
export const danger = `${bouton} border-2 border-alerte bg-white text-alerte aria-disabled:cursor-wait aria-disabled:opacity-70`;
export const discret = `${bouton} text-alerte hover:bg-tuile-rose aria-disabled:cursor-wait aria-disabled:opacity-70`;
export const carte = "rounded-[22px] bg-white p-5 shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
export const champ = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] font-normal text-encre ${focus}`;
export const aide = "m-0 text-xs font-normal text-texte-discret";
export const lien = `inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`;
export const etiquette = "flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret";

// Des centimes au champ : « 250 », « 260.5 » ; rien pour zéro (vide = 0 à l'enregistrement).
export const versChamp = (cents: number) => (cents ? String(cents / 100).replace(".", ",") : "");

// Un montant ou un taux saisi en français (« 260,5 », « 1 250 ») : rendu avec un
// point pour l'API, "" s'il est vide, null s'il n'est pas un nombre. Les champs ne
// sont pas des `type="number"` : un navigateur en fr-BE y lisait « 260,5 » 2605.
// `decimales` : 2 pour un prix ; 4 pour un coût unitaire (un taux kilométrique
// de 0,4269 €), que le calcul arrondit au cent comme la v1.
export function lireNombre(texte: string, decimales = 2): string | null {
  const t = texte.replace(/[\s\u00a0\u202f]/g, "").replace(",", ".");
  if (t === "") return "";
  return new RegExp(`^\\d+(\\.\\d{1,${decimales}})?$`).test(t) ? t : null;
}

export const ERREUR_MONTANT = "Indique un montant en euros, par exemple 260,50.";
export const ERREUR_TAUX = "Indique un taux en pourcent, par exemple 21 ou 5,5.";
export const ERREUR_INTITULE = "Indique un intitulé.";
export const ERREUR_QUOTA = "Indique un nombre entier de places, ou laisse vide.";

export type Erreurs = Record<string, string>;

// Vérifie les champs dans l'ordre de l'écran ; le premier en erreur prend le focus.
export function verifier(champs: [id: string, erreur: string | null][]): Erreurs {
  const erreurs: Erreurs = {};
  for (const [id, erreur] of champs) if (erreur) erreurs[id] = erreur;
  const premier = champs.find(([, e]) => e)?.[0];
  if (premier) document.getElementById(premier)?.focus();
  return erreurs;
}

// Un champ texte avec son étiquette, son aide et son erreur, reliées.
export function Champ({
  id,
  libelle,
  valeur,
  onChange,
  erreur,
  aide: texteAide,
  className = "",
  ...reste
}: {
  id: string;
  libelle: string;
  valeur: string;
  onChange: (v: string) => void;
  erreur?: string;
  aide?: string;
  className?: string;
} & Omit<InputHTMLAttributes<HTMLInputElement>, "id" | "value" | "onChange" | "className">) {
  const decrit = [texteAide ? `${id}-aide` : null, erreur ? `${id}-erreur` : null].filter(Boolean).join(" ") || undefined;
  return (
    <div className={`flex min-w-0 flex-col gap-1 ${className}`}>
      <label htmlFor={id} className="text-xs font-bold text-texte-discret">
        {libelle}
      </label>
      <input id={id} value={valeur} onChange={(e) => onChange(e.target.value)} aria-invalid={erreur ? true : undefined} aria-describedby={decrit} className={champ} {...reste} />
      {texteAide && (
        <p id={`${id}-aide`} className={aide}>
          {texteAide}
        </p>
      )}
      {erreur && (
        <p id={`${id}-erreur`} className="m-0 text-sm font-semibold text-alerte">
          {erreur}
        </p>
      )}
    </div>
  );
}

// `cle` : où dire la réponse (un bloc, ou la ligne d'un tarif) ; `retour` : l'id
// à focaliser si le focus s'est perdu (le bouton du geste a disparu).
export type Agir = (g: GestePrix, succes: string | ((reponse: unknown) => string), cle: string, retour: string, apres?: () => void) => void;
export type Echo = { cle: string; message: string } | null;

export function Bloc({ id, titre, enTete, children }: { id: string; titre: string; enTete?: ReactNode; children: ReactNode }) {
  return (
    <section aria-labelledby={id} className={`${carte} flex min-w-0 flex-col gap-4`}>
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2 id={id} tabIndex={-1} className="m-0 text-lg font-bold text-encre outline-none">
          {titre}
        </h2>
        {enTete}
      </div>
      {children}
    </section>
  );
}

// Le refus d'un geste, près de son bouton.
export function Refus({ message }: { message: string | null }) {
  if (!message) return null;
  return (
    <p role="alert" className="m-0 text-sm font-semibold text-alerte">
      {message}
    </p>
  );
}

// La réponse d'un geste réussi, près de son bouton. Toujours rendue, vide au repos,
// pour qu'un lecteur d'écran l'annonce quand elle se remplit.
export function Fait({ message }: { message: string }) {
  return (
    <p role="status" className="m-0 text-sm font-semibold text-ton-succes empty:sr-only">
      {message}
    </p>
  );
}

