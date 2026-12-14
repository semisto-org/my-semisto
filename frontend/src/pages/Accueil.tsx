import { useState, type ReactNode } from "react";
import { Link, useNavigate } from "react-router";
import { ApiError } from "../api/client";
import { useHome, type Home, type HomeEvent, type HomeProjectMove, type HomeTask } from "../api/home";
import { useMe } from "../api/me";
import { useOuvrirDirect } from "../api/messagerie";
import { useNow } from "../app/MyBar";
import { clock, eventEnd, isOngoing, startsSoon } from "../app/myBar/time";
import { dateLongue, echeance, ecartEnJours, heure, ilYa, jourCourt, jourDe, jourEcheance, semos } from "../lib/dates";
import { ouvrirMention, ouvrirRecording } from "../lib/v1";
import { Avatar, AvatarStack, couleurDe } from "../ui/Avatar";
import { classesBouton, FOCUS } from "../ui/Button";
import { Card, HighlightCard, StatTile } from "../ui/Card";
import { Chip } from "../ui/Chip";
import { Icon } from "../ui/Icon";
import { TextLink } from "../ui/Navigation";
import { Skeleton } from "../ui/Retours";
import { useEcranLarge } from "../lib/ecranLarge";
import { BlocsCoordination } from "./accueil/BlocsCoordination";
import { CalendrierDeLaSemaine } from "./accueil/CalendrierDeLaSemaine";
import { lienMessagerie } from "./messagerie/Fil";
import { FeteDArrivee, TITRE_ACCUEIL } from "./bienvenue/Bienvenue";

// L'accueil unique de My Semisto (décision 2026-11-30) : une page pour tout le
// monde, qui s'adapte à ce que la personne fait. Cinq blocs, « agir,
// s'informer, soi » : un bloc sans contenu n'est pas affiché. Maquette de
// référence : le profil « bénévole actif » du canevas v2 (#378).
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

