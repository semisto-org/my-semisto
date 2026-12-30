import { useEffect, useState, type ReactNode } from "react";
import { Link, useNavigate } from "react-router";
import { ApiError } from "../api/client";
import { useHome, type Home, type HomeEvent, type HomeHubAdmins, type HomeNewcomer, type HomeTask } from "../api/home";
import { estSessionMembreSeule, useMe } from "../api/me";
import { useOuvrirDirect } from "../api/messagerie";
import { useMesProjets } from "../api/myProjects";
import { useNow } from "../app/MyBar";
import { clock, eventEnd, isOngoing, startsSoon } from "../app/myBar/time";
import { echeance, ecartEnJours, heure, ilYa, jourCourt, jourDe, jourEcheance } from "../lib/dates";
import { ouvrirMention, ouvrirRecording } from "../lib/v1";
import { Avatar } from "../ui/Avatar";
import { classesBouton, FOCUS } from "../ui/Button";
import { Card, HighlightCard, StatTile } from "../ui/Card";
import { Chip } from "../ui/Chip";
import { Icon } from "../ui/Icon";
import { Breadcrumb, TextLink } from "../ui/Navigation";
import { Skeleton } from "../ui/Retours";
import { useEcranLarge } from "../lib/ecranLarge";
import { BlocsCoordination } from "./accueil/BlocsCoordination";
import { BlocsRole } from "./accueil/BlocsRole";
import { CalendrierDeLaSemaine } from "./accueil/CalendrierDeLaSemaine";
import { InvitationAnnuaire } from "./membre/InvitationAnnuaire";
import { MissionsFooter, NotebooksCard, SemosCard } from "./membre/espaceCards";
import { lienMessagerie } from "./messagerie/Fil";
import { FeteDArrivee, TITRE_ACCUEIL } from "./bienvenue/Bienvenue";
import { PersonnesActives } from "./projet/BandeauxAccueil";

// L'accueil unique sur `/` pour équipe et portail. Blocs adaptés via des nil
// (agir / semaine absents au portail). Plus de page « Espace membre »
// ni de page par hub : la vie de chaque hub se lit ici ; les admins en pied.
//
// Multi-hubs : pas de hub courant. Tout est fusionné ; quand la personne a
// plusieurs hubs, chaque ligne porte le nom du sien.

// The eyebrow of the mockup: green, 900, uppercase. Vert-action on a white card,
// vert-action-fort on the canvas, where #3d7d42 falls under 4.5:1 (DESIGN.md, Do).
const surtitre = "m-0 mb-2.5 text-secondaire font-black uppercase tracking-widest";
const surtitreCarte = `${surtitre} text-vert-action`;
const surtitreCanevas = `${surtitre} text-vert-action-fort`;
const titreSection = "m-0 mb-4 text-h2 font-black leading-tight text-encre";
const ligneNue = `flex min-h-11 items-center gap-3.5 py-3 text-encre no-underline ${FOCUS}`;
const ligneBase = `${ligneNue} border-t border-encre/10 first:border-t-0`;
const ligne = `${ligneBase} hover:bg-canevas`;
const discret = "m-0 text-courant text-texte-discret";
const lienFort = "mt-2.5 inline-flex min-h-11 items-center text-corps";
// « Rejoindre » a video call: the vert-action gesture (DESIGN.md, « Secondary »), 44 px on a phone.
const rejoindre = `${classesBouton("create")} max-md:h-11 no-underline`;

// La fête d'arrivée passe avant le chargement : elle ne dépend d'aucune donnée.
export function Accueil() {
  const me = useMe();
  if (me.isPending) return <Skeleton lignes={5} label="Chargement de ton accueil…" />;
  return (
    <>
      <FeteDArrivee />
      <AccueilCorps />
    </>
  );
}

