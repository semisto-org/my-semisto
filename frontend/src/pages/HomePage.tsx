import { useEffect, useState, type ReactNode } from "react";
import { Link, useNavigate } from "react-router";
import { ApiError } from "../api/client";
import { useHome, type Home, type HomeHubAdmins, type HomeNewcomer } from "../api/home";
import { isSingleMemberSession, useMe } from "../api/me";
import { useOpenDirect } from "../api/messaging";
import { useMyProjects } from "../api/myProjects";
import { useNow } from "../app/MyBar";
import { longDate, itYa, dueDateDay } from "../lib/dates";
import { Avatar } from "../ui/Avatar";
import { classesButton, FOCUS } from "../ui/Button";
import { Card } from "../ui/Card";
import { TextLink } from "../ui/Navigation";
import { Skeleton } from "../ui/Feedback";
import { AdministrationToProcess, UpcomingSessions, useToProcessAdministration } from "./home/CoordinationBlocks";
import { RoleBlocks } from "./home/RoleBlocks";
import { NextMeeting, nextMeeting } from "./home/NextMeeting";
import { HubPill } from "./home/parts";
import { TodayTasks } from "./home/TodayTasks";
import { WaitingOnYou } from "./home/WaitingOnYou";
import { WeekStrip } from "./home/WeekStrip";
import { InvitationDirectory } from "./member/DirectoryInvitation";
import { MissionsFooter, NotebooksCard, SemosCard } from "./member/cardSpace";
import { messagingLink } from "./messaging/Thread";
import { ArrivalCelebration, HOME_TITLE } from "./welcome/Welcome";
import { ActivePeople } from "./project/HomeBanners";

// L'accueil unique sur `/` pour équipe et portail. Blocs adaptés via des nil
// (agir / semaine absents au portail). Plus de page « Espace membre »
// ni de page par hub : la vie de chaque hub se lit ici ; les admins en pied.
//
// Multi-hubs : pas de hub courant. Tout est fusionné ; quand la personne a
// plusieurs hubs, chaque ligne porte le nom du sien.

const sectionTitleClass = "m-0 mb-4 text-h2 font-black leading-tight text-encre";
const subtleClass = "m-0 text-courant text-texte-discret";
const strongLinkClass = "mt-2.5 inline-flex min-h-11 items-center text-corps";

// La fête d'arrivée passe avant le chargement : elle ne dépend d'aucune donnée.
export function HomePage() {
  const me = useMe();
  if (me.isPending) return <Skeleton lignes={5} label="Chargement de ton accueil…" />;
  return (
    <>
      <ArrivalCelebration />
      <BodyHome />
    </>
  );
}

