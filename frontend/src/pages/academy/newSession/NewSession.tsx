import { useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link, useNavigate, useSearchParams } from "react-router";
import { useCreateSession, useNewActivity, type SessionForm, type NewActivity } from "../../../api/academyNewSession";
import { ApiError } from "../../../api/client";
import { useMe } from "../../../api/me";
import { Breadcrumb } from "../../../ui/Navigation";
import { AppLink } from "../AcademyLayout";
import { SearchField, MultipleSearchField, type Choice } from "./SearchField";

// « Ajouter une activité » (une nouvelle session), d'après l'écran v1
// `/academio/activities/new` et la maquette AcademyNouvelleActivite : le type
// d'abord, puis tout ce qui décrit la session, pré-rempli du gabarit du type
// (dates, lieu, animateur·rices, prix, places), et le lancement de son workflow.
// La création passe par le service v1 ; elle ouvre la page de la session.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const cardClass = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
const buttonClass = `inline-flex min-h-11 items-center justify-center rounded-full px-5 text-[15px] font-bold no-underline ${focus}`;
const fieldClass = `min-h-11 w-full min-w-0 rounded-xl border border-filet-champ bg-white px-3 text-[16px] text-encre ${focus}`;
const labelClass = "font-bold text-encre";
const clHelpClass = "m-0 text-sm text-texte-discret";

const plural = (n: number, a: string, several: string) => (n > 1 ? several : a);

export function New() {
  const [params, setParams] = useSearchParams();
  const readType = Number(params.get("type"));
  const type = Number.isInteger(readType) && readType > 0 ? readType : null;
  const me = useMe();
  const lens = me.data ? me.data.grants.includes("academio") : null;
  const data = useNewActivity(type, lens === true);
  const title = useRef<HTMLHeadingElement>(null);
  const refuse = lens === false || (data.error instanceof ApiError && data.error.status === 403);

  return (
    <div className="flex min-w-0 max-w-[960px] flex-col gap-6">
      <Breadcrumb
        items={[
          { libelle: "Academy", to: "/academy" },
          { libelle: "Activités", to: "/academy" },
          { libelle: "Nouvelle activité" },
        ]}
      />

      <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight focus:outline-none">
        Nouvelle activité
      </h1>

      {refuse ? (
        <div role="alert" className={`${cardClass} p-6`}>
          <h2 className="m-0 text-xl font-black text-encre">Accès réservé</h2>
          <p className="mb-0 mt-2 text-encre-douce">L'Academy est réservée aux personnes qui en ont l'accès dans ce hub. Demande-le à un·e admin du hub.</p>
        </div>
      ) : data.data ? (
        <Page
          d={data.data}
          chargement={data.isPlaceholderData}
          chooseType={(id) =>
            setParams(
              (before) => {
                // The venue chosen in the directory stays while the type changes.
                const venue = before.get("venue");
                return { ...(id ? { type: String(id) } : {}), ...(venue ? { venue } : {}) };
              },
              { replace: true },
            )
          }
        />
      ) : data.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger le formulaire.</p>
          <button
            type="button"
            onClick={() => {
              void data.refetch().then(() => title.current?.focus());
            }}
            className={`${buttonClass} bg-encre text-white`}
          >
            Réessayer
          </button>
        </div>
      ) : (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du formulaire…
        </p>
      )}
    </div>
  );
}

function Section({ numero: number, titre: title, children, testid }: { numero: number; titre: string; children: ReactNode; testid?: string }) {
  const id = `nouvelle-section-${number}`;
  return (
    <section aria-labelledby={id} className={`${cardClass} flex flex-col gap-4 p-5 sm:p-6`} data-testid={testid}>
      <h2 id={id} className="m-0 flex items-center gap-3 text-xl font-black text-encre">
        <span aria-hidden="true" className="inline-flex size-8 flex-none items-center justify-center rounded-full bg-encre text-[15px] text-white">
          {number}
        </span>
        {title}
      </h2>
      {children}
    </section>
  );
}

