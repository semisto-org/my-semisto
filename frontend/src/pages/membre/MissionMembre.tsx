import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useGesteMission, useMissionMembre, type Mission, type Personne } from "../../api/memberMissions";
import { useDecisionIdee } from "../../api/missionCoordination";
import { refusCarnet } from "../../api/notebooks";
import { RichText } from "../../components/RichText";
import { useAnnouncer } from "../../lib/announce";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { Introuvable } from "../Introuvable";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import { Barre, Echec, NBSP, refusMembre, Pastille, STATUTS, Soutenir, carte, focus, messageDe, piluleClaire, piluleFoncee, serif } from "./Missions";
import "../../styles/espace-membre.css";

// Une mission des Food Forest Heroes (v2), d'après la v1 /my/missions/:id
// (`my_semisto/missions/show` et ses partiels) : la mission accomplie, ma
// mission (l'engagement à accepter, puis le kit), les photos, la description,
// les résultats et indicateurs, les nouvelles, « En bref » et le référent,
// l'idée et ses « +1 », l'écusson, l'équipe, « Qui a semé », et « Ça
// m'intéresse » avec son mot. Accepter son engagement, corriger la mission, la
// gérer (équipe, projet, heures) et trancher une idée se font ici ; écrire une
// nouvelle, remercier et la vie d'une mission (pause, relais) s'ouvrent en v1.

export function MissionMembre() {
  const { id = "" } = useParams();
  const requete = useMissionMembre(id);
  const h1 = useRef<HTMLHeadingElement>(null);
  const m = requete.data;
  // Un premier chargement en échec garde aussi le focus sur la page : un titre
  // « Mission » le reçoit, au-dessus du refus.
  const echec = requete.errorUpdateCount > 0 && !m;
  useFocusALArrivee(m ? `mission-membre-${id}` : echec ? `mission-membre-${id}-echec` : null, h1);

  const code = requete.error instanceof ApiError ? requete.error.code : null;
  if (requete.error instanceof ApiError && requete.error.status === 404 && code !== "no_member" && !m) return <Introuvable />;

  return (
    <div className="flex min-w-0 max-w-5xl flex-col gap-5" data-testid="mission-membre">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-2 text-sm">
        <Link to="/member/missions" className={`inline-flex min-h-11 items-center font-semibold text-loam-700 no-underline hover:text-brand-700 ${focus}`}>
          ← Toutes les missions
        </Link>
        {m?.admin && (
          <span className="ml-auto flex flex-wrap items-center gap-2">
            <Link to={`/member/missions/${m.id}/edit`} className={piluleClaire} data-testid="mission-modifier">
              Modifier la mission
            </Link>
            <Link to={`/member/missions/${m.id}/manage`} className={piluleClaire} data-testid="mission-gerer">
              Gérer l'équipe et les heures
            </Link>
            <a href={m.v1_href} className={piluleClaire} data-testid="mission-portail">
              Autres gestes dans le portail
            </a>
          </span>
        )}
      </nav>

      {echec ? (
        <>
          <h1 ref={h1} tabIndex={-1} className={`m-0 text-[clamp(1.75rem,5vw,2.5rem)] leading-tight focus:outline-none ${serif}`}>
            Mission
          </h1>
          {refusMembre(code) ?? <Echec quoi="cette mission" relire={() => requete.refetch()} enCours={requete.isFetching} essai={requete.errorUpdateCount} />}
        </>
      ) : !m ? (
        <p role="status" className="m-0 text-loam-600">
          Chargement…
        </p>
      ) : (
        <Contenu m={m} h1={h1} />
      )}
    </div>
  );
}

