import { useCallback, useEffect, useRef, useState, type PointerEvent as PointerReact } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  useCollineDuProjet,
  lienDeLInstantane,
  useEnregistrerMiseAJour,
  useSuivreListe,
  type CollineDuProjet,
  type Instantane,
  type ListeColline,
  type Notification,
  type PointColline,
} from "../../api/projectHillChart";
import { ilYa, jourDe } from "../../lib/dates";
import { useDefilerVersLeHash } from "../../lib/defilerVersLeHash";
import { type EditeurHandle } from "../messagerie/EditeurRiche";
import { corpsRiche } from "./FilDuRecording";
import { ChoixNotification, Corps, bouton, boutonSecondaire, carte, focus } from "./ecriture";

// Le Hill Chart d'un projet (v1 hill_charts + le tableau de bord de todosets/show) :
// la colline des listes suivies avec son pager d'instantanés, « Mettre à jour »
// (glisser les points ou les régler au clavier, une note, « qui est prévenu »),
// l'historique daté, et les réglages (quelles listes sont suivies).

const READ_ONLY = "Tu lis ce projet sans pouvoir y écrire.";
const primaire = `${bouton} bg-brand-600 text-white aria-disabled:opacity-60`;

// La courbe de la v1 (HillChartsHelper) : smoothstep, plate aux deux bouts.
export function hauteurColline(position: number): number {
  const p = Math.min(100, Math.max(0, position));
  const t = (p <= 50 ? p : 100 - p) / 50;
  return 3 * t ** 2 - 2 * t ** 3;
}
const yColline = (position: number) => 48 - hauteurColline(position) * 44;
const COURBE = Array.from({ length: 51 }, (_, i) => `${i * 2},${yColline(i * 2).toFixed(2)}`).join(" ");

type PointDessine = { id: number; position: number; label: string; couleur: string };

export function Colline({
  points,
  compact = false,
  onDeplacer,
}: {
  points: PointDessine[];
  compact?: boolean;
  onDeplacer?: (id: number, position: number) => void;
}) {
  const piste = useRef<HTMLDivElement>(null);
  const deplacer = (e: PointerReact<HTMLElement>, id: number) => {
    if (!onDeplacer || !piste.current) return;
    const r = piste.current.getBoundingClientRect();
    if (r.width === 0) return;
    onDeplacer(id, Math.round(Math.min(100, Math.max(0, ((e.clientX - r.left) / r.width) * 100))));
  };
  return (
    <div className={`relative w-full ${compact ? "pt-1" : "pt-8"}`}>
      <div ref={piste} className={`relative w-full ${compact ? "h-20" : "h-40 sm:h-44"}`} data-testid="hill-plot">
        <svg viewBox="0 0 100 54" preserveAspectRatio="none" className="absolute inset-0 h-full w-full text-loam-300" aria-hidden="true">
          <line x1="0" y1="48" x2="100" y2="48" stroke="currentColor" strokeWidth="1" vectorEffect="non-scaling-stroke" />
          <line x1="50" y1="5" x2="50" y2="48" stroke="currentColor" strokeWidth="1" strokeDasharray="4 4" vectorEffect="non-scaling-stroke" />
          <polyline points={COURBE} fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" vectorEffect="non-scaling-stroke" />
        </svg>
        {points.map((pt) => {
          const p = Math.min(100, Math.max(0, pt.position));
          const top = `${((yColline(p) / 54) * 100).toFixed(3)}%`;
          const ancre = p < 20 ? "translate-x-0 items-start" : p > 80 ? "-translate-x-full items-end" : "-translate-x-1/2 items-center";
          return (
            <div key={pt.id}>
              {!compact && (
                <div className={`pointer-events-none absolute flex -translate-y-full flex-col ${ancre}`} style={{ left: `${p}%`, top }}>
                  <span className="max-w-36 truncate text-xs font-medium text-loam-700">{pt.label}</span>
                  <span className="h-2.5 w-px bg-loam-300" aria-hidden="true" />
                </div>
              )}
              <span
                data-testid="hill-dot"
                data-position={p}
                title={pt.label}
                aria-hidden="true"
                onPointerDown={
                  onDeplacer
                    ? (e) => {
                        e.currentTarget.setPointerCapture?.(e.pointerId);
                        deplacer(e, pt.id);
                      }
                    : undefined
                }
                onPointerMove={onDeplacer ? (e) => e.buttons === 1 && deplacer(e, pt.id) : undefined}
                className={`absolute block -translate-x-1/2 -translate-y-1/2 rounded-full ring-2 ring-white ${compact ? "h-2.5 w-2.5" : "h-3.5 w-3.5"} ${onDeplacer ? "cursor-grab touch-none" : ""}`}
                style={{ left: `${p}%`, top, backgroundColor: pt.couleur }}
              />
            </div>
          );
        })}
      </div>
      {!compact && (
        <div className="mt-1 flex justify-around text-xs text-loam-600" aria-hidden="true">
          <span>On défriche les inconnues</span>
          <span>On met en œuvre</span>
        </div>
      )}
    </div>
  );
}

