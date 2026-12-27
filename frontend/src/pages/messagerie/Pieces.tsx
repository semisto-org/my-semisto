import { useHauteurClavier } from "../../lib/clavier";
import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useLayoutEffect,
  useMemo,
  useRef,
  useState,
  type CSSProperties,
  type DragEvent,
  type KeyboardEvent,
  type ReactNode,
  type RefObject,
} from "react";
import { createPortal } from "react-dom";
import { ApiError } from "../../api/client";
import { envoyerFichier, tailleLisible, TAILLE_MAX } from "../../api/envoiDirect";
import type { Fichier, NoteVocale } from "../../api/messagerie";
import type { EditeurHandle, FormeComposer } from "./EditeurRiche";
import { GrilleEmojis } from "./GrilleEmojis";

// Les pièces jointes et les notes vocales de la Messagerie, comme le composer
// v1 (`_composer_fil`, `chat_drop`, `attachment_preview`, `voice_recorder`,
// `emoji_picker`) et le rendu d'un message (`shared/chat_file`,
// `shared/voice_note`, `shared/lightbox`) :
// - avant l'envoi, chaque fichier part tout de suite par l'envoi direct, avec
//   sa barre de progression ; on peut l'annuler, ou le retirer une fois prêt ;
// - la note vocale s'enregistre (MediaRecorder), se réécoute, se retire ;
// - à l'affichage, les images s'ouvrent dans une visionneuse, le reste se lit
//   ou se télécharge.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const outil = `inline-flex h-11 min-w-11 items-center justify-center gap-1 rounded-lg px-2 text-[15px] text-encre-douce hover:bg-survol-liste md:h-8 md:min-w-8 md:px-1.5 ${focus}`;
const lien = `font-bold text-prune underline ${focus}`;
// Au plus autant de fichiers par message (la borne du serveur, `FICHIERS_MAX`).
export const FICHIERS_MAX = 20;
// Et autant d'octets, tous fichiers compris (`TOTAL_MAX`), et pour une note
// vocale (`NOTE_MAX`) : les bornes du serveur, dites avant tout envoi.
export const TOTAL_MAX = 200 * 1024 * 1024;
export const NOTE_MAX = 25 * 1024 * 1024;

// ── Les fichiers à envoyer ─────────────────────────────────────────────────
export type PieceAEnvoyer = {
  cle: string;
  nom: string;
  taille: number;
  progres: number;
  etat: "envoi" | "pret" | "erreur";
  signedId: string | null;
  erreur: string | null;
  apercu: string | null;
};

let compteur = 0;
const nouvelleCle = () => `piece-${Date.now()}-${++compteur}`;
const apercuDe = (f: File) => (f.type.startsWith("image/") && typeof URL.createObjectURL === "function" ? URL.createObjectURL(f) : null);
const liberer = (url: string | null) => {
  if (url && typeof URL.revokeObjectURL === "function") URL.revokeObjectURL(url);
};
const tropLourd = (max: number) => `Trop lourd : ${Math.round(max / 1024 / 1024)} Mo au plus.`;
const motifDeRefus = (e: unknown, max: number) =>
  e instanceof ApiError && e.code === "too_large" ? tropLourd(max) : "L'envoi a échoué. Retire-le et réessaie.";

export function usePiecesAEnvoyer(hubId: number | null, dire: (phrase: string) => void, tailleMax = TAILLE_MAX) {
  const [pieces, setPieces] = useState<PieceAEnvoyer[]>([]);
  const controles = useRef(new Map<string, AbortController>());
  const courantes = useRef(pieces);
  courantes.current = pieces;
  const maj = (cle: string, patch: Partial<PieceAEnvoyer>) => setPieces((ps) => ps.map((p) => (p.cle === cle ? { ...p, ...patch } : p)));

  const ajouter = useCallback(
    (fichiers: File[]) => {
      const place = FICHIERS_MAX - courantes.current.length;
      if (fichiers.length > place) dire(`${FICHIERS_MAX} fichiers au plus par message : ${fichiers.length - Math.max(0, place)} n'ont pas été ajoutés.`);
      const pris = fichiers.slice(0, Math.max(0, place));
      if (pris.length === 0) return;
      // Le total du message : ce qui attend déjà (hors refusés), puis chaque
      // nouveau fichier ; celui qui ferait passer la borne est refusé.
      let total = courantes.current.filter((p) => p.etat !== "erreur").reduce((n, p) => n + p.taille, 0);
      const nouvelles = pris.map((f) => {
        const refus = f.size > tailleMax ? tropLourd(tailleMax) : total + f.size > TOTAL_MAX ? "Le message dépasserait 200 Mo." : null;
        if (!refus) total += f.size;
        return { f, cle: nouvelleCle(), refus };
      });
      setPieces((ps) => [
        ...ps,
        ...nouvelles.map(({ f, cle, refus }) => ({
          cle,
          nom: f.name,
          taille: f.size,
          progres: 0,
          etat: refus ? ("erreur" as const) : ("envoi" as const),
          signedId: null,
          erreur: refus,
          apercu: apercuDe(f),
        })),
      ]);
      dire(pris.length > 1 ? `${pris.length} fichiers ajoutés au message.` : `${pris[0]!.name} ajouté au message.`);
      for (const { f, cle, refus } of nouvelles) {
        if (refus) continue;
        const controle = new AbortController();
        controles.current.set(cle, controle);
        envoyerFichier(f, { hubId, signal: controle.signal, progres: (x) => maj(cle, { progres: x }) })
          .then((signedId) => maj(cle, { etat: "pret", signedId, progres: 1 }))
          .catch((e) => {
            if (controle.signal.aborted) return;
            maj(cle, { etat: "erreur", erreur: motifDeRefus(e, tailleMax) });
            dire(`${f.name} : ${motifDeRefus(e, tailleMax)}`);
          })
          .finally(() => controles.current.delete(cle));
      }
    },
    [hubId, dire, tailleMax],
  );

  // `parti`: it left with a message, nothing to say about it.
  const retirer = useCallback((cle: string, parti = false) => {
    const p = courantes.current.find((x) => x.cle === cle);
    if (p && !parti) dire(p.etat === "envoi" ? `Envoi de ${p.nom} annulé.` : `${p.nom} retiré du message.`);
    controles.current.get(cle)?.abort();
    controles.current.delete(cle);
    setPieces((ps) => {
      liberer(ps.find((p) => p.cle === cle)?.apercu ?? null);
      return ps.filter((p) => p.cle !== cle);
    });
  }, [dire]);

  const vider = useCallback(() => {
    setPieces((ps) => {
      ps.forEach((p) => liberer(p.apercu));
      return [];
    });
  }, []);

  // Quand plus rien n'est en cours, et que quelque chose attend : on le dit.
  const enCours = pieces.some((p) => p.etat === "envoi");
  const etaitEnCours = useRef(false);
  useEffect(() => {
    if (etaitEnCours.current && !enCours && courantes.current.some((p) => p.etat === "pret")) dire("Fichiers prêts à partir.");
    etaitEnCours.current = enCours;
  }, [enCours, dire]);

  // Où rendre le focus quand le dernier fichier est retiré.
  const joindre = useRef<HTMLButtonElement>(null);

  useEffect(
    () => () => {
      controles.current.forEach((c) => c.abort());
      courantes.current.forEach((p) => liberer(p.apercu));
    },
    [],
  );

  return {
    pieces,
    ajouter,
    retirer,
    vider,
    joindre,
    enCours,
    enErreur: pieces.some((p) => p.etat === "erreur"),
    signedIds: pieces.filter((p) => p.etat === "pret").map((p) => p.signedId!),
  };
}
export type Pieces = ReturnType<typeof usePiecesAEnvoyer>;

