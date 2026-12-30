import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useMissionAction, useMissionMember, type Mission, type Person } from "../../api/memberMissions";
import { useDecisionIdea } from "../../api/missionCoordination";
import { notebookRefusal } from "../../api/notebooks";
import { RichText } from "../../components/RichText";
import { useAnnouncer } from "../../lib/announce";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { Breadcrumb } from "../../ui/Navigation";
import { NotFound } from "../NotFound";
import { Complete, WriteANew, Crest, HeroActions, DeleteANew, HeroLife, AnnouncementZone, useLifeAnnouncement } from "./MissionLife";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import { Bar, Failure, NBSP, memberRefusal, Badge, STATUSES, Support, card as cardClass, focus, messageOf, lightPill as lightPillClass, darkPill as darkPillClass, serif } from "./Missions";
import "../../styles/memberSpace.css";

// Une mission des Food Forest Heroes (v2), d'après la v1 /my/missions/:id
// (`my_semisto/missions/show` et ses partiels) : la mission accomplie, ma
// mission (l'engagement à accepter, puis le kit), les photos, la description,
// les résultats et indicateurs, les nouvelles, « En bref » et le référent,
// l'idée et ses « +1 », l'écusson, l'équipe, « Qui a semé », et « Ça
// m'intéresse » avec son mot. Accepter son engagement, corriger la mission, la
// gérer (équipe, projet, heures) et trancher une idée se font ici, comme la vie
// d'une mission (nouvelles, mercis, pause, « Je continue », relais, « Mission
// accomplie », retirer un Hero, l'écusson : MissionLife.tsx). Plus rien ne renvoie
// vers la page v1, que l'adresse dédiée du portail (sans /app) est seule à servir.

export function MemberMission() {
  const { id = "" } = useParams();
  const query = useMissionMember(id);
  const h1 = useRef<HTMLHeadingElement>(null);
  const m = query.data;
  // Un premier chargement en échec garde aussi le focus sur la page : un titre
  // « Mission » le reçoit, au-dessus du refus.
  const failure = query.errorUpdateCount > 0 && !m;
  useFocusToArrival(m ? `mission-membre-${id}` : failure ? `mission-membre-${id}-echec` : null, h1);

  const code = query.error instanceof ApiError ? query.error.code : null;
  if (query.error instanceof ApiError && query.error.status === 404 && code !== "no_member" && !m) return <NotFound />;

  const body = (
    <>
      <div className="flex flex-wrap items-start justify-between gap-3">
        <Breadcrumb
          items={[
            { libelle: "Accueil", to: "/" },
            { libelle: "Missions", to: "/member/missions" },
            { libelle: m?.title ?? "Mission" },
          ]}
        />
        {m?.admin && (
          <span className="flex flex-wrap items-center gap-2">
            <Link to={`/member/missions/${m.id}/edit`} className={lightPillClass} data-testid="mission-modifier">
              Modifier la mission
            </Link>
            {m.can_complete && <Complete m={m} />}
            <Link to={`/member/missions/${m.id}/manage`} className={lightPillClass} data-testid="mission-gerer">
              Gérer l'équipe et les heures
            </Link>
          </span>
        )}
      </div>

      {failure ? (
        <>
          <h1 ref={h1} tabIndex={-1} className={`m-0 text-[clamp(1.75rem,5vw,2.5rem)] leading-tight focus:outline-none ${serif}`}>
            Mission
          </h1>
          {memberRefusal(code) ?? <Failure quoi="cette mission" reread={() => query.refetch()} inProgress={query.isFetching} attempt={query.errorUpdateCount} />}
        </>
      ) : !m ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : (
        <Content m={m} h1={h1} />
      )}
    </>
  );
  return (
    <div className="flex min-w-0 max-w-5xl flex-col gap-5" data-testid="mission-membre">
      {m ? <AnnouncementZone m={m}>{body}</AnnouncementZone> : body}
    </div>
  );
}

