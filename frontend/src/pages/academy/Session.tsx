import { createContext, useContext, useEffect, useId, useRef, useState, type FormEvent, type ReactNode, type RefObject } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useChangerStatut, useEcheancePayee, useEncaisser, useInscrire, usePageSession, useRelancerAcompte, type Inscription, type PageSession } from "../../api/academySession";
import { plage } from "../../lib/dates";

// La page d'une session Academy, onglet « Inscrit·es », d'après l'écran v1
// `/participant_lists/:id` et la maquette v2 « AcademyParticipants » : l'en-tête
// de la session (parcours, type, dates, lieu, animateur·rices, jauges) et ses
// onglets, puis le bureau des inscriptions : le vivant, « À traiter », la liste
// d'attente, les annulées repliées, avec où en est l'argent de chacun·e.
// Les gestes du quotidien se font sur place (A2b) : inscrire quelqu'un, changer
// un statut, encaisser un paiement, cocher une échéance, relancer l'acompte. Ils
// passent par les points d'API existants et ne s'offrent qu'à qui écrit dans la
// session ; poser ou modifier un échéancier et la fiche ouvrent l'écran v1.
// Après un geste, le focus va là où la ligne se trouve maintenant (elle change
// de groupe avec son statut), jamais dans le vide.
// Pas de texte d'intro sur les pages Academy.

const focus = "focus-visible:outline-2 focus-visible:outline-brand-600";
const bouton = `inline-flex min-h-11 items-center justify-center rounded-full px-4 text-[15px] font-bold no-underline ${focus}`;
const carte = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
const pastille = "inline-flex items-center rounded-full px-2.5 py-0.5 text-xs font-semibold ring-1 ring-inset";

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

const MILLIERS = " ";
// « 1 450 € », « 12,50 € » : les montants comme la v1 (`eur_cents`), sans décimales inutiles.
export function euros(cents: number): string {
  const absolu = Math.abs(Math.round(cents));
  const entier = Math.floor(absolu / 100)
    .toString()
    .replace(/\B(?=(\d{3})+(?!\d))/g, MILLIERS);
  const reste = absolu % 100;
  return `${cents < 0 ? "−" : ""}${entier}${reste ? `,${String(reste).padStart(2, "0")}` : ""} €`;
}

const jourLong = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" }).format(new Date(`${iso.slice(0, 10)}T00:00:00Z`));
const jourCourt = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", timeZone: "UTC" }).format(new Date(`${iso.slice(0, 10)}T00:00:00Z`));

export function dates(du: string | null, au: string | null): string | null {
  if (!du) return null;
  return !au || au === du ? jourLong(du) : plage(du, au);
}

const pluriel = (n: number, un: string, plusieurs: string) => `${n} ${n > 1 ? plusieurs : un}`;

const STATUT: Record<string, string> = {
  confirmed: "bg-success-50 text-success-700 ring-success-100",
  registered: "bg-brand-50 text-brand-600 ring-brand-200",
  waitlist: "bg-humus-50 text-humus-600 ring-humus-200",
  cancelled: "bg-loam-100 text-loam-500 ring-loam-200",
};

const PAIEMENT: Record<string, string> = {
  settled: "bg-success-50 text-success-700 ring-success-100",
  covered: "bg-success-50 text-success-700 ring-success-100",
  partial: "bg-humus-50 text-humus-600 ring-humus-200",
  unpaid: "bg-danger-50 text-danger-700 ring-danger-100",
  refund_due: "bg-danger-50 text-danger-700 ring-danger-100",
  activity_cancelled: "bg-loam-100 text-loam-500 ring-loam-200",
};

const ECHEANCE: Record<string, string> = {
  paid: "bg-success-50 text-success-700 ring-success-100",
  overdue: "bg-danger-50 text-danger-700 ring-danger-100",
  partial: "bg-humus-50 text-humus-600 ring-humus-200",
  upcoming: "bg-loam-50 text-loam-600 ring-loam-200",
};

const PARCOURS: Record<string, string> = {
  preparing: "bg-loam-100 text-loam-600 ring-loam-200",
  done: "bg-loam-100 text-loam-500 ring-loam-200",
  closed: "bg-loam-100 text-loam-500 ring-loam-200",
  open: "bg-brand-50 text-brand-600 ring-brand-200",
  confirmed: "bg-success-50 text-success-700 ring-success-100",
  running: "bg-humus-50 text-humus-600 ring-humus-200",
  cancelled: "bg-danger-50 text-danger-700 ring-danger-100",
};

