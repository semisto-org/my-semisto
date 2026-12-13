import { type ReactNode } from "react";
import { Link } from "react-router";
import { useHome, type Home, type HomeTask } from "../api/home";
import { useMe } from "../api/me";
import { dateLongue, echeance, ecartEnJours, heure, ilYa, jourCourt, semos } from "../lib/dates";
import { ouvrirMention, ouvrirRecording } from "../lib/v1";
import { Avatar, couleurDe } from "../ui/Avatar";
import { FeteDArrivee, TITRE_ACCUEIL } from "./bienvenue/Bienvenue";

// L'accueil unique de My Semisto (décision 2026-11-30) : une page pour tout le
// monde, qui s'adapte à ce que la personne fait. Cinq blocs, « agir,
// s'informer, soi » : un bloc sans contenu n'est pas affiché. Maquette de
// référence : le profil « bénévole actif » du canevas v2.
//
// Multi-hubs : pas de hub courant. Tout est fusionné ; quand la personne a
// plusieurs hubs, chaque ligne porte le nom du sien.

// Styles from the « Bénévole actif » mockup (DESIGN.md, « Cards » and « Typography »).
const carte = "rounded-carte bg-surface p-6 shadow-carte-douce";
// Green eyebrow: vert-action on a white card, vert-action-fort on the canvas, where #3d7d42 falls under 4.5:1 (DESIGN.md, Do).
const surtitre = "m-0 mb-2.5 text-[13px] font-black uppercase tracking-[.08em]";
const surtitreCarte = `${surtitre} text-vert-action`;
const surtitreCanevas = `${surtitre} text-vert-action-fort`;
const titreSection = "m-0 mb-4 text-h2 font-black leading-tight text-encre";
const ligneBase =
  "flex items-center gap-3.5 border-t border-encre/10 py-3 text-encre no-underline first:border-t-0 focus-visible:outline-2 focus-visible:outline-prune";
const ligne = `${ligneBase} hover:bg-canevas`;
const discret = "m-0 text-courant text-texte-discret";
const lienFort = "mt-2.5 inline-flex min-h-11 items-center text-corps font-bold text-prune underline underline-offset-2 hover:text-encre";
// The pastel tiles, in the mockup order.
const TUILES = { messages: "bg-tuile-lavande", taches: "bg-tuile-ble", mentions: "bg-tuile-rose" } as const;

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
      <p role="status" className="text-texte-discret">
        Chargement de ton accueil…
      </p>
    );
  if (home.isError)
    return (
      <div role="alert" className="flex flex-wrap items-center gap-3">
        <p className="m-0">Impossible de charger ton accueil.</p>
        <button type="button" onClick={() => void home.refetch()} className="min-h-11 rounded-full bg-encre px-4 font-bold text-white">
          Réessayer
        </button>
      </div>
    );

  const h = home.data;
  const prenom = me.data ? me.data.first_name || me.data.name : null;
  const nomDuHub = hubNamer(h);
  // Sections are numbered as in the mockup (« 1 · Agir »), counting only those shown.
  const shown = ["agir", h.semaine && "semaine", h.projets && "projets", h.hub && "hub", h.toi && "toi"].filter(Boolean);
  const rang = (section: string) => shown.indexOf(section) + 1;

  return (
    <div className="flex max-w-[1008px] flex-col gap-10 pb-10">
      <header>
        <h1 id={TITRE_ACCUEIL} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.75rem)] font-black leading-[1.08] tracking-[-.02em] text-encre focus:outline-none">
          {prenom ? `Bonjour ${prenom}` : "Bonjour"}
        </h1>
        <p className="m-0 mt-1.5 text-corps text-encre-douce">{dateLongue(h.date)}</p>
      </header>

      <Agir home={h} nomDuHub={nomDuHub} rang={rang("agir")} />

      {(h.semaine || h.projets) && (
        <div className="grid items-start gap-5 lg:grid-cols-2">
          {h.semaine && <Semaine home={h} nomDuHub={nomDuHub} rang={rang("semaine")} />}
          {h.projets && <Projets home={h} nomDuHub={nomDuHub} rang={rang("projets")} />}
        </div>
      )}

      {h.hub && <VieDuHub home={h} nomDuHub={nomDuHub} rang={rang("hub")} />}
      {h.toi && <Toi home={h} rang={rang("toi")} />}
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
      <span className="ml-1 inline-block rounded-full bg-tuile-lavande px-2 py-px text-pastille font-bold text-encre-douce">{nom}</span>
    </>
  );
}

