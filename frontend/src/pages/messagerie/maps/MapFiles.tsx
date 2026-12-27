import { useEffect, useRef, useState } from "react";
import { mapFileLink, useMapFile, type MapMessage, type MapRef } from "../../../api/mapRooms";
import { Icon } from "../../../ui/Icon";
import { Visionneuse } from "../Pieces";

// The voice note, the photo and the document of a message written in Terranova.
// Each file is a short-lived link, asked for one by one.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
type Where = { hubId: number | null; map: MapRef; messageId: number };

const clock = (seconds: number) => `${Math.floor(seconds / 60)}:${String(Math.floor(seconds % 60)).padStart(2, "0")}`;

// One voice at a time on the page.
let playing: HTMLAudioElement | null = null;

export function VoiceNote({ voice, author, ...where }: Where & { voice: NonNullable<MapMessage["voice"]>; author: string }) {
  // Asked for at once: on an iPhone, sound only starts right on the tap.
  const link = useMapFile(where.hubId, where.map, where.messageId, "voice");
  const audio = useRef<HTMLAudioElement>(null);
  const [on, setOn] = useState(false);
  const [at, setAt] = useState(0);
  const [failed, setFailed] = useState(false);
  const length = Math.max(1, voice.seconds);
  // Out of the page, a sound that was started would go on.
  const started = useRef<HTMLAudioElement | null>(null);
  useEffect(
    () => () => {
      started.current?.pause();
      if (playing === started.current) playing = null;
    },
    [],
  );
  // Tapped before its link arrived: it starts as soon as it can.
  const wanted = useRef(false);
  useEffect(() => {
    if (!link.data || !wanted.current) return;
    wanted.current = false;
    start.current();
  }, [link.data]);
  const start = useRef(() => {});
  start.current = () => {
    const element = audio.current;
    if (!element) {
      wanted.current = !link.isError;
      if (link.isError) void link.refetch();
      return;
    }
    if (!element.paused) return element.pause();
    if (playing && playing !== element) playing.pause();
    playing = element;
    started.current = element;
    setFailed(false);
    element.play().catch(() => setFailed(true));
  };
  return (
    <div className="mt-1.5">
      <div className="flex w-full max-w-sm items-center gap-3 rounded-ligne bg-survol-liste py-1.5 pl-1.5 pr-3">
        <button
          type="button"
          onClick={() => start.current()}
          aria-busy={!link.data && !link.isError}
          aria-label={`${on ? "Mettre en pause" : "Écouter"} la note vocale de ${author}, ${clock(length)}`}
          className={`flex h-11 w-11 flex-none items-center justify-center rounded-full bg-encre text-white md:h-9 md:w-9 ${focus}`}
        >
          <svg aria-hidden="true" viewBox="0 0 24 24" className="h-4 w-4" fill="currentColor">
            {on ? <path d="M7 5h3.5v14H7zM13.5 5H17v14h-3.5z" /> : <path d="M8 5l11 7-11 7z" />}
          </svg>
        </button>
        <span aria-hidden="true" className="flex h-8 min-w-0 flex-1">
          {voice.peaks.map((peak, i) => (
            <span key={i} className="flex min-w-0 flex-1 items-center justify-center">
              <span
                className={`w-3/5 min-w-px rounded-full ${(i + 0.5) / voice.peaks.length <= at / length ? "bg-prune" : "bg-prune/35"}`}
                style={{ height: `${Math.max(10, peak)}%` }}
              />
            </span>
          ))}
        </span>
        <span aria-hidden="true" className="w-8 flex-none text-right text-pastille tabular-nums text-texte-discret">
          {clock(on || at > 0 ? at : length)}
        </span>
      </div>
      {link.data && (
        <audio
          ref={audio}
          src={link.data}
          preload="none"
          onPlay={() => setOn(true)}
          onPause={() => setOn(false)}
          onEnded={() => setAt(0)}
          onTimeUpdate={(e) => setAt(e.currentTarget.currentTime)}
        />
      )}
      {(failed || link.isError) && <p className="m-0 mt-1 text-pastille text-texte-discret">Cette note vocale ne se charge pas pour l'instant.</p>}
    </div>
  );
}

export function Photo({ photo, mapUrl, ...where }: Where & { photo: NonNullable<MapMessage["photo"]>; mapUrl: string }) {
  const link = useMapFile(where.hubId, where.map, where.messageId, "photo");
  const [open, setOpen] = useState(false);
  const button = useRef<HTMLButtonElement>(null);
  const name = photo.caption || (photo.video ? "Vidéo" : "Photo");
  if (link.isError) return <p className="m-0 mt-1.5 text-pastille text-texte-discret">Cette photo ne se charge pas pour l'instant.</p>;
  if (!link.data) return <span className="mt-1.5 block h-48 w-64 max-w-full rounded-ligne bg-canevas" role="status" aria-label="Chargement de la photo" />;
  const picture = <img src={link.data} alt={name} loading="lazy" className="block max-h-72 w-auto max-w-full" />;
  const box = `mt-1.5 inline-block max-w-full overflow-hidden rounded-ligne border border-encre/10 ${focus}`;
  return (
    <>
      {photo.video ? (
        <a href={`${mapUrl}?message=${where.messageId}`} className={`relative ${box}`} aria-label={`Voir la vidéo « ${name} » dans Terranova`}>
          {picture}
          <span aria-hidden="true" className="absolute inset-0 m-auto flex h-12 w-12 items-center justify-center rounded-full bg-encre/80 text-white">
            <svg viewBox="0 0 24 24" className="h-5 w-5" fill="currentColor">
              <path d="M8 5l11 7-11 7z" />
            </svg>
          </span>
        </a>
      ) : (
        <button ref={button} type="button" onClick={() => setOpen(true)} aria-label={`Agrandir ${name}`} className={`cursor-zoom-in p-0 ${box}`}>
          {picture}
        </button>
      )}
      {photo.caption && <p className="m-0 mt-1 text-pastille text-texte-discret">{photo.caption}</p>}
      {open && (
        <Visionneuse
          elements={[]}
          courant={{ id: where.messageId, nom: name, type: "image/jpeg", taille: 0, genre: "image", url: link.data, telechargement: link.data }}
          changer={() => {}}
          fermer={() => {
            setOpen(false);
            button.current?.focus({ preventScroll: true });
          }}
        />
      )}
    </>
  );
}

const weight = (bytes: number) =>
  bytes < 1_000_000 ? `${Math.max(1, Math.round(bytes / 1000))} Ko` : `${(bytes / 1_000_000).toLocaleString("fr-BE", { maximumFractionDigits: 1 })} Mo`;

export function DocumentLink({ document, ...where }: Where & { document: NonNullable<MapMessage["document"]> }) {
  const [state, setState] = useState<"idle" | "busy" | "failed">("idle");
  const download = () => {
    if (state === "busy") return;
    setState("busy");
    mapFileLink(where.hubId, where.map, where.messageId, "document")
      .then((url) => {
        window.location.assign(url);
        setState("idle");
      })
      .catch(() => setState("failed"));
  };
  return (
    <div className="mt-1.5">
      <button
        type="button"
        onClick={download}
        aria-disabled={state === "busy"}
        className={`inline-flex min-h-11 max-w-full items-center gap-2 rounded-ligne border border-encre/12 bg-white px-3 text-left text-courant font-bold text-encre hover:border-prune/40 ${focus}`}
      >
        <span aria-hidden="true" className="flex-none text-texte-discret">
          <Icon name="telecharger" size={15} />
        </span>
        <span className="min-w-0 truncate">{document.title}</span>
        {document.byte_size ? <span className="flex-none text-pastille font-normal text-texte-discret">{weight(document.byte_size)}</span> : null}
        <span className="sr-only">, télécharger</span>
      </button>
      {state === "failed" && (
        <p role="alert" className="m-0 mt-1 text-pastille text-alerte">
          Le document n'a pas pu être ouvert. Réessaie.
        </p>
      )}
    </div>
  );
}
