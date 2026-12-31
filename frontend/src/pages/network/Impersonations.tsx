import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  useStartImpersonation,
  useOpenMemberSpace,
  useTakenIdentity,
  type Candidate,
  type MemberSpaceCandidate,
  type OpenSession,
  type PastSession,
} from "../../api/network";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { TIMEZONE } from "../../lib/dates";
import { Failure, initialFailure } from "../../ui/Failure";
import { button as buttonClass, card as cardClass, focus } from "../academy/AcademyLayout";
import { useFocusToArrival } from "../project/arrivalAnnouncement";

// « Prendre l'identité d'un utilisateur » (v1 /network/impersonations), réservé
// aux superadmins : voir exactement l'écran de la personne qui signale un
// problème. Les sessions en cours (celles de plus de 24 h signalées), une
// recherche par nom, prénom ou e-mail (une ligne par personne ET par hub, car on
// entre dans UN hub), et le journal. « Entrer » demande au serveur de basculer
// la session de ce navigateur, puis l'écran recharge l'adresse qu'il rend.
// Les membres NON ACTIFS (aucune adhésion d'équipe, juste l'Espace Membre)
// suivent la liste : pour eux, « Ouvrir son Espace Membre » passe par le jeton
// d'impersonation du portail, comme depuis la fiche contact.

const fieldClass = `block min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 py-2 text-[15px] text-encre ${focus}`;
const subheadingClass = "m-0 mb-3 text-sm font-semibold uppercase tracking-[0.12em] text-texte-discret";

const when = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit", timeZone: TIMEZONE }).format(
    new Date(iso),
  );

function sentenceOf(err: unknown) {
  if (err instanceof ApiError) {
    const m = (err.details.error as { message?: unknown } | undefined)?.message;
    if (typeof m === "string") return m;
    if (err.status === 403) return "Seuls les superadmins prennent l'identité d'un utilisateur.";
    if (err.status === 404) return "Cette personne ou ce hub n'existe plus. Relance la recherche.";
  }
  return "La prise d'identité n'a pas démarré : réessaie dans un instant.";
}

export function TakenIdentity() {
  const [params, setParams] = useSearchParams();
  const q = (params.get("q") ?? "").trim();
  const query = useTakenIdentity(q);
  const d = query.data;
  const failure = initialFailure(query);
  const refuse = query.error instanceof ApiError && query.error.status === 403 && !d;
  const title = useRef<HTMLHeadingElement>(null);
  const [announcement, announce] = useAnnouncer();
  useFocusToArrival(d ? "prises-identite" : failure ? "erreur" : null, title);

  return (
    <div className="flex min-w-0 max-w-3xl flex-col gap-8" data-testid="prises-identite">
      <header className="flex flex-col gap-2">
        <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
          Prendre l'identité d'un utilisateur
        </h1>
        <p className="m-0 text-encre-douce">
          Pour voir exactement l'écran de la personne qui signale un problème. Chaque prise d'identité est journalisée, et un bandeau reste affiché pendant
          toute la session.
        </p>
      </header>

      {refuse ? (
        <p role="alert" className="m-0 text-encre" data-testid="prises-identite-refus">
          Cette page est réservée aux superadmins.
        </p>
      ) : failure ? (
        <Failure what="les prises d'identité" query={query} testId="prises-identite-echec" />
      ) : query.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : d ? (
        <>
          {d.open.length > 0 && <InProgress sessions={d.open} />}
          <Search
            q={q}
            search={(reason) => setParams(reason ? { q: reason } : {}, { replace: false })}
            results={d.query === q ? d : null}
            inProgress={query.isFetching}
            announce={announce}
          />
          <Journal sessions={d.journal} />
        </>
      ) : null}
      <p role="status" className="sr-only" data-testid="prises-identite-annonce">
        {announcement}
      </p>
    </div>
  );
}

