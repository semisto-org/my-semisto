import { type ReactNode } from "react";
import { Link } from "react-router";
import { useHome, type Home, type HomeTask } from "../api/home";
import { useMe } from "../api/me";
import { dateLongue, echeance, ecartEnJours, heure, ilYa, jourCourt, semos } from "../lib/dates";
import { ouvrirMention, ouvrirRecording } from "../lib/v1";
import { Avatar } from "../ui/Avatar";
import { FeteDArrivee, TITRE_ACCUEIL } from "./bienvenue/Bienvenue";

// L'accueil unique de My Semisto (décision 2026-11-30) : une page pour tout le
// monde, qui s'adapte à ce que la personne fait. Cinq blocs, « agir,
// s'informer, soi » : un bloc sans contenu n'est pas affiché. Maquette de
// référence : le profil « bénévole actif » du canevas v2.
//
// Multi-hubs : pas de hub courant. Tout est fusionné ; quand la personne a
// plusieurs hubs, chaque ligne porte le nom du sien.

const carte = "rounded-2xl border border-loam-900/10 bg-white p-6 shadow-sm";
const surtitre = "mb-2.5 text-[13px] font-bold uppercase tracking-[.12em] text-brand-600";
const titreSection = "mb-4 text-[30px] font-black leading-tight text-brand-800";
const ligne =
  "flex items-center gap-3.5 border-t border-loam-900/10 py-3 text-loam-900 no-underline first:border-t-0 hover:bg-loam-50 focus-visible:outline-2 focus-visible:outline-brand-600";
const discret = "m-0 text-sm text-loam-500";
const lienFort = "mt-1 inline-flex min-h-11 items-center text-[15px] font-bold text-brand-600 underline-offset-2 hover:underline";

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

  if (home.isPending)
    return (
      <p role="status" className="text-loam-500">
        Chargement de ton accueil…
      </p>
    );
  if (home.isError)
    return (
      <div role="alert" className="flex flex-wrap items-center gap-3">
        <p className="m-0">Impossible de charger ton accueil.</p>
        <button type="button" onClick={() => void home.refetch()} className="min-h-11 rounded-lg bg-brand-600 px-4 font-bold text-white">
          Réessayer
        </button>
      </div>
    );

  const h = home.data;
  const prenom = me.data ? me.data.first_name || me.data.name : null;
  const nomDuHub = hubNamer(h);

  return (
    <div className="flex max-w-[1120px] flex-col gap-10 pb-10">
      <header>
        <h1 id={TITRE_ACCUEIL} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-brand-600 focus:outline-none">
          {prenom ? `Bonjour ${prenom}` : "Bonjour"}
        </h1>
        <p className="mt-1.5 text-[15px] text-loam-500">{dateLongue(h.date)}</p>
      </header>

      <Agir home={h} nomDuHub={nomDuHub} />

      {(h.semaine || h.projets) && (
        <div className="grid gap-5 lg:grid-cols-2">
          {h.semaine && <Semaine home={h} nomDuHub={nomDuHub} />}
          {h.projets && <Projets home={h} nomDuHub={nomDuHub} />}
        </div>
      )}

      {h.hub && <VieDuHub home={h} nomDuHub={nomDuHub} />}
      {h.toi && <Toi home={h} />}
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
      <span className="ml-1 inline-block rounded-full bg-loam-100 px-2 py-px text-xs font-bold text-loam-600">{nom}</span>
    </>
  );
}

function Section({ id, eyebrow, titre, children, className = "" }: { id: string; eyebrow: string; titre: string; children: ReactNode; className?: string }) {
  return (
    <section aria-labelledby={id} className={className}>
      <p className={surtitre}>{eyebrow}</p>
      <h2 id={id} className={titreSection}>
        {titre}
      </h2>
      {children}
    </section>
  );
}

function Tuile({ href, nombre, libelle, detail }: { href: string; nombre: number; libelle: string; detail?: string | null }) {
  const props = {
    "aria-label": [nombre, libelle, detail].filter(Boolean).join(" "),
    className:
      "flex min-w-0 flex-col gap-1 rounded-xl border border-loam-900/10 bg-white px-3 py-3 sm:px-5 sm:py-4 text-loam-900 no-underline hover:shadow-md focus-visible:outline-2 focus-visible:outline-brand-600",
  };
  const contenu = (
    <>
      <span className="text-[32px] font-black leading-none text-brand-600 sm:text-[40px]">{nombre}</span>
      <span className="text-sm font-bold sm:text-base">{libelle}</span>
      {detail && <span className={discret}>{detail}</span>}
    </>
  );
  // Un écran déjà refait se rejoint dans la nouvelle interface, sans rechargement.
  return href.startsWith("/app/") ? (
    <Link to={href.slice(4)} {...props}>
      {contenu}
    </Link>
  ) : (
    <a href={href} {...props}>
      {contenu}
    </a>
  );
}

