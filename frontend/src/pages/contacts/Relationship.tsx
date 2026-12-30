import {
  useId,
  useMemo,
  useRef,
  useState,
  type FormEvent,
  type ReactNode,
} from "react";
import { ApiError } from "../../api/client";
import {
  useCompleteNextAction,
  useCorrectInteraction,
  useCreateNextAction,
  useNoteInteraction,
  useRelationship,
  useRemoveInteraction,
  useSetLead,
  useSetRole,
  useTaskPeople,
  useTaskSeats,
  type FeedInteraction,
  type FeedItem,
  type InteractionKind,
  type NextAction,
  type Relationship,
  type RelationshipPerson,
  type TaskPlace,
  useAskNovaSummary,
  useNovaSummary,
} from "../../api/contactRelationship";
import type { CrmContactRecord } from "../../api/contacts";
import type { Mentionable } from "../../api/messaging";
import { Avatar } from "../../ui/Avatar";
import { Button, FOCUS, IconButton } from "../../ui/Button";
import { TextField } from "../../ui/Fields";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { Failure, initialFailure } from "../../ui/Failure";
import { Icon, type IconName } from "../../ui/Icon";
import { OrganisationLogo } from "../../ui/OrganisationLogo";
import { SearchableList } from "../../ui/SearchableList";
import { ConfirmationModal } from "../../ui/ConfirmationModal";
import { Skeleton, ToastProvider, useToast } from "../../ui/Feedback";
import { PoleChip, poleFromKey } from "../../ui/PoleChip";
import { SideDrawer } from "../../ui/Drawer";
import { card as cardClass, AppLink } from "../academy/directory/Layout";
import { DrawerFoot, DrawerHead } from "../mail/Drawer";
import { NovaMark } from "../mail/Nova";
import { RichEditor, type EditorHandle } from "../messaging/RichEditor";
import { Coordinates } from "./Record";

// The « Relation » tab of a contact's card (CRM lot 1, mock-up of 2026-12-24):
// what was said with the person, typed and dated, in one feed with the emails
// and the Academy registrations; the next action, a real task; who follows the
// relationship; and the person's role in their organisations.

const SECTION =
  "m-0 text-[11px] font-bold uppercase tracking-[0.14em] text-texte-discret";
const LABEL = "text-libelle font-black text-encre";
const LINK = `rounded text-prune underline underline-offset-2 hover:text-encre ${FOCUS}`;
const MINE = "mine";
const NOBODY = "";

export const KINDS: Record<
  InteractionKind,
  { label: string; icon: IconName; title: string }
> = {
  call: { label: "Appel", icon: "phone", title: "Appel" },
  meeting: { label: "Rencontre", icon: "meeting", title: "Rencontre" },
  email: { label: "E-mail", icon: "mail", title: "E-mail" },
  visit: { label: "Visite", icon: "place", title: "Visite" },
  linkedin: { label: "LinkedIn", icon: "linkedin", title: "LinkedIn" },
  note: { label: "Note", icon: "notes", title: "Note" },
};

const TONES: Record<
  InteractionKind | "registration" | "request" | "created",
  string
> = {
  call: "bg-tuile-ble",
  meeting: "bg-tuile-lavande",
  email: "bg-tuile-lavande",
  visit: "bg-tuile-pousse",
  linkedin: "bg-tuile-ble",
  note: "bg-planche",
  registration: "bg-tuile-rose",
  request: "bg-tuile-pousse",
  created: "bg-planche",
};

const today = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
};

const dayOf = (iso: string) => {
  const d = new Date(iso);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
};

const time = (iso: string) =>
  new Date(iso)
    .toLocaleTimeString("fr-BE", { hour: "2-digit", minute: "2-digit" })
    .replace(":", "h");

/** « aujourd'hui, 16h42 », « hier », « 12 déc. », « 21 nov. 2025 ». */
export function when(iso: string | null, now = new Date()): string {
  if (!iso) return "";
  const d = new Date(iso);
  const day = dayOf(iso);
  if (day === dayOf(now.toISOString())) return `aujourd'hui, ${time(iso)}`;
  const yesterday = new Date(now);
  yesterday.setDate(now.getDate() - 1);
  if (day === dayOf(yesterday.toISOString())) return `hier, ${time(iso)}`;
  return d.toLocaleDateString("fr-BE", {
    day: "numeric",
    month: "short",
    ...(d.getFullYear() === now.getFullYear() ? {} : { year: "numeric" }),
  });
}

