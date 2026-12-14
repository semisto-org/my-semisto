import { type RefObject, useEffect, useMemo, useRef, useState } from "react";
import { Link } from "react-router";
import type { Annuaire, CarteMembre } from "../../api/directory";
import { colonnesPour, placerPastilles, ZOOM_SEPARATION } from "./pastillesCarte";

// La carte de l'annuaire, comme la v1 (my_semisto_directory_controller.js,
// refonte du 2026-11-04) : une pastille par COMMUNE, jamais l'adresse, avec les
// visages empilés et « Namur · 31 » ; deux communes qui se chevaucheraient à
// l'écran partagent une pastille « Namur +2 », qu'un clic ouvre en zoomant ;
// quand le zoom ne peut plus les séparer (positions arrondies à la commune par
// le serveur), elles s'ouvrent en éventail (pastillesCarte.ts). À
// côté, le panneau : la commune choisie, sinon « Près de chez toi », sinon la
// liste des communes. La recherche et la compétence filtrent la carte comme la
// liste (la page passe les membres déjà filtrés).
//
// Leaflet est celui que la v1 vendorise, chargé à la première ouverture de la
// carte seulement, et détruit au démontage.
type Leaflet = typeof import("../../../../vendor/javascript/leaflet.js");
type LMap = import("../../../../vendor/javascript/leaflet.js").Map;
type LLayerGroup = import("../../../../vendor/javascript/leaflet.js").LayerGroup;

type Personne = CarteMembre & { position: [number, number]; cle: string; km: number | null };
type Commune = { cle: string; nom: string; personnes: Personne[]; lat: number; lng: number; mienne: boolean };

const CENTRE: [number, number] = [50.35, 4.85];
const TUILES = "https://tile.openstreetmap.org/{z}/{x}/{y}.png";
const ATTRIBUTION = "&copy; <a href='https://www.openstreetmap.org/copyright'>OpenStreetMap</a>";

const esc = (v: unknown) => String(v ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c] as string);

const membres = (n: number) => (n <= 1 ? `${n} membre` : `${n} membres`);

// Distance à vol d'oiseau depuis la commune du membre connecté, en km.
function distance(de: [number, number] | null, a: [number, number]) {
  if (!de) return null;
  const rad = (d: number) => (d * Math.PI) / 180;
  const dLat = rad(a[0] - de[0]);
  const dLng = rad(a[1] - de[1]);
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(rad(de[0])) * Math.cos(rad(a[0])) * Math.sin(dLng / 2) ** 2;
  return 6371 * 2 * Math.atan2(Math.sqrt(h), Math.sqrt(1 - h));
}

// Le décalage (en px) qui fait entrer toutes les pastilles dans la carte, avec
// une marge ; null si elles y sont déjà. Plus larges que la carte : centrées.
const MARGE_PASTILLES = 8;
export function decalagePourVoir(carte: HTMLElement, pastilles: HTMLElement[]): [number, number] | null {
  if (pastilles.length === 0) return null;
  const c = carte.getBoundingClientRect();
  const boites = pastilles.map((p) => p.getBoundingClientRect());
  const g = Math.min(...boites.map((b) => b.left));
  const d = Math.max(...boites.map((b) => b.right));
  const h = Math.min(...boites.map((b) => b.top));
  const b = Math.max(...boites.map((r) => r.bottom));
  const axe = (min: number, max: number, debut: number, fin: number) => {
    if (max - min > fin - debut - 2 * MARGE_PASTILLES) return (min + max) / 2 - (debut + fin) / 2;
    if (min < debut + MARGE_PASTILLES) return min - (debut + MARGE_PASTILLES);
    if (max > fin - MARGE_PASTILLES) return max - (fin - MARGE_PASTILLES);
    return 0;
  };
  const dx = Math.round(axe(g, d, c.left, c.right));
  const dy = Math.round(axe(h, b, c.top, c.bottom));
  return dx === 0 && dy === 0 ? null : [dx, dy];
}