function AccueilCorps() {
  const me = useMe();
  const home = useHome();
  const portail = estSessionMembreSeule(me.data);
  // Active people (last 24 h) still come from GET /my/projects `accueil.actifs`,
  // same field the Projets page used; shown here so `/` carries hub pulse.
  // Portal has no team projects API: skip the query.
  const mesProjets = useMesProjets("miens", { enabled: !portail });
  const now = useNow();
  const ecranLarge = useEcranLarge();

  useEffect(() => {
    if (home.data?.vers_designs) window.location.replace("/my/designs");
  }, [home.data?.vers_designs]);

  if (home.data?.vers_designs) return null;

  if (home.isPending) return <Skeleton lignes={5} label="Chargement de ton accueil…" />;
  if (home.isError)
    return (
      <div role="alert" className="flex flex-wrap items-center gap-3">
        <p className="m-0">Impossible de charger ton accueil.</p>
        <button type="button" onClick={() => void home.refetch()} className={classesBouton("primary")}>
          Réessayer
        </button>
      </div>
    );

  const h = home.data!;
  const prenom = me.data ? me.data.first_name || me.data.name : null;
  const nomDuHub = hubNamer(h);
  const personnesActives = portail ? [] : (mesProjets.data?.accueil.actifs ?? []);
  // Numbered eyebrows: only the phone week list still carries one (« 1 · Ta semaine »).
  // Agir stays on the page without a heading; « La vie du hub » keeps its h2 but no
  // numbered surtitre; Mes Semos / Carnets are sibling cards without a numbered
  // wrapper; the week grid's eyebrow has no index. From md up, the week is the
  // hourly grid of the whole collective, always shown; on a phone, the list of my week.
  // The hub week grid reads /agenda, a team API: not for a portal session.
  const grille = ecranLarge && !portail;
  const ongoing = (h.semaine ?? []).find((e) => isOngoing(e, now)) ?? null;
  const admins = h.hub?.admins ?? null;

  return (
    <div className="flex max-w-page flex-col gap-10 pb-10">
      <header>
        <Breadcrumb items={[{ libelle: "Accueil" }]} />
        <div className="flex flex-wrap items-start justify-between gap-x-4 gap-y-2">
          <div className="min-w-0">
            <h1 id={TITRE_ACCUEIL} tabIndex={-1} className="m-0 text-h1-mobile font-black leading-tight tracking-tight text-encre focus:outline-none md:text-h1">
              {prenom ? `Bonjour ${prenom}` : "Bonjour"}
            </h1>
          </div>
          {/* Quiet hub pulse: top-right of Accueil, beside the greeting. */}
          <PersonnesActives actifs={personnesActives} nomDuHub={nomDuHub} />
        </div>
      </header>

      <InvitationAnnuaire ouverte={h.invitation_annuaire === true} />

      {grille && (
        <CalendrierDeLaSemaine
          aujourdhui={h.date}
          surtitre={
            <Surtitre id="t-semaine" onCard>
              Cette semaine chez Semisto
            </Surtitre>
          }
        />
      )}

      {ongoing && <NowCard event={ongoing} />}

      {/* « Agir » (tasks, mentions, messages) is team work: the portal has none. */}
      {!portail && <Agir home={h} nomDuHub={nomDuHub} />}

      <BlocsRole />

      <BlocsCoordination />

      {!grille && h.semaine && <Semaine home={h} nomDuHub={nomDuHub} rang={1} now={now} />}

      {h.hub && <VieDuHub home={h} nomDuHub={nomDuHub} />}
      {(h.toi || me.data?.espace_membre === true) && (
        <div className="flex flex-col gap-5">
          {h.toi && <Toi home={h} />}
          {me.data?.espace_membre === true && <MissionsFooter />}
        </div>
      )}
      {h.feedback && <FeedbackFooter feedback={h.feedback} />}
      {admins && admins.length > 0 && (
        <footer className="flex flex-col gap-5 border-t border-encre/10 pt-5">
          {admins.map((row) => (
            <HubAdminsRow key={row.hub_id} hub={row} nomDuHub={nomDuHub} ecrire={!portail} />
          ))}
        </footer>
      )}
    </div>
  );
}

// Le nom du hub d'une ligne, seulement quand la personne en a plusieurs.
function hubNamer(h: Home) {
  const noms = new Map(h.hubs.map((hub) => [hub.id, hub.name]));
  return (hubId: number | null | undefined) => (h.hubs.length > 1 && hubId ? (noms.get(hubId) ?? null) : null);
}