/** The feed, by month; this week first, under its own name. */
export function byPeriod(
  feed: FeedItem[],
  now = new Date(),
): { label: string; items: FeedItem[] }[] {
  const monday = new Date(now);
  monday.setHours(0, 0, 0, 0);
  monday.setDate(monday.getDate() - ((monday.getDay() + 6) % 7));
  const groups: { label: string; items: FeedItem[] }[] = [];
  for (const item of feed) {
    const d = item.at ? new Date(item.at) : null;
    const label = !d
      ? "Sans date"
      : d >= monday
        ? "Cette semaine"
        : d.toLocaleDateString("fr-BE", {
            month: "long",
            ...(d.getFullYear() === now.getFullYear()
              ? {}
              : { year: "numeric" }),
          });
    const last = groups[groups.length - 1];
    if (last?.label === label) last.items.push(item);
    else groups.push({ label, items: [item] });
  }
  return groups;
}

const dueLabel = (due: string | null) =>
  due
    ? `avant le ${new Date(`${due}T12:00:00`).toLocaleDateString("fr-BE", { day: "numeric", month: "short" })}`
    : "sans échéance";

export function RelationshipTab({ d }: { d: CrmContactRecord }) {
  const query = useRelationship(d.contact.id);
  if (initialFailure(query)) return <Failure quoi="la relation" query={query} />;
  if (!query.data)
    return <Skeleton lignes={6} label="Chargement de la relation" />;
  return (
    <ToastProvider>
      <RelationshipView r={query.data} d={d} />
    </ToastProvider>
  );
}

function RelationshipView({ r, d }: { r: Relationship; d: CrmContactRecord }) {
  const [planning, setPlanning] = useState(false);
  const open = r.tasks.filter((t) => !t.done);
  const mentionables = useMemo<Mentionable[]>(
    () =>
      r.people
        .filter((p) => p.id !== r.me)
        .map((p) => ({
          nom: p.name,
          inserer: p.handle,
          cherche: `${p.name} ${p.handle}`,
          nombre: null,
          etiquette: null,
          genre: "personne",
        })),
    [r.people, r.me],
  );
  return (
    <div className="grid grid-cols-1 items-start gap-5 [grid-template-areas:'next'_'main'_'side'] lg:grid-cols-[minmax(0,1fr)_minmax(0,340px)] lg:grid-rows-[auto_1fr] lg:gap-6 lg:[grid-template-areas:'main_next'_'main_side']">
      <div className="flex min-w-0 flex-col gap-6 [grid-area:main]">
        <NovaSummaryCard r={r} />
        <Composer
          contactId={r.contact.id}
          mentionables={mentionables}
          onPlan={() => setPlanning(true)}
        />
        <Feed r={r} mentionables={mentionables} />
      </div>
      <div className="[grid-area:next]">
        <NextActionCard r={r} open={open} onPlan={() => setPlanning(true)} />
      </div>
      <aside
        aria-label="Suivi"
        className="flex min-w-0 flex-col gap-4 [grid-area:side]"
      >
        <CardLead r={r} />
        {r.organisations.length > 0 && <OrganisationsCard r={r} />}
        <section
          aria-labelledby="t-coordonnees"
          className={`${cardClass} flex flex-col gap-3 p-5`}
        >
          <div className="flex items-center justify-between gap-2">
            <h2 id="t-coordonnees" className={SECTION}>
              Coordonnées
            </h2>
            <AppLink
              url={`/app/contacts/${r.contact.id}?tab=details`}
              className={`text-secondaire ${LINK}`}
            >
              Voir la fiche
            </AppLink>
          </div>
          <Coordinates c={d.contact} column />
        </section>
      </aside>
      {planning && (
        <NextActionDrawer r={r} onClose={() => setPlanning(false)} />
      )}
    </div>
  );
}

// ── Noting what was said ────────────────────────────────────────────────────

function KindPicker({
  value,
  onChange,
  name,
}: {
  value: InteractionKind;
  onChange: (kind: InteractionKind) => void;
  name: string;
}) {
  return (
    <div
      role="radiogroup"
      aria-label="Type d'échange"
      className="-mx-1 flex min-w-0 gap-1.5 overflow-x-auto px-1 py-0.5 sm:flex-wrap sm:overflow-visible"
    >
      {(Object.keys(KINDS) as InteractionKind[]).map((kind) => (
        <label
          key={kind}
          className={`relative inline-flex min-h-11 flex-none cursor-pointer items-center gap-1.5 whitespace-nowrap rounded-full px-3 text-secondaire font-bold has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-prune md:min-h-[34px] ${
            value === kind
              ? "bg-encre text-white"
              : "bg-planche text-encre-douce hover:bg-survol-liste"
          }`}
        >
          <input
            type="radio"
            name={name}
            value={kind}
            checked={value === kind}
            onChange={() => onChange(kind)}
            className="sr-only"
          />
          <Icon name={KINDS[kind].icon} size={15} />
          {KINDS[kind].label}
        </label>
      ))}
    </div>
  );
}

