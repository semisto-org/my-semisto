import { useId, useRef, useState, type FormEvent } from "react";
import { ApiError } from "../../api/client";
import { useContacterPassenger, useMyTrip, type Carpool as Data, type Passenger, type CarpoolStatus } from "../../api/memberActivities";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { MemberIcon } from "./memberIcons";

// Le covoiturage d'une activité (v1 `academy/_carpooling`, ISC-272/273/274),
// réservé aux inscrit·es tant que l'activité n'est pas passée : « Mon trajet »
// (ville, code postal, pays, statut) et les listes anonymisées des autres, avec
// le relais par e-mail. Aucune adresse ne passe par l'écran. En prise
// d'identité, on lit sans pouvoir agir (`can_act`).

const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const cardClass = "rounded-2xl border border-encre/10 bg-white";
const labelClass = "block text-xs font-semibold uppercase tracking-wide text-texte-discret";
const fieldClass = `mt-1.5 block min-h-11 w-full rounded-lg border border-filet-champ bg-white px-3 py-2 text-sm text-encre ${focus}`;
const primaryClass = `inline-flex min-h-11 items-center rounded-full bg-encre px-4 text-sm font-semibold text-white hover:bg-encre-douce ${focus}`;
const secondaryClass = `inline-flex min-h-11 items-center rounded-lg px-3 text-sm font-medium text-texte-discret hover:text-encre ${focus}`;

function messageOf(err: unknown, fallback: string) {
  const message = err instanceof ApiError ? (err.details.error as { message?: unknown } | undefined)?.message : null;
  return typeof message === "string" ? message : fallback;
}

function Badge({ couleur: color }: { couleur: string }) {
  return <span aria-hidden="true" className="inline-block h-2 w-2 flex-none rounded-full" style={{ background: color }} />;
}

export function Carpool({ activityId, c }: { activityId: number; c: Data }) {
  const [announcement, announce] = useAnnouncer();
  const empty = c.drivers.riders.length === 0 && c.seekers.riders.length === 0;
  return (
    <section id="covoiturage" aria-labelledby="activite-covoiturage" className="scroll-mt-6" data-testid="activite-covoiturage">
      <h2 id="activite-covoiturage" className="m-0 flex items-center gap-2 text-sm font-semibold uppercase tracking-[0.13em] text-texte-discret">
        <MemberIcon name="map_pin" className="text-[#2D6A4F]" />
        Covoiturage
      </h2>
      <MyTrip activityId={activityId} c={c} announce={announce} />
      {empty ? (
        <p
          className="m-0 mt-4 rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret"
          data-testid="covoiturage-vide"
        >
          Aucun autre participant n'a encore renseigné ses infos de covoiturage.
        </p>
      ) : (
        <div className="mt-4 grid gap-5 md:grid-cols-2">
          <Group
            titre={c.drivers.title}
            couleur="#2D6A4F"
            passengers={c.drivers.riders}
            activityId={activityId}
            announce={announce}
            testId="covoiturage-conducteurs"
          />
          <Group
            titre={c.seekers.title}
            couleur="#EF9B0D"
            passengers={c.seekers.riders}
            activityId={activityId}
            announce={announce}
            testId="covoiturage-chercheurs"
          />
        </div>
      )}
      <p role="status" className="sr-only" data-testid="covoiturage-annonce">
        {announcement}
      </p>
    </section>
  );
}

function MyTrip({ activityId, c, announce }: { activityId: number; c: Data; announce: (m: string) => void }) {
  const id = useId();
  const button = useRef<HTMLButtonElement>(null);
  const [open, setOpen] = useState(false);
  const m = c.mine;
  const close = () => {
    setOpen(false);
    button.current?.focus();
  };
  return (
    <div className={`${cardClass} mt-4 overflow-hidden`} data-testid="covoiturage-mon-trajet">
      <div className="flex flex-wrap items-center gap-3 p-4">
        <span aria-hidden="true" className="flex h-8 w-8 flex-none items-center justify-center rounded-lg bg-[#2D6A4F]/10 text-[#2D6A4F]">
          <MemberIcon name="map_pin" />
        </span>
        <div className="min-w-36 flex-1">
          <h3 className="m-0 text-xs font-semibold uppercase tracking-wide text-texte-discret">Mon trajet</h3>
          <p className="m-0 text-sm font-medium text-encre" data-testid="covoiturage-lieu">
            {m.place}
          </p>
        </div>
        <span
          className="inline-flex flex-none items-center gap-1.5 rounded-full bg-tuile-lavande px-2.5 py-1 text-xs font-medium text-encre-douce"
          data-testid="covoiturage-statut"
        >
          <Badge couleur={m.status.color} />
          {m.status.label}
        </span>
        {c.can_act && (
          <button
            ref={button}
            type="button"
            aria-expanded={open}
            aria-controls={`${id}-form`}
            aria-label="Modifier mon trajet"
            onClick={() => setOpen((o) => !o)}
            className={`inline-flex min-h-11 flex-none items-center rounded-lg px-3 text-sm font-semibold text-[#2D6A4F] hover:bg-[#2D6A4F]/10 ${focus}`}
          >
            Modifier
          </button>
        )}
      </div>
      {c.can_act && open && (
        <TripForm
          id={`${id}-form`}
          activityId={activityId}
          c={c}
          onFinished={(notice) => {
            close();
            announce(notice);
          }}
          onCancelled={close}
        />
      )}
    </div>
  );
}

