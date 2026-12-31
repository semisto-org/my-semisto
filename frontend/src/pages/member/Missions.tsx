import { useEffect, useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useMissionAction, useMissionsMember, type MissionCard, type Idea, type MissionsMember, type Quest } from "../../api/memberMissions";
import { useAnnouncer } from "../../lib/announce";
import { classesButton, ButtonContent } from "../../ui/Button";
import { PageHeader } from "../../ui/PageHeader";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import "../../styles/memberSpace.css";

// « Food Forest Heroes » (v2), les missions bénévoles de l'Espace Membre,
// d'après la v1 /my/missions (`my_semisto/missions/index` et ses partiels) :
// la recherche et les chantiers (dans l'adresse), la quête de Semeur, « Pour
// toi », les missions à pourvoir, le rendez-vous de la semaine, les idées et
// leur « +1 », puis les missions en cours, accomplies, et les archivées pour
// l'admin. La page d'une mission, sa création et sa modification sont dans
// MemberMission.tsx et MissionForm.tsx.

export const NBSP = " ";
export const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
export const card = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
export const serif = "font-[family-name:var(--font-display)] font-medium text-encre";
const pillClass = `inline-flex min-h-11 items-center gap-1.5 rounded-full px-4 text-sm font-bold no-underline ${focus}`;
export const lightPill = `${pillClass} text-encre-douce ring-1 ring-inset ring-encre/15 hover:text-encre hover:ring-prune`;
export const darkPill = `${pillClass} bg-encre text-white hover:bg-encre-douce`;

export const STATUSES: Record<string, string> = {
  proposed: "bg-white text-encre-douce ring-1 ring-inset ring-encre/15",
  open: "bg-tuile-lavande text-prune",
  filled: "bg-tuile-ble text-ton-attention",
  completed: "bg-tuile-pousse text-ton-succes",
  archived: "bg-encre/7 text-encre-douce",
};

export function Badge({ children, className = "bg-encre/7 text-encre-douce", testId }: { children: ReactNode; className?: string; testId?: string }) {
  return (
    <span className={`inline-flex max-w-full items-center gap-1 rounded-full px-2 py-0.5 text-xs font-semibold [overflow-wrap:anywhere] ${className}`} data-testid={testId}>
      {children}
    </span>
  );
}

// Une pousse, l'image des missions quand il n'y a pas de photo (la v1 dessine un arbre).
export function Sprout({ size }: { size: number }) {
  return (
    <svg aria-hidden="true" width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round">
      <path d="M12 21v-9M12 12c0-4 3-7 7-7 0 4-3 7-7 7zM12 14c0-3-2.5-5.5-6-5.5 0 3 2.5 5.5 6 5.5z" />
    </svg>
  );
}