function visageHtml(m: CarteMembre) {
  return m.avatar_url
    ? `<img src="${esc(m.avatar_url)}" class="dm-face" alt="" loading="lazy">`
    : `<span class="dm-face" style="background:${esc(m.couleur)}">${esc(m.initiales)}</span>`;
}

export function CarteAnnuaire({ visibles, tous, moi }: { visibles: CarteMembre[]; tous: CarteMembre[]; moi: Annuaire["moi"] }) {
  const toile = useRef<HTMLDivElement>(null);
  const [L, setL] = useState<Leaflet | null>(null);
  const carte = useRef<LMap | null>(null);
  const calque = useRef<LLayerGroup | null>(null);
  const [zoom, setZoom] = useState(0);
  const [choisie, setChoisie] = useState<string | null>(null);
  // Les pastilles sont redessinées à chaque zoom et à chaque choix : le focus ne
  // doit pas tomber sur la page. Après un choix, il va au titre du panneau ;
  // après le zoom d'une pastille groupée, à la première pastille qui en sort.
  const titrePanneau = useRef<HTMLHeadingElement>(null);
  const [choix, setChoix] = useState(0);
  const focusVers = useRef<string[] | null>(null);

  const personnes = useMemo<Personne[]>(
    () =>
      visibles
        .filter((m): m is CarteMembre & { position: [number, number] } => m.position !== null)
        .map((m) => ({ ...m, cle: m.cle_commune ?? "", km: distance(moi.position, m.position) })),
    [visibles, moi.position],
  );
  const geolocalises = useMemo(() => tous.filter((m) => m.position !== null).length, [tous]);

  const communes = useMemo<Commune[]>(() => {
    const groupes = new Map<string, Commune>();
    personnes.forEach((p) => {
      if (!groupes.has(p.cle)) groupes.set(p.cle, { cle: p.cle, nom: p.commune || p.ville || "", personnes: [], lat: 0, lng: 0, mienne: false });
      groupes.get(p.cle)!.personnes.push(p);
    });
    return [...groupes.values()].map((g) => ({
      ...g,
      lat: g.personnes.reduce((t, p) => t + p.position[0], 0) / g.personnes.length,
      lng: g.personnes.reduce((t, p) => t + p.position[1], 0) / g.personnes.length,
      mienne: g.personnes.some((p) => p.id === moi.id),
    }));
  }, [personnes, moi.id]);

  const selection = communes.find((g) => g.cle === choisie) ?? null;

  // Leaflet, une fois, à l'ouverture de la carte.
  useEffect(() => {
    let vivant = true;
    void import("../../../../vendor/javascript/leaflet.js").then((mod) => vivant && setL(mod));
    return () => {
      vivant = false;
    };
  }, []);

  useEffect(() => {
    if (!L || !toile.current) return;
    const m = L.map(toile.current, { zoomControl: false, scrollWheelZoom: false }).setView(CENTRE, 8);
    L.control.zoom({ position: "bottomright", zoomInTitle: "Zoomer", zoomOutTitle: "Dézoomer" }).addTo(m);
    L.tileLayer(TUILES, { attribution: ATTRIBUTION, maxZoom: 19 }).addTo(m);
    calque.current = L.layerGroup().addTo(m);
    const surZoom = () => setZoom((z) => z + 1);
    m.on("zoomend", surZoom);
    carte.current = m;
    setZoom((z) => z + 1);
    return () => {
      m.off("zoomend", surZoom);
      m.remove();
      carte.current = null;
      calque.current = null;
    };
  }, [L]);

  const zoomerSur = (groupe: Commune[]) => {
    const m = carte.current;
    if (!L || !m || !toile.current) return;
    // Une marge à la mesure de la carte : 90 px sur un écran large, bien moins sur un téléphone.
    const marge = Math.round(Math.min(90, toile.current.clientWidth * 0.12));
    m.fitBounds(L.latLngBounds(groupe.map((g) => [g.lat, g.lng])), { padding: [marge, marge], maxZoom: ZOOM_SEPARATION });
  };

  const recadrer = () => {
    const m = carte.current;
    if (!m || !toile.current || communes.length === 0) return;
    // Sur un téléphone, toute la Wallonie tiendrait en une pastille : la carte
    // s'ouvre sur la commune du membre, s'il y a du monde autour.
    if (moi.position && toile.current.clientWidth < 600 && personnes.some((p) => p.km !== null && p.km < 40)) {
      m.setView(moi.position, 10);
      return;
    }
    if (communes.length === 1) m.setView([communes[0]!.lat, communes[0]!.lng], 11);
    else zoomerSur(communes);
  };

  // Les filtres changent : la sélection tombe si sa commune disparaît, et la carte se recadre.
  useEffect(() => {
    if (choisie && !communes.some((g) => g.cle === choisie)) setChoisie(null);
    carte.current?.invalidateSize();
    recadrer();
  }, [communes, L]); // eslint-disable-line react-hooks/exhaustive-deps

  // Les pastilles : la commune du membre d'abord, puis les plus peuplées.
  useEffect(() => {
    const m = carte.current;
    const groupe = calque.current;
    if (!L || !m || !groupe) return;
    const triees = [...communes].sort(
      (a, b) => Number(b.mienne) - Number(a.mienne) || b.personnes.length - a.personnes.length || a.nom.localeCompare(b.nom) || a.cle.localeCompare(b.cle),
    );
    const amas = placerPastilles(triees, (lat, lng) => m.latLngToLayerPoint([lat, lng]), m.getZoom(), colonnesPour(toile.current?.clientWidth ?? 0));
    // La pastille qui a le focus, retrouvée par ses communes une fois redessinée.
    const actif = document.activeElement;
    const tenue = actif instanceof HTMLElement && actif.dataset.cles && toile.current?.contains(actif) ? actif.dataset.cles.split("|") : null;
    const viser = focusVers.current ?? tenue;
    focusVers.current = null;
    let aFocaliser: HTMLElement | null = null;
    const eventails = new Map<string, HTMLElement[]>();
    groupe.clearLayers();
    amas.forEach((c) => {
      const tete = c.communes[0]!;
      const [dx, dy] = c.decalage;
      const plusieurs = c.communes.length > 1;
      const gens = c.communes.flatMap((g) => g.personnes);
      const visages = gens.slice(0, 3).map(visageHtml).join("");
      const classes = [
        "dm-place",
        plusieurs ? "dm-place--cluster" : "",
        !plusieurs && tete.cle === choisie ? "is-active" : "",
        c.communes.some((g) => g.mienne) ? "is-mine" : "",
      ]
        .filter(Boolean)
        .join(" ");
      const etiquette = plusieurs ? `${esc(tete.nom)} <em>+${c.communes.length - 1}</em><i>·</i>${gens.length}` : `${esc(tete.nom)}<i>·</i>${gens.length}`;
      const autres = c.communes.length - 1;
      const titre = plusieurs
        ? autres === 1
          ? `${tete.nom} et une commune proche, ${membres(gens.length)}. Touche pour les séparer.`
          : `${tete.nom} et ${autres} communes proches, ${membres(gens.length)}. Touche pour les séparer.`
        : `${tete.nom}, ${membres(gens.length)}`;
      const icone = L.divIcon({
        className: "dm-pin",
        html: `<span class="${classes}" data-testid="dir-map-place"><span class="dm-faces" aria-hidden="true">${visages}</span><span class="dm-place__label">${etiquette}</span></span>`,
        iconSize: [0, 0],
        // L'éventail : la pastille est décalée de (dx, dy) pixels depuis le point de sa commune.
        iconAnchor: [-dx, -dy],
      });
      const cles = c.communes.map((g) => g.cle);
      const ouvrir = () => {
        if (!plusieurs) return choisir(tete.cle);
        focusVers.current = cles;
        zoomerSur(c.communes);
      };
      const pastille = L.marker([c.ancre.lat, c.ancre.lng], { icon: icone, keyboard: true, title: titre, riseOnHover: true }).on("click", ouvrir).addTo(groupe);
      const el = pastille.getElement();
      if (!el) return;
      el.setAttribute("role", "button");
      el.setAttribute("aria-label", titre);
      el.dataset.cles = cles.join("|");
      // Entrée comme Espace, comme un bouton.
      el.addEventListener("keydown", (e) => {
        if (e.key !== "Enter" && e.key !== " ") return;
        e.preventDefault();
        ouvrir();
      });
      if (!aFocaliser && viser?.some((k) => cles.includes(k))) aFocaliser = el;
      if (dx !== 0 || dy !== 0) {
        el.dataset.eventail = c.ancre.cle;
        const place = el.querySelector<HTMLElement>(".dm-place");
        if (place) eventails.set(c.ancre.cle, [...(eventails.get(c.ancre.cle) ?? []), place]);
      }
    });
    // Un éventail doit tenir dans la carte : on la décale pour qu'aucune pastille
    // ne soit coupée au bord (le recadrage d'un groupe vise ses points, pas ses pastilles).
    // L'éventail visé (celui qu'on vient d'ouvrir ou qui a le focus), sinon le premier.
    const vise = [...eventails.values()].find((places) => places.some((p) => viser?.some((k) => p.parentElement?.dataset.cles?.split("|").includes(k))));
    const aMontrer = vise ?? eventails.values().next().value;
    if (aMontrer && toile.current) {
      const decalage = decalagePourVoir(toile.current, aMontrer);
      if (decalage) m.panBy(decalage, { animate: false });
    }
    (aFocaliser as HTMLElement | null)?.focus({ preventScroll: true });
  }, [L, communes, choisie, zoom]); // eslint-disable-line react-hooks/exhaustive-deps

  // Après un choix (pastille, commune du panneau, retour), le focus va au titre du nouveau panneau.
  useEffect(() => {
    if (choix > 0) titrePanneau.current?.focus();
  }, [choix]);

  const choisir = (cle: string | null) => {
    const suivante = cle === choisie ? null : cle;
    setChoisie(suivante);
    setChoix((n) => n + 1);
    const g = communes.find((p) => p.cle === suivante);
    // Revenir garde le zoom : on reste là où l'on regardait.
    if (g) carte.current?.panTo([g.lat, g.lng]);
  };

  return (
    <div className="dm-layout">
      <div className="an-map dm-map">
        <div ref={toile} className="an-map__canvas carte-leaflet" role="region" aria-label="Carte des membres par commune" data-testid="dir-map" />
        <div className="an-map__badge" data-testid="dir-map-badge">
          <Epingle />
          <span>{personnes.length <= 1 ? `${personnes.length} membre sur la carte` : `${personnes.length} membres sur la carte`}</span>
        </div>
        <p className="dm-privacy">Chaque pastille montre la commune, jamais l'adresse.</p>
        {geolocalises === 0 && (
          <div className="an-map__empty" data-testid="dir-map-empty">
            <span className="dm-empty-icon">
              <Epingle taille={24} />
            </span>
            <p className="dm-empty-title m-0">Aucune localisation renseignée</p>
            <p className="m-0 max-w-xs text-sm text-[var(--mh-ink-70)]">
              Les membres apparaîtront ici une fois qu'ils auront renseigné leur localisation dans leur profil.
            </p>
          </div>
        )}
      </div>
      <aside className="dm-panel" aria-label="Les membres sur la carte" data-testid="dir-map-panel">
        <Panneau titre={titrePanneau} selection={selection} communes={communes} personnes={personnes} moi={moi} choisir={choisir} />
        {!moi.position && (
          <p className="dm-panel__hint" data-testid="dir-map-hint">
            Ajoute ta commune à ta fiche pour voir qui vit près de chez toi.{" "}
            <Link to="/member/profile" className="mh-more">
              Compléter ma fiche
            </Link>
          </p>
        )}
      </aside>
    </div>
  );
}