function TripForm({
  id,
  activityId,
  c,
  onFinished,
  onCancelled,
}: {
  id: string;
  activityId: number;
  c: Data;
  onFinished: (notice: string) => void;
  onCancelled: () => void;
}) {
  const m = c.mine;
  const [city, setCity] = useState(m.city);
  const [postalCode, setPostalCode] = useState(m.postal_code);
  const [pays, setPays] = useState(m.country);
  const [status, setStatus] = useState<CarpoolStatus>(m.status.key);
  const [error, setError, nError] = useAlertText();
  const save = useMyTrip(activityId);

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (save.isPending) return;
    setError(null);
    save.mutate(
      { carpooling: status, departure_city: city, departure_postal_code: postalCode, departure_country: pays },
      {
        onSuccess: ({ notice }) => onFinished(notice),
        onError: (err) => setError(messageOf(err, "Ton trajet n'a pas pu être enregistré. Réessaie dans un instant.")),
      },
    );
  };

  return (
    <form
      id={id}
      onSubmit={send}
      noValidate
      aria-label="Mon trajet"
      className="flex flex-col gap-4 border-t border-encre/7 p-4"
      data-testid="covoiturage-formulaire"
    >
      <div className="grid gap-4 sm:grid-cols-2">
        <div>
          <label htmlFor={`${id}-ville`} className={labelClass}>
            Ville de départ
          </label>
          <input
            id={`${id}-ville`}
            type="text"
            maxLength={100}
            autoComplete="address-level2"
            value={city}
            onChange={(e) => setCity(e.target.value)}
            placeholder="ex : Namur"
            className={fieldClass}
          />
        </div>
        <div>
          <label htmlFor={`${id}-cp`} className={labelClass}>
            Code postal
          </label>
          <input
            id={`${id}-cp`}
            type="text"
            maxLength={20}
            autoComplete="postal-code"
            value={postalCode}
            onChange={(e) => setPostalCode(e.target.value)}
            placeholder="ex : 5000"
            className={fieldClass}
          />
        </div>
      </div>
      <div>
        <label htmlFor={`${id}-pays`} className={labelClass}>
          Pays
        </label>
        <select id={`${id}-pays`} value={pays} onChange={(e) => setPays(e.target.value)} className={fieldClass}>
          {c.countries.map((p) => (
            <option key={p.code} value={p.code}>
              {p.label}
            </option>
          ))}
        </select>
      </div>
      <fieldset className="m-0 border-0 p-0">
        <legend className={labelClass}>Ma situation</legend>
        <div className="mt-1.5 flex flex-col">
          {c.options.map((o) => (
            <label key={o.key} className="inline-flex min-h-11 cursor-pointer items-center gap-2.5 text-sm text-encre-douce">
              <input
                type="radio"
                name={`${id}-statut`}
                value={o.key}
                checked={status === o.key}
                onChange={() => setStatus(o.key)}
                className={`h-4 w-4 accent-[#2D6A4F] ${focus}`}
              />
              <Badge couleur={o.color} />
              {o.label}
            </label>
          ))}
        </div>
      </fieldset>
      {error && (
        <p key={nError} role="alert" className="m-0 text-sm font-medium text-[#B01A19]" data-testid="covoiturage-erreur">
          {error}
        </p>
      )}
      <div className="flex flex-wrap items-center gap-2">
        <button type="submit" aria-disabled={save.isPending || undefined} className={primaryClass}>
          {save.isPending ? "Enregistrement…" : "Enregistrer"}
        </button>
        <button type="button" onClick={onCancelled} className={secondaryClass}>
          Annuler
        </button>
      </div>
    </form>
  );
}