// ── La note vocale ─────────────────────────────────────────────────────────
type EtatNote = "repos" | "enregistre" | "envoi" | "prete" | "erreur";

export function useNoteVocale(hubId: number | null, dire: (phrase: string) => void, de: "message" | "commentaire" | "document" = "message", secondesMax = Infinity) {
  const [etat, setEtat] = useState<EtatNote>("repos");
  const [secondes, setSecondes] = useState(0);
  const [url, setUrl] = useState<string | null>(null);
  const [signedId, setSignedId] = useState<string | null>(null);
  const [message, setMessage] = useState<string | null>(null);
  const enregistreur = useRef<MediaRecorder | null>(null);
  const flux = useRef<MediaStream | null>(null);
  const morceaux = useRef<Blob[]>([]);
  const annule = useRef(false);
  const minuterie = useRef<number | null>(null);
  const controle = useRef<AbortController | null>(null);
  // L'enregistrement dont l'envoi a échoué : « Réessayer » le renvoie tel quel.
  const [aRenvoyer, setARenvoyer] = useState<File | null>(null);
  // Le navigateur sait-il enregistrer ? Sinon le 🎙 ne s'affiche pas.
  const possible = typeof window !== "undefined" && typeof window.MediaRecorder !== "undefined" && Boolean(navigator.mediaDevices?.getUserMedia);
  // Les boutons qui reçoivent le focus à chaque étape (le précédent disparaît).
  const micro = useRef<HTMLButtonElement>(null);
  const boutonArreter = useRef<HTMLButtonElement>(null);
  const boutonRetirer = useRef<HTMLButtonElement>(null);
  const precedent = useRef<EtatNote>("repos");
  useEffect(() => {
    const avant = precedent.current;
    precedent.current = etat;
    if (avant === etat) return;
    // On ne reprend le focus que s'il s'est perdu avec le bouton qui l'avait
    // (après l'envoi du message, il reste dans l'éditeur).
    const perdu = !document.activeElement || document.activeElement === document.body;
    if (!perdu) return;
    const cible = etat === "enregistre" ? boutonArreter : etat === "repos" ? micro : boutonRetirer;
    cible.current?.focus({ preventScroll: true });
  }, [etat]);

  const couper = () => {
    if (minuterie.current) window.clearInterval(minuterie.current);
    minuterie.current = null;
    flux.current?.getTracks().forEach((t) => t.stop());
    flux.current = null;
    delete document.body.dataset.voiceRecording;
  };

  const demarrer = async () => {
    setMessage(null);
    if (!navigator.mediaDevices?.getUserMedia || typeof window.MediaRecorder === "undefined") {
      setMessage("L'enregistrement vocal n'est pas pris en charge par ce navigateur.");
      return;
    }
    try {
      flux.current = await navigator.mediaDevices.getUserMedia({ audio: true });
    } catch {
      setMessage("Accès au micro refusé. Autorise-le dans les réglages de ton navigateur.");
      return;
    }
    morceaux.current = [];
    annule.current = false;
    const rec = new MediaRecorder(flux.current);
    enregistreur.current = rec;
    rec.addEventListener("dataavailable", (e) => {
      if (e.data && e.data.size) morceaux.current.push(e.data);
    });
    rec.addEventListener("stop", () => void finir(rec.mimeType));
    rec.start();
    setSecondes(0);
    setEtat("enregistre");
    document.body.dataset.voiceRecording = "true";
    minuterie.current = window.setInterval(() => setSecondes((s) => s + 1), 1000);
    dire("Enregistrement en cours.");
  };

  // Le format de la v1 : ce que donne MediaRecorder (webm/opus, ou mp4 sur Safari).
  const finir = async (mime: string) => {
    if (annule.current) {
      annule.current = false;
      morceaux.current = [];
      setEtat("repos");
      return;
    }
    const type = mime || "audio/webm";
    const blob = new Blob(morceaux.current, { type });
    const ext = type.includes("ogg") ? "ogg" : type.includes("mp4") ? "m4a" : "webm";
    const fichier = new File([blob], `voice-note.${ext}`, { type });
    if (blob.size > NOTE_MAX) {
      setEtat("erreur");
      setMessage("Note trop longue : 25 Mo au plus. Retire-la et enregistre plus court.");
      return;
    }
    setUrl(typeof URL.createObjectURL === "function" ? URL.createObjectURL(blob) : null);
    await envoyer(fichier);
  };

  const envoyer = async (fichier: File) => {
    setARenvoyer(null);
    setMessage(null);
    setEtat("envoi");
    const c = new AbortController();
    controle.current = c;
    try {
      const id = await envoyerFichier(fichier, { hubId, signal: c.signal });
      if (c.signal.aborted) return;
      setSignedId(id);
      setEtat("prete");
      dire("Note vocale prête à partir.");
    } catch {
      if (c.signal.aborted) return;
      setARenvoyer(fichier);
      setEtat("erreur");
      setMessage("L'envoi de la note a échoué. Ton enregistrement est gardé tant que tu restes sur cette page.");
    }
  };

  const arreter = () => {
    if (enregistreur.current && enregistreur.current.state !== "inactive") enregistreur.current.stop();
    couper();
  };

  // The longest note this conversation takes: the recording stops there, and is kept.
  useEffect(() => {
    if (etat !== "enregistre" || secondes < secondesMax) return;
    arreter();
    dire(`Enregistrement arrêté : ${Math.round(secondesMax / 60)} minutes au plus.`);
  }, [etat, secondes, secondesMax]); // eslint-disable-line react-hooks/exhaustive-deps

  // Annuler PENDANT l'enregistrement : on arrête, et on ne garde rien (#870).
  const annuler = () => {
    annule.current = true;
    arreter();
    setEtat("repos");
    dire("Enregistrement annulé.");
  };

  const retirer = () => {
    controle.current?.abort();
    liberer(url);
    setUrl(null);
    setSignedId(null);
    setMessage(null);
    setARenvoyer(null);
    setEtat("repos");
    dire(`Note vocale retirée du ${de}.`);
  };

  const vider = () => {
    liberer(url);
    setUrl(null);
    setSignedId(null);
    setEtat("repos");
  };

  useEffect(
    () => () => {
      annule.current = true;
      if (enregistreur.current && enregistreur.current.state !== "inactive") enregistreur.current.stop();
      couper();
      controle.current?.abort();
    },
    [],
  );

  return {
    etat,
    secondes,
    url,
    signedId: etat === "prete" ? signedId : null,
    message,
    possible,
    refs: { micro, arreter: boutonArreter, retirer: boutonRetirer },
    demarrer,
    arreter,
    annuler,
    retirer,
    reessayer: aRenvoyer ? () => void envoyer(aRenvoyer) : null,
    vider,
  };
}
export type Note = ReturnType<typeof useNoteVocale>;

