import { useId, useMemo, useRef, useState, type FormEvent, type ReactNode, type RefObject } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  euros,
  packRows,
  rateRows,
  useCreateType,
  useRecordType,
  useEditType,
  useDeleteType,
  type TypeRecord,
  type TemplateType,
  type CostTemplate,
} from "../../api/academyTypes";
import { useMe } from "../../api/me";
import { toShortInput } from "../../lib/enteredAmount";
import { DocumentEditor } from "../messaging/RichEditor";
import { sendFile } from "../../api/directUpload";
import { typePageV1 } from "../../lib/v1";
import { sanitize, keepableBody } from "../messaging/rich";
import { BookedAccess, Ariane, button as buttonClass, card as cardClass, LoadingError, focus, NotFound, AppLink } from "./Header";

// La fiche d'un type d'activité, d'après l'écran v1 `/academio/types/:id/edit`
// (« Gabarit du type d'activité ») : nom, description, notes internes, page
// web, question d'inscription, Semisto Experience, couleur, le prix de base et
// les autres tarifs, les packs, les formateur·rices et les emails automatiques
// par défaut. Tout s'enregistre d'un bouton (PATCH /academio/types/:id). Le
// modèle de coûts se lit ici et se règle dans l'écran des coûts (`/academy/types/:id/costs`) ; supprimer le type
// annonce son prix (les sessions qui le perdent), comme en v1.

const fieldClass = `min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`;
const labelClass = "text-sm font-bold text-encre";
const helpClass = "m-0 text-sm text-texte-discret";

type RateRow = { key: number; label: string; price: string; deposit: string; places: string };
type PackRow = { key: number; name: string; price: string; deposit: string };

// Le texte d'un champ que l'éditeur sans pièces ni tableaux ne sait pas relire
// (hébergement, repas, note interne : ni image, ni tableau, ni filet). Des notes
// qui en portent (ou que l'assainissement changerait) se lisent ici, sans repartir
// dans l'enregistrement. Les notes d'un type, d'un contact et les messages d'un
// workflow, eux, passent par `keepableBody` : l'éditeur y garde tout.
const RICH = /<(action-text-attachment|img|figure|table|hr)\b/i;
export function editableNotes(html: string): boolean {
  if (!html.trim()) return true;
  if (RICH.test(html)) return false;
  const read = new DOMParser().parseFromString(`<body>${html}</body>`, "text/html").body.innerHTML;
  return sanitize(html) === read;
}

let counter = 0;
const newKey = () => ++counter;

export function TypePage() {
  const { id: raw } = useParams();
  const id = Number(raw);
  const me = useMe();
  const lens = me.data ? me.data.grants.includes("academio") : null;
  const record = useRecordType(id, lens === true && Number.isInteger(id));
  const title = useRef<HTMLHeadingElement>(null);
  // Ouverte depuis la page de l'activité (« Modifier la fiche », v1 `?return_to=activity`) : le fil, « Annuler »
  // et l'enregistrement y ramènent ; sinon, comme la v1, au catalogue.
  const [search] = useSearchParams();
  const fromActivity = search.get("return_to") === "activity";
  const back = fromActivity ? `/academy/types/${id}/sessions` : "/academy/types";

  const refuse = lens === false || (record.error instanceof ApiError && record.error.status === 403);
  const absent = !Number.isInteger(id) || (record.error instanceof ApiError && record.error.status === 404);

  return (
    <div className="flex max-w-page flex-col gap-6">
      <Ariane
        breadcrumbs={[
          { label: "Academy", to: "/academy" },
          fromActivity
            ? { label: record.data?.name ?? "Activité", to: back }
            : { label: "Types d'activité", to: "/academy/types" },
          { label: fromActivity ? "Gabarit du type d'activité" : (record.data?.name ?? "Type d'activité") },
        ]}
      />
      {refuse ? (
        <BookedAccess />
      ) : absent ? (
        <NotFound return_to="/academy/types" />
      ) : record.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du type d'activité…
        </p>
      ) : record.isError ? (
        <LoadingError what="le type d'activité" retry={() => void record.refetch()} />
      ) : (
        <>
          <header className="flex flex-col gap-2">
            <p className="m-0 flex items-center gap-2 text-xs font-bold uppercase tracking-[0.13em] text-texte-discret">
              <span aria-hidden="true" className="inline-block h-2.5 w-2.5 rounded-full" style={{ background: record.data.color }} />
              Gabarit du type d'activité
            </p>
            <h1 ref={title} tabIndex={-1} className="m-0 break-words text-[clamp(1.9rem,5vw,2.6rem)] font-black leading-tight focus:outline-none">
              {record.data.name}
            </h1>
            <ul className="m-0 flex list-none flex-wrap gap-x-4 p-0">
              <li>
                <AppLink url={record.data.links.workflow} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
                  {record.data.steps > 0 ? `Workflow, ${record.data.steps} étape${record.data.steps > 1 ? "s" : ""}` : "Workflow à définir"}
                </AppLink>
              </li>
              <li>
                <AppLink url={record.data.links.activity} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
                  Voir les sessions
                </AppLink>
              </li>
              <li>
                <a href="#modele-couts" className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
                  Modèle de coûts
                </a>
              </li>
            </ul>
          </header>
          <Form key={record.data.id} record_sheet={record.data} return_to={fromActivity ? back : undefined} />
          <CostTemplateEditor template={record.data.cost_model} link={record.data.links.cost_model} />
          <Deletion record_sheet={record.data} />
        </>
      )}
    </div>
  );
}