function Contenu({ m, h1 }: { m: Mission; h1: React.RefObject<HTMLHeadingElement | null> }) {
  // Une décision rendue fait disparaître son formulaire : l'annonce vit ici.
  const [annonceDecision, annoncerDecision] = useAnnouncer();
  return (
    <>
      <span role="status" className="sr-only">
        {annonceDecision}
      </span>
      {!m.member_visible && (
        <p className="m-0 rounded-xl bg-loam-100 px-4 py-3 text-sm text-loam-700" data-testid="mission-not-public">
          Cette mission n'est visible que par les admins du hub.
        </p>
      )}
      {m.accomplished && (
        <div className="flex items-center gap-4 rounded-2xl bg-brand-700 px-5 py-4 text-white" data-testid="mission-accomplished">
          <div className="min-w-0">
            <p className="m-0 font-[family-name:var(--font-display)] text-xl">{m.accomplished.title}</p>
            {m.accomplished.thanks && <p className="m-0 text-sm text-white/90">{m.accomplished.thanks}</p>}
          </div>
        </div>
      )}
      {m.assignment && <MaMission id={m.id} a={m.assignment} />}

      <article className="flex min-w-0 flex-col gap-6" aria-labelledby="mission-titre" data-testid="mission">
        <header className="flex min-w-0 flex-col gap-2">
          <div className="flex flex-wrap items-center gap-2">
            {m.category && <Pastille testId="mission-category">{m.category.label}</Pastille>}
            <Pastille className={STATUTS[m.status.key]} testId="mission-status">
              {m.status.label}
            </Pastille>
            {m.first_step && <Pastille className="bg-brand-50 text-brand-700">Premier pas</Pastille>}
          </div>
          <h1 id="mission-titre" ref={h1} tabIndex={-1} className={`m-0 text-[clamp(1.9rem,5vw,2.4rem)] leading-tight [overflow-wrap:anywhere] focus:outline-none ${serif}`} data-testid="mission-title">
            {m.title}
          </h1>
        </header>

        <div className="grid min-w-0 gap-8 md:grid-cols-5">
          <div className="flex min-w-0 flex-col gap-8 md:col-span-3">
            {m.photos.length > 0 && (
              <div className="flex flex-col gap-4" data-testid="mission-photos">
                {m.photos.map((p, i) => (
                  <figure key={p.url} className="m-0">
                    <img src={p.url} alt={p.alt} loading={i === 0 ? "eager" : "lazy"} className="w-full rounded-xl border border-loam-200 object-cover" data-testid="mission-photo" />
                    {p.caption && (
                      <figcaption className="mt-1.5 text-sm italic text-loam-600" data-testid="mission-photo-caption">
                        {p.caption}
                      </figcaption>
                    )}
                  </figure>
                ))}
              </div>
            )}
            {m.description_html && <RichText html={m.description_html} level={2} data-testid="mission-description" />}
            {m.outcomes.length > 0 && (
              <Bloc titre="Résultats attendus" testId="mission-outcomes">
                <ul className="m-0 flex list-none flex-col gap-2 p-0">
                  {m.outcomes.map((o) => (
                    <li key={o.title} className="flex items-start gap-2.5 text-sm text-loam-800" data-testid="mission-outcome">
                      <span aria-hidden="true" className={`mt-0.5 flex h-5 w-5 flex-none items-center justify-center rounded-full text-xs ${o.achieved ? "bg-brand-600 text-white" : "border border-loam-300 text-transparent"}`}>
                        ✓
                      </span>
                      <span className={o.achieved ? "text-loam-600" : undefined}>
                        {o.title}
                        {o.achieved && <span className="ml-1 text-xs font-bold text-brand-700">Atteint</span>}
                      </span>
                    </li>
                  ))}
                </ul>
              </Bloc>
            )}
            {m.indicators.length > 0 && (
              <Bloc titre="Indicateurs d'impact" testId="mission-indicators">
                <ul className="m-0 grid list-none gap-3 p-0 sm:grid-cols-2">
                  {m.indicators.map((i) => (
                    <li key={i.name} className={`${carte} p-4`} data-testid="mission-indicator">
                      <p className="m-0 text-sm font-semibold text-loam-700">{i.name}</p>
                      <p className="m-0 mt-1 text-2xl font-bold tabular-nums text-brand-800">
                        {i.value} {i.unit && <span className="text-sm font-normal text-loam-600">{i.unit}</span>}
                      </p>
                      {i.percent !== null && <Barre valeur={i.percent} nom={i.name} />}
                    </li>
                  ))}
                </ul>
              </Bloc>
            )}
            <Nouvelles u={m.updates} />
          </div>

          <aside className="flex min-w-0 flex-col gap-5 md:col-span-2" aria-label="La mission en bref">
            <EnBref m={m} />
            {m.proposal && <CarteIdee m={m} annoncer={annoncerDecision} />}
            {m.crest_url && (
              <div className={`${carte} p-5`} data-testid="mission-crest">
                <p className="m-0 text-xs font-bold uppercase tracking-wide text-loam-600">L'écusson</p>
                <img src={m.crest_url} alt={`Écusson de la mission ${m.title}`} className="mx-auto mt-3 block h-40 w-40 rounded-full object-cover shadow" />
                <p className="m-0 mt-2 text-center text-xs text-loam-600">Les Heroes de la mission le collectionnent, et le reçoivent en vrai au Welcome Day.</p>
              </div>
            )}
            {m.team && <Equipe id={m.id} t={m.team} />}
            {m.sown && <QuiASeme id={m.id} s={m.sown} />}
            {m.interest && <Interet m={m} i={m.interest} />}
          </aside>
        </div>
      </article>
    </>
  );
}