// Ce qui empêche le message de partir, dit en clair (rien ne se perd en silence).
export function pasPret(pj: Pieces, note: Note): string | null {
  if (note.etat === "enregistre") return "Arrête d'abord l'enregistrement.";
  const rate = pj.pieces.find((p) => p.etat === "erreur");
  if (rate) return `${rate.nom} n'est pas parti. Retire-le ou réessaie.`;
  if (note.etat === "erreur") return "La note vocale n'est pas partie. Retire-la ou réessaie.";
  if (pj.enCours) return "Attends la fin de l'envoi des fichiers.";
  if (note.etat === "envoi") return "Attends la fin de l'envoi de la note vocale.";
  return null;
}

const duree = (s: number) => `${Math.floor(s / 60)}:${String(s % 60).padStart(2, "0")}`;

// L'état de la note vocale du composer : l'enregistrement en cours (arrêter,
// annuler), la note à réécouter ou à retirer, et ce qui l'a fait échouer.
export function NoteDuComposer({ note }: { note: Note }) {
  return (
    <>
      {note.etat === "enregistre" && (
        <p className="m-0 flex flex-wrap items-center gap-2 text-sm">
          <span className="font-bold text-ton-attention" aria-live="off">
            <span aria-hidden="true">● </span>
            {duree(note.secondes)}
          </span>
          <button ref={note.refs.arreter} type="button" onClick={note.arreter} className={`${outil} font-bold text-prune`}>
            Arrêter l'enregistrement
          </button>
          <button type="button" onClick={note.annuler} className={`${outil} underline`}>
            Annuler
          </button>
        </p>
      )}
      {(note.etat === "envoi" || note.etat === "prete" || note.etat === "erreur") && (
        <div className="flex flex-wrap items-center gap-2">
          {note.url && <audio controls src={note.url} aria-label="Ta note vocale" className="h-11 w-full max-w-xs" />}
          {note.etat === "envoi" && <span className="text-sm text-texte-discret">Envoi de la note…</span>}
          {note.reessayer && (
            <button type="button" onClick={note.reessayer} className={`${outil} font-bold text-prune underline`}>
              Réessayer
            </button>
          )}
          <button ref={note.refs.retirer} type="button" onClick={note.retirer} className={`${outil} underline`}>
            Retirer la note
          </button>
        </div>
      )}
      {note.message && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          {note.message}
        </p>
      )}
    </>
  );
}