function Panneau({
  titre,
  selection,
  communes,
  personnes,
  moi,
  choisir,
}: {
  titre: RefObject<HTMLHeadingElement | null>;
  selection: Commune | null;
  communes: Commune[];
  personnes: Personne[];
  moi: Annuaire["moi"];
  choisir: (cle: string | null) => void;
}) {
  const personne = <p className="dm-panel__none">Personne ne correspond à ce filtre ici.</p>;
  if (selection) {
    const gens = [...selection.personnes].sort((a, b) => (a.km ?? 0) - (b.km ?? 0) || a.nom.localeCompare(b.nom));
    return (
      <>
        <h2 ref={titre} tabIndex={-1} className="dm-panel__title focus:outline-none">
          {selection.nom}
        </h2>
        <p className="dm-panel__sub">{membres(selection.personnes.length)}</p>
        <Lignes gens={gens} moi={moi} avecDistance={false} />
        <button type="button" className="dm-back" onClick={() => choisir(null)}>
          {moi.position ? "Revenir aux plus proches" : "Toutes les communes"}
        </button>
      </>
    );
  }
  if (moi.position) {
    const proches = personnes
      .filter((p) => p.id !== moi.id)
      .sort((a, b) => (a.km ?? 0) - (b.km ?? 0))
      .slice(0, 6);
    return (
      <>
        <h2 ref={titre} tabIndex={-1} className="dm-panel__title focus:outline-none">
          Près de chez toi
        </h2>
        <p className="dm-panel__sub">{moi.commune ? `Autour de ${moi.commune}` : "Les plus proches de toi"}</p>
        {proches.length ? <Lignes gens={proches} moi={moi} avecDistance /> : personne}
      </>
    );
  }
  const triees = [...communes].sort((a, b) => b.personnes.length - a.personnes.length || a.nom.localeCompare(b.nom));
  return (
    <>
      <h2 ref={titre} tabIndex={-1} className="dm-panel__title focus:outline-none">
        Les communes
      </h2>
      <p className="dm-panel__sub">Touche une pastille pour voir qui y vit.</p>
      {triees.length ? (
        <div className="dm-communes">
          {triees.map((g) => (
            <button key={g.cle} type="button" className="dm-commune" onClick={() => choisir(g.cle)}>
              <span>{g.nom}</span>
              <b>{g.personnes.length}</b>
            </button>
          ))}
        </div>
      ) : (
        personne
      )}
    </>
  );
}