function Content({ m, h1 }: { m: Mission; h1: React.RefObject<HTMLHeadingElement | null> }) {
  return (
    <>
      {!m.member_visible && (
        <p className="m-0 rounded-xl bg-tuile-lavande px-4 py-3 text-sm text-encre-douce" data-testid="mission-not-public">
          Cette mission n'est visible que par les admins du hub.
        </p>
      )}
      {m.accomplished && (
        <div className="flex items-center gap-4 rounded-2xl bg-encre px-5 py-4 text-white" data-testid="mission-accomplished">
          <div className="min-w-0">
            <p className="m-0 font-[family-name:var(--font-display)] text-xl">{m.accomplished.title}</p>
            {m.accomplished.thanks && <p className="m-0 text-sm text-white/90">{m.accomplished.thanks}</p>}
          </div>
        </div>
      )}
      {m.assignment && <MyMission m={m} a={m.assignment} />}

      <article className="flex min-w-0 flex-col gap-6" aria-labelledby="mission-titre" data-testid="mission">
        <header className="flex min-w-0 flex-col gap-2">
          <div className="flex flex-wrap items-center gap-2">
            {m.category && <Badge testId="mission-category">{m.category.label}</Badge>}
            <Badge className={STATUSES[m.status.key]} testId="mission-status">
              {m.status.label}
            </Badge>
            {m.first_step && <Badge className="bg-tuile-lavande text-prune">Premier pas</Badge>}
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
                    <img src={p.url} alt={p.alt} loading={i === 0 ? "eager" : "lazy"} className="w-full rounded-xl border border-encre/10 object-cover" data-testid="mission-photo" />
                    {p.caption && (
                      <figcaption className="mt-1.5 text-sm italic text-texte-discret" data-testid="mission-photo-caption">
                        {p.caption}
                      </figcaption>
                    )}
                  </figure>
                ))}
              </div>
            )}
            {m.description_html && <RichText html={m.description_html} level={2} data-testid="mission-description" />}
            {m.outcomes.length > 0 && (
              <Block titre="Résultats attendus" testId="mission-outcomes">
                <ul className="m-0 flex list-none flex-col gap-2 p-0">
                  {m.outcomes.map((o) => (
                    <li key={o.title} className="flex items-start gap-2.5 text-sm text-encre" data-testid="mission-outcome">
                      <span aria-hidden="true" className={`mt-0.5 flex h-5 w-5 flex-none items-center justify-center rounded-full text-xs ${o.achieved ? "bg-encre text-white" : "border border-encre/20 text-transparent"}`}>
                        ✓
                      </span>
                      <span className={o.achieved ? "text-texte-discret" : undefined}>
                        {o.title}
                        {o.achieved && <span className="ml-1 text-xs font-bold text-prune">Atteint</span>}
                      </span>
                    </li>
                  ))}
                </ul>
              </Block>
            )}
            {m.indicators.length > 0 && (
              <Block titre="Indicateurs d'impact" testId="mission-indicators">
                <ul className="m-0 grid list-none gap-3 p-0 sm:grid-cols-2">
                  {m.indicators.map((i) => (
                    <li key={i.name} className={`${cardClass} p-4`} data-testid="mission-indicator">
                      <p className="m-0 text-sm font-semibold text-encre-douce">{i.name}</p>
                      <p className="m-0 mt-1 text-2xl font-bold tabular-nums text-encre">
                        {i.value} {i.unit && <span className="text-sm font-normal text-texte-discret">{i.unit}</span>}
                      </p>
                      {i.percent !== null && <Bar valeur={i.percent} nom={i.name} />}
                    </li>
                  ))}
                </ul>
              </Block>
            )}
            <News m={m} />
          </div>

          <aside className="flex min-w-0 flex-col gap-5 md:col-span-2" aria-label="La mission en bref">
            <InBrief m={m} />
            {m.proposal && <IdeaCard m={m} />}
            <Crest m={m} />
            {m.team && <Team m={m} t={m.team} />}
            {m.sown && <WhoToSown id={m.id} s={m.sown} />}
            {m.interest && <Interet m={m} i={m.interest} />}
          </aside>
        </div>
      </article>
    </>
  );
}

function Block({ titre: title, testId, children }: { titre: string; testId: string; children: ReactNode }) {
  const id = useId();
  return (
    <section aria-labelledby={id} className="flex min-w-0 flex-col gap-3" data-testid={testId}>
      <h2 id={id} className={`m-0 text-xl ${serif}`}>
        {title}
      </h2>
      {children}
    </section>
  );
}