// La fête d'arrivée (fin de la visite d'accueil) passe avant le chargement : elle
// ne dépend d'aucune donnée.
export function Accueil() {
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
  const now = useNow();
  const ecranLarge = useEcranLarge();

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

  const h = home.data;
  const prenom = me.data ? me.data.first_name || me.data.name : null;
  const nomDuHub = hubNamer(h);
  // Sections are numbered as in the mockup (« 1 · Agir »), counting only those shown.
  // From md up, the week is the hourly grid of the whole collective, always shown; on a phone, the list of my week.
  const grille = ecranLarge;
  const shown = ["agir", (grille || h.semaine) && "semaine", h.projets && "projets", h.hub && "hub", h.toi && "toi"].filter(Boolean);
  const rang = (section: string) => shown.indexOf(section) + 1;
  const ongoing = (h.semaine ?? []).find((e) => isOngoing(e, now)) ?? null;

  return (
    <div className="flex max-w-page flex-col gap-10 pb-10">
      <header>
        <h1 id={TITRE_ACCUEIL} tabIndex={-1} className="m-0 text-h1-mobile font-black leading-tight tracking-tight text-encre focus:outline-none md:text-h1">
          {prenom ? `Bonjour ${prenom}` : "Bonjour"}
        </h1>
        <p className="m-0 mt-1.5 text-corps text-encre-douce">{dateLongue(h.date)}</p>
      </header>

      {ongoing && <NowCard event={ongoing} />}

      <Agir home={h} nomDuHub={nomDuHub} rang={rang("agir")} />

      {grille && (
        <CalendrierDeLaSemaine
          aujourdhui={h.date}
          surtitre={
            <Surtitre rang={rang("semaine")} onCard>
              Cette semaine chez Semisto
            </Surtitre>
          }
        />
      )}

      <BlocsCoordination />

      {((!grille && h.semaine) || h.projets) && (
        <div className={`grid items-start gap-5 ${!grille && h.semaine && h.projets ? "lg:grid-cols-2" : ""}`}>
          {!grille && h.semaine && <Semaine home={h} nomDuHub={nomDuHub} rang={rang("semaine")} now={now} />}
          {h.projets && <Projets home={h} nomDuHub={nomDuHub} rang={rang("projets")} />}
        </div>
      )}

      {h.hub && <VieDuHub home={h} nomDuHub={nomDuHub} rang={rang("hub")} />}
      {h.toi && <Toi home={h} rang={rang("toi")} />}
      {h.feedback && <FeedbackFooter feedback={h.feedback} />}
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

function Surtitre({ rang, onCard, children }: { rang: number; onCard: boolean; children: ReactNode }) {
  return (
    <p className={onCard ? surtitreCarte : surtitreCanevas}>
      {/* The number is visual pacing only: screen readers navigate by headings. */}
      <span aria-hidden="true">{rang} · </span>
      {children}
    </p>
  );
}

// A section of the page background (eyebrow on the canvas).
function Section({ id, rang, eyebrow, titre, children }: { id: string; rang: number; eyebrow: string; titre: string; children: ReactNode }) {
  return (
    <section aria-labelledby={id}>
      <Surtitre rang={rang} onCard={false}>
        {eyebrow}
      </Surtitre>
      <h2 id={id} className={titreSection}>
        {titre}
      </h2>
      {children}
    </section>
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

// ── 1. Agir ─────────────────────────────────────────────────────────────────
function Agir({ home, nomDuHub, rang }: { home: Home; nomDuHub: NomDuHub; rang: number }) {
  const a = home.agir;
  if (!a) {
    return (
      <Section id="t-agir" rang={rang} eyebrow="Agir" titre="Ce qui t'attend">
        <Card>
          <p className="m-0 text-texte-discret">Rien d'urgent. Profite de ta journée.</p>
        </Card>
      </Section>
    );
  }

  const premiereMention = a.mentions[0];
  return (
    <Section id="t-agir" rang={rang} eyebrow="Agir" titre="Ce qui t'attend">
      {(a.messages_non_lus > 0 || a.taches_pour_aujourdhui > 0 || a.mentions_non_lues > 0) && (
        <div className="mb-4 grid grid-cols-[repeat(auto-fit,minmax(0,1fr))] gap-2.5 sm:gap-5">
          {a.messages_non_lus > 0 && (
            <Tuile
              to="/messagerie"
              rang={1}
              nombre={a.messages_non_lus}
              libelle={pluriel(a.messages_non_lus, "message non lu", "messages non lus")}
              detail={a.messages_directs > 0 ? `dont ${a.messages_directs} ${pluriel(a.messages_directs, "message direct", "messages directs")}` : null}
            />
          )}
          {a.taches_pour_aujourdhui > 0 && (
            <Tuile
              to="/taches"
              rang={2}
              nombre={a.taches_pour_aujourdhui}
              libelle={pluriel(a.taches_pour_aujourdhui, "tâche pour aujourd'hui", "tâches pour aujourd'hui")}
              detail={a.taches_en_retard > 0 ? `${a.taches_en_retard} en retard` : null}
            />
          )}
          {a.mentions_non_lues > 0 &&
            (a.mentions_non_lues === 1 && premiereMention ? (
              <Tuile href={ouvrirMention(premiereMention.id)} rang={3} nombre={1} libelle="mention" detail={premiereMention.title ? `dans ${premiereMention.title}` : null} />
            ) : (
              <Tuile to="/notifications" rang={3} nombre={a.mentions_non_lues} libelle="mentions" detail={premiereMention?.title ? `dans ${premiereMention.title}` : null} />
            ))}
        </div>
      )}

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
          return m.recording_id ? (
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
          <TextLink to="/taches" className="inline-flex min-h-11 items-center">
            Mes tâches
          </TextLink>
        </p>
      </Card>
    </Section>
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

// ── 3. Tes projets ──────────────────────────────────────────────────────────
function describeMove(m: HomeProjectMove): string {
  switch (m.kind) {
    case "messages":
      return `${m.count} ${pluriel(m.count, "nouveau message", "nouveaux messages")}`;
    case "todos":
      return `${m.count} ${pluriel(m.count, "nouvelle tâche ouverte", "nouvelles tâches ouvertes")}`;
    case "documents":
      return `${m.count} ${pluriel(m.count, "document modifié", "documents modifiés")}${m.by ? ` par ${m.by}` : ""}`;
  }
}

function Projets({ home, nomDuHub, rang }: { home: Home; nomDuHub: NomDuHub; rang: number }) {
  const p = home.projets;
  if (!p) return null;
  return (
    <CardSection id="t-projets" rang={rang} eyebrow="Tes projets" titre="Ce qui a bougé">
      {p.a_bouge.length === 0 && <p className={discret}>Rien de neuf cette semaine dans tes projets.</p>}
      {p.a_bouge.map((projet) => (
        <Link key={projet.id} to={`/projets/${projet.id}`} className={ligne}>
          <span aria-hidden="true" style={{ background: couleurDe(projet.name) }} className="inline-flex h-9 w-9 flex-none items-center justify-center rounded-lg text-secondaire font-black text-white">
            {Array.from(projet.name).slice(0, 2).join("").toUpperCase()}
          </span>
          <span className="min-w-0 flex-1">
            <span className="block text-h3-carte font-bold">
              {projet.name}
              <HubPill nom={nomDuHub(projet.hub_id)} />
            </span>
            {projet.detail.length > 0 ? (
              <span className={`${discret} block`}>{projet.detail.map(describeMove).join(" · ")}</span>
            ) : (
              projet.dernier && <span className={`${discret} block`}>A bougé {ilYa(projet.dernier)}</span>
            )}
          </span>
        </Link>
      ))}
      <TextLink to="/projets" className={lienFort}>
        Tous mes projets
      </TextLink>
    </CardSection>
  );
}

// ── 4. S'informer ───────────────────────────────────────────────────────────
// « Ondine », « Ondine et Basile », « Ondine, Basile et Capucine ».
const listNames = (noms: string[]) => (noms.length < 2 ? (noms[0] ?? "") : `${noms.slice(0, -1).join(", ")} et ${noms[noms.length - 1]}`);

function VieDuHub({ home, nomDuHub, rang }: { home: Home; nomDuHub: NomDuHub; rang: number }) {
  const v = home.hub;
  if (!v) return null;
  const { news, welcome, thanks, playbook } = v;
  const hasSide = welcome || thanks || playbook;
  return (
    <Section id="t-hub" rang={rang} eyebrow="S'informer" titre="La vie du hub">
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
          <div className={news ? "flex flex-col gap-5" : "grid items-start gap-5 lg:grid-cols-3"}>
            {welcome && (
              <Card titre="Bienvenue à" niveau={3}>
                <div className="flex items-center gap-3">
                  <AvatarStack names={welcome.map((w) => w.name)} />
                  <p className="m-0 text-courant text-encre">
                    {listNames(welcome.map((w) => w.first_name))} {welcome.length > 1 ? "ont rejoint" : "a rejoint"} le hub
                  </p>
                </div>
              </Card>
            )}
            {thanks && (
              <Card titre="Un merci pour toi" niveau={3}>
                <blockquote className="m-0 text-corps text-encre">« {thanks.note} »</blockquote>
                {thanks.from && <p className={`${discret} mt-1.5`}>De {thanks.from}</p>}
                <TextLink to={`/member/missions/${thanks.mission_id}`} className={lienFort}>
                  Voir la mission
                </TextLink>
              </Card>
            )}
            {playbook && (
              <Card titre="Playbook · à lire" niveau={3}>
                <p className="m-0 text-courant text-encre">
                  « {playbook.title} »
                  <HubPill nom={nomDuHub(playbook.hub_id)} />
                </p>
                <a href={ouvrirRecording(playbook.recording_id)} aria-label={`Lire la page : ${playbook.title}`} className={`${lienFort} font-bold text-prune underline underline-offset-2 hover:text-encre ${FOCUS}`}>
                  Lire la page
                </a>
              </Card>
            )}
          </div>
        )}
      </div>
    </Section>
  );
}

// ── 5. Toi chez Semisto ─────────────────────────────────────────────────────
function SpaceItem({ to, libelle, valeur }: { to: string; libelle: string; valeur: string }) {
  return (
    <Link to={to} className={`flex min-h-11 flex-col justify-center rounded-lg text-encre no-underline hover:bg-canevas ${FOCUS}`}>
      <span className={discret}>{libelle}</span>
      <span className="text-h3-carte font-bold">{valeur}</span>
    </Link>
  );
}

function Toi({ home, rang }: { home: Home; rang: number }) {
  const t = home.toi;
  if (!t) return null;
  return (
    <Card aria-labelledby="t-toi">
      <Surtitre rang={rang} onCard>
        Toi chez Semisto
      </Surtitre>
      <div className="flex flex-wrap items-center gap-7">
        <h2 id="t-toi" className="m-0 flex-[1_1_200px] text-h2 font-black text-encre">
          Ton espace
        </h2>
        {t.next_activity && (
          <SpaceItem
            to={`/member/activities/${t.next_activity.id}`}
            libelle="Prochaine activité"
            valeur={[t.next_activity.name, t.next_activity.day ? jourEcheance(t.next_activity.day) : null].filter(Boolean).join(" · ")}
          />
        )}
        {t.semos_cents !== null && <SpaceItem to="/semos" libelle="Mes Semos" valeur={`${semos(t.semos_cents)} Semos`} />}
        {t.marketplace_new !== null && (
          <SpaceItem to="/marketplace" libelle="Marketplace" valeur={`${t.marketplace_new} ${pluriel(t.marketplace_new, "nouvelle annonce", "nouvelles annonces")}`} />
        )}
      </div>
    </Card>
  );
}

// ── Pied de page ────────────────────────────────────────────────────────────
// « Écris-nous » opens the direct conversation with the feedback recipient,
// the v1 « Feedback » launcher's channel.
function FeedbackFooter({ feedback }: { feedback: NonNullable<Home["feedback"]> }) {
  const navigate = useNavigate();
  const openDirect = useOuvrirDirect(feedback.hub_id);
  const [error, setError] = useState<string | null>(null);
  const write = () => {
    if (openDirect.isPending) return;
    setError(null);
    openDirect.mutate(
      { personnes: [feedback.user_id] },
      {
        onSuccess: (c) => navigate(lienMessagerie("direct", c.id, feedback.hub_id), { state: { focusTitre: true } }),
        onError: (e) => setError(e instanceof ApiError && e.status === 403 ? "Tu ne peux pas écrire d'ici." : "La conversation n'a pas pu s'ouvrir. Réessaie dans un instant."),
      },
    );
  };
  return (
    <footer className="text-secondaire text-encre-douce">
      <p className="m-0">
        Une idée pour améliorer My Semisto ?{" "}
        <button
          type="button"
          onClick={write}
          aria-disabled={openDirect.isPending || undefined}
          className={`inline-flex min-h-11 items-center font-bold text-prune underline underline-offset-2 hover:text-encre ${FOCUS}`}
        >
          {openDirect.isPending ? "Ouverture…" : "Écris-nous."}
        </button>
      </p>
      {error && (
        <p role="alert" className="m-0 font-bold text-alerte">
          {error}
        </p>
      )}
    </footer>
  );
}