function Lignes({ gens, moi, avecDistance }: { gens: Personne[]; moi: Annuaire["moi"]; avecDistance: boolean }) {
  const maCommune = moi.cle_commune;
  return (
    <div className="dm-rows">
      {gens.map((p) => {
        // Les positions sont celles des communes : deux communes voisines peuvent
        // tomber au même point, d'où « Ta commune » sur le nom, pas sur la distance.
        const cote =
          p.id === moi.id
            ? "C'est toi"
            : !avecDistance || p.km === null
              ? null
              : maCommune === p.cle
                ? "Ta commune"
                : p.km < 1
                  ? "Moins d'1 km"
                  : `${Math.round(p.km)} km`;
        const tags = p.competences.slice(0, 2).join(", ");
        return (
          <Link key={p.id} to={`/member/directory/${p.id}`} className="dm-row link-plain" data-testid="dir-map-row">
            {p.avatar_url ? (
              <img src={p.avatar_url} className="dm-row__face" alt="" loading="lazy" />
            ) : (
              <span className="dm-row__face" style={{ background: p.couleur }} aria-hidden="true">
                {p.initiales}
              </span>
            )}
            <span className="dm-row__text">
              <b>{p.nom}</b>
              {tags && (
                <small>
                  <span className="sr-only">, </span>
                  {tags}
                </small>
              )}
            </span>
            {cote && (
              <span className="dm-row__km">
                <span className="sr-only">, </span>
                {cote}
              </span>
            )}
          </Link>
        );
      })}
    </div>
  );
}

export function Epingle({ taille = 14 }: { taille?: number }) {
  return (
    <svg
      width={taille}
      height={taille}
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="2"
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
    >
      <path d="M20 10c0 6-8 12-8 12s-8-6-8-12a8 8 0 0 1 16 0z" />
      <circle cx="12" cy="10" r="3" />
    </svg>
  );
}