function Page({ d, chargement: loading, chooseType }: { d: NewActivity; chargement: boolean; chooseType: (id: number | null) => void }) {
  const types: Choice[] = d.types.map((t) => ({
    id: t.id,
    libelle: t.nom,
    couleur: t.couleur,
    detail: t.etapes > 0 ? `Workflow : ${t.etapes} ${plural(t.etapes, "étape", "étapes")}` : "Pas encore de workflow",
  }));
  const f = d.formulaire;
  const chosenType = f ? d.types.find((t) => t.id === f.type_id) : undefined;

  const selector =
    d.types.length > 0 ? (
      <>
        <SearchField libelle="Type d'activité" options={types} valeur={f?.type_id ?? null} onChange={chooseType} testid="type" />
        {chosenType?.description && <p className="m-0 text-encre-douce">{chosenType.description}</p>}
        <p role="status" className={clHelpClass}>
          {loading ? "Chargement du gabarit…" : chosenType ? `Prix, places, animateur·rices et workflow sont repris de « ${chosenType.nom} ». Tu peux tout ajuster ci-dessous.` : ""}
        </p>
      </>
    ) : (
      <p className="m-0 text-encre-douce">Aucun type d'activité pour l'instant.</p>
    );
  const linkType = (
    <AppLink url={d.liens.nouveau_type} className={`inline-flex min-h-11 items-center self-start font-bold text-prune underline underline-offset-2 ${focus}`}>
      Ajouter un type d'activité
    </AppLink>
  );

  // Le nom suit le type choisi (le gabarit le propose), puis reste à la main.
  const [name, setName] = useState(f?.nom ?? "");
  const [nameType, setNameType] = useState(f?.type_id ?? null);
  // Un nom vide refusé à l'envoi : le champ le dit (aria-invalid) jusqu'à la frappe suivante.
  const [missingName, setMissingName] = useState(false);
  if ((f?.type_id ?? null) !== nameType) {
    setNameType(f?.type_id ?? null);
    setName(f?.nom ?? "");
  }

  // La section 1 vit hors du formulaire : changer de type ne la remonte pas, et
  // le focus reste dans le champ qu'on vient d'utiliser.
  return (
    <>
      <Section numero={1} titre="Quel type d'activité ?">
        {selector}
        {f && (
          <div className="flex flex-col gap-1">
            <label htmlFor="nouvelle-nom" className={labelClass}>
              Nom de la session
            </label>
            <input
              id="nouvelle-nom"
              type="text"
              form="nouvelle-session"
              required
              aria-required="true"
              value={name}
              onChange={(e) => {
                setName(e.target.value);
                setMissingName(false);
              }}
              aria-invalid={missingName || undefined}
              aria-describedby={missingName ? "nouvelle-nom-aide nouvelle-nom-erreur" : "nouvelle-nom-aide"}
              className={fieldClass}
            />
            <p id="nouvelle-nom-aide" className={clHelpClass}>
              Tel qu'il apparaîtra dans Academy et dans le calendrier.
            </p>
            {missingName && (
              <p id="nouvelle-nom-erreur" className="m-0 text-sm font-bold text-alerte">
                {MISSING_NAME}
              </p>
            )}
          </div>
        )}
        {linkType}
      </Section>
      {/* Un formulaire par type : en changer reprend le gabarit du nouveau type, comme la v1. */}
      {f && <Form key={f.type_id} d={d} f={f} nom={name} nameType={chosenType?.nom ?? ""} chargement={loading} reportName={() => setMissingName(true)} />}
    </>
  );
}

const MISSING_NAME = "Donne un nom à la session.";

type LineRow = { cle: number; date: string; debut: string; fin: string };