// Ce qui empêche un envoi qui ne porte qu'une note vocale (le fil d'un élément).
export function noteEnAttente(note: Note): string | null {
  if (note.etat === "enregistre") return "Arrête d'abord l'enregistrement.";
  if (note.etat === "erreur") return "La note vocale n'est pas partie. Retire-la ou réessaie.";
  if (note.etat === "envoi") return "Attends la fin de l'envoi de la note vocale.";
  return null;
}

// Ce qui attend dans le message : les fichiers (barre de progression, annuler
// ou retirer) et la note vocale (le chrono, puis la réécoute).
export function PiecesDuComposer({ pj, note }: { pj: Pieces; note: Note }) {
  const liste = useRef<HTMLUListElement>(null);
  // Après un retrait, le focus va au ✕ du fichier suivant, sinon du précédent,
  // sinon à « Joindre un fichier » : jamais sur le corps de la page.
  const aFocaliser = useRef<string | null>(null);
  useEffect(() => {
    const cle = aFocaliser.current;
    if (cle === null) return;
    aFocaliser.current = null;
    const bouton = cle ? liste.current?.querySelector<HTMLElement>(`[data-cle="${cle}"] button`) : null;
    (bouton ?? pj.joindre.current)?.focus({ preventScroll: true });
  }, [pj.pieces, pj.joindre]);
  const retirer = (i: number) => {
    const voisine = pj.pieces[i + 1] ?? pj.pieces[i - 1];
    aFocaliser.current = voisine?.cle ?? "";
    pj.retirer(pj.pieces[i]!.cle);
  };
  if (pj.pieces.length === 0 && note.etat === "repos" && !note.message) return null;
  return (
    <div className="flex flex-col gap-2">
      {pj.pieces.length > 0 && (
        <ul ref={liste} aria-label="Fichiers joints" className="m-0 flex list-none flex-wrap gap-2 p-0">
          {pj.pieces.map((p, i) => (
            <li key={p.cle} data-piece={p.nom} data-cle={p.cle} className="flex w-full max-w-xs min-w-0 items-center gap-2 rounded-lg border border-encre/14 bg-white py-1 pl-2 sm:w-64">
              {p.apercu ? (
                <img src={p.apercu} alt="" className="h-9 w-9 flex-none rounded object-cover" />
              ) : (
                <span aria-hidden="true" className="flex h-9 w-9 flex-none items-center justify-center rounded bg-encre/7 text-encre-douce">
                  📎
                </span>
              )}
              <span className="min-w-0 flex-1">
                <span className="block truncate text-sm font-bold text-encre">{p.nom}</span>
                {p.etat === "envoi" ? (
                  <span
                    role="progressbar"
                    aria-label={`Envoi de ${p.nom}`}
                    aria-valuemin={0}
                    aria-valuemax={100}
                    aria-valuenow={Math.round(p.progres * 100)}
                    className="mt-1 block h-1.5 overflow-hidden rounded-full bg-tuile-lavande"
                  >
                    <span className="block h-full bg-encre transition-[width]" style={{ width: `${Math.round(p.progres * 100)}%` }} />
                  </span>
                ) : p.etat === "erreur" ? (
                  <span className="block text-xs font-bold text-alerte">{p.erreur}</span>
                ) : (
                  <span className="block text-xs text-texte-discret">{tailleLisible(p.taille)}</span>
                )}
              </span>
              <button
                type="button"
                onClick={() => retirer(i)}
                aria-label={p.etat === "envoi" ? `Annuler l'envoi de ${p.nom}` : `Retirer ${p.nom}`}
                title={p.etat === "envoi" ? "Annuler l'envoi" : "Retirer ce fichier"}
                className={`${outil} flex-none text-texte-discret`}
              >
                <span aria-hidden="true">✕</span>
              </button>
            </li>
          ))}
        </ul>
      )}
      <NoteDuComposer note={note} />
    </div>
  );
}

// ── Les outils du composer : Joindre, mise en forme, emoji, mention, micro ─
function Trait({ children }: { children: ReactNode }) {
  return (
    <svg viewBox="0 0 24 24" className="h-5 w-5" fill="none" stroke="currentColor" strokeWidth={2} strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      {children}
    </svg>
  );
}