export function Session() {
  const { id } = useParams();
  const page = usePageSession(id);
  const titre = useRef<HTMLHeadingElement>(null);
  const introuvable = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);
  const nom = page.data?.session.nom;

  return (
    <div className="flex max-w-[1280px] flex-col gap-6">
      <nav aria-label="Fil d'Ariane" className="text-sm text-loam-600">
        <ol className="m-0 flex list-none flex-wrap items-center gap-x-2 p-0">
          <li>
            <Link to="/academy" className={`inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`}>
              Academy
            </Link>
          </li>
          {nom && (
            <>
              <li aria-hidden="true">›</li>
              <li aria-current="page" className="min-w-0 break-words">
                {nom}
              </li>
            </>
          )}
        </ol>
      </nav>

      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-loam-500">
          Chargement de la session…
        </p>
      ) : introuvable || !page.data ? (
        page.isError && !introuvable ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger la session.</p>
            <button type="button" onClick={() => void page.refetch().finally(() => titre.current?.focus())} className={`${bouton} bg-brand-600 text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-loam-700">Cette session est introuvable, ou tu n'y as pas accès.</p>
        )
      ) : (
        <Contenu page={page.data} titre={titre} />
      )}
    </div>
  );
}

// Où remettre le focus après un geste : le bouton « Inscrire quelqu'un », ou une
// ligne (son nom, son bouton d'enregistrement, sa prochaine échéance).
type Cible = "inscrire" | { inscription: number; quoi?: "encaisser" | "echeance" };

// Les gestes, pour les lignes : absents (null) pour qui ne fait que lire.
// `viser(cible, avant)` pose le focus une fois la page relue (`avant` = la page
// d'avant le geste) ; sans `avant`, tout de suite.
type Gestes = {
  listeId: number;
  page: PageSession;
  formulaire: NonNullable<PageSession["formulaire"]>;
  annoncer: (message: string) => void;
  viser: (cible: Cible, avant?: PageSession, depuis?: Element | null) => void;
};
const GestesContexte = createContext<Gestes | null>(null);

function trouverCible(c: Cible): HTMLElement | null {
  const bouton = document.getElementById("bouton-inscrire");
  if (c === "inscrire") return bouton;
  const ligne = document.querySelector<HTMLElement>(`[data-ligne="${c.inscription}"]`);
  if (!ligne) return bouton;
  // Un groupe replié (les annulées) : son résumé, pas une ligne cachée.
  const replie = ligne.closest("details:not([open])");
  if (replie) return replie.querySelector<HTMLElement>("summary");
  const nom = ligne.querySelector<HTMLElement>("[data-nom]");
  if (c.quoi === "encaisser") return ligne.querySelector<HTMLElement>("[data-enregistrer]") ?? nom;
  if (c.quoi === "echeance") return ligne.querySelector<HTMLElement>("[data-marquer-payee]") ?? ligne.querySelector<HTMLElement>("[data-titre-echeancier]") ?? nom;
  return nom;
}

function Contenu({ page, titre }: { page: PageSession; titre: RefObject<HTMLHeadingElement | null> }) {
  const [annonce, setAnnonce] = useState("");
  const [inscrire, setInscrire] = useState(false);
  const [cible, setCible] = useState<{ c: Cible; avant: PageSession | null; depuis: Element | null } | null>(null);
  const minuteur = useRef<number | undefined>(undefined);
  // La région se vide avant chaque annonce : la même phrase deux fois se relit.
  const annoncer = (message: string) => {
    setAnnonce("");
    window.clearTimeout(minuteur.current);
    minuteur.current = window.setTimeout(() => setAnnonce(message), 60);
  };
  useEffect(() => () => window.clearTimeout(minuteur.current), []);
  // Le focus attend la page relue (la ligne a pu changer de groupe). Si la
  // personne va ailleurs entre-temps, on ne le lui reprend pas : la cible tombe.
  useEffect(() => {
    if (!cible) return;
    if (cible.avant !== page) {
      setCible(null);
      const ici = document.activeElement;
      // On ne déplace le focus que s'il est resté sur le geste, ou s'il est tombé
      // (élément retiré) : jamais s'il est parti ailleurs.
      if (ici === cible.depuis || ici === null || ici === document.body || !cible.depuis?.isConnected) trouverCible(cible.c)?.focus();
      return;
    }
    const ailleurs = (e: FocusEvent) => {
      if (e.target !== cible.depuis) setCible(null);
    };
    document.addEventListener("focusin", ailleurs);
    return () => document.removeEventListener("focusin", ailleurs);
  }, [cible, page]);
  const gestes: Gestes | null =
    !page.lecture && page.formulaire
      ? { listeId: page.id, page, formulaire: page.formulaire, annoncer, viser: (c, avant, depuis) => setCible({ c, avant: avant ?? null, depuis: depuis === undefined ? document.activeElement : depuis }) }
      : null;
  const s = page.session;
  const meta = [dates(s.du, s.au), s.lieu, s.animateurs.length ? s.animateurs.join(", ") : null].filter(Boolean) as string[];
  const total = page.resume.inscriptions;

  return (
    <GestesContexte.Provider value={gestes}>
      <p role="status" className="sr-only">
        {annonce}
      </p>
      <header className="flex flex-wrap items-end justify-between gap-x-8 gap-y-4" data-testid="session-entete">
        <div className="min-w-0">
          <div className="mb-2 flex flex-wrap items-center gap-2">
            <span className={`${pastille} ${PARCOURS[s.parcours.cle] ?? PARCOURS.preparing}`} data-testid="parcours">
              {s.parcours.libelle}
            </span>
            {s.type && (
              <a href={s.type.url} className={`inline-flex min-h-11 items-center gap-1.5 text-xs font-bold uppercase tracking-[0.13em] text-loam-500 no-underline hover:text-brand-700 ${focus}`}>
                <span aria-hidden="true" className="h-2 w-2 flex-none rounded-full" style={{ background: s.type.couleur ?? "var(--color-pole-academy)" }} />
                {s.type.nom}
              </a>
            )}
          </div>
          <h1 ref={titre} tabIndex={-1} className="m-0 break-words text-[clamp(1.75rem,5vw,2.5rem)] font-extrabold leading-tight tracking-tight text-encre outline-none">
            {s.nom}
          </h1>
          {meta.length > 0 && <p className="m-0 mt-1 text-loam-600">{meta.join(" · ")}</p>}
        </div>

        {s.jour_j && (
          <a href={s.jour_j} className={`${bouton} w-full bg-brand-600 text-white sm:w-auto`}>
            C'est aujourd'hui : ouvrir le Jour J
          </a>
        )}

        <div className="flex w-full flex-wrap gap-6 sm:w-auto" data-testid="jauges">
          <Jauge
            libelle={page.places.capacite ? `Places prises ${page.places.prises} / ${page.places.capacite}` : `Places prises ${page.places.prises} · illimitées`}
            part={page.places.capacite ? page.places.prises / page.places.capacite : 0}
            couleur="bg-brand-500"
          />
          <Jauge
            libelle={`Encaissé ${euros(page.resume.encaisse_cents)} / ${euros(page.resume.attendu_cents)}`}
            part={page.resume.attendu_cents ? page.resume.encaisse_cents / page.resume.attendu_cents : 0}
            couleur="bg-success-500"
          />
        </div>
      </header>

      {/* Sous md, les onglets défilent, avec un fondu au bord droit pour le dire ; à partir de md, ils passent à la ligne. */}
      <nav aria-label="Pages de la session" className="relative -mt-2 border-b border-loam-200">
        <span aria-hidden="true" className="pointer-events-none absolute inset-y-0 right-0 z-[1] w-8 bg-gradient-to-l from-[var(--color-canevas)] to-transparent md:hidden" />
        <div className="flex items-end gap-x-5 overflow-x-auto pr-8 [scrollbar-width:none] md:flex-wrap md:overflow-visible md:pr-0">
          {page.onglets.map((o) => {
            const actif = o.cle === "inscrits";
            return (
              <Lien
                key={o.cle}
                url={o.url}
                aria-current={actif ? "page" : undefined}
                // Le chiffre de l'onglet se lit séparé du libellé : « Tâches (3) », « Bilan, solde 1 250 € ».
                aria-label={o.solde_cents !== null ? `${o.libelle}, solde ${euros(o.solde_cents)}` : o.compte !== null ? `${o.libelle} (${o.compte})` : undefined}
                className={`-mb-px inline-flex min-h-11 flex-none items-center gap-1.5 border-b-2 text-[15px] no-underline ${focus} ${
                  actif ? "border-brand-600 font-bold text-encre" : "border-transparent text-loam-600 hover:text-brand-700"
                }`}
              >
                {o.libelle}
                {o.solde_cents !== null ? (
                  <span className={`text-sm font-semibold tabular-nums ${o.solde_cents < 0 ? "text-danger-700" : o.solde_cents > 0 ? "text-feuille-600" : "text-loam-400"}`}>
                    {euros(o.solde_cents)}
                  </span>
                ) : (
                  o.compte !== null && (
                    <span className="rounded-full bg-loam-100 px-1.5 text-xs font-semibold tabular-nums text-loam-600">
                      {o.compte}
                    </span>
                  )
                )}
              </Lien>
            );
          })}
          {page.reglages && (
            <a href={page.reglages} className={`-mb-px ml-auto inline-flex min-h-11 flex-none items-center border-b-2 border-transparent text-[15px] text-loam-600 no-underline hover:text-brand-700 ${focus}`}>
              Réglages
            </a>
          )}
        </div>
      </nav>

      <section aria-labelledby="titre-inscrits" className={`${carte} flex flex-col gap-5 p-5 sm:p-6`}>
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div className="min-w-0">
            <h2 id="titre-inscrits" className="m-0 text-xl font-extrabold text-encre">
              Inscrit·es
            </h2>
            <p className="m-0 mt-1 text-sm text-loam-600" data-testid="places">
              {sousTitre(page)}
            </p>
            <Prix page={page} />
          </div>
          {gestes && (
            <button
              id="bouton-inscrire"
              type="button"
              aria-expanded={inscrire}
              aria-controls="formulaire-inscription"
              onClick={() => setInscrire((x) => !x)}
              className={`${bouton} bg-encre text-white`}
            >
              Inscrire quelqu'un
            </button>
          )}
        </div>
        {gestes && inscrire && (
          <FormulaireInscription
            gestes={gestes}
            fermer={(nouvelle, depuis) => {
              setInscrire(false);
              gestes.viser(nouvelle ? { inscription: nouvelle } : "inscrire", nouvelle ? page : undefined, depuis);
            }}
          />
        )}

        {total > 0 && <Resume page={page} />}

        <Groupe titre="Inscriptions" nombre={page.inscriptions.length} lignes={page.inscriptions} vide="Aucun participant pour l'instant." testid="inscriptions" />
        <InscriptionPublique page={page} />
      </section>

      {page.a_traiter.length > 0 && (
        <section aria-labelledby="titre-a-traiter" className={`${carte} flex flex-col gap-3 p-5 sm:p-6`}>
          <div>
            <h2 id="titre-a-traiter" className="m-0 text-lg font-extrabold text-danger-700">
              À traiter <span className="font-semibold text-danger-500">{page.a_traiter.length}</span>
            </h2>
            <p className="m-0 mt-1 text-sm text-loam-600">
              Rien reçu depuis plus de {page.jours_a_traiter} jours : une dernière relance, ou l'annulation depuis la fiche.
            </p>
          </div>
          <Lignes lignes={page.a_traiter} testid="a-traiter" />
        </section>
      )}

      {page.liste_attente.length > 0 && (
        <section aria-labelledby="titre-attente" className={`${carte} flex flex-col gap-3 p-5 sm:p-6`}>
          <h2 id="titre-attente" className="m-0 text-lg font-extrabold text-humus-700">
            Liste d'attente <span className="font-semibold text-humus-500">{page.liste_attente.length}</span>
          </h2>
          <Lignes lignes={page.liste_attente} testid="liste-attente" />
        </section>
      )}

      {page.annulees.length > 0 && <Annulees lignes={page.annulees} />}

      <EmailsAuto page={page} />
    </GestesContexte.Provider>
  );
}

function Jauge({ libelle, part, couleur }: { libelle: string; part: number; couleur: string }) {
  return (
    <div className="min-w-40 grow sm:grow-0">
      <div className="text-xs tabular-nums text-loam-600">{libelle}</div>
      <div aria-hidden="true" className="mt-1 h-1.5 overflow-hidden rounded-full bg-loam-100">
        <span className={`block h-full rounded-full ${couleur}`} style={{ width: `${Math.round(Math.min(Math.max(part, 0), 1) * 100)}%` }} />
      </div>
    </div>
  );
}

// « 5 inscriptions · 3 places prises sur 8 · 5 places libres · 1 en attente d'acompte · 9 au 10 janvier 2027 »
function sousTitre(page: PageSession): string {
  const p = page.places;
  const morceaux = [page.resume.inscriptions === 0 ? "Aucune inscription" : pluriel(page.resume.inscriptions, "inscription", "inscriptions")];
  if (p.capacite) {
    morceaux.push(p.prises === 0 ? `Aucune place prise sur ${p.capacite}` : `${pluriel(p.prises, "place prise", "places prises")} sur ${p.capacite}`);
    morceaux.push(p.libres === 0 ? "Complet" : pluriel(p.libres ?? 0, "place libre", "places libres"));
  } else {
    morceaux.push("places illimitées");
  }
  if (p.en_attente_acompte > 0) morceaux.push(`${p.en_attente_acompte} en attente d'acompte`);
  return morceaux.join(" · ");
}

function Prix({ page }: { page: PageSession }) {
  const p = page.prix;
  const morceaux: string[] = [];
  if (p.base_cents !== null) {
    morceaux.push(euros(p.base_cents));
    if (p.acompte_cents) morceaux.push(`acompte ${euros(p.acompte_cents)}`);
    if (p.tva) morceaux.push(`TVA ${String(p.tva).replace(".", ",")} %`);
    if (p.autres_tarifs > 0) morceaux.push(pluriel(p.autres_tarifs, "autre tarif", "autres tarifs"));
    if (p.packs > 0) morceaux.push(pluriel(p.packs, "pack", "packs"));
  }
  return (
    <p className="m-0 mt-1 flex flex-wrap items-center gap-x-2 text-sm text-loam-600" data-testid="prix">
      <span>{p.base_cents === null ? "Pas encore de prix" : morceaux.join(" · ")}</span>
      {p.modifier && (
        <a href={p.modifier} className={`inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`}>
          {p.base_cents === null ? "Fixer le prix" : "Modifier le prix"}
        </a>
      )}
    </p>
  );
}

// Le bandeau v1 : les chiffres qui déclenchent une action.
function Resume({ page }: { page: PageSession }) {
  const r = page.resume;
  const reste =
    r.reste_partiel || r.reste_sans_paiement
      ? [r.reste_partiel ? pluriel(r.reste_partiel, "acompte reçu", "acomptes reçus") : null, r.reste_sans_paiement ? `${r.reste_sans_paiement} sans paiement` : null]
          .filter(Boolean)
          .join(" · ")
      : null;
  const cellule = "flex flex-col gap-1 bg-white px-5 py-4";
  const etiquette = "text-xs font-bold uppercase tracking-[0.08em] text-loam-500";
  return (
    <div className="grid gap-px overflow-hidden rounded-2xl border border-loam-200/70 bg-loam-200/60 sm:grid-cols-3" data-testid="resume">
      <div className={cellule}>
        <span className={etiquette}>Confirmé·es</span>
        <span className="flex flex-wrap items-baseline gap-2">
          <span className="text-2xl font-bold tabular-nums text-encre">{r.confirmees}</span>
          {r.a_confirmer > 0 && <span className="text-sm text-loam-500">+ {r.a_confirmer} à confirmer</span>}
        </span>
        {r.liste_attente > 0 && <span className="text-xs text-humus-700">{r.liste_attente} en liste d'attente</span>}
      </div>
      <div className={cellule}>
        <span className={etiquette}>Encaissé</span>
        <span className="flex flex-wrap items-baseline gap-x-2">
          <span className="text-2xl font-bold tabular-nums text-encre">{euros(r.encaisse_cents)}</span>
          {r.attendu_cents > 0 && <span className="text-sm text-loam-500">sur {euros(r.attendu_cents)} attendus</span>}
        </span>
      </div>
      <div className={cellule}>
        <span className={etiquette}>Reste à encaisser</span>
        {page.session.annulee ? (
          <>
            {/* La v1 met un tiret cadratin ; pas de tiret cadratin en v2 : un tiret demi-cadratin, tu le lis « rien ». */}
            <span className="text-2xl font-bold text-loam-400">
              <span aria-hidden="true">–</span>
              <span className="sr-only">Rien</span>
            </span>
            <span className="text-xs text-loam-600">Activité annulée : rien à encaisser</span>
          </>
        ) : reste ? (
          <>
            <span className="text-2xl font-bold tabular-nums text-danger-700">{euros(r.reste_cents)}</span>
            <span className="text-xs text-loam-600">{reste}</span>
          </>
        ) : (
          <>
            <span className="text-2xl font-bold text-success-700" aria-hidden="true">
              ✓
            </span>
            <span className="text-xs text-loam-600">Tout le monde a soldé</span>
          </>
        )}
      </div>
    </div>
  );
}

function Groupe({ titre, nombre, lignes, vide, testid }: { titre: string; nombre: number; lignes: Inscription[]; vide: string; testid: string }) {
  return (
    <div className="flex flex-col gap-2">
      <h3 className="m-0 text-sm font-bold uppercase tracking-wide text-loam-500">
        {titre} <span className="font-normal text-loam-400">{nombre}</span>
      </h3>
      {lignes.length === 0 ? <p className="m-0 text-loam-600">{vide}</p> : <Lignes lignes={lignes} testid={testid} />}
    </div>
  );
}

function Lignes({ lignes, testid }: { lignes: Inscription[]; testid: string }) {
  return (
    <ul className="m-0 list-none divide-y divide-loam-100 rounded-2xl border border-loam-200/70 p-0" data-testid={testid}>
      {lignes.map((l) => (
        <Ligne key={l.id} l={l} />
      ))}
    </ul>
  );
}

const iconeLien = `inline-flex h-11 w-11 flex-none items-center justify-center rounded-full text-loam-500 hover:bg-loam-100 hover:text-brand-700 ${focus}`;

// Une ligne du bureau des inscriptions v1 : QUI, OÙ EN EST L'INSCRIPTION, OÙ EN EST L'ARGENT.
function Ligne({ l }: { l: Inscription }) {
  const p = l.paiement;
  const gestes = useContext(GestesContexte);
  const [encaisser, setEncaisser] = useState(false);
  const panneau = useId();
  return (
    <li className="flex flex-col gap-1 px-4 py-2" data-testid="inscrit" data-ligne={l.id}>
      <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
        <div className="flex min-w-0 grow basis-56 flex-col">
          <div className="flex min-w-0 flex-wrap items-center gap-x-1">
            <a href={l.fiche} data-nom className={`inline-flex min-h-11 min-w-0 items-center break-words font-bold text-encre no-underline hover:text-brand-700 hover:underline ${focus}`}>
              {l.nom}
            </a>
            {l.email && (
              <a href={`mailto:${l.email}`} className={iconeLien} aria-label={`Écrire à ${l.email}`} title={l.email}>
                <svg aria-hidden="true" viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
                  <path d="M4 6h16v12H4zM4 7l8 6 8-6" />
                </svg>
              </a>
            )}
            {l.telephone && (
              <a href={`tel:${l.telephone.replace(/[^+0-9]/g, "")}`} className={iconeLien} aria-label={`Appeler le ${l.telephone}`} title={l.telephone}>
                <svg aria-hidden="true" viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
                  <path d="M5 4h4l2 5-2.5 1.5a11 11 0 0 0 5 5L15 13l5 2v4a1 1 0 0 1-1 1A16 16 0 0 1 4 5a1 1 0 0 1 1-1" />
                </svg>
              </a>
            )}
          </div>
          {(l.tarif || l.promo || l.covoiturage || l.photos) && (
            <div className="flex flex-wrap items-center gap-x-3 gap-y-0.5 text-xs text-loam-500">
              {l.tarif && <span>{l.tarif}</span>}
              {l.promo && (
                <span className="font-semibold text-humus-700">
                  Code {l.promo.code} · −{euros(l.promo.remise_cents)} <span className="font-normal text-loam-500">(au lieu de {euros(l.promo.avant_cents)})</span>
                </span>
              )}
              {l.covoiturage && <span>Covoiturage : {l.covoiturage.libelle.toLowerCase()}{l.covoiturage.depart ? ` (${l.covoiturage.depart})` : ""}</span>}
              {l.photos && <span>Accepte d'être photographié·e</span>}
            </div>
          )}
          {l.reponse && (
            // La réponse se lit en entier en ouvrant, avec la question posée.
            <details className="group/rep mt-0.5 text-xs text-loam-600" data-testid="reponse">
              <summary className={`flex min-h-11 cursor-pointer list-none items-center italic [&::-webkit-details-marker]:hidden ${focus}`}>
                <span className="line-clamp-2 group-open/rep:hidden">« {l.reponse} »</span>
                <span className="hidden not-italic font-semibold text-brand-700 underline group-open/rep:inline">Replier la réponse</span>
                <span className="sr-only group-open/rep:hidden"> (ouvrir pour lire la réponse entière)</span>
              </summary>
              {l.question && <p className="m-0 font-semibold not-italic text-loam-700">{l.question}</p>}
              <p className="m-0 italic">« {l.reponse} »</p>
            </details>
          )}
        </div>

        <div className="flex flex-wrap items-center gap-1.5">
          {gestes ? (
            <ChoixStatut l={l} gestes={gestes} />
          ) : (
            l.statut !== "registered" && <span className={`${pastille} ${STATUT[l.statut] ?? STATUT.registered}`}>{l.statut_libelle}</span>
          )}
          {p.echeance_en_retard && <span className={`${pastille} ${PAIEMENT.unpaid}`}>Échéance en retard</span>}
          {p.libelle && (
            <span className={`${pastille} ${PAIEMENT[p.etat] ?? PAIEMENT.unpaid}`} data-testid="etat-paiement">
              {p.libelle}
              {p.attente_jours !== null && <span className="ml-1 font-normal">{" "}{attente(p.attente_jours)}</span>}
            </span>
          )}
          {p.place_liberee && (
            <span className="text-xs text-loam-500">Place libérée (plus de 24 h sans acompte : le formulaire public la propose à quelqu'un d'autre)</span>
          )}
        </div>

        <div className="w-full flex-none text-left text-sm tabular-nums sm:w-32 sm:text-right" data-testid="montants">
          {(p.du_cents > 0 || p.paye_cents > 0) && (
            <>
              <span className={`font-bold ${p.etat === "settled" ? "text-success-700" : "text-encre"}`}>{euros(p.paye_cents)}</span>
              {p.du_cents > 0 && <span className="text-loam-500"> / {euros(p.du_cents)}</span>}
            </>
          )}
        </div>
        {gestes && (
          <button
            type="button"
            aria-expanded={encaisser}
            aria-controls={panneau}
            onClick={() => setEncaisser((x) => !x)}
            aria-label={`Encaisser pour ${l.nom}`}
            className={`${bouton} flex-none border border-loam-900/15 bg-white text-sm text-brand-700`}
          >
            Encaisser
          </button>
        )}
      </div>

      {l.echeancier && (
        <div className="flex flex-wrap items-center gap-1.5 pb-1 text-xs text-loam-500" data-testid="echeancier">
          <span>Échéancier</span>
          {l.echeancier.echeances.map((e) => (
            <span key={e.id} className={`rounded px-1.5 py-0.5 tabular-nums ring-1 ring-inset ${ECHEANCE[e.etat] ?? ECHEANCE.upcoming}`}>
              {e.etat === "paid" && <span aria-hidden="true">✓ </span>}
              {e.libelle ? `${e.libelle} ` : ""}
              {euros(e.montant_cents)}
              {e.echeance ? ` · ${jourCourt(e.echeance)}` : ""}
              {/* L'état se lit en toutes lettres, pas seulement à la couleur ; « payée » reste porté par la coche. */}
              {e.etat === "paid" ? <span className="sr-only"> ({e.etat_libelle})</span> : e.etat !== "upcoming" ? <span className="font-semibold"> ({e.etat_libelle})</span> : <span className="sr-only"> ({e.etat_libelle})</span>}
            </span>
          ))}
          {l.echeancier.reste_cents > 0 && (
            <span>
              reste <span className="font-semibold tabular-nums text-loam-600">{euros(l.echeancier.reste_cents)}</span>
            </span>
          )}
        </div>
      )}
      {gestes && encaisser && <Encaisser id={panneau} l={l} gestes={gestes} />}
    </li>
  );
}

const attente = (jours: number) => (jours === 0 ? "depuis aujourd'hui" : jours === 1 ? "depuis 1 jour" : `depuis ${jours} jours`);

function InscriptionPublique({ page }: { page: PageSession }) {
  const i = page.inscription_publique;
  const [copie, setCopie] = useState<"" | "ok" | "echec">("");
  const copier = async () => {
    try {
      await navigator.clipboard.writeText(i.lien ?? "");
      setCopie("ok");
    } catch {
      setCopie("echec");
    }
  };
  return (
    <div className="flex flex-col gap-2 rounded-2xl bg-loam-50 px-4 py-3" data-testid="inscription-publique">
      <div className="flex flex-wrap items-center gap-2">
        <span className="text-sm font-bold text-loam-700">Lien d'inscription</span>
        <span className={`${pastille} ${i.mode === "open" ? "bg-success-50 text-success-700 ring-success-100" : "bg-loam-100 text-loam-600 ring-loam-200"}`}>{i.mode_libelle}</span>
      </div>
      {i.lien && i.apercu ? (
        <div className="flex flex-wrap items-center gap-2">
          <label className="sr-only" htmlFor="lien-inscription">
            Lien d'inscription publique
          </label>
          <input id="lien-inscription" type="text" readOnly value={i.lien} onFocus={(e) => e.currentTarget.select()} className={`min-h-11 min-w-0 grow rounded-xl border border-loam-200 bg-white px-3 font-mono text-xs ${focus}`} />
          <button type="button" onClick={() => void copier()} className={`${bouton} bg-encre text-white`}>
            {copie === "ok" ? "Lien copié" : "Copier le lien"}
          </button>
          <a href={i.apercu} target="_blank" rel="noopener" className={`${bouton} border border-loam-900/15 bg-white text-brand-700`}>
            Aperçu
          </a>
          <p role="status" className={copie === "echec" ? "m-0 basis-full text-xs font-semibold text-danger-700" : "sr-only"}>
            {copie === "ok" ? "Lien copié." : copie === "echec" ? "Le lien n'a pas pu être copié : sélectionne-le dans le champ." : ""}
          </p>
        </div>
      ) : (
        <p className="m-0 text-xs text-loam-600">Passe le mode d'inscription à « Ouverte » dans les Réglages pour obtenir un lien public.</p>
      )}
    </div>
  );
}

function Annulees({ lignes }: { lignes: Inscription[] }) {
  const aRembourser = lignes.filter((l) => l.paiement.etat === "refund_due").length;
  return (
    <details className={`${carte} group p-5 sm:p-6`} data-testid="annulees">
      <summary className={`flex min-h-11 cursor-pointer list-none flex-wrap items-center gap-2 font-bold text-loam-600 hover:text-brand-700 ${focus} [&::-webkit-details-marker]:hidden`}>
        <span aria-hidden="true" className="transition group-open:rotate-90">›</span>
        {lignes.length === 1 ? "1 inscription annulée" : `${lignes.length} inscriptions annulées`}
        {aRembourser > 0 && <span className={`${pastille} ${PAIEMENT.refund_due}`}>{aRembourser} à rembourser</span>}
      </summary>
      <div className="mt-3">
        <Lignes lignes={lignes} testid="liste-annulees" />
      </div>
    </details>
  );
}

function EmailsAuto({ page }: { page: PageSession }) {
  const e = page.emails_auto;
  return (
    <div className="flex flex-wrap items-center gap-2 text-sm text-loam-600" data-testid="emails-auto">
      <span className="font-bold text-loam-700">Partira tout seul :</span>
      {e.prevus.length ? (
        e.prevus.map((m) => (
          <span key={`${m.genre}-${m.date}`} className="rounded-md border border-dashed border-loam-300 px-2 py-0.5 text-xs">
            {m.libelle} · {jourCourt(m.date)}
          </span>
        ))
      ) : (
        <span>Aucun e-mail automatique prévu pour l'instant.</span>
      )}
      <a href={e.url} className={`ml-auto inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`}>
        Voir les e-mails
      </a>
    </div>
  );
}

// Le message d'un refus de l'API, en français. Les codes nommés d'abord.
function messageErreur(e: unknown): string {
  if (e instanceof ApiError) {
    if (e.code === "participant_already_registered") return "Cette personne est déjà inscrite à la session.";
    if (e.code === "read_only_project") return "Tu ne fais que lire cette session : ce geste ne t'est pas ouvert.";
    if (e.code === "already_paid") return "Cette échéance est déjà payée.";
    if (e.code === "nothing_to_remind") return "Rien à relancer : l'acompte est reçu, ou il n'y a pas d'adresse e-mail.";
    if (e.code === "deposit_reminder_already_today") return "Une relance est déjà partie aujourd'hui pour cette inscription.";
    if (e.status === 404) return "Cette inscription est introuvable, ou tu n'y as pas accès.";
    const messages = (e.details.error as { messages?: string[] } | undefined)?.messages;
    if (messages?.length) return messages.join(" ");
  }
  return "Le geste n'a pas abouti. Réessaie dans un instant.";
}

const champ = `min-h-11 w-full rounded-xl border border-loam-300 bg-white px-3 text-[15px] text-encre ${focus}`;
const etiquetteChamp = "flex min-w-0 flex-col gap-1 text-sm font-semibold text-loam-700";

// « Inscrire quelqu'un à la main », comme la v1 : prénom, nom, e-mail, tarif
// (sans liste quand il n'y en a qu'un), statut. La personne du hub est retrouvée
// par son e-mail, ou créée (`Participant.register_manually!`).
function FormulaireInscription({ gestes, fermer }: { gestes: Gestes; fermer: (nouvelle?: number, depuis?: Element | null) => void }) {
  const inscrire = useInscrire(gestes.listeId);
  const tarifs = gestes.formulaire.tarifs;
  const [prenom, setPrenom] = useState("");
  const [nom, setNom] = useState("");
  const [email, setEmail] = useState("");
  const [tarif, setTarif] = useState<string>(tarifs[0] ? String(tarifs[0].id) : "");
  const [statut, setStatut] = useState("registered");

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (inscrire.isPending) return;
    const depuis = document.activeElement;
    inscrire.mutate(
      { first_name: prenom.trim(), last_name: nom.trim(), email: email.trim(), participant_category_id: tarif ? Number(tarif) : null, status: statut },
      {
        onSuccess: (r) => {
          gestes.annoncer(`${[prenom.trim(), nom.trim()].filter(Boolean).join(" ") || email.trim()} est inscrit·e.`);
          fermer(r.participant.recording_id, depuis);
        },
      },
    );
  };

  return (
    <form id="formulaire-inscription" onSubmit={envoyer} className="flex flex-col gap-3 rounded-2xl border border-loam-200/70 bg-loam-50 p-4" aria-label="Inscrire quelqu'un à la main">
      <p className="m-0 text-sm text-loam-600">L'inscription en ligne passe par le lien public, plus bas.</p>
      <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-5">
        <label className={etiquetteChamp}>
          Prénom
          <input value={prenom} onChange={(e) => setPrenom(e.target.value)} className={champ} autoComplete="off" />
        </label>
        <label className={etiquetteChamp}>
          Nom
          <input value={nom} onChange={(e) => setNom(e.target.value)} className={champ} autoComplete="off" />
        </label>
        <label className={etiquetteChamp}>
          E-mail
          <input type="email" required value={email} onChange={(e) => setEmail(e.target.value)} className={champ} autoComplete="off" />
        </label>
        {tarifs.length > 1 && (
          <label className={etiquetteChamp}>
            Tarif
            <select value={tarif} onChange={(e) => setTarif(e.target.value)} className={champ}>
              {tarifs.map((t) => (
                <option key={t.id} value={t.id}>
                  {t.libelle}
                </option>
              ))}
            </select>
          </label>
        )}
        <label className={etiquetteChamp}>
          Statut
          <select value={statut} onChange={(e) => setStatut(e.target.value)} className={champ}>
            {gestes.formulaire.statuts.map((st) => (
              <option key={st.cle} value={st.cle}>
                {st.libelle}
              </option>
            ))}
          </select>
        </label>
      </div>
      {inscrire.isError && (
        <p role="alert" className="m-0 text-sm font-semibold text-danger-700">
          {messageErreur(inscrire.error)}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={inscrire.isPending || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
          {inscrire.isPending ? "Inscription…" : "Inscrire"}
        </button>
        <button type="button" onClick={() => fermer()} className={`${bouton} border border-loam-900/15 bg-white text-loam-700`}>
          Annuler
        </button>
      </div>
    </form>
  );
}

// Le statut se change sur la ligne (la v1 le changeait sur la fiche). Choisir
// dans la liste n'enregistre rien : « Changer » enregistre, et « Annulé·e »
// demande une confirmation (WCAG 3.2.2 : une flèche ne doit rien déclencher).
function ChoixStatut({ l, gestes }: { l: Inscription; gestes: Gestes }) {
  const changer = useChangerStatut(gestes.listeId);
  const id = useId();
  const [choix, setChoix] = useState<string>(l.statut);
  const [confirmer, setConfirmer] = useState(false);
  const liste = useRef<HTMLSelectElement>(null);
  const oui = useRef<HTMLButtonElement>(null);
  useEffect(() => setChoix(l.statut), [l.statut]);
  useEffect(() => {
    if (confirmer) oui.current?.focus();
  }, [confirmer]);
  const libelle = (cle: string) => gestes.formulaire.statuts.find((x) => x.cle === cle)?.libelle ?? cle;

  const appliquer = () => {
    if (changer.isPending) return;
    const avant = gestes.page;
    const statut = choix;
    // « Oui, annuler » va disparaître : le focus passe d'abord à la liste.
    if (confirmer) liste.current?.focus();
    const depuis = document.activeElement;
    setConfirmer(false);
    changer.mutate(
      { id: l.id, status: statut },
      {
        onSuccess: () => {
          gestes.annoncer(`${l.nom} : ${libelle(statut)}.`);
          gestes.viser({ inscription: l.id }, avant, depuis);
        },
      },
    );
  };

  return (
    <span className="inline-flex flex-col items-end gap-1">
      <span className="inline-flex flex-wrap items-center justify-end gap-1.5">
        <label htmlFor={id} className="sr-only">
          Statut de {l.nom}
        </label>
        <select
          id={id}
          ref={liste}
          value={choix}
          aria-disabled={changer.isPending || undefined}
          onChange={(e) => {
            if (changer.isPending) return;
            setChoix(e.target.value);
            setConfirmer(false);
          }}
          className={`min-h-11 rounded-full border-0 py-0 pl-3 pr-8 text-xs font-semibold ring-1 ring-inset ${STATUT[choix] ?? STATUT.registered} ${focus}`}
          data-testid="statut"
        >
          {gestes.formulaire.statuts.map((st) => (
            <option key={st.cle} value={st.cle}>
              {st.libelle}
            </option>
          ))}
        </select>
        {choix !== l.statut && !confirmer && (
          <button
            type="button"
            aria-disabled={changer.isPending || undefined}
            aria-label={`Changer le statut de ${l.nom} en ${libelle(choix)}`}
            onClick={() => (choix === "cancelled" ? setConfirmer(true) : appliquer())}
            className={`${bouton} bg-encre px-3 text-sm text-white aria-disabled:opacity-60`}
          >
            {changer.isPending ? "Changement…" : "Changer"}
          </button>
        )}
      </span>
      {confirmer && (
        <span role="group" aria-label={`Annuler l'inscription de ${l.nom}`} className="flex flex-wrap items-center justify-end gap-1.5 text-sm text-loam-700">
          <span>Annuler l'inscription de {l.nom} ?</span>
          <button ref={oui} type="button" onClick={appliquer} className={`${bouton} bg-danger-700 px-3 text-sm text-white`}>
            Oui, annuler
          </button>
          <button
            type="button"
            onClick={() => {
              setConfirmer(false);
              setChoix(l.statut);
              liste.current?.focus();
            }}
            className={`${bouton} border border-loam-900/15 bg-white px-3 text-sm text-loam-700`}
          >
            Garder
          </button>
        </span>
      )}
      {changer.isError && (
        <span role="alert" className="mt-1 text-xs font-semibold text-danger-700">
          {messageErreur(changer.error)}
        </span>
      )}
    </span>
  );
}

// « Encaisser » de la v1 : un paiement déjà reçu (virement, liquide), ou en
// attente ; et les échéances de l'échéancier à cocher une à une.
function Encaisser({ id, l, gestes }: { id: string; l: Inscription; gestes: Gestes }) {
  const encaisser = useEncaisser(gestes.listeId);
  const echeance = useEcheancePayee(gestes.listeId);
  const relancer = useRelancerAcompte(gestes.listeId);
  const champMontant = useRef<HTMLInputElement>(null);
  const idErreur = useId();
  const reste = Math.max(l.paiement.du_cents - l.paiement.paye_cents, 0);
  const [montant, setMontant] = useState(reste ? String(reste / 100).replace(".", ",") : "");
  const [genre, setGenre] = useState("full");
  const [recu, setRecu] = useState(true);
  const [erreurMontant, setErreurMontant] = useState(false);
  const aCocher = l.echeancier?.echeances.filter((e) => !e.payee) ?? [];

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (encaisser.isPending) return;
    const cents = Math.round(Number(montant.replace(/\s/g, "").replace(",", ".")) * 100);
    if (!Number.isFinite(cents) || cents <= 0) {
      setErreurMontant(true);
      champMontant.current?.focus();
      return;
    }
    setErreurMontant(false);
    const avant = gestes.page;
    const depuis = document.activeElement;
    encaisser.mutate(
      { participantId: l.participant_id, montantCents: cents, genre, recu },
      {
        onSuccess: () => {
          gestes.annoncer(`${euros(cents)} ${recu ? "encaissés" : "en attente"} pour ${l.nom}.`);
          gestes.viser({ inscription: l.id, quoi: "encaisser" }, avant, depuis);
        },
      },
    );
  };

  return (
    <div id={id} className="mb-2 grid gap-4 rounded-2xl border border-loam-200/70 bg-loam-50 p-4 sm:grid-cols-2" data-testid="encaisser">
      <form onSubmit={envoyer} className="flex flex-col gap-3" aria-label={`Encoder un paiement pour ${l.nom}`}>
        <p className="m-0 text-sm font-bold text-loam-700">Encoder un paiement reçu</p>
        <p className="m-0 text-xs text-loam-600">Un paiement déjà reçu (virement, liquide). Pour faire payer en ligne, passe par la fiche.</p>
        <div className="flex flex-wrap items-end gap-2">
          <label className={`${etiquetteChamp} w-32`}>
            Montant (€)
            <input
              ref={champMontant}
              inputMode="decimal"
              value={montant}
              onChange={(e) => setMontant(e.target.value)}
              aria-invalid={erreurMontant || undefined}
              aria-describedby={erreurMontant ? idErreur : undefined}
              className={champ}
            />
          </label>
          <label className={`${etiquetteChamp} w-36`}>
            Genre
            <select value={genre} onChange={(e) => setGenre(e.target.value)} className={champ}>
              {gestes.formulaire.genres_paiement.map((g) => (
                <option key={g.cle} value={g.cle}>
                  {g.libelle}
                </option>
              ))}
            </select>
          </label>
          <label className="inline-flex min-h-11 items-center gap-2 text-sm text-loam-700">
            <input type="checkbox" checked={recu} onChange={(e) => setRecu(e.target.checked)} className="h-5 w-5" />
            Déjà reçu
          </label>
        </div>
        {erreurMontant && (
          <p id={idErreur} role="alert" className="m-0 text-sm font-semibold text-danger-700">
            Indique un montant plus grand que zéro.
          </p>
        )}
        {encaisser.isError && (
          <p role="alert" className="m-0 text-sm font-semibold text-danger-700">
            {messageErreur(encaisser.error)}
          </p>
        )}
        <button type="submit" data-enregistrer aria-disabled={encaisser.isPending || undefined} className={`${bouton} self-start bg-brand-600 text-white aria-disabled:opacity-60`}>
          {encaisser.isPending ? "Enregistrement…" : "Enregistrer le paiement"}
        </button>
      </form>

      <div className="flex flex-col gap-4">
        {l.paiement.attente_jours !== null && (
          <div className="flex flex-col gap-1" data-testid="relance">
            <p className="m-0 text-sm font-bold text-loam-700">Relancer l'acompte</p>
            <p className="m-0 text-xs text-loam-600">Envoie tout de suite la relance d'acompte, avec le lien de paiement. Une seule par jour et par personne.</p>
            <button
              type="button"
              aria-disabled={relancer.isPending || undefined}
              aria-label={`Relancer l'acompte de ${l.nom}`}
              onClick={() => {
                if (relancer.isPending) return;
                relancer.mutate({ inscriptionId: l.id }, { onSuccess: (r) => gestes.annoncer(`Relance envoyée à ${r.sent_to}.`) });
              }}
              className={`${bouton} self-start border border-loam-900/15 bg-white text-sm text-brand-700 aria-disabled:opacity-60`}
            >
              {relancer.isPending ? "Envoi…" : "Relancer l'acompte"}
            </button>
            {relancer.isError && (
              <p role="alert" className="m-0 text-sm font-semibold text-danger-700">
                {messageErreur(relancer.error)}
              </p>
            )}
          </div>
        )}

      {l.echeancier && (
        <div className="flex flex-col gap-2">
          <p data-titre-echeancier tabIndex={-1} className="m-0 text-sm font-bold text-loam-700 outline-none">
            Échéancier
          </p>
          {aCocher.length === 0 ? (
            <p className="m-0 text-xs text-loam-600">Toutes les échéances sont payées.</p>
          ) : (
            <ul className="m-0 flex list-none flex-col gap-1 p-0">
              {aCocher.map((e) => (
                <li key={e.id} className="flex flex-wrap items-center justify-between gap-2 text-sm">
                  <span className="tabular-nums">
                    {e.libelle ? `${e.libelle} · ` : ""}
                    {euros(e.montant_cents)}
                    {e.echeance ? ` · ${jourCourt(e.echeance)}` : ""} <span className="text-loam-500">({e.etat_libelle})</span>
                  </span>
                  <button
                    type="button"
                    data-marquer-payee
                    aria-disabled={echeance.isPending || undefined}
                    aria-label={`Marquer payée l'échéance de ${euros(e.montant_cents)}`}
                    onClick={() => {
                      if (echeance.isPending) return;
                      const avant = gestes.page;
                      const depuis = document.activeElement;
                      echeance.mutate(
                        { inscriptionId: l.id, echeanceId: e.id },
                        {
                          onSuccess: () => {
                            gestes.annoncer(`Échéance de ${euros(e.montant_cents)} marquée payée pour ${l.nom}.`);
                            gestes.viser({ inscription: l.id, quoi: "echeance" }, avant, depuis);
                          },
                        },
                      );
                    }}
                    className={`${bouton} border border-loam-900/15 bg-white text-sm text-brand-700 aria-disabled:opacity-60`}
                  >
                    Marquer payée
                  </button>
                </li>
              ))}
            </ul>
          )}
          {echeance.isError && (
            <p role="alert" className="m-0 text-sm font-semibold text-danger-700">
              {messageErreur(echeance.error)}
            </p>
          )}
        </div>
      )}

        {/* Poser ou modifier un échéancier reste dans l'écran v1, la ligne dépliée. */}
        <a href={l.encaisser_v1} className={`inline-flex min-h-11 items-center self-start text-sm font-bold text-brand-700 underline ${focus}`}>
          {l.echeancier ? "Modifier l'échéancier" : "Poser un échéancier"}
        </a>
      </div>
    </div>
  );
}
