import { useId, useRef, useState, type FormEvent } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useCreateHub, useNetworkHub, useNetwork, type NewHub, type HubStats } from "../../api/hubs";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { Failure, initialFailure } from "../../ui/Failure";
import { button as buttonClass, createButton as createButtonClass, card as cardClass, focus } from "../academy/AcademyLayout";
import { useArrivalAnnouncement, useFocusToArrival } from "../project/arrivalAnnouncement";
import { size } from "../project/Documents";

// Le réseau des hubs (v1 /network/hubs), réservé aux superadmins : la table
// des hubs et de leurs agrégats, la fiche d'un hub, et la création d'un hub
// clé-en-main (projet HQ, pôles par défaut, admin initial invité par e-mail).
// Agrégats seulement : jamais le contenu d'un hub (ISC-241).

const h1TitleClass = "m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none";
const linkClass = `font-bold text-prune underline ${focus}`;
const fieldClass = `block min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 py-2 text-[15px] text-encre aria-[invalid=true]:border-alerte ${focus}`;
const number = new Intl.NumberFormat("fr-BE");

const STATS: { cle: keyof HubStats; libelle: string; testId: string; valeur: (n: number) => string }[] = [
  { cle: "active_members", libelle: "Membres actifs", testId: "stat-active-members", valeur: (n) => number.format(n) },
  { cle: "active_projects", libelle: "Projets actifs", testId: "stat-active-projects", valeur: (n) => number.format(n) },
  { cle: "recordings_last_30d", libelle: "Activité (30 j)", testId: "stat-recordings-30d", valeur: (n) => number.format(n) },
  { cle: "nova_tokens", libelle: "Usage Nova (jetons)", testId: "stat-nova-tokens", valeur: (n) => number.format(n) },
  { cle: "storage_bytes", libelle: "Stockage", testId: "stat-storage", valeur: size },
];

const superadminRefusal = (err: unknown) => err instanceof ApiError && err.status === 403;

function Refusal() {
  return (
    <p role="alert" className="m-0 text-encre" data-testid="reseau-refus">
      Cette page est réservée aux superadmins.
    </p>
  );
}

function Loading() {
  return (
    <p role="status" className="m-0 text-texte-discret">
      Chargement…
    </p>
  );
}

function Ariane({ here }: { here?: string }) {
  return (
    <nav aria-label="Fil d'Ariane" className="text-sm text-texte-discret">
      <ol className="m-0 flex list-none flex-wrap items-center gap-x-2 p-0">
        <li className="flex items-center gap-x-2">
          {here ? (
            <Link to="/network/hubs" className={`inline-flex min-h-11 items-center ${linkClass}`}>
              Réseau des hubs
            </Link>
          ) : (
            <span aria-current="page">Réseau des hubs</span>
          )}
        </li>
        {here && (
          <li className="flex items-center gap-x-2">
            <span aria-hidden="true">›</span>
            <span aria-current="page">{here}</span>
          </li>
        )}
      </ol>
    </nav>
  );
}