const pluriel = (n: number, un: string, plusieurs: string) => (n > 1 ? plusieurs : un);

// ── 1. Agir ─────────────────────────────────────────────────────────────────
function Agir({ home, nomDuHub }: { home: Home; nomDuHub: NomDuHub }) {
  const a = home.agir;
  if (!a) {
    return (
      <Section id="t-agir" eyebrow="Agir" titre="Ce qui t'attend">
        <p className={`${carte} m-0 text-loam-600`}>Rien d'urgent. Profite de ta journée.</p>
      </Section>
    );
  }

  const premiereMention = a.mentions[0];
  return (
    <Section id="t-agir" eyebrow="Agir" titre="Ce qui t'attend">
      {(a.messages_non_lus > 0 || a.taches_pour_aujourdhui > 0 || a.mentions_non_lues > 0) && (
        <div className="mb-4 grid grid-cols-[repeat(auto-fit,minmax(0,1fr))] gap-2.5 sm:gap-5">
          {a.messages_non_lus > 0 && (
            <Tuile
              href="/app/messagerie"
              nombre={a.messages_non_lus}
              libelle={pluriel(a.messages_non_lus, "message non lu", "messages non lus")}
              detail={a.messages_directs > 0 ? `dont ${a.messages_directs} ${pluriel(a.messages_directs, "message direct", "messages directs")}` : null}
            />
          )}
          {a.taches_pour_aujourdhui > 0 && (
            <Tuile
              href="/app/taches"
              nombre={a.taches_pour_aujourdhui}
              libelle={pluriel(a.taches_pour_aujourdhui, "tâche pour aujourd'hui", "tâches pour aujourd'hui")}
              detail={a.taches_en_retard > 0 ? `${a.taches_en_retard} en retard` : null}
            />
          )}
          {a.mentions_non_lues > 0 && (
            <Tuile
              href={a.mentions_non_lues === 1 && premiereMention ? ouvrirMention(premiereMention.id) : "/app/notifications"}
              nombre={a.mentions_non_lues}
              libelle={pluriel(a.mentions_non_lues, "mention", "mentions")}
              detail={premiereMention?.title ? `dans ${premiereMention.title}` : null}
            />
          )}
        </div>
      )}

      <div className={`${carte} py-2`}>
        {a.taches_du_jour.length === 0 && a.mentions.length === 0 && <p className="m-0 py-3 text-loam-600">Rien d'urgent.</p>}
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
            <div key={`m${m.id}`} className={ligne.replace("hover:bg-loam-50 ", "")}>
              {contenu}
            </div>
          );
        })}
        <p className={`${discret} border-t border-loam-900/10 py-3`}>
          {a.autres_taches > 0 ? `Et ${a.autres_taches} ${pluriel(a.autres_taches, "autre tâche ouverte", "autres tâches ouvertes")} · ` : ""}
          <Link to="/taches" className="inline-flex min-h-11 items-center font-bold text-brand-600">
            Mes tâches
          </Link>
        </p>
      </div>
    </Section>
  );
}

function LigneTache({ tache, aujourdhui, hub }: { tache: HomeTask; aujourdhui: string; hub: string | null }) {
  const enRetard = tache.due_on !== null && ecartEnJours(tache.due_on, aujourdhui) < 0;
  const etiquette = tache.due_on ? echeance(tache.due_on, aujourdhui) : "À suivre";
  return (
    <a href={ouvrirRecording(tache.id)} className={ligne}>
      <span aria-hidden="true" className="h-5 w-5 flex-none rounded-md border-2 border-loam-400" />
      <div className="min-w-0 flex-1">
        <p className="m-0 font-bold">
          {tache.title}
          <HubPill nom={hub} />
        </p>
        {tache.project && <p className={`${discret} truncate`}>{tache.project}</p>}
      </div>
      <span
        className={`flex-none rounded-full px-2 py-0.5 text-[13px] font-bold ${enRetard ? "bg-danger-100 text-danger-700" : "bg-vertpale text-brand-800"}`}
      >
        {enRetard && <span className="sr-only">En retard : </span>}
        {etiquette}
      </span>
    </a>
  );
}

