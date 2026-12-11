import { useEffect, useRef, useState, type FormEvent, type KeyboardEvent } from "react";
import { Link, useSearchParams } from "react-router";
import { useRecherche, type Conversation, type Outil, type Periode, type Resultat, type Segment, type Tri } from "../api/mySearch";
import { FUSEAU } from "../lib/dates";
import { ouvrirProjet, ouvrirRecording } from "../lib/v1";
import { Avatar } from "../ui/Avatar";
import { ListeCherchable } from "../ui/ListeCherchable";

// La recherche v2 : tous mes hubs réunis (ou un seul), la même portée que l'écran v1 hub
// par hub (app/models/recherche_personnelle.rb). La requête et les filtres vivent dans
// l'URL (`?q=`, `outil`, `tri`, `periode`, `personne`, `sans_chats`, `archives`,
// `projets`, `hub`), comme les paramètres de la page v1. Quatre sections, comme elle :
// projets, contenus, conversations (chat et messages directs), contacts. Chaque
// contenu s'ouvre dans la v1 par la porte /ouvrir, qui pose son hub ; chaque
// conversation, dans la Messagerie, sur le message trouvé.

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-lg px-3 text-[15px] font-bold focus-visible:outline-2 focus-visible:outline-brand-600";
const pastille = "rounded-full px-2 py-0.5 text-xs font-bold";

// Les outils de la v1 (SearchController::TOOL_FACETS). Écrits ici et non lus
// dans la réponse : les boutons restent en place pendant le chargement, et le
// focus avec eux. « Chats » garde aussi les lignes de chat et les messages directs.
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

const ids = (valeur: string | null) => (valeur ?? "").split(",").filter((v) => /^\d{1,12}$/.test(v)).slice(0, 20);

