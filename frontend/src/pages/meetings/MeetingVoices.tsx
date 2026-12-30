import { useMemo, useRef, useState, type FormEvent } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useAddVoiceContact, useAttributeVoice, useMeeting, useVoiceAttribution, type VoiceAttribution, type VoiceSpeaker } from "../../api/meetings";
import { SearchableList, type Option } from "../../ui/SearchableList";
import { button as buttonClass, focus } from "../academy/AcademyLayout";
import { Breadcrumb, LoadState, refusal, useFeedback, type Feedback } from "./Common";

// « Attribuer les voix », after the v1 `transcripts#voices`: a page, not a
// modal, because naming the voices of a meeting of an hour and a half is a work
// session where one reads several places of the transcript and LISTENS. On the
// left the voices, each with several telling lines (spread over the meeting,
// the longest of each slice, whole) that can be played; on the right the whole
// transcript, which is renamed under the eyes at every choice. Nothing to
// validate at the end: each choice leaves at once, one voice at a time. The
// people offered are the hub humans who carry the event (those who attended
// first) and the outside people already met; anyone else without an account is
// added by name under the list and receives the voice in the same gesture.

const linkClass = `inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`;
const fieldClass = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 aria-[invalid=true]:border-alerte ${focus}`;
const listenClass = `inline-flex min-h-11 items-center rounded-full border border-encre/14 bg-white px-3 text-sm font-bold text-encre-douce ${focus}`;

const plural = (n: number, one: string, other: string) => `${n} ${n > 1 ? other : one}`;

// « 83 » seconds read « 1:23 », and « 1:02:03 » past the hour.
export function timestamp(seconds: number): string {
  const total = Math.max(0, Math.floor(seconds));
  const h = Math.floor(total / 3600);
  const m = Math.floor((total % 3600) / 60);
  const s = String(total % 60).padStart(2, "0");
  return h > 0 ? `${h}:${String(m).padStart(2, "0")}:${s}` : `${m}:${s}`;
}

export function counter(assigned: number, total: number): string {
  return `${assigned} voix sur ${total} ${assigned > 1 ? "attribuées" : "attribuée"}`;
}

const designation = (v: VoiceSpeaker) => (v.user_id ? `user:${v.user_id}` : v.contact_id ? `contact:${v.contact_id}` : "");

export function MeetingVoices() {
  const { id } = useParams();
  const meeting = useMeeting(id);
  const query = useVoiceAttribution(id);
  const title = meeting.data?.title ?? "Réunion";
  return (
    <div className="flex max-w-[1200px] flex-col gap-6 pb-10">
      <Breadcrumb
        steps={[
          { label: "Agenda", to: "/agenda" },
          { label: "Types de réunions", to: "/meetings" },
          { label: title, to: `/meetings/${id}` },
        ]}
        current="Attribuer les voix"
      />
      <LoadState query={query} what="Ce transcript">
        {/* Nommer une voix écrit au projet : sans le droit d'écrire, la page se lit et s'écoute seulement. */}
        {query.data && id && !meeting.isPending && <Voices id={id} data={query.data} canWrite={meeting.data?.can_write === true} />}
      </LoadState>
    </div>
  );
}

function Voices({ id, data, canWrite }: { id: string; data: VoiceAttribution; canWrite: boolean }) {
  const { speakers, lines, audio_attached: audio } = data.transcript;
  const { feedback, regions } = useFeedback();
  const assign = useAttributeVoice(id);
  const [choice, setChoice] = useState<Record<number, string>>(() => Object.fromEntries(speakers.map((v) => [v.id, designation(v)])));
  const [states, setStates] = useState<Record<number, string>>({});
  // People created here join the list without reloading it.
  const [added, setAdded] = useState<Option[]>([]);
  const reader = useRef<HTMLAudioElement>(null);

  const base = useMemo<Option[]>(() => {
    const present = data.people.filter((p) => p.attended).map((p) => ({ valeur: p.value, libelle: `${p.label} (présent·e)` }));
    const guests = data.people.filter((p) => !p.attended).map((p) => ({ valeur: p.value, libelle: p.label }));
    const contacts = data.contacts.map((c) => ({ valeur: c.value, libelle: `${c.label} (sans compte)` }));
    return [...present, ...guests, ...contacts];
  }, [data.people, data.contacts]);
  const options = (v: VoiceSpeaker): Option[] => {
    const all = [...base, ...added.filter((a) => !base.some((b) => b.valeur === a.valeur))];
    // A voice already named by someone the list does not offer keeps its name.
    const current = designation(v);
    if (current && !all.some((o) => o.valeur === current)) all.push({ valeur: current, libelle: v.display_name });
    return [{ valeur: "", libelle: "Choisir un participant…" }, ...all];
  };
  const name = (v: VoiceSpeaker) => {
    const c = choice[v.id] ?? "";
    if (!c) return v.voice_label;
    return options(v).find((o) => o.valeur === c)?.libelle.replace(/ \((présent·e|sans compte)\)$/, "") ?? v.display_name;
  };
  const nameOf = new Map(speakers.map((v) => [v.label, name(v)]));
  const assigned = speakers.filter((v) => (choice[v.id] ?? "") !== "").length;
  const recognized = speakers.filter((v) => v.recognized).length;

  const say = (voice: number, text: string) => setStates((e) => ({ ...e, [voice]: text }));
  const choose = (v: VoiceSpeaker, value: string) => {
    const before = choice[v.id] ?? "";
    setChoice((c) => ({ ...c, [v.id]: value }));
    say(v.id, "enregistrement…");
    feedback.clear();
    assign.mutate(
      { speakerId: v.id, designation: value || null },
      {
        onSuccess: () => {
          say(v.id, "enregistré");
          feedback.announce(value ? `Voix attribuée à ${chosenName(v, value)}.` : "Voix détachée.");
        },
        onError: (e) => {
          setChoice((c) => ({ ...c, [v.id]: before }));
          say(v.id, "");
          feedback.fail(e);
        },
      },
    );
  };
  const chosenName = (v: VoiceSpeaker, value: string) => options(v).find((o) => o.valeur === value)?.libelle.replace(/ \((présent·e|sans compte)\)$/, "") ?? "cette personne";

  const play = (start: number) => {
    const a = reader.current;
    if (!a) return;
    a.currentTime = start;
    void a.play().catch(() => undefined);
  };

  return (
    <>
      {regions}
      <header className="flex flex-wrap items-start gap-x-4 gap-y-2">
        <div className="min-w-0 flex-1 basis-full sm:basis-0">
          <h1 tabIndex={-1} className="m-0 text-[clamp(1.5rem,4vw,2rem)] font-extrabold leading-tight text-encre">
            Attribuer les voix
          </h1>
          <p className="m-0 mt-1 text-sm text-texte-discret" data-testid="voices-intro">
            {speakers.length > 1 ? `Le serveur a détecté ${speakers.length} voix : attribue chacune à la personne qui parle.` : "Le serveur a détecté 1 voix : attribue-la à la personne qui parle."}
            {recognized > 0 && ` ${plural(recognized, "voix a été reconnue", "voix ont été reconnues")} d'après de précédentes réunions : vérifie-la${recognized > 1 ? "-les" : ""}.`}
          </p>
          <p className="m-0 mt-1 text-xs text-texte-discret">Chaque attribution confirmée améliore la reconnaissance des prochaines réunions.</p>
        </div>
        <div className="flex flex-none items-center gap-3">
          <span role="status" className="rounded-full border border-encre/10 px-3 py-1 text-sm font-bold text-encre-douce" data-testid="voices-counter">
            {counter(assigned, speakers.length)}
          </span>
          <Link to={`/meetings/${id}`} className={linkClass}>
            Retour à la réunion
          </Link>
        </div>
      </header>

      {audio ? (
        <div className="sticky top-0 z-10 rounded-xl border border-encre/10 bg-white/95 px-3.5 py-3 shadow-sm backdrop-blur" data-testid="voices-player">
          <div className="flex flex-wrap items-center gap-3">
            <audio ref={reader} controls preload="metadata" src={`/api/v1/recordings/${id}/transcript/audio`} aria-label="L'enregistrement de la réunion" className="w-full min-w-0 flex-1 sm:w-auto" />
            <span className="text-xs text-texte-discret">Chaque réplique se réécoute d'un clic : repositionne-toi autant que nécessaire.</span>
          </div>
        </div>
      ) : (
        <p className="m-0 rounded-xl border border-encre/10 bg-fond-vide px-3.5 py-3 text-sm text-encre-douce" data-testid="voices-no-audio">
          Ce transcript a été déposé sans enregistrement : il n'y a rien à écouter, seulement à lire.
        </p>
      )}

      {speakers.length === 0 ? (
        <p className="m-0 text-sm text-texte-discret" data-testid="voices-empty">
          Ce transcript n'a aucune voix à attribuer.
        </p>
      ) : (
        <div className="grid items-start gap-6 lg:grid-cols-[minmax(0,26rem)_minmax(0,1fr)]">
          <section aria-labelledby="voices-heading" className="flex flex-col gap-3">
            <h2 id="voices-heading" className="m-0 text-sm font-bold uppercase tracking-wide text-texte-discret">
              Les voix détectées
            </h2>
            {data.people.length === 0 && (
              <p className="m-0 text-sm text-encre-douce" data-testid="voices-no-people">
                Personne n'est encore participant ni présent à cette réunion : ajoute des participants pour les choisir ici, ou ajoute une personne sans compte sous la liste.
              </p>
            )}
            {speakers.map((v) => (
              <Voice
                key={v.id}
                v={v}
                id={id}
                options={options(v)}
                valeur={choice[v.id] ?? ""}
                etat={states[v.id] ?? ""}
                excerpts={data.excerpts[String(v.id)] ?? []}
                heard={audio}
                canWrite={canWrite}
                currentName={name(v)}
                onChoose={(value) => choose(v, value)}
                onPlay={play}
                onAdded={(value, label) => {
                  setAdded((a) => [...a, { valeur: value, libelle: `${label} (sans compte)` }]);
                  setChoice((c) => ({ ...c, [v.id]: value }));
                  say(v.id, "enregistré");
                }}
                feedback={feedback}
              />
            ))}
          </section>

          <section aria-labelledby="lines-heading" className="flex flex-col gap-3">
            <h2 id="lines-heading" className="m-0 text-sm font-bold uppercase tracking-wide text-texte-discret">
              Le transcript · {plural(lines.length, "réplique", "répliques")}
            </h2>
            <ol
              className={`m-0 flex max-h-[70vh] list-none flex-col gap-3 overflow-y-auto rounded-xl border border-encre/10 px-3.5 py-3 ${focus}`}
              tabIndex={0}
              aria-label="Les répliques"
              data-testid="voices-lines"
            >
              {lines.map((l, i) => (
                <li key={i}>
                  <div className="flex flex-wrap items-center gap-2">
                    <span className="text-sm font-bold text-encre" data-testid="voices-line-speaker">
                      {nameOf.get(l.speaker) ?? l.speaker_name}
                    </span>
                    {audio && l.start != null && <Listen debut={l.start} onPlay={play} />}
                  </div>
                  <p className="m-0 mt-0.5 break-words text-sm leading-relaxed text-encre">{l.text}</p>
                </li>
              ))}
            </ol>
          </section>
        </div>
      )}
    </>
  );
}