export function HubNetwork() {
  const query = useNetwork();
  const d = query.data;
  const failure = initialFailure(query);
  const refuse = superadminRefusal(query.error) && !d;
  const title = useRef<HTMLHeadingElement>(null);
  useFocusToArrival(d ? "reseau" : failure || refuse ? "erreur" : null, title);
  const uid = useId();

  return (
    <div className="flex min-w-0 max-w-6xl flex-col gap-6" data-testid="network-hubs">
      <header className="flex flex-col gap-2">
        <Ariane />
        <div className="flex flex-wrap items-end justify-between gap-3">
          <h1 ref={title} tabIndex={-1} className={h1TitleClass}>
            Réseau des hubs
          </h1>
          {d && (
            <Link to="/network/hubs/new" className={createButtonClass} data-testid="new-hub">
              <span aria-hidden="true">+</span>Nouveau hub
            </Link>
          )}
        </div>
        <p className="m-0 text-encre-douce">Vue d'ensemble des hubs et de leur activité : agrégats uniquement.</p>
      </header>

      {refuse ? (
        <Refusal />
      ) : failure ? (
        <Failure quoi="le réseau des hubs" query={query} testId="reseau-echec" />
      ) : query.isPending ? (
        <Loading />
      ) : d ? (
        <>
          <p className="m-0 flex flex-wrap gap-x-6 gap-y-1">
            <Link to="/network/nova" className={`inline-flex min-h-11 items-center ${linkClass}`} data-testid="network-nova-skills-link">
              Savoirs de Nova
            </Link>
            <Link to="/network/impersonations" className={`inline-flex min-h-11 items-center ${linkClass}`} data-testid="network-impersonations-link">
              Prendre l'identité d'un utilisateur
            </Link>
            <Link to="/network/people-merges" className={`inline-flex min-h-11 items-center ${linkClass}`} data-testid="network-people-merges-link">
              Fusionner des personnes
            </Link>
          </p>

          <div
            className={`${cardClass} min-w-0 overflow-x-auto ${focus}`}
            tabIndex={0}
            role="region"
            aria-labelledby={`${uid}-table`}
            data-testid="network-hubs-table"
          >
            <table className="min-w-full border-collapse text-sm">
              <caption id={`${uid}-table`} className="sr-only">
                Hubs du réseau et leurs agrégats
              </caption>
              <thead>
                <tr className="text-left text-xs font-semibold uppercase tracking-wide text-texte-discret">
                  <th scope="col" className="px-4 py-3">
                    Hub
                  </th>
                  {STATS.map((s) => (
                    <th key={s.cle} scope="col" className="px-4 py-3 text-right">
                      {s.libelle}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {d.hubs.map((hub) => (
                  <tr key={hub.id} className="border-t border-encre/7" data-testid="hub-row" data-hub-id={hub.id}>
                    <th scope="row" className="px-4 py-3 text-left font-normal">
                      <Link to={`/network/hubs/${hub.id}`} className={`inline-flex min-h-11 items-center ${linkClass}`} data-testid="hub-link">
                        {hub.name}
                      </Link>{" "}
                      <span className="text-xs text-texte-discret">{hub.slug}</span>
                    </th>
                    {STATS.map((s) => (
                      <td key={s.cle} className="whitespace-nowrap px-4 py-3 text-right tabular-nums" data-testid={s.testId}>
                        {s.valeur(hub.stats[s.cle])}
                      </td>
                    ))}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </>
      ) : null}
    </div>
  );
}

export function HubRecord() {
  const { id } = useParams();
  const query = useNetworkHub(id);
  const hub = query.data;
  const failure = initialFailure(query);
  const refuse = superadminRefusal(query.error) && !hub;
  const absent = query.error instanceof ApiError && query.error.status === 404 && !hub;
  const title = useRef<HTMLHeadingElement>(null);
  const [announcement, announce] = useAnnouncer();
  useArrivalAnnouncement(!!hub, title, announce);
  useFocusToArrival(hub ? `hub-${hub.id}` : failure || refuse || absent ? "erreur" : null, title);

  return (
    <div className="flex min-w-0 max-w-4xl flex-col gap-6" data-testid="network-hub" data-hub-id={hub?.id}>
      <header className="flex flex-col gap-2">
        <Ariane here={hub?.name ?? "Hub"} />
        <div className="flex flex-wrap items-baseline gap-3">
          <h1 ref={title} tabIndex={-1} className={h1TitleClass} data-testid="hub-name">
            {hub?.name ?? "Hub"}
          </h1>
          {hub && <span className="rounded-full bg-fond-vide px-2.5 py-0.5 text-xs font-medium text-texte-discret ring-1 ring-inset ring-encre/10">{hub.slug}</span>}
        </div>
      </header>

      {refuse ? (
        <Refusal />
      ) : absent ? (
        <p role="alert" className="m-0 text-encre" data-testid="hub-absent">
          Ce hub n'existe pas.
        </p>
      ) : failure ? (
        <Failure quoi="ce hub" query={query} testId="hub-echec" />
      ) : query.isPending ? (
        <Loading />
      ) : hub ? (
        <>
          <dl className="m-0 flex flex-wrap gap-x-6 gap-y-1 text-sm text-encre-douce">
            <div>
              <dt className="inline font-semibold text-texte-discret">Langue :</dt>{" "}
              <dd className="inline">{LANGUAGES.find((l) => l.valeur === hub.default_locale)?.libelle ?? hub.default_locale}</dd>
            </div>
            <div>
              <dt className="inline font-semibold text-texte-discret">Pays :</dt> <dd className="inline">{hub.country || "non renseigné"}</dd>
            </div>
            <div>
              <dt className="inline font-semibold text-texte-discret">Devise :</dt> <dd className="inline">{hub.currency}</dd>
            </div>
          </dl>

          <ul className="m-0 grid list-none grid-cols-2 gap-4 p-0 sm:grid-cols-3 lg:grid-cols-5">
            {STATS.map((s) => (
              <li key={s.cle} className={`${cardClass} p-4`} data-testid={s.testId}>
                <p className="m-0 text-xs font-semibold uppercase tracking-wide text-texte-discret">{s.libelle}</p>
                <p className="m-0 mt-1 text-2xl font-semibold tabular-nums text-encre">{s.valeur(hub.stats[s.cle])}</p>
              </li>
            ))}
          </ul>

          <p className="m-0">
            <Link to="/network/impersonations" className={`inline-flex min-h-11 items-center ${linkClass}`} data-testid="hub-impersonate-link">
              Prendre l'identité d'un utilisateur
            </Link>
          </p>
          <p className="m-0 text-xs text-texte-discret">Cette interface n'affiche que des agrégats : jamais le contenu d'un hub.</p>
        </>
      ) : null}
      <p role="status" className="sr-only" data-testid="hub-annonce">
        {announcement}
      </p>
    </div>
  );
}

const LANGUAGES = [
  { valeur: "fr", libelle: "Français" },
  { valeur: "en", libelle: "English" },
];
const FIELDS: (keyof NewHub)[] = ["name", "slug", "default_locale", "country", "currency", "admin_email", "admin_name"];
const EMPTY: NewHub = { name: "", slug: "", default_locale: "fr", country: "", currency: "EUR", admin_email: "", admin_name: "" };

function fieldsOf(err: unknown) {
  if (!(err instanceof ApiError) || err.status !== 422) return [];
  const f = (err.details.error as { fields?: unknown } | undefined)?.fields;
  return Array.isArray(f) ? FIELDS.filter((c) => f.includes(c)) : [];
}

function sentenceOf(err: unknown) {
  if (err instanceof ApiError) {
    const e = err.details.error as { messages?: unknown } | undefined;
    if (Array.isArray(e?.messages) && e.messages.length) return e.messages.join(" ");
    if (err.status === 403) return "Seuls les superadmins créent un hub.";
  }
  return "Le hub n'a pas été créé : réessaie dans un instant.";
}

export function NewHubPage() {
  const navigate = useNavigate();
  const uid = useId();
  const title = useRef<HTMLHeadingElement>(null);
  const create = useCreateHub();
  const [input, setInput] = useState<NewHub>(EMPTY);
  const [invalid, setInvalid] = useState<(keyof NewHub)[]>([]);
  const [error, setError, nError] = useAlertText();
  const refs = useRef(new Map<keyof NewHub, HTMLInputElement | HTMLSelectElement>());
  const send = useRef<HTMLButtonElement>(null);
  useFocusToArrival("nouveau-hub", title);

  const set = (c: keyof NewHub) => (el: HTMLInputElement | HTMLSelectElement | null) => {
    if (el) refs.current.set(c, el);
    else refs.current.delete(c);
  };
  const change = (c: keyof NewHub) => (e: { target: { value: string } }) => setInput((s) => ({ ...s, [c]: e.target.value }));

  const refuse = (fields: (keyof NewHub)[], sentence: string) => {
    setInvalid(fields);
    setError(sentence);
    const first = FIELDS.find((c) => fields.includes(c));
    (first ? refs.current.get(first) : send.current)?.focus();
  };

  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (create.isPending) return;
    const missing: (keyof NewHub)[] = [];
    const sentences: string[] = [];
    if (!input.name.trim()) {
      missing.push("name");
      sentences.push("Donne un nom au hub.");
    }
    if (!input.admin_email.trim()) {
      missing.push("admin_email");
      sentences.push("Indique l'e-mail de l'admin initial.");
    }
    if (missing.length) return refuse(missing, sentences.join(" "));
    setInvalid([]);
    setError(null);
    create.mutate(input, {
      onSuccess: (hub) => void navigate(`/network/hubs/${hub.id}`, { state: { annonce: `Hub « ${hub.name} » créé. L'admin initial a reçu son invitation.` } }),
      onError: (err) => refuse(fieldsOf(err), sentenceOf(err)),
    });
  };

  const attributes = (c: keyof NewHub) => ({
    id: `${uid}-${c}`,
    ref: set(c),
    value: input[c],
    onChange: change(c),
    "aria-invalid": invalid.includes(c) || undefined,
    "aria-describedby":
      [invalid.includes(c) && error ? `${uid}-erreur` : null, c === "slug" || c === "admin_email" ? `${uid}-${c}-aide` : null].filter(Boolean).join(" ") ||
      undefined,
    className: fieldClass,
  });
  const label = (c: keyof NewHub, text: string, required = false) => (
    <label htmlFor={`${uid}-${c}`} className="mb-1 block text-sm font-semibold text-encre">
      {text}
      {required && <span className="font-normal text-texte-discret"> (obligatoire)</span>}
    </label>
  );

  return (
    <div className="flex min-w-0 max-w-xl flex-col gap-6" data-testid="new-hub-form">
      <header className="flex flex-col gap-2">
        <Ariane here="Nouveau hub" />
        <h1 ref={title} tabIndex={-1} className={h1TitleClass}>
          Nouveau hub
        </h1>
        <p className="m-0 text-encre-douce">Un hub clé-en-main : projet HQ, pôles par défaut et un admin invité par e-mail.</p>
      </header>

      <form noValidate onSubmit={submit} className={`${cardClass} flex flex-col gap-4 p-5`}>
        <div>
          {label("name", "Nom", true)}
          <input type="text" autoComplete="off" {...attributes("name")} />
        </div>
        <div>
          {label("slug", "Identifiant (slug)")}
          <input type="text" autoComplete="off" {...attributes("slug")} />
          <p id={`${uid}-slug-aide`} className="m-0 mt-1 text-xs text-texte-discret">
            Laisser vide pour le dériver automatiquement du nom.
          </p>
        </div>
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
          <div className="min-w-0">
            {label("default_locale", "Langue")}
            <select {...attributes("default_locale")}>
              {LANGUAGES.map((l) => (
                <option key={l.valeur} value={l.valeur} lang={l.valeur}>
                  {l.libelle}
                </option>
              ))}
            </select>
          </div>
          <div className="min-w-0">
            {label("country", "Pays")}
            <input type="text" autoComplete="off" {...attributes("country")} />
          </div>
          <div className="min-w-0">
            {label("currency", "Devise")}
            <input type="text" autoComplete="off" {...attributes("currency")} />
          </div>
        </div>
        <hr className="m-0 border-encre/7" />
        <div>
          {label("admin_email", "E-mail de l'admin initial", true)}
          <input type="email" autoComplete="off" {...attributes("admin_email")} />
          <p id={`${uid}-admin_email-aide`} className="m-0 mt-1 text-xs text-texte-discret">
            Cette personne reçoit une invitation pour poser son mot de passe et devient admin du hub.
          </p>
        </div>
        <div>
          {label("admin_name", "Nom de l'admin")}
          <input type="text" autoComplete="off" {...attributes("admin_name")} />
        </div>
        {error && (
          <p key={nError} id={`${uid}-erreur`} role="alert" className="m-0 text-sm font-semibold text-alerte">
            {error}
          </p>
        )}
        <div className="flex flex-wrap items-center gap-3">
          <button
            ref={send}
            type="submit"
            aria-disabled={create.isPending || undefined}
            className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}
            data-testid="submit-hub"
          >
            {create.isPending ? "Création…" : "Créer le hub"}
          </button>
          <Link to="/network/hubs" className={`inline-flex min-h-11 items-center ${linkClass}`}>
            Annuler
          </Link>
        </div>
      </form>
    </div>
  );
}