function Composer({
  contactId,
  mentionables,
  onPlan,
}: {
  contactId: number;
  mentionables: Mentionable[];
  onPlan: () => void;
}) {
  const [kind, setKind] = useState<InteractionKind>("call");
  const [day, setDay] = useState(today);
  const [plan, setPlan] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const editor = useRef<EditorHandle>(null);
  const note = useNoteInteraction(contactId);
  const toast = useToast();
  const name = useId();

  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (note.isPending) return;
    const body = editor.current?.html() ?? "";
    if (!body.replace(/<[^>]*>/g, "").trim()) {
      setError("Écris ce qui s'est dit avant de le noter.");
      editor.current?.focus();
      return;
    }
    setError(null);
    note.mutate(
      { kind, occurred_at: day || today(), body },
      {
        onSuccess: () => {
          editor.current?.empty();
          setDay(today());
          toast("Échange noté");
          if (plan) {
            setPlan(false);
            onPlan();
          }
        },
        onError: (err) =>
          setError(
            err instanceof ApiError && err.code === "impersonation_refused"
              ? "On ne note pas un échange au nom de quelqu'un d'autre."
              : "L'échange n'a pas été noté. Ton texte est gardé.",
          ),
      },
    );
  };

  return (
    <form
      onSubmit={submit}
      noValidate
      aria-label="Noter un échange"
      className={`${cardClass} flex flex-col gap-3 p-4 sm:p-5`}
    >
      <div className="flex flex-wrap items-center justify-between gap-2">
        <KindPicker value={kind} onChange={setKind} name={name} />
        <DayField value={day} onChange={setDay} />
      </div>
      <RichEditor
        ref={editor}
        id={`${name}-body`}
        label="Ce qui s'est dit"
        placeholder="Ce qui s'est dit, ce qui a été promis…"
        initial=""
        mentionnables={mentionables}
        hauteur="min-h-20"
        fixedBar
        invalid={!!error}
        describedBy={error ? `${name}-error` : undefined}
      />
      {error && (
        <p
          id={`${name}-error`}
          role="alert"
          className="m-0 text-secondaire font-bold text-alerte"
        >
          {error}
        </p>
      )}
      <div className="flex flex-wrap items-center justify-between gap-3">
        <label className="inline-flex min-h-11 cursor-pointer items-center gap-2 text-secondaire text-encre-douce">
          <input
            type="checkbox"
            checked={plan}
            onChange={(e) => setPlan(e.target.checked)}
            className="h-4 w-4 accent-encre"
          />
          Fixer la prochaine action
        </label>
        <Button
          type="submit"
          variant="primary"
          aria-disabled={note.isPending || undefined}
        >
          {note.isPending ? "Enregistrement…" : "Noter"}
        </Button>
      </div>
    </form>
  );
}

/** The day of an exchange: « Aujourd'hui » until another is chosen, in the native picker. */
function DayField({
  value,
  onChange,
}: {
  value: string;
  onChange: (day: string) => void;
}) {
  const input = useRef<HTMLInputElement>(null);
  const shown =
    value === today()
      ? "Aujourd'hui"
      : new Date(`${value}T12:00:00`).toLocaleDateString("fr-BE", {
          day: "numeric",
          month: "short",
          year: "numeric",
        });
  return (
    <label className="relative inline-flex min-h-11 flex-none cursor-pointer items-center gap-2 rounded-full border border-filet-champ bg-white px-3 text-secondaire font-bold text-encre focus-within:outline-2 focus-within:outline-prune md:min-h-[34px]">
      <Icon name="agenda" size={15} />
      <span aria-hidden="true">{shown}</span>
      <input
        ref={input}
        type="date"
        aria-label={`Date de l'échange : ${shown}`}
        value={value}
        max={today()}
        onChange={(e) => onChange(e.target.value || today())}
        onClick={() => input.current?.showPicker?.()}
        className="absolute inset-0 cursor-pointer opacity-0"
      />
    </label>
  );
}

// ── The feed ────────────────────────────────────────────────────────────────

function Feed({
  r,
  mentionables,
}: {
  r: Relationship;
  mentionables: Mentionable[];
}) {
  const groups = byPeriod(r.feed);
  return (
    <section aria-labelledby="t-fil" className="flex flex-col gap-2">
      <h2 id="t-fil" className="sr-only">
        Le fil de la relation
      </h2>
      {!r.sources.mail && (
        <p className="m-0 text-secondaire text-texte-discret">
          Les e-mails échangés s'affichent ici pour qui a la lentille Mail.
        </p>
      )}
      {groups.map((g) => (
        <div key={g.label} className="flex flex-col">
          <h3 className={`${SECTION} mb-2 mt-3 pl-11 first-letter:uppercase`}>
            {g.label}
          </h3>
          <ol className="relative m-0 flex list-none flex-col gap-5 p-0 before:absolute before:bottom-2 before:left-[15px] before:top-2 before:w-px before:bg-encre/10">
            {g.items.map((item) => (
              <FeedRow
                key={item.id}
                item={item}
                contactId={r.contact.id}
                mentionables={mentionables}
              />
            ))}
          </ol>
        </div>
      ))}
    </section>
  );
}

