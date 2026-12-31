import type { InputHTMLAttributes, ReactNode } from "react";
import type { PriceAction } from "../../api/academyPrice";

// Ce que partagent les blocs de l'écran « Prix » (prix et tarifs, packs) :
// styles, champs validés, bloc, refus et confirmation.

export const focus = "focus-visible:outline-2 focus-visible:outline-prune";
export const button = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focus}`;
export const main = `${button} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`;
export const secondary = `${button} border border-encre/20 bg-white text-encre aria-disabled:cursor-wait aria-disabled:opacity-70`;
export const danger = `${button} border-2 border-alerte bg-white text-alerte aria-disabled:cursor-wait aria-disabled:opacity-70`;
export const subtle = `${button} text-alerte hover:bg-tuile-rose aria-disabled:cursor-wait aria-disabled:opacity-70`;
export const card = "rounded-[22px] bg-white p-5 shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
export const field = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] font-normal text-encre ${focus}`;
export const help = "m-0 text-xs font-normal text-texte-discret";
export const link = `inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`;
export const labelClass = "flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret";

// Des centimes au champ : « 250 », « 260.5 » ; rien pour zéro (vide = 0 à l'enregistrement).
export const toField = (cents: number) => (cents ? String(cents / 100).replace(".", ",") : "");

// Un montant ou un taux saisi en français (« 260,5 », « 1 250 ») : rendu avec un
// point pour l'API, "" s'il est vide, null s'il n'est pas un nombre. Les champs ne
// sont pas des `type="number"` : un navigateur en fr-BE y lisait « 260,5 » 2605.
// `decimales` : 2 pour un prix ; 4 pour un coût unitaire (un taux kilométrique
// de 0,4269 €), que le calcul arrondit au cent comme la v1.
export function readNumber(text: string, decimals = 2): string | null {
  const t = text.replace(/[\s\u00a0\u202f]/g, "").replace(",", ".");
  if (t === "") return "";
  return new RegExp(`^\\d+(\\.\\d{1,${decimals}})?$`).test(t) ? t : null;
}

export const AMOUNT_ERROR = "Indique un montant en euros, par exemple 260,50.";
export const RATE_ERROR = "Indique un taux en pourcent, par exemple 21 ou 5,5.";
export const TITLE_ERROR = "Indique un intitulé.";
export const QUOTA_ERROR = "Indique un nombre entier de places, ou laisse vide.";

export type Errors = Record<string, string>;

// Vérifie les champs dans l'ordre de l'écran ; le premier en erreur prend le focus.
export function check(fields: [id: string, error: string | null][]): Errors {
  const errors: Errors = {};
  for (const [id, error] of fields) if (error) errors[id] = error;
  const first = fields.find(([, e]) => e)?.[0];
  if (first) document.getElementById(first)?.focus();
  return errors;
}

// Un champ texte avec son étiquette, son aide et son erreur, reliées.
export function Field({
  id,
  libelle: label,
  valeur: value,
  onChange,
  erreur: error,
  help: helpText,
  className = "",
  ...remainder
}: {
  id: string;
  libelle: string;
  valeur: string;
  onChange: (v: string) => void;
  erreur?: string;
  help?: string;
  className?: string;
} & Omit<InputHTMLAttributes<HTMLInputElement>, "id" | "value" | "onChange" | "className">) {
  const described = [helpText ? `${id}-aide` : null, error ? `${id}-erreur` : null].filter(Boolean).join(" ") || undefined;
  return (
    <div className={`flex min-w-0 flex-col gap-1 ${className}`}>
      <label htmlFor={id} className="text-xs font-bold text-texte-discret">
        {label}
      </label>
      <input id={id} value={value} onChange={(e) => onChange(e.target.value)} aria-invalid={error ? true : undefined} aria-describedby={described} className={field} {...remainder} />
      {helpText && (
        <p id={`${id}-aide`} className={help}>
          {helpText}
        </p>
      )}
      {error && (
        <p id={`${id}-erreur`} className="m-0 text-sm font-semibold text-alerte">
          {error}
        </p>
      )}
    </div>
  );
}

// `cle` : où dire la réponse (un bloc, ou la ligne d'un tarif) ; `retour` : l'id
// à focaliser si le focus s'est perdu (le bouton du geste a disparu).
export type Act = (g: PriceAction, success: string | ((answer: unknown) => string), key: string, back: string, after?: () => void) => void;
export type Echo = { cle: string; message: string } | null;

export function Block({ id, titre: title, enTete: header, children }: { id: string; titre: string; enTete?: ReactNode; children: ReactNode }) {
  return (
    <section aria-labelledby={id} className={`${card} flex min-w-0 flex-col gap-4`}>
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2 id={id} tabIndex={-1} className="m-0 text-lg font-bold text-encre outline-none">
          {title}
        </h2>
        {header}
      </div>
      {children}
    </section>
  );
}

// Le refus d'un geste, près de son bouton.
export function Refusal({ message }: { message: string | null }) {
  if (!message) return null;
  return (
    <p role="alert" className="m-0 text-sm font-semibold text-alerte">
      {message}
    </p>
  );
}

// La réponse d'un geste réussi, près de son bouton. Toujours rendue, vide au repos,
// pour qu'un lecteur d'écran l'annonce quand elle se remplit.
export function Done({ message }: { message: string }) {
  return (
    <p role="status" className="m-0 text-sm font-semibold text-ton-succes empty:sr-only">
      {message}
    </p>
  );
}

