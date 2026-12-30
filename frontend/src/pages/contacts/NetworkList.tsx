import {
  useEffect,
  useId,
  useMemo,
  useState,
  type FormEvent,
  type ReactNode,
} from "react";
import {
  Navigate,
  useNavigate,
  useParams,
  useSearchParams,
} from "react-router";
import { ApiError } from "../../api/client";
import { searchContacts } from "../../api/contactRequests";
import {
  LIST_COLORS,
  useAddEntry,
  useContactList,
  useContactLists,
  useCreateList,
  useDeleteList,
  useProposeToRequest,
  useRemoveEntry,
  useUpdateEntry,
  useUpdateList,
  type ContactListPage,
  type ContactListSummary,
  type ListColor,
  type ListEntry,
} from "../../api/contactLists";
import { useMe } from "../../api/me";
import { Avatar } from "../../ui/Avatar";
import { Button, FOCUS } from "../../ui/Button";
import { TextField } from "../../ui/Fields";
import { Failure, initialFailure } from "../../ui/Failure";
import { Icon } from "../../ui/Icon";
import { SearchableList } from "../../ui/SearchableList";
import { ConfirmationModal } from "../../ui/ConfirmationModal";
import { Skeleton, ToastProvider, useToast } from "../../ui/Feedback";
import { SideDrawer } from "../../ui/Drawer";
import { AppLink } from "../academy/directory/Layout";
import { SearchedChoice } from "../administration/SearchSelect";
import { DrawerFoot, DrawerHead } from "../mail/Drawer";
import { ContactsLens } from "./LensNav";
import { NetworkMap } from "./NetworkMap";

// « Listes réseau » (CRM lot 3, mock-up of 2026-12-24): the typed categories of
// the collective (garden contractors, landowners, project holders…), each
// member with their know-how and their commune on a map. With a request chosen,
// the nearest come first and « Ajouter à la demande » writes their name on the
// requester's card. Nothing is ever sent to anybody.

const LABEL = "text-libelle font-black text-encre";
const SKILL =
  "inline-flex h-6 items-center rounded-full bg-tuile-lavande px-2.5 text-[13px] font-bold text-encre";

export function NetworkLists() {
  const lists = useContactLists();
  const first = lists.data?.lists[0];
  if (first) return <Navigate to={`/contacts/lists/${first.id}`} replace />;
  return (
    <ToastProvider>
      <ContactsLens>
        {lists.isError ? (
          <Failure quoi="les listes réseau" query={lists} />
        ) : (
          <Skeleton lignes={6} label="Chargement des listes" />
        )}
      </ContactsLens>
    </ToastProvider>
  );
}

export function NetworkList() {
  return (
    <ToastProvider>
      <ContactsLens>
        <NetworkPage />
      </ContactsLens>
    </ToastProvider>
  );
}

