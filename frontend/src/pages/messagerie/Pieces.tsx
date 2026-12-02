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
import type { EditeurHandle } from "./EditeurRiche";

// Les pièces jointes et les notes vocales de la Messagerie, comme le composer
// v1 (`_composer_fil`, `chat_drop`, `attachment_preview`, `voice_recorder`,
// `emoji_picker`) et le rendu d'un message (`shared/chat_file`,
// `shared/voice_note`, `shared/lightbox`) :
// - avant l'envoi, chaque fichier part tout de suite par l'envoi direct, avec
//   sa barre de progression ; on peut l'annuler, ou le retirer une fois prêt ;
// - la note vocale s'enregistre (MediaRecorder), se réécoute, se retire ;
// - à l'affichage, les images s'ouvrent dans une visionneuse, le reste se lit
//   ou se télécharge.

const focus = "focus-visible:outline-2 focus-visible:outline-brand-600";
const outil = `inline-flex h-11 min-w-11 items-center justify-center gap-1 rounded-lg px-2 text-[15px] text-loam-700 hover:bg-loam-900/5 ${focus}`;
const lien = `font-bold text-brand-700 underline ${focus}`;
// Au plus autant de fichiers par message (la borne du serveur, `FICHIERS_MAX`).
export const FICHIERS_MAX = 20;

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
const motifDeRefus = (e: unknown) =>
  e instanceof ApiError && e.code === "too_large" ? "Trop lourd : 100 Mo au plus." : "L'envoi a échoué. Retire-le et réessaie.";

export function usePiecesAEnvoyer(hubId: number | null, dire: (phrase: string) => void) {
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
      const nouvelles = pris.map((f) => ({ f, cle: nouvelleCle() }));
      setPieces((ps) => [
        ...ps,
        ...nouvelles.map(({ f, cle }) => ({
          cle,
          nom: f.name,
          taille: f.size,
          progres: 0,
          etat: f.size > TAILLE_MAX ? ("erreur" as const) : ("envoi" as const),
          signedId: null,
          erreur: f.size > TAILLE_MAX ? "Trop lourd : 100 Mo au plus." : null,
          apercu: apercuDe(f),
        })),
      ]);
      dire(pris.length > 1 ? `${pris.length} fichiers ajoutés au message.` : `${pris[0]!.name} ajouté au message.`);
      for (const { f, cle } of nouvelles) {
        if (f.size > TAILLE_MAX) continue;
        const controle = new AbortController();
        controles.current.set(cle, controle);
        envoyerFichier(f, { hubId, signal: controle.signal, progres: (x) => maj(cle, { progres: x }) })
          .then((signedId) => maj(cle, { etat: "pret", signedId, progres: 1 }))
          .catch((e) => {
            if (controle.signal.aborted) return;
            maj(cle, { etat: "erreur", erreur: motifDeRefus(e) });
            dire(`${f.name} : ${motifDeRefus(e)}`);
          })
          .finally(() => controles.current.delete(cle));
      }
    },
    [hubId, dire],
  );

  const retirer = useCallback((cle: string) => {
    controles.current.get(cle)?.abort();
    controles.current.delete(cle);
    setPieces((ps) => {
      liberer(ps.find((p) => p.cle === cle)?.apercu ?? null);
      return ps.filter((p) => p.cle !== cle);
    });
  }, []);

  const vider = useCallback(() => {
    setPieces((ps) => {
      ps.forEach((p) => liberer(p.apercu));
      return [];
    });
  }, []);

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
    enCours: pieces.some((p) => p.etat === "envoi"),
    enErreur: pieces.some((p) => p.etat === "erreur"),
    signedIds: pieces.filter((p) => p.etat === "pret").map((p) => p.signedId!),
  };
}
export type Pieces = ReturnType<typeof usePiecesAEnvoyer>;

// ── La note vocale ─────────────────────────────────────────────────────────
type EtatNote = "repos" | "enregistre" | "envoi" | "prete" | "erreur";

export function useNoteVocale(hubId: number | null, dire: (phrase: string) => void) {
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
      setMessage("Accès au micro refusé.");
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
    setUrl(typeof URL.createObjectURL === "function" ? URL.createObjectURL(blob) : null);
    setEtat("envoi");
    controle.current = new AbortController();
    try {
      setSignedId(await envoyerFichier(fichier, { hubId, signal: controle.current.signal }));
      setEtat("prete");
      dire("Note vocale prête à partir.");
    } catch (e) {
      if (controle.current?.signal.aborted) return;
      setEtat("erreur");
      setMessage(motifDeRefus(e));
    }
  };

  const arreter = () => {
    if (enregistreur.current && enregistreur.current.state !== "inactive") enregistreur.current.stop();
    couper();
  };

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
    setEtat("repos");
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

  return { etat, secondes, url, signedId: etat === "prete" ? signedId : null, message, demarrer, arreter, annuler, retirer, vider };
}
export type Note = ReturnType<typeof useNoteVocale>;

