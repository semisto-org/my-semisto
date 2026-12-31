import { useEffect, useId, useMemo, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useNavigate, useParams } from "react-router";
import { useSettingsAction, useSettings, type SettingsAction, type SettingsPage, type Person } from "../../api/academySettings";
import { ApiError } from "../../api/client";
import { useMe } from "../../api/me";
import { SessionHeader, euros, AppLink } from "./SessionHeader";
import { SessionThread } from "./Attendances";

// L'onglet « Réglages » d'une session Academy, d'après l'écran v1
// `/projects/:id/training/edit` (« Réglages de la formation ») : la session (nom,
// dates), le type et le lieu, les détails (statut, inscription, places,
// drapeaux, animateurs, accès My Semisto, checklist, note, album, bilan),
// « Appliquer le gabarit » et « Supprimer la session ». Chaque bloc s'enregistre
// à son bouton, jamais au changement d'un champ. Le prix et ses autres tarifs se
// règlent sur l'écran « Prix », par un lien.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const buttonClass = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focus}`;
const mainClass = `${buttonClass} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`;
const secondaryClass = `${buttonClass} border border-encre/20 bg-white text-encre aria-disabled:cursor-wait aria-disabled:opacity-70`;
const cardClass = "rounded-[22px] bg-white p-5 shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
const labelClass = "flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret";
const fieldClass = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] font-normal text-encre ${focus}`;
const zone = `w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 py-2 text-[15px] font-normal text-encre ${focus}`;
const helpClass = "m-0 text-xs font-normal text-texte-discret";
const linkClass = `inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`;

// Ce que la v1 dit après chaque geste (`flash.academio_activities`, `flash.projects.trashed`).
const UPDATED = "Activité mise à jour.";
const APPLIED_TEMPLATE = "Gabarit du type appliqué à l'activité.";
const NOTHING_TEMPLATE = "Rien à appliquer (checklist et animateurs déjà renseignés, ou aucun type).";

export function failureMessage(e: unknown, g?: SettingsAction): string {
  if (e instanceof ApiError) {
    if (e.code === "read_only_project") return "Tu ne fais que lire cette session : ses réglages ne se changent pas d'ici.";
    if (e.code === "admins_only") return "Seul·e un·e admin du hub peut supprimer une session.";
    if (e.code === "has_participants") {
      const n = Number((e.details as { error?: { count?: number } }).error?.count ?? 0);
      return `Cette session a ${n} ${n > 1 ? "inscrit·es" : "inscrit·e"} : elle ne peut pas être supprimée. Passe son statut à « Annulée » à la place.`;
    }
    if (e.code === "invalid") {
      const messages = (e.details as { error?: { messages?: string[] } }).error?.messages ?? [];
      const start = g?.gesture === "supprimer" ? "Pas supprimée" : "Pas enregistré";
      return messages.length ? `${start} : ${messages.join(", ")}.` : `${start} : ${g?.gesture === "supprimer" ? "la session a refusé de partir" : "un champ n'est pas valide"}.`;
    }
    if (e.status === 404) return "Cette session est introuvable, ou tu n'y as pas accès.";
  }
  return "Ça n'a pas marché. Réessaie dans un instant.";
}

export function Settings() {
  const { id } = useParams();
  const page = useSettings(id);
  const notFound = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);

  return (
    <div className="flex max-w-page flex-col gap-6 pb-10">
      <SessionThread id={id} name={page.data?.header.session.name} page="Réglages" />
      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des réglages…
        </p>
      ) : notFound || !page.data ? (
        page.isError && !notFound ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger les réglages.</p>
            <button type="button" onClick={() => void page.refetch()} className={`${buttonClass} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-encre-douce">Cette session est introuvable, ou tu n'y as pas accès.</p>
        )
      ) : (
        <>
          <SessionHeader header={page.data.header} active="reglages" />
          <Content page={page.data} />
        </>
      )}
    </div>
  );
}

// `bloc` : l'id du titre du bloc qui agit. Son refus s'affiche dans le bloc,
// près du bouton (sinon, au téléphone, il tomberait hors de l'écran), et le
// focus y revient si le bouton du geste a disparu.
type Act = (g: SettingsAction, success: string | ((answer: unknown) => string), block: string) => void;
type Error = { key: string; message: string } | null;
// La clé d'un refus : le bloc, ou « gabarit » pour le bouton d'en-tête des détails.
const errorKey = (g: SettingsAction, block: string) => (g.gesture === "gabarit" ? "gabarit" : block);

