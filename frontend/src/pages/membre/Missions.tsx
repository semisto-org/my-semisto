import { useEffect, useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useGesteMission, useMissionsMembre, type CarteMission, type Idee, type MissionsMembre, type Quete } from "../../api/memberMissions";
import { useAnnouncer } from "../../lib/announce";
import { classesBouton, ContenuBouton } from "../../ui/Button";
import { PageHeader } from "../../ui/PageHeader";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import "../../styles/espace-membre.css";

// « Food Forest Heroes » (v2), les missions bénévoles de l'Espace Membre,
// d'après la v1 /my/missions (`my_semisto/missions/index` et ses partiels) :
// la recherche et les chantiers (dans l'adresse), la quête de Semeur, « Pour
// toi », les missions à pourvoir, le rendez-vous de la semaine, les idées et
// leur « +1 », puis les missions en cours, accomplies, et les archivées pour
// l'admin. La page d'une mission, sa création et sa modification sont dans
// MissionMembre.tsx et FormulaireMission.tsx.

export const NBSP = " ";
export const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
export const carte = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
export const serif = "font-[family-name:var(--font-display)] font-medium text-encre";
const pilule = `inline-flex min-h-11 items-center gap-1.5 rounded-full px-4 text-sm font-bold no-underline ${focus}`;
export const piluleClaire = `${pilule} text-encre-douce ring-1 ring-inset ring-encre/15 hover:text-encre hover:ring-prune`;
export const piluleFoncee = `${pilule} bg-encre text-white hover:bg-encre-douce`;

export const STATUTS: Record<string, string> = {
  proposed: "bg-white text-encre-douce ring-1 ring-inset ring-encre/15",
  open: "bg-tuile-lavande text-prune",
  filled: "bg-tuile-ble text-ton-attention",
  completed: "bg-tuile-pousse text-ton-succes",
  archived: "bg-encre/7 text-encre-douce",
};

export function Pastille({ children, className = "bg-encre/7 text-encre-douce", testId }: { children: ReactNode; className?: string; testId?: string }) {
  return (
    <span className={`inline-flex max-w-full items-center gap-1 rounded-full px-2 py-0.5 text-xs font-semibold [overflow-wrap:anywhere] ${className}`} data-testid={testId}>
      {children}
    </span>
  );
}

