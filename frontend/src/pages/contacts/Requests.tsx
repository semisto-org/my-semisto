import {
  useId,
  useMemo,
  useRef,
  useState,
  type FormEvent,
  type ReactNode,
} from "react";
import { useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  searchContacts,
  STATUS_LABELS,
  useCreateRequest,
  useNoteFollowUp,
  usePostpone,
  useRequest,
  useRequests,
  useTakeRequest,
  useToggleInterest,
  useUpdateRequest,
  type ContactRequestDetail,
  type ContactRequestRow,
  type RequestOptions,
  type RequestStatus,
  type RequestView,
} from "../../api/contactRequests";
import { useMe } from "../../api/me";
import { Avatar } from "../../ui/Avatar";
import { Button, FOCUS } from "../../ui/Button";
import { TextField } from "../../ui/Champs";
import { Echec, echecInitial } from "../../ui/Echec";
import { Icon, type IconName } from "../../ui/Icon";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { PoleChip, poleFromKey } from "../../ui/PoleChip";
import { Skeleton, ToastProvider, useToast } from "../../ui/Retours";
import { Tiroir } from "../../ui/Tiroir";
import { ChoixCherche } from "../administratif/ChoixCherche";
import { DrawerFoot, DrawerHead } from "../mail/Drawer";
import { EditeurRiche, type EditeurHandle } from "../messagerie/EditeurRiche";
import { Lien } from "../academy/annuaire/Cadre";
import { ContactsLens } from "./LensNav";

// « Demandes » (CRM lot 2, mock-up of 2026-12-24): what comes in to the
// collective, from the first contact to the offer won or lost. A list or
// columns by status, filtered by pole, owner and origin; a request opens in a
// drawer (?request=). Design Labs requests stay in Terranova.

export const SECTION =
  "m-0 text-[11px] font-bold uppercase tracking-[0.14em] text-texte-discret";
const LABEL = "text-libelle font-black text-encre";
const LINK = `rounded text-prune underline underline-offset-2 hover:text-encre ${FOCUS}`;
const SEGMENT =
  "inline-flex h-9 items-center gap-1.5 rounded-full px-3.5 text-[14px] font-bold no-underline";

export const STATUS_TONES: Record<RequestStatus, string> = {
  new: "bg-tuile-lavande text-encre",
  first_contact: "bg-[#dfe7ef] text-encre",
  offer_sent: "bg-tuile-ble text-encre",
  won: "bg-tuile-pousse text-encre",
  lost: "bg-tuile-rose text-alerte",
  dropped: "bg-encre/8 text-encre-douce",
};
const STEPS: { status: RequestStatus; label: string }[] = [
  { status: "new", label: "Nouvelle" },
  { status: "first_contact", label: "Premier contact" },
  { status: "offer_sent", label: "Offre envoyée" },
];
const COLUMNS: {
  statuses: RequestStatus[];
  label: string;
  tone: RequestStatus;
}[] = [
  { statuses: ["new"], label: "Nouvelle", tone: "new" },
  {
    statuses: ["first_contact"],
    label: "Premier contact fait",
    tone: "first_contact",
  },
  { statuses: ["offer_sent"], label: "Offre envoyée", tone: "offer_sent" },
  { statuses: ["won"], label: "Gagnée", tone: "won" },
  {
    statuses: ["lost", "dropped"],
    label: "Perdue ou sans suite",
    tone: "lost",
  },
];
const ORIGINS: Record<string, string> = {
  email: "E-mail",
  phone: "Téléphone",
  website: "Formulaire du site",
  event: "Événement",
  semisto_day: "Semisto Day",
  word_of_mouth: "Bouche-à-oreille",
  other: "Autre",
};
const BY_ORIGIN: Record<string, string> = {
  email: "par e-mail",
  phone: "par téléphone",
  website: "par le site",
  event: "à un événement",
  semisto_day: "au Semisto Day",
  word_of_mouth: "par le bouche-à-oreille",
  other: "",
};

export const amount = (cents: number | null) =>
  cents === null
    ? ""
    : new Intl.NumberFormat("fr-BE", {
        style: "currency",
        currency: "EUR",
        maximumFractionDigits: 0,
      }).format(cents / 100);
export const shortDay = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short" })
    .format(new Date(iso))
    .replace(".", "");

export function StatusChip({ status }: { status: RequestStatus }) {
  return (
    <span
      className={`inline-flex items-center gap-1.5 whitespace-nowrap rounded-full px-2.5 py-1 text-xs font-bold ${STATUS_TONES[status]}`}
    >
      <span
        aria-hidden="true"
        className="h-1.5 w-1.5 rounded-full bg-current"
      />
      {STATUS_LABELS[status]}
    </span>
  );
}

export function PoleOf({ pole }: { pole: ContactRequestRow["pole"] }) {
  return pole ? (
    <PoleChip pole={poleFromKey(pole.key)} label={pole.label} />
  ) : (
    <span className="text-sm text-texte-discret">Sans pôle</span>
  );
}

function People({
  owner,
  interested,
}: {
  owner: ContactRequestRow["owner"];
  interested: ContactRequestRow["interested"];
}) {
  return (
    <span className="inline-flex items-center gap-2">
      {owner && <Avatar name={owner.name} size={24} outline={false} />}
      {owner && (
        <span className="text-[15px] text-encre">{owner.short_name}</span>
      )}
      {interested.length > 0 && (
        <span
          className="inline-flex"
          title={`Ça intéresse aussi : ${interested.map((p) => p.short_name).join(", ")}`}
        >
          {interested.slice(0, 3).map((p, i) => (
            <span key={p.id} className={i > 0 ? "-ml-1.5" : ""}>
              <Avatar name={p.name} size={22} />
            </span>
          ))}
        </span>
      )}
    </span>
  );
}

