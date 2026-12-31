import { useState } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { TIMEZONE } from "../../lib/dates";
import { PeopleChoice } from "../academy/Settings";
import { DocumentEditor, type EditorHandle } from "../messaging/RichEditor";

// Les pièces communes aux écrans qui écrivent dans un projet (un message, un
// document) : l'en-tête, le titre, le corps dans l'éditeur riche, « En
// publiant, prévenir… », la date d'une publication programmée, et les refus.
// Chaque erreur de champ est une alerte à clé : elle se redit à chaque
// tentative refusée, au clic comme à Entrée.

export const focus = "focus-visible:outline-2 focus-visible:outline-prune";
export const button = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focus}`;
export const secondaryButton = `${button} bg-white text-encre ring-1 ring-inset ring-prune/40 aria-disabled:opacity-60`;
export const label = "text-sm font-bold text-encre";
export const field = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-base text-encre sm:text-[15px] ${focus}`;
export const help = "m-0 text-xs text-texte-discret";
export const card = "rounded-2xl border border-encre/10 bg-white p-5 shadow-sm sm:p-7";
export const subtleLink = `inline-flex min-h-11 items-center px-2 text-sm text-texte-discret underline ${focus}`;
const fieldErrorClass = "m-0 text-sm font-bold text-alerte";

export type ModeNotification = "subscribers" | "selected" | "none";
export type Field = "title" | "body" | "date";
export type Errors = Partial<Record<Field, string>>;
export type Kind = "message" | "document" | "fichier";

// « Les 3 personnes abonnées à ce projet », la phrase de la v1 (ISC-148).
export const subscribersInLight = (n: number) =>
  n === 0 ? "Personne d'autre ne suit ce projet" : n === 1 ? "La seule autre personne abonnée à ce projet" : `Les ${n} personnes abonnées à ce projet`;

// « 4 déc. 2026 à 09:00 » : l'heure saisie est celle du hub, à Bruxelles.
export const datePublication = (local: string) => {
  const [day, hour] = local.split("T");
  const d = new Date(`${day}T12:00:00Z`);
  const date = new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric", timeZone: TIMEZONE }).format(d);
  return `${date} à ${hour?.slice(0, 5) ?? ""}`;
};

export const missingTitle = (kind: Kind) => `Donne un titre à ton ${kind}.`;
export const missingBody = (kind: Kind) => `Écris ton ${kind} avant de l'enregistrer.`;
export const MISSING_DATE = "Choisis une date et une heure pour programmer la publication.";

// Le refus d'une note vocale (champ « voice_note » côté serveur) : il se dit sur
// le champ de la note, pas dans l'alerte du formulaire.
// `invalid_signed_id` et `upload_incomplete` disent la même chose d'un envoi : ils ne vont à la note que si le serveur nomme son champ.
const CODES_CHARACTERS = ["invalid_signed_id", "upload_incomplete"];
const CODES_NOTE = ["invalid_voice_note", "voice_note_too_large", "voice_note_publish_only"];
export const refusalField = (e: ApiError) => (e.details as { error?: { field?: string } }).error?.field;
export const noteRefusal = (e: unknown): e is ApiError =>
  e instanceof ApiError && (CODES_NOTE.includes(e.code) || (CODES_CHARACTERS.includes(e.code) && refusalField(e) === "voice_note"));

// Un refus du serveur, dit dans la langue de l'écran.
export const serverRefusal = (e: unknown, defaultValue: string, kind: Kind) => {
  if (!(e instanceof ApiError)) return defaultValue;
  switch (e.code) {
    case "read_only_project":
      return "Tu lis ce projet sans pouvoir y écrire.";
    case "category_reserved":
      return "La catégorie « Nouvelles du mois » est réservée aux admins du hub.";
    case "not_editable":
      return `Seul·e l'auteur·rice du ${kind}, ou un·e admin du hub, peut le modifier.`;
    case "title_required":
      return missingTitle(kind);
    case "body_required":
      return missingBody(kind);
    case "publish_at_required":
      return MISSING_DATE;
    case "publish_at_past":
      return "Cette date est déjà passée : choisis une date et une heure à venir.";
    case "body_not_editable":
      return `Le texte de ce ${kind} porte un élément que cet éditeur ne sait pas garder (une vidéo ou un cadre intégré) : son texte reste tel quel.`;
    case "invalid_voice_note":
      return "Cette note vocale n'est pas un son que l'on sait lire. Enregistre-la de nouveau.";
    case "voice_note_too_large":
      return "Cette note vocale est trop longue (25 Mo au plus). Enregistre-en une plus courte.";
    case "voice_note_publish_only":
      return "Une note vocale ne se garde pas dans un brouillon : publie le " + kind + ", ou retire la note.";
    case "invalid_signed_id":
      if (refusalField(e) === "voice_note") return "Cette note vocale n'est pas arrivée en entier. Enregistre-la de nouveau.";
      return "Un fichier joint n'est pas arrivé en entier. Retire-le puis joins-le de nouveau.";
    case "upload_incomplete":
      if (refusalField(e) === "voice_note") return "Cette note vocale n'est pas arrivée en entier. Enregistre-la de nouveau.";
      return "Un fichier joint n'est pas arrivé en entier. Retire-le puis joins-le de nouveau.";
    default:
      return defaultValue;
  }
};