export function Missions() {
  const [params, setParams] = useSearchParams();
  const q = params.get("q") ?? "";
  const category = params.get("category") ?? "";
  const query = useMissionsMember(q, category);
  const h1 = useRef<HTMLHeadingElement>(null);
  const d = query.data;
  // Un premier chargement en échec garde aussi le focus sur la page (le titre).
  useFocusToArrival(d ? "missions-membre" : query.errorUpdateCount > 0 ? "missions-membre-echec" : null, h1);
  const field = useRef<HTMLInputElement>(null);
  // « Effacer » disparaît sous le doigt : le focus revient au champ de recherche.
  const [renderField, setRenderField] = useState(false);
  useEffect(() => {
    if (!renderField || q) return;
    setRenderField(false);
    field.current?.focus();
  }, [renderField, q]);
  // Chaque recherche envoyée se redit, même quand elle ne change rien.
  const [sendings, setSendings] = useState(0);
  const [announcement, announce] = useAnnouncer();
  const [input, setInput] = useState(q);
  useEffect(() => setInput(q), [q]);

  // Le compte des missions à pourvoir se redit quand la recherche ou le
  // chantier change (le titre de la section le porte aussi).
  const filter = `${q}|${category}|${sendings}`;
  const last = useRef<string | null>(null);
  // Pendant la relecture, les données sont encore celles de l'ancienne
  // recherche : on attend la réponse plutôt que d'annoncer un compte périmé.
  useEffect(() => {
    if (!d || query.isPlaceholderData || query.isFetching) return;
    if (last.current !== null && last.current !== filter) {
      announce(`${d.open.length} mission${d.open.length > 1 ? "s" : ""} à pourvoir${d.q ? ` pour « ${d.q} »` : ""}${d.category ? `, ${d.categories.find((c) => c.key === d.category)?.label ?? ""}` : ""}.`);
    }
    last.current = filter;
  }, [d, filter, query.isPlaceholderData, query.isFetching, announce]);

  const navigate = (next: { q?: string; category?: string }) => {
    const p = new URLSearchParams();
    const nq = next.q ?? q;
    const nc = next.category ?? category;
    if (nq) p.set("q", nq);
    if (nc) p.set("category", nc);
    setParams(p);
  };
  const search = (e: FormEvent) => {
    e.preventDefault();
    navigate({ q: input.trim().slice(0, 100) });
    setSendings((n) => n + 1);
  };

  if (query.errorUpdateCount > 0 && !d) {
    const code = query.error instanceof ApiError ? query.error.code : null;
    return (
      <Frame h1={h1}>
        {memberRefusal(code) ?? <Failure quoi="les missions" reread={() => query.refetch()} inProgress={query.isFetching} attempt={query.errorUpdateCount} />}
      </Frame>
    );
  }

  return (
    <Frame h1={h1} liens={d && <Links d={d} />}>
      <p role="status" className="sr-only" data-testid="missions-annonce">
        {announcement}
      </p>
      {!d ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : (
        <>
          <section aria-label="Chercher et filtrer" className="flex min-w-0 flex-col gap-3">
            <form role="search" onSubmit={search} className="flex min-w-0 flex-wrap items-center gap-2" data-testid="missions-search">
              <label htmlFor="missions-q" className="sr-only">
                Chercher une mission
              </label>
              <input
                id="missions-q"
                ref={field}
                type="search"
                value={input}
                maxLength={100}
                onChange={(e) => setInput(e.target.value)}
                placeholder="Chercher : grainothèque, Experience, une commune…"
                className={`min-h-11 min-w-0 flex-1 basis-56 rounded-full border border-encre/10 bg-white px-4 text-base text-encre ${focus}`}
              />
              <button type="submit" className={darkPill}>
                Chercher
              </button>
              {q && (
                <button type="button" onClick={() => {
                    navigate({ q: "" });
                    setRenderField(true);
                  }} className={`${lightPill} ring-0`}>
                  Effacer
                </button>
              )}
            </form>
            <nav aria-label="Filtrer par chantier" data-testid="missions-filters" className="relative min-w-0">
              <ul className="m-0 flex list-none flex-wrap gap-2 p-0">
                {[{ key: "", label: "Tous les chantiers" }, ...d.categories].map((c) => {
                  const active = (d.category ?? "") === c.key;
                  const p = new URLSearchParams();
                  if (q) p.set("q", q);
                  if (c.key) p.set("category", c.key);
                  const s = p.toString();
                  return (
                    <li key={c.key || "tous"}>
                      <Link
                        to={`/member/missions${s ? `?${s}` : ""}`}
                        aria-current={active ? "page" : undefined}
                        className={`inline-flex min-h-11 items-center rounded-full px-3 text-sm font-semibold no-underline ${focus} ${
                          active ? "bg-encre text-white" : "text-encre-douce ring-1 ring-inset ring-encre/15 hover:text-encre hover:ring-prune"
                        }`}
                      >
                        {c.label}
                      </Link>
                    </li>
                  );
                })}
              </ul>
            </nav>
          </section>

          {d.quest && <SowerQuest quest={d.quest} journey={d.links.journey} />}
          {d.for_you && <ForYou forYou={d.for_you} positioning={d.links.positioning} />}

          <Section id="missions-open" titre="À pourvoir" nombre={d.open.length}>
            {d.open.length === 0 ? (
              <p className={`${card} m-0 p-6 text-center text-sm text-texte-discret`} data-testid="missions-empty">
                Aucune mission à pourvoir pour l'instant. Reviens bientôt{NBSP}!
              </p>
            ) : (
              <Grid missions={d.open} />
            )}
          </Section>

          <Week semaine={d.week} />
          <Ideas idees={d.proposals} propose={d.links.propose} />

          {(
            [
              ["filled", "En cours", d.filled],
              ["completed", "Accomplies", d.completed],
              ["archived", "Archivées et propositions (visibles par les admins)", d.archived],
            ] as const
          ).map(([key, title, list]) =>
            list.length === 0 ? null : (
              <Section key={key} id={`missions-${key}`} titre={title} nombre={list.length}>
                <Grid missions={list} />
              </Section>
            ),
          )}
        </>
      )}
    </Frame>
  );
}