function Block({ title: title, hint: index, children }: { title: string; hint?: string; children: ReactNode }) {
  const titleId = useId();
  return (
    <section aria-labelledby={titleId} className="flex flex-col gap-3 border-t border-encre/10 pt-5">
      <div>
        <h2 id={titleId} className="m-0 text-lg font-black text-encre">
          {title}
        </h2>
        {index && <p className={helpClass}>{index}</p>}
      </div>
      {children}
    </section>
  );
}

function Field({ label, hint: index, children, id }: { label: ReactNode; hint?: string; children: ReactNode; id: string }) {
  return (
    <div className="flex min-w-0 flex-col gap-1">
      <label htmlFor={id} className={labelClass}>
        {label}
      </label>
      {children}
      {index && (
        <p id={`${id}-aide`} className={helpClass}>
          {index}
        </p>
      )}
    </div>
  );
}

function Checkbox({ label, hint: index, checkmark: checkmark, onChange, id }: { label: string; hint?: string; checkmark: boolean; onChange: (v: boolean) => void; id: string }) {
  return (
    <div className="flex flex-col gap-0.5">
      <label htmlFor={id} className="inline-flex min-h-11 cursor-pointer items-center gap-3 text-[15px] text-encre">
        <input
          id={id}
          type="checkbox"
          checked={checkmark}
          onChange={(e) => onChange(e.target.checked)}
          aria-describedby={index ? `${id}-aide` : undefined}
          className={`h-5 w-5 flex-none accent-prune ${focus}`}
        />
        {label}
      </label>
      {index && (
        <p id={`${id}-aide`} className={`${helpClass} pl-8`}>
          {index}
        </p>
      )}
    </div>
  );
}