// Une pousse, l'image des missions quand il n'y a pas de photo (la v1 dessine un arbre).
export function Pousse({ size }: { size: number }) {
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
  const requete = useMissionsMembre(q, category);
  const h1 = useRef<HTMLHeadingElement>(null);
  const d = requete.data;
  // Un premier chargement en échec garde aussi le focus sur la page (le titre).
  useFocusALArrivee(d ? "missions-membre" : requete.errorUpdateCount > 0 ? "missions-membre-echec" : null, h1);
  const champ = useRef<HTMLInputElement>(null);
  // « Effacer » disparaît sous le doigt : le focus revient au champ de recherche.
  const [rendreLeChamp, setRendreLeChamp] = useState(false);
  useEffect(() => {
    if (!rendreLeChamp || q) return;
    setRendreLeChamp(false);
    champ.current?.focus();
  }, [rendreLeChamp, q]);
  // Chaque recherche envoyée se redit, même quand elle ne change rien.
  const [envois, setEnvois] = useState(0);
  const [annonce, annoncer] = useAnnouncer();
  const [saisie, setSaisie] = useState(q);
  useEffect(() => setSaisie(q), [q]);

  // Le compte des missions à pourvoir se redit quand la recherche ou le
  // chantier change (le titre de la section le porte aussi).
  const filtre = `${q}|${category}|${envois}`;
  const dernier = useRef<string | null>(null);
  // Pendant la relecture, les données sont encore celles de l'ancienne
  // recherche : on attend la réponse plutôt que d'annoncer un compte périmé.
  useEffect(() => {
    if (!d || requete.isPlaceholderData || requete.isFetching) return;
    if (dernier.current !== null && dernier.current !== filtre) {
      annoncer(`${d.open.length} mission${d.open.length > 1 ? "s" : ""} à pourvoir${d.q ? ` pour « ${d.q} »` : ""}${d.category ? `, ${d.categories.find((c) => c.key === d.category)?.label ?? ""}` : ""}.`);
    }
    dernier.current = filtre;
  }, [d, filtre, requete.isPlaceholderData, requete.isFetching, annoncer]);

  const naviguer = (suivant: { q?: string; category?: string }) => {
    const p = new URLSearchParams();
    const nq = suivant.q ?? q;
    const nc = suivant.category ?? category;
    if (nq) p.set("q", nq);
    if (nc) p.set("category", nc);
    setParams(p);
  };
  const chercher = (e: FormEvent) => {
    e.preventDefault();
    naviguer({ q: saisie.trim().slice(0, 100) });
    setEnvois((n) => n + 1);
  };

  if (requete.errorUpdateCount > 0 && !d) {
    const code = requete.error instanceof ApiError ? requete.error.code : null;
    return (
      <Cadre h1={h1}>
        {refusMembre(code) ?? <Echec quoi="les missions" relire={() => requete.refetch()} enCours={requete.isFetching} essai={requete.errorUpdateCount} />}
      </Cadre>
    );
  }

  return (
    <Cadre h1={h1} liens={d && <Liens d={d} />}>
      <p role="status" className="sr-only" data-testid="missions-annonce">
        {annonce}
      </p>
      {!d ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : (
        <>
          <section aria-label="Chercher et filtrer" className="flex min-w-0 flex-col gap-3">
            <form role="search" onSubmit={chercher} className="flex min-w-0 flex-wrap items-center gap-2" data-testid="missions-search">
              <label htmlFor="missions-q" className="sr-only">
                Chercher une mission
              </label>
              <input
                id="missions-q"
                ref={champ}
                type="search"
                value={saisie}
                maxLength={100}
                onChange={(e) => setSaisie(e.target.value)}
                placeholder="Chercher : grainothèque, Experience, une commune…"
                className={`min-h-11 min-w-0 flex-1 basis-56 rounded-full border border-encre/10 bg-white px-4 text-base text-encre ${focus}`}
              />
              <button type="submit" className={piluleFoncee}>
                Chercher
              </button>
              {q && (
                <button type="button" onClick={() => {
                    naviguer({ q: "" });
                    setRendreLeChamp(true);
                  }} className={`${piluleClaire} ring-0`}>
                  Effacer
                </button>
              )}
            </form>
            <nav aria-label="Filtrer par chantier" data-testid="missions-filters" className="relative min-w-0">
              <ul className="m-0 flex list-none flex-wrap gap-2 p-0">
                {[{ key: "", label: "Tous les chantiers" }, ...d.categories].map((c) => {
                  const actif = (d.category ?? "") === c.key;
                  const p = new URLSearchParams();
                  if (q) p.set("q", q);
                  if (c.key) p.set("category", c.key);
                  const s = p.toString();
                  return (
                    <li key={c.key || "tous"}>
                      <Link
                        to={`/member/missions${s ? `?${s}` : ""}`}
                        aria-current={actif ? "page" : undefined}
                        className={`inline-flex min-h-11 items-center rounded-full px-3 text-sm font-semibold no-underline ${focus} ${
                          actif ? "bg-encre text-white" : "text-encre-douce ring-1 ring-inset ring-encre/15 hover:text-encre hover:ring-prune"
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

          {d.quest && <QueteDeSemeur quete={d.quest} journey={d.links.journey} />}
          {d.for_you && <PourToi pourToi={d.for_you} positioning={d.links.positioning} />}

          <Section id="missions-open" titre="À pourvoir" nombre={d.open.length}>
            {d.open.length === 0 ? (
              <p className={`${carte} m-0 p-6 text-center text-sm text-texte-discret`} data-testid="missions-empty">
                Aucune mission à pourvoir pour l'instant. Reviens bientôt{NBSP}!
              </p>
            ) : (
              <Grille missions={d.open} />
            )}
          </Section>

          <Semaine semaine={d.week} />
          <Idees idees={d.proposals} propose={d.links.propose} />

          {(
            [
              ["filled", "En cours", d.filled],
              ["completed", "Accomplies", d.completed],
              ["archived", "Archivées et propositions (visibles par les admins)", d.archived],
            ] as const
          ).map(([cle, titre, liste]) =>
            liste.length === 0 ? null : (
              <Section key={cle} id={`missions-${cle}`} titre={titre} nombre={liste.length}>
                <Grille missions={liste} />
              </Section>
            ),
          )}
        </>
      )}
    </Cadre>
  );
}

// The refusals the member space shares (#198): no member record (404
// `no_member`), or not a member of the association (403 `not_a_member`, the v1
// sends them to their designs). Anything else is a failure to retry.
export function refusMembre(code: string | null): ReactNode | null {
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

function Cadre({ h1, liens, children }: { h1: React.RefObject<HTMLHeadingElement | null>; liens?: ReactNode; children: ReactNode }) {
  return (
    <div className="flex min-w-0 max-w-page flex-col gap-sections" data-testid="missions-membre">
      <PageHeader
        title="Food Forest Heroes"
        titleRef={h1}
        breadcrumb={[{ libelle: "Accueil", to: "/" }, { libelle: "Missions" }]}
        lead="Les missions bénévoles du hub. Choisis celle qui te parle, dis « Ça m'intéresse » et l'équipe te recontacte."
        actions={liens}
      />
      {children}
    </div>
  );
}

function Liens({ d }: { d: MissionsMembre }) {
  return (
    <ul className="m-0 flex list-none flex-wrap items-center gap-2 p-0" data-testid="missions-liens">
      <li>
        <Link to={d.links.journey.replace(/^\/app/, "")} className={classesBouton("secondary", true)}>
          Mon parcours
        </Link>
      </li>
      <li>
        <Link to={d.links.propose.replace(/^\/app/, "")} className={classesBouton("secondary", true)} data-testid="mission-propose">
          Proposer une mission
        </Link>
      </li>
      {d.links.welcome && (
        <li>
          <Link to={d.links.welcome.replace(/^\/app/, "")} className={classesBouton("secondary", true)} data-testid="missions-welcome-link">
            Welcome Day
          </Link>
        </li>
      )}
      {d.links.new && (
        <li>
          <Link to="/member/missions/new" className={classesBouton("create", true)} data-testid="mission-new">
            <ContenuBouton variante="create" enTete>
              Nouvelle mission
            </ContenuBouton>
          </Link>
        </li>
      )}
    </ul>
  );
}

function Section({ id, titre, nombre, children }: { id: string; titre: string; nombre?: number; children: ReactNode }) {
  return (
    <section id={id} aria-labelledby={`${id}-titre`} className="flex min-w-0 scroll-mt-4 flex-col gap-3" data-testid={id}>
      <h2 id={`${id}-titre`} className={`m-0 text-xl ${serif}`}>
        {titre}
        {nombre !== undefined && <span className="text-texte-discret"> · {nombre}</span>}
      </h2>
      {children}
    </section>
  );
}

function Grille({ missions }: { missions: CarteMission[] }) {
  return (
    <ul className="m-0 grid list-none grid-cols-1 gap-4 p-0 md:grid-cols-2 xl:grid-cols-3">
      {missions.map((m) => (
        <Carte key={m.id} mission={m} />
      ))}
    </ul>
  );
}

// `missions/_card` : la couverture, l'écusson, le chantier, le titre, la durée,
// le lieu, les places et les mains levées.
function Carte({ mission: m }: { mission: CarteMission }) {
  return (
    <li className={`${carte} relative flex min-w-0 flex-col overflow-hidden`} data-testid="mission-card">
      <div className="relative aspect-[4/3] w-full overflow-hidden bg-tuile-lavande">
        {m.cover ? (
          <img src={m.cover.url} alt={m.cover.alt} loading="lazy" className="h-full w-full object-cover" />
        ) : (
          <span aria-hidden="true" className="flex h-full w-full items-center justify-center text-prune/40">
            <Pousse size={44} />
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
          {m.category && <Pastille>{m.category.label}</Pastille>}
          {m.status.key !== "open" && (
            <Pastille className={STATUTS[m.status.key]} testId="mission-status">
              {m.status.label}
            </Pastille>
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
function QueteDeSemeur({ quete, journey }: { quete: Quete; journey: string }) {
  if (quete.etat === "gagnee") {
    return (
      <section className={`${carte} flex items-center gap-4 p-5`} data-testid="welcome-quest-done" aria-labelledby="quete-gagnee">
        <span aria-hidden="true" className="flex h-14 w-14 flex-none items-center justify-center rounded-full bg-encre text-white">
          <Pousse size={28} />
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
    <section className={`${carte} overflow-hidden`} data-testid="welcome-quest" aria-labelledby="quete-titre">
      <div className="flex items-center gap-3 bg-tuile-lavande px-5 py-4">
        <div className="min-w-0">
          <h2 id="quete-titre" className={`m-0 text-xl ${serif}`}>
            Ta quête de Semeur
          </h2>
          <p className="m-0 text-sm text-encre-douce">
            Trois pas pour rejoindre les Food Forest Heroes, faisables aujourd'hui. {quete.faits} sur {quete.total}.
          </p>
        </div>
      </div>
      <ol className="m-0 list-none divide-y divide-encre/7 p-0">
        {quete.pas.map((pas, i) => (
          <li key={pas.cle} className="flex flex-wrap items-center gap-3 px-5 py-3" data-testid={`quest-step-${pas.cle}`}>
            <span
              aria-hidden="true"
              className={`flex h-7 w-7 flex-none items-center justify-center rounded-full text-sm font-bold ${pas.fait ? "bg-encre text-white" : "border border-encre/20 text-texte-discret"}`}
            >
              {pas.fait ? "✓" : i + 1}
            </span>
            <div className="min-w-0 flex-1 basis-48">
              <p className={`m-0 text-sm font-bold ${pas.fait ? "text-texte-discret line-through" : "text-encre"}`}>
                {pas.titre}
                <span className="sr-only">{pas.fait ? " (fait)" : " (à faire)"}</span>
              </p>
              <p className="m-0 text-xs text-texte-discret">{pas.aide}</p>
            </div>
            {!pas.fait && pas.action && (
              <a href={pas.action.lien} className={`inline-flex min-h-11 flex-none items-center text-sm font-bold text-prune hover:underline ${focus}`}>
                {pas.action.libelle}
              </a>
            )}
          </li>
        ))}
      </ol>
    </section>
  );
}

// `missions/_for_you` : sans positionnement, l'invitation à le faire.
function PourToi({ pourToi, positioning }: { pourToi: NonNullable<MissionsMembre["for_you"]>; positioning: string }) {
  if (!pourToi.complete) {
    return (
      <section className={`${carte} flex flex-col items-start gap-4 p-5 sm:flex-row sm:items-center`} data-testid="positioning-invite" aria-labelledby="pour-toi-invite">
        <div className="min-w-0 flex-1">
          <h2 id="pour-toi-invite" className="m-0 text-base font-bold text-encre">
            Trouve ta mission
          </h2>
          <p className="m-0 text-sm text-encre-douce">Réponds à quelques questions{NBSP}: on te montre les missions qui te correspondent.</p>
        </div>
        <Link to={positioning.replace(/^\/app/, "")} className={piluleFoncee} data-testid="positioning-invite-cta">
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
      {pourToi.missions.length > 0 ? (
        <Grille missions={pourToi.missions} />
      ) : (
        <p className="m-0 text-sm text-texte-discret" data-testid="missions-for-you-none">
          Aucune mission à pourvoir ne correspond encore à tes chantiers. Les autres t'attendent juste en dessous{NBSP}!
        </p>
      )}
    </section>
  );
}

// `missions/_week` : le Hero du mois (on y vote ici), le défi, le fil.
function Semaine({ semaine }: { semaine: MissionsMembre["week"] }) {
  return (
    <section aria-label="Le rendez-vous de la semaine" className="grid min-w-0 gap-4 lg:grid-cols-3" data-testid="missions-week">
      <div className="flex min-w-0 flex-col gap-4">
        {semaine.heroes_of_month.map((h) => (
          <div key={h.hub_id} className={`${carte} p-5`} data-testid="hero-of-month">
            <p className="m-0 text-xs font-bold uppercase tracking-wide text-texte-discret">{h.title}</p>
            {h.open ? (
              <>
                <p className="m-0 mt-2 text-sm text-encre-douce">{h.vote_call}</p>
                {h.vote_href && (
                  <Link to={h.vote_href.replace(/^\/app/, "")} className={`${piluleFoncee} mt-3`} data-testid="hero-month-vote-link">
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
        <div className={`${carte} p-5`} data-testid="missions-challenge">
          <p className="m-0 text-xs font-bold uppercase tracking-wide text-texte-discret">{semaine.challenge.title}</p>
          <p className="m-0 mt-2 text-sm text-encre-douce">{semaine.challenge.text}</p>
          <Barre valeur={semaine.challenge.percent} nom={semaine.challenge.title} />
          <p className="m-0 mt-2 text-xs text-texte-discret">
            La cible{NBSP}: un peu plus que le mois dernier. Toutes les heures pointées en «{NBSP}Semos{NBSP}» sur une mission comptent.
          </p>
        </div>
      </div>
      <div className={`${carte} min-w-0 p-5 lg:col-span-2`} data-testid="missions-feed">
        <h2 className={`m-0 text-xl ${serif}`}>Cette semaine</h2>
        {semaine.feed.length === 0 ? (
          <p className="m-0 mt-2 text-sm text-texte-discret">Une semaine calme. Donne des nouvelles de ta mission pour lancer le fil{NBSP}!</p>
        ) : (
          <ul className="m-0 mt-3 flex list-none flex-col gap-3 p-0">
            {semaine.feed.map((f, i) => (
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

export function Barre({ valeur, nom, alerte = false }: { valeur: number; nom: string; alerte?: boolean }) {
  return (
    <div role="progressbar" aria-label={nom} aria-valuenow={valeur} aria-valuemin={0} aria-valuemax={100} className="mt-3 h-2.5 overflow-hidden rounded-full bg-tuile-lavande">
      <div className={`h-full rounded-full ${alerte ? "bg-ton-attention" : "bg-encre"}`} style={{ width: `${Math.min(100, Math.max(0, valeur))}%` }} />
    </div>
  );
}

// `missions/_proposals` : les idées, les plus soutenues d'abord.
function Idees({ idees, propose }: { idees: Idee[]; propose: string }) {
  return (
    <Section id="missions-proposed" titre="Idées proposées" nombre={idees.length}>
      <p className="m-0 -mt-2 text-sm text-texte-discret">Soutiens d'un «{NBSP}+1{NBSP}» celles qui te parlent.</p>
      {idees.length === 0 ? (
        <p className="m-0 text-sm text-texte-discret">
          Pas encore d'idée.{" "}
          <Link to={propose.replace(/^\/app/, "")} className="font-bold text-prune underline">
            Propose la première{NBSP}!
          </Link>
        </p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0">
          {idees.map((idee) => (
            <li key={idee.id} className={`${carte} flex min-w-0 items-center gap-3 px-4 py-3`} data-testid="mission-proposal">
              <Soutenir missionId={idee.id} soutien={idee.vote} titre={idee.title} />
              <div className="min-w-0 flex-1">
                <Link to={`/member/missions/${idee.id}`} className={`inline-flex min-h-11 max-w-full items-center font-bold text-encre hover:text-encre [overflow-wrap:anywhere] ${focus}`}>
                  {idee.title}
                </Link>
                <p className="m-0 text-xs text-texte-discret">
                  {idee.by}
                  {idee.category && ` · ${idee.category.label}`}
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
export function Soutenir({ missionId, soutien, titre }: { missionId: number; soutien: { count: number; label: string; voted: boolean; can_vote: boolean }; titre: string }) {
  const geste = useGesteMission(missionId);
  const [annonce, annoncer] = useAnnouncer();
  const [refus, setRefus] = useState<string | null>(null);
  const base = "flex h-12 w-12 flex-none flex-col items-center justify-center rounded-xl text-sm font-bold leading-none";
  if (!soutien.can_vote) {
    return (
      <span className={`${base} text-texte-discret ring-1 ring-inset ring-encre/10`} data-testid="mission-votes" title={soutien.label}>
        <span aria-hidden="true">+1</span>
        <span className="mt-1">{soutien.count}</span>
        <span className="sr-only">{soutien.label}</span>
      </span>
    );
  }
  const basculer = () => {
    if (geste.isPending) return;
    setRefus(null);
    geste.mutate(
      { geste: soutien.voted ? "unvote" : "vote" },
      {
        onSuccess: ({ notice }) => annoncer(notice),
        onError: (e) => setRefus(messageDe(e, "Le soutien n'a pas pu être enregistré.")),
      },
    );
  };
  return (
    <span className="flex flex-none flex-col items-center">
      <button
        type="button"
        onClick={basculer}
        aria-pressed={soutien.voted}
        aria-disabled={geste.isPending}
        aria-label={`Je soutiens « ${titre} », ${soutien.label}`}
        className={`${base} ${focus} aria-disabled:opacity-60 ${soutien.voted ? "bg-encre text-white" : "text-encre-douce ring-1 ring-inset ring-encre/10 hover:text-encre hover:ring-prune"}`}
        data-testid="mission-vote"
      >
        <span aria-hidden="true">+1</span>
        <span aria-hidden="true" className="mt-1" data-testid="mission-votes">
          {soutien.count}
        </span>
      </button>
      <span role="status" className="sr-only">
        {annonce}
      </span>
      {refus && (
        <span role="alert" className="mt-1 max-w-40 text-xs font-bold text-alerte">
          {refus}
        </span>
      )}
    </span>
  );
}

export function messageDe(e: unknown, defaut: string) {
  if (e instanceof ApiError) {
    const m = (e.details as { error?: { message?: string } }).error?.message;
    if (m) return m;
  }
  return defaut;
}

// L'échec reste monté pendant le nouvel essai (branché sur errorUpdateCount,
// qui survit au retour à « pending » de TanStack v5) ; seul le texte est
// l'alerte, le bouton garde le focus.
export function Echec({ quoi, relire, enCours, essai }: { quoi: string; relire: () => Promise<unknown>; enCours: boolean; essai: number }) {
  const bouton = useRef<HTMLButtonElement>(null);
  const relancer = () => {
    if (enCours) return;
    void relire().then(() => bouton.current?.focus());
  };
  return (
    <div className="flex flex-wrap items-center gap-3" data-testid="missions-echec">
      <p key={essai} role="alert" className="m-0">
        Impossible de charger {quoi}.
      </p>
      <button ref={bouton} type="button" onClick={relancer} aria-disabled={enCours} className={`${piluleFoncee} aria-disabled:opacity-60`}>
        {enCours ? "Nouvel essai…" : "Réessayer"}
      </button>
    </div>
  );
}