// The refusals the member space shares (#198): no member record (404
// `no_member`), or not a member of the association (403 `not_a_member`, the v1
// sends them to their designs). Anything else is a failure to retry.
export function memberRefusal(code: string | null): ReactNode | null {
  if (code === "not_a_member")
    return (
      <p className="m-0 rounded-2xl border border-encre/10 bg-white p-5 text-encre-douce" data-testid="missions-hors-asbl">
        Les missions sont réservées aux membres de l'association.{" "}
        <a href="/my/designs" className="font-bold text-prune underline">
          Voir mes designs
        </a>
      </p>
    );
  if (code === "no_member")
    return (
      <p className="m-0 rounded-2xl border border-encre/10 bg-white p-5 text-encre-douce" data-testid="missions-sans-fiche">
        Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.
      </p>
    );
  return null;
}

function Frame({ h1, liens: links, children }: { h1: React.RefObject<HTMLHeadingElement | null>; liens?: ReactNode; children: ReactNode }) {
  return (
    <div className="flex min-w-0 max-w-page flex-col gap-sections" data-testid="missions-membre">
      <PageHeader
        title="Food Forest Heroes"
        titleRef={h1}
        lead="Les missions bénévoles du hub. Choisis celle qui te parle, dis « Ça m'intéresse » et l'équipe te recontacte."
        actions={links}
      />
      {children}
    </div>
  );
}

function Links({ d }: { d: MissionsMember }) {
  return (
    <ul className="m-0 flex list-none flex-wrap items-center gap-2 p-0" data-testid="missions-liens">
      <li>
        <Link to={d.links.journey.replace(/^\/app/, "")} className={classesButton("secondary", true)}>
          Mon parcours
        </Link>
      </li>
      <li>
        <Link to={d.links.propose.replace(/^\/app/, "")} className={classesButton("secondary", true)} data-testid="mission-propose">
          Proposer une mission
        </Link>
      </li>
      {d.links.welcome && (
        <li>
          <Link to={d.links.welcome.replace(/^\/app/, "")} className={classesButton("secondary", true)} data-testid="missions-welcome-link">
            Welcome Day
          </Link>
        </li>
      )}
      {d.links.new && (
        <li>
          <Link to="/member/missions/new" className={classesButton("create", true)} data-testid="mission-new">
            <ButtonContent variant="create" enTete>
              Nouvelle mission
            </ButtonContent>
          </Link>
        </li>
      )}
    </ul>
  );
}

function Section({ id, titre: title, nombre: number, children }: { id: string; titre: string; nombre?: number; children: ReactNode }) {
  return (
    <section id={id} aria-labelledby={`${id}-titre`} className="flex min-w-0 scroll-mt-4 flex-col gap-3" data-testid={id}>
      <h2 id={`${id}-titre`} className={`m-0 text-xl ${serif}`}>
        {title}
        {number !== undefined && <span className="text-texte-discret"> · {number}</span>}
      </h2>
      {children}
    </section>
  );
}

function Grid({ missions }: { missions: MissionCard[] }) {
  return (
    <ul className="m-0 grid list-none grid-cols-1 gap-4 p-0 md:grid-cols-2 xl:grid-cols-3">
      {missions.map((m) => (
        <Card key={m.id} mission={m} />
      ))}
    </ul>
  );
}