// `onCard`: the section is itself a white card (its eyebrow keeps the lighter green).
function Section({ id, rang, eyebrow, titre, children, className = "", onCard = false }: { id: string; rang: number; eyebrow: string; titre: string; children: ReactNode; className?: string; onCard?: boolean }) {
  return (
    <section aria-labelledby={id} className={className}>
      <p className={onCard ? surtitreCarte : surtitreCanevas}>
        {/* The number is visual pacing only: screen readers navigate by headings. */}
        <span aria-hidden="true">{rang} · </span>
        {eyebrow}
      </p>
      <h2 id={id} className={titreSection}>
        {titre}
      </h2>
      {children}
    </section>
  );
}

function Tuile({ href, nombre, libelle, detail, teinte }: { href: string; nombre: number; libelle: string; detail?: string | null; teinte: (typeof TUILES)[keyof typeof TUILES] }) {
  const props = {
    "aria-label": [nombre, libelle, detail].filter(Boolean).join(" "),
    className:
      `flex min-w-0 flex-col gap-1 rounded-carte px-3 py-3 text-encre no-underline hover:shadow-carte-douce focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune sm:px-5 sm:py-[18px] ${teinte}`,
  };
  const contenu = (
    <>
      <span className="text-[32px] font-black leading-none tracking-[-.03em] text-prune sm:text-[40px]">{nombre}</span>
      <span className="text-courant font-bold sm:text-corps">{libelle}</span>
      {detail && <span className="m-0 text-courant text-encre/72">{detail}</span>}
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
function Agir({ home, nomDuHub, rang }: { home: Home; nomDuHub: NomDuHub; rang: number }) {
  const a = home.agir;
  if (!a) {
    return (
      <Section id="t-agir" rang={rang} eyebrow="Agir" titre="Ce qui t'attend">
        <p className={`${carte} m-0 text-texte-discret`}>Rien d'urgent. Profite de ta journée.</p>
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
              href="/app/messagerie"
              teinte={TUILES.messages}
              nombre={a.messages_non_lus}
              libelle={pluriel(a.messages_non_lus, "message non lu", "messages non lus")}
              detail={a.messages_directs > 0 ? `dont ${a.messages_directs} ${pluriel(a.messages_directs, "message direct", "messages directs")}` : null}
            />
          )}
          {a.taches_pour_aujourdhui > 0 && (
            <Tuile
              href="/app/taches"
              teinte={TUILES.taches}
              nombre={a.taches_pour_aujourdhui}
              libelle={pluriel(a.taches_pour_aujourdhui, "tâche pour aujourd'hui", "tâches pour aujourd'hui")}
              detail={a.taches_en_retard > 0 ? `${a.taches_en_retard} en retard` : null}
            />
          )}
          {a.mentions_non_lues > 0 && (
            <Tuile
              teinte={TUILES.mentions}
              href={a.mentions_non_lues === 1 && premiereMention ? ouvrirMention(premiereMention.id) : "/app/notifications"}
              nombre={a.mentions_non_lues}
              libelle={pluriel(a.mentions_non_lues, "mention", "mentions")}
              detail={premiereMention?.title ? `dans ${premiereMention.title}` : null}
            />
          )}
        </div>
      )}

      <div className={`${carte} py-2`}>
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
          <Link to="/taches" className="inline-flex min-h-11 items-center font-bold text-prune underline underline-offset-2 hover:text-encre">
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
      <span aria-hidden="true" className="h-5 w-5 flex-none rounded-md border-2 border-filet-champ" />
      <div className="min-w-0 flex-1">
        <p className="m-0 font-bold">
          {tache.title}
          <HubPill nom={hub} />
        </p>
        {tache.project && <p className={`${discret} truncate`}>{tache.project}</p>}
      </div>
      <span
        className={`flex-none rounded-full px-2 py-0.5 text-[13px] font-bold ${enRetard ? "bg-tag-retard text-ton-succes" : "bg-tuile-pousse text-ton-succes"}`}
      >
        {enRetard && <span className="sr-only">En retard : </span>}
        {etiquette}
      </span>
    </a>
  );
}