const enPoints = (l: ListeColline[]): PointDessine[] => l.map((x) => ({ id: x.id, position: x.position, label: x.title, couleur: x.couleur }));
const depuisInstantane = (pts: PointColline[]): PointDessine[] => pts.map((x) => ({ id: x.liste_id, position: x.position, label: x.title, couleur: x.couleur }));

export function CollinePage() {
  const { id = "" } = useParams();
  const valide = /^[1-9]\d*$/.test(id);
  const requete = useCollineDuProjet(valide ? id : "");
  const titre = useRef<HTMLHeadingElement>(null);
  const donnees = requete.data;
  const introuvable = !valide || (requete.error instanceof ApiError && [403, 404].includes(requete.error.status));
  const [annonce, setAnnonce] = useState("");
  const minuteur = useRef<number | undefined>(undefined);
  const annoncer = useCallback((t: string) => {
    setAnnonce("");
    window.clearTimeout(minuteur.current);
    minuteur.current = window.setTimeout(() => setAnnonce(t), 50);
  }, []);
  useEffect(() => () => window.clearTimeout(minuteur.current), []);
  const pret = Boolean(donnees) || introuvable || requete.isError;
  const pose = useRef(false);
  useEffect(() => {
    if (!pret || pose.current) return;
    pose.current = true;
    titre.current?.focus();
  }, [pret]);
  // `#colline-reglages` (redirection de `hill_charts#settings`) : le contenu se
  // charge après coup ; on défile jusqu'aux réglages quand ils sont là.
  useDefilerVersLeHash(pret);

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link to={valide ? `/projets/${id}/taches` : "/projets"} className={`inline-flex min-h-11 items-center gap-1 font-bold text-brand-700 no-underline hover:underline ${focus}`}>
          <span aria-hidden="true">←</span>
          {donnees ? donnees.todoset.title : "Tâches"}
        </Link>
        {donnees && <span className="min-w-0 text-loam-600 [overflow-wrap:anywhere]">{donnees.projet.name}</span>}
      </nav>
      <p role="status" className="sr-only">
        {annonce}
      </p>
      <h1 ref={titre} tabIndex={-1} className="m-0 text-2xl font-black text-brand-600 focus:outline-none">
        {introuvable ? "Hill Chart introuvable" : "Hill Chart"}
      </h1>
      {introuvable ? (
        <p className="m-0 text-loam-700">
          Ce Hill Chart est introuvable, ou tu n'y as pas accès.{" "}
          <Link to="/projets" className={`font-bold text-brand-700 underline ${focus}`}>
            Voir mes projets
          </Link>
        </p>
      ) : donnees ? (
        <Page donnees={donnees} projetId={id} titre={titre} annoncer={annoncer} />
      ) : requete.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger le Hill Chart.</p>
          <button type="button" onClick={() => void requete.refetch().finally(() => titre.current?.focus())} className={`${bouton} bg-brand-600 text-white`}>
            Réessayer
          </button>
        </div>
      ) : (
        <p role="status" className="m-0 text-loam-500">
          Chargement du Hill Chart…
        </p>
      )}
    </div>
  );
}