function NetworkPage() {
  const id = Number(useParams().id);
  const me = useMe();
  const lens = me.data ? me.data.grants.includes("contacto") : null;
  const [address, setAddress] = useSearchParams();
  const params = useMemo(() => {
    const p = new URLSearchParams();
    for (const key of ["skill", "province", "request_id"]) {
      const v = address.get(key);
      if (v) p.set(key, v);
    }
    return p;
  }, [address]);
  const page = useContactList(id, params);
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
    (page.error instanceof ApiError && page.error.status === 403);
  const d = page.data;
  const rows = d?.rows ?? [];
  const chosen = Number(address.get("entry")) || null;
  const selected =
    rows.find((r) => r.id === chosen) ??
    (d?.request ? rows.find((r) => r.km !== null) : undefined) ??
    null;
  const editing = address.get("edit");
  const entryOpen = Number(address.get("change")) || null;

  if (refused)
    return (
      <div role="alert" className="rounded-[22px] bg-white p-6">
        <h1 className="m-0 text-xl font-black text-encre">Accès réservé</h1>
        <p className="mb-0 mt-2 text-encre-douce">
          Les listes réseau sont réservées aux personnes qui ont la lentille
          Contacts dans ce hub.
        </p>
      </div>
    );
  if (initialFailure(page)) return <Failure quoi="la liste" query={page} />;
  if (!d) return <Skeleton lignes={6} label="Chargement de la liste" />;

  const color = LIST_COLORS[d.list.color];
  const filtered = !!(address.get("skill") || address.get("province"));
  return (
    <div className="flex min-w-0 flex-col gap-5">
      <header className="flex flex-wrap items-start justify-between gap-4">
        <div className="min-w-0 max-w-2xl">
          <h1
            tabIndex={-1}
            className="m-0 flex items-center gap-3 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none"
          >
            {d.list.name}
            {d.admin && (
              <button
                type="button"
                onClick={() => set({ edit: "list" })}
                aria-label="Modifier la liste"
                className={`inline-flex size-9 flex-none items-center justify-center rounded-full text-encre-douce hover:bg-encre/5 hover:text-encre ${FOCUS}`}
              >
                <Icon name="pencil" size={17} />
              </button>
            )}
          </h1>
          {d.list.description && (
            <p className="m-0 mt-1 text-encre-douce">{d.list.description}</p>
          )}
        </div>
        <Button variant="primary" onClick={() => set({ edit: "add" })}>
          Ajouter
        </Button>
      </header>

      <div className="grid grid-cols-2 gap-2 sm:flex sm:flex-wrap">
        {d.list.skills.length > 0 && (
          <div className="sm:w-52">
            <SearchableList
              compact
              etiquette="Savoir-faire"
              options={[
                { valeur: "", libelle: "Savoir-faire : tous" },
                ...d.list.skills.map((s) => ({ valeur: s, libelle: s })),
              ]}
              valeur={address.get("skill") ?? ""}
              onChoose={(v) => set({ skill: v || null, entry: null })}
            />
          </div>
        )}
        <div className="sm:w-48">
          <SearchableList
            compact
            etiquette="Province"
            options={[
              { valeur: "", libelle: "Province : toutes" },
              ...d.provinces.map((p) => ({ valeur: p, libelle: p })),
            ]}
            valeur={address.get("province") ?? ""}
            onChoose={(v) => set({ province: v || null, entry: null })}
          />
        </div>
        <div className="col-span-2 sm:w-96">
          <SearchableList
            compact
            etiquette="Près de la demande"
            options={[
              { valeur: "", libelle: "Près de : aucune demande" },
              ...d.requests.map((r) => ({
                valeur: String(r.id),
                libelle: `${r.contact} · ${r.title}`,
                groupe: "Demandes en cours",
              })),
            ]}
            valeur={address.get("request_id") ?? ""}
            onChoose={(v) => set({ request_id: v || null, entry: null })}
          />
        </div>
      </div>

      {rows.length === 0 ? (
        <div className="rounded-[22px] border border-dashed border-encre/20 px-6 py-10 text-center">
          <p className="m-0 font-black text-encre">
            {filtered
              ? "Personne avec ces filtres"
              : "Personne dans cette liste"}
          </p>
          <p className="m-0 mt-1 text-encre-douce">
            {filtered
              ? "Retire un filtre pour revoir toute la liste."
              : "« Ajouter » y range un contact, avec son savoir-faire."}
          </p>
        </div>
      ) : (
        <div className="grid min-w-0 gap-5 lg:grid-cols-[minmax(0,22rem)_minmax(0,1fr)] lg:items-start">
          <ul
            aria-label={`Membres : ${d.list.name}`}
            className="order-2 m-0 flex list-none flex-col gap-3 p-0 lg:order-1"
          >
            {rows.map((r) => (
              <MemberCard
                key={r.id}
                row={r}
                selected={r.id === selected?.id}
                onSelect={() => set({ entry: String(r.id) })}
                onChange={() => set({ change: String(r.id) })}
              />
            ))}
          </ul>
          <div className="order-1 flex min-w-0 flex-col gap-3 lg:sticky lg:top-6 lg:order-2">
            <NetworkMap
              rows={rows}
              color={color}
              selected={selected?.id ?? null}
              onSelect={(e) => set({ entry: String(e) })}
              request={d.request}
              label={d.list.name}
            />
            {d.request && selected && <Proposal page={d} row={selected} />}
          </div>
        </div>
      )}

      {editing === "add" && (
        <AddDrawer list={d.list} onClose={() => set({ edit: null })} />
      )}
      {editing === "list" && d.admin && (
        <ListDrawer list={d.list} onClose={() => set({ edit: null })} />
      )}
      {editing === "new" && d.admin && (
        <ListDrawer onClose={() => set({ edit: null })} />
      )}
      {entryOpen && rows.find((r) => r.id === entryOpen) && (
        <EntryDrawer
          list={d.list}
          row={rows.find((r) => r.id === entryOpen)!}
          onClose={() => set({ change: null })}
        />
      )}
    </div>
  );
}