function BodyHome() {
  const me = useMe();
  const home = useHome();
  const portal = isSingleMemberSession(me.data);
  // Active people (last 24 h) still come from GET /my/projects `accueil.actifs`,
  // same field the Projets page used; shown here so `/` carries hub pulse.
  // Portal has no team projects API: skip the query.
  const myProjects = useMyProjects("miens", { enabled: !portal });
  const now = useNow();
  const toProcess = useToProcessAdministration();

  useEffect(() => {
    if (home.data?.vers_designs) window.location.replace("/my/designs");
  }, [home.data?.vers_designs]);

  if (home.data?.vers_designs) return null;

  if (home.isPending) return <Skeleton lignes={5} label="Chargement de ton accueil…" />;
  if (home.isError)
    return (
      <div role="alert" className="flex flex-wrap items-center gap-3">
        <p className="m-0">Impossible de charger ton accueil.</p>
        <button type="button" onClick={() => void home.refetch()} className={classesButton("primary")}>
          Réessayer
        </button>
      </div>
    );

  const h = home.data!;
  const firstName = me.data ? me.data.first_name || me.data.name : null;
  const hubName = hubNamer(h);
  const activePeople = portal ? [] : (myProjects.data?.accueil.actifs ?? []);
  const meeting = nextMeeting(h.semaine, h.date, now);
  const waiting = h.agir?.waiting ?? [];
  const hasSide = waiting.length > 0 || toProcess.lignes.length > 0;
  const admins = h.hub?.admins ?? null;

  return (
    <div className="flex max-w-page flex-col gap-4 pb-10 md:gap-6">
      <header>
        <div className="flex flex-wrap items-start justify-between gap-x-4 gap-y-2">
          <div className="min-w-0">
            <h1 id={HOME_TITLE} tabIndex={-1} className="m-0 text-[28px] font-black leading-tight tracking-tight text-encre focus:outline-none md:text-h1">
              {firstName ? `Bonjour ${firstName}` : "Bonjour"}
            </h1>
            <p className="m-0 mt-1 text-corps text-texte-discret first-letter:uppercase md:text-base">{longDate(h.date)}</p>
          </div>
          {/* Quiet hub pulse: top-right of Accueil, beside the greeting. */}
          <ActivePeople actifs={activePeople} hubName={hubName} />
        </div>
      </header>

      <InvitationDirectory open={h.invitation_annuaire === true} />

      {/* The day (tasks, requests, the collective's week) is team work: the portal has none. */}
      {!portal && (
        <>
          <div className={`grid grid-cols-1 items-start gap-4 md:gap-5 ${hasSide ? "lg:grid-cols-[minmax(0,1.75fr)_minmax(0,1fr)]" : ""}`}>
            <div className="flex min-w-0 flex-col gap-4 md:gap-5">
              {meeting && <NextMeeting event={meeting} now={now} hub={hubName(meeting.hub_id)} />}
              <TodayTasks home={h} hubName={hubName} />
            </div>
            {hasSide && (
              <div className="flex min-w-0 flex-col gap-4 md:gap-5">
                <WaitingOnYou waiting={waiting} others={h.agir?.waiting_others ?? 0} hubName={hubName} />
                {toProcess.lignes.length > 0 && <AdministrationToProcess {...toProcess} />}
              </div>
            )}
          </div>
          <WeekStrip today={h.date} />
        </>
      )}

      <RoleBlocks />

      <UpcomingSessions />

      {h.hub && <HubLife home={h} hubName={hubName} />}
      {(h.toi || me.data?.espace_membre === true) && (
        <div className="flex flex-col gap-5">
          {h.toi && <You home={h} />}
          {me.data?.espace_membre === true && <MissionsFooter />}
        </div>
      )}
      {h.feedback && <FeedbackFooter feedback={h.feedback} />}
      {admins && admins.length > 0 && (
        <footer className="flex flex-col gap-5 border-t border-encre/10 pt-5">
          {admins.map((row) => (
            <HubAdminsRow key={row.hub_id} hub={row} hubName={hubName} ecrire={!portal} />
          ))}
        </footer>
      )}
    </div>
  );
}

// Le nom du hub d'une ligne, seulement quand la personne en a plusieurs.
function hubNamer(h: Home) {
  const names = new Map(h.hubs.map((hub) => [hub.id, hub.name]));
  return (hubId: number | null | undefined) => (h.hubs.length > 1 && hubId ? (names.get(hubId) ?? null) : null);
}

type HubName = ReturnType<typeof hubNamer>;

const plural = (n: number, a: string, several: string) => (n > 1 ? several : a);

// ── 4. La vie du hub ────────────────────────────────────────────────────────
function HubLife({ home, hubName }: { home: Home; hubName: HubName }) {
  const v = home.hub;
  if (!v) return null;
  const { news, welcome, thanks } = v;
  // Admins live in the page footer; skip an empty « La vie du hub ».
  if (!news && !welcome && !thanks) return null;
  const hasSide = welcome || thanks;
  return (
    <section aria-labelledby="t-hub">
      <h2 id="t-hub" className={sectionTitleClass}>
        La vie du hub
      </h2>
      <div className={`grid items-start gap-5 ${news && hasSide ? "lg:grid-cols-[minmax(0,3fr)_minmax(0,2fr)]" : ""}`}>
        {news && (
          <Card as="article" aria-labelledby="t-hub-nouvelle">
            <h3 id="t-hub-nouvelle" className="m-0 text-2xl font-black leading-tight tracking-tight text-encre-douce">
              {news.titre}
              <HubPill name={hubName(news.hub_id)} />
            </h3>
            <p className={`${subtleClass} mt-2`}>
              {news.auteur ? `Par ${news.auteur} · ` : ""}
              {itYa(news.publie_le)}
            </p>
            <TextLink to={`/news/${news.recording_id}`} aria-label={`Lire la suite : ${news.titre}`} className={strongLinkClass}>
              Lire la suite
            </TextLink>
          </Card>
        )}
        {hasSide && (
          <div className={news ? "flex flex-col gap-5" : "grid items-start gap-5 lg:grid-cols-2"}>
            {welcome && <WelcomeCard members={welcome} />}
            {thanks && (
              <Card titre="Un merci pour toi" niveau={3}>
                <blockquote className="m-0 text-corps text-encre">« {thanks.note} »</blockquote>
                {thanks.from && <p className={`${subtleClass} mt-1.5`}>De {thanks.from}</p>}
                <TextLink to={`/member/missions/${thanks.mission_id}`} className={strongLinkClass}>
                  Voir la mission
                </TextLink>
              </Card>
            )}
          </div>
        )}
      </div>
    </section>
  );
}