// Une alerte qui se redit : la même phrase deux fois de suite est relue parce
// que sa clé change à chaque refus.
export function useAlert(): [string | null, (t: string | null) => void, number] {
  const [text, setText] = useState<string | null>(null);
  const [n, setN] = useState(0);
  return [
    text,
    (t) => {
      setText(t);
      if (t) setN((x) => x + 1);
    },
    n,
  ];
}

export function Header({
  return_to: back,
  labelBack,
  project: project,
  title: title,
  h1,
  fullPage = false,
}: {
  return_to: string;
  labelBack: string;
  project?: string;
  title: string;
  h1: React.RefObject<HTMLHeadingElement | null>;
  // Titre de page du design system (sections du collectif).
  fullPage?: boolean;
}) {
  return (
    <>
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link to={back} className={`inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline ${focus}`}>
          <span aria-hidden="true">←</span>
          {labelBack}
        </Link>
        {project && <span className="min-w-0 text-texte-discret [overflow-wrap:anywhere]">{project}</span>}
      </nav>
      <h1
        ref={h1}
        tabIndex={-1}
        className={
          fullPage
            ? "m-0 text-h1-mobile font-black leading-[1.1] text-encre [overflow-wrap:anywhere] focus:outline-none md:text-h1 md:leading-[1.08] md:tracking-[-.02em]"
            : "m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none"
        }
      >
        {title}
      </h1>
    </>
  );
}

export function NotFound({
  h1,
  text: text,
  link: link,
  labelLink,
}: {
  h1: React.RefObject<HTMLHeadingElement | null>;
  text: string;
  link: string;
  labelLink: string;
}) {
  return (
    <>
      <h1 ref={h1} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
        Écriture impossible
      </h1>
      <p className="m-0 text-encre-douce">
        {text}{" "}
        <Link to={link} className={`font-bold text-prune underline ${focus}`}>
          {labelLink}
        </Link>
      </p>
    </>
  );
}

export function Loading({ text: text, error: error, retry }: { text: string; error: boolean; retry: () => void }) {
  return error ? (
    <div role="alert" className="flex flex-wrap items-center gap-3">
      <p className="m-0">Impossible de charger le composeur.</p>
      <button type="button" onClick={retry} className={`${button} bg-encre text-white`}>
        Réessayer
      </button>
    </div>
  ) : (
    <p role="status" className="text-texte-discret">
      {text}
    </p>
  );
}

// `cle` change à chaque tentative refusée : l'alerte du champ est redite.
export function TitleField({
  ids,
  title: title,
  setTitle,
  error: error,
  itemKey: key,
  busy,
  titleField,
  label: labelText = "Titre",
}: {
  ids: string;
  title: string;
  setTitle: (t: string) => void;
  error?: string;
  itemKey: number;
  busy: boolean;
  titleField: React.RefObject<HTMLInputElement | null>;
  label?: string;
}) {
  return (
    <div className="flex flex-col gap-1">
      <label htmlFor={`${ids}-titre`} className={label}>
        {labelText}
      </label>
      <input
        ref={titleField}
        id={`${ids}-titre`}
        type="text"
        value={title}
        onChange={(e) => setTitle(e.target.value)}
        readOnly={busy}
        aria-invalid={error ? true : undefined}
        aria-describedby={error ? `${ids}-titre-erreur` : undefined}
        className={field}
      />
      {error && (
        <p key={key} id={`${ids}-titre-erreur`} role="alert" className={fieldErrorClass}>
          {error}
        </p>
      )}
    </div>
  );
}

