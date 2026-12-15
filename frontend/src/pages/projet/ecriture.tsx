import { useState } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { FUSEAU } from "../../lib/dates";
import { ChoixPersonnes } from "../academy/Reglages";
import { EditeurDocument, type EditeurHandle } from "../messagerie/EditeurRiche";

// Les pièces communes aux écrans qui écrivent dans un projet (un message, un
// document) : l'en-tête, le titre, le corps dans l'éditeur riche, « En
// publiant, prévenir… », la date d'une publication programmée, et les refus.
// Chaque erreur de champ est une alerte à clé : elle se redit à chaque
// tentative refusée, au clic comme à Entrée.

export const focus = "focus-visible:outline-2 focus-visible:outline-prune";
export const bouton = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focus}`;
export const boutonSecondaire = `${bouton} bg-white text-encre ring-1 ring-inset ring-prune/40 aria-disabled:opacity-60`;
export const etiquette = "text-sm font-bold text-encre";
export const champ = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-base text-encre sm:text-[15px] ${focus}`;
export const aide = "m-0 text-xs text-texte-discret";
export const carte = "rounded-2xl border border-encre/10 bg-white p-5 shadow-sm sm:p-7";
export const lienDiscret = `inline-flex min-h-11 items-center px-2 text-sm text-texte-discret underline ${focus}`;
const erreurDeChamp = "m-0 text-sm font-bold text-alerte";

export type ModeNotification = "subscribers" | "selected" | "none";
export type Champ = "titre" | "corps" | "date";
export type Erreurs = Partial<Record<Champ, string>>;
export type Genre = "message" | "document" | "fichier";

// « Les 3 personnes abonnées à ce projet », la phrase de la v1 (ISC-148).
export const abonnesEnClair = (n: number) =>
  n === 0 ? "Personne d'autre ne suit ce projet" : n === 1 ? "La seule autre personne abonnée à ce projet" : `Les ${n} personnes abonnées à ce projet`;

// « 4 déc. 2026 à 09:00 » : l'heure saisie est celle du hub, à Bruxelles.
export const datePublication = (local: string) => {
  const [jour, heure] = local.split("T");
  const d = new Date(`${jour}T12:00:00Z`);
  const date = new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric", timeZone: FUSEAU }).format(d);
  return `${date} à ${heure?.slice(0, 5) ?? ""}`;
};

export const titreManquant = (genre: Genre) => `Donne un titre à ton ${genre}.`;
export const corpsManquant = (genre: Genre) => `Écris ton ${genre} avant de l'enregistrer.`;
export const DATE_MANQUANTE = "Choisis une date et une heure pour programmer la publication.";

// Le refus d'une note vocale (champ « voice_note » côté serveur) : il se dit sur
// le champ de la note, pas dans l'alerte du formulaire.
// `invalid_signed_id` et `upload_incomplete` disent la même chose d'un envoi : ils ne vont à la note que si le serveur nomme son champ.
const CODES_SIGNES = ["invalid_signed_id", "upload_incomplete"];
const CODES_NOTE = ["invalid_voice_note", "voice_note_too_large", "voice_note_publish_only"];
export const champDuRefus = (e: ApiError) => (e.details as { error?: { field?: string } }).error?.field;
export const refusDeLaNote = (e: unknown): e is ApiError =>
  e instanceof ApiError && (CODES_NOTE.includes(e.code) || (CODES_SIGNES.includes(e.code) && champDuRefus(e) === "voice_note"));