function FollowUpCell({ r }: { r: ContactRequestRow }) {
  if (r.follow_up_due && r.offer_sent_at)
    return (
      <span className="inline-flex items-center gap-1.5 font-bold text-alerte">
        <Icon name="cloche" size={14} />
        Offre du {shortDay(r.offer_sent_at)}
      </span>
    );
  if (r.follow_up_on)
    return <span className="text-encre-douce">{shortDay(r.follow_up_on)}</span>;
  return (
    <span className="text-texte-discret">
      {r.status === "offer_sent" && r.days_without_news !== null
        ? `${r.days_without_news} j sans nouvelles`
        : ""}
    </span>
  );
}

export function Requests() {
  return (
    <ToastProvider>
      <ContactsLens>
        <RequestsPage />
      </ContactsLens>
    </ToastProvider>
  );
}

function RequestsPage() {
  const me = useMe();
  const lens = me.data ? me.data.grants.includes("contacto") : null;
  const [address, setAddress] = useSearchParams();
  const columns = address.get("display") === "columns";
  const view = (address.get("view") as RequestView | null) ?? "open";
  const opened = Number(address.get("request"));
  const creating = address.get("new");
  const params = useMemo(() => {
    const p = new URLSearchParams();
    p.set("view", columns ? "all" : view);
    for (const key of ["pole_id", "owner_id", "origin"]) {
      const v = address.get(key);
      if (v) p.set(key, v);
    }
    return p;
  }, [address, columns, view]);
  const list = useRequests(params, lens === true);
  const set = (changes: Record<string, string | null>) =>
    setAddress(
      (before) => {
        const p = new URLSearchParams(before);
        Object.entries(changes).forEach(([k, v]) =>
          v ? p.set(k, v) : p.delete(k),
        );
        return p;
      },
      { replace: true },
    );
  const refused =
    lens === false ||
    (list.error instanceof ApiError && list.error.status === 403);
  const d = list.data;

  return (
    <div className="flex min-w-0 flex-col gap-5">
      <header className="flex flex-wrap items-start justify-between gap-4">
        <div className="min-w-0">
          <h1
            tabIndex={-1}
            className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none"
          >
            Demandes
          </h1>
          <p className="m-0 mt-1 text-encre-douce">
            Tout ce qui arrive au collectif, du premier contact à l'offre gagnée
            ou perdue.
          </p>
        </div>
        {!refused && (
          <div className="flex flex-wrap items-center gap-2">
            <div
              role="group"
              aria-label="Affichage"
              className="hidden rounded-full border border-encre/14 bg-white p-1 md:inline-flex"
            >
              <button
                type="button"
                aria-pressed={!columns}
                onClick={() => set({ display: null })}
                className={`${SEGMENT} ${FOCUS} ${!columns ? "bg-encre text-white" : "text-encre"}`}
              >
                <Icon name="listes" size={15} />
                Liste
              </button>
              <button
                type="button"
                aria-pressed={columns}
                onClick={() => set({ display: "columns" })}
                className={`${SEGMENT} ${FOCUS} ${columns ? "bg-encre text-white" : "text-encre"}`}
              >
                <Icon name="colonnes" size={15} />
                Colonnes
              </button>
            </div>
            <Button
              variant="primary"
              onClick={() => set({ new: "1" })}
              icone={<Icon name="ajouter" size={15} />}
            >
              Nouvelle demande
            </Button>
          </div>
        )}
      </header>

      {refused ? (
        <div role="alert" className="rounded-[22px] bg-white p-6">
          <h2 className="m-0 text-xl font-black text-encre">Accès réservé</h2>
          <p className="mb-0 mt-2 text-encre-douce">
            Les demandes sont réservées aux personnes qui ont la lentille
            Contacts dans ce hub.
          </p>
        </div>
      ) : echecInitial(list) ? (
        <Echec quoi="les demandes" requete={list} />
      ) : !d ? (
        <Skeleton lignes={6} label="Chargement des demandes" />
      ) : (
        <>
          <Filters
            d={d}
            columns={columns}
            view={view}
            address={address}
            set={set}
          />
          {columns ? (
            <Columns
              rows={d.rows}
              onOpen={(id) => set({ request: String(id) })}
            />
          ) : (
            <Table
              rows={d.rows}
              view={view}
              onOpen={(id) => set({ request: String(id) })}
            />
          )}
        </>
      )}
      {lens === true && Number.isInteger(opened) && opened > 0 && (
        <RequestDrawer id={opened} onClose={() => set({ request: null })} />
      )}
      {lens === true && creating && d && (
        <NewRequestDrawer
          options={d.options}
          contact={
            address.get("contact")
              ? { id: address.get("contact")!, label: address.get("name") }
              : null
          }
          onClose={(id) =>
            set({
              new: null,
              contact: null,
              name: null,
              request: id ? String(id) : null,
            })
          }
        />
      )}
    </div>
  );
}