// Le formulaire du gabarit, partagé avec « Ajouter un type d'activité »
// (`NewType`) : sans `id`, il crée le type (POST), puis `onCreated` dit où aller.
export function Form({ record_sheet: record, onCreated, return_to: back }: { record_sheet: TemplateType; onCreated?: (id: number) => void; return_to?: string }) {
  const navigate = useNavigate();
  const creation = record.id === undefined;
  const base = record.rates[0];
  const [name, setName] = useState(record.name);
  const [description, setDescription] = useState(record.description);
  const notes = useRef(record.notes_source_html ?? record.notes);
  const [siteWeb, setSiteWeb] = useState(record.site_web);
  const [question, setQuestion] = useState(record.question.text);
  const [required, setRequired] = useState(record.question.required);
  const [experience, setExperience] = useState(record.experience);
  const [color, setColor] = useState(record.color);
  const [basePrice, setBasePrice] = useState({
    label: base?.label || "Participation",
    price: toShortInput(base?.price_cents),
    deposit: toShortInput(base?.deposit_cents),
    places: String(base?.places ?? ""),
  });
  const [other, setOther] = useState<RateRow[]>(() =>
    record.rates.slice(1).map((t) => ({
      key: newKey(),
      label: t.label,
      price: toShortInput(t.price_cents),
      deposit: toShortInput(t.deposit_cents),
      places: String(t.places ?? ""),
    })),
  );
  const [packs, setPacks] = useState<PackRow[]>(() =>
    record.packs.map((p) => ({ key: newKey(), name: p.name, price: toShortInput(p.price_cents), deposit: toShortInput(p.deposit_cents) })),
  );
  const [trainers, setTrainers] = useState<number[]>(record.trainers);
  const [filter, setFilter] = useState("");
  // Les formateur·rices gardé·es visibles sous un filtre : celles et ceux
  // choisi·es au moment où le filtre a changé. Décocher quelqu'un qui ne
  // correspond pas au filtre ne fait pas disparaître sa case sous le focus
  // (qui tomberait sur le body) ; elle s'en va au prochain changement du filtre.
  const [guards, setGuards] = useState<number[]>(record.trainers);
  const [emails, setEmails] = useState<Record<string, boolean>>(() => Object.fromEntries(record.emails.map((e) => [e.key, e.active])));
  const editableFields = useMemo(() => record.notes_editable ?? keepableBody(record.notes), [record.notes_editable, record.notes]);
  const [nameError, setNameError] = useState(false);
  const nameRef = useRef<HTMLInputElement>(null);
  const [removal, setRemoval] = useState("");
  const [announcement, setAnnouncement] = useState("");
  const [errors, setErrors] = useState<string[]>([]);
  const edit = useEditType(record.id ?? 0);
  const create = useCreateType();
  const inProgress = creation ? create.isPending : edit.isPending;
  const otherRef = useRef<HTMLDivElement>(null);
  const refPacks = useRef<HTMLDivElement>(null);
  const rateAdditionRef = useRef<HTMLButtonElement>(null);
  const packAdditionRef = useRef<HTMLButtonElement>(null);

  const proposable = useMemo(() => {
    const q = filter.trim().toLowerCase();
    return q ? record.offerable_trainers.filter((c) => c.name.toLowerCase().includes(q) || guards.includes(c.id)) : record.offerable_trainers;
  }, [filter, record.offerable_trainers, guards]);

  const colorName = record.colors.find((c) => c.hex === color)?.name ?? color;

  // Une ligne ajoutée reçoit le focus ; une ligne retirée le rend au bouton d'ajout.
  const focusLast = (zone: RefObject<HTMLDivElement | null>) =>
    window.requestAnimationFrame(() => zone.current?.querySelector<HTMLInputElement>("li:last-child input")?.focus());

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (inProgress) return;
    setAnnouncement("");
    setErrors([]);
    if (!name.trim()) {
      setNameError(true);
      nameRef.current?.focus();
      return;
    }
    // La ligne de base ne part que si le type en avait une ou si on y a écrit
    // quelque chose : pas de « Participation | | » fantôme.
    const enteredLabel = basePrice.label.trim() !== "" && basePrice.label.trim() !== "Participation";
    const withBase = Boolean(base || enteredLabel || basePrice.price.trim() || basePrice.deposit.trim() || basePrice.places.trim());
    const rates = withBase ? [basePrice, ...other] : other;
    const onError = (error: Error) => {
      const messages = error instanceof ApiError ? (error.details as { error?: { messages?: string[] } }).error?.messages : undefined;
      setErrors(messages?.length ? messages : ["L'enregistrement n'a pas abouti. Réessaie."]);
    };
    const body = {
      name: name,
      description,
      ...(editableFields ? { notes: notes.current } : {}),
      website_url: siteWeb,
      registration_question: question,
      registration_question_required: required,
      experience,
      color: color,
      default_categories: rateRows(rates),
      default_packs: packRows(packs),
      trainer_ids: trainers,
      email_settings: emails,
    };
    if (creation) {
      create.mutate(body, { onSuccess: (r) => onCreated?.(r.type.id), onError: onError });
    } else {
      edit.mutate(body, {
        // Depuis la page de l'activité, l'enregistrement y ramène (v1 : `retour=activite`), annonce à l'appui.
        onSuccess: () => (back ? navigate(back, { state: { announcement: "Type d'activité enregistré." } }) : setAnnouncement("Type d'activité enregistré.")),
        onError: onError,
      });
    }
  };

  const cells = "grid grid-cols-1 gap-2 sm:grid-cols-[minmax(0,2fr)_minmax(0,1fr)_minmax(0,1fr)_minmax(0,1fr)_auto] sm:items-end";

  return (
    <form onSubmit={send} noValidate className={`${cardClass} flex max-w-3xl flex-col gap-5 p-4 sm:p-6`} aria-label={creation ? "Ajouter un type d'activité" : "Gabarit du type d'activité"}>
      <div className="grid gap-4 sm:grid-cols-2">
        <Field label="Nom" id="type-nom">
          <input
            ref={nameRef}
            id="type-nom"
            required
            aria-required="true"
            aria-invalid={nameError || undefined}
            aria-describedby={nameError ? "type-nom-erreur" : undefined}
            value={name}
            onChange={(e) => {
              setName(e.target.value);
              if (e.target.value.trim()) setNameError(false);
            }}
            className={fieldClass}
          />
          {nameError && (
            <p id="type-nom-erreur" className="m-0 text-sm font-bold text-alerte">
              Le nom est obligatoire.
            </p>
          )}
        </Field>
        <Field label="Description" id="type-description">
          <input id="type-description" value={description} onChange={(e) => setDescription(e.target.value)} className={fieldClass} />
        </Field>
      </div>

      <div className="flex flex-col gap-1">
        <span id="type-notes-label" className={labelClass}>
          Notes
        </span>
        {editableFields ? (
          <div className="rounded-xl border border-encre/20 bg-white">
            <DocumentEditor
              id="type-notes"
              label="Notes"
              labelledBy="type-notes-label"
              initial={record.notes_source_html ?? record.notes}
              upload={(f) => sendFile(f, { hubId: null })}
              describedBy="type-notes-aide"
              onChange={(html) => {
                notes.current = html;
              }}
            />
          </div>
        ) : (
          <>
            <div
              aria-labelledby="type-notes-label"
              role="group"
              className="break-words rounded-xl border border-encre/10 bg-fond-vide/60 px-3 py-2 text-[15px] text-encre"
              dangerouslySetInnerHTML={{ __html: sanitize(record.notes, true) }}
            />
            <p className={helpClass}>
              Ces notes portent un élément que cet écran ne sait pas garder (une vidéo ou un cadre intégré) : elles restent telles quelles.
            </p>
            {/* Un type qui existe déjà (la page v1 s'ouvre sur son id) : le formulaire de création n'a pas de notes à garder. */}
            {record.id !== undefined && (
              <a href={typePageV1(record.id)} className={`inline-flex min-h-11 items-center self-start font-bold text-prune underline ${focus}`}>
                Modifier les notes dans l'ancienne version
              </a>
            )}
          </>
        )}
        <p id="type-notes-aide" className={helpClass}>
          Notes internes de l'équipe, jamais montrées au public.
        </p>
      </div>

      <Field label="Page web du type d'activité" id="type-site">
        <input id="type-site" type="url" inputMode="url" placeholder="https://www.semisto.org/…" value={siteWeb} onChange={(e) => setSiteWeb(e.target.value)} className={fieldClass} />
      </Field>

      <div className="flex flex-col gap-2 rounded-xl border border-encre/10 bg-fond-vide/60 p-4">
        <Field label="Question libre à l'inscription" id="type-question" hint="Posée sur le formulaire d'inscription de toutes les sessions de ce type. Vide : pas de question.">
          <input
            id="type-question"
            maxLength={250}
            placeholder="Quel est ton profil professionnel, en 2 phrases ?"
            value={question}
            onChange={(e) => setQuestion(e.target.value)}
            aria-describedby="type-question-aide"
            className={fieldClass}
          />
        </Field>
        <Checkbox id="type-question-obligatoire" label="Réponse obligatoire" checkmark={required} onChange={setRequired} />
      </div>

      <Checkbox
        id="type-experience"
        label="Semisto Experience : ses dates sont ouvertes aux propositions de formateur·rices"
        hint="Les dates se gèrent dans Academy › Experience."
        checkmark={experience}
        onChange={setExperience}
      />

      <fieldset className="m-0 flex min-w-0 flex-col gap-2 border-0 p-0">
        <legend className={`${labelClass} mb-1 p-0`}>Couleur</legend>
        <div className="flex flex-wrap gap-1">
          {record.colors.map((c) => (
            <label key={c.hex} className="relative inline-flex h-11 w-11 cursor-pointer items-center justify-center">
              <input
                type="radio"
                name="couleur"
                value={c.hex}
                checked={color === c.hex}
                onChange={() => setColor(c.hex)}
                aria-label={c.name}
                className="peer absolute inset-0 m-0 cursor-pointer opacity-0"
              />
              <span
                aria-hidden="true"
                className="block h-7 w-7 rounded-full ring-1 ring-inset ring-black/10 peer-checked:ring-2 peer-checked:ring-encre peer-checked:ring-offset-2 peer-focus-visible:outline-2 peer-focus-visible:outline-offset-2 peer-focus-visible:outline-prune"
                style={{ background: c.hex }}
              />
            </label>
          ))}
        </div>
        <p className={helpClass}>Couleur choisie : {colorName}</p>
      </fieldset>

      <Block title="Prix de base" hint="Le prix de base de chaque session de ce type, repris à sa création.">
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-[minmax(0,2fr)_minmax(0,1fr)_minmax(0,1fr)_minmax(0,1fr)]">
          <Field label="Intitulé sur le formulaire d'inscription" id="base-libelle">
            <input id="base-libelle" value={basePrice.label} onChange={(e) => setBasePrice({ ...basePrice, label: e.target.value })} className={fieldClass} />
          </Field>
          <Field label="Prix (€)" id="base-prix">
            <input id="base-prix" inputMode="decimal" value={basePrice.price} onChange={(e) => setBasePrice({ ...basePrice, price: e.target.value })} className={fieldClass} />
          </Field>
          <Field label="Acompte (€)" id="base-acompte" hint="Vide : paiement intégral à l'inscription.">
            <input
              id="base-acompte"
              inputMode="decimal"
              value={basePrice.deposit}
              onChange={(e) => setBasePrice({ ...basePrice, deposit: e.target.value })}
              aria-describedby="base-acompte-aide"
              className={fieldClass}
            />
          </Field>
          <Field label="Places max." id="base-places" hint="Vide : illimité.">
            <input
              id="base-places"
              inputMode="numeric"
              placeholder="Illimité"
              value={basePrice.places}
              onChange={(e) => setBasePrice({ ...basePrice, places: e.target.value })}
              aria-describedby="base-places-aide"
              className={fieldClass}
            />
          </Field>
        </div>
      </Block>

      <Block title="Autres tarifs" hint="Rarement utile : un tarif réduit, un tarif enfant, une bourse… Le quota limite les places à ce tarif.">
        <div ref={otherRef}>
          {other.length > 0 && (
            <ul className="m-0 flex list-none flex-col gap-3 p-0">
              {other.map((t, i) => {
                const update = (fields: Partial<RateRow>) => setOther(other.map((x) => (x.key === t.key ? { ...x, ...fields } : x)));
                const n = i + 1;
                return (
                  <li key={t.key} className={cells} data-testid="autre-tarif">
                    <Field label={`Intitulé du tarif ${n}`} id={`tarif-${t.key}-libelle`}>
                      <input id={`tarif-${t.key}-libelle`} placeholder="ex. Tarif réduit" value={t.label} onChange={(e) => update({ label: e.target.value })} className={fieldClass} />
                    </Field>
                    <Field label={<>Prix <span className="sr-only">du tarif {n} </span>(€)</>} id={`tarif-${t.key}-prix`}>
                      <input id={`tarif-${t.key}-prix`} inputMode="decimal" value={t.price} onChange={(e) => update({ price: e.target.value })} className={fieldClass} />
                    </Field>
                    <Field label={<>Acompte <span className="sr-only">du tarif {n} </span>(€)</>} id={`tarif-${t.key}-acompte`}>
                      <input id={`tarif-${t.key}-acompte`} inputMode="decimal" value={t.deposit} onChange={(e) => update({ deposit: e.target.value })} className={fieldClass} />
                    </Field>
                    <Field label={<>Places max. <span className="sr-only">du tarif {n}</span></>} id={`tarif-${t.key}-places`}>
                      <input id={`tarif-${t.key}-places`} inputMode="numeric" placeholder="Illimité" value={t.places} onChange={(e) => update({ places: e.target.value })} className={fieldClass} />
                    </Field>
                    <button
                      type="button"
                      onClick={() => {
                        setOther(other.filter((x) => x.key !== t.key));
                        setRemoval("Tarif retiré.");
                        rateAdditionRef.current?.focus();
                      }}
                      aria-label={`Retirer le tarif ${t.label.trim() || n}`}
                      className={`${buttonClass} border border-encre/20 text-encre`}
                    >
                      Retirer
                    </button>
                  </li>
                );
              })}
            </ul>
          )}
        </div>
        <button
          ref={rateAdditionRef}
          type="button"
          onClick={() => {
            setOther([...other, { key: newKey(), label: "", price: "", deposit: "", places: "" }]);
            setRemoval("");
            focusLast(otherRef);
          }}
          className={`${buttonClass} self-start border border-encre/20 text-encre`}
        >
          Ajouter un tarif
        </button>
      </Block>

      <Block title="Packs" hint="Pour venir à plusieurs à prix réduit (un duo, une famille…), au choix de la personne qui s'inscrit.">
        <div ref={refPacks}>
          {packs.length > 0 && (
            <ul className="m-0 flex list-none flex-col gap-3 p-0">
              {packs.map((p, i) => {
                const update = (fields: Partial<PackRow>) => setPacks(packs.map((x) => (x.key === p.key ? { ...x, ...fields } : x)));
                const n = i + 1;
                return (
                  <li key={p.key} className="grid grid-cols-1 gap-2 sm:grid-cols-[minmax(0,2fr)_minmax(0,1fr)_minmax(0,1fr)_auto] sm:items-end" data-testid="pack">
                    <Field label={`Nom du pack ${n}`} id={`pack-${p.key}-nom`}>
                      <input id={`pack-${p.key}-nom`} placeholder="ex. Duo" value={p.name} onChange={(e) => update({ name: e.target.value })} className={fieldClass} />
                    </Field>
                    <Field label={<>Prix <span className="sr-only">du pack {n} </span>(€)</>} id={`pack-${p.key}-prix`}>
                      <input id={`pack-${p.key}-prix`} inputMode="decimal" value={p.price} onChange={(e) => update({ price: e.target.value })} className={fieldClass} />
                    </Field>
                    <Field label={<>Acompte <span className="sr-only">du pack {n} </span>(€)</>} id={`pack-${p.key}-acompte`}>
                      <input id={`pack-${p.key}-acompte`} inputMode="decimal" value={p.deposit} onChange={(e) => update({ deposit: e.target.value })} className={fieldClass} />
                    </Field>
                    <button
                      type="button"
                      onClick={() => {
                        setPacks(packs.filter((x) => x.key !== p.key));
                        setRemoval("Pack retiré.");
                        packAdditionRef.current?.focus();
                      }}
                      aria-label={`Retirer le pack ${p.name.trim() || n}`}
                      className={`${buttonClass} border border-encre/20 text-encre`}
                    >
                      Retirer
                    </button>
                  </li>
                );
              })}
            </ul>
          )}
        </div>
        <button
          ref={packAdditionRef}
          type="button"
          onClick={() => {
            setPacks([...packs, { key: newKey(), name: "", price: "", deposit: "" }]);
            setRemoval("");
            focusLast(refPacks);
          }}
          className={`${buttonClass} self-start border border-encre/20 text-encre`}
        >
          Ajouter un pack
        </button>
      </Block>

      <p role="status" className="sr-only">
        {removal}
      </p>

      <Block title="Formateurs par défaut">
        <fieldset className="m-0 flex min-w-0 flex-col gap-2 border-0 p-0">
          <legend className="sr-only">Formateurs par défaut</legend>
          <p className={helpClass} aria-live="polite">
            {trainers.length === 0 ? "Aucun formateur choisi." : `${trainers.length} choisi${trainers.length > 1 ? "s" : ""}.`}
          </p>
          {record.offerable_trainers.length > 8 && (
            <Field label="Filtrer les formateur·rices" id="type-filtre-formateurs">
              <input
                id="type-filtre-formateurs"
                type="search"
                value={filter}
                onChange={(e) => {
                  setFilter(e.target.value);
                  setGuards(trainers);
                }}
                className={fieldClass}
              />
            </Field>
          )}
          {record.offerable_trainers.length === 0 ? (
            <p className={helpClass}>Personne dans l'annuaire Academy pour l'instant.</p>
          ) : (
            <ul className="m-0 grid max-h-72 list-none grid-cols-1 gap-x-4 overflow-y-auto p-0 sm:grid-cols-2">
              {proposable.map((c) => (
                <li key={c.id}>
                  <Checkbox
                    id={`formateur-${c.id}`}
                    label={c.name}
                    checkmark={trainers.includes(c.id)}
                    onChange={(v) => setTrainers(v ? [...trainers, c.id] : trainers.filter((x) => x !== c.id))}
                  />
                </li>
              ))}
            </ul>
          )}
        </fieldset>
      </Block>

      <Block title="Emails automatiques" hint="Emails envoyés automatiquement aux participants des activités de ce type.">
        <div className="grid grid-cols-1 gap-x-4 sm:grid-cols-2">
          {record.emails.map((m) => (
            <Checkbox key={m.key} id={`email-${m.key}`} label={m.label} checkmark={emails[m.key] ?? true} onChange={(v) => setEmails({ ...emails, [m.key]: v })} />
          ))}
        </div>
      </Block>

      {errors.length > 0 && (
        <div role="alert" className="rounded-xl border border-alerte/30 bg-tuile-rose p-3 text-ton-erreur">
          <p className="m-0 font-bold">Le type d'activité n'est pas enregistré.</p>
          <ul className="mb-0 mt-1 pl-5">
            {errors.map((m) => (
              <li key={m}>{m}</li>
            ))}
          </ul>
        </div>
      )}

      <div className="flex flex-wrap items-center gap-3 border-t border-encre/10 pt-4">
        <button type="submit" aria-disabled={inProgress || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {inProgress ? "Enregistrement…" : creation ? "Créer le type d'activité" : "Enregistrer"}
        </button>
        <Link to={back ?? "/academy/types"} className={`inline-flex min-h-11 items-center text-[15px] text-encre-douce underline ${focus}`}>
          Annuler
        </Link>
        <p role="status" className="m-0 text-sm font-bold text-encre">
          {announcement}
        </p>
      </div>
    </form>
  );
}

