import { useMemo, useRef, useState, type FormEvent } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useAddVoiceContact, useAttributeVoice, useMeeting, useVoiceAttribution, type VoiceAttribution, type VoiceSpeaker } from "../../api/meetings";
import { ListeCherchable, type Option } from "../../ui/ListeCherchable";
import { bouton, focus } from "../academy/CadreAcademy";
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

const lien = `inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`;
const champ = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 aria-[invalid=true]:border-alerte ${focus}`;
const ecouter = `inline-flex min-h-11 items-center rounded-full border border-encre/14 bg-white px-3 text-sm font-bold text-encre-douce ${focus}`;

const plural = (n: number, one: string, other: string) => `${n} ${n > 1 ? other : one}`;

// « 83 » seconds read « 1:23 », and « 1:02:03 » past the hour.
export function horodatage(secondes: number): string {
  const total = Math.max(0, Math.floor(secondes));
  const h = Math.floor(total / 3600);
  const m = Math.floor((total % 3600) / 60);
  const s = String(total % 60).padStart(2, "0");
  return h > 0 ? `${h}:${String(m).padStart(2, "0")}:${s}` : `${m}:${s}`;
}

export function counter(attribuees: number, total: number): string {
  return `${attribuees} voix sur ${total} ${attribuees > 1 ? "attribuées" : "attribuée"}`;
}

const designation = (v: VoiceSpeaker) => (v.user_id ? `user:${v.user_id}` : v.contact_id ? `contact:${v.contact_id}` : "");

export function MeetingVoices() {
  const { id } = useParams();
  const meeting = useMeeting(id);
  const query = useVoiceAttribution(id);
  const titre = meeting.data?.title ?? "Réunion";
  return (
    <div className="flex max-w-[1200px] flex-col gap-6 pb-10">
      <Breadcrumb
        steps={[
          { label: "Agenda", to: "/agenda" },
          { label: "Types de réunions", to: "/meetings" },
          { label: titre, to: `/meetings/${id}` },
        ]}
        current="Attribuer les voix"
      />
      <LoadState query={query} what="Ce transcript">
        {/* Nommer une voix écrit au projet : sans le droit d'écrire, la page se lit et s'écoute seulement. */}
        {query.data && id && !meeting.isPending && <Voices id={id} data={query.data} peutEcrire={meeting.data?.can_write === true} />}
      </LoadState>
    </div>
  );
}

function Voices({ id, data, peutEcrire }: { id: string; data: VoiceAttribution; peutEcrire: boolean }) {
  const { speakers, lines, audio_attached: audio } = data.transcript;
  const { feedback, regions } = useFeedback();
  const attribuer = useAttributeVoice(id);
  const [choix, setChoix] = useState<Record<number, string>>(() => Object.fromEntries(speakers.map((v) => [v.id, designation(v)])));
  const [etats, setEtats] = useState<Record<number, string>>({});
  // People created here join the list without reloading it.
  const [ajoutes, setAjoutes] = useState<Option[]>([]);
  const lecteur = useRef<HTMLAudioElement>(null);

  const base = useMemo<Option[]>(() => {
    const presents = data.people.filter((p) => p.attended).map((p) => ({ valeur: p.value, libelle: `${p.label} (présent·e)` }));
    const invites = data.people.filter((p) => !p.attended).map((p) => ({ valeur: p.value, libelle: p.label }));
    const contacts = data.contacts.map((c) => ({ valeur: c.value, libelle: `${c.label} (sans compte)` }));
    return [...presents, ...invites, ...contacts];
  }, [data.people, data.contacts]);
  const options = (v: VoiceSpeaker): Option[] => {
    const toutes = [...base, ...ajoutes.filter((a) => !base.some((b) => b.valeur === a.valeur))];
    // A voice already named by someone the list does not offer keeps its name.
    const courante = designation(v);
    if (courante && !toutes.some((o) => o.valeur === courante)) toutes.push({ valeur: courante, libelle: v.display_name });
    return [{ valeur: "", libelle: "Choisir un participant…" }, ...toutes];
  };
  const nom = (v: VoiceSpeaker) => {
    const c = choix[v.id] ?? "";
    if (!c) return v.voice_label;
    return options(v).find((o) => o.valeur === c)?.libelle.replace(/ \((présent·e|sans compte)\)$/, "") ?? v.display_name;
  };
  const nomDe = new Map(speakers.map((v) => [v.label, nom(v)]));
  const attribuees = speakers.filter((v) => (choix[v.id] ?? "") !== "").length;
  const reconnues = speakers.filter((v) => v.recognized).length;

  const dire = (voix: number, texte: string) => setEtats((e) => ({ ...e, [voix]: texte }));
  const choisir = (v: VoiceSpeaker, valeur: string) => {
    const avant = choix[v.id] ?? "";
    setChoix((c) => ({ ...c, [v.id]: valeur }));
    dire(v.id, "enregistrement…");
    feedback.clear();
    attribuer.mutate(
      { speakerId: v.id, designation: valeur || null },
      {
        onSuccess: () => {
          dire(v.id, "enregistré");
          feedback.announce(valeur ? `Voix attribuée à ${nomChoisi(v, valeur)}.` : "Voix détachée.");
        },
        onError: (e) => {
          setChoix((c) => ({ ...c, [v.id]: avant }));
          dire(v.id, "");
          feedback.fail(e);
        },
      },
    );
  };
  const nomChoisi = (v: VoiceSpeaker, valeur: string) => options(v).find((o) => o.valeur === valeur)?.libelle.replace(/ \((présent·e|sans compte)\)$/, "") ?? "cette personne";

  const jouer = (debut: number) => {
    const a = lecteur.current;
    if (!a) return;
    a.currentTime = debut;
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
            {reconnues > 0 && ` ${plural(reconnues, "voix a été reconnue", "voix ont été reconnues")} d'après de précédentes réunions : vérifie-la${reconnues > 1 ? "-les" : ""}.`}
          </p>
          <p className="m-0 mt-1 text-xs text-texte-discret">Chaque attribution confirmée améliore la reconnaissance des prochaines réunions.</p>
        </div>
        <div className="flex flex-none items-center gap-3">
          <span role="status" className="rounded-full border border-encre/10 px-3 py-1 text-sm font-bold text-encre-douce" data-testid="voices-counter">
            {counter(attribuees, speakers.length)}
          </span>
          <Link to={`/meetings/${id}`} className={lien}>
            Retour à la réunion
          </Link>
        </div>
      </header>

      {audio ? (
        <div className="sticky top-0 z-10 rounded-xl border border-encre/10 bg-white/95 px-3.5 py-3 shadow-sm backdrop-blur" data-testid="voices-player">
          <div className="flex flex-wrap items-center gap-3">
            <audio ref={lecteur} controls preload="metadata" src={`/api/v1/recordings/${id}/transcript/audio`} aria-label="L'enregistrement de la réunion" className="w-full min-w-0 flex-1 sm:w-auto" />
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
                valeur={choix[v.id] ?? ""}
                etat={etats[v.id] ?? ""}
                extraits={data.excerpts[String(v.id)] ?? []}
                ecoute={audio}
                peutEcrire={peutEcrire}
                nomActuel={nom(v)}
                onChoisir={(valeur) => choisir(v, valeur)}
                onJouer={jouer}
                onAjoute={(valeur, libelle) => {
                  setAjoutes((a) => [...a, { valeur, libelle: `${libelle} (sans compte)` }]);
                  setChoix((c) => ({ ...c, [v.id]: valeur }));
                  dire(v.id, "enregistré");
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
                      {nomDe.get(l.speaker) ?? l.speaker_name}
                    </span>
                    {audio && l.start != null && <Ecouter debut={l.start} onJouer={jouer} />}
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

function Ecouter({ debut, onJouer }: { debut: number; onJouer: (debut: number) => void }) {
  return (
    <button type="button" onClick={() => onJouer(debut)} className={ecouter}>
      <span aria-hidden="true">▶&nbsp;</span>
      {horodatage(debut)}
      <span className="sr-only">. Écouter cette réplique, à {horodatage(debut)}</span>
    </button>
  );
}

type VoiceProps = {
  v: VoiceSpeaker;
  id: string;
  options: Option[];
  valeur: string;
  etat: string;
  extraits: { text: string; start: number | null; rank: number }[];
  ecoute: boolean;
  peutEcrire: boolean;
  nomActuel: string;
  onChoisir: (valeur: string) => void;
  onJouer: (debut: number) => void;
  onAjoute: (valeur: string, libelle: string) => void;
  feedback: Feedback;
};

function Voice({ v, id, options, valeur, etat, extraits, ecoute, peutEcrire, nomActuel, onChoisir, onJouer, onAjoute, feedback }: VoiceProps) {
  return (
    <article className="flex flex-col gap-2 rounded-xl border border-encre/10 px-3.5 py-3" data-testid="voices-row" data-voice-label={v.label}>
      <div className="flex flex-wrap items-center gap-2">
        <h3 className="m-0 text-sm font-bold text-encre">{v.voice_label}</h3>
        {v.recognized && <span className="inline-flex items-center rounded-full bg-tuile-pousse px-2 py-0.5 text-xs font-bold text-ton-succes">reconnue</span>}
        <span className="ml-auto text-xs text-texte-discret" role="status" data-testid="voices-state">
          {etat}
        </span>
      </div>
      {peutEcrire ? (
        <>
          <ListeCherchable etiquette={`Personne qui parle : ${v.voice_label}`} etiquetteVisible="text-xs font-bold text-encre-douce" options={options} valeur={valeur} onChoisir={onChoisir} testId="voices-select" />
          <AjoutPersonne v={v} id={id} onAjoute={onAjoute} feedback={feedback} />
        </>
      ) : (
        <p className="m-0 text-sm text-encre" data-testid="voices-readonly">
          <span className="font-bold">Personne qui parle :</span> {valeur ? nomActuel : "pas encore attribuée"}
        </p>
      )}
      {extraits.length > 0 && (
        <ol className="m-0 flex list-none flex-col gap-2 p-0" aria-label={`Répliques de ${v.voice_label}`} data-testid="voices-excerpts">
          {extraits.map((x) => (
            <li key={x.rank} className="rounded-lg bg-fond-vide px-3 py-2">
              {ecoute && x.start != null && <Ecouter debut={x.start} onJouer={onJouer} />}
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
function AjoutPersonne({ v, id, onAjoute, feedback }: { v: VoiceSpeaker; id: string; onAjoute: (valeur: string, libelle: string) => void; feedback: Feedback }) {
  const ajouter = useAddVoiceContact(id);
  const nomRef = useRef<HTMLInputElement>(null);
  const [nomSaisi, setNom] = useState("");
  const [email, setEmail] = useState("");
  // L'erreur se rattache au champ qui la cause : le nom, ou l'e-mail.
  const [erreur, setErreur] = useState<{ champ: "nom" | "email"; texte: string } | null>(null);
  const emailRef = useRef<HTMLInputElement>(null);
  const base = `voice-${v.id}`;
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (ajouter.isPending) return;
    if (!nomSaisi.trim()) {
      setErreur({ champ: "nom", texte: "Il faut un nom pour ajouter une personne sans compte." });
      nomRef.current?.focus();
      return;
    }
    setErreur(null);
    feedback.clear();
    ajouter.mutate(
      { speakerId: v.id, fullName: nomSaisi, email },
      {
        onSuccess: ({ contact }) => {
          onAjoute(`contact:${contact.id}`, contact.display_name);
          setNom("");
          setEmail("");
          feedback.announce(`${contact.display_name} rejoint les contacts du hub et reçoit cette voix.`);
        },
        onError: (err) => {
          const code = err instanceof ApiError ? err.code : null;
          // Un contact refusé vient de l'e-mail quand il y en a un, du nom sinon.
          const champ: "nom" | "email" = code === "invalid" && email.trim() ? "email" : "nom";
          const texte =
            code === "name_missing"
              ? "Il faut un nom pour ajouter une personne sans compte."
              : code === "invalid"
                ? email.trim()
                  ? "Cette adresse e-mail n'est pas valable : corrige-la, ou laisse le champ vide."
                  : "Ce nom n'est pas valable : vérifie-le."
                : refusal(err);
          setErreur({ champ, texte });
          (champ === "email" ? emailRef : nomRef).current?.focus();
        },
      },
    );
  };
  return (
    <form onSubmit={envoyer} noValidate className="flex flex-col gap-2 text-sm" data-testid="voices-add-person" aria-label={`Ajouter une personne sans compte pour ${v.voice_label}`}>
      <p className="m-0 text-xs text-encre-douce">Quelqu'un qui n'a pas de compte ?</p>
      <div className="grid gap-2 sm:grid-cols-2">
        <label htmlFor={`${base}-nom`} className="flex min-w-0 flex-col gap-1 text-xs font-bold text-encre-douce">
          Nom et prénom
          <input
            ref={nomRef}
            id={`${base}-nom`}
            value={nomSaisi}
            onChange={(e) => {
              setNom(e.target.value);
              setErreur(null);
            }}
            placeholder="ex. John Cooper"
            autoComplete="off"
            aria-invalid={erreur?.champ === "nom" ? true : undefined}
            aria-describedby={erreur?.champ === "nom" ? `${base}-erreur` : undefined}
            className={`${champ} font-normal`}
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
              setErreur(null);
            }}
            aria-invalid={erreur?.champ === "email" ? true : undefined}
            aria-describedby={erreur?.champ === "email" ? `${base}-erreur` : undefined}
            placeholder="ex. john@exemple.be"
            autoComplete="off"
            className={`${champ} font-normal`}
          />
        </label>
      </div>
      {erreur && (
        <p id={`${base}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
          {erreur.texte}
        </p>
      )}
      <div className="flex flex-wrap items-center gap-2">
        <button type="submit" aria-disabled={ajouter.isPending || undefined} className={`${bouton} border-2 border-prune bg-white text-prune aria-disabled:cursor-wait aria-disabled:opacity-70`}>
          {ajouter.isPending ? "Ajout…" : "Ajouter et attribuer"}
        </button>
        <span className="text-xs text-texte-discret">La personne rejoint les contacts du hub et reçoit cette voix.</span>
      </div>
    </form>
  );
}