function Bloc({ titre, testId, children }: { titre: string; testId: string; children: ReactNode }) {
  const id = useId();
  return (
    <section aria-labelledby={id} className="flex min-w-0 flex-col gap-3" data-testid={testId}>
      <h2 id={id} className={`m-0 text-xl ${serif}`}>
        {titre}
      </h2>
      {children}
    </section>
  );
}

function Visage({ p, size = 36 }: { p: Pick<Personne, "name" | "initials" | "avatar_url">; size?: number }) {
  return (
    <span aria-hidden="true" className="flex flex-none items-center justify-center overflow-hidden rounded-full bg-brand-100 text-xs font-bold text-brand-700" style={{ width: size, height: size }}>
      {p.avatar_url ? <img src={p.avatar_url} alt="" className="h-full w-full object-cover" /> : p.initials}
    </span>
  );
}

// `missions/_hero_banner` : accepter son engagement, puis le kit. Les gestes
// de la vie d'une mission (continuer, souffler, passer le relais) sont en v1.
function MaMission({ id, a }: { id: number; a: NonNullable<Mission["assignment"]> }) {
  if (a.state === "pending") {
    return (
      <div className="flex flex-wrap items-center gap-3 rounded-xl bg-amber-50 px-4 py-3 text-sm text-amber-900" data-testid="mission-engagement-callout">
        <p className="m-0 min-w-48 flex-1">
          <strong>Cette mission t'est confiée.</strong> Lis la note d'organisation et accepte ton engagement pour devenir Hero.
        </p>
        <Link to={`/member/missions/${id}/engagement`} className={piluleFoncee} data-testid="mission-engagement-link">
          Voir mon engagement
        </Link>
      </div>
    );
  }
  return (
    <section className={`${carte} p-5`} aria-labelledby="kit-titre" data-testid="mission-kit">
      <h2 id="kit-titre" className={`m-0 text-xl ${serif}`}>
        Ton kit de démarrage
      </h2>
      <p className="m-0 mt-1 text-sm text-loam-700">{a.welcome}</p>
      <ol className="m-0 mt-3 flex flex-col gap-2 pl-5 text-sm text-loam-800">
        <li>
          {a.project ? (
            <>
              Ouvre le projet de la mission{NBSP}:{" "}
              <a href={a.project.href} className="font-bold text-brand-700 underline">
                {a.project.name}
              </a>
              .
            </>
          ) : (
            <>Le projet de la mission arrive{NBSP}: un admin le relie bientôt.</>
          )}
        </li>
        <li>Pointe tes heures sur ce projet en choisissant «{NBSP}Semos{NBSP}»{NBSP}: chaque heure donnée devient 1 Semos.</li>
        <li>
          {a.referent}
          {a.mentor}
        </li>
        <li>
          <Link to={`/member/missions/${id}/engagement`} className="inline-flex min-h-11 items-center text-brand-700 underline">
            Relire la note d'organisation
          </Link>
        </li>
      </ol>
      {a.renewal_due && (
        <p className="m-0 mt-4 rounded-xl bg-brand-50 px-4 py-3 text-sm text-brand-900" data-testid="mission-renewal">
          <strong>Six mois déjà{NBSP}!</strong> On continue ensemble{NBSP}? Dis-le en un clic, ou passe le relais.
        </p>
      )}
      {a.paused_until && (
        <p className="m-0 mt-4 rounded-xl bg-loam-100 px-4 py-3 text-sm text-loam-700" data-testid="mission-paused">
          {a.paused_until}
        </p>
      )}
      <a href={a.manage_href} className={`${piluleClaire} mt-4`} data-testid="mission-vie">
        Continuer, faire une pause ou passer le relais
      </a>
    </section>
  );
}