// Un refus du serveur, dit dans la langue de l'écran.
export const refusServeur = (e: unknown, defaut: string, genre: Genre) => {
  if (!(e instanceof ApiError)) return defaut;
  switch (e.code) {
    case "read_only_project":
      return "Tu lis ce projet sans pouvoir y écrire.";
    case "category_reserved":
      return "La catégorie « Nouvelles du mois » est réservée aux admins du hub.";
    case "not_editable":
      return `Seul·e l'auteur·rice du ${genre}, ou un·e admin du hub, peut le modifier.`;
    case "title_required":
      return titreManquant(genre);
    case "body_required":
      return corpsManquant(genre);
    case "publish_at_required":
      return DATE_MANQUANTE;
    case "publish_at_past":
      return "Cette date est déjà passée : choisis une date et une heure à venir.";
    case "body_not_editable":
      return `Le texte de ce ${genre} porte un élément que cet éditeur ne sait pas garder (une vidéo ou un cadre intégré) : son texte reste tel quel.`;
    case "invalid_voice_note":
      return "Cette note vocale n'est pas un son que l'on sait lire. Enregistre-la de nouveau.";
    case "voice_note_too_large":
      return "Cette note vocale est trop longue (25 Mo au plus). Enregistre-en une plus courte.";
    case "voice_note_publish_only":
      return "Une note vocale ne se garde pas dans un brouillon : publie le " + genre + ", ou retire la note.";
    case "invalid_signed_id":
      if (champDuRefus(e) === "voice_note") return "Cette note vocale n'est pas arrivée en entier. Enregistre-la de nouveau.";
      return "Un fichier joint n'est pas arrivé en entier. Retire-le puis joins-le de nouveau.";
    case "upload_incomplete":
      if (champDuRefus(e) === "voice_note") return "Cette note vocale n'est pas arrivée en entier. Enregistre-la de nouveau.";
      return "Un fichier joint n'est pas arrivé en entier. Retire-le puis joins-le de nouveau.";
    default:
      return defaut;
  }
};

// Une alerte qui se redit : la même phrase deux fois de suite est relue parce
// que sa clé change à chaque refus.
export function useAlerte(): [string | null, (t: string | null) => void, number] {
  const [texte, setTexte] = useState<string | null>(null);
  const [n, setN] = useState(0);
  return [
    texte,
    (t) => {
      setTexte(t);
      if (t) setN((x) => x + 1);
    },
    n,
  ];
}

export function Entete({
  retour,
  retourLibelle,
  projet,
  titre,
  h1,
  pleinePage = false,
}: {
  retour: string;
  retourLibelle: string;
  projet?: string;
  titre: string;
  h1: React.RefObject<HTMLHeadingElement | null>;
  // Titre de page du design system (sections du collectif).
  pleinePage?: boolean;
}) {
  return (
    <>
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link to={retour} className={`inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline ${focus}`}>
          <span aria-hidden="true">←</span>
          {retourLibelle}
        </Link>
        {projet && <span className="min-w-0 text-texte-discret [overflow-wrap:anywhere]">{projet}</span>}
      </nav>
      <h1
        ref={h1}
        tabIndex={-1}
        className={
          pleinePage
            ? "m-0 text-h1-mobile font-black leading-[1.1] text-encre [overflow-wrap:anywhere] focus:outline-none md:text-h1 md:leading-[1.08] md:tracking-[-.02em]"
            : "m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none"
        }
      >
        {titre}
      </h1>
    </>
  );
}

export function Introuvable({
  h1,
  texte,
  lien,
  lienLibelle,
}: {
  h1: React.RefObject<HTMLHeadingElement | null>;
  texte: string;
  lien: string;
  lienLibelle: string;
}) {
  return (
    <>
      <h1 ref={h1} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
        Écriture impossible
      </h1>
      <p className="m-0 text-encre-douce">
        {texte}{" "}
        <Link to={lien} className={`font-bold text-prune underline ${focus}`}>
          {lienLibelle}
        </Link>
      </p>
    </>
  );
}

export function Chargement({ texte, erreur, reessayer }: { texte: string; erreur: boolean; reessayer: () => void }) {
  return erreur ? (
    <div role="alert" className="flex flex-wrap items-center gap-3">
      <p className="m-0">Impossible de charger le composeur.</p>
      <button type="button" onClick={reessayer} className={`${bouton} bg-encre text-white`}>
        Réessayer
      </button>
    </div>
  ) : (
    <p role="status" className="text-texte-discret">
      {texte}
    </p>
  );
}

// `cle` change à chaque tentative refusée : l'alerte du champ est redite.
export function ChampTitre({
  ids,
  titre,
  setTitre,
  erreur,
  cle,
  occupe,
  champTitre,
  libelle = "Titre",
}: {
  ids: string;
  titre: string;
  setTitre: (t: string) => void;
  erreur?: string;
  cle: number;
  occupe: boolean;
  champTitre: React.RefObject<HTMLInputElement | null>;
  libelle?: string;
}) {
  return (
    <div className="flex flex-col gap-1">
      <label htmlFor={`${ids}-titre`} className={etiquette}>
        {libelle}
      </label>
      <input
        ref={champTitre}
        id={`${ids}-titre`}
        type="text"
        value={titre}
        onChange={(e) => setTitre(e.target.value)}
        readOnly={occupe}
        aria-invalid={erreur ? true : undefined}
        aria-describedby={erreur ? `${ids}-titre-erreur` : undefined}
        className={champ}
      />
      {erreur && (
        <p key={cle} id={`${ids}-titre-erreur`} role="alert" className={erreurDeChamp}>
          {erreur}
        </p>
      )}
    </div>
  );
}