function Listen({ debut: start, onPlay }: { debut: number; onPlay: (start: number) => void }) {
  return (
    <button type="button" onClick={() => onPlay(start)} className={listenClass}>
      <span aria-hidden="true">▶&nbsp;</span>
      {timestamp(start)}
      <span className="sr-only">. Écouter cette réplique, à {timestamp(start)}</span>
    </button>
  );
}

type VoiceProps = {
  v: VoiceSpeaker;
  id: string;
  options: Option[];
  valeur: string;
  etat: string;
  excerpts: { text: string; start: number | null; rank: number }[];
  heard: boolean;
  canWrite: boolean;
  currentName: string;
  onChoose: (value: string) => void;
  onPlay: (start: number) => void;
  onAdded: (value: string, label: string) => void;
  feedback: Feedback;
};

function Voice({ v, id, options, valeur: value, etat: state, excerpts, heard, canWrite, currentName, onChoose, onPlay, onAdded, feedback }: VoiceProps) {
  return (
    <article className="flex flex-col gap-2 rounded-xl border border-encre/10 px-3.5 py-3" data-testid="voices-row" data-voice-label={v.label}>
      <div className="flex flex-wrap items-center gap-2">
        <h3 className="m-0 text-sm font-bold text-encre">{v.voice_label}</h3>
        {v.recognized && <span className="inline-flex items-center rounded-full bg-tuile-pousse px-2 py-0.5 text-xs font-bold text-ton-succes">reconnue</span>}
        <span className="ml-auto text-xs text-texte-discret" role="status" data-testid="voices-state">
          {state}
        </span>
      </div>
      {canWrite ? (
        <>
          <SearchableList etiquette={`Personne qui parle : ${v.voice_label}`} visibleLabel="text-xs font-bold text-encre-douce" options={options} valeur={value} onChoose={onChoose} testId="voices-select" />
          <PersonAddition v={v} id={id} onAdded={onAdded} feedback={feedback} />
        </>
      ) : (
        <p className="m-0 text-sm text-encre" data-testid="voices-readonly">
          <span className="font-bold">Personne qui parle :</span> {value ? currentName : "pas encore attribuée"}
        </p>
      )}
      {excerpts.length > 0 && (
        <ol className="m-0 flex list-none flex-col gap-2 p-0" aria-label={`Répliques de ${v.voice_label}`} data-testid="voices-excerpts">
          {excerpts.map((x) => (
            <li key={x.rank} className="rounded-lg bg-fond-vide px-3 py-2">
              {heard && x.start != null && <Listen debut={x.start} onPlay={onPlay} />}
              <p className="m-0 mt-1 break-words text-sm leading-relaxed text-encre">{x.text}</p>
            </li>
          ))}
        </ol>
      )}
    </article>
  );
}

