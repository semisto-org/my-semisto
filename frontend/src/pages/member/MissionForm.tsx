import { useId, useMemo, useRef, useState, type ChangeEvent } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { sendFile } from "../../api/directUpload";
import {
  useSaveMission,
  useMissionForm,
  type MissionBody,
  type MissionForm as Form,
} from "../../api/missionCoordination";
import { notebookRefusal } from "../../api/notebooks";
import { useAlertText } from "../../lib/announce";
import { initialFailure } from "../../ui/Failure";
import { Breadcrumb } from "../../ui/Navigation";
import { SearchableList } from "../../ui/SearchableList";
import { DocumentEditor, type EditorHandle } from "../messaging/RichEditor";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import { field as fieldClass, fieldError as fieldErrorClass, lightPill as lightPillClass, fullPill as fullPillClass, useFocusAfterRender } from "./notebooksShared";
import { Failure, memberRefusal } from "./Missions";

// Publier ou corriger une mission des Food Forest Heroes (admins du hub), d'après
// la v1 (my_semisto/missions/new et edit, partiel _form) : le hub, le titre, la
// description, le chantier, le statut, la durée et les dates, les places et le
// temps prévu, le lieu, le référent (et le référent par défaut du hub), le
// « premier pas », les résultats, les indicateurs d'impact et les photos
// légendées. Les listes envoyées remplacent les listes : ce qu'on retire ici
// est supprimé, comme en v1.

type Row<T> = T & { cle: string };
type Result = Row<{ id?: number; title: string; achieved: boolean }>;
type Indicator = Row<{ id?: number; name: string; unit: string; target: string; value: string }>;
type Photo = Row<{ id?: number; caption: string; url: string | null; signedId?: string; envoi?: "en_cours" | "echec" }>;

let counter = 0;
const newKey = () => `ligne-${++counter}`;

const inString = (n: number | null | undefined) => (n === null || n === undefined ? "" : String(n).replace(".", ","));

const badgeClass =
  "inline-flex min-h-11 cursor-pointer items-center gap-2 rounded-full border border-encre/10 px-4 text-sm text-encre-douce has-[:checked]:border-prune has-[:checked]:bg-tuile-lavande has-[:checked]:text-encre has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-prune";

export function MissionForm() {
  const { id = null } = useParams();
  const query = useMissionForm(id);
  const h1 = useRef<HTMLHeadingElement>(null);
  useFocusToArrival(query.data ? "formulaire" : initialFailure(query) ? "echec" : null, h1);
  const code = query.error instanceof ApiError ? query.error.code : null;
  const heading = id ? "Modifier la mission" : "Nouvelle mission";

  return (
    <div className="mx-auto flex min-w-0 max-w-3xl flex-col gap-4 pb-10" data-testid="mission-formulaire">
      <Breadcrumb
        items={
          id
            ? [
                { libelle: "Accueil", to: "/" },
                { libelle: "Missions", to: "/member/missions" },
                { libelle: "Mission", to: `/member/missions/${id}` },
                { libelle: heading },
              ]
            : [{ libelle: "Accueil", to: "/" }, { libelle: "Missions", to: "/member/missions" }, { libelle: heading }]
        }
      />
      <header className="flex flex-col gap-1">
        <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(1.9rem,5vw,2.5rem)] font-black leading-tight text-encre focus:outline-none">
          {heading}
        </h1>
        <p className="m-0 text-encre-douce">
          Une mission claire donne envie : un titre parlant, ce qu'on attend, le temps que ça demande, et une ou deux photos.
        </p>
      </header>
      {query.data ? (
        <Body key={query.data.mission.id ?? "new"} f={query.data} id={id} />
      ) : query.error instanceof ApiError && query.error.status === 404 && code !== "no_member" ? (
        <p className="m-0 rounded-2xl border border-encre/10 bg-white p-5 text-encre-douce" data-testid="mission-formulaire-refus">
          Seuls les admins du hub peuvent publier ou corriger une mission.
        </p>
      ) : initialFailure(query) ? (
        (memberRefusal(code) ?? <Failure quoi="le formulaire" reread={() => query.refetch()} inProgress={query.isFetching} attempt={query.errorUpdateCount} />)
      ) : (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du formulaire…
        </p>
      )}
    </div>
  );
}

