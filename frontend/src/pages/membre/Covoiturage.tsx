import { useId, useRef, useState, type FormEvent } from "react";
import { ApiError } from "../../api/client";
import { useContacterPassager, useMonTrajet, type Covoiturage as Donnees, type Passager, type StatutCovoiturage } from "../../api/memberActivities";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { IconeMembre } from "./iconesMembre";

// Le covoiturage d'une activité (v1 `academy/_carpooling`, ISC-272/273/274),
// réservé aux inscrit·es tant que l'activité n'est pas passée : « Mon trajet »
// (ville, code postal, pays, statut) et les listes anonymisées des autres, avec
// le relais par e-mail. Aucune adresse ne passe par l'écran. En prise
// d'identité, on lit sans pouvoir agir (`can_act`).

const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const carte = "rounded-2xl border border-encre/10 bg-white";
const etiquette = "block text-xs font-semibold uppercase tracking-wide text-texte-discret";
const champ = `mt-1.5 block min-h-11 w-full rounded-lg border border-filet-champ bg-white px-3 py-2 text-sm text-encre ${focus}`;
const primaire = `inline-flex min-h-11 items-center rounded-full bg-encre px-4 text-sm font-semibold text-white hover:bg-encre-douce ${focus}`;
const secondaire = `inline-flex min-h-11 items-center rounded-lg px-3 text-sm font-medium text-texte-discret hover:text-encre ${focus}`;

function messageDe(err: unknown, repli: string) {
  const message = err instanceof ApiError ? (err.details.error as { message?: unknown } | undefined)?.message : null;
  return typeof message === "string" ? message : repli;
}

function Pastille({ couleur }: { couleur: string }) {
  return <span aria-hidden="true" className="inline-block h-2 w-2 flex-none rounded-full" style={{ background: couleur }} />;
}

export function Covoiturage({ activityId, c }: { activityId: number; c: Donnees }) {
  const [annonce, annoncer] = useAnnouncer();
  const vide = c.drivers.riders.length === 0 && c.seekers.riders.length === 0;
  return (
    <section id="covoiturage" aria-labelledby="activite-covoiturage" className="scroll-mt-6" data-testid="activite-covoiturage">
      <h2 id="activite-covoiturage" className="m-0 flex items-center gap-2 text-sm font-semibold uppercase tracking-[0.13em] text-texte-discret">
        <IconeMembre name="map_pin" className="text-[#2D6A4F]" />
        Covoiturage
      </h2>
      <MonTrajet activityId={activityId} c={c} annoncer={annoncer} />
      {vide ? (
        <p
          className="m-0 mt-4 rounded-2xl border border-dashed border-encre/20 bg-white/50 px-6 py-6 text-center text-sm text-texte-discret"
          data-testid="covoiturage-vide"
        >
          Aucun autre participant n'a encore renseigné ses infos de covoiturage.
        </p>
      ) : (
        <div className="mt-4 grid gap-5 md:grid-cols-2">
          <Groupe
            titre={c.drivers.title}
            couleur="#2D6A4F"
            passagers={c.drivers.riders}
            activityId={activityId}
            annoncer={annoncer}
            testId="covoiturage-conducteurs"
          />
          <Groupe
            titre={c.seekers.title}
            couleur="#EF9B0D"
            passagers={c.seekers.riders}
            activityId={activityId}
            annoncer={annoncer}
            testId="covoiturage-chercheurs"
          />
        </div>
      )}
      <p role="status" className="sr-only" data-testid="covoiturage-annonce">
        {annonce}
      </p>
    </section>
  );
}

function MonTrajet({ activityId, c, annoncer }: { activityId: number; c: Donnees; annoncer: (m: string) => void }) {
  const id = useId();
  const bouton = useRef<HTMLButtonElement>(null);
  const [ouvert, setOuvert] = useState(false);
  const m = c.mine;
  const fermer = () => {
    setOuvert(false);
    bouton.current?.focus();
  };
  return (
    <div className={`${carte} mt-4 overflow-hidden`} data-testid="covoiturage-mon-trajet">
      <div className="flex flex-wrap items-center gap-3 p-4">
        <span aria-hidden="true" className="flex h-8 w-8 flex-none items-center justify-center rounded-lg bg-[#2D6A4F]/10 text-[#2D6A4F]">
          <IconeMembre name="map_pin" />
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
          <Pastille couleur={m.status.color} />
          {m.status.label}
        </span>
        {c.can_act && (
          <button
            ref={bouton}
            type="button"
            aria-expanded={ouvert}
            aria-controls={`${id}-form`}
            aria-label="Modifier mon trajet"
            onClick={() => setOuvert((o) => !o)}
            className={`inline-flex min-h-11 flex-none items-center rounded-lg px-3 text-sm font-semibold text-[#2D6A4F] hover:bg-[#2D6A4F]/10 ${focus}`}
          >
            Modifier
          </button>
        )}
      </div>
      {c.can_act && ouvert && (
        <FormulaireTrajet
          id={`${id}-form`}
          activityId={activityId}
          c={c}
          onFini={(notice) => {
            fermer();
            annoncer(notice);
          }}
          onAnnule={fermer}
        />
      )}
    </div>
  );
}