function Automatic() {
  return (
    <span className="rounded-full border border-encre/15 px-2 py-px text-[11px] font-bold text-encre-douce">
      Automatique
    </span>
  );
}

function Row({
  tone,
  icon,
  title,
  at,
  children,
  automatic,
}: {
  tone: string;
  icon: IconName;
  title: ReactNode;
  at: string | null;
  children?: ReactNode;
  automatic?: boolean;
}) {
  return (
    <li className="relative flex gap-3">
      <span
        aria-hidden="true"
        className={`relative z-10 flex h-[31px] w-[31px] flex-none items-center justify-center rounded-full text-encre-douce ring-4 ring-canevas ${tone}`}
      >
        <Icon name={icon} size={15} />
      </span>
      <div className="min-w-0 flex-1 pt-1">
        <div className="flex flex-wrap items-baseline justify-between gap-x-3 gap-y-1">
          <p className="m-0 flex min-w-0 flex-wrap items-center gap-2 font-bold text-encre [overflow-wrap:anywhere]">
            {title}
            {automatic && <Automatic />}
          </p>
          {at && (
            <time
              dateTime={at}
              className="flex-none text-secondaire text-texte-discret"
            >
              {when(at)}
            </time>
          )}
        </div>
        {children}
      </div>
    </li>
  );
}

function FeedRow({
  item,
  contactId,
  mentionables,
}: {
  item: FeedItem;
  contactId: number;
  mentionables: Mentionable[];
}) {
  switch (item.type) {
    case "interaction":
      return (
        <InteractionRow
          item={item}
          contactId={contactId}
          mentionables={mentionables}
        />
      );
    case "email":
      return (
        <Row
          tone={TONES.email}
          icon="mail"
          title={
            item.mailbox ? `E-mail sur ${item.mailbox}` : "E-mail dans ta boîte"
          }
          at={item.at}
          automatic
        >
          <p className="m-0 mt-1 text-encre [overflow-wrap:anywhere]">
            {item.title && <span className="font-bold">« {item.title} »</span>}
            {item.title && item.snippet && " : "}
            {item.snippet}
          </p>
          <AppLink
            url={item.url}
            className={`mt-1 inline-flex min-h-11 items-center text-secondaire md:min-h-0 ${LINK}`}
          >
            Ouvrir la conversation dans Mail
          </AppLink>
        </Row>
      );
    case "registration":
      return (
        <Row
          tone={TONES.registration}
          icon="academy"
          title={`Inscription à « ${item.title} »`}
          at={item.at}
          automatic
        >
          <p className="m-0 mt-1 text-encre">
            {item.from
              ? `Session du ${new Date(`${item.from}T12:00:00`).toLocaleDateString("fr-BE", { day: "numeric", month: "long", year: "numeric" })}, `
              : ""}
            {item.status.toLowerCase()}.{" "}
            <AppLink url={item.url} className={LINK}>
              Voir la session
            </AppLink>
          </p>
        </Row>
      );
    case "request":
      return (
        <Row
          tone={TONES.request}
          icon="flag"
          title={`Demande ouverte : ${item.title}`}
          at={item.at}
          automatic
        >
          <AppLink
            url={item.url}
            className={`mt-1.5 flex flex-wrap items-center gap-2 rounded-2xl border border-encre/10 bg-white px-3.5 py-2.5 no-underline hover:border-encre/25 ${FOCUS}`}
          >
            {item.pole && (
              <PoleChip
                pole={poleFromKey(item.pole.key)}
                label={item.pole.label}
              />
            )}
            <span className="font-bold text-encre">{item.title}</span>
            <span className="ml-auto inline-flex items-center gap-2 text-sm text-encre-douce">
              {item.status_label}
              {item.owner && (
                <Avatar name={item.owner.name} size={22} outline={false} />
              )}
            </span>
          </AppLink>
        </Row>
      );
    case "created":
      return (
        <Row
          tone={TONES.created}
          icon="contacts"
          title={
            <span className="font-normal text-encre-douce">Fiche créée</span>
          }
          at={item.at}
        />
      );
  }
}