function CostTemplateEditor({ template: template, link: link }: { template: CostTemplate; link: string }) {
  const rows: [string, string | null][] = [
    ["Participant·es visé·es", template.participants === null ? null : String(template.participants)],
    ["Coût total", euros(template.total_cost_cents)],
    ["Coût de revient d'une place", euros(template.cost_per_seat_cents)],
    ["Prix conseillé", template.advised_price_cents === null ? null : `${euros(template.advised_price_cents)} TVAC`],
    ["Prix pratiqué", template.charged_price_cents === null ? null : `${euros(template.charged_price_cents)} TVAC`],
    [
      "Seuil de rentabilité",
      template.participant_threshold === null
        ? null
        : template.participant_threshold === 0
          ? "dès la première inscription"
          : `${template.participant_threshold} inscrit·e${template.participant_threshold > 1 ? "s" : ""}`,
    ],
  ];
  const filled = rows.filter((l): l is [string, string] => l[1] !== null);
  return (
    <section id="modele-couts" aria-labelledby="modele-couts-titre" tabIndex={-1} className={`${cardClass} flex max-w-3xl flex-col gap-3 p-4 sm:p-6`}>
      <h2 id="modele-couts-titre" className="m-0 text-lg font-black text-encre">
        Modèle de coûts
      </h2>
      <p className={helpClass}>Les coûts habituels d'une session de ce type. Chaque nouvelle session part de ce modèle dans son calcul du prix, puis s'ajuste.</p>
      {template.filled && filled.length > 0 ? (
        <dl className="m-0 grid grid-cols-1 gap-x-6 gap-y-1 sm:grid-cols-[auto_1fr]">
          {filled.map(([term, value]) => (
            <div key={term} className="contents">
              <dt className="text-sm text-texte-discret">{term}</dt>
              <dd className="m-0 mb-1 font-bold tabular-nums text-encre sm:mb-0">{value}</dd>
            </div>
          ))}
        </dl>
      ) : (
        <p className="m-0 text-encre-douce">Aucun modèle de coûts pour ce type.</p>
      )}
      <AppLink url={link} className={`${buttonClass} self-start border border-encre/20 text-encre`}>
        Régler le modèle de coûts
      </AppLink>
    </section>
  );
}