export function Body({
  ids,
  editor,
  initial,
  label: labelText = "Message",
  error: error,
  itemKey: key = 0,
  onChange,
  upload,
}: {
  ids: string;
  editor: React.RefObject<EditorHandle | null>;
  initial: string;
  label?: string;
  error?: string;
  itemKey?: number;
  onChange?: (html: string) => void;
  // Les fichiers joints : voir EditeurRiche.
  upload?: (file: File) => Promise<string>;
}) {
  return (
    <div className="flex flex-col gap-1">
      <span id={`${ids}-corps-label`} className={label}>
        {labelText}
      </span>
      <DocumentEditor
        ref={editor}
        id={`${ids}-corps`}
        label={labelText}
        labelledBy={`${ids}-corps-label`}
        initial={initial}
        describedBy={error ? `${ids}-corps-erreur` : undefined}
        invalid={Boolean(error)}
        onChange={onChange}
        upload={upload}
      />
      {error && (
        <p key={key} id={`${ids}-corps-erreur`} role="alert" className={fieldErrorClass}>
          {error}
        </p>
      )}
    </div>
  );
}

type Person = { id: number; name: string };

// « En publiant, prévenir… » : les abonnés du projet (défaut, avec leur nombre
// et leurs noms), des personnes précises, ou personne. Le même bloc qu'en v1.
export function NotificationChoice({
  ids,
  subscribers: subscribers,
  people: people,
  mode,
  setMode,
  chosen,
  setChosen,
}: {
  ids: string;
  subscribers: Person[];
  people: Person[];
  mode: ModeNotification;
  setMode: (m: ModeNotification) => void;
  chosen: number[];
  setChosen: (ids: number[]) => void;
}) {
  return (
    <fieldset className="m-0 flex min-w-0 flex-col gap-2 rounded-xl border border-encre/10 bg-fond-vide/40 p-3">
      <legend className="px-1 text-sm font-bold text-encre">En publiant, prévenir…</legend>
      <label className="flex min-h-11 items-start gap-2 py-2 text-[15px] text-encre">
        <input
          type="radio"
          name={`${ids}-notify`}
          checked={mode === "subscribers"}
          onChange={() => setMode("subscribers")}
          className="mt-1 h-5 w-5 flex-none"
        />
        <span className="min-w-0">
          {subscribersInLight(subscribers.length)}
          {subscribers.length > 0 && <span className="block text-sm text-texte-discret [overflow-wrap:anywhere]">{subscribers.map((s) => s.name).join(", ")}</span>}
        </span>
      </label>
      <label className="flex min-h-11 items-center gap-2 text-[15px] text-encre">
        <input type="radio" name={`${ids}-notify`} checked={mode === "selected"} onChange={() => setMode("selected")} className="h-5 w-5 flex-none" />
        Des personnes précises
      </label>
      <label className="flex min-h-11 items-center gap-2 text-[15px] text-encre">
        <input type="radio" name={`${ids}-notify`} checked={mode === "none"} onChange={() => setMode("none")} className="h-5 w-5 flex-none" />
        Ne prévenir personne
      </label>
      {mode === "selected" && (
        <div className="mt-1 pl-1">
          <PeopleChoice
            title="Personnes à prévenir"
            textHelp="Seules ces personnes reçoivent une notification à la publication."
            proposable={people.map((p) => ({ id: p.id, name: p.name }))}
            chosen={chosen}
            onChange={setChosen}
          />
        </div>
      )}
    </fieldset>
  );
}

// La date d'une publication programmée et son bouton.
export function SchedulingField({
  ids,
  kind: kind,
  date,
  setDate,
  error: error,
  itemKey: key,
  busy,
  inProgress,
  dateField,
  schedule,
}: {
  ids: string;
  kind: Kind;
  date: string;
  setDate: (d: string) => void;
  error?: string;
  itemKey: number;
  busy: boolean;
  inProgress: boolean;
  dateField: React.RefObject<HTMLInputElement | null>;
  schedule: () => void;
}) {
  return (
    <>
      <div className="flex flex-wrap items-end gap-3">
        <div className="flex min-w-0 flex-col gap-1">
          <label htmlFor={`${ids}-date`} className={label}>
            Date et heure de publication
          </label>
          <input
            ref={dateField}
            id={`${ids}-date`}
            type="datetime-local"
            value={date}
            onChange={(e) => setDate(e.target.value)}
            readOnly={busy}
            aria-invalid={error ? true : undefined}
            aria-describedby={error ? `${ids}-date-erreur ${ids}-date-aide` : `${ids}-date-aide`}
            className={`${field} w-auto`}
          />
        </div>
        <button type="button" onClick={schedule} aria-disabled={busy || undefined} className={secondaryButton}>
          {inProgress ? "Programmation…" : "Programmer la publication"}
        </button>
      </div>
      <p id={`${ids}-date-aide`} className={help}>
        Heure de Bruxelles. Le {kind} reste un brouillon, modifiable, jusqu'à sa publication.
      </p>
      {error && (
        <p key={key} id={`${ids}-date-erreur`} role="alert" className={fieldErrorClass}>
          {error}
        </p>
      )}
    </>
  );
}
