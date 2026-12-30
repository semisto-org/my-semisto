import { useEffect, useMemo, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useNavigate, useSearchParams } from "react-router";
import { ApiError } from "../../../api/client";
import {
  useCreateContact,
  useContactForm,
  useEditContact,
  type ContactForm,
  type NewContact,
} from "../../../api/academyContact";
import { useCreateContactCrm, useEditContactCrm } from "../../../api/contacts";
import { VatField } from "../../../ui/VatField";
import { textInHtml } from "../../../api/projectMessage";
import { DocumentEditor } from "../../messaging/RichEditor";
import { sendFile } from "../../../api/directUpload";
import { sanitize, keepableBody } from "../../messaging/rich";
import { button as buttonClass, card as cardClass, focus, useLens } from "../directory/Layout";
import { BookedAccess, Ariane, AcademyTabs } from "./Shared";

// « Nouveau contact » et « Ajouter un·e formateur·rice », d'après l'écran v1
// `/academio/contacts/new` (`contacts/_form`) : les mêmes champs, l'étiquette
// « academy » posée d'office (et « formateur·rice » depuis les Formateur·rices),
// la recherche restée sans résultat reprise dans le champ qui lui correspond.
// Le n° de TVA se contrôle pendant la frappe et, valable, va chercher le nom
// et l'adresse du siège dans VIES (et Peppol), comme en v1. Les organisations
// liées se posent à la modification.
//
// Le même formulaire sert « Modifier le contact » (`Edit`, écran v1
// `/academio/contacts/:id/edit`) : tous les champs pré-remplis, les notes dans
// l'éditeur riche, et pour une personne ses organisations liées.

type Fields = Required<Omit<NewContact, "notes" | "organisation_ids" | "new_organisation_names">> & { notes: string };

const EMPTY: Fields = {
  kind: "person",
  organisation_name: "",
  first_name: "",
  last_name: "",
  email: "",
  phone: "",
  tag_list: "",
  vat_number: "",
  street: "",
  postal_code: "",
  city: "",
  country: "",
  linkedin_url: "",
  website_url: "",
  region: "",
  internship_invited: false,
  send_internship_invitation: false,
  notes: "",
};

// L'ordre des champs à l'écran : la première erreur dans cet ordre prend le focus.
const ORDER: (keyof Fields | "new_organisation_names")[] = [
  "kind",
  "organisation_name",
  "website_url",
  "first_name",
  "last_name",
  "email",
  "phone",
  "vat_number",
  "street",
  "postal_code",
  "city",
  "country",
  "linkedin_url",
  "region",
  "internship_invited",
  "send_internship_invitation",
  "tag_list",
  "new_organisation_names",
  "notes",
];

// Les champs qu'un seul type de contact affiche.
const ORGANISATION_FIELDS: (keyof NewContact)[] = ["organisation_name", "website_url"];
const PERSON_FIELDS: (keyof NewContact)[] = [
  "first_name",
  "last_name",
  "linkedin_url",
  "region",
  "internship_invited",
  "send_internship_invitation",
  "new_organisation_names",
];