function Content({ page }: { page: SettingsPage }) {
  const action = useSettingsAction(page.project_id);
  const navigate = useNavigate();
  const me = useMe();
  const [announcement, setAnnouncement] = useState("");
  const [error, setError] = useState<Error>(null);
  const timer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  useEffect(() => () => clearTimeout(timer.current), []);

  // Le geste réussi, la page se relit et son bouton peut disparaître APRÈS la
  // fin du geste (« Appliquer le gabarit ») : la cible est gardée, puis posée
  // au rendu suivant si le focus est tombé sur la page. Elle se lâche une fois
  // la relecture rendue, que le focus ait dû bouger ou non.
  const target = useRef<{ id: string; page: SettingsPage } | null>(null);
  const [tour, setTour] = useState(0);
  useEffect(() => {
    const c = target.current;
    if (!c) return;
    const active = document.activeElement;
    const lost = !active || active === document.body || !active.isConnected;
    if (lost) document.getElementById(c.id)?.focus();
    if (lost || page !== c.page) target.current = null;
  }, [page, tour]);

  const announce = (m: string) => {
    setAnnouncement("");
    clearTimeout(timer.current);
    timer.current = setTimeout(() => setAnnouncement(m), 50);
  };

  const act: Act = (g, success, block) => {
    if (action.isPending) return;
    setError(null);
    action.mutate(g, {
      onSuccess: (answer) => {
        if (g.gesture === "supprimer") {
          // Le message de la v1 (`flash.projects.trashed`), annoncé à l'arrivée par le Shell.
          const message = `« ${page.fields.name} » est à la corbeille du hub. Un admin peut l'en ressortir depuis l'Adminland.`;
          navigate(me.data?.grants.includes("academio") ? "/academy" : "/", { state: { message } });
          return;
        }
        announce(typeof success === "string" ? success : success(answer));
        target.current = { id: block, page };
        setTour((t) => t + 1);
      },
      onError: (e) => {
        setError({ key: errorKey(g, block), message: failureMessage(e, g) });
        const active = document.activeElement;
        if (!active || active === document.body || !active.isConnected) document.getElementById(block)?.focus();
      },
    });
  };
  const refusal = (key: string) => (error?.key === key ? error.message : null);
  const busy = action.isPending;

  return (
    <section aria-label="Réglages de la session" className="flex min-w-0 flex-col gap-6">
      <p role="status" className="sr-only">
        {announcement}
      </p>
      <div className="grid gap-6 lg:grid-cols-2">
        <SessionBlock page={page} busy={busy} can_act={act} refusal={refusal("reglages-session")} />
        <VenueTypeBlock page={page} busy={busy} can_act={act} refusal={refusal("reglages-type")} />
      </div>
      <PriceBlock page={page} />
      <DetailBlock page={page} busy={busy} can_act={act} refusal={refusal("reglages-details")} templateRefusal={refusal("gabarit")} />
      <DeletionBlock page={page} busy={busy} can_act={act} refusal={refusal("reglages-supprimer")} />
    </section>
  );
}

// Le refus d'un geste, dans son bloc, près de son bouton.
function Refusal({ message, className = "" }: { message: string | null; className?: string }) {
  if (!message) return null;
  return (
    <p role="alert" className={`m-0 text-sm font-semibold text-alerte ${className}`}>
      {message}
    </p>
  );
}

function Block({ id, title, header, children }: { id: string; title: string; header?: ReactNode; children: ReactNode }) {
  return (
    <section aria-labelledby={id} className={`${cardClass} flex min-w-0 flex-col gap-4`}>
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2 id={id} tabIndex={-1} className="m-0 text-lg font-bold text-encre outline-none">
          {title}
        </h2>
        {header}
      </div>
      {children}
    </section>
  );
}