// Same door as the former hub page: name, role, commune, link to the directory.
const headerLinkClass = `inline-flex min-h-11 items-center text-courant font-bold text-prune underline-offset-2 hover:text-encre hover:underline ${FOCUS}`;

function WelcomeCard({ members }: { members: HomeNewcomer[] }) {
  return (
    <Card className="min-w-0">
      <div className="mb-2 flex flex-wrap items-center justify-between gap-x-3">
        <h3 className="m-0 text-h3-carte font-black leading-[1.2] text-encre">Nouveaux membres</h3>
        <TextLink to="/member/directory" className={headerLinkClass}>
          Annuaire
        </TextLink>
      </div>
      <ul className="m-0 flex list-none flex-col gap-1 p-0" data-testid="accueil-hub-welcome">
        {members.map((m) => (
          <li key={m.id}>
            <Link to={`/member/directory/${m.id}`} className={`flex min-h-11 items-center gap-3 rounded-lg px-1.5 py-1.5 no-underline hover:bg-canevas ${FOCUS}`}>
              <Avatar name={m.name} size={36} />
              <span className="min-w-0 flex-1">
                <span className="block text-courant font-black text-encre [overflow-wrap:anywhere]">{m.name}</span>
                <span className="block text-secondaire text-texte-discret">{[m.role, m.commune].filter(Boolean).join(", ")}</span>
              </span>
            </Link>
          </li>
        ))}
      </ul>
    </Card>
  );
}

const CONVERSATION_FAILURE = "La conversation n'a pas pu s'ouvrir. Réessaie dans un instant.";
const directLinkClass = "inline-flex min-h-11 items-center font-bold text-prune underline underline-offset-2 hover:text-encre";

function useConversationDirect(hubId: number) {
  const navigate = useNavigate();
  const openDirect = useOpenDirect(hubId);
  const [error, setError] = useState<string | null>(null);

  function open(people: number[], forbidden: string) {
    if (openDirect.isPending) return;
    setError(null);
    openDirect.mutate(
      { personnes: people },
      {
        onSuccess: (c) => navigate(messagingLink("direct", c.id, hubId), { state: { focusTitre: true } }),
        onError: (e) => setError(e instanceof ApiError && e.status === 403 ? forbidden : CONVERSATION_FAILURE),
      },
    );
  }

  return { inProgress: openDirect.isPending, error, ouvrir: open };
}

function DirectWriteButton({ inProgress, onClick, children }: { inProgress: boolean; onClick: () => void; children: ReactNode }) {
  return (
    <button type="button" onClick={onClick} aria-disabled={inProgress || undefined} className={`${directLinkClass} ${FOCUS}`}>
      {inProgress ? "Ouverture…" : children}
    </button>
  );
}