function Filters({
  d,
  columns,
  view,
  address,
  set,
}: {
  d: NonNullable<ReturnType<typeof useRequests>["data"]>;
  columns: boolean;
  view: RequestView;
  address: URLSearchParams;
  set: (c: Record<string, string | null>) => void;
}) {
  const tabs: { view: RequestView; label: string }[] = [
    { view: "open", label: "En cours" },
    { view: "won", label: "Gagnées" },
    { view: "closed", label: "Perdues ou sans suite" },
    { view: "all", label: "Toutes" },
  ];
  return (
    <div className="flex flex-wrap items-center justify-between gap-3">
      {!columns && (
        <div
          role="group"
          aria-label="Demandes"
          className="flex max-w-full flex-none overflow-x-auto rounded-full border border-encre/14 bg-white p-1"
        >
          {tabs.map((t) => (
            <button
              key={t.view}
              type="button"
              aria-pressed={view === t.view}
              onClick={() => set({ view: t.view === "open" ? null : t.view })}
              className={`${SEGMENT} flex-none ${FOCUS} ${view === t.view ? "bg-prune text-white" : "text-encre hover:bg-encre/5"}`}
            >
              {t.label}
              {t.view !== "all" && (
                <span className="tabular-nums opacity-80">
                  {d.counts[t.view]}
                </span>
              )}
            </button>
          ))}
        </div>
      )}
      {columns && (
        <p className="m-0 text-encre-douce">
          Les {d.counts.all} demandes, par statut.
        </p>
      )}
      <div className="grid w-full grid-cols-2 gap-2 sm:flex sm:w-auto sm:flex-wrap">
        <div className="sm:w-44">
          <ListeCherchable
            compact
            etiquette="Pôle"
            options={[
              { valeur: "", libelle: "Pôle : tous" },
              ...d.options.poles.map((p) => ({
                valeur: String(p.id),
                libelle: p.label,
              })),
            ]}
            valeur={address.get("pole_id") ?? ""}
            onChoisir={(v) => set({ pole_id: v || null })}
          />
        </div>
        <div className="sm:w-48">
          <ListeCherchable
            compact
            etiquette="Porteur·euse"
            options={[
              { valeur: "", libelle: "Porteur·euse : tous" },
              { valeur: String(d.options.me), libelle: "À moi" },
              { valeur: "none", libelle: "Sans porteur·euse" },
              ...d.options.people
                .filter((p) => p.id !== d.options.me)
                .map((p) => ({
                  valeur: String(p.id),
                  libelle: p.name,
                  groupe: "L'équipe",
                })),
            ]}
            valeur={address.get("owner_id") ?? ""}
            onChoisir={(v) => set({ owner_id: v || null })}
          />
        </div>
        <div className="col-span-2 sm:w-44">
          <ListeCherchable
            compact
            etiquette="Origine"
            options={[
              { valeur: "", libelle: "Origine : toutes" },
              ...d.options.origins.map((o) => ({
                valeur: o.value,
                libelle: o.label,
              })),
            ]}
            valeur={address.get("origin") ?? ""}
            onChoisir={(v) => set({ origin: v || null })}
          />
        </div>
      </div>
    </div>
  );
}

function Empty({ text }: { text: string }) {
  return (
    <div className="rounded-[22px] border border-dashed border-encre/20 px-6 py-10 text-center">
      <p className="m-0 font-black text-encre">Aucune demande ici</p>
      <p className="m-0 mt-1 text-encre-douce">{text}</p>
    </div>
  );
}