// ── 2. Ta semaine ───────────────────────────────────────────────────────────
function Semaine({ home, nomDuHub, rang }: { home: Home; nomDuHub: NomDuHub; rang: number }) {
  return (
    <Section id="t-semaine" rang={rang} eyebrow="Ta semaine" titre="Agenda" className={carte} onCard>
      {(home.semaine ?? []).map((e) => (
        <a key={e.id} href={ouvrirRecording(e.id)} className={ligne}>
          <span className="w-16 flex-none text-courant font-black text-encre-douce">
            {jourCourt(e.starts_at, home.date)}
            <br />
            {e.all_day ? "Journée" : heure(e.starts_at)}
          </span>
          <div className="min-w-0 flex-1">
            <p className={`m-0 text-[17px] font-bold ${e.cancelled ? "text-texte-discret line-through" : ""}`}>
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
function Projets({ home, nomDuHub, rang }: { home: Home; nomDuHub: NomDuHub; rang: number }) {
  const p = home.projets;
  if (!p) return null;
  return (
    <Section id="t-projets" rang={rang} eyebrow="Tes projets" titre="Ce qui a bougé" className={carte} onCard>
      {p.a_bouge.length === 0 && <p className={discret}>Rien de neuf cette semaine dans tes projets.</p>}
      {p.a_bouge.map((projet) => (
        <Link key={projet.id} to={`/projets/${projet.id}`} className={ligne}>
          <span aria-hidden="true" style={{ background: couleurDe(projet.name) }} className="inline-flex h-9 w-9 flex-none items-center justify-center rounded-[10px] text-[13px] font-black text-white">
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
function VieDuHub({ home, nomDuHub, rang }: { home: Home; nomDuHub: NomDuHub; rang: number }) {
  const n = home.hub;
  if (!n) return null;
  return (
    <Section id="t-hub" rang={rang} eyebrow="S'informer" titre="La vie du hub">
      <article className={`${carte} flex max-w-xl flex-col gap-2`}>
        <h3 className="m-0 text-2xl font-black leading-tight tracking-[-.015em] text-encre-douce">
          {n.titre}
          <HubPill nom={nomDuHub(n.hub_id)} />
        </h3>
        <p className={discret}>
          {n.auteur ? `Par ${n.auteur} · ` : ""}
          {ilYa(n.publie_le)}
        </p>
        <Link to={`/news/${n.recording_id}`} aria-label={`Lire la suite : ${n.titre}`} className="inline-flex min-h-11 items-center self-start text-corps font-bold text-prune underline underline-offset-2 hover:text-encre">
          Lire la suite
        </Link>
      </article>
    </Section>
  );
}

// ── 5. Toi chez Semisto ─────────────────────────────────────────────────────
function Toi({ home, rang }: { home: Home; rang: number }) {
  const t = home.toi;
  if (!t) return null;
  return (
    <section aria-labelledby="t-toi" className={carte}>
      <p className={surtitreCarte}>
        <span aria-hidden="true">{rang} · </span>
        Toi chez Semisto
      </p>
      <div className="flex flex-wrap items-center gap-7">
        <h2 id="t-toi" className="m-0 flex-[1_1_200px] text-h2 font-black text-encre">
          Ton espace
        </h2>
        <Link to="/semos" className="text-encre no-underline">
          <p className={discret}>Mes Semos</p>
          <p className="m-0 text-[17px] font-bold">
            {semos(t.semos_cents)} Semos
          </p>
        </Link>
      </div>
    </section>
  );
}