function MemberCard({
  row,
  selected,
  onSelect,
  onChange,
}: {
  row: ListEntry;
  selected: boolean;
  onSelect: () => void;
  onChange: () => void;
}) {
  const where = [row.organisation?.name, row.city].filter(Boolean).join(" · ");
  return (
    <li
      className={`relative rounded-[18px] border p-4 transition-colors ${selected ? "border-encre/40 bg-tuile-lavande/50" : "border-encre/12 bg-white hover:border-encre/25"}`}
      aria-current={selected || undefined}
    >
      <div className="flex items-start gap-3">
        <Avatar name={row.contact.name} size={36} outline={false} />
        <div className="min-w-0 flex-1">
          <button
            type="button"
            onClick={onSelect}
            className={`block max-w-full truncate rounded text-left font-black text-encre after:absolute after:inset-0 after:rounded-[18px] ${FOCUS}`}
          >
            {row.contact.name}
          </button>
          {where && (
            <p className="m-0 truncate text-[15px] text-encre-douce">{where}</p>
          )}
        </div>
        {row.km !== null && (
          <span className="flex-none text-sm font-bold tabular-nums text-prune">
            {row.km} km
          </span>
        )}
      </div>
      {row.skills.length > 0 && (
        <ul
          aria-label="Savoir-faire"
          className="m-0 mt-3 flex list-none flex-wrap gap-1.5 p-0"
        >
          {row.skills.map((s) => (
            <li key={s} className={SKILL}>
              {s}
            </li>
          ))}
        </ul>
      )}
      {row.note && (
        <p className="m-0 mt-3 text-[15px] text-texte-discret">{row.note}</p>
      )}
      {!row.city && (
        <p className="m-0 mt-3 text-[15px] text-texte-discret">
          Commune inconnue : elle n'est pas sur la carte.
        </p>
      )}
      {selected && (
        <div className="relative z-10 mt-3 flex flex-wrap gap-x-4 gap-y-1 text-[15px]">
          <AppLink
            url={row.contact.url}
            className={`rounded font-bold text-prune underline underline-offset-2 hover:text-encre ${FOCUS}`}
          >
            Ouvrir la fiche
          </AppLink>
          <button
            type="button"
            onClick={onChange}
            className={`rounded font-bold text-prune underline underline-offset-2 hover:text-encre ${FOCUS}`}
          >
            Modifier
          </button>
        </div>
      )}
    </li>
  );
}

function Proposal({ page, row }: { page: ContactListPage; row: ListEntry }) {
  const propose = useProposeToRequest();
  const toast = useToast();
  const request = page.request!;
  const [done, setDone] = useState<number | null>(null);
  useEffect(() => setDone(null), [row.id, request.id]);
  const first = row.contact.person
    ? row.contact.name.split(" ")[0]
    : row.contact.name;
  return (
    <div className="flex flex-col gap-3 rounded-[18px] bg-tuile-pousse/70 px-4 py-3.5 sm:flex-row sm:items-center">
      <span
        aria-hidden="true"
        className="hidden size-9 flex-none items-center justify-center rounded-full bg-white text-encre sm:inline-flex"
      >
        <Icon name="link" size={16} />
      </span>
      <p className="m-0 flex-1 text-[15px] text-encre">
        {row.km !== null ? (
          <b>
            {first} est à {row.km} km de {request.contact}.
          </b>
        ) : (
          <b>{first} n'a pas de commune connue.</b>
        )}{" "}
        Proposer son nom pour « {request.title} » ? Ça reste entre nous : rien
        n'est envoyé à personne.
      </p>
      <Button
        className="flex-none"
        aria-disabled={propose.isPending || done === row.id || undefined}
        onClick={() =>
          !propose.isPending &&
          done !== row.id &&
          propose.mutate(
            { request_id: request.id, contact_id: row.contact.id },
            {
              onSuccess: () => (
                setDone(row.id),
                toast(`Noté sur la fiche de ${request.contact}`)
              ),
            },
          )
        }
      >
        {done === row.id ? "Ajouté à la demande" : "Ajouter à la demande"}
      </Button>
    </div>
  );
}