function InProgress({ sessions }: { sessions: OpenSession[] }) {
  const uid = useId();
  return (
    <section aria-labelledby={`${uid}-t`} data-testid="prises-identite-en-cours">
      <h2 id={`${uid}-t`} className={subheadingClass}>
        Sessions en cours
      </h2>
      <ul className="m-0 flex list-none flex-col gap-2 p-0">
        {sessions.map((s) => (
          <li key={s.id} className={`${cardClass} flex flex-wrap items-center gap-x-3 gap-y-1 px-4 py-3 text-sm`} data-testid="prise-identite-ouverte">
            <span className="min-w-0 flex-1">
              <strong className="text-encre">{s.superadmin.name}</strong> <span className="text-texte-discret">en tant que</span>{" "}
              <strong className="text-encre">{s.target.name}</strong> <span className="text-texte-discret">· {s.hub.name}</span>
            </span>
            {s.stale && (
              <span
                className="rounded-full bg-tuile-rose px-2.5 py-0.5 text-xs font-semibold text-ton-erreur ring-1 ring-inset ring-alerte/20"
                data-testid="prise-identite-oubliee"
              >
                Ouverte depuis plus de 24 h
              </span>
            )}
            <span className="text-xs text-texte-discret">Depuis le {when(s.started_at)}</span>
          </li>
        ))}
      </ul>
    </section>
  );
}

type Results = { results: Candidate[]; truncated: boolean; results_max: number; portal_results: MemberSpaceCandidate[]; portal_truncated: boolean };

function account(r: Results) {
  const n = r.results.length + r.portal_results.length;
  if (n === 0) return "Aucune personne ne correspond.";
  if (r.truncated || r.portal_truncated) return `Plus de ${r.results_max} personnes : affine la recherche.`;
  return `${n} ${n === 1 ? "personne trouvée" : "personnes trouvées"}.`;
}

