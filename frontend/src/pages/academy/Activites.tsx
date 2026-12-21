import { useEffect, useRef, useState, type FocusEvent, type MouseEvent, type ReactNode } from "react";
import { Link, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useAccueilAcademy, type EcheanceWorkflow, type EtapeWorkflow, type Frise, type InscriptionEnRetard, type Onglet, type Seance, type SessionAcademy } from "../../api/academy";
import { useMe } from "../../api/me";
import { dernierDuMois, jourEcheance, jourDe, moisAnnee, moisCourt, plageCourte } from "../../lib/dates";
import { StackedSectionTabs } from "../../ui/Navigation";
import { euros } from "./EnteteSession";
import { depuis, relances } from "./retardEcheancier";

// L'accueil de l'Academy, « Activités », d'après l'écran v1 `/academio/activities`
// et la maquette v2 de la lentille : la frise de la saison sur dix mois, ce que
// les workflows attendent cette semaine, puis toutes les sessions, à venir puis
// passées (repliées), chacune avec où en est son workflow.
// Pas de texte d'intro (v1, 2026-10-28) : les onglets disent où l'on est.
// Les liens mènent à l'écran v2 quand il existe (une session, un type
// d'activité), sinon à l'écran v1.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const bouton = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focus}`;
// The create gesture (DESIGN.md, Button variant="create"): action green, 8 px radius, not the pill.
const boutonCreer = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-icone bg-vert-action px-4 text-[15px] font-bold text-white no-underline hover:bg-vert-action-fort md:min-h-[38px] md:text-bouton ${focus}`;
const carte = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
const ACCENT = "var(--color-pole-academy)";

// Un lien de l'API : l'écran v2 par le routeur, l'écran v1 par un rechargement.
function Lien({ url, className, children, ...reste }: { url: string; className?: string; children: ReactNode } & Record<string, unknown>) {
  if (url.startsWith("/app/")) {
    return (
      <Link to={url.slice(4) || "/"} className={className} {...reste}>
        {children}
      </Link>
    );
  }
  return (
    <a href={url} className={className} {...reste}>
      {children}
    </a>
  );
}

const pluriel = (n: number, un: string, plusieurs: string) => `${n} ${n > 1 ? plusieurs : un}`;

export function Activites() {
  const [params] = useSearchParams();
  const debutLu = params.get("debut");
  const debut = debutLu && /^\d{4}-\d{2}$/.test(debutLu) ? debutLu : null;
  const me = useMe();
  // Sans la lentille, ni requête ni écran (le serveur refuserait de toute façon).
  const lentille = me.data ? me.data.grants.includes("academio") : null;
  const accueil = useAccueilAcademy(debut, lentille === true);
  const titre = useRef<HTMLHeadingElement>(null);

  const refuse = lentille === false || (accueil.error instanceof ApiError && accueil.error.status === 403);

  return (
    <div className="flex max-w-page flex-col gap-6">
      <header className="flex flex-wrap items-end justify-between gap-4">
        <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight focus:outline-none">
          Academy
        </h1>
        {accueil.data && (
          <div data-page-actions="" className="flex flex-wrap items-center gap-2">
            <Lien url={accueil.data.actions.ajouter_activite} className={boutonCreer}>
              <span aria-hidden="true">+</span>Nouvelle activité
            </Lien>
          </div>
        )}
      </header>

      {refuse ? (
        <div role="alert" className={`${carte} p-6`}>
          <h2 className="m-0 text-xl font-black text-encre">Accès réservé</h2>
          <p className="mb-0 mt-2 text-encre-douce">L'Academy est réservée aux personnes qui en ont l'accès dans ce hub. Demande-le à un·e admin du hub.</p>
        </div>
      ) : accueil.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de l'Academy…
        </p>
      ) : accueil.isError && !accueil.data ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger l'Academy.</p>
          <button
            type="button"
            onClick={() => {
              void accueil.refetch().then(() => titre.current?.focus());
            }}
            className={`${bouton} bg-encre text-white`}
          >
            Réessayer
          </button>
        </div>
      ) : accueil.data ? (
        <>
          <Onglets onglets={accueil.data.onglets} sous={accueil.data.sous_onglets} />
          <FriseSaison frise={accueil.data.frise} chargement={accueil.isPlaceholderData} />
          <CetteSemaine {...accueil.data.cette_semaine} />
          <PaiementsEnRetard inscriptions={accueil.data.echeances_en_retard ?? []} />
          <Sessions aVenir={accueil.data.a_venir} passees={accueil.data.passees} ajouter={accueil.data.actions.ajouter_activite} />
        </>
      ) : null}
    </div>
  );
}

function Onglets({ onglets, sous }: { onglets: Onglet[]; sous: Onglet[] }) {
  const vers = (liste: Onglet[], cle: string) =>
    liste.map((o) => ({ key: o.cle, label: o.libelle, url: o.url, current: o.cle === cle }));
  return (
    <StackedSectionTabs
      primary={{ label: "Sections de l'Academy", items: vers(onglets, "activities") }}
      secondary={{ label: "Activités", items: vers(sous, "activities") }}
    />
  );
}

// ── La frise ────────────────────────────────────────────────────────────────

// « Janvier à octobre 2027 », « Octobre 2026 à juillet 2027 ».
function periode(du: string, au: string) {
  const fin = moisAnnee(au).toLowerCase();
  if (du.slice(0, 4) !== au.slice(0, 4)) return `${moisAnnee(du)} à ${fin}`;
  const mois = moisAnnee(du).replace(/\s\d{4}$/, "");
  return `${mois} à ${fin}`;
}

const joursEntreInclus = (du: string, au: string) => Math.round((Date.parse(au) - Date.parse(du)) / 86_400_000) + 1;

function FriseSaison({ frise, chargement }: { frise: Frise; chargement: boolean }) {
  const premier = `${frise.debut}-01`;
  const total = joursEntreInclus(premier, frise.fin);
  const place = (du: string, au: string) => {
    const a = du < premier ? premier : du;
    const b = au > frise.fin ? frise.fin : au;
    const gauche = ((joursEntreInclus(premier, a) - 1) / total) * 100;
    const largeur = Math.max((joursEntreInclus(a, b) / total) * 100, 0.9);
    return { left: `${gauche.toFixed(2)}%`, width: `${largeur.toFixed(2)}%` };
  };
  const aujourdhui = jourDe(new Date());
  const avecAujourdhui = aujourdhui >= premier && aujourdhui <= frise.fin;
  const [bulle, setBulle] = useState<{ seance: Seance; ancre: HTMLElement; x: number; y: number; haut: number } | null>(null);
  // WCAG 1.4.13 : la bulle se survole. Quitter la séance la ferme après un
  // court délai, que l'entrée du pointeur sur la bulle annule.
  const fermeture = useRef<number | undefined>(undefined);
  const annulerFermeture = () => window.clearTimeout(fermeture.current);
  const fermerBientot = () => {
    annulerFermeture();
    fermeture.current = window.setTimeout(() => setBulle(null), 150);
  };
  useEffect(() => () => window.clearTimeout(fermeture.current), []);
  useEffect(() => {
    if (!bulle) return;
    const echap = (e: KeyboardEvent) => e.key === "Escape" && setBulle(null);
    // La bulle est fixe : au défilement (y compris celui que le focus provoque
    // pour amener la séance à l'écran), elle suit sa séance, et ne se ferme que
    // si la séance sort de la vue.
    const ancre = bulle.ancre;
    const suivre = () => {
      const r = ancre.getBoundingClientRect();
      const visible = r.bottom > 0 && r.top < window.innerHeight && r.right > 0 && r.left < window.innerWidth;
      setBulle((b) => (b && b.ancre === ancre ? (visible ? { ...b, x: r.left, y: r.bottom, haut: r.top } : null) : b));
    };
    document.addEventListener("keydown", echap);
    window.addEventListener("scroll", suivre, true);
    window.addEventListener("resize", suivre);
    return () => {
      document.removeEventListener("keydown", echap);
      window.removeEventListener("scroll", suivre, true);
      window.removeEventListener("resize", suivre);
    };
  }, [bulle?.ancre]);
  const montrer = (seance: Seance, el: HTMLElement) => {
    annulerFermeture();
    const r = el.getBoundingClientRect();
    setBulle({ seance, ancre: el, x: r.left, y: r.bottom, haut: r.top });
  };
  const enConflit = frise.lignes.flatMap((l) => l.seances).filter((s) => s.conflits.length > 0);

  const grille = "grid grid-cols-[8rem_minmax(0,1fr)] items-center gap-2 sm:grid-cols-[11rem_minmax(0,1fr)]";

  return (
    <section aria-labelledby="frise-titre" className={`${carte} p-4 sm:p-5`} aria-busy={chargement || undefined}>
      <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1">
        <h2 id="frise-titre" className="m-0 text-lg font-black text-encre">
          {periode(premier, frise.fin)}
        </h2>
        <div className="-ml-3 flex flex-wrap items-center sm:ml-0">
          <Link to={`/academy?debut=${frise.precedent}`} className={`${bouton} px-3 text-sm text-prune`}>
            <span aria-hidden="true">‹</span>&nbsp;Précédent
          </Link>
          <Link to="/academy" className={`${bouton} px-3 text-sm text-prune`}>
            Aujourd'hui
          </Link>
          <Link to={`/academy?debut=${frise.suivant}`} className={`${bouton} px-3 text-sm text-prune`}>
            Suivant&nbsp;<span aria-hidden="true">›</span>
          </Link>
        </div>
      </div>

      <div className="mt-3 overflow-x-auto" data-testid="frise">
        <div className="relative min-w-[44rem] space-y-1.5 text-xs">
          <div className={grille}>
            <span />
            <div className="relative h-5" aria-hidden="true">
              {frise.mois.map((m) => (
                <span key={m} className="absolute bottom-0 border-l border-encre/10 pl-1 font-bold uppercase tracking-wide text-texte-discret" style={place(m, dernierDuMois(m))}>
                  {moisCourt(m)}
                </span>
              ))}
            </div>
          </div>

          {frise.lignes.length === 0 && (
            <div className={grille}>
              <span />
              <p className="m-0 rounded-lg bg-fond-vide px-3 py-3 text-sm text-texte-discret">Aucune séance sur ces dix mois.</p>
            </div>
          )}

          <ul className="m-0 list-none space-y-1.5 p-0">
            {frise.lignes.map((ligne) => (
              <li key={ligne.url + ligne.nom} className={grille} data-testid="frise-ligne">
                <Lien url={ligne.url} title={ligne.nom} className={`flex min-h-11 items-center truncate font-bold text-encre no-underline hover:underline ${focus}`}>
                  <span className="truncate">{ligne.nom}</span>
                </Lien>
                <ul className="relative m-0 h-11 list-none rounded bg-encre/7 p-0">
                  {ligne.seances.map((s) => {
                    const dates = plageCourte(s.du, s.au);
                    const ouverte = bulle?.seance.id === s.id;
                    return (
                      <li key={s.id} className="absolute inset-y-1.5" style={place(s.du, s.au)}>
                        <Lien
                          url={s.url}
                          data-testid="frise-seance"
                          data-conflit={s.conflits.length > 0 || undefined}
                          aria-describedby={ouverte ? "frise-bulle" : undefined}
                          onMouseEnter={(e: MouseEvent<HTMLElement>) => montrer(s, e.currentTarget)}
                          onMouseLeave={fermerBientot}
                          onFocus={(e: FocusEvent<HTMLElement>) => montrer(s, e.currentTarget)}
                          onBlur={() => setBulle(null)}
                          className={`block h-full rounded-sm hover:opacity-80 ${focus} ${s.conflits.length ? "ring-2 ring-alerte ring-offset-1" : ""}`}
                          style={{ background: s.couleur }}
                        >
                          <span className="sr-only">
                            {s.session}, {dates}
                            {s.conflits.length > 0 ? ", en conflit" : ""}
                          </span>
                        </Lien>
                      </li>
                    );
                  })}
                </ul>
              </li>
            ))}
          </ul>

          <div className={grille} data-testid="frise-conges">
            <span className="text-texte-discret">Congés scolaires</span>
            <ul className="relative m-0 h-7 list-none rounded bg-encre/5 p-0">
              {frise.conges.map((c) => (
                <li key={c.du} className="absolute inset-y-1 rounded-sm bg-tuile-ble" style={place(c.du, c.au)} title={[c.libelle, plageCourte(c.du, c.au)].filter(Boolean).join(", ")}>
                  <span className="sr-only">{[c.libelle ?? "Congés scolaires", plageCourte(c.du, c.au)].join(", ")}</span>
                </li>
              ))}
            </ul>
          </div>

          {avecAujourdhui && (
            <div className={`${grille} pointer-events-none absolute inset-0`} aria-hidden="true">
              <span />
              <div className="relative h-full">
                <span className="absolute inset-y-0 w-0.5 rounded bg-point-miel ring-1 ring-encre" style={{ left: place(aujourdhui, aujourdhui).left }} title="Aujourd'hui" />
              </div>
            </div>
          )}
        </div>
      </div>

      <p className="mb-0 mt-4 flex flex-wrap items-center gap-x-4 gap-y-1 text-xs text-texte-discret">
        <span className="inline-flex items-center gap-1.5">
          <span aria-hidden="true" className="h-3 w-4 rounded-sm ring-2 ring-alerte ring-offset-1" />
          Séance en conflit{enConflit.length > 0 ? " (détail ci-dessous)" : ""}
        </span>
        <span className="inline-flex items-center gap-1.5">
          <span aria-hidden="true" className="h-3 w-4 rounded-sm bg-tuile-ble" />
          Congés scolaires
        </span>
        {avecAujourdhui && (
          <span className="inline-flex items-center gap-1.5">
            <span aria-hidden="true" className="h-3 w-0.5 bg-point-miel ring-1 ring-encre" />
            Aujourd'hui
          </span>
        )}
      </p>

      {enConflit.length > 0 && (
        <div className="mt-3" data-testid="frise-conflits">
          <h3 className="m-0 text-sm font-bold text-encre">Conflits</h3>
          <ul className="m-0 mt-1 list-none space-y-1 p-0 text-sm text-encre-douce">
            {enConflit.map((s) => (
              <li key={s.id}>
                <Lien url={s.url} className={`font-bold text-encre underline ${focus}`}>
                  {s.session}
                </Lien>
                , {plageCourte(s.du, s.au)} : <span className="text-ton-erreur">{s.conflits.join(" · ")}</span>
              </li>
            ))}
          </ul>
        </div>
      )}

      {bulle && <Bulle seance={bulle.seance} x={bulle.x} y={bulle.y} haut={bulle.haut} onMouseEnter={annulerFermeture} onMouseLeave={fermerBientot} />}
    </section>
  );
}

// L'infobulle d'une séance (v1 `_frise_tooltip`) : quand, la session entière,
// où, avec qui, combien d'inscrit·es, le workflow, et les conflits.
function Bulle({ seance: s, x, y, haut, onMouseEnter, onMouseLeave }: { seance: Seance; x: number; y: number; haut: number; onMouseEnter: () => void; onMouseLeave: () => void }) {
  const largeur = Math.min(288, window.innerWidth - 16);
  const gauche = Math.max(8, Math.min(x, window.innerWidth - largeur - 8));
  const enDessous = y + 260 < window.innerHeight;
  const memeJour = s.du === s.au;
  const heures = !s.journee && s.fin && memeJour ? `, ${heureDe(s.debut)} à ${heureDe(s.fin)}` : "";
  const session = s.session_du && (s.session_du !== s.du || (s.session_au ?? s.session_du) !== s.au) ? plageCourte(s.session_du, s.session_au) : null;
  return (
    <div
      id="frise-bulle"
      role="tooltip"
      data-testid="frise-bulle"
      onMouseEnter={onMouseEnter}
      onMouseLeave={onMouseLeave}
      className="fixed z-[60] rounded-lg bg-white p-3 text-xs text-encre-douce shadow-lg ring-1 ring-encre/10"
      style={{ left: gauche, width: largeur, ...(enDessous ? { top: y + 6 } : { bottom: window.innerHeight - haut + 6 }) }}
    >
      <p className="m-0 flex items-start gap-2">
        <span aria-hidden="true" className="mt-1 h-2.5 w-2.5 flex-none rounded-sm" style={{ background: s.couleur }} />
        <span className="min-w-0">
          <span className="block font-bold leading-snug text-encre">{s.session}</span>
          {s.type && <span className="block text-texte-discret">{s.type}</span>}
        </span>
      </p>
      <dl className="m-0 mt-2 space-y-1">
        <Fait terme="Séance">
          {plageCourte(s.du, s.au)}
          {heures}
        </Fait>
        {session && <Fait terme="Session">{session}</Fait>}
        {s.lieu && <Fait terme="Lieu">{s.lieu}</Fait>}
        <Fait terme="Animateur·rices">{s.animateurs.length ? s.animateurs.join(", ") : "Aucun·e animateur·rice"}</Fait>
        <Fait terme="Inscrit·es">{places(s.inscrits, s.capacite)}</Fait>
        {s.workflow && <Fait terme="Workflow">{resumeWorkflow(s.workflow)}</Fait>}
      </dl>
      {s.conflits.length > 0 && (
        <ul className="m-0 mt-2 list-none space-y-0.5 border-t border-encre/7 p-0 pt-2 text-ton-erreur">
          {s.conflits.map((c) => (
            <li key={c}>{c}</li>
          ))}
        </ul>
      )}
    </div>
  );
}

function Fait({ terme, children }: { terme: string; children: ReactNode }) {
  return (
    <div className="flex gap-1.5">
      <dt className="w-24 flex-none text-texte-discret">{terme}</dt>
      <dd className="m-0 min-w-0">{children}</dd>
    </div>
  );
}

const heureDe = (iso: string) => new Intl.DateTimeFormat("fr-BE", { hour: "numeric", minute: "2-digit", timeZone: "Europe/Brussels" }).format(new Date(iso));

function places(inscrits: number, capacite: number | null) {
  if (capacite) return `${inscrits} / ${capacite}${inscrits >= capacite ? ", complet" : ""}`;
  return `${pluriel(inscrits, "inscrit", "inscrits")}, places illimitées`;
}

function resumeWorkflow(w: EtapeWorkflow) {
  if (w.etat === "a_lancer") return "Workflow à lancer";
  if (w.etat === "termine") return "Workflow terminé";
  const prochaine = w.prochaine ? `, ${w.prochaine.titre}${w.prochaine.echeance ? ` (${jourEcheance(w.prochaine.echeance)})` : ""}` : "";
  const aTraiter = w.a_traiter > 0 ? `, ${w.a_traiter} à traiter` : "";
  return `${w.phase_libelle ?? ""}${prochaine}${aTraiter}`;
}

// ── Cette semaine ───────────────────────────────────────────────────────────

// Les couleurs des états d'un run, reprises de la v1 (`AcademioHelper::WORKFLOW_RUN_BADGES`).
const PASTILLES_RUN: Record<string, string> = {
  done: "bg-tuile-pousse text-ton-succes",
  review: "bg-tuile-ble text-ton-attention",
  blocked: "bg-tuile-rose text-ton-erreur",
  failed: "bg-tuile-rose text-ton-erreur",
  task_open: "bg-tuile-ble text-ton-attention",
  suspended: "bg-encre/7 text-encre-douce",
  skipped: "bg-encre/7 text-encre-douce",
  missed: "bg-encre/7 text-encre-douce",
  task_removed: "bg-encre/7 text-encre-douce",
};

function CetteSemaine({ total, echeances }: { total: number; echeances: EcheanceWorkflow[] }) {
  if (total === 0) return null;
  return (
    <section aria-labelledby="semaine-titre">
      <h2 id="semaine-titre" className="m-0 mb-1 flex items-baseline gap-2 text-[19px] font-black text-encre">
        Cette semaine <span className="text-sm font-bold text-texte-discret">{total}</span>
      </h2>
      <p className="m-0 mb-3 text-sm text-texte-discret">Ce que les workflows des sessions attendent d'ici sept jours, retards compris.</p>
      <ul className={`${carte} m-0 list-none divide-y divide-encre/7 overflow-hidden p-0`}>
        {echeances.map((e) => (
          <li key={e.id}>
            <Lien url={e.url} className={`flex min-h-11 flex-wrap items-baseline gap-x-3 gap-y-1 px-4 py-2.5 text-encre no-underline hover:bg-survol-liste ${focus}`}>
              <span className={`w-24 flex-none text-xs font-bold tabular-nums ${e.en_retard ? "text-ton-erreur" : "text-texte-discret"}`}>
                {e.en_retard ? "En retard" : e.echeance ? jourEcheance(e.echeance) : ""}
              </span>
              <span className="flex-none text-xs text-texte-discret">{e.genre_libelle}</span>
              <span className="min-w-0 flex-[1_1_12rem] font-bold [overflow-wrap:anywhere]">
                {e.titre}
                {e.statut_libelle && (
                  <span className={`ml-2 inline-block rounded-full px-2 py-0.5 text-xs font-bold ${PASTILLES_RUN[e.statut] ?? "bg-encre/7 text-encre-douce"}`}>
                    {e.statut_libelle}
                  </span>
                )}
              </span>
              <span className="text-xs text-texte-discret [overflow-wrap:anywhere]">{e.session}</span>
            </Lien>
          </li>
        ))}
      </ul>
      {total > echeances.length && (
        <p className="m-0 mt-2 text-sm text-texte-discret">
          et {pluriel(total - echeances.length, "autre échéance", "autres échéances")}
        </p>
      )}
    </section>
  );
}

// ── Les échéanciers en retard (Weekly Academy 2026-12-16) ───────────────────
// Toutes sessions confondues, le plus ancien retard d'abord. Chaque ligne ouvre
// l'inscription dans sa session, « Encaisser » déplié.

function PaiementsEnRetard({ inscriptions }: { inscriptions: InscriptionEnRetard[] }) {
  if (inscriptions.length === 0) return null;
  const total = inscriptions.reduce((somme, i) => somme + i.retard.en_retard_cents, 0);
  return (
    <section aria-labelledby="retards-titre">
      <h2 id="retards-titre" className="m-0 mb-1 flex items-baseline gap-2 text-[19px] font-black text-encre">
        Échéanciers en retard <span className="text-sm font-bold text-ton-erreur">{inscriptions.length}</span>
      </h2>
      <p className="m-0 mb-3 text-sm text-texte-discret">
        {euros(total)} attendus. Une relance part 3 jours après l'échéance, puis chaque semaine tant que rien n'arrive.
      </p>
      <ul className={`${carte} m-0 list-none divide-y divide-encre/7 overflow-hidden p-0`} data-testid="echeanciers-en-retard">
        {inscriptions.map((i) => (
          <li key={i.id}>
            <Lien
              url={i.url}
              className={`grid min-h-11 grid-cols-[4.5rem_minmax(0,1fr)] items-baseline gap-x-3 gap-y-1 px-4 py-3 text-encre no-underline hover:bg-survol-liste sm:grid-cols-[5.5rem_minmax(0,1fr)_auto] ${focus}`}
            >
              <span className="text-[15px] font-bold tabular-nums text-ton-erreur">{euros(i.retard.en_retard_cents)}</span>
              <span className="flex min-w-0 flex-col [overflow-wrap:anywhere]">
                <span className="font-bold">{i.nom}</span>
                <span className="inline-flex items-baseline gap-1.5 text-xs text-texte-discret">
                  <span aria-hidden="true" className="inline-block size-2 flex-none translate-y-[-1px] rounded-full" style={{ background: i.couleur }} />
                  {i.session}
                </span>
              </span>
              <span className="col-start-2 flex flex-col text-xs text-texte-discret sm:col-start-3 sm:text-right">
                <span className="font-semibold text-ton-erreur">{depuis(i.retard)}</span>
                <span>{relances(i.retard)}</span>
              </span>
            </Lien>
          </li>
        ))}
      </ul>
    </section>
  );
}

// ── Les sessions ────────────────────────────────────────────────────────────

const GRILLE = "lg:grid-cols-[10.5rem_minmax(0,2.2fr)_8rem_minmax(0,1fr)_minmax(0,1.8fr)]";

function Sessions({ aVenir, passees, ajouter }: { aVenir: SessionAcademy[]; passees: SessionAcademy[]; ajouter: string }) {
  if (aVenir.length === 0 && passees.length === 0) {
    return (
      <section aria-labelledby="sessions-titre" className={`${carte} p-6`}>
        <h2 id="sessions-titre" className="m-0 text-xl font-black text-encre">
          Aucune session pour l'instant
        </h2>
        <p className="mb-4 mt-2 text-encre-douce">Organise la première : elle reprendra le gabarit de l'activité (checklist, prix, formateurs).</p>
        <Lien url={ajouter} className={boutonCreer}>
          <span aria-hidden="true">+</span>Nouvelle activité
        </Lien>
      </section>
    );
  }
  return (
    <section aria-labelledby="sessions-titre" className="flex flex-col gap-3">
      <h2 id="sessions-titre" className="m-0 flex items-baseline gap-2 text-[19px] font-black text-encre">
        Sessions {aVenir.length > 0 && <span className="text-sm font-bold text-texte-discret">{aVenir.length}</span>}
      </h2>
      {aVenir.length > 0 && <ListeSessions sessions={aVenir} />}
      {passees.length > 0 && (
        <details className="group" data-testid="sessions-passees">
          <summary className={`inline-flex min-h-11 cursor-pointer list-none items-center gap-1.5 rounded-lg text-sm font-bold text-texte-discret hover:text-encre [&::-webkit-details-marker]:hidden ${focus}`}>
            <span aria-hidden="true" className="transition group-open:rotate-90">
              ›
            </span>
            {passees.length > 1 ? `Voir les ${passees.length} sessions passées` : "Voir la session passée"}
          </summary>
          <div className="mt-3">
            <ListeSessions sessions={passees} />
          </div>
        </details>
      )}
    </section>
  );
}

export function ListeSessions({ sessions }: { sessions: SessionAcademy[] }) {
  return (
    <div className={`${carte} overflow-hidden`}>
      <div aria-hidden="true" className={`hidden gap-x-4 border-b border-encre/10 bg-fond-vide/80 px-4 py-2 text-xs font-bold uppercase tracking-wide text-texte-discret lg:grid ${GRILLE}`}>
        <span>Dates</span>
        <span>Activité</span>
        <span>Inscrits</span>
        <span>Lieu</span>
        <span>Workflow</span>
      </div>
      <ul className="m-0 list-none divide-y divide-encre/7 p-0">
        {sessions.map((s) => (
          <li key={s.id}>
            <LigneSession s={s} />
          </li>
        ))}
      </ul>
    </div>
  );
}

// One line per place. The API joins them with « · »; a clamp would hide the second
// place when the names are long (a meeting point stands in for a missing location).
function Lieux({ lieu }: { lieu: string | null }) {
  const noms = lieu ? lieu.split(" · ").filter(Boolean) : [];
  if (noms.length === 0) return <span className="min-w-0" />;
  return (
    <span data-testid="session-lieu" className="flex min-w-0 flex-col text-xs text-texte-discret [overflow-wrap:anywhere]">
      {noms.map((nom) => (
        <span key={nom}>{nom}</span>
      ))}
    </span>
  );
}

function LigneSession({ s }: { s: SessionAcademy }) {
  const remplissage = s.capacite ? Math.min(s.inscrits / s.capacite, 1) : null;
  const complet = remplissage !== null && remplissage >= 1;
  return (
    <Lien url={s.url} data-testid="session" className={`grid min-h-11 grid-cols-1 items-center gap-x-4 gap-y-1.5 px-4 py-3 text-encre no-underline hover:bg-survol-liste ${GRILLE} ${focus}`}>
      <span className="text-xs font-bold tabular-nums text-texte-discret">{plageCourte(s.du, s.au) ?? "date à fixer"}</span>
      <span className="flex min-w-0 items-start gap-2.5">
        <span aria-hidden="true" className="mt-1.5 size-2.5 flex-none rounded-full" style={{ background: s.couleur }} />
        <span className="min-w-0">
          <span className="line-clamp-2 block font-bold [overflow-wrap:anywhere]">{s.nom}</span>
          <span className="flex flex-wrap items-center gap-1.5 text-xs text-texte-discret">
            {s.type && <span>{s.type.nom}</span>}
            {s.annulee && <span className="rounded-full bg-tuile-rose px-2 py-0.5 font-bold text-ton-erreur">Annulée</span>}
          </span>
        </span>
      </span>
      <span className="text-xs">
        <span className="flex items-baseline gap-1.5">
          {s.capacite ? (
            <>
              <span className={`font-bold tabular-nums ${complet ? "text-prune" : "text-encre"}`}>
                {s.inscrits} / {s.capacite}
              </span>
              <span className="sr-only"> inscrits</span>
              {complet && <span className="text-prune">complet</span>}
            </>
          ) : (
            <>
              <span className="font-bold tabular-nums text-encre">{s.inscrits}</span>
              <span className="text-texte-discret">{s.inscrits > 1 ? "inscrits" : "inscrit"}, illimité</span>
            </>
          )}
        </span>
        {remplissage !== null && (
          <span aria-hidden="true" className="mt-1 block h-1 w-full max-w-[7rem] overflow-hidden rounded-full bg-tuile-lavande">
            <span className="block h-full rounded-full" style={{ width: `${Math.round(remplissage * 100)}%`, background: complet ? ACCENT : s.couleur }} />
          </span>
        )}
      </span>
      <Lieux lieu={s.lieu} />
      <span className="min-w-0">{s.workflow ? <EtapeDuWorkflow w={s.workflow} /> : <span className="text-xs text-texte-discret">Pas de workflow</span>}</span>
    </Lien>
  );
}

// Les six phases en filets (v1 `_workflow_step`) : faites en vert, la phase en
// cours en sombre, les suivantes vides ; dessous, la phase et la prochaine
// échéance, et ce qui attend quelqu'un en rouge.
const PHASES = ["prepare", "publish", "before", "during", "after", "close"];

function EtapeDuWorkflow({ w }: { w: EtapeWorkflow }) {
  const courante = w.etat === "termine" ? PHASES.length : w.etat === "a_lancer" ? -1 : Math.max(0, PHASES.indexOf(w.phase ?? ""));
  return (
    <span className="block min-w-0 text-xs" data-testid="workflow">
      <span aria-hidden="true" className="flex gap-0.5">
        {PHASES.map((p, i) => (
          <span key={p} className={`h-1.5 w-6 rounded-full ${i < courante ? "bg-vert-action" : i === courante ? "bg-encre" : "bg-tuile-lavande"}`} />
        ))}
      </span>
      <span className="mt-1.5 flex min-w-0 flex-wrap items-baseline gap-x-1.5">
        {w.etat === "a_lancer" ? (
          <span className="text-texte-discret">Workflow à lancer</span>
        ) : w.etat === "termine" ? (
          <span className="text-ton-succes">Workflow terminé</span>
        ) : (
          <>
            <span className="flex-none font-bold text-encre">{w.phase_libelle}</span>
            {w.prochaine && (
              <span className="min-w-0 text-texte-discret [overflow-wrap:anywhere]">
                {w.prochaine.titre}
                {w.prochaine.echeance ? `, ${jourEcheance(w.prochaine.echeance)}` : ""}
              </span>
            )}
            {w.a_traiter > 0 && <span className="flex-none rounded-full bg-tuile-rose px-1.5 font-bold text-ton-erreur">{w.a_traiter} à traiter</span>}
          </>
        )}
      </span>
    </span>
  );
}