function Form({
  d,
  f,
  nom: name,
  nameType,
  chargement: loading,
  reportName,
}: {
  d: NewActivity;
  f: SessionForm;
  nom: string;
  nameType: string;
  chargement: boolean;
  reportName: () => void;
}) {
  const navigate = useNavigate();
  const create = useCreateSession();
  const counter = useRef(0);
  const newRow = (j?: { date: string | null; debut: string; fin: string }): LineRow => ({
    cle: ++counter.current,
    date: j?.date ?? "",
    debut: j?.debut ?? "09:00",
    fin: j?.fin ?? "17:00",
  });
  const [days, setDays] = useState<LineRow[]>(() => (f.journees.length ? f.journees.map(newRow) : [newRow()]));
  // « Choisir ce lieu » in the directory comes with the venue.
  const [params] = useSearchParams();
  const asked = d.lieux.find((l) => String(l.id) === params.get("venue"));
  const [venue, setVenue] = useState<number | null>(asked?.id ?? f.lieu_id);
  const [facilitators, setFacilitators] = useState<number[]>(f.animateur_ids);
  const [price, setPrice] = useState(f.prix ?? "");
  const [deposit, setDeposit] = useState(f.acompte ?? "");
  const [vat, setVat] = useState(f.tva ?? "");
  const [seats, setSeats] = useState(f.places === null ? "" : String(f.places));
  const [registration, setRegistration] = useState(f.inscription);
  const [accommodation, setAccommodation] = useState(f.hebergement);
  const [workflow, setWorkflow] = useState(f.lancer_workflow && f.etapes_workflow > 0);
  const [errors, setErrors] = useState<string[]>([]);
  const alert = useRef<HTMLDivElement>(null);
  const dates = useRef(new Map<number, HTMLInputElement>());
  const addRef = useRef<HTMLButtonElement>(null);
  const busy = create.isPending || loading;

  const dayUpdate = (key: number, field: "date" | "debut" | "fin", value: string) =>
    setDays((js) => js.map((j) => (j.cle === key ? { ...j, [field]: value } : j)));
  const add = () => {
    const r = newRow();
    setDays((js) => [...js, r]);
    requestAnimationFrame(() => dates.current.get(r.cle)?.focus());
  };
  const remove = (i: number) => {
    const next = days[i + 1] ?? days[i - 1];
    setDays((js) => js.filter((_, k) => k !== i));
    requestAnimationFrame(() => (next ? dates.current.get(next.cle) : addRef.current)?.focus());
  };

  const show = (messages: string[]) => {
    setErrors(messages);
    requestAnimationFrame(() => alert.current?.focus());
  };

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (busy) return;
    if (!name.trim()) {
      reportName();
      setErrors([MISSING_NAME]);
      requestAnimationFrame(() => document.getElementById("nouvelle-nom")?.focus());
      return;
    }
    create.mutate(
      {
        training_type_id: f.type_id,
        name: name,
        training_location_id: venue,
        price_euros: price,
        deposit_euros: deposit,
        vat_rate: vat,
        max_participants: seats,
        registration_mode: registration,
        requires_accommodation: accommodation,
        start_workflow: workflow,
        facilitator_ids: facilitators,
        days: days.map((j) => ({ date: j.date, starts: j.debut, ends: j.fin })),
      },
      {
        onSuccess: (session) => {
          void navigate(session.url.startsWith("/app/") ? session.url.slice(4) : session.url);
        },
        onError: (err) => {
          if (err instanceof ApiError && err.status === 422) {
            const messages = (err.details as { error?: { messages?: string[] } }).error?.messages;
            show(messages?.length ? messages : ["Le formulaire n'est pas valide."]);
          } else if (err instanceof ApiError && err.status === 403) {
            show(["Tu n'as pas l'accès à l'Academy dans ce hub."]);
          } else {
            show(["Impossible de créer l'activité. Réessaie dans un instant."]);
          }
        },
      },
    );
  };

  const venues: Choice[] = d.lieux.map((l) => ({ id: l.id, libelle: l.nom }));
  const people: Choice[] = d.animateurs.map((a) => ({ id: a.id, libelle: a.nom }));

  return (
    <form id="nouvelle-session" onSubmit={send} noValidate className="flex min-w-0 flex-col gap-5" data-testid="formulaire">
      {errors.length > 0 && (
        <div ref={alert} tabIndex={-1} role="alert" className="rounded-2xl bg-tuile-rose p-4 text-ton-erreur focus:outline-2 focus:outline-alerte" data-testid="erreurs">
          <p className="m-0 font-bold">L'activité n'a pas été créée :</p>
          <ul className="m-0 mt-1 pl-5">
            {errors.map((m) => (
              <li key={m}>{m}</li>
            ))}
          </ul>
        </div>
      )}

      <Section numero={2} titre="Dates et lieu" testid="journees">
        <p className={clHelpClass}>Une ligne par journée. Les journées qui se suivent forment un module.</p>
        <ol className="m-0 flex list-none flex-col gap-3 p-0">
          {days.map((j, i) => (
            <li key={j.cle}>
              <fieldset className="m-0 grid grid-cols-2 items-end gap-3 rounded-2xl border border-encre/10 p-3 sm:grid-cols-[minmax(0,1.6fr)_minmax(0,1fr)_minmax(0,1fr)_auto]">
                <legend className="px-1 text-sm font-bold text-encre-douce">Journée {i + 1}</legend>
                <label className="col-span-2 flex min-w-0 flex-col gap-1 sm:col-span-1">
                  <span className="text-sm text-encre-douce">Date</span>
                  <input
                    ref={(el) => {
                      if (el) dates.current.set(j.cle, el);
                      else dates.current.delete(j.cle);
                    }}
                    type="date"
                    value={j.date}
                    onChange={(e) => dayUpdate(j.cle, "date", e.target.value)}
                    className={fieldClass}
                    data-testid="journee-date"
                  />
                </label>
                <label className="flex min-w-0 flex-col gap-1">
                  <span className="text-sm text-encre-douce">Début</span>
                  <input type="time" value={j.debut} onChange={(e) => dayUpdate(j.cle, "debut", e.target.value)} className={fieldClass} />
                </label>
                <label className="flex min-w-0 flex-col gap-1">
                  <span className="text-sm text-encre-douce">Fin</span>
                  <input type="time" value={j.fin} onChange={(e) => dayUpdate(j.cle, "fin", e.target.value)} className={fieldClass} />
                </label>
                {days.length > 1 && (
                  <button
                    type="button"
                    onClick={() => remove(i)}
                    aria-label={`Retirer cette journée ${i + 1}`}
                    className={`col-span-2 inline-flex min-h-11 items-center justify-center rounded-full px-3 text-sm font-bold text-encre-douce hover:bg-survol-liste sm:col-span-1 ${focus}`}
                  >
                    Retirer cette journée
                  </button>
                )}
              </fieldset>
            </li>
          ))}
        </ol>
        <button
          ref={addRef}
          type="button"
          onClick={add}
          className={`inline-flex min-h-11 items-center self-start rounded-full border border-dashed border-encre/30 px-4 font-bold text-encre hover:bg-survol-liste ${focus}`}
        >
          + Ajouter une journée
        </button>
        <SearchField libelle="Lieu" options={venues} valeur={venue} onChange={setVenue} vide="À définir" testid="lieu" />
      </Section>

      <Section numero={3} titre="Animateur·rices">
        <MultipleSearchField libelle="Animateur·rices" options={people} valeurs={facilitators} onChange={setFacilitators} aide="Repris du type d'activité ; modifiable." testid="animateurs" />
      </Section>

      <Section numero={4} titre="Prix et places">
        <div className="grid gap-4 sm:grid-cols-3">
          <NumberField id="nouvelle-prix" libelle="Prix (€)" valeur={price} onChange={setPrice} pas="0.01" />
          <NumberField id="nouvelle-acompte" libelle="Acompte (€)" valeur={deposit} onChange={setDeposit} pas="0.01" aide="Vide = paiement intégral à l'inscription." />
          <NumberField id="nouvelle-tva" libelle="Taux de TVA (%)" valeur={vat} onChange={setVat} pas="0.01" />
        </div>
        <p className={clHelpClass}>Le prix de base de la session. Les autres tarifs et les packs se règlent ensuite dans ses réglages.</p>
        <div className="grid gap-4 sm:grid-cols-3">
          <NumberField id="nouvelle-places" libelle="Places" valeur={seats} onChange={setSeats} pas="1" aide="0 = illimité" />
          <div className="flex min-w-0 flex-col gap-1 sm:col-span-2">
            <label htmlFor="nouvelle-inscription" className={labelClass}>
              Inscription
            </label>
            <select id="nouvelle-inscription" value={registration} onChange={(e) => setRegistration(e.target.value)} className={fieldClass}>
              {d.modes_inscription.map((m) => (
                <option key={m.cle} value={m.cle}>
                  {m.libelle}
                </option>
              ))}
            </select>
          </div>
        </div>
        <label className="flex min-h-11 items-center gap-3 text-encre">
          <input type="checkbox" checked={accommodation} onChange={(e) => setAccommodation(e.target.checked)} className="size-5 flex-none accent-prune" />
          Hébergement requis
        </label>
      </Section>

      <Section numero={5} titre="Workflow" testid="workflow">
        {f.etapes_workflow > 0 ? (
          <label className="flex min-h-11 items-start gap-3 text-encre">
            <input type="checkbox" checked={workflow} onChange={(e) => setWorkflow(e.target.checked)} className="mt-1 size-5 flex-none accent-prune" />
            <span>
              <span className="block font-bold">Lancer le workflow dès la création</span>
              <span className="block text-encre-douce">
                {f.etapes_workflow > 1
                  ? `Les ${f.etapes_workflow} étapes prévues pour « ${nameType} » seront datées d'après les journées de la session : tâches, emails et événements partiront à leur date.`
                  : `La seule étape prévue pour « ${nameType} » sera datée d'après les journées de la session.`}
              </span>
            </span>
          </label>
        ) : (
          <p className="m-0 text-encre-douce">« {nameType} » n'a pas encore de workflow. Tu pourras le lancer plus tard depuis l'onglet Workflow de la session.</p>
        )}
      </Section>

      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={busy} className={`${buttonClass} bg-encre text-white ${busy ? "cursor-progress opacity-70" : ""}`} data-testid="creer">
          Créer l'activité
        </button>
        <Link to="/academy" className={`${buttonClass} border border-encre/20 text-encre`}>
          Annuler
        </Link>
        <span role="status" className="text-texte-discret">
          {create.isPending ? "Création de l'activité…" : ""}
        </span>
      </div>
    </form>
  );
}

function NumberField({ id, libelle: label, valeur: value, onChange, pas: not, aide: help }: { id: string; libelle: string; valeur: string; onChange: (v: string) => void; pas: string; aide?: string }) {
  return (
    <div className="flex min-w-0 flex-col gap-1">
      <label htmlFor={id} className={labelClass}>
        {label}
      </label>
      <input
        id={id}
        type="number"
        inputMode="decimal"
        min={0}
        step={not}
        value={value}
        onChange={(e) => onChange(e.target.value)}
        aria-describedby={help ? `${id}-aide` : undefined}
        className={fieldClass}
      />
      {help && (
        <p id={`${id}-aide`} className={clHelpClass}>
          {help}
        </p>
      )}
    </div>
  );
}
