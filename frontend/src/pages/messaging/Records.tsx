import { useKeyboardHeight } from "../../lib/keyboard";
import { isEmptyRecording, watchMicrophone } from "./microphone";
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
import { sendFile, readableSize, MAX_SIZE } from "../../api/directUpload";
import type { FileItem, VoiceNote } from "../../api/messaging";
import type { EditorHandle, ComposerShape } from "./RichEditor";
import { EmojisGrid } from "./EmojiGrid";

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
const toolClass = `inline-flex h-11 min-w-11 items-center justify-center gap-1 rounded-lg px-2 text-[15px] text-encre-douce hover:bg-survol-liste md:h-8 md:min-w-8 md:px-1.5 ${focus}`;
const linkClass = `font-bold text-prune underline ${focus}`;
// Au plus autant de fichiers par message (la borne du serveur, `MAX_FILES`).
export const MAX_FILES = 20;
// Et autant d'octets, tous fichiers compris (`TOTAL_MAX`), et pour une note
// vocale (`NOTE_MAX`) : les bornes du serveur, dites avant tout envoi.
export const TOTAL_MAX = 200 * 1024 * 1024;
export const NOTE_MAX = 25 * 1024 * 1024;

// ── Les fichiers à envoyer ─────────────────────────────────────────────────
export type RecordToSend = {
  key: string;
  name: string;
  size: number;
  progress: number;
  state: "envoi" | "pret" | "erreur";
  signedId: string | null;
  error: string | null;
  preview: string | null;
};

let counter = 0;
const newKey = () => `piece-${Date.now()}-${++counter}`;
const previewOf = (f: File) => (f.type.startsWith("image/") && typeof URL.createObjectURL === "function" ? URL.createObjectURL(f) : null);
const release = (url: string | null) => {
  if (url && typeof URL.revokeObjectURL === "function") URL.revokeObjectURL(url);
};
const tooHeavy = (max: number) => `Trop lourd : ${Math.round(max / 1024 / 1024)} Mo au plus.`;
const refusalReason = (e: unknown, max: number) =>
  e instanceof ApiError && e.code === "too_large" ? tooHeavy(max) : "L'envoi a échoué. Retire-le et réessaie.";

export function useRecordsToSend(hubId: number | null, say: (sentence: string) => void, maxSize = MAX_SIZE) {
  const [records, setRecords] = useState<RecordToSend[]>([]);
  const checks = useRef(new Map<string, AbortController>());
  const current = useRef(records);
  current.current = records;
  const update = (key: string, patch: Partial<RecordToSend>) => setRecords((ps) => ps.map((p) => (p.key === key ? { ...p, ...patch } : p)));

  const add = useCallback(
    (files: File[]) => {
      const place = MAX_FILES - current.current.length;
      if (files.length > place) say(`${MAX_FILES} fichiers au plus par message : ${files.length - Math.max(0, place)} n'ont pas été ajoutés.`);
      const taken = files.slice(0, Math.max(0, place));
      if (taken.length === 0) return;
      // Le total du message : ce qui attend déjà (hors refusés), puis chaque
      // nouveau fichier ; celui qui ferait passer la borne est refusé.
      let total = current.current.filter((p) => p.state !== "erreur").reduce((n, p) => n + p.size, 0);
      const news = taken.map((f) => {
        const refusal = f.size > maxSize ? tooHeavy(maxSize) : total + f.size > TOTAL_MAX ? "Le message dépasserait 200 Mo." : null;
        if (!refusal) total += f.size;
        return { f, key: newKey(), refusal: refusal };
      });
      setRecords((ps) => [
        ...ps,
        ...news.map(({ f, key, refusal }) => ({
          key: key,
          name: f.name,
          size: f.size,
          progress: 0,
          state: refusal ? ("erreur" as const) : ("envoi" as const),
          signedId: null,
          error: refusal,
          preview: previewOf(f),
        })),
      ]);
      say(taken.length > 1 ? `${taken.length} fichiers ajoutés au message.` : `${taken[0]!.name} ajouté au message.`);
      for (const { f, key, refusal } of news) {
        if (refusal) continue;
        const check = new AbortController();
        checks.current.set(key, check);
        sendFile(f, { hubId, signal: check.signal, progress: (x) => update(key, { progress: x }) })
          .then((signedId) => update(key, { state: "pret", signedId, progress: 1 }))
          .catch((e) => {
            if (check.signal.aborted) return;
            update(key, { state: "erreur", error: refusalReason(e, maxSize) });
            say(`${f.name} : ${refusalReason(e, maxSize)}`);
          })
          .finally(() => checks.current.delete(key));
      }
    },
    [hubId, say, maxSize],
  );

  // `parti`: it left with a message, nothing to say about it.
  const remove = useCallback((key: string, parti = false) => {
    const p = current.current.find((x) => x.key === key);
    if (p && !parti) say(p.state === "envoi" ? `Envoi de ${p.name} annulé.` : `${p.name} retiré du message.`);
    checks.current.get(key)?.abort();
    checks.current.delete(key);
    setRecords((ps) => {
      release(ps.find((p) => p.key === key)?.preview ?? null);
      return ps.filter((p) => p.key !== key);
    });
  }, [say]);

  const empty = useCallback(() => {
    setRecords((ps) => {
      ps.forEach((p) => release(p.preview));
      return [];
    });
  }, []);

  // Quand plus rien n'est en cours, et que quelque chose attend : on le dit.
  const inProgress = records.some((p) => p.state === "envoi");
  const wasInProgress = useRef(false);
  useEffect(() => {
    if (wasInProgress.current && !inProgress && current.current.some((p) => p.state === "pret")) say("Fichiers prêts à partir.");
    wasInProgress.current = inProgress;
  }, [inProgress, say]);

  // Où rendre le focus quand le dernier fichier est retiré.
  const attach = useRef<HTMLButtonElement>(null);

  useEffect(
    () => () => {
      checks.current.forEach((c) => c.abort());
      current.current.forEach((p) => release(p.preview));
    },
    [],
  );

  return {
    records: records,
    add: add,
    remove: remove,
    empty,
    attach,
    inProgress,
    inError: records.some((p) => p.state === "erreur"),
    signedIds: records.filter((p) => p.state === "pret").map((p) => p.signedId!),
  };
}
export type Records = ReturnType<typeof useRecordsToSend>;