// `missions/_card` : la couverture, l'écusson, le chantier, le titre, la durée,
// le lieu, les places et les mains levées.
function Card({ mission: m }: { mission: MissionCard }) {
  return (
    <li className={`${card} relative flex min-w-0 flex-col overflow-hidden`} data-testid="mission-card">
      <div className="relative aspect-[4/3] w-full overflow-hidden bg-tuile-lavande">
        {m.cover ? (
          <img src={m.cover.url} alt={m.cover.alt} loading="lazy" className="h-full w-full object-cover" />
        ) : (
          <span aria-hidden="true" className="flex h-full w-full items-center justify-center text-prune/40">
            <Sprout size={44} />
          </span>
        )}
        {m.crest_url && (
          <img src={m.crest_url} alt="" loading="lazy" className="absolute bottom-3 right-3 h-14 w-14 rounded-full border-2 border-white object-cover shadow" />
        )}
        {m.first_step && (
          <span className="absolute left-3 top-3 inline-flex items-center gap-1 rounded-full bg-white/95 px-2.5 py-1 text-xs font-bold text-prune shadow-sm" data-testid="mission-first-step">
            Premier pas
          </span>
        )}
      </div>
      <div className="flex min-w-0 flex-1 flex-col gap-1 p-4">
        <div className="flex flex-wrap items-center gap-2">
          {m.category && <Badge>{m.category.label}</Badge>}
          {m.status.key !== "open" && (
            <Badge className={STATUSES[m.status.key]} testId="mission-status">
              {m.status.label}
            </Badge>
          )}
        </div>
        <h3 className="m-0 text-base font-bold text-encre [overflow-wrap:anywhere]">
          {/* Le lien couvre la carte (son pseudo-élément), comme la v1 où toute la carte mène à la mission. */}
          <Link to={`/member/missions/${m.id}`} className={`no-underline text-inherit after:absolute after:inset-0 after:rounded-[22px] hover:text-encre ${focus}`}>
            {m.title}
          </Link>
        </h3>
        <p className="m-0 text-sm text-texte-discret">{m.duration}</p>
        <ul className="m-0 mt-auto flex list-none flex-wrap gap-x-4 gap-y-1 p-0 pt-2 text-xs text-texte-discret">
          <li>{m.location}</li>
          <li>{m.places}</li>
          {m.interested && <li data-testid="mission-card-interested">{m.interested}</li>}
        </ul>
      </div>
    </li>
  );
}

// `missions/_quest` : trois pas, puis le badge Semeur pendant quatorze jours.
function SowerQuest({ quest, journey }: { quest: Quest; journey: string }) {
  if (quest.etat === "gagnee") {
    return (
      <section className={`${card} flex items-center gap-4 p-5`} data-testid="welcome-quest-done" aria-labelledby="quete-gagnee">
        <span aria-hidden="true" className="flex h-14 w-14 flex-none items-center justify-center rounded-full bg-encre text-white">
          <Sprout size={28} />
        </span>
        <div className="min-w-0">
          <h2 id="quete-gagnee" className={`m-0 text-xl ${serif}`}>
            Badge Semeur gagné
          </h2>
          <p className="m-0 text-sm text-encre-douce">Tu as fait tes premiers pas chez les Food Forest Heroes. La suite{NBSP}: une mission qui te parle.</p>
          <Link to={journey.replace(/^\/app/, "")} className={`inline-flex min-h-11 items-center text-sm font-bold text-prune hover:underline ${focus}`}>
            Mon parcours
          </Link>
        </div>
      </section>
    );
  }
  return (
    <section className={`${card} overflow-hidden`} data-testid="welcome-quest" aria-labelledby="quete-titre">
      <div className="flex items-center gap-3 bg-tuile-lavande px-5 py-4">
        <div className="min-w-0">
          <h2 id="quete-titre" className={`m-0 text-xl ${serif}`}>
            Ta quête de Semeur
          </h2>
          <p className="m-0 text-sm text-encre-douce">
            Trois pas pour rejoindre les Food Forest Heroes, faisables aujourd'hui. {quest.faits} sur {quest.total}.
          </p>
        </div>
      </div>
      <ol className="m-0 list-none divide-y divide-encre/7 p-0">
        {quest.pas.map((not, i) => (
          <li key={not.cle} className="flex flex-wrap items-center gap-3 px-5 py-3" data-testid={`quest-step-${not.cle}`}>
            <span
              aria-hidden="true"
              className={`flex h-7 w-7 flex-none items-center justify-center rounded-full text-sm font-bold ${not.fait ? "bg-encre text-white" : "border border-encre/20 text-texte-discret"}`}
            >
              {not.fait ? "✓" : i + 1}
            </span>
            <div className="min-w-0 flex-1 basis-48">
              <p className={`m-0 text-sm font-bold ${not.fait ? "text-texte-discret line-through" : "text-encre"}`}>
                {not.titre}
                <span className="sr-only">{not.fait ? " (fait)" : " (à faire)"}</span>
              </p>
              <p className="m-0 text-xs text-texte-discret">{not.help}</p>
            </div>
            {!not.fait && not.action && (
              <a href={not.action.lien} className={`inline-flex min-h-11 flex-none items-center text-sm font-bold text-prune hover:underline ${focus}`}>
                {not.action.libelle}
              </a>
            )}
          </li>
        ))}
      </ol>
    </section>
  );
}