function SessionBlock({ page, busy, can_act: act, refusal }: { page: SettingsPage; busy: boolean; can_act: Act; refusal: string | null }) {
  const [name, setName] = useState(page.fields.name);
  const [from, setFrom] = useState(page.fields.from ?? "");
  const [to, setTo] = useState(page.fields.until ?? "");
  const send = (e: FormEvent) => {
    e.preventDefault();
    if (!busy) act({ gesture: "session", fields: { name: name.trim(), starts_on: from, ends_on: to } }, UPDATED, "reglages-session");
  };
  return (
    <Block id="reglages-session" title="La session">
      <form onSubmit={send} className="grid gap-3 sm:grid-cols-2">
        <label className={`${labelClass} sm:col-span-2`}>
          Nom
          <input value={name} onChange={(e) => setName(e.target.value)} required className={fieldClass} />
        </label>
        <label className={labelClass}>
          Du
          <input type="date" value={from} onChange={(e) => setFrom(e.target.value)} className={fieldClass} />
        </label>
        <label className={labelClass}>
          Au
          <input type="date" value={to} onChange={(e) => setTo(e.target.value)} className={fieldClass} />
        </label>
        <div className="flex flex-wrap items-center gap-x-4 sm:col-span-2">
          <button type="submit" aria-disabled={busy} className={mainClass}>
            Enregistrer
          </button>
          <AppLink url={page.class_sessions_url} className={linkClass}>
            Gérer les séances
          </AppLink>
        </div>
        <Refusal message={refusal} className="sm:col-span-2" />
      </form>
    </Block>
  );
}

function VenueTypeBlock({ page, busy, can_act: act, refusal }: { page: SettingsPage; busy: boolean; can_act: Act; refusal: string | null }) {
  const [type, setType] = useState(page.fields.training_type_id ? String(page.fields.training_type_id) : "");
  const [venue, setVenue] = useState(page.fields.training_location_id ? String(page.fields.training_location_id) : "");
  const send = (e: FormEvent) => {
    e.preventDefault();
    if (!busy) act({ gesture: "formation", fields: { training_type_id: type, training_location_id: venue } }, UPDATED, "reglages-type");
  };
  return (
    <Block id="reglages-type" title="Type et lieu">
      <form onSubmit={send} className="grid gap-3 sm:grid-cols-2">
        <label className={labelClass}>
          Type d'activité
          <select value={type} onChange={(e) => setType(e.target.value)} className={fieldClass}>
            <option value="">Aucun</option>
            {page.types.map((t) => (
              <option key={t.id} value={t.id}>
                {t.name}
              </option>
            ))}
          </select>
        </label>
        <label className={labelClass}>
          Lieu de formation
          <select value={venue} onChange={(e) => setVenue(e.target.value)} className={fieldClass}>
            <option value="">Aucun</option>
            {page.locations.map((l) => (
              <option key={l.id} value={l.id}>
                {l.name}
              </option>
            ))}
          </select>
        </label>
        {page.types.length === 0 && page.locations.length === 0 && (
          <p className={`${helpClass} sm:col-span-2`}>Ajoute d'abord des types, dans l'onglet « Types », et des lieux, dans Annuaire › Lieux.</p>
        )}
        <div className="sm:col-span-2">
          <button type="submit" aria-disabled={busy} className={mainClass}>
            Enregistrer
          </button>
        </div>
        <Refusal message={refusal} className="sm:col-span-2" />
      </form>
    </Block>
  );
}

function PriceBlock({ page }: { page: SettingsPage }) {
  const p = page.price;
  const done: [string, string][] = [
    ["Prix", p.base_cents !== null ? euros(p.base_cents) : "Pas encore de prix"],
    ["Acompte", p.deposit_cents !== null ? euros(p.deposit_cents) : "Aucun"],
    ["TVA", p.vat !== null ? `${String(p.vat).replace(".", ",")} %` : "Aucune"],
    ["Autres tarifs", String(p.other_rates)],
    ["Packs", String(p.packs)],
  ];
  return (
    <Block id="reglages-prix" title="Prix">
      <dl className="m-0 grid grid-cols-2 gap-x-6 gap-y-2 text-sm sm:grid-cols-5">
        {done.map(([term, value]) => (
          <div key={term} className="min-w-0">
            <dt className="text-xs font-bold text-texte-discret">{term}</dt>
            <dd className="m-0 font-semibold tabular-nums text-encre">{value}</dd>
          </div>
        ))}
      </dl>
      <p className="m-0">
        <AppLink url={p.edit} className={linkClass}>
          Régler le prix, les tarifs et les packs
        </AppLink>
      </p>
    </Block>
  );
}