function InteractionRow({
  item,
  contactId,
  mentionables,
}: {
  item: FeedInteraction;
  contactId: number;
  mentionables: Mentionable[];
}) {
  const [editing, setEditing] = useState(false);
  const [removing, setRemoving] = useState(false);
  const remove = useRemoveInteraction(contactId);
  const toast = useToast();
  const kind = KINDS[item.kind];
  const title = item.author
    ? `${kind.title}, par ${item.author.short_name}`
    : kind.title;
  if (editing)
    return (
      <InteractionEditor
        item={item}
        contactId={contactId}
        mentionables={mentionables}
        onDone={() => setEditing(false)}
      />
    );
  return (
    <Row tone={TONES[item.kind]} icon={kind.icon} title={title} at={item.at}>
      <div
        className="prose mt-1 max-w-none text-encre [overflow-wrap:anywhere]"
        dangerouslySetInnerHTML={{ __html: item.body_html }}
      />
      {item.mine &&
        (removing ? (
          <div className="mt-2">
            <ConfirmationOnline
              texte="Supprimer cet échange ?"
              libelle="Supprimer"
              danger
              envoi={remove.isPending}
              onCancel={() => setRemoving(false)}
              onConfirm={() =>
                remove.mutate(item.interaction_id, {
                  onSuccess: () => toast("Échange supprimé"),
                })
              }
            />
          </div>
        ) : (
          <div className="mt-1 flex gap-3 text-secondaire">
            <button
              type="button"
              onClick={() => setEditing(true)}
              className={`min-h-11 text-texte-discret md:min-h-0 ${LINK}`}
            >
              Modifier
            </button>
            <button
              type="button"
              onClick={() => setRemoving(true)}
              className={`min-h-11 text-texte-discret md:min-h-0 ${LINK}`}
            >
              Supprimer
            </button>
          </div>
        ))}
    </Row>
  );
}

function InteractionEditor({
  item,
  contactId,
  mentionables,
  onDone,
}: {
  item: FeedInteraction;
  contactId: number;
  mentionables: Mentionable[];
  onDone: () => void;
}) {
  const [kind, setKind] = useState(item.kind);
  const [day, setDay] = useState(dayOf(item.at));
  const [error, setError] = useState<string | null>(null);
  const editor = useRef<EditorHandle>(null);
  const correct = useCorrectInteraction(contactId);
  const name = useId();
  const submit = (e: FormEvent) => {
    e.preventDefault();
    const body = editor.current?.html() ?? "";
    if (!body.replace(/<[^>]*>/g, "").trim())
      return setError("Le texte ne peut pas être vide.");
    const changedDay = day !== dayOf(item.at);
    correct.mutate(
      {
        interaction: item.interaction_id,
        kind,
        body,
        ...(changedDay ? { occurred_at: day } : {}),
      },
      {
        onSuccess: onDone,
        onError: () => setError("La correction n'a pas été enregistrée."),
      },
    );
  };
  return (
    <li className="relative pl-11">
      <form
        onSubmit={submit}
        noValidate
        aria-label="Corriger l'échange"
        className={`${cardClass} flex flex-col gap-3 p-4`}
      >
        <div className="flex flex-wrap items-center justify-between gap-2">
          <KindPicker value={kind} onChange={setKind} name={name} />
          <DayField value={day} onChange={setDay} />
        </div>
        <RichEditor
          ref={editor}
          id={`${name}-body`}
          label="Ce qui s'est dit"
          initial={item.body_source_html}
          mentionnables={mentionables}
          hauteur="min-h-20"
          fixedBar
        />
        {error && (
          <p role="alert" className="m-0 text-secondaire font-bold text-alerte">
            {error}
          </p>
        )}
        <div className="flex justify-end gap-2">
          <Button onClick={onDone}>Annuler</Button>
          <Button
            type="submit"
            variant="primary"
            aria-disabled={correct.isPending || undefined}
          >
            Enregistrer
          </Button>
        </div>
      </form>
    </li>
  );
}

// ── The side: next action, referent, organisations ──────────────────────────