type NomDuHub = ReturnType<typeof hubNamer>;

function HubPill({ nom }: { nom: string | null }) {
  if (!nom) return null;
  return (
    <>
      {" "}
      <Chip className="ml-1 py-0">{nom}</Chip>
    </>
  );
}

function Surtitre({ rang, onCard, id, children }: { rang?: number; onCard: boolean; id?: string; children: ReactNode }) {
  return (
    <p id={id} className={onCard ? surtitreCarte : surtitreCanevas}>
      {/* The number is visual pacing only: screen readers navigate by headings. */}
      {rang != null && <span aria-hidden="true">{rang} · </span>}
      {children}
    </p>
  );
}

// A section that is itself a white card (its eyebrow keeps the lighter green).
function CardSection({ id, rang, eyebrow, titre, children }: { id: string; rang: number; eyebrow: string; titre: string; children: ReactNode }) {
  return (
    <Card aria-labelledby={id}>
      <Surtitre rang={rang} onCard>
        {eyebrow}
      </Surtitre>
      <h2 id={id} className={titreSection}>
        {titre}
      </h2>
      {children}
    </Card>
  );
}

// A key figure: the pastel `StatTile` as a link.
function Tuile({ to, href, nombre, libelle, detail, rang }: { to?: string; href?: string; nombre: number; libelle: string; detail?: string | null; rang: 1 | 2 | 3 }) {
  const tuile = (
    <StatTile
      rang={rang}
      valeur={nombre}
      legende={
        <>
          <span className="block font-bold text-encre">{libelle}</span>
          {detail && <span className="block">{detail}</span>}
        </>
      }
    />
  );
  const props = { "aria-label": [nombre, libelle, detail].filter(Boolean).join(" "), className: `block min-w-0 rounded-carte no-underline hover:shadow-carte-douce ${FOCUS}` };
  return to ? (
    <Link to={to} {...props}>
      {tuile}
    </Link>
  ) : (
    <a href={href} {...props}>
      {tuile}
    </a>
  );
}

const pluriel = (n: number, un: string, plusieurs: string) => (n > 1 ? plusieurs : un);

// ── Maintenant (téléphone) ──────────────────────────────────────────────────
// The Mobile mockup opens on the event under way, with « Rejoindre ». On a
// desktop, My Bar already carries it.
function NowCard({ event }: { event: HomeEvent }) {
  return (
    <section aria-label="Maintenant" className="md:hidden">
      <HighlightCard surtitre={`Maintenant · jusqu'à ${clock(eventEnd(event).toISOString())}`} valeur={<span className="text-h2">{event.title}</span>}>
        {event.video_url && (
          <a href={event.video_url} target="_blank" rel="noreferrer noopener" aria-label={`Rejoindre la visio « ${event.title} »`} className={`${rejoindre} mt-3`}>
            <Icon name="visio" size={16} />
            Rejoindre
          </a>
        )}
      </HighlightCard>
    </section>
  );
}

