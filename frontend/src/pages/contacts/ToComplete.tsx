import { useState } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import {
  useAcceptSuggestions,
  useDismissSuggestions,
  useRefreshSuggestions,
  useSuggestions,
  type Coverage,
  type Suggestion,
  type SuggestionDetails,
  type SuggestionKind,
} from "../../api/contactSuggestions";
import { useMe } from "../../api/me";
import { Avatar } from "../../ui/Avatar";
import { Button, FOCUS, IconButton } from "../../ui/Button";
import { TextField } from "../../ui/Champs";
import { Echec, echecInitial } from "../../ui/Echec";
import { Icon, type IconName } from "../../ui/Icon";
import { Skeleton, ToastProvider, useToast } from "../../ui/Retours";
import { ContactsLens } from "./LensNav";

// « À compléter » (Michael, 2026-12-30): what the domains, the registrations
// and the shared mailboxes say of the cards. The organisation comes first.
// Nothing is written without a click; what is set aside never comes back.
// One may also look in one's own mailbox: what it says is shown to nobody else.

const KINDS: Record<
  SuggestionKind,
  { chip: string; icon: IconName; label: string }
> = {
  organisation: {
    chip: "Organisations",
    icon: "marketplace",
    label: "Organisation",
  },
  name: { chip: "Noms", icon: "crayon", label: "Nom" },
  phone: { chip: "Téléphones", icon: "telephone", label: "Téléphone" },
  email: { chip: "Adresses", icon: "mail", label: "Autre adresse" },
  place: { chip: "Communes", icon: "lieu", label: "Commune" },
  new_contact: {
    chip: "Nouveaux contacts",
    icon: "ajouter",
    label: "Nouveau contact",
  },
};
const ORDER = Object.keys(KINDS) as SuggestionKind[];
const FIELDS: Record<string, string> = {
  name: "Nom de l'organisation",
  first_name: "Prénom",
  last_name: "Nom",
  organisation: "Organisation",
  phone: "Téléphone",
  postal_code: "Code postal",
  city: "Commune",
};
const REASONS: Record<string, string> = {
  organisation_name_missing: "Écris le nom de l'organisation.",
  name_missing: "Écris au moins un nom.",
  already_decided: "Quelqu'un vient déjà de s'en occuper.",
};
const PAGE = 40;
const SURFACE =
  "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";

const count = (n: number, one: string, many: string) =>
  `${n} ${n > 1 ? many : one}`;
const day = (iso: string) =>
  new Date(`${iso}T12:00:00`).toLocaleDateString("fr-BE", {
    day: "numeric",
    month: "short",
    year: "numeric",
  });
// Without the name of its organisation, a line cannot be added as it is.
const ready = (s: Suggestion) =>
  s.kind === "organisation"
    ? !!s.organisation || !!s.details.name
    : s.kind !== "new_contact" ||
      !!(s.details.first_name || s.details.last_name || s.details.organisation);

function origin(s: Suggestion) {
  if (s.source === "domain") return `D'après son adresse en @${s.evidence}`;
  if (s.source === "registration")
    return `Ville de départ, inscription du ${day(s.seen_on!)}`;
  if (s.own)
    return `Email reçu dans ta boîte, le ${day(s.seen_on!)}. Personne d'autre ne voit cette ligne`;
  return `Email reçu dans ${s.evidence}, le ${day(s.seen_on!)}`;
}

export function ToComplete() {
  return (
    <ToastProvider>
      <ContactsLens>
        <Page />
      </ContactsLens>
    </ToastProvider>
  );
}