export function OutilsComposer({
  pj,
  note,
  editeur,
  forme = null,
  sansFichiers = false,
  short = false,
}: {
  pj: Pieces;
  note: Note;
  editeur: RefObject<EditeurHandle | null>;
  forme?: FormeComposer | null;
  // No file from this person here: no paperclip.
  sansFichiers?: boolean;
  // Files and voice only: beside a wide send button.
  short?: boolean;
}) {
  const champ = useRef<HTMLInputElement>(null);
  return (
    <div className="flex min-w-0 flex-none items-center gap-0.5">
      <input
        ref={champ}
        type="file"
        multiple
        hidden
        tabIndex={-1}
        aria-hidden="true"
        onChange={(e) => {
          pj.ajouter([...(e.target.files ?? [])]);
          e.target.value = "";
        }}
      />
      {!sansFichiers && (
        <button ref={pj.joindre} type="button" onClick={() => champ.current?.click()} aria-label="Joindre un fichier" title="Joindre un fichier" className={outil}>
          <Trait>
            <path d="m21.44 11.05-9.19 9.19a6 6 0 0 1-8.49-8.49l8.57-8.57A4 4 0 1 1 18 8.84l-8.59 8.57a2 2 0 0 1-2.83-2.83l8.49-8.48" />
          </Trait>
        </button>
      )}
      {forme && (
        <button
          type="button"
          aria-label="Mise en forme"
          title="Mise en forme"
          aria-pressed={forme.ouverte}
          aria-expanded={forme.ouverte}
          aria-controls={forme.ouverte ? forme.idBarre : undefined}
          onMouseDown={(e) => e.preventDefault()}
          onClick={forme.basculer}
          className={`${outil} font-bold tracking-tight aria-pressed:bg-tuile-lavande aria-pressed:text-encre`}
        >
          <span aria-hidden="true">Aa</span>
        </button>
      )}
      {!short && <ChoixEmoji editeur={editeur} />}
      {!short && <button
        type="button"
        aria-label="Citer quelqu'un"
        title="Citer quelqu'un"
        onMouseDown={(e) => e.preventDefault()}
        onClick={() => editeur.current?.citer()}
        className={`${outil} text-base font-bold`}
      >
        <span aria-hidden="true">@</span>
      </button>}
      {note.possible && note.etat === "repos" && (
        <button ref={note.refs.micro} type="button" onClick={() => void note.demarrer()} aria-label="Enregistrer une note vocale" title="Enregistrer une note vocale" className={outil}>
          <Trait>
            <path d="M12 2a3 3 0 0 0-3 3v7a3 3 0 0 0 6 0V5a3 3 0 0 0-3-3Z" />
            <path d="M19 10v2a7 7 0 0 1-14 0v-2" />
            <path d="M12 19v3" />
          </Trait>
        </button>
      )}
    </div>
  );
}

// Send control: a paper-plane icon. The accessible name stays « Envoyer ».
// `aide`: the keyboard help, shown in the send button's tooltip (the field
// keeps it as its accessible description). `to`: someone outside the team
// receives it, so the button names them.
export function BoutonEnvoyer({ inactif, envoi, aide, to }: { inactif: boolean; envoi: boolean; aide?: string; to?: string }) {
  if (to)
    return (
      <button
        type="submit"
        title={aide}
        aria-disabled={inactif || undefined}
        className={`ml-auto inline-flex h-11 min-w-0 items-center justify-center gap-2 rounded-[10px] bg-client px-4 text-courant font-bold text-white hover:bg-client-texte aria-disabled:opacity-55 aria-disabled:hover:bg-client md:h-9 ${focus}`}
      >
        <Trait>
          <path d="m22 2-7 20-4-9-9-4Z" />
          <path d="M22 2 11 13" />
        </Trait>
        <span className="min-w-0 truncate">{envoi ? "Envoi…" : `Envoyer à ${to}`}</span>
      </button>
    );
  return (
    <button
      type="submit"
      aria-label={envoi ? "Envoi…" : "Envoyer"}
      title={envoi ? "Envoi…" : aide ? `Envoyer\n${aide}` : "Envoyer"}
      aria-disabled={inactif || undefined}
      className={`ml-1 inline-flex h-11 w-11 shrink-0 items-center justify-center rounded-lg bg-tuile-lavande md:h-8 md:w-8 text-prune hover:bg-prune hover:text-white aria-disabled:bg-transparent aria-disabled:text-texte-discret aria-disabled:hover:bg-transparent aria-disabled:hover:text-texte-discret ${focus}`}
    >
      {envoi ? (
        <span aria-hidden="true" className="text-sm font-bold">
          …
        </span>
      ) : (
        <Trait>
          <path d="m22 2-7 20-4-9-9-4Z" />
          <path d="M22 2 11 13" />
        </Trait>
      )}
    </button>
  );
}

// La palette courte de la v1 (`shared/_emoji_picker`) : la frappe rapide. Le
// reste se cherche par son nom dans le même sélecteur (`GrilleEmojis`), ou se
// tape « :nom: » dans le message.
export const EMOJIS = ["👍", "👏", "🙌", "🎉", "🚀", "🔥", "✅", "❤️", "😀", "😅", "😉", "😍", "🤔", "😮", "😢", "😴", "🙏", "💪", "👀", "🤝", "🌱", "🌳", "🍎", "🐝", "☀️", "🌧️", "⏰", "📅", "📌", "📎", "✏️", "❓"];
// Huit colonnes dans la bulle, six dans la feuille : chaque case garde ses 44 px à 320.
const COLONNES = 8;
const COLONNES_FEUILLE = 6;
const PETIT_ECRAN = "(max-width: 639px)";
const petitEcran = () => typeof window.matchMedia === "function" && window.matchMedia(PETIT_ECRAN).matches;