function Nouvelles({ u }: { u: Mission["updates"] }) {
  if (!u.can_post && u.items.length === 0) return null;
  return (
    <Bloc titre="Nouvelles de la mission" testId="mission-updates">
      {u.can_post && (
        <a href={u.post_href} className={`${piluleFoncee} self-start`} data-testid="mission-update-write">
          Donner des nouvelles
        </a>
      )}
      {u.items.length === 0 ? (
        <p className="m-0 text-sm text-loam-600">Pas encore de nouvelles.</p>
      ) : (
        <ol className="m-0 flex list-none flex-col gap-4 p-0">
          {u.items.map((n) => (
            <li key={n.id} className={`${carte} min-w-0 p-4`} data-testid="mission-update">
              <div className="flex items-center gap-3">
                <Visage p={n.author} />
                <div className="min-w-0">
                  <p className="m-0 text-sm font-bold text-loam-900">{n.author.name}</p>
                  <p className="m-0 text-xs text-loam-600">{n.date}</p>
                </div>
              </div>
              <RichText html={n.body_html} level={3} className="mt-3 text-sm" />
              {n.photo_url && <img src={n.photo_url} alt="Photo de la nouvelle" loading="lazy" className="mt-3 w-full rounded-lg border border-loam-200 object-cover" />}
            </li>
          ))}
        </ol>
      )}
    </Bloc>
  );
}

function EnBref({ m }: { m: Mission }) {
  return (
    <div className={`${carte} p-5`} data-testid="mission-details">
      <h2 className="m-0 text-xs font-bold uppercase tracking-wide text-loam-600">En bref</h2>
      <ul className="m-0 mt-3 flex list-none flex-col gap-2.5 p-0 text-sm text-loam-800">
        <li data-testid="mission-duration">{m.details.duration}</li>
        <li>{m.details.location}</li>
        <li data-testid="mission-places">{m.details.places}</li>
        {m.details.envelope && <li data-testid="mission-envelope">Temps prévu : {m.details.envelope}</li>}
      </ul>
      <div className="mt-4 border-t border-loam-100 pt-4">
        <h3 className="m-0 text-xs font-bold uppercase tracking-wide text-loam-600">Référent</h3>
        {m.referent ? (
          <div className="mt-2 flex items-center gap-3" data-testid="mission-referent">
            <Visage p={m.referent} />
            <a href={m.referent.href} className={`inline-flex min-h-11 items-center font-bold text-loam-900 hover:text-brand-700 ${focus}`}>
              {m.referent.name}
            </a>
          </div>
        ) : (
          <p className="m-0 mt-2 text-sm text-loam-600">À désigner</p>
        )}
      </div>
    </div>
  );
}

// `missions/_proposal_card` : valider ou classer l'idée (v1 MissionProposalsController#accept et #decline).
function CarteIdee({ m, annoncer }: { m: Mission; annoncer: (message: string) => void }) {
  const p = m.proposal!;
  return (
    <div className={`${carte} p-5`} data-testid="mission-proposal-card">
      <h2 className={`m-0 text-xl ${serif}`}>Une idée de membre</h2>
      <p className="m-0 mt-1 text-sm text-loam-700">{p.by}</p>
      <div className="mt-3 flex items-center gap-3">
        <Soutenir missionId={m.id} soutien={p.vote} titre={m.title} />
        <p className="m-0 text-sm text-loam-700">{p.vote.label}</p>
      </div>
      {p.decision_note && (
        <p className="m-0 mt-3 rounded-lg bg-loam-100 px-3 py-2 text-sm text-loam-700" data-testid="mission-decision-note">
          {p.decision_note}
        </p>
      )}
      {p.can_decide && <DecisionIdee missionId={m.id} annoncer={annoncer} />}
    </div>
  );
}