function Page() {
  const me = useMe();
  const lens = me.data ? me.data.grants.includes("contacto") : null;
  const list = useSuggestions(lens === true);
  const refresh = useRefreshSuggestions();
  const toast = useToast();
  const refused =
    lens === false ||
    (list.error instanceof ApiError && list.error.status === 403);
  const d = list.data;
  // Which of the two searches runs: the hub's, or the one in one's own mailbox.
  const searching = refresh.isPending ? refresh.variables : null;
  const search = (own: boolean) =>
    !refresh.isPending &&
    refresh.mutate(own, {
      onSuccess: (r) => {
        const found = r.contact_suggestions.rows.filter((s) => s.own).length;
        toast(
          own
            ? `${count(found, "proposition", "propositions")} de ta boîte`
            : "La liste est à jour",
        );
      },
      onError: () => toast("La recherche n'a pas abouti"),
    });
  return (
    <div className="flex min-w-0 flex-col gap-6">
      <header className="flex flex-wrap items-start justify-between gap-4">
        <div className="min-w-0 max-w-2xl">
          <h1
            tabIndex={-1}
            className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none"
          >
            À compléter
          </h1>
          <p className="m-0 mt-1 text-encre-douce">
            Ce que les inscriptions et les emails des boîtes partagées disent
            déjà de nos contacts. Tu ajoutes, tu corriges ou tu ignores.
          </p>
        </div>
        {d && !refused && (
          <div data-page-actions="" className="flex flex-wrap gap-2">
            {d.own_mailbox && (
              <Button
                icone={<Icon name="mail" size={14} />}
                title={`Lire aussi ${d.own_mailbox}. Personne d'autre ne verra ce qui en vient avant que tu l'ajoutes`}
                aria-disabled={refresh.isPending || undefined}
                onClick={() => search(true)}
              >
                {searching === true
                  ? "Recherche en cours…"
                  : "Chercher dans ma boîte"}
              </Button>
            )}
            <Button
              icone={<Icon name="recherche" size={14} />}
              aria-disabled={refresh.isPending || undefined}
              onClick={() => search(false)}
            >
              {searching === false
                ? "Recherche en cours…"
                : "Chercher à nouveau"}
            </Button>
          </div>
        )}
      </header>
      {refused ? (
        <div role="alert" className="rounded-[22px] bg-white p-6">
          <h2 className="m-0 text-xl font-black text-encre">Accès réservé</h2>
          <p className="mb-0 mt-2 text-encre-douce">
            Cette page est réservée aux personnes qui ont la lentille Contacts
            dans ce hub.
          </p>
        </div>
      ) : echecInitial(list) ? (
        <Echec quoi="ce qui est à compléter" requete={list} />
      ) : !d ? (
        <Skeleton lignes={6} label="Chargement de ce qui est à compléter" />
      ) : (
        <>
          <CoverageCard c={d.coverage} />
          <Rows rows={d.rows} />
          {!d.mail && (
            <p className="m-0 text-sm text-encre-douce">
              Ce qui vient des emails se montre aux personnes qui ont l'espace
              Mail.
            </p>
          )}
        </>
      )}
    </div>
  );
}

function CoverageCard({ c }: { c: Coverage }) {
  const measures = [
    { label: "Organisation", n: c.with_organisation },
    { label: "Email", n: c.with_email },
    { label: "Téléphone", n: c.with_phone },
    { label: "Commune", n: c.with_city },
  ];
  return (
    <section
      aria-label="Où en sont les fiches"
      className={`${SURFACE} p-4 sm:p-5`}
    >
      <h2 className="m-0 text-[17px] font-black text-encre">
        Où en sont les {c.people} personnes
      </h2>
      <dl className="m-0 mt-4 grid grid-cols-2 gap-x-6 gap-y-4 lg:grid-cols-4">
        {measures.map((m) => {
          const share = c.people ? Math.round((m.n / c.people) * 100) : 0;
          return (
            <div key={m.label} className="min-w-0">
              <dt className="text-sm text-encre-douce">{m.label}</dt>
              <dd className="m-0">
                <span className="flex items-baseline gap-2">
                  <span className="text-[1.6rem] font-black leading-tight tabular-nums text-encre">
                    {share} %
                  </span>
                  <span className="text-sm tabular-nums text-texte-discret">
                    {m.n} sur {c.people}
                  </span>
                </span>
                <span
                  aria-hidden="true"
                  className="mt-1.5 block h-1.5 overflow-hidden rounded-full bg-tuile-lavande"
                >
                  <span
                    className="block h-full rounded-full bg-prune"
                    style={{ width: `${share}%` }}
                  />
                </span>
              </dd>
            </div>
          );
        })}
      </dl>
    </section>
  );
}