function ChoixEmoji({ editeur }: { editeur: RefObject<EditeurHandle | null> }) {
  const [ouvert, setOuvert] = useState(false);
  const [feuille, setFeuille] = useState(false);
  const clavier = useHauteurClavier();
  const colonnes = feuille ? COLONNES_FEUILLE : COLONNES;
  const [place, setPlace] = useState<CSSProperties>({ visibility: "hidden" });
  const bouton = useRef<HTMLButtonElement>(null);
  const grille = useRef<HTMLDivElement>(null);

  useLayoutEffect(() => {
    if (!ouvert || feuille) return;
    const caler = () => {
      const b = bouton.current?.getBoundingClientRect();
      const h = grille.current?.offsetHeight ?? 0;
      const l = grille.current?.offsetWidth ?? 0;
      if (!b) return;
      const marge = 8;
      const top = b.top - h - 4 >= marge ? b.top - h - 4 : Math.min(b.bottom + 4, window.innerHeight - h - marge);
      const left = Math.min(Math.max(marge, b.left), window.innerWidth - l - marge);
      setPlace({ position: "fixed", top, left });
    };
    caler();
    window.addEventListener("resize", caler);
    return () => window.removeEventListener("resize", caler);
  }, [ouvert, feuille]);

  useEffect(() => {
    if (!ouvert) return;
    const dehors = (e: PointerEvent) => {
      if (!grille.current?.contains(e.target as Node) && !bouton.current?.contains(e.target as Node)) setOuvert(false);
    };
    document.addEventListener("pointerdown", dehors);
    return () => document.removeEventListener("pointerdown", dehors);
  }, [ouvert, place]);

  const fermer = () => {
    setOuvert(false);
    bouton.current?.focus();
  };
  const choisir = (e: string) => {
    setOuvert(false);
    editeur.current?.inserer(e);
  };
  return (
    <>
      <button
        ref={bouton}
        type="button"
        aria-label="Emoji"
        title="Emoji"
        aria-haspopup="dialog"
        aria-expanded={ouvert}
        onClick={() => {
          setFeuille(petitEcran());
          setPlace({ visibility: "hidden" });
          setOuvert((o) => !o);
        }}
        className={outil}
      >
        <Trait>
          <circle cx="12" cy="12" r="10" />
          <path d="M8 14s1.5 2 4 2 4-2 4-2" />
          <path d="M9 9h.01" />
          <path d="M15 9h.01" />
        </Trait>
      </button>
      {ouvert &&
        createPortal(
          <>
            {feuille && <div aria-hidden="true" className="fixed inset-0 z-40 bg-encre/30" onClick={() => setOuvert(false)} />}
            <div
              ref={grille}
              role="dialog"
              aria-label="Choisir un emoji"
              onKeyDown={(e) => {
                // Échap et Tab referment aussi depuis le cadre lui-même.
                if (e.key === "Escape" || e.key === "Tab") {
                  e.preventDefault();
                  e.stopPropagation();
                  fermer();
                }
              }}
              className={`z-50 border border-encre/10 bg-white p-1 shadow-lg ${feuille ? "fixed inset-x-0 bottom-0 rounded-t-2xl pb-[max(0.5rem,env(safe-area-inset-bottom))]" : "w-[24rem] max-w-[calc(100vw-1rem)] rounded-xl"}`}
              style={feuille ? { bottom: clavier } : place}
            >
              <GrilleEmojis sansClavier={feuille} palette={EMOJIS} colonnes={colonnes} onChoisir={choisir} onFermer={fermer} />
            </div>
          </>,
          document.body,
        )}
    </>
  );
}

// ── Glisser-déposer ────────────────────────────────────────────────────────
// Lâchés n'importe où sur la conversation, les fichiers rejoignent le message
// (rien ne part au lâcher), comme `chat_drop` en v1. Les écouteurs sont en
// capture : un fichier lâché sur l'éditeur finit dans les pièces, pas dans le
// texte, et le navigateur ne l'ouvre pas.
const deFichiers = (e: DragEvent) => [...(e.dataTransfer?.types ?? [])].includes("Files");

export function useDepot(ajouter: (f: File[]) => void, actif: boolean) {
  const [survol, setSurvol] = useState(false);
  const profondeur = useRef(0);
  if (!actif) return { props: {}, voile: null };
  return {
    props: {
      onDragEnterCapture: (e: DragEvent) => {
        if (!deFichiers(e)) return;
        e.preventDefault();
        profondeur.current += 1;
        setSurvol(true);
      },
      onDragOverCapture: (e: DragEvent) => {
        if (!deFichiers(e)) return;
        e.preventDefault();
        e.dataTransfer.dropEffect = "copy";
      },
      onDragLeaveCapture: (e: DragEvent) => {
        if (!deFichiers(e)) return;
        profondeur.current = Math.max(0, profondeur.current - 1);
        if (profondeur.current === 0) setSurvol(false);
      },
      onDropCapture: (e: DragEvent) => {
        if (!deFichiers(e)) return;
        e.preventDefault();
        e.stopPropagation();
        profondeur.current = 0;
        setSurvol(false);
        const fichiers = [...(e.dataTransfer.files ?? [])];
        if (fichiers.length > 0) ajouter(fichiers);
      },
    },
    voile: survol ? (
      <div aria-hidden="true" className="pointer-events-none absolute inset-0 z-20 flex flex-col items-center justify-center gap-1 rounded-2xl border-2 border-dashed border-prune/50 bg-tuile-lavande/90 p-4 text-center">
        <p className="m-0 text-lg font-black text-encre">Lâche tes fichiers ici</p>
        <p className="m-0 text-sm text-encre-douce">Ils attendent dans le message, et partent quand tu l'envoies.</p>
      </div>
    ) : null,
  };
}

// ── L'affichage dans un message ────────────────────────────────────────────
type Ouvrir = (id: number, declencheur: HTMLElement) => void;
const VisionneuseCtx = createContext<Ouvrir | null>(null);

// Ouvre la visionneuse du fournisseur le plus proche (nul hors d'un fournisseur) : les écrans qui
// montrent des fichiers hors d'un message (« Tout » > Fichiers) y branchent leur déclencheur.
export const useOuvrirVisionneuse = () => useContext(VisionneuseCtx);