// `missions/_team` : remercier un Hero et tout geste d'admin se font en v1.
function Equipe({ id, t }: { id: number; t: NonNullable<Mission["team"]> }) {
  return (
    <section className={`${carte} p-5`} aria-labelledby="equipe-titre" data-testid="mission-team">
      <h2 id="equipe-titre" className={`m-0 text-xl ${serif}`}>
        L'équipe
      </h2>
      <p className="m-0 mt-1 text-sm text-loam-600">{t.places}</p>
      {t.heroes.length === 0 ? (
        <p className="m-0 mt-3 text-sm text-loam-600">Personne encore. Les admins confient la mission à un membre qui a levé la main.</p>
      ) : (
        <ul className="m-0 mt-3 flex list-none flex-col gap-3 p-0" data-testid="mission-heroes">
          {t.heroes.map((h) => (
            <li key={h.id} className="flex items-start gap-3" data-testid="mission-hero">
              <Visage p={h} />
              <div className="min-w-0">
                <p className="m-0 text-sm font-bold text-loam-900">{h.name}</p>
                <p className={`m-0 text-xs ${h.active ? "text-brand-700" : "text-amber-800"}`} data-testid="mission-hero-status">
                  {h.status}
                </p>
                {h.mentor && <p className="m-0 text-xs text-loam-600">{h.mentor}</p>}
                {h.thank_href && (
                  <a href={h.thank_href} className={`inline-flex min-h-11 items-center text-xs font-bold text-brand-700 hover:underline ${focus}`}>
                    {h.thank_label}
                  </a>
                )}
              </div>
            </li>
          ))}
        </ul>
      )}
      {t.thanks.length > 0 && (
        <div className="mt-4 border-t border-loam-100 pt-3" data-testid="mission-thanks">
          <h3 className="m-0 text-xs font-bold uppercase tracking-wide text-loam-600">Les mercis · {t.thanks_count}</h3>
          <ul className="m-0 mt-2 flex list-none flex-col gap-1.5 p-0">
            {t.thanks.map((x, i) => (
              <li key={i} className="text-sm text-loam-700">
                {x.line}
                {x.note && <span className="block text-xs italic text-loam-600">« {x.note} »</span>}
              </li>
            ))}
          </ul>
        </div>
      )}
      {t.past.length > 0 && (
        <div className="mt-4 border-t border-loam-100 pt-3" data-testid="mission-past-heroes">
          <h3 className="m-0 text-xs font-bold uppercase tracking-wide text-loam-600">Ils et elles ont porté la mission</h3>
          <ul className="m-0 mt-2 flex list-none flex-col gap-2 p-0">
            {t.past.map((p, i) => (
              <li key={i} className="text-sm text-loam-700" data-testid="mission-past-hero">
                <span className="font-bold text-loam-900">{p.name}</span> {p.line}
                {p.removal_reason && <span className="block text-xs text-loam-600">{p.removal_reason}</span>}
                {p.handover_note && <span className="block text-xs italic text-loam-600">« {p.handover_note} »</span>}
              </li>
            ))}
          </ul>
        </div>
      )}
      {t.manage_href && (
        <Link to={`/member/missions/${id}/manage`} className={`${piluleClaire} mt-4`} data-testid="mission-team-manage">
          Gérer l'équipe
        </Link>
      )}
    </section>
  );
}