function Body({ f, id }: { f: Form; id: string | null }) {
  const m = f.mission;
  const uid = useId();
  const navigate = useNavigate();
  const save = useSaveMission(id);
  const [alert, setAlert, alertKey] = useAlertText();
  const { lier: link, focus } = useFocusAfterRender<"alerte">();
  const editor = useRef<EditorHandle>(null);
  const description = useRef(m.description_html);

  const [hub, setHub] = useState(m.hub_id);
  const [heading, setTitle] = useState(m.title);
  const [category, setCategory] = useState(m.category ?? "");
  const [status, setStatus] = useState(m.status);
  const [duration, setDuration] = useState(m.duration_kind);
  const [start, setStart] = useState(m.starts_on ?? "");
  const [end, setEnd] = useState(m.ends_on ?? "");
  const [seats, setSeats] = useState(String(m.places));
  const [envelope, setEnvelope] = useState(inString(m.hours_envelope));
  const [venueType, setVenueType] = useState(m.location_kind);
  const [venue, setVenue] = useState(m.location);
  const [lead, setLead] = useState<number | null>(m.referent_id);
  // Comme la v1 : cochée d'office quand le référent est déjà le défaut du hub.
  const [defaultCheckmark, setLeadByDefault] = useState<boolean | null>(null);
  const [firstNot, setFirstNot] = useState(m.first_step);
  const [results, setResults] = useState<Result[]>(() =>
    m.outcomes.length > 0 ? m.outcomes.map((o) => ({ ...o, cle: newKey() })) : [{ cle: newKey(), title: "", achieved: false }],
  );
  const [indicators, setIndicators] = useState<Indicator[]>(() =>
    m.indicators.map((i) => ({ cle: newKey(), id: i.id, name: i.name, unit: i.unit, target: inString(i.target), value: inString(i.value) })),
  );
  const [photos, setPhotos] = useState<Photo[]>(() => m.photos.map((p) => ({ cle: newKey(), id: p.id, caption: p.caption, url: p.url })));
  const [errors, setErrors] = useState<Record<string, string>>({});

  const leads = useMemo(
    () => [{ valeur: "", libelle: "Aucun pour l'instant" }, ...f.candidates.filter((c) => c.hub_id === hub).map((c) => ({ valeur: String(c.id), libelle: c.name }))],
    [f.candidates, hub],
  );
  const hubs = useMemo(() => f.hubs.map((h) => ({ valeur: String(h.id), libelle: h.name })), [f.hubs]);
  const byDefault = f.default_referents[String(hub)];
  const leadByDefault = defaultCheckmark ?? (lead !== null && lead === byDefault?.id);

  const errorField = (name: string) => errors[name];
  const described = (name: string, help?: boolean) => [help ? `${uid}-${name}-aide` : null, errorField(name) ? `${uid}-${name}-erreur` : null].filter(Boolean).join(" ") || undefined;
  const error = (name: string) =>
    errorField(name) ? (
      <p id={`${uid}-${name}-erreur`} className={fieldErrorClass}>
        {errorField(name)}
      </p>
    ) : null;

  const changeHub = (value: string) => {
    const fresh = Number(value);
    setHub(fresh);
    // Le référent choisi doit être de ce hub ; sinon, le référent par défaut du hub.
    if (lead && !f.candidates.some((c) => c.id === lead && c.hub_id === fresh)) setLead(f.default_referents[value]?.id ?? null);
    else if (!lead && !id) setLead(f.default_referents[value]?.id ?? null);
  };

  const chosenPhoto = async (key: string, e: ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file) return;
    setPhotos((l) => l.map((p) => (p.cle === key ? { ...p, url: URL.createObjectURL(file), envoi: "en_cours" } : p)));
    try {
      const signedId = await sendFile(file, { hubId: hub, usage: "mission_photo" });
      setPhotos((l) => l.map((p) => (p.cle === key ? { ...p, signedId, envoi: undefined } : p)));
    } catch {
      setPhotos((l) => l.map((p) => (p.cle === key ? { ...p, signedId: undefined, envoi: "echec" } : p)));
    }
  };

  const submit = async () => {
    if (save.isPending) return;
    setAlert(null);
    if (!heading.trim()) {
      setErrors({ title: "Indique le titre de la mission." });
      document.getElementById(`${uid}-title`)?.focus();
      return;
    }
    if (photos.some((p) => p.envoi === "en_cours")) {
      setAlert("Une photo est encore en cours d'envoi. Patiente un instant, puis enregistre.");
      focus("alerte");
      return;
    }
    if (photos.some((p) => p.envoi === "echec")) {
      setAlert("Une photo n'est pas partie. Retire-la ou choisis-la de nouveau.");
      focus("alerte");
      return;
    }
    setErrors({});
    const body: MissionBody = {
      mission: {
        ...(id ? {} : { hub_id: hub }),
        title: heading,
        description_html: description.current,
        status: status,
        category: category || null,
        duration_kind: duration,
        starts_on: start || null,
        ends_on: end || null,
        places: seats,
        hours_envelope: envelope.trim() ? envelope.trim().replace(",", ".") : null,
        location_kind: venueType,
        location: venue,
        first_step: firstNot,
        referent_id: lead,
        outcomes: results.map(({ id: rid, title, achieved }) => ({ id: rid, title, achieved })),
        indicators: indicators.map((i) => ({
          id: i.id,
          name: i.name,
          unit: i.unit,
          target: i.target.trim() ? i.target.trim().replace(",", ".") : null,
          value: i.value.trim() ? i.value.trim().replace(",", ".") : "0",
        })),
        photos: photos.filter((p) => p.id || p.signedId).map((p) => ({ id: p.id, caption: p.caption, image: p.signedId })),
      },
      default_referent: leadByDefault,
    };
    try {
      const r = await save.mutateAsync(body);
      navigate(`/member/missions/${r.mission.id}`, { state: { message: r.notice } });
    } catch (e) {
      const refusal = notebookRefusal(e, "La mission n'a pas pu être enregistrée. Réessaie.");
      const own: Record<string, string> = {};
      for (const [key, message] of Object.entries(refusal.champs)) if (key in FIELDS) own[key] = message;
      setErrors(own);
      const first = Object.keys(FIELDS).find((c) => own[c]);
      if (first === "description") editor.current?.focus();
      else if (first) document.getElementById(`${uid}-${FIELDS[first]}`)?.focus();
      // Le message complet reste dit, même quand un champ le porte déjà : une
      // erreur sur un résultat ou une photo n'a pas de champ unique.
      setAlert(refusal.message);
      if (!first) focus("alerte");
    }
  };

  return (
    <form
      noValidate
      className="flex min-w-0 flex-col gap-6 rounded-2xl border border-encre/10 bg-white p-5 md:p-6"
      data-testid="mission-form"
      onSubmit={(e) => {
        e.preventDefault();
        void submit();
      }}
    >
      {alert && (
        <p key={alertKey} ref={link("alerte")} tabIndex={-1} role="alert" className="m-0 rounded-xl bg-tuile-rose px-4 py-3 text-sm font-semibold text-ton-erreur focus:outline-none" data-testid="mission-errors">
          {alert}
        </p>
      )}

      {!id && f.hubs.length > 1 && (
        <SearchableList
          etiquette="Hub"
          visibleLabel="text-sm font-semibold text-encre"
          options={hubs}
          valeur={String(hub)}
          onChoose={changeHub}
          inputId={`${uid}-hub`}
          testId="mission-hub"
        />
      )}

      <div>
        <label htmlFor={`${uid}-title`} className="mb-1 block text-sm font-semibold text-encre">
          Titre <span aria-hidden="true">*</span>
        </label>
        <input
          id={`${uid}-title`}
          className={fieldClass}
          value={heading}
          maxLength={120}
          required
          placeholder="Ex. Coordonner Semisto Experience aux Jardins d'ici"
          aria-invalid={errorField("title") ? true : undefined}
          aria-describedby={described("title")}
          onChange={(e) => setTitle(e.target.value)}
          data-testid="mission-title-input"
        />
        {error("title")}
      </div>

      <div>
        <p id={`${uid}-description-libelle`} className="m-0 mb-1 text-sm font-semibold text-encre">
          Description
        </p>
        <DocumentEditor
          ref={editor}
          id={`${uid}-description`}
          label="Description"
          labelledBy={`${uid}-description-libelle`}
          describedBy={described("description", true)}
          invalid={!!errorField("description")}
          initial={m.description_html}
          onChange={(html) => {
            description.current = html;
          }}
        />
        <p id={`${uid}-description-aide`} className="m-0 mt-1 text-xs text-texte-discret">
          Le contexte, ce que fera la personne, avec qui, ce qu'elle y gagnera.
        </p>
        {error("description")}
      </div>

      <div className="grid gap-4 sm:grid-cols-2">
        <div>
          <label htmlFor={`${uid}-category`} className="mb-1 block text-sm font-semibold text-encre">
            Chantier
          </label>
          <select id={`${uid}-category`} className={fieldClass} value={category} aria-invalid={errorField("category") ? true : undefined} aria-describedby={described("category")} onChange={(e) => setCategory(e.target.value)} data-testid="mission-category-input">
            <option value="">Choisir un chantier</option>
            {f.categories.map((c) => (
              <option key={c.key} value={c.key}>
                {c.label}
              </option>
            ))}
          </select>
          {error("category")}
        </div>
        <div>
          <label htmlFor={`${uid}-status`} className="mb-1 block text-sm font-semibold text-encre">
            Statut
          </label>
          <select id={`${uid}-status`} className={fieldClass} value={status} aria-invalid={errorField("status") ? true : undefined} aria-describedby={described("status")} onChange={(e) => setStatus(e.target.value)} data-testid="mission-status-input">
            {f.statuses.map((s) => (
              <option key={s.key} value={s.key}>
                {s.label}
              </option>
            ))}
          </select>
          {error("status")}
        </div>
      </div>

      <fieldset className="m-0 min-w-0 border-0 p-0">
        <legend className="mb-2 p-0 text-sm font-semibold text-encre">Durée</legend>
        <div className="flex flex-wrap gap-2" data-testid="mission-duration-kind">
          {f.duration_kinds.map((k) => (
            <label key={k.key} className={badgeClass}>
              <input type="radio" name={`${uid}-duree`} className="sr-only" checked={duration === k.key} onChange={() => setDuration(k.key)} />
              {k.label}
            </label>
          ))}
        </div>
        <div className="mt-3 grid gap-4 sm:grid-cols-2">
          <div>
            <label htmlFor={`${uid}-starts_on`} className="mb-1 block text-sm font-semibold text-encre">
              Début
            </label>
            <input id={`${uid}-starts_on`} type="date" className={fieldClass} value={start} aria-invalid={errorField("starts_on") ? true : undefined} aria-describedby={described("starts_on")} onChange={(e) => setStart(e.target.value)} />
            {error("starts_on")}
          </div>
          <div>
            <label htmlFor={`${uid}-ends_on`} className="mb-1 block text-sm font-semibold text-encre">
              Fin
            </label>
            <input id={`${uid}-ends_on`} type="date" className={fieldClass} value={end} aria-invalid={errorField("ends_on") ? true : undefined} aria-describedby={described("ends_on", true)} onChange={(e) => setEnd(e.target.value)} />
            <p id={`${uid}-ends_on-aide`} className="m-0 mt-1 text-xs text-texte-discret">
              Facultatif pour un rôle au long cours.
            </p>
            {error("ends_on")}
          </div>
        </div>
      </fieldset>

      <div className="grid gap-4 sm:grid-cols-2">
        <div>
          <label htmlFor={`${uid}-places`} className="mb-1 block text-sm font-semibold text-encre">
            Nombre de places
          </label>
          <input id={`${uid}-places`} type="number" min={1} max={f.limits.places} className={fieldClass} value={seats} aria-invalid={errorField("places") ? true : undefined} aria-describedby={described("places", true)} onChange={(e) => setSeats(e.target.value)} data-testid="mission-places-input" />
          <p id={`${uid}-places-aide`} className="m-0 mt-1 text-xs text-texte-discret">
            Combien de personnes peuvent porter la mission ensemble.
          </p>
          {error("places")}
        </div>
        <div>
          <label htmlFor={`${uid}-hours_envelope`} className="mb-1 block text-sm font-semibold text-encre">
            Temps prévu (heures)
          </label>
          <input id={`${uid}-hours_envelope`} inputMode="decimal" className={fieldClass} value={envelope} aria-invalid={errorField("hours_envelope") ? true : undefined} aria-describedby={described("hours_envelope", true)} onChange={(e) => setEnvelope(e.target.value)} data-testid="mission-envelope-input" />
          <p id={`${uid}-hours_envelope-aide`} className="m-0 mt-1 text-xs text-texte-discret">
            Par mois pour un rôle, au total pour une mission ponctuelle. Se partage entre les personnes assignées.
          </p>
          {error("hours_envelope")}
        </div>
      </div>

      <fieldset className="m-0 min-w-0 border-0 p-0">
        <legend className="mb-2 p-0 text-sm font-semibold text-encre">Lieu</legend>
        <div className="flex flex-wrap gap-2">
          {f.location_kinds.map((k) => (
            <label key={k.key} className={badgeClass}>
              <input type="radio" name={`${uid}-lieu-type`} className="sr-only" checked={venueType === k.key} onChange={() => setVenueType(k.key)} />
              {k.label}
            </label>
          ))}
        </div>
        <div className="mt-3">
          <label htmlFor={`${uid}-location`} className="mb-1 block text-sm font-semibold text-encre">
            Où ?
          </label>
          <input id={`${uid}-location`} className={fieldClass} value={venue} maxLength={120} placeholder="Ex. Jardins d'ici, Namur" aria-invalid={errorField("location") ? true : undefined} aria-describedby={described("location")} onChange={(e) => setVenue(e.target.value)} data-testid="mission-location-input" />
          {error("location")}
        </div>
      </fieldset>

      <div className="flex flex-col gap-2">
        <SearchableList
          etiquette="Référent"
          visibleLabel="text-sm font-semibold text-encre"
          options={leads}
          valeur={lead ? String(lead) : ""}
          onChoose={(v) => setLead(v ? Number(v) : null)}
          inputId={`${uid}-referent_id`}
          invalid={!!errorField("referent_id")}
          describedBy={described("referent_id", true)}
          testId="mission-referent"
        />
        <p id={`${uid}-referent_id-aide`} className="m-0 text-xs text-texte-discret" data-testid="mission-referent-hint">
          {byDefault
            ? `La personne qui accompagne les Heroes de cette mission et reçoit les « Ça m'intéresse ». Sans choix, c'est ${byDefault.name}, le référent par défaut du hub.`
            : "La personne qui accompagne les Heroes de cette mission et reçoit les « Ça m'intéresse »."}
        </p>
        {error("referent_id")}
        <label className="inline-flex min-h-11 items-center gap-2 text-sm text-encre">
          <input type="checkbox" className="size-5" checked={leadByDefault} onChange={(e) => setLeadByDefault(e.target.checked)} data-testid="mission-default-referent-input" />
          Référent par défaut des missions du hub
        </label>
      </div>

      <label className="inline-flex min-h-11 items-start gap-2 text-sm text-encre">
        <input type="checkbox" className="mt-0.5 size-5" checked={firstNot} onChange={(e) => setFirstNot(e.target.checked)} data-testid="mission-first-step-input" />
        <span>
          <span className="block font-semibold">Premier pas</span>
          <span className="block text-xs text-texte-discret">Une mission simple, idéale pour une première expérience. Elle apparaît en tête de liste.</span>
        </span>
      </label>

      <Rows
        legende="Résultats attendus"
        aide="Un ou plusieurs. Coche-les quand ils sont atteints."
        ajouter="Ajouter un résultat"
        testId="mission-outcomes-fieldset"
        lignes={results}
        setRows={setResults}
        vide={() => ({ cle: newKey(), title: "", achieved: false })}
        nom={(l, i) => l.title || `Résultat ${i + 1}`}
      >
        {(l, update, i) => (
          <>
            <label className="min-w-0 flex-1 basis-56">
              <span className="sr-only">Résultat {i + 1}</span>
              <input className={fieldClass} value={l.title} maxLength={200} placeholder="Ex. 3 visites guidées par mois" onChange={(e) => update({ title: e.target.value })} data-testid="mission-outcome-title" />
            </label>
            <label className="inline-flex min-h-11 items-center gap-2 text-sm text-encre">
              <input type="checkbox" className="size-5" checked={l.achieved} onChange={(e) => update({ achieved: e.target.checked })} data-testid="mission-outcome-achieved-box" />
              Atteint
            </label>
          </>
        )}
      </Rows>

      <Rows
        legende="Indicateurs d'impact (facultatif)"
        aide="Pour une mission qui se compte : arbres plantés, graines récoltées. Une mission de coordination n'en a pas besoin."
        ajouter="Ajouter un indicateur"
        testId="mission-indicators-fieldset"
        lignes={indicators}
        setRows={setIndicators}
        vide={() => ({ cle: newKey(), name: "", unit: "", target: "", value: "" })}
        nom={(l, i) => l.name || `Indicateur ${i + 1}`}
      >
        {(l: Indicator, update: (p: Partial<Indicator>) => void) => (
          <>
            <FieldIndicator libelle="Indicateur" valeur={l.name} example="Ex. Arbres plantés" onChange={(v) => update({ name: v })} wide />
            <FieldIndicator libelle="Unité" valeur={l.unit} example="Ex. arbres" onChange={(v) => update({ unit: v })} />
            <FieldIndicator libelle="Cible" valeur={l.target} onChange={(v) => update({ target: v })} decimal />
            <FieldIndicator libelle="Atteint" valeur={l.value} onChange={(v) => update({ value: v })} decimal />
          </>
        )}
      </Rows>

      <Rows
        legende="Photos"
        aide={`JPEG, PNG, WebP ou HEIC, 10 Mo maximum chacune. Une légende par photo ; la première sert de couverture. ${f.limits.max_photos} photos au plus.`}
        ajouter="Ajouter une photo"
        testId="mission-photos-fieldset"
        lignes={photos}
        setRows={setPhotos}
        vide={() => ({ cle: newKey(), caption: "", url: null })}
        nom={(l, i) => l.caption || `Photo ${i + 1}`}
        maximum={f.limits.max_photos}
      >
        {(l: Photo, update: (p: Partial<Photo>) => void, i: number) => (
          <>
            {l.url ? (
              <img src={l.url} alt="" className="size-16 flex-none rounded-lg object-cover" />
            ) : (
              <span className="size-16 flex-none rounded-lg bg-tuile-lavande" aria-hidden="true" />
            )}
            {!l.id && (
              <label className={`${lightPillClass} cursor-pointer has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-prune`}>
                {l.url ? "Changer la photo" : "Choisir une photo"}
                <input type="file" accept="image/jpeg,image/png,image/webp,image/heic,image/heif" className="sr-only" onChange={(e) => void chosenPhoto(l.cle, e)} data-testid="mission-photo-file" />
              </label>
            )}
            <label className="min-w-0 flex-1 basis-48">
              <span className="block text-xs text-texte-discret">Légende de la photo {i + 1}</span>
              <input className={fieldClass} value={l.caption} maxLength={200} placeholder="Ex. La grainothèque des Jardins d'ici" onChange={(e) => update({ caption: e.target.value })} data-testid="mission-photo-caption-input" />
            </label>
            {l.envoi === "en_cours" && (
              <span role="status" className="text-xs text-texte-discret">
                Envoi en cours…
              </span>
            )}
            {l.envoi === "echec" && <span className="text-xs font-semibold text-alerte">Cette photo n'est pas partie.</span>}
          </>
        )}
      </Rows>

      <div className="flex flex-wrap items-center gap-3 border-t border-encre/7 pt-5">
        <button type="submit" aria-disabled={save.isPending || undefined} className={fullPillClass} data-testid="mission-submit">
          {save.isPending ? "Enregistrement…" : id ? "Enregistrer" : "Publier la mission"}
        </button>
        <Link to={id ? `/member/missions/${id}` : "/member/missions"} className={lightPillClass}>
          Annuler
        </Link>
      </div>
    </form>
  );
}