function DetailBlock({
  page,
  busy,
  can_act: act,
  refusal,
  templateRefusal,
}: {
  page: SettingsPage;
  busy: boolean;
  can_act: Act;
  refusal: string | null;
  templateRefusal: string | null;
}) {
  const c = page.fields;
  const [status, setStatus] = useState(c.academy_status);
  const [mode, setMode] = useState(c.registration_mode);
  const [seats, setSeats] = useState(String(c.max_participants));
  const [flags, setFlags] = useState({
    requires_accommodation: c.requires_accommodation,
    share_participant_directory: c.share_participant_directory,
    documents_sent: c.documents_sent,
    expenses_received: c.expenses_received,
  });
  const [facilitators, setFacilitators] = useState(c.facilitator_ids);
  const [access, setAccess] = useState(c.access_contact_ids);
  const [checklist, setChecklist] = useState(c.checklist);
  const [note, setNote] = useState(c.coordinator_note);
  const [album, setAlbum] = useState(c.photo_album_url);
  const [summary, setSummary] = useState(c.activity_feedback);
  const currentStatus = page.statuses.find((s) => s.key === c.academy_status)?.label ?? c.academy_status;
  const { done, total } = page.checklist_progress;

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (busy) return;
    act(
      {
        gesture: "formation",
        fields: {
          academy_status: status,
          registration_mode: mode,
          max_participants: seats === "" ? 0 : Number(seats),
          ...flags,
          facilitator_ids: facilitators,
          access_contact_ids: access,
          checklist,
          coordinator_note: note,
          photo_album_url: album,
          activity_feedback: summary,
        },
      },
      UPDATED,
      "reglages-details",
    );
  };

  const FLAGS: [keyof typeof flags, string][] = [
    ["requires_accommodation", "Hébergement requis"],
    ["share_participant_directory", "Partager l'annuaire des participants"],
    ["documents_sent", "Documents envoyés"],
    ["expenses_received", "Frais reçus"],
  ];

  return (
    <Block
      id="reglages-details"
      title="Détails de la formation"
      header={
        <div className="flex flex-wrap items-center gap-2 text-xs">
          <span className="rounded-full bg-tuile-lavande px-2.5 py-0.5 font-semibold text-prune">
            <span className="sr-only">Statut : </span>
            {currentStatus}
          </span>
          {total > 0 && (
            <span className="rounded-full bg-encre/7 px-2.5 py-0.5 text-encre-douce">
              {done}/{total} checklist
            </span>
          )}
          {page.template && (
            <button
              type="button"
              aria-disabled={busy}
              onClick={() => !busy && act({ gesture: "gabarit" }, (r) => ((r as { applied?: boolean }).applied ? APPLIED_TEMPLATE : NOTHING_TEMPLATE), "reglages-details")}
              className={`${buttonClass} border border-prune/20 bg-tuile-lavande text-sm text-prune aria-disabled:cursor-wait aria-disabled:opacity-70`}
            >
              Appliquer le gabarit
            </button>
          )}
        </div>
      }
    >
      <Refusal message={templateRefusal} />
      <form onSubmit={send} className="flex flex-col gap-5">
        <div className="grid gap-3 sm:grid-cols-3">
          <label className={labelClass}>
            Statut
            <select value={status} onChange={(e) => setStatus(e.target.value)} className={fieldClass}>
              {page.statuses.map((s) => (
                <option key={s.key} value={s.key}>
                  {s.label}
                </option>
              ))}
            </select>
          </label>
          <label className={labelClass}>
            Inscription
            <select value={mode} onChange={(e) => setMode(e.target.value)} className={fieldClass}>
              {page.modes.map((m) => (
                <option key={m.key} value={m.key}>
                  {m.label}
                </option>
              ))}
            </select>
          </label>
          <label className={labelClass}>
            Places
            <input
              type="number"
              min={0}
              inputMode="numeric"
              value={seats}
              onChange={(e) => setSeats(e.target.value)}
              aria-describedby="aide-places"
              className={fieldClass}
            />
            <span id="aide-places" className={helpClass}>
              0 = illimité
            </span>
          </label>
        </div>

        <fieldset className="m-0 flex flex-wrap gap-x-6 gap-y-1 border-0 p-0">
          <legend className="sr-only">Suivi de la formation</legend>
          {FLAGS.map(([key, label]) => (
            <label key={key} className="inline-flex min-h-11 items-center gap-2 text-[15px] text-encre">
              <input
                type="checkbox"
                checked={flags[key]}
                onChange={(e) => setFlags((d) => ({ ...d, [key]: e.target.checked }))}
                className={`h-5 w-5 accent-prune ${focus}`}
              />
              {label}
            </label>
          ))}
        </fieldset>

        <PeopleChoice
          title="Animateurs"
          textHelp="Les contacts du Réseau Academy. Un animateur qui a un compte My Semisto y voit l'activité et peut y déposer des documents."
          proposable={page.offerable_facilitators}
          chosen={facilitators}
          onChange={setFacilitators}
        />
        <PeopleChoice
          title="Accès My Semisto"
          textHelp="Ces personnes voient l'activité dans My Semisto comme un participant (en plus des inscrits) : l'organisateur, le formateur…"
          proposable={page.offerable_access}
          chosen={access}
          onChange={setAccess}
        />

        <div className="grid gap-3 sm:grid-cols-2">
          <label className={labelClass}>
            Checklist
            <textarea rows={4} value={checklist} onChange={(e) => setChecklist(e.target.value)} aria-describedby="aide-checklist" className={`${zone} font-mono text-sm`} />
            <span id="aide-checklist" className={helpClass}>
              Une tâche par ligne
            </span>
          </label>
          <label className={labelClass}>
            Note du coordinateur
            <textarea rows={4} value={note} onChange={(e) => setNote(e.target.value)} className={zone} />
          </label>
          <label className={labelClass}>
            Album photo (URL)
            <input type="url" inputMode="url" placeholder="https://…" value={album} onChange={(e) => setAlbum(e.target.value)} className={fieldClass} />
          </label>
          <label className={labelClass}>
            Bilan
            <textarea rows={2} value={summary} onChange={(e) => setSummary(e.target.value)} className={zone} />
          </label>
        </div>

        <div>
          <button type="submit" aria-disabled={busy} className={mainClass}>
            Enregistrer les détails
          </button>
        </div>
        <Refusal message={refusal} />
      </form>
    </Block>
  );
}