export function FichiersDuMessage({ fichiers }: { fichiers: Fichier[] }) {
  const ouvrir = useContext(VisionneuseCtx);
  if (fichiers.length === 0) return null;
  const images = fichiers.filter((f) => f.genre === "image");
  const autres = fichiers.filter((f) => f.genre !== "image");
  return (
    <div className="mt-2 flex flex-col gap-2">
      {images.length > 0 && (
        <ul aria-label="Images" className="m-0 flex list-none flex-wrap gap-2 p-0">
          {images.map((f) => (
            <li key={f.id}>
              {ouvrir ? (
                <button
                  type="button"
                  data-fichier={f.id}
                  onClick={(e) => ouvrir(f.id, e.currentTarget)}
                  aria-label={`Agrandir ${f.nom}`}
                  className={`flex min-h-11 min-w-11 cursor-zoom-in items-center justify-center overflow-hidden rounded-lg border border-encre/10 ${focus}`}
                >
                  <img src={f.url} alt={f.nom} loading="lazy" className="block max-h-64 w-auto max-w-full" />
                </button>
              ) : (
                <a href={f.url} target="_blank" rel="noopener" className={`flex min-h-11 min-w-11 items-center justify-center overflow-hidden rounded-lg border border-encre/10 ${focus}`}>
                  <img src={f.url} alt={f.nom} loading="lazy" className="block max-h-64 w-auto max-w-full" />
                </a>
              )}
            </li>
          ))}
        </ul>
      )}
      {autres.map((f) => (
        <div key={f.id} className="flex max-w-full flex-col gap-1">
          {f.genre === "pdf" && ouvrir ? (
            <button
              type="button"
              data-fichier={f.id}
              onClick={(e) => ouvrir(f.id, e.currentTarget)}
              aria-label={`Aperçu rapide de ${f.nom}`}
              className={`flex min-h-11 w-full max-w-sm items-center gap-3 rounded-lg border border-filet-champ bg-white px-3 py-2 text-left hover:border-prune/40 ${focus}`}
            >
              <span aria-hidden="true" className="flex h-9 w-9 flex-none items-center justify-center rounded-md bg-encre-douce text-xs font-bold text-white">
                PDF
              </span>
              <span className="min-w-0">
                <span className="block truncate text-sm font-bold text-encre">{f.nom}</span>
                <span className="block text-xs text-texte-discret">PDF · {tailleLisible(f.taille)}</span>
              </span>
            </button>
          ) : f.genre === "video" ? (
            <video controls preload="metadata" src={f.url} aria-label={f.nom} className="max-h-72 w-full max-w-md rounded-lg bg-encre" />
          ) : f.genre === "audio" ? (
            <audio controls preload="metadata" src={f.url} aria-label={f.nom} className="h-11 w-full max-w-xs" />
          ) : null}
          <a
            href={f.telechargement}
            download={f.nom}
            className={`inline-flex min-h-11 max-w-full items-center gap-1.5 self-start rounded-lg border border-encre/10 px-2.5 text-sm font-bold text-encre-douce no-underline hover:border-prune/40 hover:text-encre ${focus}`}
          >
            <span aria-hidden="true">📎</span>
            <span className="min-w-0 truncate">{f.nom}</span>
            <span className="flex-none text-xs font-normal text-texte-discret">· {tailleLisible(f.taille)}</span>
            <span className="sr-only">, télécharger</span>
          </a>
        </div>
      ))}
    </div>
  );
}

// La durée d'une note WebM avant la lecture, comme `audio_duration_controller`
// en v1 : MediaRecorder n'écrit pas la durée dans l'en-tête (`duration` vaut
// Infinity). Chercher loin après la fin fait lire le fichier jusqu'au bout ; le
// navigateur apprend la vraie durée, et le curseur revient à 0 sans un son.
export function sonderDuree(audio: HTMLAudioElement) {
  if (Number.isFinite(audio.duration) || audio.dataset.sonde) return;
  audio.dataset.sonde = "1";
  const apres = () => {
    if (!Number.isFinite(audio.duration)) return;
    audio.removeEventListener("durationchange", apres);
    audio.currentTime = 0;
    delete audio.dataset.sonde;
  };
  audio.addEventListener("durationchange", apres);
  audio.currentTime = Number.MAX_SAFE_INTEGER;
}

export function LecteurNoteVocale({ note }: { note: NoteVocale }) {
  return (
    <audio
      controls
      preload="metadata"
      src={note.url}
      aria-label="Note vocale"
      onLoadedMetadata={(e) => sonderDuree(e.currentTarget)}
      className="mt-1 h-11 w-full max-w-xs"
    >
      L'enregistrement vocal n'est pas pris en charge par ce navigateur.
    </audio>
  );
}