// Les champs que le serveur peut refuser, et l'élément qui reçoit le focus.
const FIELDS: Record<string, string> = {
  title: "title",
  description: "description",
  category: "category",
  status: "status",
  starts_on: "starts_on",
  ends_on: "ends_on",
  places: "places",
  hours_envelope: "hours_envelope",
  location: "location",
  referent_id: "referent_id",
};

function FieldIndicator({ libelle: label, valeur: value, example, onChange, wide = false, decimal = false }: { libelle: string; valeur: string; example?: string; onChange: (v: string) => void; wide?: boolean; decimal?: boolean }) {
  return (
    <label className={`min-w-0 ${wide ? "flex-1 basis-48" : "basis-28"}`}>
      <span className="block text-xs text-texte-discret">{label}</span>
      <input className={fieldClass} value={value} placeholder={example} inputMode={decimal ? "decimal" : undefined} onChange={(e) => onChange(e.target.value)} />
    </label>
  );
}

// Une liste de lignes à ajouter, retirer et ordonner (le `mission-rows` de la v1),
// avec des boutons de 44 px et le focus rendu à la ligne voisine après un geste.
function Rows<T extends { cle: string }>({
  legende: caption,
  aide: help,
  ajouter: add,
  testId,
  lignes: rows,
  setRows,
  vide: empty,
  nom: name,
  maximum,
  children,
}: {
  legende: string;
  aide: string;
  ajouter: string;
  testId: string;
  lignes: T[];
  setRows: (f: (l: T[]) => T[]) => void;
  vide: () => T;
  nom: (l: T, i: number) => string;
  maximum?: number;
  children: (l: T, update: (p: Partial<T>) => void, i: number) => React.ReactNode;
}) {
  const [announcement, setAnnouncement] = useState("");
  const container = useRef<HTMLDivElement>(null);
  const button = "inline-flex min-h-11 min-w-11 items-center justify-center rounded-full border border-encre/10 px-3 text-sm font-semibold text-encre-douce hover:border-prune hover:text-encre focus-visible:outline-2 focus-visible:outline-prune aria-disabled:opacity-40";
  const addButton = useRef<HTMLButtonElement>(null);
  // Le focus ne reste jamais sur un bouton démonté : la même flèche de la ligne
  // à sa nouvelle place (elle reste focalisable, `aria-disabled`), la ligne
  // voisine après un retrait, « Ajouter » quand il ne reste plus rien.
  const focusRow = (i: number, action?: string) =>
    window.setTimeout(() => {
      const row = container.current?.querySelectorAll<HTMLElement>("[data-line-item]")[i];
      const target = (action ? row?.querySelector<HTMLElement>(`[data-gesture="${action}"]`) : null) ?? row?.querySelector<HTMLElement>("input, button") ?? addButton.current;
      target?.focus();
    }, 0);

  const move = (i: number, not: number) => {
    const j = i + not;
    if (j < 0 || j >= rows.length) return;
    setRows((l) => {
      const copy = [...l];
      [copy[i], copy[j]] = [copy[j]!, copy[i]!];
      return copy;
    });
    setAnnouncement(`${name(rows[i]!, i)} : position ${j + 1} sur ${rows.length}.`);
    focusRow(j, not < 0 ? "monter" : "descendre");
  };
  const remove = (i: number) => {
    const removed = name(rows[i]!, i);
    setRows((l) => l.filter((_, k) => k !== i));
    setAnnouncement(`${removed} retiré.`);
    focusRow(Math.max(0, i - 1));
  };

  return (
    <fieldset className="m-0 min-w-0 border-0 p-0" data-testid={testId}>
      <legend className="p-0 text-sm font-semibold text-encre">{caption}</legend>
      <p className="m-0 mb-3 mt-1 text-xs text-texte-discret">{help}</p>
      <div ref={container} className="flex flex-col gap-3">
        {rows.map((l, i) => (
          <div key={l.cle} data-line-item className="flex flex-wrap items-end gap-2 rounded-xl border border-encre/10 p-2">
            {children(l, (p) => setRows((all) => all.map((x) => (x.cle === l.cle ? { ...x, ...p } : x))), i)}
            <span className="ml-auto inline-flex flex-wrap gap-1">
              <button type="button" className={button} data-gesture="monter" aria-disabled={i === 0 || undefined} aria-label={`Monter : ${name(l, i)}`} onClick={() => move(i, -1)}>
                <span aria-hidden="true">↑</span>
              </button>
              <button type="button" className={button} data-gesture="descendre" aria-disabled={i === rows.length - 1 || undefined} aria-label={`Descendre : ${name(l, i)}`} onClick={() => move(i, 1)}>
                <span aria-hidden="true">↓</span>
              </button>
              <button type="button" className={button} aria-label={`Retirer : ${name(l, i)}`} onClick={() => remove(i)}>
                Retirer
              </button>
            </span>
          </div>
        ))}
      </div>
      <button
        ref={addButton}
        type="button"
        className={`${lightPillClass} mt-3`}
        disabled={maximum !== undefined && rows.length >= maximum}
        onClick={() => {
          setRows((l) => [...l, empty()]);
          focusRow(rows.length);
        }}
        data-testid={`${testId}-ajouter`}
      >
        + {add}
      </button>
      <span role="status" className="sr-only">
        {announcement}
      </span>
    </fieldset>
  );
}