function Page({ donnees, projetId, titre, annoncer }: { donnees: CollineDuProjet; projetId: string; titre: React.RefObject<HTMLHeadingElement | null>; annoncer: (t: string) => void }) {
  const { listes, instantanes, projet } = donnees;
  const suivies = listes.filter((l) => l.suivie);
  const [composer, setComposer] = useState(false);
  const [rang, setRang] = useState(0);
  const boutonMaj = useRef<HTMLButtonElement>(null);
  const instantane: Instantane | undefined = instantanes[rang];
  const dernier = instantanes[0];
  const perime = dernier && Date.now() - new Date(dernier.created_at).getTime() > 7 * 24 * 3600 * 1000;
  const lecture = projet.read_only;

  return (
    <>
      {lecture && (
        <p role="note" className="m-0 text-sm text-loam-700">
          {READ_ONLY}
        </p>
      )}
      <section aria-label="La colline" className={`${carte} flex flex-col gap-3`}>
        {suivies.length === 0 ? (
          <p className="m-0 text-loam-700" data-testid="hill-vide">
            Aucune liste n'est suivie sur la colline. Choisis les listes à suivre plus bas{lecture ? "." : ", puis mets la colline à jour."}
          </p>
        ) : composer ? (
          <Composeur
            donnees={donnees}
            projetId={projetId}
            onFini={(dit) => {
              setComposer(false);
              setRang(0);
              if (dit) annoncer(dit);
              window.setTimeout(() => (dit ? titre.current : boutonMaj.current)?.focus(), 0);
            }}
          />
        ) : (
          <>
            {instantane && (
              <div className="text-sm font-bold text-loam-800" data-testid="hill-author">
                {instantane.auteur?.name ?? "Quelqu'un"}
              </div>
            )}
            {perime && rang === 0 && (
              <p role="status" className="m-0 rounded-lg border border-humus-200 bg-humus-50 px-3 py-2 text-sm text-humus-800" data-testid="hill-stale-toast">
                Cela fait un moment que la colline n'a pas été mise à jour.
              </p>
            )}
            <Colline points={rang === 0 || !instantane ? enPoints(suivies) : depuisInstantane(instantane.points)} />
            <div className="flex flex-wrap items-center gap-3">
              {!lecture && (
                <button ref={boutonMaj} type="button" onClick={() => setComposer(true)} className={boutonSecondaire}>
                  Mettre à jour
                </button>
              )}
              <p className="m-0 min-w-0 flex-1 text-center text-xs text-loam-600" data-testid="hill-statut">
                {instantane ? `Mis à jour ${ilYa(instantane.created_at)}` : "Pas encore de mise à jour"}
              </p>
              {instantanes.length > 0 && (
                <div className="inline-flex items-center text-sm text-loam-700" data-testid="hill-pager-nav">
                  <button type="button" aria-label="Mise à jour plus récente" aria-disabled={rang === 0 || undefined} onClick={() => rang > 0 && setRang(rang - 1)} className={`inline-flex min-h-11 min-w-11 items-center justify-center aria-disabled:opacity-40 ${focus}`}>
                    ‹
                  </button>
                  <span aria-live="polite">
                    {rang + 1}/{instantanes.length}
                  </span>
                  <button type="button" aria-label="Mise à jour plus ancienne" aria-disabled={rang >= instantanes.length - 1 || undefined} onClick={() => rang < instantanes.length - 1 && setRang(rang + 1)} className={`inline-flex min-h-11 min-w-11 items-center justify-center aria-disabled:opacity-40 ${focus}`}>
                    ›
                  </button>
                </div>
              )}
            </div>
            {instantane?.note_html && <div className={corpsRiche} dangerouslySetInnerHTML={{ __html: instantane.note_html }} />}
          </>
        )}
      </section>

      <Reglages donnees={donnees} projetId={projetId} annoncer={annoncer} />
      <Historique instantanes={instantanes} projetId={projetId} annoncer={annoncer} />
    </>
  );
}