// ── La note vocale ─────────────────────────────────────────────────────────
type NoteState = "repos" | "enregistre" | "envoi" | "prete" | "erreur";

export function useVoiceNote(hubId: number | null, say: (sentence: string) => void, de: "message" | "commentaire" | "document" = "message", maxSeconds = Infinity) {
  const [state, setState] = useState<NoteState>("repos");
  const [seconds, setSeconds] = useState(0);
  const [url, setUrl] = useState<string | null>(null);
  const [signedId, setSignedId] = useState<string | null>(null);
  const [message, setMessage] = useState<string | null>(null);
  const recorder = useRef<MediaRecorder | null>(null);
  const flow = useRef<MediaStream | null>(null);
  const chunks = useRef<Blob[]>([]);
  const cancelled = useRef(false);
  const timer = useRef<number | null>(null);
  const check = useRef<AbortController | null>(null);
  // Le micro ne donne rien depuis le début de l'enregistrement.
  const [mute, setMute] = useState(false);
  const unwatch = useRef<(() => void) | null>(null);
  // L'enregistrement dont l'envoi a échoué : « Réessayer » le renvoie tel quel.
  const [toResend, setToResend] = useState<File | null>(null);
  // Le navigateur sait-il enregistrer ? Sinon le 🎙 ne s'affiche pas.
  const possible = typeof window !== "undefined" && typeof window.MediaRecorder !== "undefined" && Boolean(navigator.mediaDevices?.getUserMedia);
  // Les boutons qui reçoivent le focus à chaque étape (le précédent disparaît).
  const microphone = useRef<HTMLButtonElement>(null);
  const stopButton = useRef<HTMLButtonElement>(null);
  const removeButton = useRef<HTMLButtonElement>(null);
  const previous = useRef<NoteState>("repos");
  useEffect(() => {
    const before = previous.current;
    previous.current = state;
    if (before === state) return;
    // On ne reprend le focus que s'il s'est perdu avec le bouton qui l'avait
    // (après l'envoi du message, il reste dans l'éditeur).
    const lost = !document.activeElement || document.activeElement === document.body;
    if (!lost) return;
    const target = state === "enregistre" ? stopButton : state === "repos" ? microphone : removeButton;
    target.current?.focus({ preventScroll: true });
  }, [state]);

  const cut = () => {
    if (timer.current) window.clearInterval(timer.current);
    timer.current = null;
    unwatch.current?.();
    unwatch.current = null;
    setMute(false);
    flow.current?.getTracks().forEach((t) => t.stop());
    flow.current = null;
    delete document.body.dataset.voiceRecording;
  };

  const start = async () => {
    setMessage(null);
    if (!navigator.mediaDevices?.getUserMedia || typeof window.MediaRecorder === "undefined") {
      setMessage("L'enregistrement vocal n'est pas pris en charge par ce navigateur.");
      return;
    }
    try {
      flow.current = await navigator.mediaDevices.getUserMedia({ audio: true });
    } catch {
      setMessage("Accès au micro refusé. Autorise-le dans les réglages de ton navigateur.");
      return;
    }
    chunks.current = [];
    cancelled.current = false;
    const rec = new MediaRecorder(flow.current);
    recorder.current = rec;
    rec.addEventListener("dataavailable", (e) => {
      if (e.data && e.data.size) chunks.current.push(e.data);
    });
    rec.addEventListener("stop", () => {
      // Un micro débranché arrête l'enregistreur tout seul : le chrono s'arrête aussi.
      cut();
      void finish(rec.mimeType);
    });
    rec.start();
    setSeconds(0);
    setState("enregistre");
    document.body.dataset.voiceRecording = "true";
    timer.current = window.setInterval(() => setSeconds((s) => s + 1), 1000);
    unwatch.current = watchMicrophone(flow.current, setMute);
    say("Enregistrement en cours.");
  };

  // Le format de la v1 : ce que donne MediaRecorder (webm/opus, ou mp4 sur Safari).
  const finish = async (mime: string) => {
    if (cancelled.current) {
      cancelled.current = false;
      chunks.current = [];
      setState("repos");
      return;
    }
    const type = mime || "audio/webm";
    const blob = new Blob(chunks.current, { type });
    // Une note sans un son ne part pas : personne ne pourrait la lire.
    const nothing = await isEmptyRecording(blob);
    if (cancelled.current) return;
    if (nothing) {
      chunks.current = [];
      setState("repos");
      setMessage("L'enregistrement est vide ou trop court. Vérifie le micro choisi dans ton navigateur, puis recommence.");
      return;
    }
    const ext = type.includes("ogg") ? "ogg" : type.includes("mp4") ? "m4a" : "webm";
    const file = new File([blob], `voice-note.${ext}`, { type });
    if (blob.size > NOTE_MAX) {
      setState("erreur");
      setMessage("Note trop longue : 25 Mo au plus. Retire-la et enregistre plus court.");
      return;
    }
    setUrl(typeof URL.createObjectURL === "function" ? URL.createObjectURL(blob) : null);
    await send(file);
  };

  const send = async (file: File) => {
    setToResend(null);
    setMessage(null);
    setState("envoi");
    const c = new AbortController();
    check.current = c;
    try {
      const id = await sendFile(file, { hubId, signal: c.signal });
      if (c.signal.aborted) return;
      setSignedId(id);
      setState("prete");
      say("Note vocale prête à partir.");
    } catch {
      if (c.signal.aborted) return;
      setToResend(file);
      setState("erreur");
      setMessage("L'envoi de la note a échoué. Ton enregistrement est gardé tant que tu restes sur cette page.");
    }
  };

  const stop = () => {
    if (recorder.current && recorder.current.state !== "inactive") recorder.current.stop();
    cut();
  };

  // The longest note this conversation takes: the recording stops there, and is kept.
  useEffect(() => {
    if (state !== "enregistre" || seconds < maxSeconds) return;
    stop();
    say(`Enregistrement arrêté : ${Math.round(maxSeconds / 60)} minutes au plus.`);
  }, [state, seconds, maxSeconds]); // eslint-disable-line react-hooks/exhaustive-deps

  // Annuler PENDANT l'enregistrement : on arrête, et on ne garde rien (#870).
  const cancel = () => {
    cancelled.current = true;
    stop();
    setState("repos");
    say("Enregistrement annulé.");
  };

  const remove = () => {
    check.current?.abort();
    release(url);
    setUrl(null);
    setSignedId(null);
    setMessage(null);
    setToResend(null);
    setState("repos");
    say(`Note vocale retirée du ${de}.`);
  };

  const empty = () => {
    release(url);
    setUrl(null);
    setSignedId(null);
    setState("repos");
  };

  useEffect(
    () => () => {
      cancelled.current = true;
      if (recorder.current && recorder.current.state !== "inactive") recorder.current.stop();
      cut();
      check.current?.abort();
    },
    [],
  );

  return {
    state: state,
    seconds,
    mute,
    url,
    signedId: state === "prete" ? signedId : null,
    message,
    possible,
    refs: { microphone, stop: stopButton, remove: removeButton },
    start,
    stop,
    cancel,
    remove: remove,
    retry: toResend ? () => void send(toResend) : null,
    empty,
  };
}
export type Note = ReturnType<typeof useVoiceNote>;