// La requête et les facettes vivent dans l'URL : chaque recherche ajoute une
// entrée à l'historique, comme le formulaire GET de la v1 (le bouton retour
// ramène à la recherche précédente).
export function Recherche() {
  const [params, setParams] = useSearchParams();
  const q = (params.get("q") ?? "").trim();
  const outil = OUTILS.find(([k]) => k === params.get("outil"))?.[0] ?? null;
  const tri: Tri = params.get("tri") === "most_recent" ? "most_recent" : "best_match";
  const periode: Periode = params.get("periode") === "all_time" ? "all_time" : "last_12_months";
  const personne = /^\d{1,12}$/.test(params.get("personne") ?? "") ? (params.get("personne") ?? "") : "";
  const sansChats = params.get("sans_chats") === "1";
  const archives = params.get("archives") === "1";
  const projets = ids(params.get("projets"));
  const hub = /^\d{1,12}$/.test(params.get("hub") ?? "") ? (params.get("hub") ?? "") : "";
  const requete = useRecherche({ q, outil, tri, periode, personne, sansChats, archives, projets, hub });
  const [saisie, setSaisie] = useState(q);
  const [echecs, setEchecs] = useState(0);
  // Pendant une relance, la requête repasse « en attente » (TanStack Query v5,
  // sans données) : on garde l'alerte et son bouton en place, focus compris.
  const [relance, setRelance] = useState(false);
  const [reglages, setReglages] = useState(false);
  const titre = useRef<HTMLHeadingElement>(null);
  const champ = useRef<HTMLInputElement>(null);
  const reessayer = useRef<HTMLButtonElement>(null);

  // L'URL change (retour arrière, lien) : le champ suit.
  useEffect(() => setSaisie(q), [q]);
  // Une autre recherche repart de zéro : l'échec d'avant ne la concerne pas.
  useEffect(() => setEchecs(0), [q, outil, tri, periode, personne, sansChats, archives, projets.join(","), hub]);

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

  // ⌘/Ctrl + Entrée : chercher dans tous les projets (le raccourci du panneau de saut v1).
  const toucheChamp = (e: KeyboardEvent<HTMLInputElement>) => {
    if (e.key !== "Enter" || !(e.metaKey || e.ctrlKey)) return;
    e.preventDefault();
    const suivant = new URLSearchParams(params);
    suivant.delete("projets");
    if (saisie.trim()) suivant.set("q", saisie.trim());
    else suivant.delete("q");
    setParams(suivant);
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
  const occupe = requete.isFetching && requete.isPlaceholderData;
  const plusieursHubs = (donnees?.hubs.length ?? 0) > 1;
  // Une pastille de hub seulement quand les résultats en mélangent plusieurs.
  const nomDuHub = (id: number) => (plusieursHubs && !donnees?.hub_id ? (donnees?.hubs.find((h) => h.id === id)?.name ?? null) : null);
  const resultats = donnees?.resultats ?? [];
  const projetsTrouves = donnees?.projets_trouves ?? [];
  const conversations = donnees?.conversations ?? [];
  const contacts = donnees?.contacts ?? [];
  const total = resultats.length + projetsTrouves.length + conversations.length + contacts.length;
  const cite = `«\u00a0${q}\u00a0»`;
  const retenus = donnees?.projets ?? [];
  const filtre = !!outil || !!personne || sansChats || archives || projets.length > 0 || !!hub || tri !== "best_match" || periode !== "last_12_months";

  const annonce =
    !q || requete.isPending || requete.isError || occupe
      ? ""
      : total === 0
        ? `Aucun résultat pour ${cite}.`
        : donnees?.tronque
          ? `${resultats.length} premiers résultats pour ${cite}, précise ta recherche.`
          : `${total} résultat${total > 1 ? "s" : ""} pour ${cite}.`;

  // Les listes des filtres : celles que la v1 proposait, pour les hubs cherchés.
  const personnes = donnees?.facettes.personnes ?? [];
  const projetsChoisis = new Set(retenus.map((p) => p.id));
  const optionsProjets = (donnees?.facettes.projets ?? [])
    .filter((p) => !projetsChoisis.has(p.id))
    .map((p) => ({ valeur: String(p.id), libelle: plusieursHubs && !donnees?.hub_id ? `${p.name} (${donnees?.hubs.find((h) => h.id === p.hub_id)?.name ?? ""})` : p.name }));

  const effacer = () => {
    const suivant = new URLSearchParams();
    if (q) suivant.set("q", q);
    setParams(suivant);
    // Le bouton disparaît avec les filtres : le focus retourne au champ.
    champ.current?.focus();
  };
  const retirerProjet = (id: number) => {
    regler("projets", retenus.filter((p) => p.id !== id).map((p) => p.id).join(",") || null);
    champ.current?.focus();
  };
  const toutePeriode = () => {
    regler("periode", "all_time");
    // Le bouton disparaît avec les nouveaux résultats : le focus va au titre.
    titre.current?.focus();
  };

  return (
    <div className="flex max-w-[960px] flex-col gap-5 pb-10">
      <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-brand-600 focus:outline-none">
        Recherche
      </h1>

      <form role="search" onSubmit={soumettre} className="flex flex-wrap items-end gap-2">
        <label className="flex min-w-0 flex-1 basis-60 flex-col gap-1">
          <span className="text-sm font-bold text-loam-700">Chercher dans tous tes hubs</span>
          <input
            ref={champ}
            type="search"
            name="q"
            // Arriver sur l'écran, c'est vouloir taper.
            autoFocus
            value={saisie}
            onChange={(e) => setSaisie(e.target.value)}
            onKeyDown={toucheChamp}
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

          <div role="group" aria-label="Filtres" className="flex flex-wrap items-end gap-3">
            {donnees && (
              <>
                <ListeCherchable
                  etiquette="Auteur"
                  etiquetteVisible="text-sm font-bold text-loam-700"
                  className="w-56"
                  testId="recherche-auteur"
                  options={[{ valeur: "", libelle: "Tout le monde" }, ...personnes.map((p) => ({ valeur: String(p.id), libelle: p.name }))]}
                  valeur={donnees.personne ? String(donnees.personne) : ""}
                  onChoisir={(v) => regler("personne", v || null)}
                />
                {plusieursHubs && (
                  <ListeCherchable
                    etiquette="Hub"
                    etiquetteVisible="text-sm font-bold text-loam-700"
                    className="w-56"
                    testId="recherche-hub"
                    options={[{ valeur: "", libelle: "Tous mes hubs" }, ...donnees.hubs.map((h) => ({ valeur: String(h.id), libelle: h.name }))]}
                    valeur={donnees.hub_id ? String(donnees.hub_id) : ""}
                    onChoisir={(v) => regler("hub", v || null)}
                  />
                )}
                {donnees.facettes.projets.length > 1 && optionsProjets.length > 0 && (
                  <ListeCherchable
                    etiquette="Projet"
                    etiquetteVisible="text-sm font-bold text-loam-700"
                    className="w-64"
                    testId="recherche-projet"
                    options={[{ valeur: "", libelle: retenus.length > 0 ? "Ajouter un projet" : "Tous les projets" }, ...optionsProjets]}
                    valeur=""
                    onChoisir={(v) => v && regler("projets", [...retenus.map((p) => String(p.id)), v].join(","))}
                  />
                )}
              </>
            )}
            <Facette actif={sansChats} onClick={() => regler("sans_chats", sansChats ? null : "1")}>
              Masquer les chats et les messages directs
            </Facette>
            <Facette actif={archives} onClick={() => regler("archives", archives ? null : "1")}>
              Inclure les archivés
            </Facette>
            {filtre && (
              <button type="button" onClick={effacer} className={`${bouton} px-2 text-loam-700 underline underline-offset-2 hover:text-brand-700`}>
                Effacer les filtres
              </button>
            )}
          </div>

          {retenus.length > 0 && (
            <ul aria-label="Projets retenus" className="m-0 flex list-none flex-wrap gap-2 p-0">
              {retenus.map((p) => (
                <li key={p.id}>
                  <button
                    type="button"
                    onClick={() => retirerProjet(p.id)}
                    aria-label={`Retirer le projet ${p.name}`}
                    className="inline-flex min-h-11 items-center gap-2 rounded-full border border-brand-600 bg-brand-600 px-3 text-sm font-bold text-white focus-visible:outline-2 focus-visible:outline-brand-600"
                  >
                    {p.name}
                    <span aria-hidden="true">×</span>
                  </button>
                </li>
              ))}
            </ul>
          )}
          {donnees?.personne_ignoree && (
            <p className="m-0 text-sm text-loam-700">Cette personne n'est pas dans les hubs de la recherche : le filtre par auteur est ignoré.</p>
          )}
          <p className="m-0 text-xs text-loam-600">Astuce{"\u00a0"}: filtre par auteur, ou masque les chats pour resserrer les résultats.</p>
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
      ) : total === 0 ? (
        <div className="flex flex-wrap items-center gap-3" aria-busy={occupe}>
          <p className="m-0 text-loam-700 [overflow-wrap:anywhere]">
            Aucun résultat pour «{"\u00a0"}
            {q}
            {"\u00a0"}»{filtre || periode === "last_12_months" ? " avec ces filtres." : "."}
          </p>
          {periode === "last_12_months" && (
            <button type="button" onClick={toutePeriode} className={`${bouton} border border-loam-900/15 bg-white text-brand-700`}>
              Chercher sur toute la période
            </button>
          )}
        </div>
      ) : (
        <div className={`flex flex-col gap-6 ${occupe ? "opacity-60" : ""}`} aria-busy={occupe}>
          <Section titre="Projets" n={projetsTrouves.length} vide="Aucun projet.">
            {projetsTrouves.map((p) => (
              <li key={p.id} className="relative flex min-h-11 flex-wrap items-center gap-2 rounded-xl border border-loam-900/10 bg-white px-4 py-2 shadow-sm">
                <a
                  href={ouvrirProjet(p.id)}
                  className="text-base font-bold text-loam-900 no-underline after:absolute after:inset-0 after:rounded-xl after:content-[''] hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:outline-brand-600"
                >
                  {p.name}
                </a>
                {nomDuHub(p.hub_id) && <span className={`${pastille} bg-feuille-500/15 text-feuille-700`}>{nomDuHub(p.hub_id)}</span>}
              </li>
            ))}
          </Section>

          <Section titre="Contenus" n={resultats.length} vide="Aucun résultat pour ces filtres.">
            {resultats.map((r) => (
              <Ligne key={r.id} r={r} hub={nomDuHub(r.hub_id)} />
            ))}
          </Section>
          {donnees?.tronque && <p className="m-0 -mt-3 text-sm text-loam-700">{resultats.length} premiers résultats, précise ta recherche.</p>}

          {conversations.length > 0 && (
            <Section titre="Conversations" n={conversations.length} vide="">
              {conversations.map((c) => (
                <LigneConversation key={c.url} c={c} hub={nomDuHub(c.hub_id)} />
              ))}
            </Section>
          )}

          <Section titre="Contacts" n={contacts.length} vide="Aucun contact.">
            {contacts.map((c) => (
              <li key={`${c.hub_id}-${c.id}`} className="flex min-h-11 flex-wrap items-center gap-x-2 gap-y-1 rounded-xl border border-loam-900/10 bg-white px-4 py-2 text-sm shadow-sm">
                <span className="font-bold text-loam-900 [overflow-wrap:anywhere]">{c.nom}</span>
                {c.email && <span className="text-loam-700 [overflow-wrap:anywhere]">{c.email}</span>}
                {nomDuHub(c.hub_id) && <span className={`${pastille} bg-feuille-500/15 text-feuille-700`}>{nomDuHub(c.hub_id)}</span>}
              </li>
            ))}
          </Section>
        </div>
      )}
    </div>
  );
}