export function New() {
  const lens = useLens();
  const [params] = useSearchParams();
  const query = useContactForm(params, lens === true);
  const refuse = lens === false || (query.error instanceof ApiError && query.error.status === 403);
  const d = query.data;
  const trainer = params.get("role") === "facilitator";
  const title = d?.titre ?? (trainer ? "Ajouter un·e formateur·rice" : "Nouveau contact");
  const back = d?.retour ?? (trainer ? { libelle: "Formateur·rices", url: "/app/academy/directory/trainers" } : { libelle: "Réseau Academy", url: "/app/academy/directory/network" });

  return (
    <div className="flex min-w-0 max-w-page flex-col gap-6">
      <Ariane etapes={[back]} courant={title} />
      {refuse ? (
        <BookedAccess />
      ) : query.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du formulaire…
        </p>
      ) : query.isError && !d ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger le formulaire.</p>
          <button type="button" onClick={() => void query.refetch()} className={`${buttonClass} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : d ? (
        <>
          <AcademyTabs onglets={d.onglets} />
          <div>
            <h1 className="m-0 text-[clamp(1.8rem,6vw,2.6rem)] font-black leading-tight">
              {d.titre}
            </h1>
            <p className="m-0 mt-1.5 max-w-xl text-sm text-encre-douce">{d.aide}</p>
          </div>
          <Form d={d} />
        </>
      ) : null}
    </div>
  );
}

// `lentille` : le formulaire écrit par l'API de l'Academy (par défaut) ou par
// celle de la lentille Contacts, où les notes s'écrivent dans l'éditeur riche
// dès la création.
export function Form({ d, lentille: lens = "academy" }: { d: ContactForm; lentille?: "academy" | "contacts" }) {
  const editing = d.contact_id !== undefined;
  const crm = lens === "contacts";
  const richNotes = editing || crm;
  const [v, setV] = useState<Fields>({ ...EMPTY, ...d.valeurs });
  const notesHtml = useRef(d.notes_source_html ?? d.notes_html ?? "");
  const rich = useMemo(() => d.notes_editable ?? keepableBody(d.notes_html ?? ""), [d.notes_editable, d.notes_html]);
  const [linked, setLinked] = useState<number[]>(d.organisations_liees ?? []);
  const [news, setNews] = useState("");
  const [filter, setFilter] = useState("");
  const [errors, setErrors] = useState<Record<string, string[]>>({});
  const [general, setGeneral] = useState<string[]>([]);
  const [toFocus, setToFocus] = useState(false);
  const createAcademy = useCreateContact();
  const editAcademy = useEditContact(d.contact_id ?? 0);
  const createCrm = useCreateContactCrm();
  const editCrm = useEditContactCrm(d.contact_id ?? 0);
  const create = crm ? createCrm : createAcademy;
  const edit = crm ? editCrm : editAcademy;
  const inProgress = editing ? edit.isPending : create.isPending;
  const navigate = useNavigate();
  const summary = useRef<HTMLDivElement>(null);
  const person = v.kind === "person";

  const set = <K extends keyof Fields>(key: K, value: Fields[K]) => setV((before) => ({ ...before, [key]: value }));

  // Après un refus : le focus va au premier champ fautif, sinon au résumé.
  useEffect(() => {
    if (!toFocus) return;
    setToFocus(false);
    const key = ORDER.find((c) => errors[c]?.length);
    const field = key && document.getElementById(`contact-${key}`);
    (field instanceof HTMLElement ? field : summary.current)?.focus();
  }, [toFocus, errors]);

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (inProgress) return;
    setErrors({});
    setGeneral([]);
    const body: NewContact = { ...v, notes: v.notes.trim() ? textInHtml(v.notes) : "" };
    if (richNotes) {
      // Des notes que l'éditeur ne sait pas garder ne repartent pas.
      if (rich) body.notes = notesHtml.current;
      else delete body.notes;
    }
    if (editing && person) Object.assign(body, { organisation_ids: linked, new_organisation_names: news });
    // Les champs d'une personne ne partent pas pour une organisation, et
    // inversement : ils restent tels qu'en base, comme en v1 (l'écran ne les
    // montre pas, il ne les efface pas non plus).
    (person ? ORGANISATION_FIELDS : PERSON_FIELDS).forEach((c) => delete body[c]);
    (editing ? edit : create).mutate(body, {
      onSuccess: (r) => navigate(r.contact.url.replace(/^\/app/, ""), { state: { message: r.message } }),
      onError: (err) => {
        const details = err instanceof ApiError ? (err.details as { error?: { messages?: string[]; champs?: Record<string, string[]> } }).error : undefined;
        if (err instanceof ApiError && err.status === 422 && details) {
          const fields = details.champs ?? {};
          // Une erreur sur un champ absent de l'écran (celui de l'autre type de
          // contact, ou un champ sans case ici) se lit dans le résumé.
          const poster = (c: string) => (ORDER as string[]).includes(c) && !(person ? ORGANISATION_FIELDS : PERSON_FIELDS).includes(c as keyof NewContact);
          const known = Object.fromEntries(Object.entries(fields).filter(([c]) => poster(c)));
          const other = Object.entries(fields)
            .filter(([c]) => !poster(c))
            .flatMap(([, m]) => m);
          setErrors(known);
          setGeneral(Object.keys(known).length || other.length ? other : (details.messages ?? []));
        } else {
          setGeneral([editing ? "Le contact n'a pas pu être enregistré. Ce que tu as saisi est gardé." : "Le contact n'a pas pu être créé. Ce que tu as saisi est gardé."]);
        }
        setToFocus(true);
      },
    });
  };

  const nbErrors = Object.values(errors).flat().length + general.length;

  return (
    <form onSubmit={send} noValidate className={`${cardClass} flex max-w-2xl flex-col gap-4 p-5 sm:p-6`} aria-label={d.titre}>
      {nbErrors > 0 && (
        <div ref={summary} tabIndex={-1} role="alert" className={`rounded-lg border border-alerte/30 bg-tuile-rose p-3 text-sm text-ton-erreur ${focus}`}>
          <p className="m-0 font-bold">{editing ? "Le contact n'est pas enregistré" : "Le contact n'est pas créé"} : corrige ce qui est indiqué.</p>
          {general.length > 0 && (
            <ul className="m-0 mt-1 pl-5">
              {general.map((m) => (
                <li key={m}>{m}</li>
              ))}
            </ul>
          )}
        </div>
      )}

      <Field id="kind" libelle="Type de contact" erreurs={errors}>
        {(aria) => (
          <select id="contact-kind" value={v.kind} onChange={(e) => set("kind", e.target.value as Fields["kind"])} className={entryClass} {...aria}>
            <option value="person">Personne</option>
            <option value="organisation">Organisation</option>
          </select>
        )}
      </Field>

      {person ? (
        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
          <Text id="first_name" libelle="Prénom" v={v} set={set} erreurs={errors} autoComplete="given-name" />
          <Text id="last_name" libelle="Nom" v={v} set={set} erreurs={errors} autoComplete="family-name" />
        </div>
      ) : (
        <>
          <Text id="organisation_name" libelle="Organisation" v={v} set={set} erreurs={errors} autoComplete="organization" />
          <Text id="website_url" libelle="Site web" type="url" v={v} set={set} erreurs={errors} autoComplete="url" placeholder="https://…" aide="Son logo se cherche sur ce site, tout seul." />
        </>
      )}
      <Text id="email" libelle="Email" type="email" v={v} set={set} erreurs={errors} autoComplete="email" />
      <Text id="phone" libelle="Téléphone" type="tel" v={v} set={set} erreurs={errors} autoComplete="tel" />
      <VatField v={v} set={set} erreurs={errors} personne={person} base={crm ? "/my/contacts" : "/my/academy/contacts"} />

      <fieldset className="m-0 flex min-w-0 flex-col gap-3 border-0 p-0">
        <legend className="mb-1 p-0 text-sm font-bold text-encre">Adresse de facturation</legend>
        <Text id="street" libelle="Rue et numéro" v={v} set={set} erreurs={errors} autoComplete="street-address" />
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-[8rem_minmax(0,1fr)_6rem]">
          <Text id="postal_code" libelle="Code postal" v={v} set={set} erreurs={errors} autoComplete="postal-code" />
          <Text id="city" libelle="Localité" v={v} set={set} erreurs={errors} autoComplete="address-level2" />
          <Text id="country" libelle="Pays" v={v} set={set} erreurs={errors} maxLength={2} placeholder="BE" autoComplete="country" />
        </div>
      </fieldset>

      {person && (
        <>
          <Text id="linkedin_url" libelle="Adresse du profil LinkedIn" type="url" v={v} set={set} erreurs={errors} placeholder="https://www.linkedin.com/in/…" />
          <Text id="region" libelle="Région" v={v} set={set} erreurs={errors} />
          <Checkbox
            id="internship_invited"
            libelle="Activer la possibilité de marquer son intérêt pour un stage"
            aide="La personne trouve une section « Stage » dans son profil My Semisto (connexion avec cette adresse e-mail) et peut s'y rendre disponible."
            v={v}
            set={set}
            erreurs={errors}
          />
          <Checkbox
            id="send_internship_invitation"
            libelle="Envoyer l'e-mail d'invitation à la personne"
            aide="Seulement si la case ci-dessus est cochée. L'e-mail contient un bouton qui la connecte directement à son profil My Semisto. Cocher à nouveau plus tard renvoie l'e-mail."
            v={v}
            set={set}
            erreurs={errors}
          />
        </>
      )}

      <Text id="tag_list" libelle="Étiquettes" v={v} set={set} erreurs={errors} aide="Étiquettes séparées par des virgules" list="etiquettes-du-hub" />
      <datalist id="etiquettes-du-hub">
        {d.etiquettes_du_hub.map((t) => (
          <option key={t} value={t} />
        ))}
      </datalist>

      {editing && person && d.organisations && (
        <Organisations
          organisations={d.organisations}
          liees={linked}
          setLinked={setLinked}
          filtre={filter}
          setFilter={setFilter}
          news={news}
          setNews={setNews}
          erreurs={errors}
        />
      )}

      {richNotes ? (
        <div className="flex min-w-0 flex-col gap-1">
          <span id="contact-notes-libelle" className="text-sm font-bold text-encre">
            Notes
          </span>
          {rich ? (
            <DocumentEditor
                id="contact-notes"
                label="Notes"
                labelledBy="contact-notes-libelle"
                initial={d.notes_source_html ?? d.notes_html ?? ""}
                upload={(f) => sendFile(f, { hubId: null })}
                onChange={(html) => {
                  notesHtml.current = html;
                }}
              />
          ) : (
            <>
              <div
                role="group"
                aria-labelledby="contact-notes-libelle"
                className="break-words rounded-lg border border-encre/10 bg-fond-vide/60 px-3 py-2 text-[15px] text-encre"
                dangerouslySetInnerHTML={{ __html: sanitize(d.notes_html ?? "", true) }}
              />
              <p className="m-0 text-xs text-texte-discret">
                Ces notes portent un élément que cet écran ne sait pas garder (une vidéo ou un cadre intégré) : elles restent telles quelles.
              </p>
            </>
          )}
        </div>
      ) : (
        <Field id="notes" libelle="Notes" erreurs={errors} aide="Une ligne vide sépare les paragraphes.">
          {(aria) => <textarea id="contact-notes" rows={4} value={v.notes} onChange={(e) => set("notes", e.target.value)} className={entryClass} {...aria} />}
        </Field>
      )}

      <div>
        <button type="submit" aria-disabled={inProgress || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {editing ? (inProgress ? "Enregistrement…" : "Enregistrer") : inProgress ? "Création…" : "Créer le contact"}
        </button>
        <p role="status" className="sr-only">
          {inProgress ? (editing ? "Enregistrement du contact…" : "Création du contact…") : ""}
        </p>
      </div>
    </form>
  );
}

// Les organisations liées d'une personne (`contacts/_form`, à la modification) :
// des cases à cocher, filtrables quand elles sont nombreuses (les cochées
// restent visibles), et les noms des organisations à créer.
//
// « Les cochées » sont celles du moment où le filtre a changé, pas celles de
// l'instant : décocher une organisation qui ne correspond pas au filtre ne la
// fait pas disparaître sous le focus (qui tomberait sur le body). Elle s'en va
// au prochain changement du filtre.
function Organisations({
  organisations,
  liees: linked,
  setLinked,
  filtre: filter,
  setFilter,
  news,
  setNews,
  erreurs: errors,
}: {
  organisations: { id: number; nom: string }[];
  liees: number[];
  setLinked: (ids: number[]) => void;
  filtre: string;
  setFilter: (s: string) => void;
  news: string;
  setNews: (s: string) => void;
  erreurs: Record<string, string[]>;
}) {
  const [kept, setKept] = useState<number[]>(linked);
  const q = filter.trim().toLowerCase();
  const visible = q ? organisations.filter((o) => o.nom.toLowerCase().includes(q) || kept.includes(o.id)) : organisations;
  const mistakes = [...(errors.organisation_ids ?? []), ...(errors.new_organisation_names ?? [])];
  return (
    <fieldset className="m-0 flex min-w-0 flex-col gap-2 border-0 p-0" aria-describedby="organisations-compte">
      <legend className="mb-1 p-0 text-sm font-bold text-encre">Organisations liées</legend>
      <p id="organisations-compte" className="m-0 text-xs text-texte-discret" aria-live="polite">
        {linked.length === 0 ? "Aucune organisation liée." : linked.length === 1 ? "1 organisation liée." : `${linked.length} organisations liées.`}
      </p>
      {organisations.length > 8 && (
        <div className="flex min-w-0 flex-col gap-1">
          <label htmlFor="contact-filtre-organisations" className="text-sm font-bold text-encre">
            Filtrer les organisations
          </label>
          <input
            id="contact-filtre-organisations"
            type="search"
            value={filter}
            onChange={(e) => {
              setFilter(e.target.value);
              setKept(linked);
            }}
            className={entryClass}
          />
        </div>
      )}
      {organisations.length === 0 ? (
        <p className="m-0 text-sm text-texte-discret">Aucune organisation dans le hub pour l'instant.</p>
      ) : visible.length === 0 ? (
        <p className="m-0 text-sm text-texte-discret">Aucune organisation ne correspond.</p>
      ) : (
        <ul className="m-0 grid max-h-72 list-none grid-cols-1 gap-x-4 overflow-y-auto p-0 sm:grid-cols-2">
          {visible.map((o) => (
            <li key={o.id}>
              <label htmlFor={`organisation-${o.id}`} className="flex min-h-11 cursor-pointer items-center gap-3 text-[15px] text-encre">
                <input
                  id={`organisation-${o.id}`}
                  type="checkbox"
                  checked={linked.includes(o.id)}
                  onChange={(e) => setLinked(e.target.checked ? [...linked, o.id] : linked.filter((x) => x !== o.id))}
                  className={`h-5 w-5 flex-none ${focus}`}
                />
                <span className="min-w-0 [overflow-wrap:anywhere]">{o.nom}</span>
              </label>
            </li>
          ))}
        </ul>
      )}
      <div className="flex min-w-0 flex-col gap-1">
        <label htmlFor="contact-new_organisation_names" className="text-sm font-bold text-encre">
          Nouvelles organisations
        </label>
        <input
          id="contact-new_organisation_names"
          value={news}
          onChange={(e) => setNews(e.target.value)}
          aria-describedby={["aide-new_organisation_names", mistakes.length > 0 && "erreur-new_organisation_names"].filter(Boolean).join(" ")}
          aria-invalid={mistakes.length > 0 ? true : undefined}
          className={entryClass}
        />
        <p id="aide-new_organisation_names" className="m-0 text-xs text-texte-discret">
          Noms séparés par des virgules : chacune est créée dans le hub et liée à la personne.
        </p>
        {mistakes.length > 0 && (
          <p id="erreur-new_organisation_names" className="m-0 text-sm font-bold text-alerte">
            {mistakes.join(" ")}
          </p>
        )}
      </div>
    </fieldset>
  );
}

const entryClass = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 py-2 text-base sm:text-[15px] aria-[invalid=true]:border-alerte ${focus}`;

type Aria = { "aria-invalid"?: true; "aria-describedby"?: string };

function Field({ id, libelle: label, erreurs: errors, aide: help, children }: { id: string; libelle: string; erreurs: Record<string, string[]>; aide?: string; children: (aria: Aria) => ReactNode }) {
  const mistakes = errors[id] ?? [];
  const described = [help && `aide-${id}`, mistakes.length > 0 && `erreur-${id}`].filter(Boolean).join(" ");
  return (
    <div className="flex min-w-0 flex-col gap-1">
      <label htmlFor={`contact-${id}`} className="text-sm font-bold text-encre">
        {label}
      </label>
      {children({ "aria-invalid": mistakes.length > 0 ? true : undefined, "aria-describedby": described || undefined })}
      {help && (
        <p id={`aide-${id}`} className="m-0 text-xs text-texte-discret">
          {help}
        </p>
      )}
      {mistakes.length > 0 && (
        <p id={`erreur-${id}`} className="m-0 text-sm font-bold text-alerte">
          {mistakes.join(" ")}
        </p>
      )}
    </div>
  );
}

type FieldProps = {
  id: Exclude<keyof Fields, "internship_invited" | "send_internship_invitation" | "kind">;
  libelle: string;
  v: Fields;
  set: <K extends keyof Fields>(key: K, value: Fields[K]) => void;
  erreurs: Record<string, string[]>;
  aide?: string;
  type?: string;
  autoComplete?: string;
  placeholder?: string;
  maxLength?: number;
  list?: string;
};

function Text({ id, libelle: label, v, set, erreurs: errors, aide: help, type = "text", ...remainder }: FieldProps) {
  return (
    <Field id={id} libelle={label} erreurs={errors} aide={help}>
      {(aria) => <input id={`contact-${id}`} type={type} value={v[id]} onChange={(e) => set(id, e.target.value)} className={entryClass} {...remainder} {...aria} />}
    </Field>
  );
}

function Checkbox({
  id,
  libelle: label,
  aide: help,
  v,
  set,
  erreurs: errors,
}: {
  id: "internship_invited" | "send_internship_invitation";
  libelle: string;
  aide: string;
  v: Fields;
  set: <K extends keyof Fields>(key: K, value: Fields[K]) => void;
  erreurs: Record<string, string[]>;
}) {
  const mistakes = errors[id] ?? [];
  return (
    <div className="flex min-w-0 flex-col gap-1">
      <label htmlFor={`contact-${id}`} className="flex min-h-11 cursor-pointer items-start gap-3 text-sm font-bold text-encre">
        <input
          id={`contact-${id}`}
          type="checkbox"
          checked={v[id]}
          onChange={(e) => set(id, e.target.checked)}
          aria-describedby={[`aide-${id}`, mistakes.length > 0 && `erreur-${id}`].filter(Boolean).join(" ")}
          aria-invalid={mistakes.length > 0 ? true : undefined}
          className={`mt-0.5 h-5 w-5 flex-none ${focus}`}
        />
        <span>{label}</span>
      </label>
      <p id={`aide-${id}`} className="m-0 pl-8 text-xs text-texte-discret">
        {help}
      </p>
      {mistakes.length > 0 && (
        <p id={`erreur-${id}`} className="m-0 pl-8 text-sm font-bold text-alerte">
          {mistakes.join(" ")}
        </p>
      )}
    </div>
  );
}