function Deletion({ record_sheet: record }: { record_sheet: TypeRecord }) {
  const [open, setOpen] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const remove = useDeleteType(record.id);
  const navigate = useNavigate();
  const trigger = useRef<HTMLButtonElement>(null);
  const title = useRef<HTMLHeadingElement>(null);
  const n = record.attached_sessions;
  const impact =
    n === 0
      ? "Aucune session ne porte ce type : la suppression est sans conséquence. Le gabarit ne pourra pas être récupéré."
      : `${n} session${n > 1 ? "s portent" : " porte"} ce type : ${n > 1 ? "elles perdront leur" : "elle perdra son"} type et ${
          n > 1 ? "leur" : "sa"
        } couleur de repérage dans le planning. Le gabarit ne pourra pas être récupéré.`;

  const confirm = () => {
    if (remove.isPending) return;
    setError(null);
    remove.mutate(undefined, {
      onSuccess: () => navigate("/academy/types", { state: { announcement: `« ${record.name} » est supprimé.` } }),
      onError: (e) =>
        setError(
          e instanceof ApiError && e.code === "training_type_has_experience_slots"
            ? "Ce type porte des dates Semisto Experience : supprime-les d'abord."
            : "La suppression n'a pas abouti. Réessaie.",
        ),
    });
  };

  return (
    <div className="flex max-w-3xl flex-col items-end gap-3 border-t border-encre/10 pt-4">
      {!open ? (
        <button
          ref={trigger}
          type="button"
          onClick={() => {
            setOpen(true);
            window.requestAnimationFrame(() => title.current?.focus());
          }}
          className={`${buttonClass} border-2 border-alerte bg-white text-alerte`}
        >
          Supprimer
        </button>
      ) : (
        <section aria-labelledby="supprimer-titre" className="w-full rounded-xl border border-alerte/30 bg-tuile-rose p-4">
          <h2 id="supprimer-titre" ref={title} tabIndex={-1} className="m-0 break-words text-lg font-black text-encre focus:outline-none">
            Supprimer « {record.name} » ?
          </h2>
          <p className="mb-3 mt-1 text-encre">{impact}</p>
          {error && (
            <p role="alert" className="mb-3 mt-0 font-bold text-ton-erreur">
              {error}
            </p>
          )}
          <div className="flex flex-wrap gap-2">
            <button type="button" onClick={confirm} aria-disabled={remove.isPending || undefined} className={`${buttonClass} border-2 border-alerte bg-white text-alerte aria-disabled:opacity-60`}>
              {remove.isPending ? "Suppression…" : "Supprimer le type"}
            </button>
            <button
              type="button"
              onClick={() => {
                setOpen(false);
                setError(null);
                window.requestAnimationFrame(() => trigger.current?.focus());
              }}
              className={`${buttonClass} border border-encre/20 text-encre`}
            >
              Annuler
            </button>
          </div>
        </section>
      )}
    </div>
  );
}