// « Où en est-on avec X » (lot 4): Nova reads the notes, the requests and the
// next actions, never the emails nor the registrations, and her few sentences
// stay here, marked as hers, to be read again.
function NovaSummaryCard({ r }: { r: Relationship }) {
  const nova = useNovaSummary(r.contact.id);
  const ask = useAskNovaSummary(r.contact.id);
  const s = nova.data;
  if (!s || (!s.available && !s.state)) return null;
  const working = s.state === "working" || ask.isPending;
  const button = (label: string) =>
    s.available && (
      <button
        type="button"
        onClick={() => !working && ask.mutate()}
        aria-disabled={working || undefined}
        className={`inline-flex min-h-9 items-center rounded text-secondaire font-bold text-prune underline underline-offset-2 hover:text-encre ${FOCUS}`}
      >
        {label}
      </button>
    );
  return (
    <section
      aria-labelledby="t-nova"
      className={`${cardClass} flex flex-col gap-2 p-5`}
    >
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2 id="t-nova" className={`${SECTION} flex items-center gap-2`}>
          <NovaMark size={22} />
          Où en est-on avec {r.contact.first_name} ?
        </h2>
        {s.state === "ready" && button("Mettre à jour")}
      </div>
      {working ? (
        <p
          role="status"
          className="m-0 animate-pulse text-encre-douce motion-reduce:animate-none"
        >
          Nova relit la fiche…
        </p>
      ) : s.state === "ready" && s.body ? (
        <>
          <p className="m-0 whitespace-pre-line text-encre">{s.body}</p>
          <p className="m-0 text-secondaire text-texte-discret">
            Résumé de Nova{s.asker ? `, demandé par ${s.asker.short_name}` : ""}
            , {when(s.at ?? null)}, à relire.
            {s.outdated && " Des échanges ont été notés depuis."}
          </p>
        </>
      ) : (
        <div className="flex flex-wrap items-center justify-between gap-2">
          <p className="m-0 text-encre-douce">
            {s.state === "failed"
              ? "Nova n'a pas pu écrire le résumé."
              : "Nova lit les échanges, les demandes et les prochaines actions, et dit en quelques phrases où en est la relation."}
          </p>
          {button(s.state === "failed" ? "Réessayer" : "Demander à Nova")}
        </div>
      )}
    </section>
  );
}

function NextActionCard({
  r,
  open,
  onPlan,
}: {
  r: Relationship;
  open: NextAction[];
  onPlan: () => void;
}) {
  const complete = useCompleteNextAction(r.contact.id);
  const toast = useToast();
  const [next, ...later] = open;
  return (
    <section
      aria-labelledby="t-prochaine"
      className={`flex flex-col gap-3 rounded-[22px] p-5 ${next ? "bg-post-it" : `${cardClass}`}`}
    >
      <h2
        id="t-prochaine"
        className={`${SECTION} flex items-center gap-1.5 ${next ? "text-encre" : ""}`}
      >
        <Icon name="hours" size={14} />
        Prochaine action
      </h2>
      {next ? (
        <>
          <AppLink
            url={next.url}
            className={`text-[17px] font-black leading-snug text-encre no-underline hover:underline ${FOCUS}`}
          >
            {next.title}
          </AppLink>
          <div className="flex flex-wrap items-center justify-between gap-2 text-secondaire text-encre-douce">
            <span className="inline-flex items-center gap-2">
              {next.assignee && <Avatar name={next.assignee.name} size={22} />}
              {next.assignee ? `${next.assignee.short_name}, ` : ""}
              {dueLabel(next.due_on)}
            </span>
            <span className="font-bold text-encre">
              {next.place ?? "Dans Mes tâches"}
            </span>
          </div>
          <div className="flex flex-wrap gap-2">
            <Button
              icon={<Icon name="check" size={15} />}
              aria-disabled={complete.isPending || undefined}
              onClick={() =>
                complete.mutate(next.id, {
                  onSuccess: () => toast("Action faite"),
                })
              }
              className="bg-white"
            >
              Faite
            </Button>
            <Button onClick={onPlan} className="bg-white">
              Ajouter une action
            </Button>
          </div>
          {later.length > 0 && (
            <ul className="m-0 flex list-none flex-col gap-1 border-t border-encre/10 p-0 pt-2 text-secondaire">
              {later.map((t) => (
                <li key={t.id}>
                  <AppLink url={t.url} className={LINK}>
                    {t.title}
                  </AppLink>{" "}
                  <span className="text-encre-douce">
                    · {dueLabel(t.due_on)}
                  </span>
                </li>
              ))}
            </ul>
          )}
        </>
      ) : (
        <>
          <p className="m-0 text-encre-douce">
            Rien de prévu avec {r.contact.first_name} pour l'instant.
          </p>
          <div>
            <Button variant="create" onClick={onPlan}>
              Fixer la prochaine action
            </Button>
          </div>
        </>
      )}
    </section>
  );
}

