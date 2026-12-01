import { useEffect, useRef, useState, type FormEvent } from "react";
import { useSearchParams } from "react-router";
import { useRecherche, type Outil, type Periode, type Resultat, type Tri } from "../api/mySearch";
import { FUSEAU } from "../lib/dates";
import { ouvrirRecording } from "../lib/v1";

// La recherche v2 : tous mes hubs réunis, la même portée que l'écran v1 hub par
// hub (app/models/recherche_personnelle.rb). La requête vit dans l'URL (`?q=`),
// avec les facettes simples de la v1 : outil, tri, période. Chaque résultat
// ouvre l'élément dans la v1 par la porte /ouvrir, qui pose son hub.

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-lg px-3 text-[15px] font-bold focus-visible:outline-2 focus-visible:outline-brand-600";
const pastille = "rounded-full px-2 py-0.5 text-xs font-bold";

// Les outils de la v1 (SearchController::TOOL_FACETS). Écrits ici et non lus
// dans la réponse : les boutons restent en place pendant le chargement, et le
// focus avec eux. « Chats » attend que les conversations soient portées.
const OUTILS: [Outil, string][] = [
  ["messages", "Messages"],
  ["todos", "Tâches"],
  ["cards", "Cartes"],
  ["files", "Fichiers"],
  ["events", "Événements"],
  ["checkins", "Check-ins"],
  ["comments", "Commentaires"],
];

const TRIS: [Tri, string][] = [
  ["best_match", "Pertinence"],
  ["most_recent", "Plus récents"],
];
const PERIODES: [Periode, string][] = [
  ["last_12_months", "12 mois"],
  ["all_time", "Tout"],
];

const fmt = (options: Intl.DateTimeFormatOptions) => new Intl.DateTimeFormat("fr-BE", { timeZone: FUSEAU, ...options });
const jourMois = fmt({ day: "numeric", month: "short" });
const heures = fmt({ hour: "2-digit", minute: "2-digit", hourCycle: "h23" });
const jourLong = fmt({ day: "numeric", month: "long", year: "numeric" });

// Comme la v1 (« %d %b %Hh%M ») : « 20 nov. 14h05 ».
export function dateHeure(iso: string): string {
  const parties = heures.formatToParts(new Date(iso));
  const h = parties.find((p) => p.type === "hour")?.value ?? "";
  const m = parties.find((p) => p.type === "minute")?.value ?? "";
  return `${jourMois.format(new Date(iso))} ${h}h${m}`;
}

// L'heure d'un événement, comme la v1 : début, ou date longue et journée entière.
function quand(e: NonNullable<Resultat["evenement"]>): string | null {
  if (!e.debut) return null;
  return e.toute_la_journee ? `${jourLong.format(new Date(e.debut))} · Toute la journée` : dateHeure(e.debut);
}

