import { useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { Link, useLocation, useNavigate, useParams, useSearchParams } from "react-router";
import { useMe } from "../../api/me";
import { useMapRooms, type MapRoom, type MapSide } from "../../api/mapRooms";
import { usePresence, useSommaire, type Lieu, type Ligne, type Sommaire } from "../../api/messagerie";
import { Avatar } from "../../ui/Avatar";
import { Icon } from "../../ui/Icon";
import { NouveauCanal, NouveauDirect } from "./Gestion";
import { basculerSon, jouerSon, useSonActive } from "./Son";
import { auTelephone, centrer, Fil, lienMessagerie, lienVue } from "./Fil";
import { MapDiscussion } from "./maps/MapDiscussion";
import { MapRoomRow, MapRoomSection, placeOf, sideOf, sortRooms, unreadSides } from "./maps/MapRoomList";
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
// A conversation of ours, or one side of a map of Semisto Terranova: its team's, or its client's.
export type Conversation = { lieu: Lieu | "map" | "client"; id: number };

export function Messagerie({ vue = null, mapSide = "team" }: { vue?: Vue | null; mapSide?: MapSide }) {
  const { lieu: lieuBrut, id: idBrut, racine: racineBrute, mapId: mapParam, root: rootParam } = useParams();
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
  const mapId = Number(mapParam) > 0 ? Number(mapParam) : null;
  const mapRoot = mapId && Number(rootParam) > 0 ? Number(rootParam) : null;
  const affichee: Conversation | null = mapId ? { lieu: placeOf(mapSide), id: mapId } : ouverte;
  const cleAffichee = affichee ? `${affichee.lieu}-${affichee.id}` : null;
  const aDroite = Boolean(affichee || vue);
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
  const precedente = useRef<string | null>(cleAffichee);
  useEffect(() => {
    const quittee = precedente.current;
    precedente.current = cleAffichee;
    // Une annonce reçue ne survit pas à la navigation suivante.
    if (!annonceRecue) setAnnonce("");
    if (quittee && !cleAffichee && auTelephone() && !annonceRecue) document.querySelector<HTMLElement>(`[data-conversation="${quittee}"]`)?.focus();
  }, [cleAffichee]); // eslint-disable-line react-hooks/exhaustive-deps

  // « Réessayer » rend le focus au titre une fois la colonne rendue.
  useEffect(() => {
    if (!refocus || sommaire.isFetching) return;
    titre.current?.focus();
    setRefocus(false);
  }, [refocus, sommaire.isFetching, sommaire.status]);

  const entete = (
    <h1 ref={titre} tabIndex={-1} data-free-title="" className="m-0 min-w-0 flex-1 truncate text-h2 font-black leading-tight text-encre focus:outline-none">
      Messagerie
    </h1>
  );

  return (
    // The whole screen is the content area: the conversation card runs down to
    // the bottom edge (like the mock-up), only the list keeps the My Bar reserve
    // so the floating My Bar sits under it; messages scroll inside the card.
    // `relative` holds every `sr-only` label (« (en ligne) », unread counts) of the
    // scrolling lists: without a positioned ancestor, such a label sat at its
    // place far down the list and made the whole document scrollable, and the
    // page jumped up when a thread opened.
    <div data-page-messagerie="" className="relative flex h-[calc(100dvh-1.5rem-6rem-env(safe-area-inset-bottom))] flex-col overflow-hidden md:-mb-[calc(var(--spacing-reserve-bas)-1.25rem)] md:h-[calc(100dvh-var(--spacing-page-haut)-1.25rem)] md:flex-row md:gap-5">
      <p role="status" className="sr-only">
        {annonce}
      </p>
      <div className={`flex min-h-0 min-w-0 flex-col md:w-[264px] md:flex-none md:pb-[calc(var(--spacing-reserve-bas)-1.25rem)] ${aDroite ? "hidden md:flex" : ""}`}>
        {hubs.length > 1 && (
          <label className="mb-2 flex flex-col gap-1 px-2 text-pastille font-bold text-texte-discret">
            Hub
            <select
              value={String(hubId ?? sommaire.data?.hub.id ?? me.data?.current_hub?.id ?? "")}
              onChange={(e) => setParams({ hub: e.target.value })}
              className="h-9 rounded-ligne border border-filet-champ bg-white px-2.5 text-courant font-normal text-encre focus-visible:outline-2 focus-visible:outline-prune"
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
          <>
            <div className="flex min-h-[29px] items-center px-2">{entete}</div>
            <p role="status" className="m-0 mt-3 px-2 text-courant text-texte-discret">
              Chargement des conversations…
            </p>
          </>
        ) : sommaire.isError && !sommaire.data ? (
          <>
            <div className="flex min-h-[29px] items-center px-2">{entete}</div>
            <div role="alert" className="mt-3 flex flex-col items-start gap-2 px-2">
              <p className="m-0 text-courant">Impossible de charger tes conversations.</p>
              <button
                type="button"
                onClick={() => {
                  setRefocus(true);
                  void sommaire.refetch();
                }}
                className="inline-flex min-h-9 items-center rounded-full bg-encre px-4 text-courant font-bold text-white focus-visible:outline-2 focus-visible:outline-prune"
              >
                Réessayer
              </button>
            </div>
          </>
        ) : (
          <Colonne s={sommaire.data} ouverte={affichee} vue={vue} hubId={hubId} entete={entete} />
        )}
      </div>

      <div className={`relative flex min-h-0 min-w-0 flex-1 flex-col md:overflow-hidden md:rounded-carte md:bg-white md:shadow-carte-douce ${aDroite ? "" : "hidden md:flex"}`}>
        {vue ? (
          // Fils and Gardés de côté scroll inside the pane: the screen has a
          // fixed height, so a long list was cut off (on a phone above all).
          <div className="relative min-h-0 flex-1 overflow-y-auto pb-4 md:px-6 md:py-5" data-vue-defilante="">
            {vue === "fils" ? <VueFils hubId={hubId} /> : <VueGardes hubId={hubId} statut={params.get("statut") === "traites" ? "completed" : "open"} />}
          </div>
        ) : mapId ? (
          <MapDiscussion key={`${hubId}-${mapId}-${mapSide}`} hubId={hubId} mapId={mapId} side={mapSide} root={mapRoot} target={cible} />
        ) : ouverte ? (
          me.data ? (
            <>
              <div className={`flex min-h-0 min-w-0 flex-1 flex-col ${racine ? "hidden lg:flex" : ""}`}>
                <Fil key={`${hubId}-${cleOuverte}`} hubId={hubId} userId={me.data.id} lieu={ouverte.lieu} id={ouverte.id} cible={racine ? null : cible} />
              </div>
              {racine && (
                // The open thread: a 420 px drawer laid over the conversation
                // on a large screen, the whole card on a smaller one.
                <div className="flex h-full min-h-0 w-full min-w-0 flex-col bg-white lg:absolute lg:inset-y-0 lg:right-0 lg:z-20 lg:w-[420px] lg:border-l lg:border-encre/10 lg:shadow-menu">
                  <PanneauFil key={`${hubId}-${cleOuverte}-${racine}`} hubId={hubId} userId={me.data.id} lieu={ouverte.lieu} id={ouverte.id} racine={racine} cible={cible} />
                </div>
              )}
            </>
          ) : (
            <p role="status" className="m-0 p-6 text-texte-discret">
              Chargement de la conversation…
            </p>
          )
        ) : (
          <div className="flex flex-1 flex-col items-center justify-center gap-2 p-8 text-center">
            <span aria-hidden="true" className="mb-2 inline-flex h-12 w-12 items-center justify-center rounded-full bg-tuile-lavande text-prune">
              <Icon name="messagerie" size={22} />
            </span>
            <h2 className="m-0 text-h2 font-black text-encre">Choisis un canal ou une conversation</h2>
            <p className="m-0 max-w-sm text-courant text-texte-discret">
              Les canaux sont les salons Chat de tes projets, rangés par dossier. Les messages directs sont tes conversations privées.
            </p>
          </div>
        )}
      </div>
    </div>
  );
}

const nonLus = (n: number) => `${n} message${n > 1 ? "s" : ""} non lu${n > 1 ? "s" : ""}`;

// `choisir` : dans le panneau de la barre de navigation, un clic simple sur une
// conversation l'ouvre dans le panneau ; le lien garde son adresse (⌘-clic,
// clic molette ouvrent la pleine page dans un onglet).
// `entete` : the page's title, set on the left of the « new » buttons; the
// side panel has its own header, so the buttons sit beside the search there.
export function Colonne({
  s,
  ouverte,
  vue,
  hubId,
  choisir,
  entete,
}: {
  s: Sommaire;
  ouverte: Conversation | null;
  vue: Vue | null;
  hubId: number | null;
  choisir?: (l: Conversation) => void;
  entete?: ReactNode;
}) {
  const [recherche, setRecherche] = useState("");
  const motif = plat(recherche.trim());
  const garde = <T extends Ligne>(lignes: T[]) => (motif ? lignes.filter((l) => plat(l.nom).includes(motif)) : lignes);
  // Folded sections (kept per browser) still show what is unread or open, like
  // Slack; a search unfolds everything.
  const { replie: estRepliee, basculer } = useSectionsRepliees();
  const replie = (cle: string) => !motif && estRepliee(cle);
  const resteVisible = <T extends Ligne>(cle: string, lignes: T[]) =>
    replie(cle) ? lignes.filter((l) => l.non_lus > 0 || (ouverte?.lieu === l.lieu && ouverte.id === l.id)) : lignes;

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
  // « Projets de design »: the discussions of the team's maps in Terranova. The
  // unread ones are on top with the others.
  const maps = useMapRooms(hubId).data ?? null;
  const rooms = useMemo(() => sortRooms(maps?.rooms ?? []), [maps]);
  const foundRooms = motif ? rooms.filter((r) => plat(r.name).includes(motif)) : rooms;
  const unreadLines = unreadSides(foundRooms);
  const openSide = ouverte?.lieu === "map" || ouverte?.lieu === "client" ? sideOf(ouverte.lieu) : null;
  const openMap = openSide ? ouverte!.id : null;
  // A project has one row in its section, whichever side is open, and one for
  // each side where something waits among the unread.
  const mapRow = (room: MapRoom, side: MapSide = "team", unread = room.unread, current = room.id === openMap) => {
    return (
      <MapRoomRow
        key={`${side}-${room.id}`}
        room={room}
        side={side}
        hubId={hubId}
        current={current}
        className={`${classeLigne} ${current ? actif : unread > 0 ? "font-bold text-encre" : "text-encre-douce"}`}
        onChoose={choisir && ((map) => choisir({ lieu: placeOf(map.side), id: map.id }))}
      />
    );
  };
  const titled = visibles.some((g) => g.cle === "non-lus");
  const groups = unreadLines.length > 0 && !titled ? [{ cle: "non-lus", titre: "Non lus", lignes: [] as Ligne[] } as (typeof visibles)[number], ...visibles] : visibles;
  // Between « Favoris » and the channels.
  const lead = groups.filter((g) => g.cle === "non-lus" || g.cle === "favoris");
  const channels = groups.filter((g) => !lead.includes(g));
  const rien = motif && foundRooms.length === 0 && visibles.length === 0 && directs.length === 0 && archivesVisibles.length === 0;

  const section = (g: (typeof visibles)[number]) => (
    <section key={g.cle} aria-labelledby={`messagerie-${g.cle}`}>
      <TitreRepliable id={`messagerie-${g.cle}`} replie={replie(g.cle)} basculer={() => basculer(g.cle)}>
        {g.etoile && (
          <span aria-hidden="true" className="inline-flex text-point-miel [&_path]:fill-current">
            <Icon name="etoile" size={11} />
          </span>
        )}
        {g.couleur && <span aria-hidden="true" className="inline-block h-2 w-2 flex-none rounded-full" style={{ background: g.couleur }} />}
        <span className="truncate">{g.titre}</span>
      </TitreRepliable>
      <ul className="m-0 list-none p-0">
        {resteVisible(g.cle, g.lignes).map((l) => (
          <LienConversation key={`${l.lieu}-${l.id}`} l={l} ouverte={ouverte} hubId={hubId} enLigne={enLigne(l)} choisir={choisir} />
        ))}
        {g.cle === "non-lus" && unreadLines.map((l) => mapRow(l.room, l.side, l.unread, l.room.id === openMap && l.side === openSide))}
      </ul>
    </section>
  );

  const nouveaux = (
    <span className="flex flex-none items-center gap-0.5">
      <BoutonSon />
      <NouveauCanal compact hubId={hubId} lien={(id) => lienMessagerie("canal", id, hubId)} />
      <NouveauDirect compact hubId={hubId} lien={(id) => lienMessagerie("direct", id, hubId)} />
    </span>
  );
  const champ = (
    <label className="relative flex min-w-0 flex-1 items-center">
      <span className="sr-only">Rechercher un canal ou une personne</span>
      <span aria-hidden="true" className="pointer-events-none absolute left-2.5 text-texte-discret">
        <Icon name="recherche" size={15} />
      </span>
      <input
        type="search"
        value={recherche}
        onChange={(e) => setRecherche(e.target.value)}
        placeholder="Chercher une conversation"
        className="h-[34px] w-full rounded-ligne border border-encre/12 bg-white pl-8 pr-2.5 text-courant text-encre placeholder:text-texte-discret focus-visible:outline-2 focus-visible:outline-prune"
      />
    </label>
  );

  return (
    <nav aria-label="Conversations" className="flex min-h-0 flex-1 flex-col">
      <div className="flex-none">
        {entete ? (
          <>
            <div className="flex min-h-[29px] items-center gap-2 pl-2">
              {entete}
              {nouveaux}
            </div>
            <div className="mt-3 flex">{champ}</div>
          </>
        ) : (
          <div className="flex items-center gap-1">
            {champ}
            {nouveaux}
          </div>
        )}
      </div>
      <p role="status" className="sr-only">
        {rien ? `Aucune conversation ne correspond à « ${recherche.trim()} ».` : ""}
      </p>

      <div data-liste-conversations="" className="relative -mx-1 mt-3 min-h-0 flex-1 overflow-y-auto px-1 pb-4">
        <ul className="m-0 list-none p-0">
          {s.fils_non_lus !== null && (
            <li>
              <Link
                to={lienVue("fils", hubId)}
                aria-current={vue === "fils" ? "page" : undefined}
                className={`${classeLigne} ${vue === "fils" ? actif : s.fils_non_lus > 0 ? "font-bold text-encre" : "text-encre-douce"}`}
              >
                <span aria-hidden="true" className={glyphe}>
                  <Icon name="fil" size={15} />
                </span>
                <span className="min-w-0 flex-1 truncate">Fils</span>
                {s.fils_non_lus > 0 && <Pastille n={s.fils_non_lus} />}
              </Link>
            </li>
          )}
          <li>
            <Link
              to={lienVue("gardes", hubId)}
              aria-current={vue === "gardes" ? "page" : undefined}
              className={`${classeLigne} ${vue === "gardes" ? actif : "text-encre-douce"}`}
            >
              <span aria-hidden="true" className={glyphe}>
                <Icon name="signets" size={15} />
              </span>
              <span className="min-w-0 flex-1 truncate">Gardés de côté</span>
              {s.gardes_a_traiter > 0 && <span className="flex-none text-pastille text-texte-discret">{s.gardes_a_traiter} à traiter</span>}
            </Link>
          </li>
        </ul>

        {rien && <p className="m-0 mt-3 px-2 text-courant text-texte-discret">Aucune conversation ne correspond à « {recherche.trim()} ».</p>}

        {lead.map(section)}

        {maps && maps.state !== "off" && !(motif && foundRooms.length === 0) && (
          <section aria-labelledby="messagerie-maps" data-testid="map-rooms">
            <TitreRepliable id="messagerie-maps" replie={replie("maps")} basculer={() => basculer("maps")}>
              <span aria-hidden="true" className="inline-block h-2 w-2 flex-none rounded-full bg-pole-heroes-fort" />
              <span className="truncate">Projets de design</span>
              <span className="ml-auto flex-none text-[10px] font-bold normal-case tracking-normal text-pole-heroes-texte">Terranova</span>
            </TitreRepliable>
            <MapRoomSection
              maps={maps}
              rooms={replie("maps") ? foundRooms.filter((r) => r.unread > 0 || r.id === openMap) : foundRooms}
              searching={Boolean(motif)}
              folded={replie("maps")}
              row={(room) => mapRow(room)}
            />
          </section>
        )}

        {channels.map(section)}

        {archivesVisibles.length > 0 && (
          <section aria-labelledby="messagerie-archives">
            <h2 id="messagerie-archives" className={titreSection}>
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
          <p className="m-0 mt-4 px-2 text-courant text-texte-discret">Aucun canal pour l'instant. Les salons Chat des projets dont tu es membre apparaîtront ici.</p>
        )}

        <section aria-labelledby="messagerie-directs">
          <TitreRepliable id="messagerie-directs" replie={replie("directs")} basculer={() => basculer("directs")}>
            <span className="truncate">Messages directs</span>
          </TitreRepliable>
          <ul className="m-0 list-none p-0">
            {resteVisible("directs", directs).map((l) => (
              <LienConversation key={`direct-${l.id}`} l={l} ouverte={ouverte} hubId={hubId} enLigne={enLigne(l)} choisir={choisir} />
            ))}
          </ul>
          {!motif && s.aucun_direct && !replie("directs") && <p className="m-0 px-2 text-courant text-texte-discret">Aucun message direct pour l'instant.</p>}
        </section>
      </div>
    </nav>
  );
}

// Rows: 44 px on a phone (touch), 32 px from md up, like the mock-up.
const classeLigne =
  "flex min-h-11 items-center gap-2 rounded-ligne px-2 text-courant no-underline hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune md:min-h-8";
const actif = "bg-tuile-lavande font-bold text-encre hover:bg-tuile-lavande";
const glyphe = "flex w-5 flex-none items-center justify-center text-texte-discret";
const deuxLignes = "line-clamp-2 py-1 leading-[1.3] [overflow-wrap:anywhere]";
const titreSection = "mb-1 mt-5 flex items-center gap-1.5 px-2 text-[11px] font-black uppercase tracking-[0.06em] text-texte-discret";

// The new-message sound, on or off for this browser. Switching it on plays
// it once, so you know what to listen for.
function BoutonSon() {
  const actif = useSonActive();
  const libelle = actif ? "Couper le son des nouveaux messages" : "Activer le son des nouveaux messages";
  return (
    <button
      type="button"
      aria-pressed={actif}
      aria-label="Son des nouveaux messages"
      title={libelle}
      onClick={() => {
        basculerSon();
        if (!actif) jouerSon();
      }}
      className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-icone transition-colors hover:bg-survol-liste hover:text-encre focus-visible:outline-2 focus-visible:outline-prune md:h-[29px] md:w-[29px] ${actif ? "text-encre-douce" : "text-texte-discret"}`}
    >
      <Icon name={actif ? "son" : "sonCoupe"} size={16} />
    </button>
  );
}

const CLE_REPLIEES = "messagerie-sections-repliees";
function lireRepliees(): string[] {
  try {
    const v: unknown = JSON.parse(localStorage.getItem(CLE_REPLIEES) ?? "[]");
    return Array.isArray(v) ? v.filter((x): x is string => typeof x === "string") : [];
  } catch {
    return [];
  }
}

function useSectionsRepliees() {
  const [repliees, setRepliees] = useState<string[]>(lireRepliees);
  const basculer = (cle: string) =>
    setRepliees((avant) => {
      const apres = avant.includes(cle) ? avant.filter((c) => c !== cle) : [...avant, cle];
      try {
        localStorage.setItem(CLE_REPLIEES, JSON.stringify(apres));
      } catch {
        // Private browsing: the fold lasts for the visit.
      }
      return apres;
    });
  return { replie: (cle: string) => repliees.includes(cle), basculer };
}

// A section title is a button that folds its list (the chevron turns).
function TitreRepliable({ id, replie, basculer, children }: { id: string; replie: boolean; basculer: () => void; children: ReactNode }) {
  return (
    <h2 id={id} className={titreSection}>
      <button
        type="button"
        aria-expanded={!replie}
        onClick={basculer}
        className="group -mx-1 flex min-h-8 min-w-0 flex-1 items-center gap-1.5 rounded-icone px-1 text-left uppercase tracking-[0.06em] hover:text-encre focus-visible:outline-2 focus-visible:outline-prune md:min-h-6"
      >
        <span aria-hidden="true" className={`inline-flex flex-none transition-transform duration-150 motion-reduce:transition-none ${replie ? "-rotate-90" : ""}`}>
          <Icon name="chevronBas" size={11} />
        </span>
        {children}
      </button>
    </h2>
  );
}

function Pastille({ n, mention = false }: { n: number; mention?: boolean }) {
  return (
    <span className={`flex-none rounded-full px-1.5 text-[11px] font-black leading-[18px] text-white ${mention ? "bg-alerte" : "bg-encre"}`}>
      <span aria-hidden="true">{n}</span>
      <span className="sr-only">{nonLus(n)}</span>
    </span>
  );
}

// « Projet · salon » (a project with several rooms): the room leads, the
// project follows in a muted tone, so the list reads by room name.
// A long name wraps on a second line instead of being cut.
function NomDuCanal({ nom }: { nom: string }) {
  const coupe = nom.indexOf(" · ");
  if (coupe < 0) return <span className={deuxLignes}>{nom}</span>;
  return (
    <span className={deuxLignes}>
      {nom.slice(coupe + 3)}
      <span className="font-normal text-texte-discret">
        {" · "}
        {nom.slice(0, coupe)}
      </span>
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
  ouverte: Conversation | null;
  hubId: number | null;
  enLigne: boolean;
  archive?: boolean;
  choisir?: (l: Conversation) => void;
}) {
  const courant = ouverte?.lieu === l.lieu && ouverte.id === l.id;
  // « … écrit » sur la ligne, comme le signal de la My Bar en v1.
  const ecrivent = useEcrivent(l.lieu, l.id);
  const gras = l.non_lus > 0 && !l.sourdine && !courant;
  const teinte = courant ? actif : l.sourdine ? "text-texte-discret" : gras ? "font-bold text-encre" : "text-encre-douce";
  const personne = l.lieu === "direct" && !l.groupe && l.participants.length === 1 ? l.participants[0]! : null;
  return (
    <li>
      <Link
        to={lienMessagerie(l.lieu, l.id, hubId)}
        onClick={(e) => {
          if (!choisir || e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
          e.preventDefault();
          choisir({ lieu: l.lieu, id: l.id });
        }}
        title={l.nom}
        data-conversation={`${l.lieu}-${l.id}`}
        aria-current={courant ? "page" : undefined}
        className={`${classeLigne} ${teinte}`}
      >
        {l.lieu === "direct" ? (
          <span aria-hidden="true" className="relative flex w-5 flex-none items-center justify-center">
            {l.couverture ? (
              <img src={l.couverture} alt="" className="h-5 w-5 rounded-full object-cover" />
            ) : personne ? (
              <Avatar name={personne.name} size={20} outline={false} />
            ) : (
              <span className="inline-flex h-5 w-5 items-center justify-center rounded-md bg-encre/8 text-[10px] font-black text-encre-douce">{l.participants.length + 1}</span>
            )}
            {enLigne && <span className="absolute -bottom-0.5 -right-0.5 h-2 w-2 rounded-full bg-ton-succes ring-2 ring-canevas" />}
          </span>
        ) : (
          <span aria-hidden="true" className={glyphe}>
            <Icon name="canal" size={14} />
          </span>
        )}
        <span className="flex min-w-0 flex-1 items-center gap-1.5">
          {l.lieu === "canal" ? <NomDuCanal nom={l.nom} /> : <span className="truncate">{l.nom}</span>}
          {enLigne && <span className="sr-only"> (en ligne)</span>}
        </span>
        {ecrivent.length > 0 && (
          <span title={phraseEcrit(ecrivent)} data-testid="ecrit-colonne" className="flex flex-none items-center">
            <span aria-hidden="true" className="h-2 w-2 animate-pulse rounded-full bg-point-miel ring-[1.5px] ring-encre motion-reduce:animate-none" />
            <span className="sr-only"> ({phraseEcrit(ecrivent)})</span>
          </span>
        )}
        {archive && <span className="flex-none rounded-full bg-encre/7 px-1.5 text-[11px] font-bold leading-[18px] text-encre-douce">archivé</span>}
        {l.sourdine && (
          <span title="En sourdine" className="flex flex-none items-center text-texte-discret">
            <Icon name="sourdine" size={13} />
            <span className="sr-only"> (en sourdine)</span>
          </span>
        )}
        {gras && <Pastille n={l.non_lus} />}
      </Link>
    </li>
  );
}