function FormulaireTrajet({
  id,
  activityId,
  c,
  onFini,
  onAnnule,
}: {
  id: string;
  activityId: number;
  c: Donnees;
  onFini: (notice: string) => void;
  onAnnule: () => void;
}) {
  const m = c.mine;
  const [ville, setVille] = useState(m.city);
  const [codePostal, setCodePostal] = useState(m.postal_code);
  const [pays, setPays] = useState(m.country);
  const [statut, setStatut] = useState<StatutCovoiturage>(m.status.key);
  const [erreur, setErreur, erreurN] = useAlertText();
  const enregistrer = useMonTrajet(activityId);

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (enregistrer.isPending) return;
    setErreur(null);
    enregistrer.mutate(
      { carpooling: statut, departure_city: ville, departure_postal_code: codePostal, departure_country: pays },
      {
        onSuccess: ({ notice }) => onFini(notice),
        onError: (err) => setErreur(messageDe(err, "Ton trajet n'a pas pu être enregistré. Réessaie dans un instant.")),
      },
    );
  };

  return (
    <form
      id={id}
      onSubmit={envoyer}
      noValidate
      aria-label="Mon trajet"
      className="flex flex-col gap-4 border-t border-encre/7 p-4"
      data-testid="covoiturage-formulaire"
    >
      <div className="grid gap-4 sm:grid-cols-2">
        <div>
          <label htmlFor={`${id}-ville`} className={etiquette}>
            Ville de départ
          </label>
          <input
            id={`${id}-ville`}
            type="text"
            maxLength={100}
            autoComplete="address-level2"
            value={ville}
            onChange={(e) => setVille(e.target.value)}
            placeholder="ex : Namur"
            className={champ}
          />
        </div>
        <div>
          <label htmlFor={`${id}-cp`} className={etiquette}>
            Code postal
          </label>
          <input
            id={`${id}-cp`}
            type="text"
            maxLength={20}
            autoComplete="postal-code"
            value={codePostal}
            onChange={(e) => setCodePostal(e.target.value)}
            placeholder="ex : 5000"
            className={champ}
          />
        </div>
      </div>
      <div>
        <label htmlFor={`${id}-pays`} className={etiquette}>
          Pays
        </label>
        <select id={`${id}-pays`} value={pays} onChange={(e) => setPays(e.target.value)} className={champ}>
          {c.countries.map((p) => (
            <option key={p.code} value={p.code}>
              {p.label}
            </option>
          ))}
        </select>
      </div>
      <fieldset className="m-0 border-0 p-0">
        <legend className={etiquette}>Ma situation</legend>
        <div className="mt-1.5 flex flex-col">
          {c.options.map((o) => (
            <label key={o.key} className="inline-flex min-h-11 cursor-pointer items-center gap-2.5 text-sm text-encre-douce">
              <input
                type="radio"
                name={`${id}-statut`}
                value={o.key}
                checked={statut === o.key}
                onChange={() => setStatut(o.key)}
                className={`h-4 w-4 accent-[#2D6A4F] ${focus}`}
              />
              <Pastille couleur={o.color} />
              {o.label}
            </label>
          ))}
        </div>
      </fieldset>
      {erreur && (
        <p key={erreurN} role="alert" className="m-0 text-sm font-medium text-[#B01A19]" data-testid="covoiturage-erreur">
          {erreur}
        </p>
      )}
      <div className="flex flex-wrap items-center gap-2">
        <button type="submit" aria-disabled={enregistrer.isPending || undefined} className={primaire}>
          {enregistrer.isPending ? "Enregistrement…" : "Enregistrer"}
        </button>
        <button type="button" onClick={onAnnule} className={secondaire}>
          Annuler
        </button>
      </div>
    </form>
  );
}