// ── 2. Ta semaine ───────────────────────────────────────────────────────────
function Semaine({ home, nomDuHub }: { home: Home; nomDuHub: NomDuHub }) {
  return (
    <Section id="t-semaine" eyebrow="Ta semaine" titre="Agenda" className={carte}>
      {(home.semaine ?? []).map((e) => (
        <a key={e.id} href={ouvrirRecording(e.id)} className={ligne}>
          <span className="w-16 flex-none text-sm font-black text-brand-800">
            {jourCourt(e.starts_at, home.date)}
            <br />
            {e.all_day ? "Journée" : heure(e.starts_at)}
          </span>
          <div className="min-w-0 flex-1">
            <p className={`m-0 text-[17px] font-bold ${e.cancelled ? "text-loam-500 line-through" : ""}`}>
              {e.cancelled ? `Annulé : ${e.title}` : e.title}
              <HubPill nom={nomDuHub(e.hub_id)} />
            </p>
            {(e.location || e.project) && <p className={`${discret} truncate`}>{e.location || e.project}</p>}
          </div>
        </a>
      ))}
      <Link to="/agenda" className={lienFort}>
        Tout l'agenda
      </Link>
    </Section>
  );
}

// ── 3. Tes projets ──────────────────────────────────────────────────────────
function Projets({ home, nomDuHub }: { home: Home; nomDuHub: NomDuHub }) {
  const p = home.projets;
  if (!p) return null;
  return (
    <Section id="t-projets" eyebrow="Tes projets" titre="Ce qui a bougé" className={carte}>
      {p.a_bouge.length === 0 && <p className="m-0 text-loam-600">Rien de neuf cette semaine dans tes projets.</p>}
      {p.a_bouge.map((projet) => (
        <Link key={projet.id} to={`/projets/${projet.id}`} className={ligne}>
          <span aria-hidden="true" className="inline-flex h-9 w-9 flex-none items-center justify-center rounded-[10px] bg-brand-600 text-[13px] font-black text-white">
            {Array.from(projet.name).slice(0, 2).join("").toUpperCase()}
          </span>
          <div className="min-w-0 flex-1">
            <p className="m-0 text-[17px] font-bold">
              {projet.name}
              <HubPill nom={nomDuHub(projet.hub_id)} />
            </p>
            {projet.dernier && <p className={discret}>A bougé {ilYa(projet.dernier)}</p>}
          </div>
        </Link>
      ))}
      <Link to="/projets" className={lienFort}>
        Tous mes projets
      </Link>
    </Section>
  );
}

// ── 4. S'informer ───────────────────────────────────────────────────────────
function VieDuHub({ home, nomDuHub }: { home: Home; nomDuHub: NomDuHub }) {
  const n = home.hub;
  if (!n) return null;
  return (
    <Section id="t-hub" eyebrow="S'informer" titre="La vie du hub">
      <article className={`${carte} flex max-w-xl flex-col gap-2`}>
        <h3 className="m-0 text-2xl font-bold text-brand-800">
          {n.titre}
          <HubPill nom={nomDuHub(n.hub_id)} />
        </h3>
        <p className={discret}>
          {n.auteur ? `Par ${n.auteur} · ` : ""}
          {ilYa(n.publie_le)}
        </p>
        <Link to={`/news/${n.recording_id}`} aria-label={`Lire la suite : ${n.titre}`} className="inline-flex min-h-11 items-center self-start text-[15px] font-bold text-brand-600">
          Lire la suite
        </Link>
      </article>
    </Section>
  );
}

// ── 5. Toi chez Semisto ─────────────────────────────────────────────────────
function Toi({ home }: { home: Home }) {
  const t = home.toi;
  if (!t) return null;
  return (
    <section aria-labelledby="t-toi" className={carte}>
      <p className={surtitre}>Toi chez Semisto</p>
      <div className="flex flex-wrap items-center gap-7">
        <h2 id="t-toi" className="m-0 flex-[1_1_200px] text-[26px] font-black text-brand-800">
          Ton espace
        </h2>
        <Link to="/semos" className="text-loam-900 no-underline">
          <p className={discret}>Mes Semos</p>
          <p className="m-0 text-[17px] font-bold">
            {semos(t.semos_cents)} Semos
          </p>
        </Link>
      </div>
    </section>
  );
}
