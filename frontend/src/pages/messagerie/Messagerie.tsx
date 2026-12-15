import { useEffect, useMemo, useRef, useState } from "react";
import { Link, useLocation, useNavigate, useParams, useSearchParams } from "react-router";
import { useMe } from "../../api/me";
import { usePresence, useSommaire, type Lieu, type Ligne, type Sommaire } from "../../api/messagerie";
import { Breadcrumb } from "../../ui/Navigation";
import { NouveauCanal, NouveauDirect, PastilleEnLigne } from "./Gestion";
import { auTelephone, centrer, Fil, lienMessagerie, lienVue } from "./Fil";
import { PanneauFil } from "./PanneauFil";
import { phraseEcrit, useEcrivent, useTempsReel } from "./TempsReel";
import { VueFils, VueGardes } from "./Vues";

// La Messagerie v2, d'après l'écran v1 `/messaging` (« façon Slack ») : à gauche
// la colonne (non lus en tête, favoris, QG, canaux rangés par dossier, messages
// directs), à droite la conversation ouverte. Sur téléphone, l'une ou l'autre.
// La colonne reste montée quand on change de conversation : sa position de
// défilement est gardée, comme en v1.
//
// Le hub est celui de la session (comme en v1) ; avec plusieurs hubs, un
// sélecteur pose `?hub=` et chaque lien le garde.
//
// Un fil de discussion ouvert (`/messagerie/:lieu/:id/fil/:racine`) se pose à
// droite de la conversation sur un grand écran, à sa place sur un petit. Les
// vues « Fils » et « Gardés de côté » prennent la place de la conversation.

const plat = (s: string) => s.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase();

type Vue = "fils" | "gardes";