function Composeur({ donnees, projetId, onFini }: { donnees: CollineDuProjet; projetId: string; onFini: (annonce?: string) => void }) {
  const suivies = donnees.listes.filter((l) => l.suivie);
  const [positions, setPositions] = useState<Record<number, number>>(() => Object.fromEntries(suivies.map((l) => [l.id, l.position])));
  const [mode, setMode] = useState<Notification>("subscribers");
  const [choisis, setChoisis] = useState<number[]>([]);
  const [erreur, setErreur] = useState("");
  const editeur = useRef<EditeurHandle>(null);
  const enregistrer = useEnregistrerMiseAJour(projetId);
  const ids = "colline-maj";
  const consigne = useRef<HTMLParagraphElement>(null);
  useEffect(() => consigne.current?.focus(), []);
  const regler = (id: number, p: number) => setPositions((x) => ({ ...x, [id]: Math.min(100, Math.max(0, p)) }));

  const envoyer = () => {
    if (enregistrer.isPending) return;
    setErreur("");
    enregistrer.mutate(
      {
        hubId: donnees.projet.hub_id,
        positions: Object.fromEntries(Object.entries(positions).map(([k, v]) => [k, v])),
        note: editeur.current?.html() ?? "",
        notify: mode,
        notifyUserIds: mode === "selected" ? choisis : [],
      },
      {
        onSuccess: () => onFini("Mise à jour du Hill Chart enregistrée."),
        onError: (e) => setErreur(e instanceof ApiError && e.code === "read_only_project" ? READ_ONLY : e instanceof ApiError && e.code === "impersonation_refused" ? "Ce geste est refusé pendant une prise d'identité." : "L'enregistrement a échoué. Réessaie."),
      },
    );
  };

  return (
    <div className="flex flex-col gap-4" data-testid="hill-composer">
      <p ref={consigne} tabIndex={-1} className="m-0 text-sm text-loam-700 focus:outline-none">Glisse les points sur la colline, ou règle chaque position avec le curseur.</p>
      <div className="touch-none select-none">
        <Colline points={suivies.map((l) => ({ id: l.id, position: positions[l.id] ?? l.position, label: l.title, couleur: l.couleur }))} onDeplacer={regler} />
      </div>
      <ul className="m-0 flex list-none flex-col gap-1 p-0">
        {suivies.map((l) => (
          <li key={l.id} className="flex min-h-11 items-center gap-3">
            <span className="h-3.5 w-3.5 flex-none rounded-full" style={{ backgroundColor: l.couleur }} aria-hidden="true" />
            <label htmlFor={`${ids}-pos-${l.id}`} className="min-w-0 flex-1 truncate text-sm font-bold text-loam-800">
              {l.title}
            </label>
            <input
              id={`${ids}-pos-${l.id}`}
              type="range"
              min={0}
              max={100}
              value={positions[l.id] ?? l.position}
              aria-valuetext={`${positions[l.id] ?? l.position} sur 100`}
              onChange={(e) => regler(l.id, Number(e.target.value))}
              className={`h-11 w-40 flex-none sm:w-64 ${focus}`}
            />
          </li>
        ))}
      </ul>
      <Corps ids={ids} editeur={editeur} initial="" libelle="Ajouter des précisions sur ces changements" />
      <ChoixNotification ids={ids} abonnes={donnees.abonnes} personnes={donnees.personnes} mode={mode} setMode={setMode} choisis={choisis} setChoisis={setChoisis} />
      {erreur && (
        <p role="alert" className="m-0 text-sm font-bold text-red-700">
          {erreur}
        </p>
      )}
      <div className="flex flex-wrap items-center gap-3">
        <button type="button" onClick={envoyer} aria-disabled={enregistrer.isPending || undefined} className={primaire}>
          {enregistrer.isPending ? "Enregistrement…" : "Enregistrer cette mise à jour"}
        </button>
        <button type="button" onClick={() => onFini()} className={boutonSecondaire}>
          Annuler
        </button>
      </div>
    </div>
  );
}

function Reglages({ donnees, projetId, annoncer }: { donnees: CollineDuProjet; projetId: string; annoncer: (t: string) => void }) {
  const suivre = useSuivreListe(projetId);
  const [erreur, setErreur] = useState("");
  const lecture = donnees.projet.read_only;
  const geste = (l: ListeColline) => {
    if (suivre.isPending) return;
    setErreur("");
    suivre.mutate(
      { hubId: donnees.projet.hub_id, listeId: l.id, suivre: !l.suivie },
      {
        onSuccess: () => {
          annoncer(l.suivie ? `La liste « ${l.title} » n'est plus suivie.` : `La liste « ${l.title} » est suivie sur la colline.`);
          window.setTimeout(() => document.getElementById(`colline-suivi-${l.id}`)?.focus(), 0);
        },
        onError: (e) => setErreur(e instanceof ApiError && e.code === "read_only_project" ? READ_ONLY : "Le geste a échoué. Réessaie."),
      },
    );
  };
  return (
    <section aria-labelledby="colline-reglages" className="flex flex-col gap-2">
      <h2 id="colline-reglages" tabIndex={-1} className="m-0 rounded text-lg font-bold text-loam-900 focus:outline-2 focus:outline-offset-2 focus:outline-brand-600">
        Listes suivies
      </h2>
      <p className="m-0 text-sm text-loam-700">Seules les listes suivies apparaissent sur la colline.</p>
      {donnees.listes.length === 0 ? (
        <p className="m-0 text-loam-700" data-testid="hill-reglages-vide">
          Ce projet n'a pas encore de liste de tâches.
        </p>
      ) : (
        <ul className="m-0 flex max-w-2xl list-none flex-col divide-y divide-loam-100 p-0" data-testid="hill-settings-lists">
          {donnees.listes.map((l) => (
            <li key={l.id} className="flex flex-wrap items-center gap-3 py-1">
              <span className={`h-3.5 w-3.5 flex-none rounded-full ${l.suivie ? "" : "bg-loam-200"}`} style={l.suivie ? { backgroundColor: l.couleur } : undefined} aria-hidden="true" />
              <span className="min-w-0 flex-1 truncate text-sm font-bold text-loam-800">{l.title}</span>
              <span className="text-xs text-loam-600">{l.suivie ? "Suivie" : "Non suivie"}</span>
              {!lecture && (
                <button
                  id={`colline-suivi-${l.id}`}
                  type="button"
                  onClick={() => geste(l)}
                  aria-label={`${l.suivie ? "Ne plus suivre" : "Suivre"} la liste ${l.title}`}
                  aria-disabled={suivre.isPending || undefined}
                  className={boutonSecondaire}
                >
                  {l.suivie ? "Ne plus suivre" : "Suivre"}
                </button>
              )}
            </li>
          ))}
        </ul>
      )}
      {erreur && (
        <p role="alert" className="m-0 text-sm font-bold text-red-700">
          {erreur}
        </p>
      )}
    </section>
  );
}