function CardLead({ r }: { r: Relationship }) {
  const [changing, setChanging] = useState(false);
  const set = useSetLead(r.contact.id);
  const toast = useToast();
  const ref = r.referent;
  return (
    <section
      aria-labelledby="t-referent"
      className={`${cardClass} flex flex-col gap-3 p-5`}
    >
      <h2 id="t-referent" className={SECTION}>
        Référent·e
      </h2>
      {changing ? (
        <SearchableList
          etiquette="Qui suit la relation"
          visibleLabel={LABEL}
          compact
          options={[
            { valeur: NOBODY, libelle: "Personne" },
            ...r.people.map((p) => ({ valeur: String(p.id), libelle: p.name })),
          ]}
          valeur={ref ? String(ref.id) : NOBODY}
          onChoose={(v) =>
            set.mutate(v === NOBODY ? null : Number(v), {
              onSuccess: () => {
                setChanging(false);
                toast(
                  v === NOBODY
                    ? "Plus personne ne suit la relation"
                    : "Référent·e changé·e",
                );
              },
            })
          }
        />
      ) : (
        <div className="flex items-center justify-between gap-3">
          {ref ? (
            <span className="flex min-w-0 items-center gap-3">
              <Avatar name={ref.name} size={34} />
              <span className="min-w-0">
                <span className="block font-bold text-encre [overflow-wrap:anywhere]">
                  {ref.name}
                </span>
                <span className="block text-secondaire text-encre-douce">
                  Suit la relation
                </span>
              </span>
            </span>
          ) : (
            <span className="text-encre-douce">
              Personne ne suit encore la relation.
            </span>
          )}
          <Button onClick={() => setChanging(true)}>
            {ref ? "Changer" : "Choisir"}
          </Button>
        </div>
      )}
    </section>
  );
}

function OrganisationsCard({ r }: { r: Relationship }) {
  return (
    <section
      aria-labelledby="t-organisation"
      className={`${cardClass} flex flex-col gap-2 p-5`}
    >
      <h2 id="t-organisation" className={SECTION}>
        {r.organisations.length > 1 ? "Organisations" : "Organisation"}
      </h2>
      <ul className="m-0 flex list-none flex-col gap-1 p-0">
        {r.organisations.map((o) => (
          <OrganisationRow key={o.id} r={r} o={o} />
        ))}
      </ul>
    </section>
  );
}

function OrganisationRow({
  r,
  o,
}: {
  r: Relationship;
  o: Relationship["organisations"][number];
}) {
  const [editing, setEditing] = useState(false);
  const [role, setRole] = useState(o.role ?? "");
  const set = useSetRole(r.contact.id);
  const others =
    o.people === 0
      ? ""
      : o.people === 1
        ? "1 autre personne"
        : `${o.people} autres personnes`;
  if (editing)
    return (
      <li>
        <form
          noValidate
          onSubmit={(e) => {
            e.preventDefault();
            set.mutate(
              { organisation: o.id, role },
              { onSuccess: () => setEditing(false) },
            );
          }}
          className="flex flex-col gap-2"
        >
          <TextField
            label={`Rôle chez ${o.name}`}
            value={role}
            maxLength={120}
            autoFocus
            placeholder="Directrice, trésorier, enseignante…"
            onChange={(e) => setRole(e.target.value)}
          />
          <div className="flex justify-end gap-2">
            <Button onClick={() => setEditing(false)}>Annuler</Button>
            <Button
              type="submit"
              variant="primary"
              aria-disabled={set.isPending || undefined}
            >
              Enregistrer
            </Button>
          </div>
        </form>
      </li>
    );
  return (
    <li className="flex items-center gap-3">
      <OrganisationLogo name={o.name} src={o.logo_url} size={40} />
      <span className="min-w-0 flex-1">
        <AppLink
          url={o.url}
          className={`block font-bold text-encre no-underline hover:underline ${FOCUS}`}
        >
          {o.name}
        </AppLink>
        <span className="block text-secondaire text-encre-douce">
          {[o.role, others].filter(Boolean).join(" · ") || "Rôle à préciser"}
        </span>
      </span>
      <IconButton
        label={
          o.role
            ? `Modifier le rôle chez ${o.name}`
            : `Préciser le rôle chez ${o.name}`
        }
        onClick={() => setEditing(true)}
        className="flex-none"
      >
        <Icon name="pencil" size={15} />
      </IconButton>
    </li>
  );
}

// ── Fixing the next action ──────────────────────────────────────────────────

const GROUPS: Record<TaskPlace["kind"], string | undefined> = {
  mine: undefined,
  collective: "Tâches du collectif",
  project: "Projets",
};

function refusal(error: Error | null): string | null {
  if (!error) return null;
  const code = error instanceof ApiError ? error.code : null;
  if (code === "place_refused")
    return "Tu ne peux plus ajouter de tâche à cet endroit. Choisis-en un autre.";
  if (code === "not_a_member")
    return "Cette personne n'a pas accès à cet endroit. Choisis quelqu'un d'autre.";
  if (code === "impersonation_refused")
    return "On ne crée pas de tâche au nom de quelqu'un d'autre.";
  return "L'action n'a pas été créée. Réessaie.";
}