function Group({
  titre: title,
  couleur: color,
  passengers,
  activityId,
  announce,
  testId,
}: {
  titre: string;
  couleur: string;
  passengers: Passenger[];
  activityId: number;
  announce: (m: string) => void;
  testId: string;
}) {
  return (
    <div data-testid={testId}>
      <h3 className="m-0 flex items-center gap-2 text-xs font-semibold uppercase tracking-wide text-encre-douce">
        <Badge couleur={color} />
        {title}
      </h3>
      {passengers.length > 0 && (
        <ul className="m-0 mt-2 flex list-none flex-col gap-2 p-0">
          {passengers.map((p) => (
            <li key={p.id} className={`${cardClass} p-3`} data-testid="covoiturage-passager">
              <PassengerRow p={p} activityId={activityId} announce={announce} />
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}

function PassengerRow({ p, activityId, announce }: { p: Passenger; activityId: number; announce: (m: string) => void }) {
  const id = useId();
  const button = useRef<HTMLButtonElement>(null);
  const [open, setOpen] = useState(false);
  const close = () => {
    setOpen(false);
    button.current?.focus();
  };
  return (
    <>
      <div className="flex flex-wrap items-center gap-2">
        <div className="min-w-0 flex-1">
          <p className="m-0 text-sm font-medium text-encre">{p.first_name}</p>
          <p className="m-0 text-xs text-texte-discret">{p.place}</p>
        </div>
        {p.contactable && (
          <button
            ref={button}
            type="button"
            aria-expanded={open}
            aria-controls={`${id}-form`}
            aria-label={`Contacter ${p.first_name}`}
            onClick={() => setOpen((o) => !o)}
            className={`inline-flex min-h-11 flex-none items-center rounded-lg border border-encre/20 px-3 text-xs font-semibold text-[#2D6A4F] hover:bg-[#2D6A4F]/10 ${focus}`}
          >
            Contacter
          </button>
        )}
      </div>
      {p.contactable && open && (
        <MessageForm
          id={`${id}-form`}
          activityId={activityId}
          p={p}
          onFinished={(notice) => {
            close();
            announce(notice);
          }}
          onCancelled={close}
        />
      )}
    </>
  );
}

function MessageForm({
  id,
  activityId,
  p,
  onFinished,
  onCancelled,
}: {
  id: string;
  activityId: number;
  p: Passenger;
  onFinished: (notice: string) => void;
  onCancelled: () => void;
}) {
  const [message, setMessage] = useState("");
  const [error, setError, nError] = useAlertText();
  // Seul le message vide met la zone de texte en erreur ; un refus du serveur (429, 500) ne la concerne pas.
  const [empty, setEmpty] = useState(false);
  const contacter = useContacterPassenger(activityId);
  const zone = useRef<HTMLTextAreaElement>(null);

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (contacter.isPending) return;
    if (!message.trim()) {
      setEmpty(true);
      setError("Écris un message avant d'envoyer.");
      zone.current?.focus();
      return;
    }
    setEmpty(false);
    setError(null);
    contacter.mutate(
      { participant_id: p.id, message },
      {
        onSuccess: (notice) => onFinished(notice),
        onError: (err) => setError(messageOf(err, "Ton message n'a pas pu être envoyé. Réessaie dans un instant.")),
      },
    );
  };

  return (
    <form id={id} onSubmit={send} noValidate aria-label={`Message à ${p.first_name}`} className="mt-3 flex flex-col gap-2" data-testid="covoiturage-message">
      <textarea
        aria-label={`Ton message à ${p.first_name}`}
        ref={zone}
        rows={3}
        maxLength={5000}
        value={message}
        onChange={(e) => setMessage(e.target.value)}
        aria-invalid={empty && error ? true : undefined}
        aria-describedby={error ? `${id}-aide ${id}-erreur` : `${id}-aide`}
        placeholder={`Écris un mot à ${p.first_name}… (ex : je passe par chez toi, on s'organise ?)`}
        className={`block w-full rounded-lg border border-encre/20 bg-white px-3 py-2 text-sm text-encre ${focus}`}
      />
      <p id={`${id}-aide`} className="m-0 text-xs text-texte-discret">
        Ton message lui sera envoyé par email. Sa réponse t'arrivera directement : vos adresses ne sont pas affichées ici.
      </p>
      {error && (
        <p key={nError} id={`${id}-erreur`} role="alert" className="m-0 text-sm font-medium text-[#B01A19]" data-testid="covoiturage-message-erreur">
          {error}
        </p>
      )}
      <div className="flex flex-wrap items-center gap-2">
        <button type="submit" aria-disabled={contacter.isPending || undefined} className={primaryClass}>
          {contacter.isPending ? "Envoi…" : "Envoyer"}
        </button>
        <button type="button" onClick={onCancelled} className={secondaryClass}>
          Annuler
        </button>
      </div>
    </form>
  );
}