function Groupe({
  titre,
  couleur,
  passagers,
  activityId,
  annoncer,
  testId,
}: {
  titre: string;
  couleur: string;
  passagers: Passager[];
  activityId: number;
  annoncer: (m: string) => void;
  testId: string;
}) {
  return (
    <div data-testid={testId}>
      <h3 className="m-0 flex items-center gap-2 text-xs font-semibold uppercase tracking-wide text-encre-douce">
        <Pastille couleur={couleur} />
        {titre}
      </h3>
      {passagers.length > 0 && (
        <ul className="m-0 mt-2 flex list-none flex-col gap-2 p-0">
          {passagers.map((p) => (
            <li key={p.id} className={`${carte} p-3`} data-testid="covoiturage-passager">
              <LignePassager p={p} activityId={activityId} annoncer={annoncer} />
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}

function LignePassager({ p, activityId, annoncer }: { p: Passager; activityId: number; annoncer: (m: string) => void }) {
  const id = useId();
  const bouton = useRef<HTMLButtonElement>(null);
  const [ouvert, setOuvert] = useState(false);
  const fermer = () => {
    setOuvert(false);
    bouton.current?.focus();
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
            ref={bouton}
            type="button"
            aria-expanded={ouvert}
            aria-controls={`${id}-form`}
            aria-label={`Contacter ${p.first_name}`}
            onClick={() => setOuvert((o) => !o)}
            className={`inline-flex min-h-11 flex-none items-center rounded-lg border border-encre/20 px-3 text-xs font-semibold text-[#2D6A4F] hover:bg-[#2D6A4F]/10 ${focus}`}
          >
            Contacter
          </button>
        )}
      </div>
      {p.contactable && ouvert && (
        <FormulaireMessage
          id={`${id}-form`}
          activityId={activityId}
          p={p}
          onFini={(notice) => {
            fermer();
            annoncer(notice);
          }}
          onAnnule={fermer}
        />
      )}
    </>
  );
}

function FormulaireMessage({
  id,
  activityId,
  p,
  onFini,
  onAnnule,
}: {
  id: string;
  activityId: number;
  p: Passager;
  onFini: (notice: string) => void;
  onAnnule: () => void;
}) {
  const [message, setMessage] = useState("");
  const [erreur, setErreur, erreurN] = useAlertText();
  // Seul le message vide met la zone de texte en erreur ; un refus du serveur (429, 500) ne la concerne pas.
  const [vide, setVide] = useState(false);
  const contacter = useContacterPassager(activityId);
  const zone = useRef<HTMLTextAreaElement>(null);

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (contacter.isPending) return;
    if (!message.trim()) {
      setVide(true);
      setErreur("Écris un message avant d'envoyer.");
      zone.current?.focus();
      return;
    }
    setVide(false);
    setErreur(null);
    contacter.mutate(
      { participant_id: p.id, message },
      {
        onSuccess: (notice) => onFini(notice),
        onError: (err) => setErreur(messageDe(err, "Ton message n'a pas pu être envoyé. Réessaie dans un instant.")),
      },
    );
  };

  return (
    <form id={id} onSubmit={envoyer} noValidate aria-label={`Message à ${p.first_name}`} className="mt-3 flex flex-col gap-2" data-testid="covoiturage-message">
      <textarea
        aria-label={`Ton message à ${p.first_name}`}
        ref={zone}
        rows={3}
        maxLength={5000}
        value={message}
        onChange={(e) => setMessage(e.target.value)}
        aria-invalid={vide && erreur ? true : undefined}
        aria-describedby={erreur ? `${id}-aide ${id}-erreur` : `${id}-aide`}
        placeholder={`Écris un mot à ${p.first_name}… (ex : je passe par chez toi, on s'organise ?)`}
        className={`block w-full rounded-lg border border-encre/20 bg-white px-3 py-2 text-sm text-encre ${focus}`}
      />
      <p id={`${id}-aide`} className="m-0 text-xs text-texte-discret">
        Ton message lui sera envoyé par email. Sa réponse t'arrivera directement : vos adresses ne sont pas affichées ici.
      </p>
      {erreur && (
        <p key={erreurN} id={`${id}-erreur`} role="alert" className="m-0 text-sm font-medium text-[#B01A19]" data-testid="covoiturage-message-erreur">
          {erreur}
        </p>
      )}
      <div className="flex flex-wrap items-center gap-2">
        <button type="submit" aria-disabled={contacter.isPending || undefined} className={primaire}>
          {contacter.isPending ? "Envoi…" : "Envoyer"}
        </button>
        <button type="button" onClick={onAnnule} className={secondaire}>
          Annuler
        </button>
      </div>
    </form>
  );
}
