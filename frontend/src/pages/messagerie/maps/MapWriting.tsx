import { useEffect, useRef, useState, type FormEvent, type ReactNode } from "react";
import type { Mentionnable } from "../../../api/messagerie";
import { MAP_FILE_MAX, MAP_VOICE_MAX, deleteMapMessage, writeMapMessage, type MapDiscussion, type MapGuest, type MapMessage, type MapPerson, type MapSide } from "../../../api/mapRooms";
import { ecrireBrouillon, lireBrouillon } from "../brouillon";
import { EditeurRiche, type EditeurHandle } from "../EditeurRiche";
import { BoutonEnvoyer, OutilsComposer, pasPret, PiecesDuComposer, useDepot, useNoteVocale, usePiecesAEnvoyer } from "../Pieces";
import { texteDe } from "../riche";
import { addressees } from "./ClientSide";
import { htmlToSigns } from "./messageSigns";
import { whyRefused } from "./refusals";

// A discussion of Terranova (`children`) and the field to answer in it, with the
// composer of the other conversations: files dropped anywhere on it join the
// message. A message takes one file over there: several leave as as many messages.
// On the client's side, the field and its button name who receives it, and what was
// just sent can be taken back: Terranova waits a minute before e-mailing it.

const TAKE_BACK_SECONDS = 10;

const newKey = () => (typeof crypto.randomUUID === "function" ? crypto.randomUUID() : `${Date.now()}-${Math.random().toString(36).slice(2, 12)}`);
const touch = () => typeof window.matchMedia === "function" && window.matchMedia("(pointer: coarse)").matches;

export const callable = (people: MapPerson[]): Mentionnable[] =>
  people.map((p) => ({ nom: p.name, inserer: p.handle, cherche: p.handle, nombre: null, etiquette: p.agent ? "Collègue IA" : null, genre: "personne" }));

type Props = {
  hubId: number | null;
  userId: number;
  map: MapDiscussion["map"];
  people: MapPerson[];
  side: MapSide;
  // Who reads on the client's side.
  guests: MapGuest[] | null;
  // The message whose thread is answered.
  root?: number | null;
  // Opened to answer: the field takes the focus.
  ready?: boolean;
  compact?: "panel" | "thread";
  onWritten: (message: MapMessage) => void;
  onTakenBack: (ids: number[]) => void;
  children: ReactNode;
};