export function Face({ p, size = 36 }: { p: Pick<Person, "name" | "initials" | "avatar_url">; size?: number }) {
  return (
    <span aria-hidden="true" className="flex flex-none items-center justify-center overflow-hidden rounded-full bg-tuile-lavande text-xs font-bold text-prune" style={{ width: size, height: size }}>
      {p.avatar_url ? <img src={p.avatar_url} alt="" className="h-full w-full object-cover" /> : p.initials}
    </span>
  );
}

// `missions/_hero_banner` : accepter son engagement, puis le kit et les gestes
// de la vie d'une mission (continuer, souffler, passer le relais).
function MyMission({ m, a }: { m: Mission; a: NonNullable<Mission["assignment"]> }) {
  const id = m.id;
  if (a.state === "pending") {
    return (
      <div className="flex flex-wrap items-center gap-3 rounded-xl bg-tuile-ble px-4 py-3 text-sm text-ton-attention" data-testid="mission-engagement-callout">
        <p className="m-0 min-w-48 flex-1">
          <strong>Cette mission t'est confiée.</strong> Lis la note d'organisation et accepte ton engagement pour devenir Hero.
        </p>
        <Link to={`/member/missions/${id}/engagement`} className={darkPillClass} data-testid="mission-engagement-link">
          Voir mon engagement
        </Link>
      </div>
    );
  }
  return (
    <section className={`${cardClass} p-5`} aria-labelledby="kit-titre" data-testid="mission-kit">
      <h2 id="kit-titre" className={`m-0 text-xl ${serif}`}>
        Ton kit de démarrage
      </h2>
      <p className="m-0 mt-1 text-sm text-encre-douce">{a.welcome}</p>
      <ol className="m-0 mt-3 flex flex-col gap-2 pl-5 text-sm text-encre">
        <li>
          {a.project ? (
            <>
              Ouvre le projet de la mission{NBSP}:{" "}
              <a href={a.project.href} className="font-bold text-prune underline">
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
          <Link to={`/member/missions/${id}/engagement`} className="inline-flex min-h-11 items-center text-prune underline">
            Relire la note d'organisation
          </Link>
        </li>
      </ol>
      <HeroLife m={m} a={a} />
    </section>
  );
}

function News({ m }: { m: Mission }) {
  const u = m.updates;
  if (!u.can_post && u.items.length === 0) return null;
  return (
    <Block titre="Nouvelles de la mission" testId="mission-updates">
      <WriteANew m={m} />
      {u.items.length === 0 ? (
        <p className="m-0 text-sm text-texte-discret">Pas encore de nouvelles.</p>
      ) : (
        <ol className="m-0 flex list-none flex-col gap-4 p-0">
          {u.items.map((n) => (
            <li key={n.id} className={`${cardClass} min-w-0 p-4`} data-testid="mission-update">
              <div className="flex items-center gap-3">
                <Face p={n.author} />
                <div className="min-w-0">
                  <p className="m-0 text-sm font-bold text-encre">{n.author.name}</p>
                  <p className="m-0 text-xs text-texte-discret">{n.date}</p>
                </div>
              </div>
              <RichText html={n.body_html} level={3} className="mt-3 text-sm" />
              {n.photo_url && <img src={n.photo_url} alt="Photo de la nouvelle" loading="lazy" className="mt-3 w-full rounded-lg border border-encre/10 object-cover" />}
              {n.can_delete && <DeleteANew m={m} id={n.id} />}
            </li>
          ))}
        </ol>
      )}
    </Block>
  );
}

function InBrief({ m }: { m: Mission }) {
  return (
    <div className={`${cardClass} p-5`} data-testid="mission-details">
      <h2 className="m-0 text-xs font-bold uppercase tracking-wide text-texte-discret">En bref</h2>
      <ul className="m-0 mt-3 flex list-none flex-col gap-2.5 p-0 text-sm text-encre">
        <li data-testid="mission-duration">{m.details.duration}</li>
        <li>{m.details.location}</li>
        <li data-testid="mission-places">{m.details.places}</li>
        {m.details.envelope && <li data-testid="mission-envelope">Temps prévu : {m.details.envelope}</li>}
      </ul>
      <div className="mt-4 border-t border-encre/7 pt-4">
        <h3 className="m-0 text-xs font-bold uppercase tracking-wide text-texte-discret">Référent</h3>
        {m.referent ? (
          <div className="mt-2 flex items-center gap-3" data-testid="mission-referent">
            <Face p={m.referent} />
            <a href={m.referent.href} className={`inline-flex min-h-11 items-center font-bold text-encre hover:text-encre ${focus}`}>
              {m.referent.name}
            </a>
          </div>
        ) : (
          <p className="m-0 mt-2 text-sm text-texte-discret">À désigner</p>
        )}
      </div>
    </div>
  );
}

// `missions/_proposal_card` : valider ou classer l'idée (v1 MissionProposalsController#accept et #decline).
function IdeaCard({ m }: { m: Mission }) {
  const p = m.proposal!;
  return (
    <div className={`${cardClass} p-5`} data-testid="mission-proposal-card">
      <h2 className={`m-0 text-xl ${serif}`}>Une idée de membre</h2>
      <p className="m-0 mt-1 text-sm text-encre-douce">{p.by}</p>
      <div className="mt-3 flex items-center gap-3">
        <Support missionId={m.id} support={p.vote} titre={m.title} />
        <p className="m-0 text-sm text-encre-douce">{p.vote.label}</p>
      </div>
      {p.decision_note && (
        <p className="m-0 mt-3 rounded-lg bg-tuile-lavande px-3 py-2 text-sm text-encre-douce" data-testid="mission-decision-note">
          {p.decision_note}
        </p>
      )}
      {p.can_decide && <DecisionIdea missionId={m.id} />}
    </div>
  );
}

// `missions/_team` : remercier un Hero et le retirer (admin) se font ici ;
// confier et relier un projet se font dans « Gérer ».
function Team({ m, t }: { m: Mission; t: NonNullable<Mission["team"]> }) {
  const id = m.id;
  return (
    <section className={`${cardClass} p-5`} aria-labelledby="equipe-titre" data-testid="mission-team">
      <h2 id="equipe-titre" className={`m-0 text-xl ${serif}`}>
        L'équipe
      </h2>
      <p className="m-0 mt-1 text-sm text-texte-discret">{t.places}</p>
      {t.heroes.length === 0 ? (
        <p className="m-0 mt-3 text-sm text-texte-discret">Personne encore. Les admins confient la mission à un membre qui a levé la main.</p>
      ) : (
        <ul className="m-0 mt-3 flex list-none flex-col gap-3 p-0" data-testid="mission-heroes">
          {t.heroes.map((h) => (
            <li key={h.id} className="flex items-start gap-3" data-testid="mission-hero">
              <Face p={h} />
              <div className="min-w-0">
                <p className="m-0 text-sm font-bold text-encre">{h.name}</p>
                <p className={`m-0 text-xs ${h.active ? "text-prune" : "text-ton-attention"}`} data-testid="mission-hero-status">
                  {h.status}
                </p>
                {h.mentor && <p className="m-0 text-xs text-texte-discret">{h.mentor}</p>}
                <HeroActions m={m} h={h} />
              </div>
            </li>
          ))}
        </ul>
      )}
      {t.thanks.length > 0 && (
        <div className="mt-4 border-t border-encre/7 pt-3" data-testid="mission-thanks">
          <h3 className="m-0 text-xs font-bold uppercase tracking-wide text-texte-discret">Les mercis · {t.thanks_count}</h3>
          <ul className="m-0 mt-2 flex list-none flex-col gap-1.5 p-0">
            {t.thanks.map((x, i) => (
              <li key={i} className="text-sm text-encre-douce">
                {x.line}
                {x.note && <span className="block text-xs italic text-texte-discret">« {x.note} »</span>}
              </li>
            ))}
          </ul>
        </div>
      )}
      {t.past.length > 0 && (
        <div className="mt-4 border-t border-encre/7 pt-3" data-testid="mission-past-heroes">
          <h3 className="m-0 text-xs font-bold uppercase tracking-wide text-texte-discret">Ils et elles ont porté la mission</h3>
          <ul className="m-0 mt-2 flex list-none flex-col gap-2 p-0">
            {t.past.map((p, i) => (
              <li key={i} className="text-sm text-encre-douce" data-testid="mission-past-hero">
                <span className="font-bold text-encre">{p.name}</span> {p.line}
                {p.removal_reason && <span className="block text-xs text-texte-discret">{p.removal_reason}</span>}
                {p.handover_note && <span className="block text-xs italic text-texte-discret">« {p.handover_note} »</span>}
              </li>
            ))}
          </ul>
        </div>
      )}
      {t.manage_href && (
        <Link to={`/member/missions/${id}/manage`} className={`${lightPillClass} mt-4`} data-testid="mission-team-manage">
          Gérer l'équipe
        </Link>
      )}
    </section>
  );
}

// `missions/_sown` : le total et les prénoms pour tous, le détail pour soi
// (ou l'admin) ; revoir les heures et régler l'enveloppe se font dans « Gérer ».
function WhoToSown({ id, s }: { id: number; s: NonNullable<Mission["sown"]> }) {
  return (
    <section className={`${cardClass} min-w-0 p-5`} aria-labelledby="seme-titre" data-testid="mission-sown">
      <h2 id="seme-titre" className={`m-0 text-xl ${serif}`}>
        Qui a semé
      </h2>
      {s.any ? (
        <>
          <div className="mt-3 grid grid-cols-2 gap-3">
            <div className="rounded-xl bg-tuile-lavande p-3">
              <p className="m-0 text-2xl font-bold tabular-nums text-encre" data-testid="mission-total-hours">
                {s.total_hours}
              </p>
              <p className="m-0 text-xs text-texte-discret">heures données</p>
            </div>
            <div className="rounded-xl bg-tuile-lavande p-3">
              <p className="m-0 text-2xl font-bold tabular-nums text-encre" data-testid="mission-total-semos">
                {s.total_semos}
              </p>
              <p className="m-0 text-xs text-texte-discret">Semos semés</p>
            </div>
          </div>
          {s.sowers && (
            <p className="m-0 mt-3 text-sm text-encre" data-testid="mission-sowers">
              {s.sowers}
            </p>
          )}
          {s.detail.length > 0 && (
            <div className="relative mt-4 overflow-x-auto">
              <table className="w-full text-sm" data-testid="mission-hours-detail">
                <caption className="mb-1 text-left text-xs text-texte-discret">{s.detail_caption}</caption>
                <thead className="text-left text-xs text-texte-discret">
                  <tr>
                    <th scope="col" className="py-1 font-semibold">Qui</th>
                    <th scope="col" className="px-2 text-right font-semibold">Heures</th>
                    <th scope="col" className="px-2 text-right font-semibold">Semos</th>
                    <th scope="col" className="pl-2 font-semibold">Dates</th>
                  </tr>
                </thead>
                <tbody>
                  {s.detail.map((r, i) => (
                    <tr key={i} className="border-t border-encre/7">
                      <td className="py-1.5 pr-2">{r.name}</td>
                      <td className="whitespace-nowrap px-2 text-right tabular-nums">{r.hours}</td>
                      <td className="whitespace-nowrap px-2 text-right tabular-nums">{r.semos}</td>
                      <td className="pl-2 text-xs text-texte-discret">{r.dates}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </>
      ) : (
        <p className="m-0 mt-2 text-sm text-texte-discret">{s.empty_text}</p>
      )}
      {s.envelope && (
        <div className="mt-4 border-t border-encre/7 pt-4" data-testid="mission-envelope-usage">
          <p className="m-0 text-sm text-encre">{s.envelope.text}</p>
          <Bar valeur={s.envelope.percent} nom="Temps prévu utilisé" alerte={s.envelope.over} />
        </div>
      )}
      {s.review_href && (
        <Link to={`/member/missions/${id}/manage#heures`} className={`${lightPillClass} mt-4`} data-testid="mission-hours-review">
          Revoir les heures
        </Link>
      )}
    </section>
  );
}

// `missions/_interest` : lever la main avec un petit mot, publié sur la mission.
function Interet({ m, i }: { m: Mission; i: NonNullable<Mission["interest"]> }) {
  const action = useMissionAction(m.id);
  const [note, setNote] = useState(i.mine?.note ?? "");
  useEffect(() => setNote(i.mine?.note ?? ""), [i.mine?.note]);
  const [announcement, announce] = useAnnouncer();
  const [refusal, setRefusal] = useState<{ texte: string; n: number } | null>(null);
  const [confirm, setConfirm] = useState(false);
  const removeRef = useRef<HTMLButtonElement>(null);
  // « Annuler » (ou Échap) fait disparaître la confirmation : le focus revient
  // au bouton « Je retire mon intérêt », une fois celui-ci remonté.
  const renderRemove = useRef(false);
  useEffect(() => {
    if (confirm || !renderRemove.current) return;
    renderRemove.current = false;
    removeRef.current?.focus();
  }, [confirm]);
  const fieldRef = useRef<HTMLTextAreaElement>(null);
  const helpId = useId();
  const errorId = useId();
  const too = note.length > 500;

  const refuse = (e: unknown, defaultValue: string) => setRefusal((r) => ({ texte: messageOf(e, defaultValue), n: (r?.n ?? 0) + 1 }));

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (action.isPending) return;
    if (too) {
      setRefusal((r) => ({ texte: "Ton mot dépasse 500 caractères.", n: (r?.n ?? 0) + 1 }));
      fieldRef.current?.focus();
      return;
    }
    setRefusal(null);
    action.mutate({ geste: "interest", note }, { onSuccess: ({ notice }) => announce(notice), onError: (er) => refuse(er, "Ton intérêt n'a pas pu être enregistré.") });
  };
  const remove = () =>
    action.mutate(
      { geste: "withdraw" },
      {
        onSuccess: ({ notice }) => {
          setConfirm(false);
          announce(notice);
          fieldRef.current?.focus();
        },
        onError: (er) => refuse(er, "Ton intérêt n'a pas pu être retiré."),
      },
    );

  return (
    <section className={`${cardClass} min-w-0 p-5`} id="interet" aria-labelledby="interet-titre" data-testid="mission-interest">
      <h2 id="interet-titre" className={`m-0 text-xl ${serif}`}>
        Ça m'intéresse
      </h2>
      <p role="status" className="m-0 text-sm font-bold text-prune empty:sr-only" data-testid="mission-interest-annonce">
        {announcement}
      </p>
      {refusal && (
        <p key={refusal.n} role="alert" id={errorId} className="m-0 mt-2 text-sm font-bold text-alerte">
          {refusal.texte}
        </p>
      )}
      {!i.open ? (
        <p className="m-0 mt-2 text-sm text-texte-discret">Cette mission n'est plus à pourvoir.</p>
      ) : !i.can_act ? (
        <p className="m-0 mt-2 text-sm text-texte-discret" data-testid="mission-interest-impersonation">
          Tu regardes My Semisto à la place d'un membre : lever la main est un geste du membre.
        </p>
      ) : (
        <>
          {i.mine ? (
            <p className="m-0 mt-2 rounded-lg bg-tuile-lavande px-3 py-2 text-sm text-encre" data-testid="mission-interest-yours">
              Tu as levé la main pour cette mission. L'équipe te recontacte.
            </p>
          ) : (
            <p className="m-0 mt-2 text-sm text-texte-discret" id={helpId}>
              Lève la main et dis en deux mots ce qui te donne envie. Ton mot sera visible par les membres du hub.
            </p>
          )}
          <form onSubmit={send} className="mt-3 flex flex-col gap-3" data-testid="mission-interest-form" noValidate>
            <label htmlFor="mission-interest-note" className="text-xs font-semibold text-encre-douce">
              Ton petit mot (facultatif)
            </label>
            <textarea
              id="mission-interest-note"
              ref={fieldRef}
              rows={3}
              value={note}
              onChange={(e) => setNote(e.target.value)}
              placeholder="Ex. J'adore accueillir des groupes et je suis libre le samedi."
              aria-invalid={too || undefined}
              aria-describedby={[i.mine ? null : helpId, refusal ? errorId : null, `${helpId}-compte`].filter(Boolean).join(" ")}
              className={`w-full rounded-xl border bg-white px-3 py-2 text-base text-encre ${too ? "border-alerte" : "border-filet-champ"} ${focus}`}
              data-testid="mission-interest-note"
            />
            <p id={`${helpId}-compte`} className={`m-0 text-xs ${too ? "font-bold text-alerte" : "text-texte-discret"}`}>
              {note.length} / 500 caractères
            </p>
            <button type="submit" aria-disabled={action.isPending} className={`${darkPillClass} w-full justify-center aria-disabled:opacity-60`} data-testid="mission-interest-submit">
              {i.mine ? "Mettre à jour mon mot" : "Ça m'intéresse"}
            </button>
          </form>
          {i.mine &&
            (confirm ? (
              <ConfirmationOnline
                texte="Retirer ton intérêt pour cette mission ?"
                libelle="Je retire mon intérêt"
                danger
                envoi={action.isPending}
                onConfirm={remove}
                onCancel={() => {
                  renderRemove.current = true;
                  setConfirm(false);
                }}
                testId="mission-interest-withdraw-confirm"
              />
            ) : (
              <button
                ref={removeRef}
                type="button"
                onClick={() => setConfirm(true)}
                className={`mt-2 inline-flex min-h-11 w-full items-center justify-center text-sm font-semibold text-encre-douce hover:text-alerte ${focus}`}
                data-testid="mission-interest-withdraw"
              >
                Je retire mon intérêt
              </button>
            ))}
        </>
      )}

      <div className="mt-5 border-t border-encre/7 pt-4">
        <h3 className="m-0 text-xs font-bold uppercase tracking-wide text-texte-discret">
          Ils et elles ont levé la main · {i.items.length}
        </h3>
        {i.items.length === 0 ? (
          <p className="m-0 mt-2 text-sm text-texte-discret">Sois la première personne à lever la main.</p>
        ) : (
          <ul className="m-0 mt-3 flex list-none flex-col gap-3 p-0" data-testid="mission-interests">
            {i.items.map((p) => (
              <li key={p.id} className="flex items-start gap-3" data-testid="mission-interest-item">
                <Face p={p} />
                <div className="min-w-0">
                  <p className="m-0 text-sm font-bold text-encre">{p.name}</p>
                  {p.note && <p className="m-0 mt-0.5 whitespace-pre-line text-sm text-encre-douce [overflow-wrap:anywhere]">{p.note}</p>}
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
function DecisionIdea({ missionId }: { missionId: number }) {
  // La décision rendue fait disparaître son formulaire : la zone d'annonce de la page parle.
  const announce = useLifeAnnouncement();
  const decide = useDecisionIdea(missionId);
  const [note, setNote] = useState("");
  const [refusal, setRefusal] = useState<string | null>(null);
  const field = useId();
  const first = useRef<HTMLButtonElement>(null);

  const send = async (decision: "accept" | "decline") => {
    if (decide.isPending) return;
    setRefusal(null);
    try {
      const r = await decide.mutateAsync({ decision, note });
      announce(r.notice);
      // Le formulaire s'en va avec la décision : le focus rejoint le titre.
      window.setTimeout(() => document.getElementById("mission-titre")?.focus(), 0);
    } catch (e) {
      setRefusal(notebookRefusal(e, "La décision n'a pas pu être enregistrée. Réessaie.").message);
      first.current?.focus();
    }
  };

  return (
    <div className="mt-4 flex flex-col gap-3" data-testid="mission-proposal-decide">
      <div>
        <label htmlFor={field} className="mb-1 block text-sm font-semibold text-encre">
          Un mot pour la personne (facultatif)
        </label>
        <textarea
          id={field}
          rows={2}
          maxLength={2000}
          value={note}
          onChange={(e) => setNote(e.target.value)}
          aria-describedby={`${field}-aide`}
          className="block min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 py-2 text-encre focus-visible:outline-2 focus-visible:outline-prune"
          data-testid="mission-decision-note-input"
        />
        <p id={`${field}-aide`} className="m-0 mt-1 text-xs text-texte-discret">
          Elle reçoit un e-mail avec ta décision et ce mot.
        </p>
      </div>
      {refusal && (
        <p role="alert" className="m-0 text-sm font-semibold text-alerte">
          {refusal}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button ref={first} type="button" className={darkPillClass} aria-disabled={decide.isPending || undefined} onClick={() => void send("accept")} data-testid="mission-proposal-accept">
          Valider : elle devient à pourvoir
        </button>
        <button type="button" className={lightPillClass} aria-disabled={decide.isPending || undefined} onClick={() => void send("decline")} data-testid="mission-proposal-decline">
          Classer l'idée
        </button>
      </div>
    </div>
  );
}