function Section({ titre, n, vide, children }: { titre: string; n: number; vide: string; children: React.ReactNode }) {
  return (
    <section aria-label={titre} className="flex flex-col gap-2">
      <h2 className="m-0 text-sm font-bold uppercase tracking-wide text-loam-700">
        {titre} ({n})
      </h2>
      {n === 0 ? <p className="m-0 text-sm text-loam-700">{vide}</p> : <ul className="m-0 flex list-none flex-col gap-2 p-0">{children}</ul>}
    </section>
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

// Un extrait : les segments trouvés surlignés, jamais de HTML injecté.
function Extrait({ segments }: { segments: Segment[] }) {
  return (
    <>
      {segments.map((m, i) =>
        m.trouve ? (
          <mark key={i} className="rounded bg-humus-100 px-0.5 font-bold text-loam-900">
            {m.texte}
          </mark>
        ) : (
          <span key={i}>{m.texte}</span>
        ),
      )}
    </>
  );
}

function LigneConversation({ c, hub }: { c: Conversation; hub: string | null }) {
  return (
    <li className="relative flex flex-col gap-1 rounded-xl border border-loam-900/10 bg-white px-4 py-3 shadow-sm">
      <p className="m-0 flex flex-wrap items-center gap-2">
        <span className={`${pastille} bg-loam-100 text-loam-700`}>{c.label}</span>
        {hub && <span className={`${pastille} bg-feuille-500/15 text-feuille-700`}>{hub}</span>}
      </p>
      <h3 className="m-0 text-base font-bold leading-snug [overflow-wrap:anywhere]">
        <Link
          to={c.url.replace(/^\/app(?=\/)/, "")}
          className="text-loam-900 no-underline after:absolute after:inset-0 after:rounded-xl after:content-[''] hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:outline-brand-600"
        >
          {c.lieu}
        </Link>
      </h3>
      <p className="m-0 text-sm text-loam-700 [overflow-wrap:anywhere]">
        <Extrait segments={c.extrait} />
      </p>
      <p className="m-0 flex flex-wrap items-center gap-1.5 text-xs text-loam-600">
        {c.auteur && (
          <span aria-hidden="true">
            <Avatar name={c.auteur} size={20} />
          </span>
        )}
        <span>
          {c.auteur && `${c.auteur} · `}
          <time dateTime={c.date}>{dateHeure(c.date)}</time>
        </span>
      </p>
    </li>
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
      <h3 className="m-0 text-base font-bold leading-snug [overflow-wrap:anywhere]">
        <a
          href={ouvrirRecording(r.id)}
          className={`no-underline after:absolute after:inset-0 after:rounded-xl after:content-[''] hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:outline-brand-600 ${r.annule ? "text-loam-600 line-through" : "text-loam-900"}`}
        >
          {r.title || "Sans titre"}
          {r.annule && <span className="sr-only"> (annulé)</span>}
        </a>
      </h3>
      {r.extrait && (
        <p className="m-0 text-sm text-loam-700 [overflow-wrap:anywhere]">
          <Extrait segments={r.extrait} />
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
      <p className="m-0 flex flex-wrap items-center gap-1.5 text-xs text-loam-600 [overflow-wrap:anywhere]">
        {r.auteur && (
          <span aria-hidden="true">
            <Avatar name={r.auteur} size={20} />
          </span>
        )}
        <span>
          {r.projet.name}
          {r.contenant && ` · ${r.contenant}`}
          {r.auteur && ` · ${r.auteur}`}
          {" · "}
          <time dateTime={r.date}>{dateHeure(r.date)}</time>
        </span>
      </p>
    </li>
  );
}