// La requête et les facettes vivent dans l'URL : chaque recherche ajoute une
// entrée à l'historique, comme le formulaire GET de la v1 (le bouton retour
// ramène à la recherche précédente).
export function Recherche() {
  const [params, setParams] = useSearchParams();
  const q = (params.get("q") ?? "").trim();
  const outil = OUTILS.find(([k]) => k === params.get("outil"))?.[0] ?? null;
  const tri: Tri = params.get("tri") === "most_recent" ? "most_recent" : "best_match";
  const periode: Periode = params.get("periode") === "all_time" ? "all_time" : "last_12_months";
  const requete = useRecherche({ q, outil, tri, periode });
  const [saisie, setSaisie] = useState(q);
  const [echecs, setEchecs] = useState(0);
  // Pendant une relance, la requête repasse « en attente » (TanStack Query v5,
  // sans données) : on garde l'alerte et son bouton en place, focus compris.
  const [relance, setRelance] = useState(false);
  const [reglages, setReglages] = useState(false);
  const titre = useRef<HTMLHeadingElement>(null);
  const reessayer = useRef<HTMLButtonElement>(null);

  // L'URL change (retour arrière, lien) : le champ suit.
  useEffect(() => setSaisie(q), [q]);
  // Une autre recherche repart de zéro : l'échec d'avant ne la concerne pas.
  useEffect(() => setEchecs(0), [q, outil, tri, periode]);

  const regler = (cle: string, valeur: string | null) => {
    const suivant = new URLSearchParams(params);
    if (valeur) suivant.set(cle, valeur);
    else suivant.delete(cle);
    setParams(suivant);
  };

  // Le focus reste dans le champ : seule l'URL change.
  const soumettre = (e: FormEvent) => {
    e.preventDefault();
    regler("q", saisie.trim() || null);
  };

  // « Réessayer » : le focus va au titre si la recherche aboutit, reste sur le
  // bouton si elle échoue encore (et le message le dit).
  const relancer = () => {
    if (relance) return;
    setRelance(true);
    void requete.refetch().then((r) => {
      setRelance(false);
      if (r.isError) {
        setEchecs((n) => n + 1);
        reessayer.current?.focus();
      } else {
        setEchecs(0);
        titre.current?.focus();
      }
    });
  };

  const donnees = requete.data;
  const plusieursHubs = (donnees?.hubs.length ?? 0) > 1;
  const nomDuHub = (id: number) => (plusieursHubs ? (donnees?.hubs.find((h) => h.id === id)?.name ?? null) : null);
  const resultats = donnees?.resultats ?? [];
  const cite = `«\u00a0${q}\u00a0»`;

  const annonce =
    !q || requete.isPending || requete.isError
      ? ""
      : resultats.length === 0
        ? `Aucun résultat pour ${cite}.`
        : donnees?.tronque
          ? `${resultats.length} premiers résultats pour ${cite}, précise ta recherche.`
          : `${resultats.length} résultat${resultats.length > 1 ? "s" : ""} pour ${cite}.`;

  return (
    <div className="flex max-w-[960px] flex-col gap-5 pb-10">
      <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-brand-600 focus:outline-none">
        Recherche
      </h1>

      <form role="search" onSubmit={soumettre} className="flex flex-wrap items-end gap-2">
        <label className="flex min-w-0 flex-1 basis-60 flex-col gap-1">
          <span className="text-sm font-bold text-loam-700">Chercher dans tous tes hubs</span>
          <input
            type="search"
            name="q"
            // Arriver sur l'écran, c'est vouloir taper.
            autoFocus
            value={saisie}
            onChange={(e) => setSaisie(e.target.value)}
            placeholder="Une tâche, un message, un document…"
            className="min-h-11 w-full rounded-lg border border-loam-900/15 bg-white px-3 text-base text-loam-900 placeholder:text-loam-500 sm:text-[15px] focus-visible:outline-2 focus-visible:outline-brand-600"
          />
        </label>
        <button type="submit" className={`${bouton} bg-brand-600 px-4 text-white`}>
          Chercher
        </button>
      </form>

      <p role="status" className="sr-only">
        {annonce}
      </p>

      {q && (
        <div className="flex flex-col gap-3">
          {/* Sous sm, les outils tiennent sur une ligne qui défile. */}
          <div role="group" aria-label="Outil" className="-mx-4 flex gap-2 overflow-x-auto px-4 pb-1 sm:mx-0 sm:flex-wrap sm:overflow-visible sm:px-0 sm:pb-0">
            <Facette actif={outil === null} onClick={() => regler("outil", null)}>
              Tous les outils
            </Facette>
            {OUTILS.map(([k, libelle]) => (
              <Facette key={k} actif={outil === k} onClick={() => regler("outil", k)}>
                {libelle}
              </Facette>
            ))}
          </div>
          <button
            type="button"
            aria-expanded={reglages}
            aria-controls="reglages-recherche"
            onClick={() => setReglages((o) => !o)}
            className={`${bouton} self-start gap-2 px-0 text-brand-700 sm:hidden`}
          >
            <span aria-hidden="true" className={`transition-transform ${reglages ? "rotate-90" : ""}`}>›</span>
            Tri et période{"\u00a0"}: {TRIS.find(([v]) => v === tri)?.[1]} · {PERIODES.find(([v]) => v === periode)?.[1]}
          </button>
          <div id="reglages-recherche" className={`${reglages ? "flex" : "hidden"} flex-wrap gap-x-5 gap-y-2 sm:flex`}>
            <div role="group" aria-label="Tri" className="flex flex-wrap items-center gap-2">
              <span aria-hidden="true" className="text-sm font-bold text-loam-600">Tri</span>
              {TRIS.map(([v, libelle]) => (
                <Facette key={v} actif={tri === v} onClick={() => regler("tri", v === "best_match" ? null : v)}>
                  {libelle}
                </Facette>
              ))}
            </div>
            <div role="group" aria-label="Période" className="flex flex-wrap items-center gap-2">
              <span aria-hidden="true" className="text-sm font-bold text-loam-600">Période</span>
              {PERIODES.map(([v, libelle]) => (
                <Facette key={v} actif={periode === v} onClick={() => regler("periode", v === "last_12_months" ? null : v)}>
                  {libelle}
                </Facette>
              ))}
            </div>
          </div>
        </div>
      )}

      {!q ? (
        <p className="m-0 text-loam-700">Tape un mot pour chercher dans les tâches, messages, documents, fichiers et événements de tous tes hubs.</p>
      ) : requete.isPending && !relance ? (
        <p className="m-0 text-loam-600">Recherche en cours…</p>
      ) : requete.isError || relance ? (
        <div role="alert" aria-busy={relance} className="flex flex-wrap items-center gap-3">
          <p className="m-0">
            {relance
              ? "Recherche en cours…"
              : echecs > 0
                ? "La recherche échoue encore. Réessaie dans un moment."
                : "Impossible de lancer la recherche."}
          </p>
          <button
            ref={reessayer}
            type="button"
            aria-disabled={relance}
            onClick={relancer}
            className={`${bouton} bg-brand-600 px-4 text-white aria-disabled:cursor-wait`}
          >
            Réessayer
          </button>
        </div>
      ) : resultats.length === 0 ? (
        <div className="flex flex-wrap items-center gap-3">
          <p className="m-0 text-loam-700 [overflow-wrap:anywhere]">
            Aucun résultat pour «{"\u00a0"}
            {q}
            {"\u00a0"}»{outil || periode === "last_12_months" ? " avec ces filtres." : "."}
          </p>
          {periode === "last_12_months" && (
            <button type="button" onClick={() => regler("periode", "all_time")} className={`${bouton} border border-loam-900/15 bg-white text-brand-700`}>
              Chercher sur toute la période
            </button>
          )}
        </div>
      ) : (
        <>
          <ul className="m-0 flex list-none flex-col gap-2 p-0">
            {resultats.map((r) => (
              <Ligne key={r.id} r={r} hub={nomDuHub(r.hub_id)} />
            ))}
          </ul>
          {donnees?.tronque && <p className="m-0 text-sm text-loam-700">{resultats.length} premiers résultats, précise ta recherche.</p>}
        </>
      )}
    </div>
  );
}