export function Messagerie({ vue = null }: { vue?: Vue | null }) {
  const { lieu: lieuBrut, id: idBrut, racine: racineBrute } = useParams();
  const [params, setParams] = useSearchParams();
  const me = useMe();
  const hubs = me.data?.hubs ?? [];
  // `?hub=` ne vaut que s'il nomme un de mes hubs ; sinon, celui de la session.
  const hubParam = params.get("hub");
  const hubId = hubParam && hubs.some((h) => String(h.id) === hubParam) ? Number(hubParam) : null;
  // Avec `?hub=`, on attend de savoir s'il est des miens avant de demander la colonne.
  const sommaire = useSommaire(hubId, !hubParam || Boolean(me.data));
  const titre = useRef<HTMLHeadingElement>(null);
  const [refocus, setRefocus] = useState(false);
  // Après « Quitter la conversation » : la Messagerie le dit, et le focus va
  // au titre, et y reste (l'effet « au téléphone » ci-dessous s'efface).
  // L'annonce est gardée ici, puis retirée de l'historique pour qu'un retour
  // arrière ne la rejoue pas (`?hub=` est conservé).
  const location = useLocation();
  const naviguer = useNavigate();
  const annonceRecue = (location.state as { annonce?: string } | null)?.annonce ?? "";
  const [annonce, setAnnonce] = useState("");
  useEffect(() => {
    if (!annonceRecue) return;
    // Vider puis remplir : la même phrase deux fois de suite se redit.
    setAnnonce("");
    window.setTimeout(() => setAnnonce(annonceRecue), 50);
    titre.current?.focus({ preventScroll: true });
    naviguer({ pathname: location.pathname, search: location.search, hash: location.hash }, { replace: true, state: null });
  }, [annonceRecue, location.key]); // eslint-disable-line react-hooks/exhaustive-deps

  const lieu: Lieu | null = lieuBrut === "canal" || lieuBrut === "direct" ? lieuBrut : null;
  const id = Number(idBrut);
  const ouverte = lieu && Number.isInteger(id) && id > 0 ? { lieu, id } : null;
  const cleOuverte = ouverte ? `${ouverte.lieu}-${ouverte.id}` : null;
  const racineLue = Number(racineBrute);
  const racine = ouverte && Number.isInteger(racineLue) && racineLue > 0 ? racineLue : null;
  // « Voir le message » : `?message=` désigne le message à montrer en arrivant.
  const cibleLue = Number(params.get("message"));
  const cible = Number.isInteger(cibleLue) && cibleLue > 0 ? cibleLue : null;
  const aDroite = Boolean(ouverte || vue);
  // Le temps réel : la colonne du hub montré, et la conversation ouverte.
  useTempsReel(hubId ?? sommaire.data?.hub.id, hubId, ouverte);

  // Fermer le fil rend le focus à sa racine dans la conversation (au résumé
  // « N réponses » s'il est là), ramenée au milieu de la zone qui défile.
  const filPrecedent = useRef<number | null>(racine);
  useEffect(() => {
    const ferme = filPrecedent.current;
    filPrecedent.current = racine;
    if (!ferme || racine) return;
    const li = document.querySelector<HTMLElement>(`[data-message="${ferme}"]`);
    const zone = li?.closest<HTMLElement>('[role="region"]');
    if (li && zone) centrer(zone, li);
    const resume = li?.querySelector<HTMLElement>(`[data-resume-fil="${ferme}"]`);
    (resume ?? li ?? document.getElementById("fil-titre"))?.focus({ preventScroll: true });
  }, [racine]);

  // Au téléphone, revenir à la liste rend le focus à la conversation qu'on quitte.
  const precedente = useRef<string | null>(cleOuverte);
  useEffect(() => {
    const quittee = precedente.current;
    precedente.current = cleOuverte;
    // Une annonce reçue ne survit pas à la navigation suivante.
    if (!annonceRecue) setAnnonce("");
    if (quittee && !cleOuverte && auTelephone() && !annonceRecue) document.querySelector<HTMLElement>(`[data-conversation="${quittee}"]`)?.focus();
  }, [cleOuverte]); // eslint-disable-line react-hooks/exhaustive-deps

  // « Réessayer » rend le focus au titre une fois la colonne rendue.
  useEffect(() => {
    if (!refocus || sommaire.isFetching) return;
    titre.current?.focus();
    setRefocus(false);
  }, [refocus, sommaire.isFetching, sommaire.status]);

  return (
    // The conversation stays put: this column is exactly the content area
    // (viewport minus the shell's top padding and the My Bar reserve), and
    // the thread scrolls inside it.
    <div className="flex h-[calc(100dvh-1.5rem-6rem-env(safe-area-inset-bottom))] max-w-[1280px] flex-col gap-3 overflow-hidden md:h-[calc(100dvh-var(--spacing-page-haut)-var(--spacing-reserve-bas))]">
      <div className={`shrink-0 ${aDroite ? "sr-only md:not-sr-only" : ""}`}>
        <Breadcrumb items={[{ libelle: "Messagerie" }]} />
      </div>
      <h1
        ref={titre}
        tabIndex={-1}
        className={`m-0 shrink-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none ${aDroite ? "sr-only md:not-sr-only" : ""}`}
      >
        Messagerie
      </h1>
      <p role="status" className="sr-only">
        {annonce}
      </p>
      <div className="flex min-h-0 flex-1 flex-col gap-4 md:flex-row md:gap-6">
        <div className={`flex min-h-0 min-w-0 flex-col gap-3 overflow-y-auto md:w-72 md:flex-none ${aDroite ? "hidden md:flex" : ""}`}>
          {hubs.length > 1 && (
            <label className="flex flex-col gap-1 text-sm font-bold text-texte-discret">
              Hub
              <select
                value={String(hubId ?? sommaire.data?.hub.id ?? me.data?.current_hub?.id ?? "")}
                onChange={(e) => setParams({ hub: e.target.value })}
                className="min-h-11 rounded-lg border border-filet-champ bg-white px-3 text-[15px] font-normal text-encre focus-visible:outline-2 focus-visible:outline-prune"
              >
                {hubs.map((h) => (
                  <option key={h.id} value={h.id}>
                    {h.name}
                  </option>
                ))}
              </select>
            </label>
          )}
          {sommaire.isPending ? (
            <p role="status" className="m-0 text-texte-discret">
              Chargement des conversations…
            </p>
          ) : sommaire.isError && !sommaire.data ? (
            <div role="alert" className="flex flex-wrap items-center gap-3">
              <p className="m-0">Impossible de charger tes conversations.</p>
              <button
                type="button"
                onClick={() => {
                  setRefocus(true);
                  void sommaire.refetch();
                }}
                className="inline-flex min-h-11 items-center rounded-full bg-encre px-4 text-[15px] font-bold text-white focus-visible:outline-2 focus-visible:outline-prune"
              >
                Réessayer
              </button>
            </div>
          ) : (
            <Colonne s={sommaire.data} ouverte={ouverte} vue={vue} hubId={hubId} />
          )}
        </div>

        <div className={`flex min-h-0 min-w-0 flex-1 flex-col ${aDroite ? "" : "hidden md:flex"}`}>
          {vue === "fils" ? (
            <VueFils hubId={hubId} />
          ) : vue === "gardes" ? (
            <VueGardes hubId={hubId} statut={params.get("statut") === "traites" ? "completed" : "open"} />
          ) : ouverte ? (
            me.data ? (
              <div className="flex h-full min-h-0 min-w-0 gap-4">
                <div className={`flex min-h-0 min-w-0 flex-1 flex-col ${racine ? "hidden lg:flex" : ""}`}>
                  <Fil key={`${hubId}-${cleOuverte}`} hubId={hubId} userId={me.data.id} lieu={ouverte.lieu} id={ouverte.id} cible={racine ? null : cible} />
                </div>
                {racine && (
                  <div className="flex h-full min-h-0 w-full min-w-0 flex-col lg:w-[26rem] lg:flex-none">
                    <PanneauFil key={`${hubId}-${cleOuverte}-${racine}`} hubId={hubId} userId={me.data.id} lieu={ouverte.lieu} id={ouverte.id} racine={racine} cible={cible} />
                  </div>
                )}
              </div>
            ) : (
              <p role="status" className="m-0 text-texte-discret">
                Chargement de la conversation…
              </p>
            )
          ) : (
            <div className="rounded-2xl border border-encre/10 bg-white p-6">
              <h2 className="m-0 text-xl font-black text-encre">Choisis un canal ou une conversation</h2>
              <p className="mb-0 mt-2 text-encre-douce">
                Les canaux sont les salons Chat de tes projets, rangés par dossier. Les messages directs sont tes conversations privées.
              </p>
            </div>
          )}
        </div>
      </div>
    </div>
  );
}