// ── Agir ────────────────────────────────────────────────────────────────────
// No visible heading: the tiles and the task list name themselves. The region
// keeps the name screen readers used to reach through the old h2.
function Agir({ home, nomDuHub }: { home: Home; nomDuHub: NomDuHub }) {
  const a = home.agir;
  if (!a) {
    return (
      <section aria-label="Ce qui t'attend">
        <Card>
          <p className="m-0 text-texte-discret">Rien d'urgent. Profite de ta journée.</p>
        </Card>
      </section>
    );
  }

  const premiereMention = a.mentions[0];
  let tuileMentions: ReactNode = null;
  if (a.mentions_non_lues > 0) {
    const detailMention = premiereMention?.title ? `dans ${premiereMention.title}` : null;
    if (a.mentions_non_lues === 1 && premiereMention) {
      tuileMentions = <Tuile href={ouvrirMention(premiereMention.id)} rang={3} nombre={1} libelle="mention" detail={detailMention} />;
    } else {
      tuileMentions = <Tuile to="/notifications" rang={3} nombre={a.mentions_non_lues} libelle="mentions" detail={detailMention} />;
    }
  }
  const stats =
    a.messages_non_lus > 0 || a.taches_pour_aujourdhui > 0 || a.mentions_non_lues > 0 ? (
      <div className="mb-4 grid grid-cols-[repeat(auto-fit,minmax(0,1fr))] gap-2.5 sm:gap-5">
        {a.messages_non_lus > 0 && (
          <Tuile
            to="/messaging"
            rang={1}
            nombre={a.messages_non_lus}
            libelle={pluriel(a.messages_non_lus, "message non lu", "messages non lus")}
            detail={a.messages_directs > 0 ? `dont ${a.messages_directs} ${pluriel(a.messages_directs, "message direct", "messages directs")}` : null}
          />
        )}
        {a.taches_pour_aujourdhui > 0 && (
          <Tuile
            to="/my/tasks"
            rang={2}
            nombre={a.taches_pour_aujourdhui}
            libelle={pluriel(a.taches_pour_aujourdhui, "tâche pour aujourd'hui", "tâches pour aujourd'hui")}
            detail={a.taches_en_retard > 0 ? `${a.taches_en_retard} en retard` : null}
          />
        )}
        {tuileMentions}
      </div>
    ) : null;
  return (
    <section aria-label="Ce qui t'attend">
      {stats}

      <Card className="py-2">
        {a.taches_du_jour.length === 0 && a.mentions.length === 0 && <p className="m-0 py-3 text-texte-discret">Rien d'urgent.</p>}
        {a.taches_du_jour.map((t) => (
          <LigneTache key={t.id} tache={t} aujourdhui={home.date} hub={nomDuHub(t.hub_id)} />
        ))}
        {a.mentions.map((m) => {
          const contenu = (
            <>
              <Avatar name={m.actor ?? "?"} />
              <div className="min-w-0 flex-1">
                <p className="m-0 font-bold">
                  {m.actor ?? "Quelqu'un"} t'a mentionné·e
                  <HubPill nom={nomDuHub(m.hub_id)} />
                </p>
                {m.title && <p className={`${discret} truncate`}>{m.title}</p>}
              </div>
              <span className={discret}>{ilYa(m.created_at)}</span>
            </>
          );
          return m.recording_id || m.mail_conversation_id || m.mail_review_id ? (
            <a key={`m${m.id}`} href={ouvrirMention(m.id)} className={ligne}>
              {contenu}
            </a>
          ) : (
            <div key={`m${m.id}`} className={ligneBase}>
              {contenu}
            </div>
          );
        })}
        <p className={`${discret} flex flex-wrap items-center gap-x-1 border-t border-encre/10`}>
          {a.autres_taches > 0 ? `Et ${a.autres_taches} ${pluriel(a.autres_taches, "autre tâche ouverte", "autres tâches ouvertes")} · ` : ""}
          <TextLink to="/my/tasks" className="inline-flex min-h-11 items-center">
            Mes tâches
          </TextLink>
        </p>
      </Card>
    </section>
  );
}

function LigneTache({ tache, aujourdhui, hub }: { tache: HomeTask; aujourdhui: string; hub: string | null }) {
  const enRetard = tache.due_on !== null && ecartEnJours(tache.due_on, aujourdhui) < 0;
  const etiquette = tache.due_on ? echeance(tache.due_on, aujourdhui) : "À suivre";
  return (
    <a href={ouvrirRecording(tache.id)} className={ligne}>
      <span aria-hidden="true" className="h-5 w-5 flex-none rounded-md border-2 border-filet-champ" />
      <div className="min-w-0 flex-1">
        <p className="m-0 font-bold">
          {tache.title}
          <HubPill nom={hub} />
        </p>
        {tache.project && <p className={`${discret} truncate`}>{tache.project}</p>}
      </div>
      <Chip tone={enRetard ? "danger" : "success"} className="flex-none">
        {enRetard && <span className="sr-only">En retard : </span>}
        {etiquette}
      </Chip>
    </a>
  );
}

// ── 2. Ta semaine ───────────────────────────────────────────────────────────
// « Visio · 45 min » for a video call, else the place (or the project), then
// « tu es inscrit·e » when registered through the event's form.
function eventDetail(e: HomeEvent): string | null {
  const ou = e.video_url ? ["Visio", e.duration_minutes ? `${e.duration_minutes} min` : null].filter(Boolean).join(" · ") : e.location || e.project;
  return [ou, e.registered ? "tu es inscrit·e" : null].filter(Boolean).join(" · ") || null;
}

function Semaine({ home, nomDuHub, rang, now }: { home: Home; nomDuHub: NomDuHub; rang: number; now: Date }) {
  return (
    <CardSection id="t-semaine" rang={rang} eyebrow="Ta semaine" titre="Agenda">
      <ul className="m-0 list-none p-0">
        {(home.semaine ?? []).map((e) => {
          const detail = eventDetail(e);
          // « Rejoindre » from an hour before the start until the end, today only (the My Bar's rule).
          const joinable = e.video_url && !e.cancelled && !e.all_day && jourDe(e.starts_at) === home.date && startsSoon(e, now);
          return (
            <li key={e.id} className="flex items-center gap-3 border-t border-encre/10 first:border-t-0">
              <a href={ouvrirRecording(e.id)} className={`${ligneNue} min-w-0 flex-1 hover:bg-canevas`}>
                <span className="w-16 flex-none text-courant font-black text-encre-douce">
                  {jourCourt(e.starts_at, home.date)}
                  <br />
                  {e.all_day ? "Journée" : heure(e.starts_at)}
                </span>
                <span className="min-w-0 flex-1">
                  <span className={`block text-h3-carte font-bold ${e.cancelled ? "text-texte-discret line-through" : ""}`}>
                    {e.cancelled ? `Annulé : ${e.title}` : e.title}
                    <HubPill nom={nomDuHub(e.hub_id)} />
                  </span>
                  {detail && <span className={`${discret} block truncate`}>{detail}</span>}
                </span>
              </a>
              {joinable && (
                <a href={e.video_url!} target="_blank" rel="noreferrer noopener" aria-label={`Rejoindre la visio « ${e.title} »`} className={`${rejoindre} flex-none`}>
                  <Icon name="visio" size={14} />
                  Rejoindre
                </a>
              )}
            </li>
          );
        })}
      </ul>
      <TextLink to="/agenda" className={lienFort}>
        Tout l'agenda
      </TextLink>
    </CardSection>
  );
}

// ── 4. La vie du hub ────────────────────────────────────────────────────────
function VieDuHub({ home, nomDuHub }: { home: Home; nomDuHub: NomDuHub }) {
  const v = home.hub;
  if (!v) return null;
  const { news, welcome, thanks } = v;
  // Admins live in the page footer; skip an empty « La vie du hub ».
  if (!news && !welcome && !thanks) return null;
  const hasSide = welcome || thanks;
  return (
    <section aria-labelledby="t-hub">
      <h2 id="t-hub" className={titreSection}>
        La vie du hub
      </h2>
      <div className={`grid items-start gap-5 ${news && hasSide ? "lg:grid-cols-[minmax(0,3fr)_minmax(0,2fr)]" : ""}`}>
        {news && (
          <Card as="article" aria-labelledby="t-hub-nouvelle">
            <h3 id="t-hub-nouvelle" className="m-0 text-2xl font-black leading-tight tracking-tight text-encre-douce">
              {news.titre}
              <HubPill nom={nomDuHub(news.hub_id)} />
            </h3>
            <p className={`${discret} mt-2`}>
              {news.auteur ? `Par ${news.auteur} · ` : ""}
              {ilYa(news.publie_le)}
            </p>
            <TextLink to={`/news/${news.recording_id}`} aria-label={`Lire la suite : ${news.titre}`} className={lienFort}>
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
                {thanks.from && <p className={`${discret} mt-1.5`}>De {thanks.from}</p>}
                <TextLink to={`/member/missions/${thanks.mission_id}`} className={lienFort}>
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

const ECHEC_CONVERSATION = "La conversation n'a pas pu s'ouvrir. Réessaie dans un instant.";
const lienDirect = "inline-flex min-h-11 items-center font-bold text-prune underline underline-offset-2 hover:text-encre";

function useConversationDirecte(hubId: number) {
  const navigate = useNavigate();
  const openDirect = useOuvrirDirect(hubId);
  const [error, setError] = useState<string | null>(null);

  function ouvrir(personnes: number[], interdit: string) {
    if (openDirect.isPending) return;
    setError(null);
    openDirect.mutate(
      { personnes },
      {
        onSuccess: (c) => navigate(lienMessagerie("direct", c.id, hubId), { state: { focusTitre: true } }),
        onError: (e) => setError(e instanceof ApiError && e.status === 403 ? interdit : ECHEC_CONVERSATION),
      },
    );
  }

  return { enCours: openDirect.isPending, error, ouvrir };
}

function BoutonEcrireDirect({ enCours, onClick, children }: { enCours: boolean; onClick: () => void; children: ReactNode }) {
  return (
    <button type="button" onClick={onClick} aria-disabled={enCours || undefined} className={`${lienDirect} ${FOCUS}`}>
      {enCours ? "Ouverture…" : children}
    </button>
  );
}

function HubAdminsRow({ hub, nomDuHub, ecrire }: { hub: HomeHubAdmins; nomDuHub: NomDuHub; ecrire: boolean }) {
  const { enCours, error, ouvrir } = useConversationDirecte(hub.hub_id);
  const others = hub.people.filter((a) => !a.me);
  return (
    <section aria-labelledby={`t-hub-admins-${hub.hub_id}`} className="flex min-w-0 flex-wrap items-center gap-x-4 gap-y-2" data-testid={`accueil-hub-admins-${hub.hub_id}`}>
      <h3 id={`t-hub-admins-${hub.hub_id}`} className="m-0 text-secondaire font-bold text-encre-douce">
        Admins{nomDuHub(hub.hub_id) ? ` · ${hub.name}` : " du hub"}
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
      {ecrire && others.length > 0 && (
        <p className="m-0 text-secondaire text-encre-douce md:ml-auto">
          Une question sur le hub ?{" "}
          <BoutonEcrireDirect enCours={enCours} onClick={() => ouvrir(others.map((a) => a.id), "Tu ne peux pas leur écrire depuis ce hub.")}>
            Écris-leur dans la Messagerie.
          </BoutonEcrireDirect>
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
function SpaceItem({ to, libelle, valeur }: { to: string; libelle: string; valeur: string }) {
  return (
    <Link to={to} className={`flex min-h-11 flex-col justify-center rounded-lg text-encre no-underline hover:bg-canevas ${FOCUS}`}>
      <span className={discret}>{libelle}</span>
      <span className="text-h3-carte font-bold">{valeur}</span>
    </Link>
  );
}

function Toi({ home }: { home: Home }) {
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
              valeur={[t.next_activity.name, t.next_activity.day ? jourEcheance(t.next_activity.day) : null].filter(Boolean).join(" · ")}
            />
          )}
          {t.marketplace_new !== null && (
            <SpaceItem to="/marketplace" libelle="Marketplace" valeur={`${t.marketplace_new} ${pluriel(t.marketplace_new, "nouvelle annonce", "nouvelles annonces")}`} />
          )}
          {t.herbarium && (
            <SpaceItem
              to="/member/herbarium"
              libelle="Mon herbier"
              valeur={`${t.herbarium.lived} ${pluriel(t.herbarium.lived, "activité vécue", "activités vécues")}`}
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
  const { enCours, error, ouvrir } = useConversationDirecte(feedback.hub_id);
  return (
    <footer className="text-secondaire text-encre-douce">
      <p className="m-0">
        Une idée pour améliorer My Semisto ?{" "}
        <BoutonEcrireDirect enCours={enCours} onClick={() => ouvrir([feedback.user_id], "Tu ne peux pas écrire d'ici.")}>
          Écris-nous.
        </BoutonEcrireDirect>
      </p>
      {error && (
        <p role="alert" className="m-0 font-bold text-alerte">
          {error}
        </p>
      )}
    </footer>
  );
}
