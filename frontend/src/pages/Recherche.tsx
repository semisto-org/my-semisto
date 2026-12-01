import { useRef, useState, type FormEvent } from "react";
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
// focus avec eux.
const OUTILS: [Outil, string][] = [
  ["messages", "Messages"],
  ["todos", "Tâches"],
  ["cards", "Cartes"],
  ["files", "Fichiers"],
  ["events", "Événements"],
  ["checkins", "Check-ins"],
  ["chats", "Chats"],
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

const dateCourte = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric", timeZone: FUSEAU }).format(new Date(iso));

type Etat = { q: string; outil: Outil | null; tri: Tri; periode: Periode };

// L'URL du premier affichage donne l'état de départ.
function depuisUrl(params: URLSearchParams): Etat {
  return {
    q: (params.get("q") ?? "").trim(),
    outil: OUTILS.find(([k]) => k === params.get("outil"))?.[0] ?? null,
    tri: params.get("tri") === "most_recent" ? "most_recent" : "best_match",
    periode: params.get("periode") === "all_time" ? "all_time" : "last_12_months",
  };
}

// L'URL reste partageable, mais on la récrit avec `history.replaceState`, sans
// navigation du routeur : une navigation déclenchée par un geste construit une
// Request dont le signal est refusé sous Node 24 (jsdom + undici), et l'écran
// n'a rien à recharger.
function versUrl(e: Etat) {
  const p = new URLSearchParams(window.location.search);
  for (const [cle, valeur] of [
    ["q", e.q || null],
    ["outil", e.outil],
    ["tri", e.tri === "best_match" ? null : e.tri],
    ["periode", e.periode === "last_12_months" ? null : e.periode],
  ] as const) {
    if (valeur) p.set(cle, valeur);
    else p.delete(cle);
  }
  const chaine = p.toString();
  window.history.replaceState(window.history.state, "", `${window.location.pathname}${chaine ? `?${chaine}` : ""}${window.location.hash}`);
}

export function Recherche() {
  const [params] = useSearchParams();
  const [etat, setEtat] = useState<Etat>(() => depuisUrl(params));
  const { q, outil, tri, periode } = etat;
  const requete = useRecherche(etat);
  const [saisie, setSaisie] = useState(q);
  const titre = useRef<HTMLHeadingElement>(null);

  const regler = (changement: Partial<Etat>) => {
    const suivant = { ...etat, ...changement };
    setEtat(suivant);
    versUrl(suivant);
  };

  // Le focus reste dans le champ : seuls l'état et l'URL changent.
  const soumettre = (e: FormEvent) => {
    e.preventDefault();
    regler({ q: saisie.trim() });
  };

  const donnees = requete.data;
  const plusieursHubs = (donnees?.hubs.length ?? 0) > 1;
  const nomDuHub = (id: number) => (plusieursHubs ? (donnees?.hubs.find((h) => h.id === id)?.name ?? null) : null);
  const resultats = donnees?.resultats ?? [];

  const annonce =
    !q || requete.isPending || requete.isError
      ? ""
      : resultats.length === 0
        ? `Aucun résultat pour « ${q} ».`
        : `${resultats.length} résultat${resultats.length > 1 ? "s" : ""} pour « ${q} ».`;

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
            className="min-h-11 w-full rounded-lg border border-loam-900/15 bg-white px-3 text-[15px] text-loam-900 placeholder:text-loam-500 focus-visible:outline-2 focus-visible:outline-brand-600"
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
          <div role="group" aria-label="Outil" className="flex flex-wrap gap-2">
            <Facette actif={outil === null} onClick={() => regler({ outil: null })}>
              Tous les outils
            </Facette>
            {OUTILS.map(([k, libelle]) => (
              <Facette key={k} actif={outil === k} onClick={() => regler({ outil: k })}>
                {libelle}
              </Facette>
            ))}
          </div>
          <div className="flex flex-wrap gap-x-5 gap-y-2">
            <div role="group" aria-label="Tri" className="flex flex-wrap items-center gap-2">
              <span aria-hidden="true" className="text-sm font-bold text-loam-600">Tri</span>
              {TRIS.map(([v, libelle]) => (
                <Facette key={v} actif={tri === v} onClick={() => regler({ tri: v })}>
                  {libelle}
                </Facette>
              ))}
            </div>
            <div role="group" aria-label="Période" className="flex flex-wrap items-center gap-2">
              <span aria-hidden="true" className="text-sm font-bold text-loam-600">Période</span>
              {PERIODES.map(([v, libelle]) => (
                <Facette key={v} actif={periode === v} onClick={() => regler({ periode: v })}>
                  {libelle}
                </Facette>
              ))}
            </div>
          </div>
        </div>
      )}

      {!q ? (
        <p className="m-0 text-loam-700">Tape un mot pour chercher dans les tâches, messages, documents, fichiers et événements de tous tes hubs.</p>
      ) : requete.isPending ? (
        <p className="m-0 text-loam-600">Recherche en cours…</p>
      ) : requete.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de lancer la recherche.</p>
          <button type="button" onClick={() => void requete.refetch().finally(() => titre.current?.focus())} className={`${bouton} bg-brand-600 px-4 text-white`}>
            Réessayer
          </button>
        </div>
      ) : resultats.length === 0 ? (
        <p className="m-0 text-loam-700 [overflow-wrap:anywhere]">
          Aucun résultat pour «{" "}
          {q}
          {" "}»{outil || periode === "last_12_months" ? " avec ces filtres." : "."}
        </p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0">
          {resultats.map((r) => (
            <Ligne key={r.id} r={r} hub={nomDuHub(r.hub_id)} />
          ))}
        </ul>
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
      className={`inline-flex min-h-11 items-center rounded-full border px-3 text-sm font-bold focus-visible:outline-2 focus-visible:outline-brand-600 ${actif ? "border-brand-600 bg-brand-600 text-white" : "border-loam-900/15 bg-white text-loam-700 hover:text-brand-800"}`}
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
        </a>
      </h2>
      {r.extrait && (
        <p className="m-0 text-sm text-loam-700 [overflow-wrap:anywhere]">
          {r.extrait.map((m, i) =>
            m.trouve ? (
              <mark key={i} className="rounded bg-humus-100 px-0.5 text-loam-900">
                {m.texte}
              </mark>
            ) : (
              <span key={i}>{m.texte}</span>
            ),
          )}
        </p>
      )}
      <p className="m-0 text-xs text-loam-600 [overflow-wrap:anywhere]">
        {r.projet.name}
        {r.contenant && ` · ${r.contenant}`}
        {r.auteur && ` · ${r.auteur}`}
        {" · "}
        <time dateTime={r.date}>{dateCourte(r.date)}</time>
      </p>
    </li>
  );
}
