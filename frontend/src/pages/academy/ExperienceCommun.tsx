import { useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import type { Choix, DateEcrite } from "../../api/academyExperience";

// Ce que partagent le calendrier Semisto Experience et la page d'une date :
// les classes, le fil d'Ariane, les états d'accès, et le formulaire d'une date
// (`academio/experience_slots/_form` en v1), partagé par l'ouverture et l'édition.

export const focus = "focus-visible:outline-2 focus-visible:outline-brand-600";
export const bouton = `inline-flex min-h-11 items-center justify-center rounded-full px-4 text-[15px] font-bold no-underline aria-disabled:opacity-60 ${focus}`;
export const carte = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
export const ACCENT = "var(--color-pole-academy)";
const champ = `min-h-11 w-full rounded-xl border border-loam-900/20 bg-white px-3 text-[15px] text-loam-900 ${focus}`;
const etiquette = "text-sm font-bold text-loam-800";
const aide = "m-0 text-sm text-loam-600";

// Un lien de l'API : l'écran v2 par le routeur, l'écran v1 par un rechargement.
export function Lien({ url, className, children, ...reste }: { url: string; className?: string; children: ReactNode } & Record<string, unknown>) {
  if (url.startsWith("/app/")) {
    return (
      <Link to={url.slice(4) || "/"} className={className} {...reste}>
        {children}
      </Link>
    );
  }
  return (
    <a href={url} className={className} {...reste}>
      {children}
    </a>
  );
}

export function Ariane({ miettes }: { miettes: { libelle: string; vers?: string }[] }) {
  return (
    <nav aria-label="Fil d'Ariane" className="text-sm text-loam-600">
      <ol className="m-0 flex list-none flex-wrap items-center gap-x-2 p-0">
        {miettes.map((m, i) => (
          <li key={m.libelle} className="flex min-w-0 items-center gap-x-2">
            {i > 0 && <span aria-hidden="true">›</span>}
            {m.vers ? (
              <Link to={m.vers} className={`inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`}>
                {m.libelle}
              </Link>
            ) : (
              <span aria-current="page" className="break-words">
                {m.libelle}
              </span>
            )}
          </li>
        ))}
      </ol>
    </nav>
  );
}

export function AccesReserve() {
  return (
    <div role="alert" className={`${carte} p-6`}>
      <h2 className="m-0 text-xl font-black text-brand-800">Accès réservé</h2>
      <p className="mb-0 mt-2 text-loam-700">L'Academy est réservée aux personnes qui en ont l'accès dans ce hub. Demande-le à un·e admin du hub.</p>
    </div>
  );
}

export function ErreurChargement({ quoi, reessayer }: { quoi: string; reessayer: () => void }) {
  return (
    <div role="alert" className="flex flex-wrap items-center gap-3">
      <p className="m-0">Impossible de charger {quoi}.</p>
      <button type="button" onClick={reessayer} className={`${bouton} bg-brand-600 text-white`}>
        Réessayer
      </button>
    </div>
  );
}

// Les messages du serveur (422 `invalid`), sinon une phrase générique.
export function messagesErreur(e: unknown, defaut: string): string[] {
  const messages = e instanceof ApiError ? (e.details as { error?: { messages?: string[] } }).error?.messages : undefined;
  return messages?.length ? messages : [defaut];
}

export const heures = (debut: string, fin: string) => `${debut} – ${fin}`;

export const majuscule = (s: string) => s.charAt(0).toUpperCase() + s.slice(1);

function Champ({ id, label, indice, children }: { id: string; label: string; indice?: string; children: ReactNode }) {
  return (
    <div className="flex min-w-0 flex-col gap-1">
      <label htmlFor={id} className={etiquette}>
        {label}
      </label>
      {children}
      {indice && (
        <p id={`${id}-aide`} className={aide}>
          {indice}
        </p>
      )}
    </div>
  );
}

export type ValeursDate = {
  date: string;
  debut: string;
  fin: string;
  type_id: number | null;
  lieu_id: number | null;
  theme: string;
  date_limite: string;
  notes: string;
  fermee: boolean;
};

type PropsFormulaire = {
  depart: ValeursDate;
  types: Choix[];
  lieux: Choix[];
  // Fermer ou rouvrir la date : seulement en édition, sur une date tenue à la main.
  fermable: boolean;
  libelle: string;
  enregistrer: string;
  enCours: boolean;
  envoyer: (d: DateEcrite) => void;
  erreurs: string[];
  secondaire?: ReactNode;
};

export function FormulaireDate({ depart, types, lieux, fermable, libelle, enregistrer, enCours, envoyer, erreurs, secondaire }: PropsFormulaire) {
  const [v, setV] = useState(depart);
  const [manque, setManque] = useState<string | null>(null);
  const prefixe = useId();
  const champs = useRef<Record<string, HTMLInputElement | null>>({});
  const maj = (champs: Partial<ValeursDate>) => setV((x) => ({ ...x, ...champs }));

  const soumettre = (e: FormEvent) => {
    e.preventDefault();
    if (enCours) return;
    // La date et les heures sont obligatoires : le premier champ vide reçoit le focus.
    const vide = (["date", "debut", "fin"] as const).find((k) => !v[k].trim());
    setManque(vide ?? null);
    if (vide) {
      champs.current[vide]?.focus();
      return;
    }
    envoyer({
      date: v.date,
      start_time: v.debut,
      end_time: v.fin,
      training_type_id: v.type_id,
      training_location_id: v.lieu_id,
      theme: v.theme,
      proposals_deadline: v.date_limite,
      notes: v.notes,
      ...(fermable ? { status: v.fermee ? "closed" : "open" } : {}),
    });
  };

  const obligatoire = (cle: "date" | "debut" | "fin", label: string, type: "date" | "time") => {
    const id = `${prefixe}-${cle}`;
    return (
      <Champ id={id} label={label}>
        <input
          ref={(el) => {
            champs.current[cle] = el;
          }}
          id={id}
          type={type}
          required
          aria-required="true"
          aria-invalid={manque === cle || undefined}
          aria-describedby={manque === cle ? `${id}-erreur` : undefined}
          value={v[cle]}
          onChange={(e) => maj({ [cle]: e.target.value })}
          className={champ}
        />
        {manque === cle && (
          <p id={`${id}-erreur`} className="m-0 text-sm font-bold text-brand-700">
            {label} : à remplir.
          </p>
        )}
      </Champ>
    );
  };

  return (
    <form onSubmit={soumettre} noValidate aria-label={libelle} className="flex flex-col gap-5">
      <div className="grid grid-cols-1 gap-4 sm:grid-cols-[11rem_8rem_8rem]">
        {obligatoire("date", "Date", "date")}
        {obligatoire("debut", "Début", "time")}
        {obligatoire("fin", "Fin", "time")}
      </div>
      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
        <Champ id={`${prefixe}-lieu`} label="Lieu">
          <select
            id={`${prefixe}-lieu`}
            value={v.lieu_id ?? ""}
            onChange={(e) => maj({ lieu_id: e.target.value ? Number(e.target.value) : null })}
            className={champ}
          >
            <option value="">Lieu à préciser</option>
            {lieux.map((l) => (
              <option key={l.id} value={l.id}>
                {l.nom}
              </option>
            ))}
          </select>
        </Champ>
        {types.length > 1 && (
          <Champ id={`${prefixe}-type`} label="Type d'activité">
            <select id={`${prefixe}-type`} value={v.type_id ?? ""} onChange={(e) => maj({ type_id: Number(e.target.value) })} className={champ}>
              {types.map((t) => (
                <option key={t.id} value={t.id}>
                  {t.nom}
                </option>
              ))}
            </select>
          </Champ>
        )}
      </div>
      <Champ id={`${prefixe}-theme`} label="Thème de saison" indice="Une piste pour les formateur·rices, pas une obligation.">
        <input
          id={`${prefixe}-theme`}
          placeholder="Greffe, taille d'hiver, semis…"
          value={v.theme}
          onChange={(e) => maj({ theme: e.target.value })}
          aria-describedby={`${prefixe}-theme-aide`}
          className={champ}
        />
      </Champ>
      <div className="sm:w-60">
        <Champ id={`${prefixe}-limite`} label="Propositions jusqu'au" indice="Vide : trois mois avant la date.">
          <input
            id={`${prefixe}-limite`}
            type="date"
            value={v.date_limite}
            onChange={(e) => maj({ date_limite: e.target.value })}
            aria-describedby={`${prefixe}-limite-aide`}
            className={champ}
          />
        </Champ>
      </div>
      <Champ id={`${prefixe}-notes`} label="Notes" indice="Pour l'équipe : contraintes du lieu, idées, contacts.">
        <textarea
          id={`${prefixe}-notes`}
          rows={2}
          value={v.notes}
          onChange={(e) => maj({ notes: e.target.value })}
          aria-describedby={`${prefixe}-notes-aide`}
          className={`${champ} py-2`}
        />
      </Champ>
      {fermable && (
        <div className="flex flex-col gap-0.5">
          <label htmlFor={`${prefixe}-fermee`} className="inline-flex min-h-11 cursor-pointer items-center gap-3 text-[15px] text-loam-900">
            <input
              id={`${prefixe}-fermee`}
              type="checkbox"
              checked={v.fermee}
              onChange={(e) => maj({ fermee: e.target.checked })}
              aria-describedby={`${prefixe}-fermee-aide`}
              className={`h-5 w-5 flex-none accent-brand-600 ${focus}`}
            />
            Fermer cette date
          </label>
          <p id={`${prefixe}-fermee-aide`} className={`${aide} pl-8`}>
            Elle n'est plus proposée aux formateur·rices, mais reste dans le calendrier.
          </p>
        </div>
      )}
      {erreurs.length > 0 && (
        <div role="alert" className="rounded-xl border border-brand-600/30 bg-brand-50 p-3 text-brand-800">
          <p className="m-0 font-bold">La date n'est pas enregistrée.</p>
          <ul className="mb-0 mt-1 pl-5">
            {erreurs.map((m) => (
              <li key={m}>{m}</li>
            ))}
          </ul>
        </div>
      )}
      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={enCours || undefined} className={`${bouton} bg-brand-600 text-white`}>
          {enCours ? "Enregistrement…" : enregistrer}
        </button>
        {secondaire}
      </div>
    </form>
  );
}