const duree = (s: number) => `${Math.floor(s / 60)}:${String(s % 60).padStart(2, "0")}`;

// Ce qui attend dans le message : les fichiers (barre de progression, annuler
// ou retirer) et la note vocale (le chrono, puis la réécoute).
export function PiecesDuComposer({ pj, note }: { pj: Pieces; note: Note }) {
  if (pj.pieces.length === 0 && note.etat === "repos" && !note.message) return null;
  return (
    <div className="flex flex-col gap-2">
      {pj.pieces.length > 0 && (
        <ul aria-label="Fichiers joints" className="m-0 flex list-none flex-wrap gap-2 p-0">
          {pj.pieces.map((p) => (
            <li key={p.cle} data-piece={p.nom} className="flex w-full max-w-xs min-w-0 items-center gap-2 rounded-lg border border-loam-900/15 bg-white py-1 pl-2 sm:w-64">
              {p.apercu ? (
                <img src={p.apercu} alt="" className="h-9 w-9 flex-none rounded object-cover" />
              ) : (
                <span aria-hidden="true" className="flex h-9 w-9 flex-none items-center justify-center rounded bg-loam-100 text-loam-600">
                  📎
                </span>
              )}
              <span className="min-w-0 flex-1">
                <span className="block truncate text-sm font-bold text-loam-800">{p.nom}</span>
                {p.etat === "envoi" ? (
                  <span
                    role="progressbar"
                    aria-label={`Envoi de ${p.nom}`}
                    aria-valuemin={0}
                    aria-valuemax={100}
                    aria-valuenow={Math.round(p.progres * 100)}
                    className="mt-1 block h-1.5 overflow-hidden rounded-full bg-loam-100"
                  >
                    <span className="block h-full bg-brand-600 transition-[width]" style={{ width: `${Math.round(p.progres * 100)}%` }} />
                  </span>
                ) : p.etat === "erreur" ? (
                  <span className="block text-xs font-bold text-humus-700">{p.erreur}</span>
                ) : (
                  <span className="block text-xs text-loam-600">{tailleLisible(p.taille)}</span>
                )}
              </span>
              <button
                type="button"
                onClick={() => pj.retirer(p.cle)}
                aria-label={p.etat === "envoi" ? `Annuler l'envoi de ${p.nom}` : `Retirer ${p.nom}`}
                title={p.etat === "envoi" ? "Annuler l'envoi" : "Retirer ce fichier"}
                className={`${outil} flex-none text-loam-600`}
              >
                <span aria-hidden="true">✕</span>
              </button>
            </li>
          ))}
        </ul>
      )}
      {note.etat === "enregistre" && (
        <p className="m-0 flex flex-wrap items-center gap-2 text-sm">
          <span className="font-bold text-humus-700" aria-live="off">
            <span aria-hidden="true">● </span>
            {duree(note.secondes)}
          </span>
          <button type="button" onClick={note.arreter} className={`${outil} font-bold text-brand-700`}>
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
          {note.etat === "envoi" && <span className="text-sm text-loam-600">Envoi de la note…</span>}
          <button type="button" onClick={note.retirer} className={`${outil} underline`}>
            Retirer la note vocale
          </button>
        </div>
      )}
      {note.message && (
        <p role="alert" className="m-0 text-sm font-bold text-humus-700">
          {note.message}
        </p>
      )}
    </div>
  );
}

// ── Les outils du composer : Joindre, note vocale, emoji ───────────────────
export function OutilsComposer({ pj, note, editeur }: { pj: Pieces; note: Note; editeur: RefObject<EditeurHandle | null> }) {
  const champ = useRef<HTMLInputElement>(null);
  return (
    <div className="flex items-center gap-1">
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
      <button type="button" onClick={() => champ.current?.click()} aria-label="Joindre un fichier" title="Joindre un fichier" className={outil}>
        <span aria-hidden="true">📎</span>
      </button>
      {note.etat === "repos" && (
        <button type="button" onClick={() => void note.demarrer()} aria-label="Enregistrer une note vocale" title="Enregistrer une note vocale" className={outil}>
          <span aria-hidden="true">🎙</span>
        </button>
      )}
      <ChoixEmoji editeur={editeur} />
    </div>
  );
}