function Search({
  q,
  search,
  results: results,
  inProgress,
  announce,
}: {
  q: string;
  search: (reason: string) => void;
  results: Results | null;
  inProgress: boolean;
  announce: (t: string) => void;
}) {
  const uid = useId();
  const [input, setInput] = useState(q);
  const start = useStartImpersonation();
  const open = useOpenMemberSpace();
  const busy = start.isPending || open.isPending;
  const [error, setError, nError] = useAlertText();
  const [incoming, setIncoming] = useState<string | null>(null);
  const buttons = useRef(new Map<string, HTMLButtonElement>());
  const expected = useRef<string | null>(null);

  // Le résultat d'une recherche se dit une fois arrivé, pour le motif demandé.
  useEffect(() => {
    if (!results || expected.current !== q) return;
    expected.current = null;
    announce(account(results));
  }, [results, q, announce]);

  const send = (ev: FormEvent) => {
    ev.preventDefault();
    const reason = input.trim();
    setError(null);
    // La même recherche une seconde fois ne change pas l'adresse : rien ne
    // repart, mais le compte se redit.
    if (reason && reason === q && results) return announce(account(results));
    expected.current = reason || null;
    search(reason);
  };

  const enter = (c: Candidate) => {
    const key = `${c.user_id}-${c.hub.id}`;
    if (busy) return;
    setError(null);
    setIncoming(key);
    start.mutate(
      { user_id: c.user_id, hub_id: c.hub.id },
      {
        // Le serveur a basculé la session : on recharge, l'écran est celui de la personne.
        onSuccess: (r) => window.location.assign(r.redirect),
        onError: (err) => {
          setIncoming(null);
          setError(sentenceOf(err));
          buttons.current.get(key)?.focus();
        },
      },
    );
  };

  const openSpace = (c: MemberSpaceCandidate) => {
    const key = `membre-${c.member_id}`;
    if (busy) return;
    setError(null);
    setIncoming(key);
    open.mutate(
      { member_id: c.member_id },
      {
        // L'adresse de connexion du portail : elle pose la session de l'Espace Membre, en prise d'identité.
        onSuccess: (r) => window.location.assign(r.redirect),
        onError: (err) => {
          setIncoming(null);
          setError(sentenceOf(err));
          buttons.current.get(key)?.focus();
        },
      },
    );
  };

  const buttonRef = (key: string) => (el: HTMLButtonElement | null) => {
    if (el) buttons.current.set(key, el);
    else buttons.current.delete(key);
  };

  return (
    <section aria-labelledby={`${uid}-t`} data-testid="prises-identite-recherche">
      <h2 id={`${uid}-t`} className={subheadingClass}>
        Chercher une personne
      </h2>
      <form onSubmit={send} role="search" aria-labelledby={`${uid}-t`} className="flex flex-col gap-2">
        <label htmlFor={`${uid}-q`} className="text-sm font-medium text-encre-douce">
          Nom, prénom ou e-mail
        </label>
        <div className="flex flex-wrap items-center gap-2">
          <input
            id={`${uid}-q`}
            type="search"
            value={input}
            onChange={(e) => setInput(e.target.value)}
            autoComplete="off"
            aria-describedby={`${uid}-aide`}
            className={`${fieldClass} flex-1`}
          />
          <button type="submit" className={`${buttonClass} bg-encre text-white`}>
            Chercher
          </button>
        </div>
        <p id={`${uid}-aide`} className="m-0 text-xs text-texte-discret">
          La liste de tous les membres de tous les hubs ne tiendrait pas à l'écran : tape une partie du nom, du prénom ou de l'adresse e-mail.
        </p>
      </form>

      {q && (
        <div className="mt-6" aria-busy={inProgress && !results ? true : undefined}>
          <h3 className={subheadingClass}>Résultats</h3>
          {error && (
            <p key={nError} role="alert" className="m-0 mb-3 text-sm font-semibold text-alerte">
              {error}
            </p>
          )}
          {!results ? (
            <p className="m-0 text-sm text-texte-discret">Recherche…</p>
          ) : results.results.length + results.portal_results.length === 0 ? (
            <p className="m-0 rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret" data-testid="prises-identite-aucun">
              Aucune personne ne correspond à cette recherche.
            </p>
          ) : (
            <>
              {(results.truncated || results.portal_truncated) && (
                <p className="m-0 mb-3 text-sm text-encre-douce" data-testid="prises-identite-tronque">
                  Plus de {results.results_max} personnes correspondent : affine la recherche.
                </p>
              )}
              {results.results.length > 0 && (
                <ul className={`${cardClass} m-0 flex list-none flex-col divide-y divide-encre/7 p-0`}>
                  {results.results.map((c) => {
                    const key = `${c.user_id}-${c.hub.id}`;
                    const here = incoming === key;
                    return (
                      <li key={key} className="flex flex-col gap-2 px-4 py-3 text-sm sm:flex-row sm:items-center sm:gap-3" data-testid="prise-identite-candidat">
                        <span className="min-w-0 flex-1">
                          <span className="block font-semibold text-encre">{c.name}</span>
                          {c.email && <span className="block text-xs text-texte-discret [overflow-wrap:anywhere]">{c.email}</span>}
                          <span className="block text-xs font-semibold text-encre-douce" data-testid="prise-identite-hub">
                            {c.hub.name}
                          </span>
                        </span>
                        <span className="flex flex-none items-center gap-2">
                          <span
                            className="rounded-full bg-tuile-lavande px-2.5 py-0.5 text-xs font-semibold text-encre-douce"
                            data-testid="prise-identite-role"
                            data-role={c.role}
                          >
                            {c.role_label}
                          </span>
                          <button
                            ref={buttonRef(key)}
                            type="button"
                            onClick={() => enter(c)}
                            aria-disabled={busy || undefined}
                            aria-label={`Entrer en tant que ${c.display_name}, dans ${c.hub.name}`}
                            data-testid="prise-identite-entrer"
                            className={`${buttonClass} bg-encre text-sm text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}
                          >
                            {here ? "Entrée…" : "Entrer"}
                          </button>
                        </span>
                      </li>
                    );
                  })}
                </ul>
              )}
              {results.portal_results.length > 0 && (
                <SingleMemberSpace
                  candidates={results.portal_results}
                  incoming={incoming}
                  busy={busy}
                  open_action={openSpace}
                  buttonRef={buttonRef}
                  afterTeam={results.results.length > 0}
                />
              )}
            </>
          )}
        </div>
      )}
    </section>
  );
}

function SingleMemberSpace({
  candidates: candidates,
  incoming,
  busy,
  open_action: open,
  buttonRef,
  afterTeam,
}: {
  candidates: MemberSpaceCandidate[];
  incoming: string | null;
  busy: boolean;
  open_action: (c: MemberSpaceCandidate) => void;
  buttonRef: (key: string) => (el: HTMLButtonElement | null) => void;
  afterTeam: boolean;
}) {
  const uid = useId();
  return (
    <div className={afterTeam ? "mt-6" : undefined} data-testid="prises-identite-espace-membre">
      <h4 id={`${uid}-t`} className="m-0 text-sm font-semibold text-encre">
        Membres non actifs
      </h4>
      <p className="m-0 mb-3 text-xs text-texte-discret">
        Ces personnes n'ont que l'Espace Membre, sans accès d'équipe dans un hub. Tu ouvres leur Espace Membre tel qu'elles le voient, sans pouvoir y agir en
        leur nom.
      </p>
      <ul aria-labelledby={`${uid}-t`} className={`${cardClass} m-0 flex list-none flex-col divide-y divide-encre/7 p-0`}>
        {candidates.map((c) => {
          const key = `membre-${c.member_id}`;
          const here = incoming === key;
          return (
            <li key={key} className="flex flex-col gap-2 px-4 py-3 text-sm sm:flex-row sm:items-center sm:gap-3" data-testid="prise-identite-membre">
              <span className="min-w-0 flex-1">
                <span className="block font-semibold text-encre">{c.name}</span>
                {c.email && <span className="block text-xs text-texte-discret [overflow-wrap:anywhere]">{c.email}</span>}
                {c.hubs.length > 0 && (
                  <span className="block text-xs font-semibold text-encre-douce" data-testid="prise-identite-membre-hubs">
                    {c.hubs.map((h) => h.name).join(", ")}
                  </span>
                )}
              </span>
              <span className="flex flex-none items-center gap-2">
                <span className="rounded-full bg-tuile-pousse px-2.5 py-0.5 text-xs font-semibold text-encre-douce" data-testid="prise-identite-membre-role">
                  {c.role_label}
                </span>
                <button
                  ref={buttonRef(key)}
                  type="button"
                  onClick={() => open(c)}
                  aria-disabled={busy || undefined}
                  aria-label={`Ouvrir l'Espace Membre de ${c.name}`}
                  data-testid="prise-identite-ouvrir-espace"
                  className={`${buttonClass} bg-encre text-sm text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}
                >
                  {here ? "Ouverture…" : "Ouvrir son Espace Membre"}
                </button>
              </span>
            </li>
          );
        })}
      </ul>
    </div>
  );
}

function Journal({ sessions }: { sessions: PastSession[] }) {
  const uid = useId();
  return (
    <section aria-labelledby={`${uid}-t`} data-testid="prises-identite-journal">
      <h2 id={`${uid}-t`} className={subheadingClass}>
        Journal
      </h2>
      {sessions.length === 0 ? (
        <p className="m-0 rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret">Aucune prise d'identité enregistrée.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0">
          {sessions.map((s) => (
            <li
              key={s.id}
              className="flex flex-wrap items-center gap-x-3 gap-y-1 rounded-xl border border-encre/10 bg-white/70 px-4 py-2.5 text-sm text-encre-douce"
              data-testid="prise-identite-passee"
            >
              <span className="min-w-0 flex-1">
                <span className="font-semibold text-encre">{s.superadmin.name}</span> en tant que{" "}
                <span className="font-semibold text-encre">{s.target.name}</span> · {s.hub.name}
                {s.target_role_label ? ` · ${s.target_role_label}` : ""}
              </span>
              <span className="text-xs text-texte-discret">
                Du {when(s.started_at)} au {when(s.ended_at)}
              </span>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