function HubAdminsRow({ hub, hubName, ecrire: write }: { hub: HomeHubAdmins; hubName: HubName; ecrire: boolean }) {
  const { inProgress, error, ouvrir: open } = useConversationDirect(hub.hub_id);
  const others = hub.people.filter((a) => !a.me);
  return (
    <section aria-labelledby={`t-hub-admins-${hub.hub_id}`} className="flex min-w-0 flex-wrap items-center gap-x-4 gap-y-2" data-testid={`accueil-hub-admins-${hub.hub_id}`}>
      <h3 id={`t-hub-admins-${hub.hub_id}`} className="m-0 text-secondaire font-bold text-encre-douce">
        Admins{hubName(hub.hub_id) ? ` · ${hub.name}` : " du hub"}
      </h3>
      <ul className="m-0 flex list-none flex-wrap items-center gap-x-4 gap-y-2 p-0">
        {hub.people.map((a) => (
          <li key={a.id} className="flex items-center gap-2 text-secondaire text-encre">
            <Avatar name={a.name} size={26} />
            <span className="[overflow-wrap:anywhere]">
              {a.name}
              {a.me && <span className="text-encre-douce"> (toi)</span>}
            </span>
          </li>
        ))}
      </ul>
      {write && others.length > 0 && (
        <p className="m-0 text-secondaire text-encre-douce md:ml-auto">
          Une question sur le hub ?{" "}
          <DirectWriteButton inProgress={inProgress} onClick={() => open(others.map((a) => a.id), "Tu ne peux pas leur écrire depuis ce hub.")}>
            Écris-leur dans la Messagerie.
          </DirectWriteButton>
        </p>
      )}
      {error && (
        <p role="alert" className="m-0 w-full text-secondaire font-bold text-alerte">
          {error}
        </p>
      )}
    </section>
  );
}

// ── 5. Mes Semos / Carnets (sibling cards, no outer « Ton espace » wrapper) ─
function SpaceItem({ to, libelle: label, valeur: value }: { to: string; libelle: string; valeur: string }) {
  return (
    <Link to={to} className={`flex min-h-11 flex-col justify-center rounded-lg text-encre no-underline hover:bg-canevas ${FOCUS}`}>
      <span className={subtleClass}>{label}</span>
      <span className="text-h3-carte font-bold">{value}</span>
    </Link>
  );
}

function You({ home }: { home: Home }) {
  const t = home.toi;
  if (!t) return null;
  // `toi` is omitted when every field is nil, so there is always something to show.
  const notebooks = t.notebooks ?? [];
  const hasSpaceItems = Boolean(t.next_activity || t.marketplace_new !== null || t.herbarium);
  const hasCards = Boolean(t.semos || notebooks.length > 0);
  return (
    <div className="flex flex-col gap-5">
      {hasSpaceItems && (
        <div className="flex flex-wrap items-center gap-7">
          {t.next_activity && (
            <SpaceItem
              to={`/member/activities/${t.next_activity.id}`}
              libelle="Prochaine activité"
              valeur={[t.next_activity.name, t.next_activity.day ? dueDateDay(t.next_activity.day) : null].filter(Boolean).join(" · ")}
            />
          )}
          {t.marketplace_new !== null && (
            <SpaceItem to="/marketplace" libelle="Marketplace" valeur={`${t.marketplace_new} ${plural(t.marketplace_new, "nouvelle annonce", "nouvelles annonces")}`} />
          )}
          {t.herbarium && (
            <SpaceItem
              to="/member/herbarium"
              libelle="Mon herbier"
              valeur={`${t.herbarium.lived} ${plural(t.herbarium.lived, "activité vécue", "activités vécues")}`}
            />
          )}
        </div>
      )}
      {hasCards && (
        <div className="grid items-stretch gap-5 md:grid-cols-2">
          {t.semos && <SemosCard semos={t.semos} />}
          {notebooks.length > 0 && <NotebooksCard notebooks={notebooks} />}
        </div>
      )}
    </div>
  );
}

// ── Pied de page ────────────────────────────────────────────────────────────
// « Écris-nous » opens the direct conversation with the feedback recipient,
// the v1 « Feedback » launcher's channel.
function FeedbackFooter({ feedback }: { feedback: NonNullable<Home["feedback"]> }) {
  const { inProgress, error, ouvrir: open } = useConversationDirect(feedback.hub_id);
  return (
    <footer className="text-secondaire text-encre-douce">
      <p className="m-0">
        Une idée pour améliorer My Semisto ?{" "}
        <DirectWriteButton inProgress={inProgress} onClick={() => open([feedback.user_id], "Tu ne peux pas écrire d'ici.")}>
          Écris-nous.
        </DirectWriteButton>
      </p>
      {error && (
        <p role="alert" className="m-0 font-bold text-alerte">
          {error}
        </p>
      )}
    </footer>
  );
}