function Rows({ rows }: { rows: Suggestion[] }) {
  const [filter, setFilter] = useState<SuggestionKind | "all">("all");
  const [shown, setShown] = useState(PAGE);
  const accept = useAcceptSuggestions();
  const toast = useToast();
  const kinds = ORDER.filter((k) => rows.some((r) => r.kind === k));
  // The last line of a kind may just have left.
  const kind = filter !== "all" && kinds.includes(filter) ? filter : "all";
  if (rows.length === 0)
    return (
      <div className="rounded-[22px] border border-dashed border-encre/20 px-6 py-10 text-center">
        <p className="m-0 font-black text-encre">Rien à compléter</p>
        <p className="m-0 mt-1 text-encre-douce">
          Les inscriptions et les emails sont relus chaque nuit : ce qu'ils
          apprennent de neuf arrivera ici.
        </p>
      </div>
    );
  const visible = kind === "all" ? rows : rows.filter((r) => r.kind === kind);
  const byContact = new Map<string, Suggestion[]>();
  for (const r of visible) {
    const key = r.contact ? `c${r.contact.id}` : `s${r.id}`;
    byContact.set(key, [...(byContact.get(key) ?? []), r]);
  }
  const groups = [...byContact.values()];
  const all = visible.filter(ready);
  return (
    <section aria-label="Propositions" className="flex min-w-0 flex-col gap-3">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div
          role="group"
          aria-label="Filtrer"
          className="-mx-1 flex max-w-full gap-1.5 overflow-x-auto px-1 py-1 [scrollbar-width:none]"
        >
          {(["all", ...kinds] as const).map((k) => (
            <button
              key={k}
              type="button"
              aria-pressed={k === kind}
              onClick={() => {
                setFilter(k);
                setShown(PAGE);
              }}
              className={`inline-flex h-10 flex-none items-center gap-1.5 rounded-full px-3.5 text-secondaire font-bold md:h-8 ${FOCUS} ${k === kind ? "bg-encre text-white" : "bg-white text-encre-douce ring-1 ring-inset ring-encre/12 hover:bg-canevas"}`}
            >
              {k === "all" ? "Tout" : KINDS[k].chip}
              <span className="tabular-nums opacity-75">
                {k === "all"
                  ? rows.length
                  : rows.filter((r) => r.kind === k).length}
              </span>
            </button>
          ))}
        </div>
        {kind !== "all" && all.length > 1 && (
          <Button
            icone={<Icon name="check" size={14} />}
            aria-disabled={accept.isPending || undefined}
            onClick={() =>
              !accept.isPending &&
              accept.mutate(
                all.slice(0, 200).map((s) => ({ id: s.id })),
                {
                  onSuccess: (r) =>
                    toast(
                      r.refused.length
                        ? `${count(r.accepted, "ajout", "ajouts")}, ${r.refused.length} à revoir`
                        : count(r.accepted, "ajout", "ajouts"),
                    ),
                  onError: () => toast("Rien n'a pu être ajouté"),
                },
              )
            }
          >
            {accept.isPending
              ? "Ajout en cours…"
              : `Ajouter les ${Math.min(all.length, 200)}`}
          </Button>
        )}
      </div>
      <ul className="m-0 flex list-none flex-col gap-3 p-0">
        {groups.slice(0, shown).map((g) => (
          <Group key={g[0]!.contact?.id ?? `s${g[0]!.id}`} rows={g} />
        ))}
      </ul>
      {groups.length > shown && (
        <Button className="self-center" onClick={() => setShown(shown + PAGE)}>
          {`Voir ${Math.min(PAGE, groups.length - shown)} fiches de plus`}
        </Button>
      )}
    </section>
  );
}

function Group({ rows }: { rows: Suggestion[] }) {
  const { contact, details } = rows[0]!;
  const name =
    contact?.name ??
    ([details.first_name, details.last_name].filter(Boolean).join(" ") ||
      details.organisation ||
      details.email!);
  const email = contact ? contact.email : details.email;
  return (
    <li
      className={`${SURFACE} grid gap-x-6 gap-y-3 p-4 sm:p-5 xl:grid-cols-[16rem_minmax(0,1fr)]`}
    >
      <div className="flex min-w-0 items-center gap-3 self-start">
        <Avatar name={name} size={36} outline={false} />
        <div className="min-w-0">
          {contact ? (
            <Link
              to={contact.url.replace("/app", "")}
              className={`block truncate rounded text-[17px] font-black leading-snug text-encre no-underline hover:underline ${FOCUS}`}
            >
              {name}
            </Link>
          ) : (
            <span className="block truncate text-[17px] font-black leading-snug text-encre">
              {name}
            </span>
          )}
          {email && email !== name && (
            <span className="block truncate text-sm text-encre-douce">
              {email}
            </span>
          )}
        </div>
      </div>
      <ul className="m-0 flex min-w-0 list-none flex-col gap-3 p-0">
        {rows.map((s) => (
          <Line key={s.id} s={s} />
        ))}
      </ul>
    </li>
  );
}