const jourEnClair = (iso: string) => {
  const t = new Intl.DateTimeFormat("fr-BE", { weekday: "long", day: "numeric", month: "long", year: "numeric", timeZone: "Europe/Brussels" }).format(new Date(iso.length === 10 ? `${iso}T12:00:00` : iso));
  return t.charAt(0).toUpperCase() + t.slice(1);
};
const heureCourte = (iso: string) => new Intl.DateTimeFormat("fr-BE", { hour: "2-digit", minute: "2-digit", timeZone: "Europe/Brussels" }).format(new Date(iso));

// « Copier le lien » du ••• de chaque entrée de la v1 : l'adresse de la page de discussion de la mise à jour.
function copierLeLien(projetId: string, instantaneId: number, annoncer: (t: string) => void) {
  const adresse = `${window.location.origin}/app${lienDeLInstantane(projetId, instantaneId)}`;
  void navigator.clipboard?.writeText(adresse).then(
    () => annoncer("Lien copié."),
    () => annoncer("Le lien n'a pas pu être copié : copie-le à la main."),
  );
}

function Historique({ instantanes, projetId, annoncer }: { instantanes: Instantane[]; projetId: string; annoncer: (t: string) => void }) {
  const jours = new Map<string, Instantane[]>();
  for (const s of instantanes) jours.set(jourDe(s.created_at), [...(jours.get(jourDe(s.created_at)) ?? []), s]);
  return (
    <section aria-labelledby="colline-historique" className="flex flex-col gap-3">
      <h2 id="colline-historique" className="m-0 text-lg font-bold text-loam-900">
        Historique de la progression
      </h2>
      {instantanes.length === 0 ? (
        <p className="m-0 text-loam-700" data-testid="hill-historique-vide">
          Aucune mise à jour pour l'instant.
        </p>
      ) : (
        [...jours.entries()].map(([jour, liste]) => (
          <section key={jour} aria-label={jourEnClair(jour)} className="flex flex-col gap-2">
            <h3 className="m-0 text-sm font-bold uppercase tracking-wide text-loam-600">{jourEnClair(jour)}</h3>
            {liste.map((s) => (
              <article key={s.id} data-testid="hill-history-entry" className={`${carte} flex flex-col gap-2`}>
                <p className="m-0 text-xs text-loam-700">
                  <span className="font-bold text-loam-900">{s.auteur?.name ?? "Quelqu'un"}</span> · {heureCourte(s.created_at)}
                </p>
                {s.points.length > 0 && <Colline points={depuisInstantane(s.points)} compact />}
                {s.note_html && <div className={corpsRiche} dangerouslySetInnerHTML={{ __html: s.note_html }} />}
                <p className="m-0 flex flex-wrap items-center gap-x-4 text-sm">
                  <Link to={lienDeLInstantane(projetId, s.id)} className={`inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`}>
                    Discuter{s.commentaires > 0 ? ` (${s.commentaires} ${s.commentaires > 1 ? "commentaires" : "commentaire"})` : ""}
                  </Link>
                  <button type="button" onClick={() => copierLeLien(projetId, s.id, annoncer)} className={`inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`}>
                    Copier le lien<span className="sr-only"> de la mise à jour de {heureCourte(s.created_at)}</span>
                  </button>
                </p>
              </article>
            ))}
          </section>
        ))
      )}
    </section>
  );
}