// `missions/_sown` : le total et les prénoms pour tous, le détail pour soi
// (ou l'admin) ; revoir les heures et régler l'enveloppe se font dans « Gérer ».
function QuiASeme({ id, s }: { id: number; s: NonNullable<Mission["sown"]> }) {
  return (
    <section className={`${carte} min-w-0 p-5`} aria-labelledby="seme-titre" data-testid="mission-sown">
      <h2 id="seme-titre" className={`m-0 text-xl ${serif}`}>
        Qui a semé
      </h2>
      {s.any ? (
        <>
          <div className="mt-3 grid grid-cols-2 gap-3">
            <div className="rounded-xl bg-brand-50 p-3">
              <p className="m-0 text-2xl font-bold tabular-nums text-brand-800" data-testid="mission-total-hours">
                {s.total_hours}
              </p>
              <p className="m-0 text-xs text-loam-600">heures données</p>
            </div>
            <div className="rounded-xl bg-brand-50 p-3">
              <p className="m-0 text-2xl font-bold tabular-nums text-brand-800" data-testid="mission-total-semos">
                {s.total_semos}
              </p>
              <p className="m-0 text-xs text-loam-600">Semos semés</p>
            </div>
          </div>
          {s.sowers && (
            <p className="m-0 mt-3 text-sm text-loam-800" data-testid="mission-sowers">
              {s.sowers}
            </p>
          )}
          {s.detail.length > 0 && (
            <div className="relative mt-4 overflow-x-auto">
              <table className="w-full text-sm" data-testid="mission-hours-detail">
                <caption className="mb-1 text-left text-xs text-loam-600">{s.detail_caption}</caption>
                <thead className="text-left text-xs text-loam-600">
                  <tr>
                    <th scope="col" className="py-1 font-semibold">Qui</th>
                    <th scope="col" className="px-2 text-right font-semibold">Heures</th>
                    <th scope="col" className="px-2 text-right font-semibold">Semos</th>
                    <th scope="col" className="pl-2 font-semibold">Dates</th>
                  </tr>
                </thead>
                <tbody>
                  {s.detail.map((r, i) => (
                    <tr key={i} className="border-t border-loam-100">
                      <td className="py-1.5 pr-2">{r.name}</td>
                      <td className="whitespace-nowrap px-2 text-right tabular-nums">{r.hours}</td>
                      <td className="whitespace-nowrap px-2 text-right tabular-nums">{r.semos}</td>
                      <td className="pl-2 text-xs text-loam-600">{r.dates}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </>
      ) : (
        <p className="m-0 mt-2 text-sm text-loam-600">{s.empty_text}</p>
      )}
      {s.envelope && (
        <div className="mt-4 border-t border-loam-100 pt-4" data-testid="mission-envelope-usage">
          <p className="m-0 text-sm text-loam-800">{s.envelope.text}</p>
          <Barre valeur={s.envelope.percent} nom="Temps prévu utilisé" alerte={s.envelope.over} />
        </div>
      )}
      {s.review_href && (
        <Link to={`/member/missions/${id}/manage#heures`} className={`${piluleClaire} mt-4`} data-testid="mission-hours-review">
          Revoir les heures
        </Link>
      )}
    </section>
  );
}

// `missions/_interest` : lever la main avec un petit mot, publié sur la mission.
function Interet({ m, i }: { m: Mission; i: NonNullable<Mission["interest"]> }) {
  const geste = useGesteMission(m.id);
  const [note, setNote] = useState(i.mine?.note ?? "");
  useEffect(() => setNote(i.mine?.note ?? ""), [i.mine?.note]);
  const [annonce, annoncer] = useAnnouncer();
  const [refus, setRefus] = useState<{ texte: string; n: number } | null>(null);
  const [confirmer, setConfirmer] = useState(false);
  const retirerRef = useRef<HTMLButtonElement>(null);
  // « Annuler » (ou Échap) fait disparaître la confirmation : le focus revient
  // au bouton « Je retire mon intérêt », une fois celui-ci remonté.
  const rendreRetirer = useRef(false);
  useEffect(() => {
    if (confirmer || !rendreRetirer.current) return;
    rendreRetirer.current = false;
    retirerRef.current?.focus();
  }, [confirmer]);
  const champRef = useRef<HTMLTextAreaElement>(null);
  const aideId = useId();
  const erreurId = useId();
  const trop = note.length > 500;

  const refuser = (e: unknown, defaut: string) => setRefus((r) => ({ texte: messageDe(e, defaut), n: (r?.n ?? 0) + 1 }));

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (geste.isPending) return;
    if (trop) {
      setRefus((r) => ({ texte: "Ton mot dépasse 500 caractères.", n: (r?.n ?? 0) + 1 }));
      champRef.current?.focus();
      return;
    }
    setRefus(null);
    geste.mutate({ geste: "interest", note }, { onSuccess: ({ notice }) => annoncer(notice), onError: (er) => refuser(er, "Ton intérêt n'a pas pu être enregistré.") });
  };
  const retirer = () =>
    geste.mutate(
      { geste: "withdraw" },
      {
        onSuccess: ({ notice }) => {
          setConfirmer(false);
          annoncer(notice);
          champRef.current?.focus();
        },
        onError: (er) => refuser(er, "Ton intérêt n'a pas pu être retiré."),
      },
    );

  return (
    <section className={`${carte} min-w-0 p-5`} id="interet" aria-labelledby="interet-titre" data-testid="mission-interest">
      <h2 id="interet-titre" className={`m-0 text-xl ${serif}`}>
        Ça m'intéresse
      </h2>
      <p role="status" className="m-0 text-sm font-bold text-brand-700 empty:sr-only" data-testid="mission-interest-annonce">
        {annonce}
      </p>
      {refus && (
        <p key={refus.n} role="alert" id={erreurId} className="m-0 mt-2 text-sm font-bold text-danger-700">
          {refus.texte}
        </p>
      )}
      {!i.open ? (
        <p className="m-0 mt-2 text-sm text-loam-600">Cette mission n'est plus à pourvoir.</p>
      ) : !i.can_act ? (
        <p className="m-0 mt-2 text-sm text-loam-600" data-testid="mission-interest-impersonation">
          Tu regardes My Semisto à la place d'un membre : lever la main est un geste du membre.
        </p>
      ) : (
        <>
          {i.mine ? (
            <p className="m-0 mt-2 rounded-lg bg-brand-50 px-3 py-2 text-sm text-brand-800" data-testid="mission-interest-yours">
              Tu as levé la main pour cette mission. L'équipe te recontacte.
            </p>
          ) : (
            <p className="m-0 mt-2 text-sm text-loam-600" id={aideId}>
              Lève la main et dis en deux mots ce qui te donne envie. Ton mot sera visible par les membres du hub.
            </p>
          )}
          <form onSubmit={envoyer} className="mt-3 flex flex-col gap-3" data-testid="mission-interest-form" noValidate>
            <label htmlFor="mission-interest-note" className="text-xs font-semibold text-loam-700">
              Ton petit mot (facultatif)
            </label>
            <textarea
              id="mission-interest-note"
              ref={champRef}
              rows={3}
              value={note}
              onChange={(e) => setNote(e.target.value)}
              placeholder="Ex. J'adore accueillir des groupes et je suis libre le samedi."
              aria-invalid={trop || undefined}
              aria-describedby={[i.mine ? null : aideId, refus ? erreurId : null, `${aideId}-compte`].filter(Boolean).join(" ")}
              className={`w-full rounded-xl border bg-white px-3 py-2 text-base text-loam-900 ${trop ? "border-danger-600" : "border-loam-200"} ${focus}`}
              data-testid="mission-interest-note"
            />
            <p id={`${aideId}-compte`} className={`m-0 text-xs ${trop ? "font-bold text-danger-700" : "text-loam-600"}`}>
              {note.length} / 500 caractères
            </p>
            <button type="submit" aria-disabled={geste.isPending} className={`${piluleFoncee} w-full justify-center aria-disabled:opacity-60`} data-testid="mission-interest-submit">
              {i.mine ? "Mettre à jour mon mot" : "Ça m'intéresse"}
            </button>
          </form>
          {i.mine &&
            (confirmer ? (
              <ConfirmationEnLigne
                texte="Retirer ton intérêt pour cette mission ?"
                libelle="Je retire mon intérêt"
                danger
                envoi={geste.isPending}
                onConfirmer={retirer}
                onAnnuler={() => {
                  rendreRetirer.current = true;
                  setConfirmer(false);
                }}
                testId="mission-interest-withdraw-confirm"
              />
            ) : (
              <button
                ref={retirerRef}
                type="button"
                onClick={() => setConfirmer(true)}
                className={`mt-2 inline-flex min-h-11 w-full items-center justify-center text-sm font-semibold text-loam-700 hover:text-danger-700 ${focus}`}
                data-testid="mission-interest-withdraw"
              >
                Je retire mon intérêt
              </button>
            ))}
        </>
      )}

      <div className="mt-5 border-t border-loam-100 pt-4">
        <h3 className="m-0 text-xs font-bold uppercase tracking-wide text-loam-600">
          Ils et elles ont levé la main · {i.items.length}
        </h3>
        {i.items.length === 0 ? (
          <p className="m-0 mt-2 text-sm text-loam-600">Sois la première personne à lever la main.</p>
        ) : (
          <ul className="m-0 mt-3 flex list-none flex-col gap-3 p-0" data-testid="mission-interests">
            {i.items.map((p) => (
              <li key={p.id} className="flex items-start gap-3" data-testid="mission-interest-item">
                <Visage p={p} />
                <div className="min-w-0">
                  <p className="m-0 text-sm font-bold text-loam-900">{p.name}</p>
                  {p.note && <p className="m-0 mt-0.5 whitespace-pre-line text-sm text-loam-700 [overflow-wrap:anywhere]">{p.note}</p>}
                </div>
              </li>
            ))}
          </ul>
        )}
      </div>
    </section>
  );
}

// Valider l'idée (elle devient une mission à pourvoir, la personne est prévenue)
// ou la classer avec un mot pour elle : le mot est facultatif, comme en v1.
function DecisionIdee({ missionId, annoncer }: { missionId: number; annoncer: (message: string) => void }) {
  const decider = useDecisionIdee(missionId);
  const [note, setNote] = useState("");
  const [refus, setRefus] = useState<string | null>(null);
  const champ = useId();
  const premier = useRef<HTMLButtonElement>(null);

  const envoyer = async (decision: "accept" | "decline") => {
    if (decider.isPending) return;
    setRefus(null);
    try {
      const r = await decider.mutateAsync({ decision, note });
      annoncer(r.notice);
      // Le formulaire s'en va avec la décision : le focus rejoint le titre.
      window.setTimeout(() => document.getElementById("mission-titre")?.focus(), 0);
    } catch (e) {
      setRefus(refusCarnet(e, "La décision n'a pas pu être enregistrée. Réessaie.").message);
      premier.current?.focus();
    }
  };

  return (
    <div className="mt-4 flex flex-col gap-3" data-testid="mission-proposal-decide">
      <div>
        <label htmlFor={champ} className="mb-1 block text-sm font-semibold text-loam-800">
          Un mot pour la personne (facultatif)
        </label>
        <textarea
          id={champ}
          rows={2}
          maxLength={2000}
          value={note}
          onChange={(e) => setNote(e.target.value)}
          aria-describedby={`${champ}-aide`}
          className="block min-h-11 w-full rounded-xl border border-loam-200 bg-white px-3 py-2 text-loam-900 focus-visible:outline-2 focus-visible:outline-brand-600"
          data-testid="mission-decision-note-input"
        />
        <p id={`${champ}-aide`} className="m-0 mt-1 text-xs text-loam-600">
          Elle reçoit un e-mail avec ta décision et ce mot.
        </p>
      </div>
      {refus && (
        <p role="alert" className="m-0 text-sm font-semibold text-danger-700">
          {refus}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button ref={premier} type="button" className={piluleFoncee} aria-disabled={decider.isPending || undefined} onClick={() => void envoyer("accept")} data-testid="mission-proposal-accept">
          Valider : elle devient à pourvoir
        </button>
        <button type="button" className={piluleClaire} aria-disabled={decider.isPending || undefined} onClick={() => void envoyer("decline")} data-testid="mission-proposal-decline">
          Classer l'idée
        </button>
      </div>
    </div>
  );
}