// Someone with no account: named here, found among the hub's contacts or
// created there, and given the voice in the same gesture. Two labelled fields,
// each the whole width of the card.
function PersonAddition({ v, id, onAdded, feedback }: { v: VoiceSpeaker; id: string; onAdded: (value: string, label: string) => void; feedback: Feedback }) {
  const add = useAddVoiceContact(id);
  const nameRef = useRef<HTMLInputElement>(null);
  const [enteredName, setName] = useState("");
  const [email, setEmail] = useState("");
  // L'erreur se rattache au champ qui la cause : le nom, ou l'e-mail.
  const [error, setError] = useState<{ champ: "nom" | "email"; texte: string } | null>(null);
  const emailRef = useRef<HTMLInputElement>(null);
  const base = `voice-${v.id}`;
  const send = (e: FormEvent) => {
    e.preventDefault();
    if (add.isPending) return;
    if (!enteredName.trim()) {
      setError({ champ: "nom", texte: "Il faut un nom pour ajouter une personne sans compte." });
      nameRef.current?.focus();
      return;
    }
    setError(null);
    feedback.clear();
    add.mutate(
      { speakerId: v.id, fullName: enteredName, email },
      {
        onSuccess: ({ contact }) => {
          onAdded(`contact:${contact.id}`, contact.display_name);
          setName("");
          setEmail("");
          feedback.announce(`${contact.display_name} rejoint les contacts du hub et reçoit cette voix.`);
        },
        onError: (err) => {
          const code = err instanceof ApiError ? err.code : null;
          // Un contact refusé vient de l'e-mail quand il y en a un, du nom sinon.
          const field: "nom" | "email" = code === "invalid" && email.trim() ? "email" : "nom";
          const text =
            code === "name_missing"
              ? "Il faut un nom pour ajouter une personne sans compte."
              : code === "invalid"
                ? email.trim()
                  ? "Cette adresse e-mail n'est pas valable : corrige-la, ou laisse le champ vide."
                  : "Ce nom n'est pas valable : vérifie-le."
                : refusal(err);
          setError({ champ: field, texte: text });
          (field === "email" ? emailRef : nameRef).current?.focus();
        },
      },
    );
  };
  return (
    <form onSubmit={send} noValidate className="flex flex-col gap-2 text-sm" data-testid="voices-add-person" aria-label={`Ajouter une personne sans compte pour ${v.voice_label}`}>
      <p className="m-0 text-xs text-encre-douce">Quelqu'un qui n'a pas de compte ?</p>
      <div className="grid gap-2 sm:grid-cols-2">
        <label htmlFor={`${base}-nom`} className="flex min-w-0 flex-col gap-1 text-xs font-bold text-encre-douce">
          Nom et prénom
          <input
            ref={nameRef}
            id={`${base}-nom`}
            value={enteredName}
            onChange={(e) => {
              setName(e.target.value);
              setError(null);
            }}
            placeholder="ex. John Cooper"
            autoComplete="off"
            aria-invalid={error?.champ === "nom" ? true : undefined}
            aria-describedby={error?.champ === "nom" ? `${base}-erreur` : undefined}
            className={`${fieldClass} font-normal`}
          />
        </label>
        <label htmlFor={`${base}-email`} className="flex min-w-0 flex-col gap-1 text-xs font-bold text-encre-douce">
          E-mail (facultatif)
          <input
            ref={emailRef}
            id={`${base}-email`}
            type="email"
            value={email}
            onChange={(e) => {
              setEmail(e.target.value);
              setError(null);
            }}
            aria-invalid={error?.champ === "email" ? true : undefined}
            aria-describedby={error?.champ === "email" ? `${base}-erreur` : undefined}
            placeholder="ex. john@exemple.be"
            autoComplete="off"
            className={`${fieldClass} font-normal`}
          />
        </label>
      </div>
      {error && (
        <p id={`${base}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error.texte}
        </p>
      )}
      <div className="flex flex-wrap items-center gap-2">
        <button type="submit" aria-disabled={add.isPending || undefined} className={`${buttonClass} border-2 border-prune bg-white text-prune aria-disabled:cursor-wait aria-disabled:opacity-70`}>
          {add.isPending ? "Ajout…" : "Ajouter et attribuer"}
        </button>
        <span className="text-xs text-texte-discret">La personne rejoint les contacts du hub et reçoit cette voix.</span>
      </div>
    </form>
  );
}