function NextActionDrawer({
  r,
  onClose,
}: {
  r: Relationship;
  onClose: () => void;
}) {
  const seats = useTaskSeats();
  const titleId = useId();
  const [changed, setChanged] = useState(false);
  const [leaving, setLeaving] = useState(false);
  const close = () => (changed ? setLeaving(true) : onClose());
  return (
    <SideDrawer titleId={titleId} onClose={close}>
      <div className="flex h-full flex-col">
        <DrawerHead
          titleId={titleId}
          title="Prochaine action"
          onClose={close}
        />
        {initialFailure(seats) ? (
          <div className="px-4 py-5 md:px-7">
            <Failure quoi="les projets et les listes" query={seats} />
          </div>
        ) : !seats.data ? (
          <div className="px-4 py-5 md:px-7">
            <Skeleton lignes={5} label="Chargement" />
          </div>
        ) : (
          <NextActionForm
            r={r}
            places={seats.data}
            onChanged={() => setChanged(true)}
            onCancel={close}
            onCreated={onClose}
          />
        )}
      </div>
      {leaving && (
        <ConfirmationModal
          titre="Fermer sans fixer l'action ?"
          libelle="Fermer"
          onConfirm={onClose}
          onCancel={() => setLeaving(false)}
        >
          Ce que tu as écrit sera perdu.
        </ConfirmationModal>
      )}
    </SideDrawer>
  );
}

function NextActionForm({
  r,
  places: seats,
  onChanged,
  onCancel,
  onCreated,
}: {
  r: Relationship;
  places: TaskPlace[];
  onChanged: () => void;
  onCancel: () => void;
  onCreated: () => void;
}) {
  const [title, setTitle] = useState(
    r.contact.person
      ? `Rappeler ${r.contact.first_name}`
      : `Relancer ${r.contact.first_name}`,
  );
  const [place, setPlace] = useState(MINE);
  const [assigned, setAssigned] = useState(String(r.me));
  const [dueOn, setDueOn] = useState("");
  const [tried, setTried] = useState(false);
  const people = useTaskPeople(place);
  const create = useCreateNextAction(r.contact.id);
  const toast = useToast();
  const given = people.data?.some((p) => String(p.id) === assigned)
    ? assigned
    : NOBODY;
  const error = refusal(create.error);
  const submit = (e: FormEvent) => {
    e.preventDefault();
    setTried(true);
    if (!title.trim() || create.isPending || (place !== MINE && !people.data))
      return;
    create.mutate(
      {
        title,
        place,
        due_on: dueOn,
        assignee_id: place === MINE || given === NOBODY ? null : Number(given),
      },
      {
        onSuccess: () => {
          toast("Prochaine action fixée");
          onCreated();
        },
      },
    );
  };
  return (
    <form noValidate onSubmit={submit} className="flex min-h-0 flex-1 flex-col">
      <div className="flex min-h-0 flex-1 flex-col gap-4 overflow-y-auto px-4 py-5 md:px-7 md:py-6">
        <TextField
          label="À faire"
          value={title}
          autoComplete="off"
          onChange={(e) => {
            setTitle(e.target.value);
            onChanged();
          }}
          erreur={
            tried && !title.trim() ? "Écris ce qu'il y a à faire." : undefined
          }
        />
        <SearchableList
          etiquette="Où"
          visibleLabel={LABEL}
          compact
          options={seats.map((p) => ({
            valeur: p.value,
            libelle: p.name ?? "Mes tâches",
            groupe: GROUPS[p.kind],
          }))}
          valeur={place}
          onChoose={(v) => {
            setPlace(v);
            onChanged();
          }}
        />
        {place !== MINE &&
          (initialFailure(people) ? (
            <Failure quoi="les personnes" query={people} />
          ) : !people.data ? (
            <Skeleton lignes={1} label="Chargement des personnes" />
          ) : (
            <SearchableList
              etiquette="Pour qui"
              visibleLabel={LABEL}
              compact
              options={[
                { valeur: NOBODY, libelle: "Personne pour l'instant" },
                ...people.data.map((p) => ({
                  valeur: String(p.id),
                  libelle: p.name,
                })),
              ]}
              valeur={given}
              onChoose={(v) => {
                setAssigned(v);
                onChanged();
              }}
            />
          ))}
        <TextField
          label="Échéance"
          type="date"
          className="max-w-52"
          value={dueOn}
          onChange={(e) => {
            setDueOn(e.target.value);
            onChanged();
          }}
        />
        <p className="m-0 text-secondaire text-texte-discret">
          La tâche rejoint les autres là où tu la ranges, et ramène à la fiche
          de {r.contact.first_name}.
        </p>
        {error && (
          <p role="alert" className="m-0 text-secondaire font-bold text-alerte">
            {error}
          </p>
        )}
      </div>
      <DrawerFoot
        label="Fixer l'action"
        busy={create.isPending}
        onCancel={onCancel}
      />
    </form>
  );
}

export type { RelationshipPerson };