function summary(s: Suggestion) {
  const d = s.details;
  switch (s.kind) {
    case "organisation":
      return s.organisation?.name ?? d.name;
    case "name":
      return `${d.first_name} ${d.last_name}`;
    case "phone":
      return d.phone;
    case "email":
      return d.email;
    case "place":
      return [d.postal_code, d.city].filter(Boolean).join(" ");
    case "new_contact":
      return (
        [
          (d.first_name || d.last_name) && d.organisation,
          d.phone,
          d.city,
        ]
          .filter(Boolean)
          .join(" · ") || "Une personne à qui on a répondu, sans fiche"
      );
  }
}

function Line({ s }: { s: Suggestion }) {
  const accept = useAcceptSuggestions();
  const dismiss = useDismissSuggestions();
  const toast = useToast();
  const [fields, setFields] = useState<SuggestionDetails>(s.details);
  const [editing, setEditing] = useState(!ready(s));
  const [error, setError] = useState("");
  const editable = Object.keys(FIELDS).filter(
    (k) => k in s.details && !s.organisation,
  );
  const busy = accept.isPending || dismiss.isPending;
  const kind = KINDS[s.kind];
  const text = summary(s);
  const add = () => {
    if (busy) return;
    setError("");
    accept.mutate([{ id: s.id, details: editing ? fields : undefined }], {
      onSuccess: (r) => {
        const reason = r.refused[0]?.reason;
        if (reason) {
          setError(REASONS[reason] ?? reason);
          setEditing(editable.length > 0);
        } else
          toast(
            s.kind === "new_contact" ? "Contact créé" : "Ajouté sur la fiche",
          );
      },
      onError: () => setError("L'ajout n'a pas abouti. Réessaie."),
    });
  };
  return (
    <li className="flex min-w-0 flex-col gap-3 border-0 border-t border-solid border-encre/8 pt-3 xl:first:border-t-0 xl:first:pt-0">
      <div className="flex min-w-0 flex-wrap items-center gap-x-3 gap-y-2.5">
        <span
          aria-hidden="true"
          className="inline-flex size-8 flex-none items-center justify-center rounded-full bg-tuile-lavande text-prune"
        >
          <Icon name={kind.icon} size={15} />
        </span>
        <div className="min-w-0 flex-1 basis-52">
          <p className="m-0 text-[15px] leading-snug text-encre">
            <span className="text-encre-douce">{kind.label}</span>{" "}
            {text ? (
              <span className="font-bold break-words">{text}</span>
            ) : (
              <span className="italic text-texte-discret">à nommer</span>
            )}
          </p>
          <p className="m-0 text-sm leading-snug text-texte-discret">
            {origin(s)}
            {s.kind === "organisation" && !s.organisation && text
              ? ". Sa fiche sera créée"
              : ""}
          </p>
        </div>
        <div className="ml-auto flex flex-none items-center gap-2">
          {editable.length > 0 && !editing && (
            <IconButton
              label="Corriger avant d'ajouter"
              onClick={() => setEditing(true)}
            >
              <Icon name="crayon" size={14} />
            </IconButton>
          )}
          <Button
            aria-disabled={busy || undefined}
            onClick={() =>
              !busy &&
              dismiss.mutate([s.id], {
                onSuccess: () => toast("Ignoré, on ne le proposera plus"),
                onError: () => setError("Ça n'a pas abouti. Réessaie."),
              })
            }
          >
            Ignorer
          </Button>
          <Button variant="create" aria-disabled={busy || undefined} onClick={add}>
            {s.kind === "new_contact" ? "Créer" : "Ajouter"}
          </Button>
        </div>
      </div>
      {editing && editable.length > 0 && (
        <form
          onSubmit={(e) => {
            e.preventDefault();
            add();
          }}
          className="grid gap-3 sm:grid-cols-2 sm:pl-11"
        >
          {editable.map((k) => (
            <TextField
              key={k}
              label={FIELDS[k]!}
              value={fields[k] ?? ""}
              onChange={(e) => setFields({ ...fields, [k]: e.target.value })}
            />
          ))}
          <button type="submit" className="hidden" />
        </form>
      )}
      {error && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte sm:pl-11">
          {error}
        </p>
      )}
    </li>
  );
}