// ── La visionneuse ─────────────────────────────────────────────────────────
// Les images et les PDF de la conversation, comme `shared/lightbox` : flèches,
// compteur, téléchargement ; Échap ferme, le focus reste dedans et revient au
// déclencheur. Hors des zones qui défilent (portail).
export function FournisseurVisionneuse({ fichiers, children }: { fichiers: Fichier[]; children: ReactNode }) {
  // Les flèches ne passent que par les images, comme la galerie v1 ; un PDF
  // s'ouvre seul.
  const ouvrables = useMemo(() => fichiers.filter((f) => f.genre === "image" || f.genre === "pdf"), [fichiers]);
  const images = useMemo(() => fichiers.filter((f) => f.genre === "image"), [fichiers]);
  const [ouvert, setOuvert] = useState<{ courant: Fichier; declencheur: HTMLElement } | null>(null);
  const ouvrir = useCallback<Ouvrir>(
    (id, declencheur) => {
      const f = ouvrables.find((x) => x.id === id);
      if (f) setOuvert({ courant: f, declencheur });
    },
    [ouvrables],
  );
  return (
    <VisionneuseCtx.Provider value={ouvrir}>
      {children}
      {ouvert && (
        <Visionneuse
          elements={ouvert.courant.genre === "image" ? images : [ouvert.courant]}
          courant={ouvert.courant}
          changer={(courant) => setOuvert((o) => (o ? { ...o, courant } : o))}
          fermer={() => {
            const d = ouvert.declencheur;
            setOuvert(null);
            if (d.isConnected) d.focus({ preventScroll: true });
          }}
        />
      )}
    </VisionneuseCtx.Provider>
  );
}

export function Visionneuse({ elements, courant, changer, fermer }: { elements: Fichier[]; courant: Fichier; changer: (f: Fichier) => void; fermer: () => void }) {
  const boite = useRef<HTMLDivElement>(null);
  const boutonFermer = useRef<HTMLButtonElement>(null);
  const i = elements.findIndex((f) => f.id === courant.id);
  const plusieurs = elements.length > 1 && i >= 0;
  const [annonce, setAnnonce] = useState("");
  const aller = (pas: number) => {
    if (!plusieurs) return;
    const j = (i + pas + elements.length) % elements.length;
    const f = elements[j]!;
    changer(f);
    setAnnonce(`${j + 1} sur ${elements.length} : ${f.nom}`);
  };

  useEffect(() => {
    boutonFermer.current?.focus();
    const garde = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    return () => {
      document.body.style.overflow = garde;
    };
  }, []);

  const clavier = (e: KeyboardEvent<HTMLDivElement>) => {
    if (e.key === "Escape") {
      e.preventDefault();
      e.stopPropagation();
      fermer();
    } else if (e.key === "ArrowRight" && plusieurs) {
      e.preventDefault();
      aller(1);
    } else if (e.key === "ArrowLeft" && plusieurs) {
      e.preventDefault();
      aller(-1);
    } else if (e.key === "Tab") {
      // Le focus reste piégé dans la visionneuse.
      const pris = [...(boite.current?.querySelectorAll<HTMLElement>("button, a[href], embed") ?? [])].filter((x) => !x.hasAttribute("disabled"));
      const premier = pris[0];
      const dernier = pris[pris.length - 1];
      if (e.shiftKey && document.activeElement === premier) {
        e.preventDefault();
        dernier?.focus();
      } else if (!e.shiftKey && document.activeElement === dernier) {
        e.preventDefault();
        premier?.focus();
      }
    }
  };

  const fleche = `absolute top-1/2 inline-flex h-11 w-11 -translate-y-1/2 items-center justify-center rounded-full bg-white/90 text-xl text-encre-douce shadow ring-1 ring-encre/10 hover:bg-white ${focus}`;

  return createPortal(
    <div
      className="fixed inset-0 z-[60] flex items-stretch justify-center bg-black/70 sm:items-center sm:p-4"
      onClick={(e) => {
        if (e.target === e.currentTarget) fermer();
      }}
    >
      <div
        ref={boite}
        role="dialog"
        aria-modal="true"
        aria-labelledby="visionneuse-titre"
        onKeyDown={clavier}
        className="flex w-full max-w-5xl flex-col overflow-hidden bg-white shadow-2xl sm:max-h-full sm:rounded-2xl"
      >
        <p role="status" className="sr-only">
          {annonce}
        </p>
        <div className="flex items-center gap-2 border-b border-encre/10 py-1 pl-4 pr-1">
          <h2 id="visionneuse-titre" className="m-0 min-w-0 flex-1 truncate text-sm font-bold text-encre">
            {courant.nom}
          </h2>
          {plusieurs && (
            <span className="flex-none text-xs tabular-nums text-texte-discret">
              {i + 1} / {elements.length}
            </span>
          )}
          <a href={courant.telechargement} download={courant.nom} className={`inline-flex min-h-11 flex-none items-center px-2 text-sm ${lien}`}>
            Télécharger
          </a>
          <button ref={boutonFermer} type="button" onClick={fermer} aria-label="Fermer" title="Fermer" className={`${outil} flex-none`}>
            <span aria-hidden="true">✕</span>
          </button>
        </div>
        <div className="relative flex min-h-[40vh] flex-1 items-center justify-center overflow-auto bg-fond-vide p-3 sm:min-h-[50vh]">
          {courant.genre === "pdf" ? (
            <embed src={courant.url} type="application/pdf" title={courant.nom} className="h-[75dvh] w-full" />
          ) : (
            <img src={courant.url} alt={courant.nom} className="max-h-[75dvh] w-auto max-w-full rounded-lg object-contain" />
          )}
          {plusieurs && (
            <>
              <button type="button" onClick={() => aller(-1)} aria-label="Aperçu précédent" title="Aperçu précédent" className={`${fleche} left-2`}>
                <span aria-hidden="true">‹</span>
              </button>
              <button type="button" onClick={() => aller(1)} aria-label="Aperçu suivant" title="Aperçu suivant" className={`${fleche} right-2`}>
                <span aria-hidden="true">›</span>
              </button>
            </>
          )}
        </div>
      </div>
    </div>,
    document.body,
  );
}