// Ce qui empêche le message de partir, dit en clair (rien ne se perd en silence).
export function notReady(pj: Records, note: Note): string | null {
  if (note.state === "enregistre") return "Arrête d'abord l'enregistrement.";
  const rate = pj.records.find((p) => p.state === "erreur");
  if (rate) return `${rate.name} n'est pas parti. Retire-le ou réessaie.`;
  if (note.state === "erreur") return "La note vocale n'est pas partie. Retire-la ou réessaie.";
  if (pj.inProgress) return "Attends la fin de l'envoi des fichiers.";
  if (note.state === "envoi") return "Attends la fin de l'envoi de la note vocale.";
  return null;
}

const duration = (s: number) => `${Math.floor(s / 60)}:${String(s % 60).padStart(2, "0")}`;

// L'état de la note vocale du composer : l'enregistrement en cours (arrêter,
// annuler), la note à réécouter ou à retirer, et ce qui l'a fait échouer.
export function ComposerNote({ note }: { note: Note }) {
  return (
    <>
      {note.state === "enregistre" && (
        <p className="m-0 flex flex-wrap items-center gap-2 text-sm">
          <span className="font-bold text-ton-attention" aria-live="off">
            <span aria-hidden="true">● </span>
            {duration(note.seconds)}
          </span>
          <button ref={note.refs.stop} type="button" onClick={note.stop} className={`${toolClass} font-bold text-prune`}>
            Arrêter l'enregistrement
          </button>
          <button type="button" onClick={note.cancel} className={`${toolClass} underline`}>
            Annuler
          </button>
        </p>
      )}
      {note.state === "enregistre" && note.mute && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          Ton micro ne capte aucun son. Vérifie le micro choisi dans ton navigateur.
        </p>
      )}
      {(note.state === "envoi" || note.state === "prete" || note.state === "erreur") && (
        <div className="flex flex-wrap items-center gap-2">
          {note.url && <audio controls src={note.url} aria-label="Ta note vocale" className="h-11 w-full max-w-xs" />}
          {note.state === "envoi" && <span className="text-sm text-texte-discret">Envoi de la note…</span>}
          {note.retry && (
            <button type="button" onClick={note.retry} className={`${toolClass} font-bold text-prune underline`}>
              Réessayer
            </button>
          )}
          <button ref={note.refs.remove} type="button" onClick={note.remove} className={`${toolClass} underline`}>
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
export function pendingNote(note: Note): string | null {
  if (note.state === "enregistre") return "Arrête d'abord l'enregistrement.";
  if (note.state === "erreur") return "La note vocale n'est pas partie. Retire-la ou réessaie.";
  if (note.state === "envoi") return "Attends la fin de l'envoi de la note vocale.";
  return null;
}

// Ce qui attend dans le message : les fichiers (barre de progression, annuler
// ou retirer) et la note vocale (le chrono, puis la réécoute).
export function ComposerRecords({ pj, note }: { pj: Records; note: Note }) {
  const list = useRef<HTMLUListElement>(null);
  // Après un retrait, le focus va au ✕ du fichier suivant, sinon du précédent,
  // sinon à « Joindre un fichier » : jamais sur le corps de la page.
  const toFocus = useRef<string | null>(null);
  useEffect(() => {
    const key = toFocus.current;
    if (key === null) return;
    toFocus.current = null;
    const button = key ? list.current?.querySelector<HTMLElement>(`[data-cle="${key}"] button`) : null;
    (button ?? pj.attach.current)?.focus({ preventScroll: true });
  }, [pj.records, pj.attach]);
  const remove = (i: number) => {
    const neighbourRecord = pj.records[i + 1] ?? pj.records[i - 1];
    toFocus.current = neighbourRecord?.key ?? "";
    pj.remove(pj.records[i]!.key);
  };
  if (pj.records.length === 0 && note.state === "repos" && !note.message) return null;
  return (
    <div className="flex flex-col gap-2">
      {pj.records.length > 0 && (
        <ul ref={list} aria-label="Fichiers joints" className="m-0 flex list-none flex-wrap gap-2 p-0">
          {pj.records.map((p, i) => (
            <li key={p.key} data-piece={p.name} data-cle={p.key} className="flex w-full max-w-xs min-w-0 items-center gap-2 rounded-lg border border-encre/14 bg-white py-1 pl-2 sm:w-64">
              {p.preview ? (
                <img src={p.preview} alt="" className="h-9 w-9 flex-none rounded object-cover" />
              ) : (
                <span aria-hidden="true" className="flex h-9 w-9 flex-none items-center justify-center rounded bg-encre/7 text-encre-douce">
                  📎
                </span>
              )}
              <span className="min-w-0 flex-1">
                <span className="block truncate text-sm font-bold text-encre">{p.name}</span>
                {p.state === "envoi" ? (
                  <span
                    role="progressbar"
                    aria-label={`Envoi de ${p.name}`}
                    aria-valuemin={0}
                    aria-valuemax={100}
                    aria-valuenow={Math.round(p.progress * 100)}
                    className="mt-1 block h-1.5 overflow-hidden rounded-full bg-tuile-lavande"
                  >
                    <span className="block h-full bg-encre transition-[width]" style={{ width: `${Math.round(p.progress * 100)}%` }} />
                  </span>
                ) : p.state === "erreur" ? (
                  <span className="block text-xs font-bold text-alerte">{p.error}</span>
                ) : (
                  <span className="block text-xs text-texte-discret">{readableSize(p.size)}</span>
                )}
              </span>
              <button
                type="button"
                onClick={() => remove(i)}
                aria-label={p.state === "envoi" ? `Annuler l'envoi de ${p.name}` : `Retirer ${p.name}`}
                title={p.state === "envoi" ? "Annuler l'envoi" : "Retirer ce fichier"}
                className={`${toolClass} flex-none text-texte-discret`}
              >
                <span aria-hidden="true">✕</span>
              </button>
            </li>
          ))}
        </ul>
      )}
      <ComposerNote note={note} />
    </div>
  );
}

// ── Les outils du composer : Joindre, mise en forme, emoji, mention, micro ─
function Line({ children }: { children: ReactNode }) {
  return (
    <svg viewBox="0 0 24 24" className="h-5 w-5" fill="none" stroke="currentColor" strokeWidth={2} strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      {children}
    </svg>
  );
}

export function ComposerTools({
  pj,
  note,
  editor,
  shape = null,
  withoutFiles = false,
  short = false,
}: {
  pj: Records;
  note: Note;
  editor: RefObject<EditorHandle | null>;
  shape?: ComposerShape | null;
  // No file from this person here: no paperclip.
  withoutFiles?: boolean;
  // Files and voice only: beside a wide send button.
  short?: boolean;
}) {
  const field = useRef<HTMLInputElement>(null);
  return (
    <div className="flex min-w-0 flex-none items-center gap-0.5">
      <input
        ref={field}
        type="file"
        multiple
        hidden
        tabIndex={-1}
        aria-hidden="true"
        onChange={(e) => {
          pj.add([...(e.target.files ?? [])]);
          e.target.value = "";
        }}
      />
      {!withoutFiles && (
        <button ref={pj.attach} type="button" onClick={() => field.current?.click()} aria-label="Joindre un fichier" title="Joindre un fichier" className={toolClass}>
          <Line>
            <path d="m21.44 11.05-9.19 9.19a6 6 0 0 1-8.49-8.49l8.57-8.57A4 4 0 1 1 18 8.84l-8.59 8.57a2 2 0 0 1-2.83-2.83l8.49-8.48" />
          </Line>
        </button>
      )}
      {shape && (
        <button
          type="button"
          aria-label="Mise en forme"
          title="Mise en forme"
          aria-pressed={shape.open}
          aria-expanded={shape.open}
          aria-controls={shape.open ? shape.barId : undefined}
          onMouseDown={(e) => e.preventDefault()}
          onClick={shape.toggle}
          className={`${toolClass} font-bold tracking-tight aria-pressed:bg-tuile-lavande aria-pressed:text-encre`}
        >
          <span aria-hidden="true">Aa</span>
        </button>
      )}
      {!short && <EmojiChoice editor={editor} />}
      {!short && <button
        type="button"
        aria-label="Citer quelqu'un"
        title="Citer quelqu'un"
        onMouseDown={(e) => e.preventDefault()}
        onClick={() => editor.current?.citer()}
        className={`${toolClass} text-base font-bold`}
      >
        <span aria-hidden="true">@</span>
      </button>}
      {note.possible && note.state === "repos" && (
        <button ref={note.refs.microphone} type="button" onClick={() => void note.start()} aria-label="Enregistrer une note vocale" title="Enregistrer une note vocale" className={toolClass}>
          <Line>
            <path d="M12 2a3 3 0 0 0-3 3v7a3 3 0 0 0 6 0V5a3 3 0 0 0-3-3Z" />
            <path d="M19 10v2a7 7 0 0 1-14 0v-2" />
            <path d="M12 19v3" />
          </Line>
        </button>
      )}
    </div>
  );
}

// Send control: a paper-plane icon. The accessible name stays « Envoyer ».
// `aide`: the keyboard help, shown in the send button's tooltip (the field
// keeps it as its accessible description). `to`: someone outside the team
// receives it, so the button names them.
export function SendButton({ inactive, sending, help, to }: { inactive: boolean; sending: boolean; help?: string; to?: string }) {
  if (to)
    return (
      <button
        type="submit"
        title={help}
        aria-disabled={inactive || undefined}
        className={`ml-auto inline-flex h-11 min-w-0 items-center justify-center gap-2 rounded-[10px] bg-client px-4 text-courant font-bold text-white hover:bg-client-texte aria-disabled:opacity-55 aria-disabled:hover:bg-client md:h-9 ${focus}`}
      >
        <Line>
          <path d="m22 2-7 20-4-9-9-4Z" />
          <path d="M22 2 11 13" />
        </Line>
        <span className="min-w-0 truncate">{sending ? "Envoi…" : `Envoyer à ${to}`}</span>
      </button>
    );
  return (
    <button
      type="submit"
      aria-label={sending ? "Envoi…" : "Envoyer"}
      title={sending ? "Envoi…" : help ? `Envoyer\n${help}` : "Envoyer"}
      aria-disabled={inactive || undefined}
      className={`ml-1 inline-flex h-11 w-11 shrink-0 items-center justify-center rounded-lg bg-tuile-lavande md:h-8 md:w-8 text-prune hover:bg-prune hover:text-white aria-disabled:bg-transparent aria-disabled:text-texte-discret aria-disabled:hover:bg-transparent aria-disabled:hover:text-texte-discret ${focus}`}
    >
      {sending ? (
        <span aria-hidden="true" className="text-sm font-bold">
          …
        </span>
      ) : (
        <Line>
          <path d="m22 2-7 20-4-9-9-4Z" />
          <path d="M22 2 11 13" />
        </Line>
      )}
    </button>
  );
}

// La palette courte de la v1 (`shared/_emoji_picker`) : la frappe rapide. Le
// reste se cherche par son nom dans le même sélecteur (`EmojisGrid`), ou se
// tape « :nom: » dans le message.
export const EMOJIS = ["👍", "👏", "🙌", "🎉", "🚀", "🔥", "✅", "❤️", "😀", "😅", "😉", "😍", "🤔", "😮", "😢", "😴", "🙏", "💪", "👀", "🤝", "🌱", "🌳", "🍎", "🐝", "☀️", "🌧️", "⏰", "📅", "📌", "📎", "✏️", "❓"];
// Huit colonnes dans la bulle, six dans la feuille : chaque case garde ses 44 px à 320.
const COLUMNS = 8;
const SHEET_COLUMNS = 6;
const SMALL_SCREEN = "(max-width: 639px)";
const smallScreen = () => typeof window.matchMedia === "function" && window.matchMedia(SMALL_SCREEN).matches;

function EmojiChoice({ editor }: { editor: RefObject<EditorHandle | null> }) {
  const [isOpen, setOpen] = useState(false);
  const [sheet, setSheet] = useState(false);
  const keyboard = useKeyboardHeight();
  const columns = sheet ? SHEET_COLUMNS : COLUMNS;
  const [place, setPlace] = useState<CSSProperties>({ visibility: "hidden" });
  const button = useRef<HTMLButtonElement>(null);
  const grid = useRef<HTMLDivElement>(null);

  useLayoutEffect(() => {
    if (!isOpen || sheet) return;
    const align = () => {
      const b = button.current?.getBoundingClientRect();
      const h = grid.current?.offsetHeight ?? 0;
      const l = grid.current?.offsetWidth ?? 0;
      if (!b) return;
      const margin = 8;
      const top = b.top - h - 4 >= margin ? b.top - h - 4 : Math.min(b.bottom + 4, window.innerHeight - h - margin);
      const left = Math.min(Math.max(margin, b.left), window.innerWidth - l - margin);
      setPlace({ position: "fixed", top, left });
    };
    align();
    window.addEventListener("resize", align);
    return () => window.removeEventListener("resize", align);
  }, [isOpen, sheet]);

  useEffect(() => {
    if (!isOpen) return;
    const outside = (e: PointerEvent) => {
      if (!grid.current?.contains(e.target as Node) && !button.current?.contains(e.target as Node)) setOpen(false);
    };
    document.addEventListener("pointerdown", outside);
    return () => document.removeEventListener("pointerdown", outside);
  }, [isOpen, place]);

  const close = () => {
    setOpen(false);
    button.current?.focus();
  };
  const choose = (e: string) => {
    setOpen(false);
    editor.current?.insert(e);
  };
  return (
    <>
      <button
        ref={button}
        type="button"
        aria-label="Emoji"
        title="Emoji"
        aria-haspopup="dialog"
        aria-expanded={isOpen}
        onClick={() => {
          setSheet(smallScreen());
          setPlace({ visibility: "hidden" });
          setOpen((o) => !o);
        }}
        className={toolClass}
      >
        <Line>
          <circle cx="12" cy="12" r="10" />
          <path d="M8 14s1.5 2 4 2 4-2 4-2" />
          <path d="M9 9h.01" />
          <path d="M15 9h.01" />
        </Line>
      </button>
      {isOpen &&
        createPortal(
          <>
            {sheet && <div aria-hidden="true" className="fixed inset-0 z-40 bg-encre/30" onClick={() => setOpen(false)} />}
            <div
              ref={grid}
              role="dialog"
              aria-label="Choisir un emoji"
              onKeyDown={(e) => {
                // Échap et Tab referment aussi depuis le cadre lui-même.
                if (e.key === "Escape" || e.key === "Tab") {
                  e.preventDefault();
                  e.stopPropagation();
                  close();
                }
              }}
              className={`z-50 border border-encre/10 bg-white p-1 shadow-lg ${sheet ? "fixed inset-x-0 bottom-0 rounded-t-2xl pb-[max(0.5rem,env(safe-area-inset-bottom))]" : "w-[24rem] max-w-[calc(100vw-1rem)] rounded-xl"}`}
              style={sheet ? { bottom: keyboard } : place}
            >
              <EmojisGrid withoutKeyboard={sheet} palette={EMOJIS} columns={columns} onChoose={choose} onClose={close} />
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
const fromFiles = (e: DragEvent) => [...(e.dataTransfer?.types ?? [])].includes("Files");

export function useUpload(add: (f: File[]) => void, active: boolean) {
  const [hover, setHover] = useState(false);
  const depth = useRef(0);
  if (!active) return { props: {}, veil: null };
  return {
    props: {
      onDragEnterCapture: (e: DragEvent) => {
        if (!fromFiles(e)) return;
        e.preventDefault();
        depth.current += 1;
        setHover(true);
      },
      onDragOverCapture: (e: DragEvent) => {
        if (!fromFiles(e)) return;
        e.preventDefault();
        e.dataTransfer.dropEffect = "copy";
      },
      onDragLeaveCapture: (e: DragEvent) => {
        if (!fromFiles(e)) return;
        depth.current = Math.max(0, depth.current - 1);
        if (depth.current === 0) setHover(false);
      },
      onDropCapture: (e: DragEvent) => {
        if (!fromFiles(e)) return;
        e.preventDefault();
        e.stopPropagation();
        depth.current = 0;
        setHover(false);
        const files = [...(e.dataTransfer.files ?? [])];
        if (files.length > 0) add(files);
      },
    },
    veil: hover ? (
      <div aria-hidden="true" className="pointer-events-none absolute inset-0 z-20 flex flex-col items-center justify-center gap-1 rounded-2xl border-2 border-dashed border-prune/50 bg-tuile-lavande/90 p-4 text-center">
        <p className="m-0 text-lg font-black text-encre">Lâche tes fichiers ici</p>
        <p className="m-0 text-sm text-encre-douce">Ils attendent dans le message, et partent quand tu l'envoies.</p>
      </div>
    ) : null,
  };
}

// ── L'affichage dans un message ────────────────────────────────────────────
type Open = (id: number, trigger: HTMLElement) => void;
const ViewerCtx = createContext<Open | null>(null);

// Ouvre la visionneuse du fournisseur le plus proche (nul hors d'un fournisseur) : les écrans qui
// montrent des fichiers hors d'un message (« Tout » > Fichiers) y branchent leur déclencheur.
export const useOpenViewer = () => useContext(ViewerCtx);

export function MessageFiles({ files }: { files: FileItem[] }) {
  const open = useContext(ViewerCtx);
  if (files.length === 0) return null;
  const images = files.filter((f) => f.kind === "image");
  const other = files.filter((f) => f.kind !== "image");
  return (
    <div className="mt-2 flex flex-col gap-2">
      {images.length > 0 && (
        <ul aria-label="Images" className="m-0 flex list-none flex-wrap gap-2 p-0">
          {images.map((f) => (
            <li key={f.id}>
              {open ? (
                <button
                  type="button"
                  data-file={f.id}
                  onClick={(e) => open(f.id, e.currentTarget)}
                  aria-label={`Agrandir ${f.name}`}
                  className={`flex min-h-11 min-w-11 cursor-zoom-in items-center justify-center overflow-hidden rounded-lg border border-encre/10 ${focus}`}
                >
                  <img src={f.url} alt={f.name} loading="lazy" className="block max-h-64 w-auto max-w-full" />
                </button>
              ) : (
                <a href={f.url} target="_blank" rel="noopener" className={`flex min-h-11 min-w-11 items-center justify-center overflow-hidden rounded-lg border border-encre/10 ${focus}`}>
                  <img src={f.url} alt={f.name} loading="lazy" className="block max-h-64 w-auto max-w-full" />
                </a>
              )}
            </li>
          ))}
        </ul>
      )}
      {other.map((f) => (
        <div key={f.id} className="flex max-w-full flex-col gap-1">
          {f.kind === "pdf" && open ? (
            <button
              type="button"
              data-file={f.id}
              onClick={(e) => open(f.id, e.currentTarget)}
              aria-label={`Aperçu rapide de ${f.name}`}
              className={`flex min-h-11 w-full max-w-sm items-center gap-3 rounded-lg border border-filet-champ bg-white px-3 py-2 text-left hover:border-prune/40 ${focus}`}
            >
              <span aria-hidden="true" className="flex h-9 w-9 flex-none items-center justify-center rounded-md bg-encre-douce text-xs font-bold text-white">
                PDF
              </span>
              <span className="min-w-0">
                <span className="block truncate text-sm font-bold text-encre">{f.name}</span>
                <span className="block text-xs text-texte-discret">PDF · {readableSize(f.size)}</span>
              </span>
            </button>
          ) : f.kind === "video" ? (
            <video controls preload="metadata" src={f.url} aria-label={f.name} className="max-h-72 w-full max-w-md rounded-lg bg-encre" />
          ) : f.kind === "audio" ? (
            <audio controls preload="metadata" src={f.url} aria-label={f.name} className="h-11 w-full max-w-xs" />
          ) : null}
          <a
            href={f.download}
            download={f.name}
            className={`inline-flex min-h-11 max-w-full items-center gap-1.5 self-start rounded-lg border border-encre/10 px-2.5 text-sm font-bold text-encre-douce no-underline hover:border-prune/40 hover:text-encre ${focus}`}
          >
            <span aria-hidden="true">📎</span>
            <span className="min-w-0 truncate">{f.name}</span>
            <span className="flex-none text-xs font-normal text-texte-discret">· {readableSize(f.size)}</span>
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
export function sonderDuration(audio: HTMLAudioElement) {
  if (Number.isFinite(audio.duration) || audio.dataset.probe) return;
  audio.dataset.probe = "1";
  const after = () => {
    if (!Number.isFinite(audio.duration)) return;
    audio.removeEventListener("durationchange", after);
    audio.currentTime = 0;
    delete audio.dataset.probe;
  };
  audio.addEventListener("durationchange", after);
  audio.currentTime = Number.MAX_SAFE_INTEGER;
}

// L'en-tête d'un fichier WebM sans aucun son pèse 110 octets.
const EMPTY_NOTE = 200;

export function VoiceNoteReader({ note }: { note: VoiceNote }) {
  const [failed, setFailed] = useState(false);
  if (failed) {
    return (
      <p className="m-0 mt-1 text-sm text-texte-discret">
        {note.size < EMPTY_NOTE ? (
          "Cette note vocale est vide : aucun son n'a été enregistré."
        ) : (
          <>
            Cette note vocale ne se lit pas ici.{" "}
            <a href={note.url} download className={`inline-flex min-h-11 items-center rounded font-bold text-prune underline ${focus}`}>
              Télécharger la note
            </a>
          </>
        )}
      </p>
    );
  }
  return (
    <audio
      controls
      preload="metadata"
      src={note.url}
      aria-label="Note vocale"
      onError={() => setFailed(true)}
      onLoadedMetadata={(e) => sonderDuration(e.currentTarget)}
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
export function ViewerSupplier({ files, children }: { files: FileItem[]; children: ReactNode }) {
  // Les flèches ne passent que par les images, comme la galerie v1 ; un PDF
  // s'ouvre seul.
  const working = useMemo(() => files.filter((f) => f.kind === "image" || f.kind === "pdf"), [files]);
  const images = useMemo(() => files.filter((f) => f.kind === "image"), [files]);
  const [isOpen, setOpen] = useState<{ current: FileItem; trigger: HTMLElement } | null>(null);
  const open = useCallback<Open>(
    (id, trigger) => {
      const f = working.find((x) => x.id === id);
      if (f) setOpen({ current: f, trigger });
    },
    [working],
  );
  return (
    <ViewerCtx.Provider value={open}>
      {children}
      {isOpen && (
        <Viewer
          elements={isOpen.current.kind === "image" ? images : [isOpen.current]}
          current={isOpen.current}
          change={(current) => setOpen((o) => (o ? { ...o, current: current } : o))}
          close={() => {
            const d = isOpen.trigger;
            setOpen(null);
            if (d.isConnected) d.focus({ preventScroll: true });
          }}
        />
      )}
    </ViewerCtx.Provider>
  );
}

export function Viewer({ elements, current, change, close }: { elements: FileItem[]; current: FileItem; change: (f: FileItem) => void; close: () => void }) {
  const box = useRef<HTMLDivElement>(null);
  const closeButton = useRef<HTMLButtonElement>(null);
  const i = elements.findIndex((f) => f.id === current.id);
  const several = elements.length > 1 && i >= 0;
  const [announcement, setAnnouncement] = useState("");
  const go = (not: number) => {
    if (!several) return;
    const j = (i + not + elements.length) % elements.length;
    const f = elements[j]!;
    change(f);
    setAnnouncement(`${j + 1} sur ${elements.length} : ${f.name}`);
  };

  useEffect(() => {
    closeButton.current?.focus();
    const guard = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    return () => {
      document.body.style.overflow = guard;
    };
  }, []);

  const keyboard = (e: KeyboardEvent<HTMLDivElement>) => {
    if (e.key === "Escape") {
      e.preventDefault();
      e.stopPropagation();
      close();
    } else if (e.key === "ArrowRight" && several) {
      e.preventDefault();
      go(1);
    } else if (e.key === "ArrowLeft" && several) {
      e.preventDefault();
      go(-1);
    } else if (e.key === "Tab") {
      // Le focus reste piégé dans la visionneuse.
      const taken = [...(box.current?.querySelectorAll<HTMLElement>("button, a[href], embed") ?? [])].filter((x) => !x.hasAttribute("disabled"));
      const first = taken[0];
      const last = taken[taken.length - 1];
      if (e.shiftKey && document.activeElement === first) {
        e.preventDefault();
        last?.focus();
      } else if (!e.shiftKey && document.activeElement === last) {
        e.preventDefault();
        first?.focus();
      }
    }
  };

  const arrow = `absolute top-1/2 inline-flex h-11 w-11 -translate-y-1/2 items-center justify-center rounded-full bg-white/90 text-xl text-encre-douce shadow ring-1 ring-encre/10 hover:bg-white ${focus}`;

  return createPortal(
    <div
      className="fixed inset-0 z-[60] flex items-stretch justify-center bg-black/70 sm:items-center sm:p-4"
      onClick={(e) => {
        if (e.target === e.currentTarget) close();
      }}
    >
      <div
        ref={box}
        role="dialog"
        aria-modal="true"
        aria-labelledby="visionneuse-titre"
        onKeyDown={keyboard}
        className="flex w-full max-w-5xl flex-col overflow-hidden bg-white shadow-2xl sm:max-h-full sm:rounded-2xl"
      >
        <p role="status" className="sr-only">
          {announcement}
        </p>
        <div className="flex items-center gap-2 border-b border-encre/10 py-1 pl-4 pr-1">
          <h2 id="visionneuse-titre" className="m-0 min-w-0 flex-1 truncate text-sm font-bold text-encre">
            {current.name}
          </h2>
          {several && (
            <span className="flex-none text-xs tabular-nums text-texte-discret">
              {i + 1} / {elements.length}
            </span>
          )}
          <a href={current.download} download={current.name} className={`inline-flex min-h-11 flex-none items-center px-2 text-sm ${linkClass}`}>
            Télécharger
          </a>
          <button ref={closeButton} type="button" onClick={close} aria-label="Fermer" title="Fermer" className={`${toolClass} flex-none`}>
            <span aria-hidden="true">✕</span>
          </button>
        </div>
        <div className="relative flex min-h-[40vh] flex-1 items-center justify-center overflow-auto bg-fond-vide p-3 sm:min-h-[50vh]">
          {current.kind === "pdf" ? (
            <embed src={current.url} type="application/pdf" title={current.name} className="h-[75dvh] w-full" />
          ) : (
            <img src={current.url} alt={current.name} className="max-h-[75dvh] w-auto max-w-full rounded-lg object-contain" />
          )}
          {several && (
            <>
              <button type="button" onClick={() => go(-1)} aria-label="Aperçu précédent" title="Aperçu précédent" className={`${arrow} left-2`}>
                <span aria-hidden="true">‹</span>
              </button>
              <button type="button" onClick={() => go(1)} aria-label="Aperçu suivant" title="Aperçu suivant" className={`${arrow} right-2`}>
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