function SkillChoices({
  skills,
  value,
  onChange,
}: {
  skills: string[];
  value: string[];
  onChange: (v: string[]) => void;
}) {
  if (skills.length === 0) return null;
  return (
    <fieldset className="m-0 flex flex-col gap-2 border-0 p-0">
      <legend className={`${LABEL} mb-2 p-0`}>Savoir-faire</legend>
      <div className="flex flex-wrap gap-2">
        {skills.map((s) => {
          const on = value.includes(s);
          return (
            <button
              key={s}
              type="button"
              aria-pressed={on}
              onClick={() =>
                onChange(on ? value.filter((v) => v !== s) : [...value, s])
              }
              className={`inline-flex h-9 items-center gap-1.5 rounded-full px-3.5 text-[14px] font-bold ${FOCUS} ${on ? "bg-encre text-white" : "border border-encre/14 bg-white text-encre"}`}
            >
              {on && <Icon name="check" size={14} />}
              {s}
            </button>
          );
        })}
      </div>
    </fieldset>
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

function AddDrawer({
  list,
  onClose,
}: {
  list: ContactListSummary;
  onClose: () => void;
}) {
  const titleId = useId();
  const [contact, setContact] = useState<{ id: string; label: string | null }>({
    id: "",
    label: null,
  });
  const [skills, setSkills] = useState<string[]>([]);
  const [note, setNote] = useState("");
  const [tried, setTried] = useState(false);
  const add = useAddEntry(list.id);
  const toast = useToast();
  const twice =
    add.error instanceof ApiError && add.error.code === "already_in_list";
  const submit = (e: FormEvent) => {
    e.preventDefault();
    setTried(true);
    if (!contact.id || add.isPending) return;
    add.mutate(
      { contact_id: Number(contact.id), skills, note },
      { onSuccess: () => (toast(`Ajouté à « ${list.name} »`), onClose()) },
    );
  };
  return (
    <SideDrawer titleId={titleId} onClose={onClose}>
      <form noValidate onSubmit={submit} className="flex h-full flex-col">
        <DrawerHead
          titleId={titleId}
          title={`Ajouter à « ${list.name} »`}
          onClose={onClose}
        />
        <div className="flex min-h-0 flex-1 flex-col gap-5 overflow-y-auto px-4 py-5 md:px-7 md:py-6">
          <Field label="Le contact">
            <SearchedChoice
              etiquette="Le contact"
              valeur={contact.id}
              libelle={contact.label}
              search={searchContacts}
              invalid={tried && !contact.id}
              onChoose={(id, label) => setContact({ id, label })}
            />
            {tried && !contact.id && (
              <span className="text-secondaire font-bold text-alerte">
                Choisis la personne ou l'organisation.
              </span>
            )}
          </Field>
          <SkillChoices
            skills={list.skills}
            value={skills}
            onChange={setSkills}
          />
          <TextField
            label="Une ligne pour l'équipe"
            autoComplete="off"
            maxLength={160}
            placeholder="Partenaire depuis 2023, formée à l'Academy…"
            value={note}
            onChange={(e) => setNote(e.target.value)}
          />
          <p className="m-0 text-secondaire text-texte-discret">
            Sur la carte, on ne montre que sa commune, jamais son adresse.
          </p>
          {add.isError && (
            <p
              role="alert"
              className="m-0 text-secondaire font-bold text-alerte"
            >
              {twice
                ? "Ce contact est déjà dans la liste."
                : "Le contact n'a pas été ajouté. Réessaie."}
            </p>
          )}
        </div>
        <DrawerFoot label="Ajouter" busy={add.isPending} onCancel={onClose} />
      </form>
    </SideDrawer>
  );
}

function EntryDrawer({
  list,
  row,
  onClose,
}: {
  list: ContactListSummary;
  row: ListEntry;
  onClose: () => void;
}) {
  const titleId = useId();
  const [skills, setSkills] = useState(row.skills);
  const [note, setNote] = useState(row.note);
  const [asking, setAsking] = useState(false);
  const update = useUpdateEntry(list.id);
  const remove = useRemoveEntry(list.id);
  const toast = useToast();
  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (update.isPending) return;
    update.mutate(
      { entry_id: row.id, skills, note },
      { onSuccess: () => (toast("Enregistré"), onClose()) },
    );
  };
  return (
    <SideDrawer titleId={titleId} onClose={onClose}>
      <form noValidate onSubmit={submit} className="flex h-full flex-col">
        <DrawerHead
          titleId={titleId}
          title={row.contact.name}
          onClose={onClose}
        />
        <div className="flex min-h-0 flex-1 flex-col gap-5 overflow-y-auto px-4 py-5 md:px-7 md:py-6">
          <SkillChoices
            skills={list.skills}
            value={skills}
            onChange={setSkills}
          />
          <TextField
            label="Une ligne pour l'équipe"
            autoComplete="off"
            maxLength={160}
            value={note}
            onChange={(e) => setNote(e.target.value)}
          />
          <div>
            <Button variant="danger" onClick={() => setAsking(true)}>
              Retirer de la liste
            </Button>
          </div>
          {(update.isError || remove.isError) && (
            <p
              role="alert"
              className="m-0 text-secondaire font-bold text-alerte"
            >
              Ça n'a pas marché. Réessaie.
            </p>
          )}
        </div>
        <DrawerFoot
          label="Enregistrer"
          busy={update.isPending}
          onCancel={onClose}
        />
      </form>
      {asking && (
        <ConfirmationModal
          titre={`Retirer ${row.contact.name} de « ${list.name} » ?`}
          libelle="Retirer"
          danger
          envoi={remove.isPending}
          onCancel={() => setAsking(false)}
          onConfirm={() =>
            remove.mutate(row.id, {
              onSuccess: () => (toast("Retiré de la liste"), onClose()),
            })
          }
        >
          Sa fiche contact reste telle quelle.
        </ConfirmationModal>
      )}
    </SideDrawer>
  );
}

const COLOR_NAMES: Record<ListColor, string> = {
  lime: "Pousse",
  brown: "Écorce",
  navy: "Nuit",
  orange: "Abricot",
  slate: "Ardoise",
  red: "Griotte",
  green: "Feuillage",
  plum: "Prune",
};

function ListDrawer({
  list,
  onClose,
}: {
  list?: ContactListSummary;
  onClose: () => void;
}) {
  const titleId = useId();
  const lists = useContactLists();
  const [name, setName] = useState(list?.name ?? "");
  const [description, setDescription] = useState(list?.description ?? "");
  const [color, setColor] = useState<ListColor>(list?.color ?? "slate");
  const [skills, setSkills] = useState((list?.skills ?? []).join(", "));
  const [tried, setTried] = useState(false);
  const [asking, setAsking] = useState(false);
  const create = useCreateList();
  const update = useUpdateList(list?.id ?? 0);
  const destroy = useDeleteList(list?.id ?? 0);
  const toast = useToast();
  const navigate = useNavigate();
  const save = list ? update : create;
  const taken = save.error instanceof ApiError && save.error.status === 422;
  const submit = (e: FormEvent) => {
    e.preventDefault();
    setTried(true);
    if (!name.trim() || save.isPending) return;
    const fields = {
      name: name.trim(),
      description: description.trim(),
      color,
      skills: skills
        .split(",")
        .map((s) => s.trim())
        .filter(Boolean),
    };
    if (list)
      update.mutate(fields, {
        onSuccess: () => (toast("Liste enregistrée"), onClose()),
      });
    else
      create.mutate(fields, {
        onSuccess: (r) => (
          toast("Liste créée"),
          navigate(`/contacts/lists/${r.contact_list.id}`, { replace: true })
        ),
      });
  };
  const others = (lists.data?.lists ?? []).filter((l) => l.id !== list?.id);
  return (
    <SideDrawer titleId={titleId} onClose={onClose}>
      <form noValidate onSubmit={submit} className="flex h-full flex-col">
        <DrawerHead
          titleId={titleId}
          title={list ? "Modifier la liste" : "Nouvelle liste"}
          onClose={onClose}
        />
        <div className="flex min-h-0 flex-1 flex-col gap-5 overflow-y-auto px-4 py-5 md:px-7 md:py-6">
          <TextField
            label="Nom"
            autoComplete="off"
            value={name}
            onChange={(e) => setName(e.target.value)}
            erreur={
              tried && !name.trim() ? "Donne un nom à la liste." : undefined
            }
          />
          <TextField
            label="En une phrase"
            autoComplete="off"
            maxLength={240}
            placeholder="Qui on y range, et à quoi elle sert"
            value={description}
            onChange={(e) => setDescription(e.target.value)}
          />
          <fieldset className="m-0 border-0 p-0">
            <legend className={`${LABEL} mb-2 p-0`}>Couleur</legend>
            <div className="flex flex-wrap gap-2">
              {(Object.keys(LIST_COLORS) as ListColor[]).map((c) => (
                <label key={c} className="cursor-pointer">
                  <input
                    type="radio"
                    name="color"
                    value={c}
                    checked={color === c}
                    onChange={() => setColor(c)}
                    className="peer sr-only"
                  />
                  <span
                    className={`inline-flex h-9 items-center gap-2 rounded-full border px-3 text-[14px] font-bold text-encre peer-focus-visible:outline-2 peer-focus-visible:outline-offset-2 peer-focus-visible:outline-prune ${color === c ? "border-encre bg-encre/5" : "border-encre/14 bg-white"}`}
                  >
                    <span
                      aria-hidden="true"
                      className="size-3 rounded-full"
                      style={{ background: LIST_COLORS[c] }}
                    />
                    {COLOR_NAMES[c]}
                  </span>
                </label>
              ))}
            </div>
          </fieldset>
          <TextField
            label="Savoir-faire"
            aide="Séparés par des virgules. Un savoir-faire retiré quitte aussi les membres qui l'avaient."
            autoComplete="off"
            placeholder="Plantation, Taille, Entretien"
            value={skills}
            onChange={(e) => setSkills(e.target.value)}
          />
          {list && others.length > 0 && (
            <div>
              <Button variant="danger" onClick={() => setAsking(true)}>
                Supprimer la liste
              </Button>
            </div>
          )}
          {save.isError && (
            <p
              role="alert"
              className="m-0 text-secondaire font-bold text-alerte"
            >
              {taken
                ? "Une liste porte déjà ce nom."
                : "La liste n'a pas été enregistrée. Réessaie."}
            </p>
          )}
        </div>
        <DrawerFoot
          label={list ? "Enregistrer" : "Créer la liste"}
          busy={save.isPending}
          onCancel={onClose}
        />
      </form>
      {asking && list && (
        <ConfirmationModal
          titre={`Supprimer « ${list.name} » ?`}
          libelle="Supprimer"
          danger
          envoi={destroy.isPending}
          onCancel={() => setAsking(false)}
          onConfirm={() =>
            destroy.mutate(undefined, {
              onSuccess: () => (
                toast("Liste supprimée"),
                navigate(`/contacts/lists/${others[0]!.id}`, { replace: true })
              ),
            })
          }
        >
          Ses {list.count} membres gardent leur fiche contact : seule la liste
          disparaît.
        </ConfirmationModal>
      )}
    </SideDrawer>
  );
}