const nonLus = (n: number) => `${n} message${n > 1 ? "s" : ""} non lu${n > 1 ? "s" : ""}`;

// `choisir` : dans le panneau de la barre de navigation, un clic simple sur une
// conversation l'ouvre dans le panneau ; le lien garde son adresse (⌘-clic,
// clic molette ouvrent la pleine page dans un onglet).
export function Colonne({
  s,
  ouverte,
  vue,
  hubId,
  choisir,
}: {
  s: Sommaire;
  ouverte: { lieu: Lieu; id: number } | null;
  vue: Vue | null;
  hubId: number | null;
  choisir?: (l: { lieu: Lieu; id: number }) => void;
}) {
  const [recherche, setRecherche] = useState("");
  const motif = plat(recherche.trim());
  const garde = <T extends Ligne>(lignes: T[]) => (motif ? lignes.filter((l) => plat(l.nom).includes(motif)) : lignes);

  const groupes = useMemo(() => {
    const g: { cle: string; titre: string; couleur?: string | null; etoile?: boolean; lignes: Ligne[] }[] = [];
    g.push({ cle: "non-lus", titre: "Non lus", lignes: s.non_lus });
    g.push({ cle: "favoris", titre: "Favoris", etoile: true, lignes: s.favoris });
    if (s.qg) g.push({ cle: "qg", titre: s.qg.titre, couleur: "var(--color-prune)", lignes: s.qg.canaux });
    for (const section of s.sections) g.push({ cle: section.cle, titre: section.titre ?? "Autres canaux", couleur: section.couleur, lignes: section.canaux });
    return g;
  }, [s]);

  const visibles = groupes.map((g) => ({ ...g, lignes: garde(g.lignes) })).filter((g) => g.lignes.length > 0);
  const directs = garde(s.directs);
  // Les canaux des projets archivés : tous pendant une recherche ; sinon,
  // seulement celui qui est ouvert (v1, `_sommaire`, « Projets archivés »).
  const archives = s.archives ?? [];
  const archivesVisibles = motif ? garde(archives) : archives.filter((a) => ouverte?.lieu === "canal" && a.id === ouverte.id);
  // La pastille « En ligne », pour un message direct à deux seulement (v1 :
  // un groupe n'a pas « une » personne en ligne) ; le battement la tient à jour.
  const seul = (l: Ligne) => (l.lieu === "direct" && !l.groupe && l.participants.length === 1 ? l.participants[0]! : null);
  const presence = usePresence(
    hubId,
    [...s.non_lus, ...s.directs].map(seul).filter((p) => p !== null).map((p) => p.id),
  );
  const enLigne = (l: Ligne) => {
    const p = seul(l);
    return p ? (presence.data ? presence.data.has(p.id) : Boolean(p.en_ligne)) : false;
  };
  const rien = motif && visibles.length === 0 && directs.length === 0 && archivesVisibles.length === 0;

  return (
    <nav aria-label="Conversations" className="flex flex-col gap-1">
      <label className="flex items-center">
        <span className="sr-only">Rechercher un canal ou une personne</span>
        <input
          type="search"
          value={recherche}
          onChange={(e) => setRecherche(e.target.value)}
          placeholder="Aller à…"
          className="min-h-11 w-full rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre placeholder:text-texte-discret focus-visible:outline-2 focus-visible:outline-prune"
        />
      </label>
      <p role="status" className="sr-only">
        {rien ? `Aucune conversation ne correspond à « ${recherche.trim()} ».` : ""}
      </p>

      <ul className="m-0 mt-2 list-none p-0">
        <li>
          <Link
            to={lienVue("gardes", hubId)}
            aria-current={vue === "gardes" ? "page" : undefined}
            className={`${classeLigne} ${vue === "gardes" ? "bg-tuile-lavande font-bold text-encre" : "text-encre-douce"}`}
          >
            <span className="min-w-0 flex-1 truncate">Gardés de côté</span>
            {s.gardes_a_traiter > 0 && (
              <span className="flex-none rounded-full bg-encre/7 px-1.5 text-xs font-bold leading-5 text-encre-douce">
                {s.gardes_a_traiter}
                <span className="sr-only"> à traiter</span>
              </span>
            )}
          </Link>
        </li>
        {s.fils_non_lus !== null && (
          <li>
            <Link
              to={lienVue("fils", hubId)}
              aria-current={vue === "fils" ? "page" : undefined}
              className={`${classeLigne} ${vue === "fils" ? "bg-tuile-lavande font-bold text-encre" : s.fils_non_lus > 0 ? "font-bold text-encre" : "text-encre-douce"}`}
            >
              <span className="min-w-0 flex-1 truncate">Fils</span>
              {s.fils_non_lus > 0 && <Pastille n={s.fils_non_lus} />}
            </Link>
          </li>
        )}
      </ul>

      {rien && <p className="m-0 px-2 text-sm text-texte-discret">Aucune conversation ne correspond à « {recherche.trim()} ».</p>}

      {visibles.map((g) => (
        <section key={g.cle} aria-labelledby={`messagerie-${g.cle}`}>
          <h2 id={`messagerie-${g.cle}`} className="mb-1 mt-4 flex items-center gap-1.5 px-2 text-xs font-bold text-texte-discret">
            {g.etoile && (
              <span aria-hidden="true" className="text-point-miel">
                ★
              </span>
            )}
            {g.couleur && <span aria-hidden="true" className="inline-block h-2.5 w-2.5 flex-none rounded-full" style={{ background: g.couleur }} />}
            <span className="truncate [overflow-wrap:anywhere]">{g.titre}</span>
          </h2>
          <ul className="m-0 list-none p-0">
            {g.lignes.map((l) => (
              <LienConversation key={`${l.lieu}-${l.id}`} l={l} ouverte={ouverte} hubId={hubId} enLigne={enLigne(l)} choisir={choisir} />
            ))}
          </ul>
        </section>
      ))}

      <div className="mt-1 px-0">
        <NouveauCanal hubId={hubId} lien={(id) => lienMessagerie("canal", id, hubId)} />
      </div>

      {archivesVisibles.length > 0 && (
        <section aria-labelledby="messagerie-archives">
          <h2 id="messagerie-archives" className="mb-1 mt-4 px-2 text-xs font-bold text-texte-discret">
            Projets archivés
          </h2>
          <ul className="m-0 list-none p-0">
            {archivesVisibles.map((l) => (
              <LienConversation key={`archive-${l.id}`} l={l} ouverte={ouverte} hubId={hubId} enLigne={false} archive choisir={choisir} />
            ))}
          </ul>
        </section>
      )}

      {!motif && s.aucun_canal && (
        <p className="m-0 mt-4 px-2 text-sm text-texte-discret">Aucun canal pour l'instant. Les salons Chat des projets dont tu es membre apparaîtront ici.</p>
      )}

      <section aria-labelledby="messagerie-directs">
        <div className="mb-1 mt-4 flex items-center justify-between gap-2 px-2">
          <h2 id="messagerie-directs" className="m-0 text-xs font-bold text-texte-discret">
            Messages directs
          </h2>
          <NouveauDirect hubId={hubId} lien={(id) => lienMessagerie("direct", id, hubId)} />
        </div>
        <ul className="m-0 list-none p-0">
          {directs.map((l) => (
            <LienConversation key={`direct-${l.id}`} l={l} ouverte={ouverte} hubId={hubId} enLigne={enLigne(l)} choisir={choisir} />
          ))}
        </ul>
        {!motif && s.aucun_direct && <p className="m-0 px-2 text-sm text-texte-discret">Aucun message direct pour l'instant.</p>}
      </section>
    </nav>
  );
}

const classeLigne =
  "flex min-h-11 items-center gap-2 rounded-lg px-2 text-[15px] no-underline hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune";

function Pastille({ n }: { n: number }) {
  return (
    <span className="flex-none rounded-full bg-encre px-1.5 text-xs font-bold leading-5 text-white">
      <span aria-hidden="true">{n}</span>
      <span className="sr-only">{nonLus(n)}</span>
    </span>
  );
}

function LienConversation({
  l,
  ouverte,
  hubId,
  enLigne,
  archive = false,
  choisir,
}: {
  l: Ligne;
  ouverte: { lieu: Lieu; id: number } | null;
  hubId: number | null;
  enLigne: boolean;
  archive?: boolean;
  choisir?: (l: { lieu: Lieu; id: number }) => void;
}) {
  const courant = ouverte?.lieu === l.lieu && ouverte.id === l.id;
  // « … écrit » sur la ligne, comme le signal de la My Bar en v1.
  const ecrivent = useEcrivent(l.lieu, l.id);
  const gras = l.non_lus > 0 && !l.sourdine && !courant;
  const teinte = courant ? "bg-tuile-lavande font-bold text-encre" : l.sourdine ? "text-texte-discret" : gras ? "font-bold text-encre" : "text-encre-douce";
  return (
    <li>
      <Link
        to={lienMessagerie(l.lieu, l.id, hubId)}
        onClick={(e) => {
          if (!choisir || e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
          e.preventDefault();
          choisir({ lieu: l.lieu, id: l.id });
        }}
        data-conversation={`${l.lieu}-${l.id}`} aria-current={courant ? "page" : undefined} className={`${classeLigne} ${teinte}`}>
        {l.lieu === "direct" && l.couverture ? (
          <img src={l.couverture} alt="" className="h-5 w-5 flex-none rounded-full object-cover" />
        ) : (
          <span aria-hidden="true" className="w-4 flex-none text-center opacity-70">
            {l.lieu === "canal" ? "#" : "@"}
          </span>
        )}
        <span className="flex min-w-0 flex-1 items-center gap-1.5">
          <span className="truncate">{l.nom}</span>
          <PastilleEnLigne enLigne={enLigne} />
        </span>
        {ecrivent.length > 0 && (
          <span title={phraseEcrit(ecrivent)} data-testid="ecrit-colonne" className="flex flex-none items-center">
            <span aria-hidden="true" className="h-2 w-2 animate-pulse rounded-full bg-point-miel ring-[1.5px] ring-encre motion-reduce:animate-none" />
            <span className="sr-only"> ({phraseEcrit(ecrivent)})</span>
          </span>
        )}
        {archive && <span className="flex-none rounded-full bg-encre/7 px-1.5 text-xs font-bold leading-5 text-encre-douce">archivé</span>}
        {l.sourdine && (
          <span title="En sourdine" className="flex-none text-xs opacity-70">
            <span aria-hidden="true">🔕</span>
            <span className="sr-only"> (en sourdine)</span>
          </span>
        )}
        {gras && <Pastille n={l.non_lus} />}
      </Link>
    </li>
  );
}