function Facette({ actif, onClick, children }: { actif: boolean; onClick: () => void; children: React.ReactNode }) {
  return (
    <button
      type="button"
      aria-pressed={actif}
      onClick={onClick}
      className={`inline-flex min-h-11 flex-none items-center whitespace-nowrap rounded-full border px-3 text-sm font-bold focus-visible:outline-2 focus-visible:outline-brand-600 ${actif ? "border-brand-600 bg-brand-600 text-white" : "border-loam-900/15 bg-white text-loam-700 hover:text-brand-800"}`}
    >
      {children}
    </button>
  );
}

function Ligne({ r, hub }: { r: Resultat; hub: string | null }) {
  return (
    <li className="relative flex flex-col gap-1 rounded-xl border border-loam-900/10 bg-white px-4 py-3 shadow-sm">
      <p className="m-0 flex flex-wrap items-center gap-2">
        <span className={`${pastille} bg-loam-100 text-loam-700`}>{r.type_label}</span>
        {hub && <span className={`${pastille} bg-feuille-500/15 text-feuille-700`}>{hub}</span>}
        {r.annule && <span className={`${pastille} bg-loam-100 uppercase tracking-wide text-loam-600`}>Annulé</span>}
      </p>
      <h2 className="m-0 text-base font-bold leading-snug [overflow-wrap:anywhere]">
        <a
          href={ouvrirRecording(r.id)}
          className={`no-underline after:absolute after:inset-0 after:rounded-xl after:content-[''] hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:outline-brand-600 ${r.annule ? "text-loam-600 line-through" : "text-loam-900"}`}
        >
          {r.title || "Sans titre"}
          {r.annule && <span className="sr-only"> (annulé)</span>}
        </a>
      </h2>
      {r.extrait && (
        <p className="m-0 text-sm text-loam-700 [overflow-wrap:anywhere]">
          {r.extrait.map((m, i) =>
            m.trouve ? (
              <mark key={i} className="rounded bg-humus-100 px-0.5 font-bold text-loam-900">
                {m.texte}
              </mark>
            ) : (
              <span key={i}>{m.texte}</span>
            ),
          )}
        </p>
      )}
      {r.evenement && quand(r.evenement) && <p className="m-0 text-sm text-loam-700">{quand(r.evenement)}</p>}
      {r.tache && (
        <p className="m-0 text-sm text-loam-700 [overflow-wrap:anywhere]">
          <span aria-hidden="true" className={r.tache.faite ? "text-feuille-700" : "text-loam-500"}>
            {r.tache.faite ? "✓" : "○"}{" "}
          </span>
          {r.tache.faite ? "Faite" : "À faire"}
          {r.tache.assignes.length > 0 && ` · ${r.tache.assignes.join(", ")}`}
        </p>
      )}
      <p className="m-0 text-xs text-loam-600 [overflow-wrap:anywhere]">
        {r.projet.name}
        {r.contenant && ` · ${r.contenant}`}
        {r.auteur && ` · ${r.auteur}`}
        {" · "}
        <time dateTime={r.date}>{dateHeure(r.date)}</time>
      </p>
    </li>
  );
}