// Le sélecteur multi-personnes de la v1 (jetons + filtre) : les choisi·es en
// jetons qu'on retire, et un champ qui cherche parmi les personnes proposées.
// Rien ne part avant « Enregistrer les détails ».
const withoutAccents = (t: string) => t.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();
const VISIBLE = 8;

export function PeopleChoice({
  title,
  textHelp,
  proposable,
  chosen,
  onChange,
}: {
  title: string;
  textHelp: string;
  proposable: Person[];
  chosen: number[];
  onChange: (ids: number[]) => void;
}) {
  const id = useId();
  const [text, setText] = useState("");
  const [announcement, setAnnouncement] = useState("");
  const fieldRef = useRef<HTMLInputElement>(null);
  const byId = useMemo(() => new Map(proposable.map((p) => [p.id, p])), [proposable]);
  const searched = withoutAccents(text.trim());
  const found = searched ? proposable.filter((p) => !chosen.includes(p.id) && withoutAccents(p.name).includes(searched)) : [];

  // Vider puis remplir : la même phrase deux fois de suite se redit.
  const announceChoice = (m: string) => {
    setAnnouncement("");
    window.setTimeout(() => setAnnouncement(m), 50);
  };
  const add = (p: Person) => {
    onChange([...chosen, p.id]);
    setText("");
    setAnnouncement(`${p.name} ajouté·e.`);
    fieldRef.current?.focus();
  };
  const remove = (pid: number) => {
    onChange(chosen.filter((x) => x !== pid));
    setAnnouncement(`${byId.get(pid)?.name ?? "Personne"} retiré·e.`);
    fieldRef.current?.focus();
  };

  return (
    <fieldset className="m-0 flex min-w-0 flex-col gap-2 border-0 p-0" aria-describedby={`${id}-aide`}>
      <legend className="mb-1 p-0 text-xs font-bold text-texte-discret">{title}</legend>
      {chosen.length > 0 ? (
        <ul className="m-0 flex list-none flex-wrap gap-2 p-0">
          {chosen.map((pid) => {
            const name = byId.get(pid)?.name ?? `Contact ${pid}`;
            return (
              <li key={pid} className="inline-flex max-w-full items-center gap-1 rounded-full bg-tuile-lavande pl-3 text-sm text-encre">
                <span className="min-w-0 [overflow-wrap:anywhere]">{name}</span>
                <button
                  type="button"
                  onClick={() => remove(pid)}
                  aria-label={`Retirer ${name}`}
                  className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-full text-texte-discret hover:text-alerte ${focus}`}
                >
                  <span aria-hidden="true">×</span>
                </button>
              </li>
            );
          })}
        </ul>
      ) : (
        <p className="m-0 text-sm text-texte-discret">Personne pour l'instant.</p>
      )}
      <label className={labelClass}>
        <span className="sr-only">{title} : </span>Ajouter quelqu'un
        <input
          ref={fieldRef}
          type="search"
          value={text}
          onChange={(e) => setText(e.target.value)}
          onKeyDown={(e) => {
            // Un premier Échap vide la recherche et s'arrête là : il ne doit pas
            // refermer le formulaire qui porte le choix (ex. corriger une sous-tâche).
            if (e.key === "Escape" && text) {
              e.preventDefault();
              e.stopPropagation();
              setText("");
              return;
            }
            if (e.key === "Enter") {
              e.preventDefault();
              if (!searched) return;
              if (found.length === 1 && found[0]) add(found[0]);
              else announceChoice(found.length === 0 ? "Personne ne correspond." : `${found.length} personnes correspondent : choisis dans la liste.`);
            }
          }}
          placeholder="Tape un nom"
          autoComplete="off"
          className={`${fieldClass} sm:max-w-md`}
        />
      </label>
      {searched && (
        <div className="flex flex-col gap-1">
          {found.length === 0 ? (
            <p className="m-0 text-sm text-texte-discret">Personne ne correspond.</p>
          ) : (
            <ul aria-label={`Résultats pour ${title}`} className="m-0 flex list-none flex-wrap gap-2 p-0">
              {found.slice(0, VISIBLE).map((p) => (
                <li key={p.id}>
                  <button
                    type="button"
                    onClick={() => add(p)}
                    aria-label={`Ajouter ${p.name}`}
                    className={`${buttonClass} border border-dashed border-encre/20 bg-white text-sm font-semibold text-encre`}
                  >
                    + {p.name}
                  </button>
                </li>
              ))}
            </ul>
          )}
          {found.length > VISIBLE && <p className={helpClass}>{found.length - VISIBLE} autres : précise la recherche.</p>}
        </div>
      )}
      <p id={`${id}-aide`} className={helpClass}>
        {textHelp}
      </p>
      <p role="status" className="sr-only">
        {announcement}
      </p>
    </fieldset>
  );
}

function DeletionBlock({ page, busy, can_act: act, refusal }: { page: SettingsPage; busy: boolean; can_act: Act; refusal: string | null }) {
  const s = page.deletion;
  const name = page.fields.name;
  const [confirm, setConfirm] = useState(false);
  const question = useRef<HTMLParagraphElement>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    if (confirm) question.current?.focus();
  }, [confirm]);

  return (
    <section aria-labelledby="reglages-supprimer" className={`${cardClass} flex flex-col gap-3 border border-alerte/20`}>
      <h2 id="reglages-supprimer" tabIndex={-1} className="m-0 text-lg font-bold text-encre outline-none">
        Supprimer la session
      </h2>
      <p className="m-0 text-sm text-texte-discret">
        Pour une session créée en double ou par erreur. Elle part à la corbeille du hub, d'où un admin peut la restaurer pendant {s.days} jours.
      </p>
      {!s.admin ? (
        <p className="m-0 text-sm text-encre-douce">Seul·e un·e admin du hub peut supprimer une session.</p>
      ) : !s.possible ? (
        <p className="m-0 text-sm font-semibold text-encre">
          Cette session a {s.registrants} {s.registrants > 1 ? "inscrit·es" : "inscrit·e"} : elle ne peut pas être supprimée. Passe son statut à « Annulée » à la place.
        </p>
      ) : confirm ? (
        <div className="flex flex-col gap-3 rounded-xl bg-tuile-rose p-4">
          <p ref={question} tabIndex={-1} className="m-0 text-sm font-semibold text-ton-erreur outline-none">
            Supprimer « {name} » ? La session, ses séances, ses tâches et ses documents quittent My Semisto pour toute l'équipe. Un admin pourra la restaurer depuis
            l'Adminland pendant {s.days} jours, puis elle sera supprimée pour de bon.
          </p>
          <div className="flex flex-wrap gap-2">
            <button
              type="button"
              aria-disabled={busy}
              onClick={() => !busy && act({ gesture: "supprimer" }, "", "reglages-supprimer")}
              className={`${buttonClass} border-2 border-alerte bg-white text-alerte aria-disabled:cursor-wait aria-disabled:opacity-70`}
            >
              Oui, supprimer la session
            </button>
            <button
              type="button"
              onClick={() => {
                setConfirm(false);
                requestAnimationFrame(() => trigger.current?.focus());
              }}
              className={secondaryClass}
            >
              Annuler
            </button>
          </div>
          <Refusal message={refusal} />
        </div>
      ) : (
        <div>
          <button ref={trigger} type="button" onClick={() => setConfirm(true)} className={`${buttonClass} border-2 border-alerte bg-white text-alerte`}>
            Supprimer la session
          </button>
        </div>
      )}
    </section>
  );
}