function Table({
  rows,
  view,
  onOpen,
}: {
  rows: ContactRequestRow[];
  view: RequestView;
  onOpen: (id: number) => void;
}) {
  if (rows.length === 0)
    return (
      <Empty
        text={
          view === "open"
            ? "Une demande s'ouvre depuis « Nouvelle demande » ou depuis la fiche d'un contact."
            : "Change de vue ou de filtre."
        }
      />
    );
  const total = rows.reduce((sum, r) => sum + (r.amount_cents ?? 0), 0);
  const nobody = rows.filter((r) => !r.owner).length;
  return (
    <div className="rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]">
      <div className="hidden overflow-x-auto md:block">
        <table className="w-full border-collapse text-left">
          <thead>
            <tr className="border-b border-encre/8">
              {[
                "Demande",
                "Pôle",
                "Origine",
                "Statut",
                "Porteur·euse",
                "Relance",
                "Montant HTVA",
              ].map((h, i) => (
                <th
                  key={h}
                  scope="col"
                  className={`whitespace-nowrap px-3 py-3.5 text-[11px] font-bold uppercase tracking-[0.14em] text-texte-discret first:pl-6 last:pr-6 ${i === 6 ? "text-right" : ""} ${i === 2 ? "max-2xl:hidden" : ""}`}
                >
                  {h}
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {rows.map((r) => (
              <tr
                key={r.id}
                className="cursor-pointer border-b border-encre/5 last:border-0 hover:bg-survol-liste"
                onClick={() => onOpen(r.id)}
              >
                <td className="min-w-52 px-3 py-4 pl-6 align-middle">
                  <button
                    type="button"
                    onClick={(e) => (e.stopPropagation(), onOpen(r.id))}
                    className={`rounded text-left text-[15px] font-black leading-snug text-encre ${FOCUS}`}
                  >
                    {r.title}
                  </button>
                  <p className="m-0 mt-0.5 text-sm text-encre-douce">
                    {r.organisation?.name ?? r.contact.name}
                  </p>
                </td>
                <td className="whitespace-nowrap px-3 py-4 align-middle">
                  <PoleOf pole={r.pole} />
                </td>
                <td className="whitespace-nowrap px-3 py-4 align-middle text-[15px] text-encre max-2xl:hidden">
                  {ORIGINS[r.origin]}
                </td>
                <td className="whitespace-nowrap px-3 py-4 align-middle">
                  <StatusChip status={r.status} />
                </td>
                <td className="whitespace-nowrap px-3 py-4 align-middle">
                  {r.owner ? (
                    <People owner={r.owner} interested={r.interested} />
                  ) : (
                    <span className="font-bold text-alerte">
                      Sans porteur·euse
                    </span>
                  )}
                </td>
                <td className="whitespace-nowrap px-3 py-4 align-middle text-[15px]">
                  <FollowUpCell r={r} />
                </td>
                <td className="whitespace-nowrap px-3 py-4 pr-6 text-right align-middle text-[15px] font-bold tabular-nums text-encre">
                  {amount(r.amount_cents)}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <ul className="m-0 list-none p-0 md:hidden">
        {rows.map((r) => (
          <li key={r.id} className="border-b border-encre/8 last:border-0">
            <button
              type="button"
              onClick={() => onOpen(r.id)}
              className={`flex w-full flex-col gap-2 px-4 py-4 text-left ${FOCUS}`}
            >
              <span className="flex items-start justify-between gap-3">
                <span className="min-w-0 font-black leading-snug text-encre">
                  {r.title}
                </span>
                <span className="flex-none font-bold tabular-nums text-encre">
                  {amount(r.amount_cents)}
                </span>
              </span>
              <span className="text-sm text-encre-douce">
                {r.organisation?.name ?? r.contact.name}
              </span>
              <span className="flex flex-wrap items-center gap-1.5">
                <PoleOf pole={r.pole} />
                <StatusChip status={r.status} />
                <span className="ml-auto inline-flex items-center gap-2">
                  {r.follow_up_due && (
                    <span className="inline-flex items-center gap-1 text-sm font-bold text-alerte">
                      <Icon name="cloche" size={13} />À relancer
                    </span>
                  )}
                  {r.owner ? (
                    <Avatar name={r.owner.name} size={24} outline={false} />
                  ) : (
                    <span className="text-sm font-bold text-alerte">
                      Sans porteur·euse
                    </span>
                  )}
                </span>
              </span>
            </button>
          </li>
        ))}
      </ul>
      <div className="flex items-center justify-between gap-4 border-t border-encre/8 px-4 py-3.5 text-sm text-encre-douce md:px-6">
        <span>
          {rows.length} {rows.length > 1 ? "demandes" : "demande"}
          {nobody > 0 && `, dont ${nobody} sans porteur·euse`}
        </span>
        {total > 0 && (
          <span className="font-black tabular-nums text-encre">
            {amount(total)}
          </span>
        )}
      </div>
    </div>
  );
}

function Columns({
  rows,
  onOpen,
}: {
  rows: ContactRequestRow[];
  onOpen: (id: number) => void;
}) {
  return (
    <div className="-mx-1 flex gap-3 overflow-x-auto px-1 pb-2">
      {COLUMNS.map((c) => {
        const cards = rows.filter((r) => c.statuses.includes(r.status));
        return (
          <section
            key={c.label}
            aria-label={c.label}
            className="flex min-h-80 w-60 flex-none flex-col gap-2.5 rounded-[20px] bg-encre/[.04] p-2.5 xl:w-auto xl:flex-1"
          >
            <header className="flex items-center justify-between px-1.5 py-1">
              <StatusChip status={c.tone} />
              <span className="text-sm tabular-nums text-texte-discret">
                {cards.length}
              </span>
            </header>
            {cards.map((r) => (
              <button
                key={r.id}
                type="button"
                onClick={() => onOpen(r.id)}
                className={`flex flex-col gap-1.5 rounded-2xl bg-white p-3.5 text-left shadow-[0_1px_2px_rgba(26,26,26,.05)] hover:shadow-[0_4px_14px_rgba(43,40,64,.1)] ${FOCUS}`}
              >
                <span className="flex items-center justify-between gap-2">
                  <PoleOf pole={r.pole} />
                  <span className="text-sm font-bold tabular-nums text-encre">
                    {amount(r.amount_cents)}
                  </span>
                </span>
                <span className="font-black leading-snug text-encre">
                  {r.title}
                </span>
                <span className="text-sm text-encre-douce">
                  {r.organisation?.name ?? r.contact.name}
                </span>
                {r.follow_up_due && (
                  <span className="inline-flex items-center gap-1.5 text-sm font-bold text-alerte">
                    <Icon name="cloche" size={13} />À relancer
                  </span>
                )}
                {r.status === "dropped" && (
                  <span className="text-sm text-encre-douce">Sans suite</span>
                )}
                {r.loss_reason && (
                  <span className="text-sm text-alerte">
                    Raison : {r.loss_reason}
                  </span>
                )}
                <span className="mt-1 flex items-center justify-between gap-2">
                  {r.owner ? (
                    <People
                      owner={null}
                      interested={[r.owner, ...r.interested]}
                    />
                  ) : (
                    <span className="text-sm font-bold text-alerte">
                      Sans porteur·euse
                    </span>
                  )}
                </span>
              </button>
            ))}
          </section>
        );
      })}
    </div>
  );
}

// The drawer of one request: where it stands, who carries it, the alert of an
// offer without news, the last exchanges with the person, and how it ends.
function RequestDrawer({ id, onClose }: { id: number; onClose: () => void }) {
  const one = useRequest(id);
  const titleId = useId();
  return (
    <Tiroir titreId={titleId} onFermer={onClose}>
      <div className="flex h-full flex-col">
        {echecInitial(one) ? (
          <>
            <DrawerHead titleId={titleId} title="Demande" onClose={onClose} />
            <div className="px-4 py-5 md:px-7">
              <Echec quoi="la demande" requete={one} />
            </div>
          </>
        ) : !one.data ? (
          <>
            <DrawerHead titleId={titleId} title="Demande" onClose={onClose} />
            <div className="px-4 py-5 md:px-7">
              <Skeleton lignes={6} label="Chargement de la demande" />
            </div>
          </>
        ) : (
          <RequestBody
            r={one.data.contact_request}
            options={one.data.options}
            titleId={titleId}
            onClose={onClose}
          />
        )}
      </div>
    </Tiroir>
  );
}

function RequestBody({
  r,
  options,
  titleId,
  onClose,
}: {
  r: ContactRequestDetail;
  options: RequestOptions;
  titleId: string;
  onClose: () => void;
}) {
  const update = useUpdateRequest(r.id);
  const interest = useToggleInterest(r.id);
  const take = useTakeRequest(r.id);
  const toast = useToast();
  const [losing, setLosing] = useState(false);
  const [noting, setNoting] = useState(false);
  const [amountText, setAmountText] = useState(
    r.amount_cents === null ? "" : String(r.amount_cents / 100),
  );
  const change = (
    fields: Parameters<typeof update.mutate>[0],
    message?: string,
  ) => update.mutate(fields, { onSuccess: () => message && toast(message) });
  const step = STEPS.findIndex((s) => s.status === r.status);
  const saveAmount = () => {
    const value = amountText.replace(/\s/g, "").replace(",", ".");
    const cents = value === "" ? null : Math.round(Number(value) * 100);
    if (cents !== null && (!Number.isFinite(cents) || cents < 0))
      return setAmountText(
        r.amount_cents === null ? "" : String(r.amount_cents / 100),
      );
    if (cents !== r.amount_cents) change({ amount_cents: cents });
  };
  const origin = BY_ORIGIN[r.origin];
  return (
    <>
      <header className="flex flex-none flex-col gap-1.5 border-b border-encre/10 px-4 py-4 md:px-7 md:py-5">
        <div className="flex items-start justify-between gap-3">
          <p className="m-0 flex flex-wrap items-center gap-2 text-sm text-encre-douce">
            <PoleOf pole={r.pole} />
            Ouverte le {shortDay(r.created_at)}
            {origin && ` · ${origin}`}
          </p>
          <button
            type="button"
            aria-label="Fermer"
            title="Fermer"
            onClick={onClose}
            className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-[10px] border border-encre/14 bg-white text-encre hover:bg-canevas md:h-9 md:w-9 ${FOCUS}`}
          >
            <Icon name="fermer" size={16} />
          </button>
        </div>
        <h2
          id={titleId}
          className="m-0 text-h2 font-black leading-tight text-encre [overflow-wrap:anywhere]"
        >
          {r.title}
        </h2>
        <p className="m-0 text-[15px] text-encre-douce">
          <Lien
            url={
              r.organisation
                ? `/app/contacts/${r.organisation.id}`
                : r.contact.url
            }
            className={LINK}
          >
            {r.organisation?.name ?? r.contact.name}
          </Lien>
          {r.organisation &&
            ` · ${r.contact.name}${r.organisation.role ? `, ${r.organisation.role.toLowerCase()}` : ""}`}
        </p>
        <ol
          aria-label="Avancement"
          className="m-0 mt-3 grid list-none grid-cols-4 gap-1.5 p-0"
        >
          {[
            ...STEPS,
            { status: "won" as RequestStatus, label: "Gagnée ou perdue" },
          ].map((s, i) => {
            const closed =
              r.status === "won" ||
              r.status === "lost" ||
              r.status === "dropped";
            const reached = closed || i <= step;
            const current = closed ? i === 3 : i === step;
            return (
              <li
                key={s.label}
                aria-current={current ? "step" : undefined}
                className="flex flex-col gap-1.5"
              >
                <span
                  className={`h-1.5 rounded-full ${reached ? "bg-prune" : "bg-encre/10"}`}
                />
                <span
                  className={`text-xs ${current ? "font-black text-encre" : "text-texte-discret"} ${i === 3 ? "text-right" : ""}`}
                >
                  {closed && i === 3 ? STATUS_LABELS[r.status] : s.label}
                </span>
              </li>
            );
          })}
        </ol>
      </header>
      <div className="flex min-h-0 flex-1 flex-col gap-5 overflow-y-auto px-4 py-5 md:px-7">
        {r.follow_up_due && (
          <FollowUpAlert r={r} onNote={() => setNoting(true)} />
        )}
        {noting && <NoteFollowUp r={r} onDone={() => setNoting(false)} />}
        <div className="grid gap-4 sm:grid-cols-2">
          <ListeCherchable
            etiquette="Statut"
            etiquetteVisible={LABEL}
            compact
            options={options.statuses
              .filter((s) => s.value !== "lost")
              .map((s) => ({ valeur: s.value, libelle: s.label }))}
            valeur={r.status === "lost" ? "" : r.status}
            onChoisir={(v) =>
              v && v !== r.status && change({ status: v as RequestStatus })
            }
          />
          <ListeCherchable
            etiquette="Porteur·euse"
            etiquetteVisible={LABEL}
            compact
            options={[
              { valeur: "", libelle: "Personne pour l'instant" },
              ...options.people.map((p) => ({
                valeur: String(p.id),
                libelle: p.name,
              })),
            ]}
            valeur={r.owner ? String(r.owner.id) : ""}
            onChoisir={(v) => change({ owner_id: v ? Number(v) : null })}
          />
          <ListeCherchable
            etiquette="Origine"
            etiquetteVisible={LABEL}
            compact
            options={options.origins.map((o) => ({
              valeur: o.value,
              libelle: o.label,
            }))}
            valeur={r.origin}
            onChoisir={(v) => v !== r.origin && change({ origin: v })}
          />
          <TextField
            label="Montant estimé HTVA (€)"
            inputMode="decimal"
            value={amountText}
            onChange={(e) => setAmountText(e.target.value)}
            onBlur={saveAmount}
            onKeyDown={(e) =>
              e.key === "Enter" && (e.preventDefault(), saveAmount())
            }
          />
          <div className="sm:col-span-2">
            <ListeCherchable
              etiquette="Pôle"
              etiquetteVisible={LABEL}
              compact
              options={[
                { valeur: "", libelle: "Sans pôle" },
                ...options.poles.map((p) => ({
                  valeur: String(p.id),
                  libelle: p.label,
                })),
              ]}
              valeur={r.pole ? String(r.pole.id) : ""}
              onChoisir={(v) => change({ pole_id: v ? Number(v) : null })}
            />
          </div>
        </div>
        {r.status === "lost" && r.loss_reason && (
          <p className="m-0 rounded-2xl bg-tuile-rose px-4 py-3 text-[15px] text-encre">
            <span className="font-black">Perdue :</span> {r.loss_reason}
          </p>
        )}
        <section className="flex flex-col gap-2">
          <h3 className={LABEL}>Ça les intéresse aussi</h3>
          <div className="flex flex-wrap items-center justify-between gap-3">
            {r.interested.length === 0 ? (
              <span className="text-[15px] text-texte-discret">
                Personne pour l'instant.
              </span>
            ) : (
              <span className="flex flex-wrap gap-3">
                {r.interested.map((p) => (
                  <span
                    key={p.id}
                    className="inline-flex items-center gap-2 text-[15px] text-encre"
                  >
                    <Avatar name={p.name} size={26} />
                    {p.short_name}
                  </span>
                ))}
              </span>
            )}
            <span className="flex flex-wrap gap-2">
              {!r.owner && (
                <Button
                  onClick={() =>
                    take.mutate(undefined, {
                      onSuccess: () => toast("Tu portes cette demande"),
                    })
                  }
                  aria-disabled={take.isPending || undefined}
                >
                  Je m'en charge
                </Button>
              )}
              <Button
                aria-pressed={r.interested_by_me}
                onClick={() => interest.mutate()}
                aria-disabled={interest.isPending || undefined}
                icone={<Icon name="etoile" size={15} />}
              >
                {r.interested_by_me
                  ? "Ça ne m'intéresse plus"
                  : "Ça m'intéresse"}
              </Button>
            </span>
          </div>
        </section>
        <section className="flex flex-col gap-2.5">
          <h3 className={SECTION}>Derniers échanges</h3>
          {r.exchanges.length === 0 ? (
            <p className="m-0 text-[15px] text-texte-discret">
              Rien de noté sur la fiche pour l'instant.
            </p>
          ) : (
            <ul className="m-0 flex list-none flex-col gap-2 p-0">
              {r.exchanges.map((x) => (
                <li
                  key={x.id}
                  className="flex gap-2.5 text-[15px] leading-snug text-encre"
                >
                  <span className="mt-0.5 flex-none text-encre-douce">
                    <Icon name={KIND_ICONS[x.kind] ?? "notes"} size={15} />
                  </span>
                  <span>
                    <span className="font-black">
                      {KIND_LABELS[x.kind] ?? "Note"}
                    </span>
                    {x.author && ` par ${x.author.short_name}`}
                    {x.text && ` : ${x.text}`}{" "}
                    <span className="text-texte-discret">{shortDay(x.at)}</span>
                  </span>
                </li>
              ))}
            </ul>
          )}
          <Lien
            url={r.contact.url}
            className={`${LINK} self-start text-[15px]`}
          >
            Tout le fil sur la fiche de {r.contact.name}
          </Lien>
        </section>
        {update.isError && (
          <p role="alert" className="m-0 text-secondaire font-bold text-alerte">
            La demande n'a pas été modifiée. Réessaie.
          </p>
        )}
      </div>
      {losing ? (
        <LossReason
          onCancel={() => setLosing(false)}
          onLost={(reason) =>
            change(
              { status: "lost", loss_reason: reason },
              "Demande classée perdue",
            )
          }
          busy={update.isPending}
        />
      ) : (
        <footer className="flex flex-none flex-wrap items-center justify-between gap-2 border-t border-encre/10 px-4 py-3.5 pb-[max(0.875rem,env(safe-area-inset-bottom))] md:px-7">
          <Button
            variant="danger"
            onClick={() => setLosing(true)}
            aria-disabled={r.status === "lost" || undefined}
          >
            Perdue…
          </Button>
          <span className="flex gap-2">
            <Button
              onClick={() =>
                change({ status: "dropped" }, "Demande classée sans suite")
              }
              aria-disabled={r.status === "dropped" || undefined}
            >
              Sans suite
            </Button>
            <Button
              variant="primary"
              onClick={() => change({ status: "won" }, "Demande gagnée")}
              aria-disabled={r.status === "won" || undefined}
            >
              Gagnée
            </Button>
          </span>
        </footer>
      )}
    </>
  );
}

export const KIND_ICONS: Record<string, IconName> = {
  call: "telephone",
  meeting: "rencontre",
  email: "mail",
  visit: "lieu",
  linkedin: "linkedin",
  note: "notes",
};
const KIND_LABELS: Record<string, string> = {
  call: "Appel",
  meeting: "Rencontre",
  email: "E-mail",
  visit: "Visite",
  linkedin: "LinkedIn",
  note: "Note",
};

function FollowUpAlert({
  r,
  onNote,
}: {
  r: ContactRequestDetail;
  onNote: () => void;
}) {
  const postpone = usePostpone(r.id);
  const toast = useToast();
  return (
    <div
      role="status"
      className="flex gap-3 rounded-2xl bg-tuile-rose px-4 py-4"
    >
      <span className="mt-0.5 text-alerte">
        <Icon name="cloche" size={17} />
      </span>
      <div className="flex min-w-0 flex-col gap-2.5">
        <p className="m-0 text-[15px] leading-snug text-encre">
          <span className="font-black text-alerte">
            {r.follow_up_on
              ? "C'est le jour de relancer"
              : `${r.days_without_news} jours sans nouvelles de l'offre`}
          </span>
          <br />
          {r.owner
            ? `${r.owner.short_name} ${r.reminded_at ? `a été prévenu·e le ${shortDay(r.reminded_at)}` : "sera prévenu·e"}.`
            : "Personne ne la porte encore."}{" "}
          Rien ne part tout seul vers {r.organisation?.name ?? r.contact.name}.
        </p>
        <span className="flex flex-wrap gap-2">
          <Button onClick={onNote} icone={<Icon name="telephone" size={14} />}>
            Noter la relance
          </Button>
          <Button
            onClick={() =>
              postpone.mutate(7, {
                onSuccess: () => toast("Reportée de 7 jours"),
              })
            }
            aria-disabled={postpone.isPending || undefined}
          >
            Reporter de 7 jours
          </Button>
        </span>
      </div>
    </div>
  );
}

// « Noter la relance »: what was said goes to the person's card, and the 14 days start again.
export function NoteFollowUp({
  r,
  onDone,
}: {
  r: ContactRequestRow;
  onDone: () => void;
}) {
  const editor = useRef<EditeurHandle>(null);
  const fieldId = useId();
  const [kind, setKind] = useState("call");
  const [empty, setEmpty] = useState(false);
  const note = useNoteFollowUp(r.id);
  const toast = useToast();
  const submit = (e: FormEvent) => {
    e.preventDefault();
    const html = editor.current?.html() ?? "";
    if (!html.replace(/<[^>]*>/g, "").trim()) {
      setEmpty(true);
      editor.current?.focus();
      return;
    }
    setEmpty(false);
    note.mutate(
      { body: html, kind },
      { onSuccess: () => (toast("Relance notée sur la fiche"), onDone()) },
    );
  };
  return (
    <form
      onSubmit={submit}
      noValidate
      className="flex flex-col gap-3 rounded-2xl border border-encre/14 bg-white p-4"
    >
      <fieldset className="m-0 flex flex-wrap gap-2 border-0 p-0">
        <legend className={`${LABEL} mb-2`}>Relance par</legend>
        {(["call", "email", "linkedin", "meeting", "visit"] as const).map(
          (k) => (
            <label
              key={k}
              className={`relative inline-flex h-9 cursor-pointer items-center gap-1.5 rounded-full px-3.5 text-[14px] font-bold has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-prune ${kind === k ? "bg-encre text-white" : "bg-encre/6 text-encre"}`}
            >
              <input
                type="radio"
                name={`kind-${r.id}`}
                value={k}
                checked={kind === k}
                onChange={() => setKind(k)}
                className="sr-only"
              />
              <Icon name={KIND_ICONS[k]!} size={14} />
              {KIND_LABELS[k]}
            </label>
          ),
        )}
      </fieldset>
      <EditeurRiche
        ref={editor}
        id={fieldId}
        label="Ce qui s'est dit"
        placeholder="Ce qui s'est dit, la suite convenue…"
        initial=""
        hauteur="min-h-20"
        barreFixe
        invalid={empty}
      />
      {(empty || note.isError) && (
        <p role="alert" className="m-0 text-secondaire font-bold text-alerte">
          {empty
            ? "Écris ce qui s'est dit."
            : "La relance n'a pas été notée. Réessaie."}
        </p>
      )}
      <span className="flex justify-end gap-2">
        <Button onClick={onDone}>Annuler</Button>
        <Button
          type="submit"
          variant="primary"
          aria-disabled={note.isPending || undefined}
        >
          {note.isPending ? "Un instant…" : "Noter"}
        </Button>
      </span>
    </form>
  );
}

function LossReason({
  onCancel,
  onLost,
  busy,
}: {
  onCancel: () => void;
  onLost: (reason: string) => void;
  busy: boolean;
}) {
  const [reason, setReason] = useState("");
  const [tried, setTried] = useState(false);
  return (
    <form
      noValidate
      onSubmit={(e) => {
        e.preventDefault();
        setTried(true);
        if (reason.trim() && !busy) onLost(reason.trim());
      }}
      className="flex flex-none flex-col gap-3 border-t border-encre/10 px-4 py-3.5 pb-[max(0.875rem,env(safe-area-inset-bottom))] md:px-7"
    >
      <TextField
        label="Pourquoi est-elle perdue ?"
        autoFocus
        placeholder="Budget, calendrier, une autre structure…"
        value={reason}
        onChange={(e) => setReason(e.target.value)}
        erreur={
          tried && !reason.trim()
            ? "Donne la raison : elle sert à comprendre ce qu'on perd."
            : undefined
        }
      />
      <span className="flex justify-end gap-2">
        <Button onClick={onCancel}>Annuler</Button>
        <Button
          type="submit"
          variant="danger"
          aria-disabled={busy || undefined}
        >
          Classer perdue
        </Button>
      </span>
    </form>
  );
}

function NewRequestDrawer({
  options,
  contact: given,
  onClose,
}: {
  options: RequestOptions;
  contact: { id: string; label: string | null } | null;
  onClose: (id?: number) => void;
}) {
  const titleId = useId();
  const [contact, setContact] = useState<{ id: string; label: string | null }>(
    given ?? { id: "", label: null },
  );
  const [title, setTitle] = useState("");
  const [origin, setOrigin] = useState("email");
  const [pole, setPole] = useState("");
  const [owner, setOwner] = useState(String(options.me));
  const [tried, setTried] = useState(false);
  const create = useCreateRequest();
  const toast = useToast();
  const submit = (e: FormEvent) => {
    e.preventDefault();
    setTried(true);
    if (!contact.id || !title.trim() || create.isPending) return;
    create.mutate(
      {
        contact_id: Number(contact.id),
        title,
        origin,
        pole_id: pole ? Number(pole) : null,
        owner_id: owner ? Number(owner) : null,
      },
      {
        onSuccess: (r) => (
          toast("Demande ouverte"),
          onClose(r.contact_request.id)
        ),
      },
    );
  };
  return (
    <Tiroir titreId={titleId} onFermer={() => onClose()}>
      <form noValidate onSubmit={submit} className="flex h-full flex-col">
        <DrawerHead
          titleId={titleId}
          title="Nouvelle demande"
          onClose={() => onClose()}
        />
        <div className="flex min-h-0 flex-1 flex-col gap-4 overflow-y-auto px-4 py-5 md:px-7 md:py-6">
          <Field label="Qui demande">
            <ChoixCherche
              etiquette="Qui demande"
              valeur={contact.id}
              libelle={contact.label}
              chercher={searchContacts}
              invalide={tried && !contact.id}
              onChoisir={(id, label) => setContact({ id, label })}
            />
            {tried && !contact.id && (
              <span className="text-secondaire font-bold text-alerte">
                Choisis la personne ou l'organisation.
              </span>
            )}
          </Field>
          <TextField
            label="La demande"
            autoComplete="off"
            placeholder="Formation pour l'équipe, plants pour une haie…"
            value={title}
            onChange={(e) => setTitle(e.target.value)}
            erreur={
              tried && !title.trim()
                ? "Dis en quelques mots ce qui est demandé."
                : undefined
            }
          />
          <div className="grid gap-4 sm:grid-cols-2">
            <ListeCherchable
              etiquette="Origine"
              etiquetteVisible={LABEL}
              compact
              options={options.origins.map((o) => ({
                valeur: o.value,
                libelle: o.label,
              }))}
              valeur={origin}
              onChoisir={setOrigin}
            />
            <ListeCherchable
              etiquette="Pôle"
              etiquetteVisible={LABEL}
              compact
              options={[
                { valeur: "", libelle: "Sans pôle" },
                ...options.poles.map((p) => ({
                  valeur: String(p.id),
                  libelle: p.label,
                })),
              ]}
              valeur={pole}
              onChoisir={setPole}
            />
          </div>
          <ListeCherchable
            etiquette="Porteur·euse"
            etiquetteVisible={LABEL}
            compact
            options={[
              { valeur: "", libelle: "Personne pour l'instant" },
              ...options.people.map((p) => ({
                valeur: String(p.id),
                libelle: p.id === options.me ? `${p.name} (moi)` : p.name,
              })),
            ]}
            valeur={owner}
            onChoisir={setOwner}
          />
          <p className="m-0 text-secondaire text-texte-discret">
            Les demandes du Design Lab se suivent dans Terranova.
          </p>
          {create.isError && (
            <p
              role="alert"
              className="m-0 text-secondaire font-bold text-alerte"
            >
              La demande n'a pas été ouverte. Réessaie.
            </p>
          )}
        </div>
        <DrawerFoot
          label="Ouvrir la demande"
          busy={create.isPending}
          onCancel={() => onClose()}
        />
      </form>
    </Tiroir>
  );
}

function Field({ label, children }: { label: string; children: ReactNode }) {
  return (
    <div className="flex flex-col gap-1.5">
      <span aria-hidden="true" className={LABEL}>
        {label}
      </span>
      {children}
    </div>
  );
}