// `missions/_for_you` : sans positionnement, l'invitation à le faire.
function ForYou({ forYou, positioning }: { forYou: NonNullable<MissionsMember["for_you"]>; positioning: string }) {
  if (!forYou.complete) {
    return (
      <section className={`${card} flex flex-col items-start gap-4 p-5 sm:flex-row sm:items-center`} data-testid="positioning-invite" aria-labelledby="pour-toi-invite">
        <div className="min-w-0 flex-1">
          <h2 id="pour-toi-invite" className="m-0 text-base font-bold text-encre">
            Trouve ta mission
          </h2>
          <p className="m-0 text-sm text-encre-douce">Réponds à quelques questions{NBSP}: on te montre les missions qui te correspondent.</p>
        </div>
        <Link to={positioning.replace(/^\/app/, "")} className={darkPill} data-testid="positioning-invite-cta">
          Faire mon positionnement
        </Link>
      </section>
    );
  }
  return (
    <section aria-labelledby="pour-toi-titre" className="flex min-w-0 flex-col gap-3" data-testid="missions-for-you">
      <div className="flex flex-wrap items-baseline gap-x-2">
        <h2 id="pour-toi-titre" className={`m-0 text-xl ${serif}`}>
          Pour toi
        </h2>
        <span className="text-sm text-texte-discret">D'après ton positionnement.</span>
        <Link to={positioning.replace(/^\/app/, "")} className={`ml-auto inline-flex min-h-11 items-center text-sm font-semibold text-encre-douce hover:text-encre hover:underline ${focus}`} data-testid="positioning-edit">
          Modifier <span className="sr-only">mon positionnement</span>
        </Link>
      </div>
      {forYou.missions.length > 0 ? (
        <Grid missions={forYou.missions} />
      ) : (
        <p className="m-0 text-sm text-texte-discret" data-testid="missions-for-you-none">
          Aucune mission à pourvoir ne correspond encore à tes chantiers. Les autres t'attendent juste en dessous{NBSP}!
        </p>
      )}
    </section>
  );
}