// La palette courte de la v1 (`shared/_emoji_picker`) : la frappe rapide, les
// claviers système offrent le reste.
export const EMOJIS = ["👍", "👏", "🙌", "🎉", "🚀", "🔥", "✅", "❤️", "😀", "😅", "😉", "😍", "🤔", "😮", "😢", "😴", "🙏", "💪", "👀", "🤝", "🌱", "🌳", "🍎", "🐝", "☀️", "🌧️", "⏰", "📅", "📌", "📎", "✏️", "❓"];
// Huit colonnes dans la bulle, six dans la feuille : chaque case garde ses 44 px à 320.
const COLONNES = 8;
const COLONNES_FEUILLE = 6;
const PETIT_ECRAN = "(max-width: 639px)";
const petitEcran = () => typeof window.matchMedia === "function" && window.matchMedia(PETIT_ECRAN).matches;

function ChoixEmoji({ editeur }: { editeur: RefObject<EditeurHandle | null> }) {
  const [ouvert, setOuvert] = useState(false);
  const [feuille, setFeuille] = useState(false);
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
    grille.current?.querySelector<HTMLElement>("button")?.focus({ preventScroll: true });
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
  const clavier = (e: KeyboardEvent<HTMLDivElement>) => {
    const items = [...(grille.current?.querySelectorAll<HTMLElement>("button") ?? [])];
    const i = items.indexOf(document.activeElement as HTMLElement);
    const aller = (j: number) => items[(j + items.length) % items.length]?.focus();
    if (e.key === "Escape") {
      e.preventDefault();
      e.stopPropagation();
      fermer();
    } else if (e.key === "ArrowRight") (e.preventDefault(), aller(i + 1));
    else if (e.key === "ArrowLeft") (e.preventDefault(), aller(i - 1));
    else if (e.key === "ArrowDown") (e.preventDefault(), aller(i + colonnes));
    else if (e.key === "ArrowUp") (e.preventDefault(), aller(i - colonnes));
    else if (e.key === "Tab") setOuvert(false);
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
        <span aria-hidden="true">☺</span>
      </button>
      {ouvert &&
        createPortal(
          <>
            {feuille && <div aria-hidden="true" className="fixed inset-0 z-40 bg-loam-900/30" onClick={() => setOuvert(false)} />}
            <div
              ref={grille}
              role="dialog"
              aria-label="Choisir un emoji"
              onKeyDown={clavier}
              className={`z-50 grid gap-0.5 border border-loam-200 bg-white p-1 shadow-lg ${feuille ? "fixed inset-x-0 bottom-0 rounded-t-2xl pb-[max(0.5rem,env(safe-area-inset-bottom))]" : "w-[24rem] max-w-[calc(100vw-1rem)] rounded-xl"}`}
              style={{ ...(feuille ? {} : place), gridTemplateColumns: `repeat(${colonnes}, minmax(2.75rem, 1fr))` }}
            >
              {EMOJIS.map((e) => (
                <button key={e} type="button" onClick={() => choisir(e)} aria-label={e} className={`h-11 min-w-11 rounded-lg text-xl hover:bg-loam-100 ${focus}`}>
                  {e}
                </button>
              ))}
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
      <div aria-hidden="true" className="pointer-events-none absolute inset-0 z-20 flex flex-col items-center justify-center gap-1 rounded-2xl border-2 border-dashed border-brand-400 bg-brand-50/90 p-4 text-center">
        <p className="m-0 text-lg font-black text-brand-800">Lâche tes fichiers ici</p>
        <p className="m-0 text-sm text-loam-700">Ils attendent dans le message, et partent quand tu l'envoies.</p>
      </div>
    ) : null,
  };
}

// ── L'affichage dans un message ────────────────────────────────────────────
type Ouvrir = (id: number, declencheur: HTMLElement) => void;
const VisionneuseCtx = createContext<Ouvrir | null>(null);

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
                  className={`flex min-h-11 min-w-11 cursor-zoom-in items-center justify-center overflow-hidden rounded-lg border border-loam-200 ${focus}`}
                >
                  <img src={f.url} alt={f.nom} loading="lazy" className="block max-h-64 w-auto max-w-full" />
                </button>
              ) : (
                <a href={f.url} target="_blank" rel="noopener" className={`flex min-h-11 min-w-11 items-center justify-center overflow-hidden rounded-lg border border-loam-200 ${focus}`}>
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
              className={`flex min-h-11 w-full max-w-sm items-center gap-3 rounded-lg border border-loam-200 bg-white px-3 py-2 text-left hover:border-brand-300 ${focus}`}
            >
              <span aria-hidden="true" className="flex h-9 w-9 flex-none items-center justify-center rounded-md bg-humus-700 text-xs font-bold text-white">
                PDF
              </span>
              <span className="min-w-0">
                <span className="block truncate text-sm font-bold text-loam-800">{f.nom}</span>
                <span className="block text-xs text-loam-600">PDF · {tailleLisible(f.taille)}</span>
              </span>
            </button>
          ) : f.genre === "video" ? (
            <video controls preload="metadata" src={f.url} aria-label={f.nom} className="max-h-72 w-full max-w-md rounded-lg bg-loam-900" />
          ) : f.genre === "audio" ? (
            <audio controls preload="metadata" src={f.url} aria-label={f.nom} className="h-11 w-full max-w-xs" />
          ) : null}
          <a
            href={f.telechargement}
            download={f.nom}
            className={`inline-flex min-h-11 max-w-full items-center gap-1.5 self-start rounded-lg border border-loam-200 px-2.5 text-sm font-bold text-loam-700 no-underline hover:border-brand-300 hover:text-brand-700 ${focus}`}
          >
            <span aria-hidden="true">📎</span>
            <span className="min-w-0 truncate">{f.nom}</span>
            <span className="flex-none text-xs font-normal text-loam-600">· {tailleLisible(f.taille)}</span>
            <span className="sr-only">, télécharger</span>
          </a>
        </div>
      ))}
    </div>
  );
}