export function MapWriting({ hubId, userId, map, people, side, guests, root = null, ready = false, compact, onWritten, onTakenBack, children }: Props) {
  const field = useRef<EditeurHandle>(null);
  const [said, setSaid] = useState("");
  const say = useRef((phrase: string) => setSaid((s) => (s === phrase ? `${phrase} ` : phrase))).current;
  const files = usePiecesAEnvoyer(hubId, say, MAP_FILE_MAX);
  const voice = useNoteVocale(hubId, say, "message", MAP_VOICE_MAX);
  const drop = useDepot(files.ajouter, map.open && map.files);

  const draft = `my-semisto:messaging-draft:${userId}:map${side === "client" ? "-client" : ""}${root ? `-thread:${root}` : `:${map.id}`}`;
  const place = { id: map.id, side };
  const to = guests ? addressees(guests) : "";
  const [initial] = useState(() => lireBrouillon(draft));
  const [html, setHtml] = useState(initial);
  const current = useRef(initial);
  const change = (value: string) => {
    current.current = value;
    setHtml(value);
    ecrireBrouillon(draft, value);
  };
  useEffect(() => {
    if (ready) field.current?.focus();
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  const [sending, setSending] = useState(false);
  const [failure, setFailure] = useState<string | null>(null);
  const waiting = pasPret(files, voice);
  // Why it cannot leave yet, once asked to, for as long as it lasts.
  const [told, setTold] = useState(false);
  useEffect(() => {
    if (!waiting) setTold(false);
  }, [waiting]);
  const nothing = !texteDe(html) && files.signedIds.length === 0 && !voice.signedId;

  // One key for each message, kept while the same words and files are sent again.
  const keys = useRef(new Map<string, string>());
  const keyOf = (content: string) => {
    const kept = keys.current.get(content) ?? newKey();
    keys.current.set(content, kept);
    return kept;
  };

  // What just left for the client, for as long as it can be taken back.
  const [sent, setSent] = useState<{ ids: number[]; html: string; to: string; left: number } | null>(null);
  useEffect(() => {
    if (!sent) return;
    const t = window.setTimeout(() => setSent((s) => (s && s.left > 1 ? { ...s, left: s.left - 1 } : null)), 1000);
    return () => window.clearTimeout(t);
  }, [sent]);
  const takeBack = async () => {
    if (!sent) return;
    const { ids, html: words } = sent;
    setSent(null);
    const gone: number[] = [];
    try {
      for (const id of [...ids].reverse()) {
        await deleteMapMessage(hubId, place, id);
        gone.push(id);
      }
      // The words come back, unless others were started meanwhile.
      if (!texteDe(current.current)) {
        field.current?.remettre(words);
        change(words);
      }
      say("Envoi annulé.");
      field.current?.focus();
    } catch (error) {
      setFailure(whyRefused(error, "L'envoi n'est pas annulé."));
    } finally {
      if (gone.length > 0) onTakenBack(gone);
    }
  };

  const send = async (e?: FormEvent) => {
    e?.preventDefault();
    if (sending) return;
    if (waiting) {
      setFailure(null);
      return setTold(true);
    }
    const typed = field.current?.html() ?? html;
    const body = htmlToSigns(typed);
    const joined = files.pieces.map((p) => ({ cle: p.cle, id: p.signedId! }));
    if (!body && joined.length === 0 && !voice.signedId) return;
    setFailure(null);
    setSending(true);
    // The first carries the words, the voice and the first file.
    const [first, ...others] = joined;
    const parts = [{ body, file: first, voice: voice.signedId ?? undefined }, ...others.map((file) => ({ body: "", file, voice: undefined }))];
    let left = 0;
    const ids: number[] = [];
    try {
      for (const [i, part] of parts.entries()) {
        const content = JSON.stringify([part.body, part.file?.id, part.voice]);
        const message = await writeMapMessage(hubId, place, { body: part.body, parent_id: root, key: keyOf(content), file: part.file?.id, voice: part.voice });
        keys.current.delete(content);
        left += 1;
        ids.push(message.id);
        if (part.file) files.retirer(part.file.cle, true);
        if (i === 0) {
          voice.vider();
          if (current.current === typed) {
            field.current?.vider();
            change("");
          }
        }
        onWritten(message);
      }
      say(to ? `Message envoyé à ${to}. Tu peux annuler pendant ${TAKE_BACK_SECONDS} secondes.` : root ? "Réponse envoyée dans le fil." : "Message envoyé.");
      field.current?.focus();
    } catch (error) {
      setFailure(whyRefused(error, left > 0 ? "La suite n'est pas partie." : root ? "Ta réponse n'est pas partie." : "Ton message n'est pas parti."));
    } finally {
      setSending(false);
      if (guests && ids.length > 0) setSent({ ids, html: typed, to, left: TAKE_BACK_SECONDS });
    }
  };

  const id = root ? `map-thread-${root}` : "map-message";
  const nobody = guests !== null && guests.length === 0;
  const help = `${touch() ? "Le bouton Envoyer envoie ton message ; Entrée passe à la ligne." : "Entrée envoie, Maj + Entrée passe à la ligne ou ajoute un élément dans une liste."} « @ » cite quelqu'un.`;
  const alert = failure ?? (told ? waiting : null);
  const margins = { panel: "", thread: "px-4 pb-3 pt-1", page: "px-4 pb-4 md:px-6" }[compact ?? "page"];
  return (
    <div {...drop.props} className={`relative flex min-h-0 min-w-0 flex-1 flex-col ${compact === "panel" ? "gap-2" : ""}`}>
      {drop.voile}
      {children}
      <p role="status" className="sr-only">
        {said}
      </p>
      {!map.open ? (
        <p className={`m-0 rounded-xl bg-tuile-ble px-4 py-3 text-courant text-encre ${{ panel: "", thread: "mx-3 mb-3", page: "mx-4 mb-4 md:mx-6" }[compact ?? "page"]}`}>
          {guests ? "Cet échange est clos : il se lit encore, on n'y écrit plus." : "Ce projet est clos : sa discussion se lit encore, on n'y écrit plus."}
        </p>
      ) : nobody ? null : (
        <form onSubmit={(e) => void send(e)} className={`flex shrink-0 scroll-mb-28 flex-col gap-1 ${margins}`}>
          {alert && (
            <p role="alert" className="m-0 text-sm font-bold text-alerte">
              {alert}
            </p>
          )}
          {sent && (
            <p className="m-0 flex min-h-11 items-center gap-2 rounded-ligne bg-client-teinte pl-3.5 pr-1.5 text-courant text-client-texte md:min-h-9">
              <span className="min-w-0 flex-1 truncate">Envoyé à {sent.to}.</span>
              <button
                type="button"
                onClick={() => void takeBack()}
                className="inline-flex min-h-11 flex-none items-center gap-1.5 rounded-full px-3 font-bold text-client-texte underline underline-offset-2 hover:bg-white/60 focus-visible:outline-2 focus-visible:outline-client md:min-h-8"
              >
                Annuler l'envoi
                <span aria-hidden="true" className="min-w-7 text-right font-normal tabular-nums no-underline">
                  {sent.left} s
                </span>
              </button>
            </p>
          )}
          <PiecesDuComposer pj={files} note={voice} />
          <EditeurRiche
            ref={field}
            id={id}
            emojis
            conversation
            lightMarks
            withClient={guests !== null}
            sansBarre={compact === "thread"}
            onFichiers={map.files ? files.ajouter : undefined}
            label={to ? (root ? `Répondre à ${to} dans le fil` : `Message à ${to}, sur ${map.name}`) : root ? "Répondre dans le fil" : `Message sur ${map.name}`}
            placeholder={to ? `${root ? "Réponds" : "Écris"} à ${to}` : root ? "Répondre…" : "Écris à l'équipe du projet…"}
            initial={initial}
            onChange={change}
            onEntree={() => void send()}
            describedBy={`${id}-help`}
            mentionnables={callable(people)}
            pied={(format) => (
              <>
                <OutilsComposer pj={files} note={voice} editeur={field} forme={guests ? null : format} short={guests !== null} sansFichiers={!map.files} />
                <BoutonEnvoyer inactif={sending || nothing || waiting !== null} envoi={sending} aide={touch() ? undefined : help} to={to || undefined} />
              </>
            )}
          />
          <p id={`${id}-help`} className="sr-only">
            {help}
          </p>
        </form>
      )}
    </div>
  );
}