// `missions/_week` : le Hero du mois (on y vote ici), le défi, le fil.
function Week({ semaine: week }: { semaine: MissionsMember["week"] }) {
  return (
    <section aria-label="Le rendez-vous de la semaine" className="grid min-w-0 gap-4 lg:grid-cols-3" data-testid="missions-week">
      <div className="flex min-w-0 flex-col gap-4">
        {week.heroes_of_month.map((h) => (
          <div key={h.hub_id} className={`${card} p-5`} data-testid="hero-of-month">
            <p className="m-0 text-xs font-bold uppercase tracking-wide text-texte-discret">{h.title}</p>
            {h.open ? (
              <>
                <p className="m-0 mt-2 text-sm text-encre-douce">{h.vote_call}</p>
                {h.vote_href && (
                  <Link to={h.vote_href.replace(/^\/app/, "")} className={`${darkPill} mt-3`} data-testid="hero-month-vote-link">
                    Voter
                  </Link>
                )}
              </>
            ) : h.winners.length > 0 ? (
              <>
                <p className={`m-0 mt-2 text-2xl ${serif}`} data-testid="hero-month-winner">
                  {h.winners.join(", ")}
                </p>
                <p className="m-0 mt-1 text-xs text-texte-discret">Élu·e par les membres. Merci{NBSP}!</p>
              </>
            ) : (
              <p className="m-0 mt-2 text-sm text-texte-discret">Pas de Hero du mois cette fois-ci.</p>
            )}
          </div>
        ))}
        <div className={`${card} p-5`} data-testid="missions-challenge">
          <p className="m-0 text-xs font-bold uppercase tracking-wide text-texte-discret">{week.challenge.title}</p>
          <p className="m-0 mt-2 text-sm text-encre-douce">{week.challenge.text}</p>
          <Bar valeur={week.challenge.percent} nom={week.challenge.title} />
          <p className="m-0 mt-2 text-xs text-texte-discret">
            La cible{NBSP}: un peu plus que le mois dernier. Toutes les heures pointées en «{NBSP}Semos{NBSP}» sur une mission comptent.
          </p>
        </div>
      </div>
      <div className={`${card} min-w-0 p-5 lg:col-span-2`} data-testid="missions-feed">
        <h2 className={`m-0 text-xl ${serif}`}>Cette semaine</h2>
        {week.feed.length === 0 ? (
          <p className="m-0 mt-2 text-sm text-texte-discret">Une semaine calme. Donne des nouvelles de ta mission pour lancer le fil{NBSP}!</p>
        ) : (
          <ul className="m-0 mt-3 flex list-none flex-col gap-3 p-0">
            {week.feed.map((f, i) => (
              <li key={`${f.kind}-${f.mission.id}-${i}`} className="min-w-0 text-sm text-encre [overflow-wrap:anywhere]" data-testid="feed-item">
                {f.before}
                <Link to={`/member/missions/${f.mission.id}`} className={`font-bold text-prune hover:underline ${focus}`}>
                  {f.mission.title}
                </Link>
                {f.after}
                {f.quote && <span className="block text-xs italic text-texte-discret">« {f.quote} »</span>}
                <span className="block text-xs text-texte-discret">{f.date}</span>
              </li>
            ))}
          </ul>
        )}
      </div>
    </section>
  );
}

export function Bar({ valeur: value, nom: name, alerte: alert = false }: { valeur: number; nom: string; alerte?: boolean }) {
  return (
    <div role="progressbar" aria-label={name} aria-valuenow={value} aria-valuemin={0} aria-valuemax={100} className="mt-3 h-2.5 overflow-hidden rounded-full bg-tuile-lavande">
      <div className={`h-full rounded-full ${alert ? "bg-ton-attention" : "bg-encre"}`} style={{ width: `${Math.min(100, Math.max(0, value))}%` }} />
    </div>
  );
}

// `missions/_proposals` : les idées, les plus soutenues d'abord.
function Ideas({ idees: ideas, propose }: { idees: Idea[]; propose: string }) {
  return (
    <Section id="missions-proposed" titre="Idées proposées" nombre={ideas.length}>
      <p className="m-0 -mt-2 text-sm text-texte-discret">Soutiens d'un «{NBSP}+1{NBSP}» celles qui te parlent.</p>
      {ideas.length === 0 ? (
        <p className="m-0 text-sm text-texte-discret">
          Pas encore d'idée.{" "}
          <Link to={propose.replace(/^\/app/, "")} className="font-bold text-prune underline">
            Propose la première{NBSP}!
          </Link>
        </p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0">
          {ideas.map((idea) => (
            <li key={idea.id} className={`${card} flex min-w-0 items-center gap-3 px-4 py-3`} data-testid="mission-proposal">
              <Support missionId={idea.id} support={idea.vote} titre={idea.title} />
              <div className="min-w-0 flex-1">
                <Link to={`/member/missions/${idea.id}`} className={`inline-flex min-h-11 max-w-full items-center font-bold text-encre hover:text-encre [overflow-wrap:anywhere] ${focus}`}>
                  {idea.title}
                </Link>
                <p className="m-0 text-xs text-texte-discret">
                  {idea.by}
                  {idea.category && ` · ${idea.category.label}`}
                </p>
              </div>
            </li>
          ))}
        </ul>
      )}
    </Section>
  );
}