export function LecteurNoteVocale({ note }: { note: NoteVocale }) {
  return (
    <audio controls preload="metadata" src={note.url} aria-label="Note vocale" className="mt-1 h-11 w-full max-w-xs">
      L'enregistrement vocal n'est pas pris en charge par ce navigateur.
    </audio>
  );
}

// ── La visionneuse ─────────────────────────────────────────────────────────
// Les images et les PDF de la conversation, comme `shared/lightbox` : flèches,
// compteur, téléchargement ; Échap ferme, le focus reste dedans et revient au
// déclencheur. Hors des zones qui défilent (portail).
export function FournisseurVisionneuse({ fichiers, children }: { fichiers: Fichier[]; children: ReactNode }) {
  const elements = useMemo(() => fichiers.filter((f) => f.genre === "image" || f.genre === "pdf"), [fichiers]);
  const [ouvert, setOuvert] = useState<{ courant: Fichier; declencheur: HTMLElement } | null>(null);
  const ouvrir = useCallback<Ouvrir>(
    (id, declencheur) => {
      const f = elements.find((x) => x.id === id);
      if (f) setOuvert({ courant: f, declencheur });
    },
    [elements],
  );
  return (
    <VisionneuseCtx.Provider value={ouvrir}>
      {children}
      {ouvert && (
        <Visionneuse
          elements={elements}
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

function Visionneuse({ elements, courant, changer, fermer }: { elements: Fichier[]; courant: Fichier; changer: (f: Fichier) => void; fermer: () => void }) {
  const boite = useRef<HTMLDivElement>(null);
  const boutonFermer = useRef<HTMLButtonElement>(null);
  const i = elements.findIndex((f) => f.id === courant.id);
  const plusieurs = elements.length > 1 && i >= 0;
  const aller = (pas: number) => plusieurs && changer(elements[(i + pas + elements.length) % elements.length]!);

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

  const fleche = `absolute top-1/2 inline-flex h-11 w-11 -translate-y-1/2 items-center justify-center rounded-full bg-white/90 text-xl text-loam-700 shadow ring-1 ring-loam-200 hover:bg-white ${focus}`;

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
        <div className="flex items-center gap-2 border-b border-loam-200 py-1 pl-4 pr-1">
          <h2 id="visionneuse-titre" className="m-0 min-w-0 flex-1 truncate text-sm font-bold text-loam-800">
            {courant.nom}
          </h2>
          {plusieurs && (
            <span className="flex-none text-xs tabular-nums text-loam-600">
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
        <div className="relative flex min-h-[40vh] flex-1 items-center justify-center overflow-auto bg-loam-50 p-3 sm:min-h-[50vh]">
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