export function Corps({
  ids,
  editeur,
  initial,
  libelle = "Message",
  erreur,
  cle = 0,
  onChange,
  televerser,
}: {
  ids: string;
  editeur: React.RefObject<EditeurHandle | null>;
  initial: string;
  libelle?: string;
  erreur?: string;
  cle?: number;
  onChange?: (html: string) => void;
  // Les fichiers joints : voir EditeurRiche.
  televerser?: (fichier: File) => Promise<string>;
}) {
  return (
    <div className="flex flex-col gap-1">
      <span id={`${ids}-corps-label`} className={etiquette}>
        {libelle}
      </span>
      <EditeurDocument
        ref={editeur}
        id={`${ids}-corps`}
        label={libelle}
        labelledBy={`${ids}-corps-label`}
        initial={initial}
        describedBy={erreur ? `${ids}-corps-erreur` : undefined}
        invalid={Boolean(erreur)}
        onChange={onChange}
        televerser={televerser}
      />
      {erreur && (
        <p key={cle} id={`${ids}-corps-erreur`} role="alert" className={erreurDeChamp}>
          {erreur}
        </p>
      )}
    </div>
  );
}

type Personne = { id: number; name: string };

// « En publiant, prévenir… » : les abonnés du projet (défaut, avec leur nombre
// et leurs noms), des personnes précises, ou personne. Le même bloc qu'en v1.
export function ChoixNotification({
  ids,
  abonnes,
  personnes,
  mode,
  setMode,
  choisis,
  setChoisis,
}: {
  ids: string;
  abonnes: Personne[];
  personnes: Personne[];
  mode: ModeNotification;
  setMode: (m: ModeNotification) => void;
  choisis: number[];
  setChoisis: (ids: number[]) => void;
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
          {abonnesEnClair(abonnes.length)}
          {abonnes.length > 0 && <span className="block text-sm text-texte-discret [overflow-wrap:anywhere]">{abonnes.map((s) => s.name).join(", ")}</span>}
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
          <ChoixPersonnes
            titre="Personnes à prévenir"
            aideTexte="Seules ces personnes reçoivent une notification à la publication."
            proposables={personnes.map((p) => ({ id: p.id, nom: p.name }))}
            choisis={choisis}
            onChange={setChoisis}
          />
        </div>
      )}
    </fieldset>
  );
}

// La date d'une publication programmée et son bouton.
export function ChampProgrammation({
  ids,
  genre,
  date,
  setDate,
  erreur,
  cle,
  occupe,
  enCours,
  champDate,
  programmer,
}: {
  ids: string;
  genre: Genre;
  date: string;
  setDate: (d: string) => void;
  erreur?: string;
  cle: number;
  occupe: boolean;
  enCours: boolean;
  champDate: React.RefObject<HTMLInputElement | null>;
  programmer: () => void;
}) {
  return (
    <>
      <div className="flex flex-wrap items-end gap-3">
        <div className="flex min-w-0 flex-col gap-1">
          <label htmlFor={`${ids}-date`} className={etiquette}>
            Date et heure de publication
          </label>
          <input
            ref={champDate}
            id={`${ids}-date`}
            type="datetime-local"
            value={date}
            onChange={(e) => setDate(e.target.value)}
            readOnly={occupe}
            aria-invalid={erreur ? true : undefined}
            aria-describedby={erreur ? `${ids}-date-erreur ${ids}-date-aide` : `${ids}-date-aide`}
            className={`${champ} w-auto`}
          />
        </div>
        <button type="button" onClick={programmer} aria-disabled={occupe || undefined} className={boutonSecondaire}>
          {enCours ? "Programmation…" : "Programmer la publication"}
        </button>
      </div>
      <p id={`${ids}-date-aide`} className={aide}>
        Heure de Bruxelles. Le {genre} reste un brouillon, modifiable, jusqu'à sa publication.
      </p>
      {erreur && (
        <p key={cle} id={`${ids}-date-erreur`} role="alert" className={erreurDeChamp}>
          {erreur}
        </p>
      )}
    </>
  );
}