// `missions/_vote_button` : le compteur seul sur sa propre idée (ou une idée
// décidée) ; sinon un bouton à bascule, nommé par son geste.
export function Support({ missionId, support, titre: title }: { missionId: number; support: { count: number; label: string; voted: boolean; can_vote: boolean }; titre: string }) {
  const action = useMissionAction(missionId);
  const [announcement, announce] = useAnnouncer();
  const [refusal, setRefusal] = useState<string | null>(null);
  const base = "flex h-12 w-12 flex-none flex-col items-center justify-center rounded-xl text-sm font-bold leading-none";
  if (!support.can_vote) {
    return (
      <span className={`${base} text-texte-discret ring-1 ring-inset ring-encre/10`} data-testid="mission-votes" title={support.label}>
        <span aria-hidden="true">+1</span>
        <span className="mt-1">{support.count}</span>
        <span className="sr-only">{support.label}</span>
      </span>
    );
  }
  const toggle = () => {
    if (action.isPending) return;
    setRefusal(null);
    action.mutate(
      { geste: support.voted ? "unvote" : "vote" },
      {
        onSuccess: ({ notice }) => announce(notice),
        onError: (e) => setRefusal(messageOf(e, "Le soutien n'a pas pu être enregistré.")),
      },
    );
  };
  return (
    <span className="flex flex-none flex-col items-center">
      <button
        type="button"
        onClick={toggle}
        aria-pressed={support.voted}
        aria-disabled={action.isPending}
        aria-label={`Je soutiens « ${title} », ${support.label}`}
        className={`${base} ${focus} aria-disabled:opacity-60 ${support.voted ? "bg-encre text-white" : "text-encre-douce ring-1 ring-inset ring-encre/10 hover:text-encre hover:ring-prune"}`}
        data-testid="mission-vote"
      >
        <span aria-hidden="true">+1</span>
        <span aria-hidden="true" className="mt-1" data-testid="mission-votes">
          {support.count}
        </span>
      </button>
      <span role="status" className="sr-only">
        {announcement}
      </span>
      {refusal && (
        <span role="alert" className="mt-1 max-w-40 text-xs font-bold text-alerte">
          {refusal}
        </span>
      )}
    </span>
  );
}

export function messageOf(e: unknown, defaultValue: string) {
  if (e instanceof ApiError) {
    const m = (e.details as { error?: { message?: string } }).error?.message;
    if (m) return m;
  }
  return defaultValue;
}

// L'échec reste monté pendant le nouvel essai (branché sur errorUpdateCount,
// qui survit au retour à « pending » de TanStack v5) ; seul le texte est
// l'alerte, le bouton garde le focus.
export function Failure({ quoi: what, reread, inProgress, attempt }: { quoi: string; reread: () => Promise<unknown>; inProgress: boolean; attempt: number }) {
  const button = useRef<HTMLButtonElement>(null);
  const remind = () => {
    if (inProgress) return;
    void reread().then(() => button.current?.focus());
  };
  return (
    <div className="flex flex-wrap items-center gap-3" data-testid="missions-echec">
      <p key={attempt} role="alert" className="m-0">
        Impossible de charger {what}.
      </p>
      <button ref={button} type="button" onClick={remind} aria-disabled={inProgress} className={`${darkPill} aria-disabled:opacity-60`}>
        {inProgress ? "Nouvel essai…" : "Réessayer"}
      </button>
    </div>
  );
}
