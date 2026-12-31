import { type RefObject, useEffect, useMemo, useRef, useState } from "react";
import { Link } from "react-router";
import type { Directory, MemberCard } from "../../api/directory";
import { columnsFor, placeBadges, ZOOM_SEPARATION } from "./cardBadges";

// La carte de l'annuaire, comme la v1 (my_semisto_directory_controller.js,
// refonte du 2026-11-04) : une pastille par COMMUNE, jamais l'adresse, avec les
// visages empilés et « Namur · 31 » ; deux communes qui se chevaucheraient à
// l'écran partagent une pastille « Namur +2 », qu'un clic ouvre en zoomant ;
// quand le zoom ne peut plus les séparer (positions arrondies à la commune par
// le serveur), elles s'ouvrent en éventail (cardBadges.ts). À
// côté, le panneau : la commune choisie, sinon « Près de chez toi », sinon la
// liste des communes. La recherche et la compétence filtrent la carte comme la
// liste (la page passe les membres déjà filtrés).
//
// Leaflet est celui que la v1 vendorise, chargé à la première ouverture de la
// carte seulement, et détruit au démontage.
type Leaflet = typeof import("../../../../vendor/javascript/leaflet.js");
type LMap = import("../../../../vendor/javascript/leaflet.js").Map;
type LLayerGroup = import("../../../../vendor/javascript/leaflet.js").LayerGroup;

type Person = MemberCard & { position: [number, number]; cle: string; km: number | null };
type Municipality = { cle: string; nom: string; personnes: Person[]; lat: number; lng: number; mine: boolean };

const CENTER: [number, number] = [50.35, 4.85];
const TILES = "https://tile.openstreetmap.org/{z}/{x}/{y}.png";
const ATTRIBUTION = "&copy; <a href='https://www.openstreetmap.org/copyright'>OpenStreetMap</a>";

const esc = (v: unknown) => String(v ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c] as string);

const members = (n: number) => (n <= 1 ? `${n} membre` : `${n} membres`);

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
const BADGE_MARGIN = 8;
export function offsetForSee(card: HTMLElement, badges: HTMLElement[]): [number, number] | null {
  if (badges.length === 0) return null;
  const c = card.getBoundingClientRect();
  const boxes = badges.map((p) => p.getBoundingClientRect());
  const g = Math.min(...boxes.map((b) => b.left));
  const d = Math.max(...boxes.map((b) => b.right));
  const h = Math.min(...boxes.map((b) => b.top));
  const b = Math.max(...boxes.map((r) => r.bottom));
  const axis = (min: number, max: number, start: number, end: number) => {
    if (max - min > end - start - 2 * BADGE_MARGIN) return (min + max) / 2 - (start + end) / 2;
    if (min < start + BADGE_MARGIN) return min - (start + BADGE_MARGIN);
    if (max > end - BADGE_MARGIN) return max - (end - BADGE_MARGIN);
    return 0;
  };
  const dx = Math.round(axis(g, d, c.left, c.right));
  const dy = Math.round(axis(h, b, c.top, c.bottom));
  return dx === 0 && dy === 0 ? null : [dx, dy];
}

function faceHtml(m: MemberCard) {
  return m.avatar_url
    ? `<img src="${esc(m.avatar_url)}" class="dm-face" alt="" loading="lazy">`
    : `<span class="dm-face" style="background:${esc(m.couleur)}">${esc(m.initiales)}</span>`;
}

export function DirectoryCard({ visible, all, moi: me }: { visible: MemberCard[]; all: MemberCard[]; moi: Directory["moi"] }) {
  const canvas = useRef<HTMLDivElement>(null);
  const [L, setL] = useState<Leaflet | null>(null);
  const card = useRef<LMap | null>(null);
  const layer = useRef<LLayerGroup | null>(null);
  const [zoom, setZoom] = useState(0);
  const [chosen, setChosen] = useState<string | null>(null);
  // Les pastilles sont redessinées à chaque zoom et à chaque choix : le focus ne
  // doit pas tomber sur la page. Après un choix, il va au titre du panneau ;
  // après le zoom d'une pastille groupée, à la première pastille qui en sort.
  const panelTitle = useRef<HTMLHeadingElement>(null);
  const [choice, setChoice] = useState(0);
  const focusTo = useRef<string[] | null>(null);

  const persons = useMemo<Person[]>(
    () =>
      visible
        .filter((m): m is MemberCard & { position: [number, number] } => m.position !== null)
        .map((m) => ({ ...m, cle: m.municipality_key ?? "", km: distance(me.position, m.position) })),
    [visible, me.position],
  );
  const geolocated = useMemo(() => all.filter((m) => m.position !== null).length, [all]);

  const municipalities = useMemo<Municipality[]>(() => {
    const groups = new Map<string, Municipality>();
    persons.forEach((p) => {
      if (!groups.has(p.cle)) groups.set(p.cle, { cle: p.cle, nom: p.commune || p.city || "", personnes: [], lat: 0, lng: 0, mine: false });
      groups.get(p.cle)!.personnes.push(p);
    });
    return [...groups.values()].map((g) => ({
      ...g,
      lat: g.personnes.reduce((t, p) => t + p.position[0], 0) / g.personnes.length,
      lng: g.personnes.reduce((t, p) => t + p.position[1], 0) / g.personnes.length,
      mine: g.personnes.some((p) => p.id === me.id),
    }));
  }, [persons, me.id]);

  const selection = municipalities.find((g) => g.cle === chosen) ?? null;

  // Leaflet, une fois, à l'ouverture de la carte.
  useEffect(() => {
    let live = true;
    void import("../../../../vendor/javascript/leaflet.js").then((mod) => live && setL(mod));
    return () => {
      live = false;
    };
  }, []);

  useEffect(() => {
    if (!L || !canvas.current) return;
    const m = L.map(canvas.current, { zoomControl: false, scrollWheelZoom: false }).setView(CENTER, 8);
    L.control.zoom({ position: "bottomright", zoomInTitle: "Zoomer", zoomOutTitle: "Dézoomer" }).addTo(m);
    L.tileLayer(TILES, { attribution: ATTRIBUTION, maxZoom: 19 }).addTo(m);
    layer.current = L.layerGroup().addTo(m);
    const onZoom = () => setZoom((z) => z + 1);
    m.on("zoomend", onZoom);
    card.current = m;
    setZoom((z) => z + 1);
    return () => {
      m.off("zoomend", onZoom);
      m.remove();
      card.current = null;
      layer.current = null;
    };
  }, [L]);

  const zoomOn = (group: Municipality[]) => {
    const m = card.current;
    if (!L || !m || !canvas.current) return;
    // Une marge à la mesure de la carte : 90 px sur un écran large, bien moins sur un téléphone.
    const margin = Math.round(Math.min(90, canvas.current.clientWidth * 0.12));
    m.fitBounds(L.latLngBounds(group.map((g) => [g.lat, g.lng])), { padding: [margin, margin], maxZoom: ZOOM_SEPARATION });
  };

  const crop = () => {
    const m = card.current;
    if (!m || !canvas.current || municipalities.length === 0) return;
    // Sur un téléphone, toute la Wallonie tiendrait en une pastille : la carte
    // s'ouvre sur la commune du membre, s'il y a du monde autour.
    if (me.position && canvas.current.clientWidth < 600 && persons.some((p) => p.km !== null && p.km < 40)) {
      m.setView(me.position, 10);
      return;
    }
    if (municipalities.length === 1) m.setView([municipalities[0]!.lat, municipalities[0]!.lng], 11);
    else zoomOn(municipalities);
  };

  // Les filtres changent : la sélection tombe si sa commune disparaît, et la carte se recadre.
  useEffect(() => {
    if (chosen && !municipalities.some((g) => g.cle === chosen)) setChosen(null);
    card.current?.invalidateSize();
    crop();
  }, [municipalities, L]); // eslint-disable-line react-hooks/exhaustive-deps

  // Les pastilles : la commune du membre d'abord, puis les plus peuplées.
  useEffect(() => {
    const m = card.current;
    const group = layer.current;
    if (!L || !m || !group) return;
    const sorted = [...municipalities].sort(
      (a, b) => Number(b.mine) - Number(a.mine) || b.personnes.length - a.personnes.length || a.nom.localeCompare(b.nom) || a.cle.localeCompare(b.cle),
    );
    const cluster = placeBadges(sorted, (lat, lng) => m.latLngToLayerPoint([lat, lng]), m.getZoom(), columnsFor(canvas.current?.clientWidth ?? 0));
    // La pastille qui a le focus, retrouvée par ses communes une fois redessinée.
    const active = document.activeElement;
    const outfit = active instanceof HTMLElement && active.dataset.cles && canvas.current?.contains(active) ? active.dataset.cles.split("|") : null;
    const aim = focusTo.current ?? outfit;
    focusTo.current = null;
    let toFocus: HTMLElement | null = null;
    const fans = new Map<string, HTMLElement[]>();
    group.clearLayers();
    cluster.forEach((c) => {
      const head = c.municipalities[0]!;
      const [dx, dy] = c.offset;
      const several = c.municipalities.length > 1;
      const people = c.municipalities.flatMap((g) => g.personnes);
      const faces = people.slice(0, 3).map(faceHtml).join("");
      const classes = [
        "dm-place",
        several ? "dm-place--cluster" : "",
        !several && head.cle === chosen ? "is-active" : "",
        c.municipalities.some((g) => g.mine) ? "is-mine" : "",
      ]
        .filter(Boolean)
        .join(" ");
      const label = several ? `${esc(head.nom)} <em>+${c.municipalities.length - 1}</em><i>·</i>${people.length}` : `${esc(head.nom)}<i>·</i>${people.length}`;
      const other = c.municipalities.length - 1;
      const title = several
        ? other === 1
          ? `${head.nom} et une commune proche, ${members(people.length)}. Touche pour les séparer.`
          : `${head.nom} et ${other} communes proches, ${members(people.length)}. Touche pour les séparer.`
        : `${head.nom}, ${members(people.length)}`;
      const icon = L.divIcon({
        className: "dm-pin",
        html: `<span class="${classes}" data-testid="dir-map-place"><span class="dm-faces" aria-hidden="true">${faces}</span><span class="dm-place__label">${label}</span></span>`,
        iconSize: [0, 0],
        // L'éventail : la pastille est décalée de (dx, dy) pixels depuis le point de sa commune.
        iconAnchor: [-dx, -dy],
      });
      const keys = c.municipalities.map((g) => g.cle);
      const open = () => {
        if (!several) return choose(head.cle);
        focusTo.current = keys;
        zoomOn(c.municipalities);
      };
      const badge = L.marker([c.anchor.lat, c.anchor.lng], { icon: icon, keyboard: true, title: title, riseOnHover: true }).on("click", open).addTo(group);
      const el = badge.getElement();
      if (!el) return;
      el.setAttribute("role", "button");
      el.setAttribute("aria-label", title);
      el.dataset.cles = keys.join("|");
      // Entrée comme Espace, comme un bouton.
      el.addEventListener("keydown", (e) => {
        if (e.key !== "Enter" && e.key !== " ") return;
        e.preventDefault();
        open();
      });
      if (!toFocus && aim?.some((k) => keys.includes(k))) toFocus = el;
      if (dx !== 0 || dy !== 0) {
        el.dataset.eventail = c.anchor.cle;
        const place = el.querySelector<HTMLElement>(".dm-place");
        if (place) fans.set(c.anchor.cle, [...(fans.get(c.anchor.cle) ?? []), place]);
      }
    });
    // Un éventail doit tenir dans la carte : on la décale pour qu'aucune pastille
    // ne soit coupée au bord (le recadrage d'un groupe vise ses points, pas ses pastilles).
    // L'éventail visé (celui qu'on vient d'ouvrir ou qui a le focus), sinon le premier.
    const aimed = [...fans.values()].find((seats) => seats.some((p) => aim?.some((k) => p.parentElement?.dataset.cles?.split("|").includes(k))));
    const toShow = aimed ?? fans.values().next().value;
    if (toShow && canvas.current) {
      const offset = offsetForSee(canvas.current, toShow);
      if (offset) m.panBy(offset, { animate: false });
    }
    (toFocus as HTMLElement | null)?.focus({ preventScroll: true });
  }, [L, municipalities, chosen, zoom]); // eslint-disable-line react-hooks/exhaustive-deps

  // Après un choix (pastille, commune du panneau, retour), le focus va au titre du nouveau panneau.
  useEffect(() => {
    if (choice > 0) panelTitle.current?.focus();
  }, [choice]);

  const choose = (key: string | null) => {
    const next = key === chosen ? null : key;
    setChosen(next);
    setChoice((n) => n + 1);
    const g = municipalities.find((p) => p.cle === next);
    // Revenir garde le zoom : on reste là où l'on regardait.
    if (g) card.current?.panTo([g.lat, g.lng]);
  };

  return (
    <div className="dm-layout">
      <div className="an-map dm-map">
        <div ref={canvas} className="an-map__canvas carte-leaflet" role="region" aria-label="Carte des membres par commune" data-testid="dir-map" />
        <div className="an-map__badge" data-testid="dir-map-badge">
          <Pinned />
          <span>{persons.length <= 1 ? `${persons.length} membre sur la carte` : `${persons.length} membres sur la carte`}</span>
        </div>
        <p className="dm-privacy">Chaque pastille montre la commune, jamais l'adresse.</p>
        {geolocated === 0 && (
          <div className="an-map__empty" data-testid="dir-map-empty">
            <span className="dm-empty-icon">
              <Pinned taille={24} />
            </span>
            <p className="dm-empty-title m-0">Aucune localisation renseignée</p>
            <p className="m-0 max-w-xs text-sm text-[var(--mh-ink-70)]">
              Les membres apparaîtront ici une fois qu'ils auront renseigné leur localisation dans leur profil.
            </p>
          </div>
        )}
      </div>
      <aside className="dm-panel" aria-label="Les membres sur la carte" data-testid="dir-map-panel">
        <Panel titre={panelTitle} selection={selection} municipalities={municipalities} personnes={persons} moi={me} choose={choose} />
        {!me.position && (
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

function Panel({
  titre: title,
  selection,
  municipalities: municipalities,
  personnes: persons,
  moi: me,
  choose,
}: {
  titre: RefObject<HTMLHeadingElement | null>;
  selection: Municipality | null;
  municipalities: Municipality[];
  personnes: Person[];
  moi: Directory["moi"];
  choose: (key: string | null) => void;
}) {
  const person = <p className="dm-panel__none">Personne ne correspond à ce filtre ici.</p>;
  if (selection) {
    const people = [...selection.personnes].sort((a, b) => (a.km ?? 0) - (b.km ?? 0) || a.nom.localeCompare(b.nom));
    return (
      <>
        <h2 ref={title} tabIndex={-1} className="dm-panel__title focus:outline-none">
          {selection.nom}
        </h2>
        <p className="dm-panel__sub">{members(selection.personnes.length)}</p>
        <Rows people={people} moi={me} withDistance={false} />
        <button type="button" className="dm-back" onClick={() => choose(null)}>
          {me.position ? "Revenir aux plus proches" : "Toutes les communes"}
        </button>
      </>
    );
  }
  if (me.position) {
    const near = persons
      .filter((p) => p.id !== me.id)
      .sort((a, b) => (a.km ?? 0) - (b.km ?? 0))
      .slice(0, 6);
    return (
      <>
        <h2 ref={title} tabIndex={-1} className="dm-panel__title focus:outline-none">
          Près de chez toi
        </h2>
        <p className="dm-panel__sub">{me.commune ? `Autour de ${me.commune}` : "Les plus proches de toi"}</p>
        {near.length ? <Rows people={near} moi={me} withDistance /> : person}
      </>
    );
  }
  const sorted = [...municipalities].sort((a, b) => b.personnes.length - a.personnes.length || a.nom.localeCompare(b.nom));
  return (
    <>
      <h2 ref={title} tabIndex={-1} className="dm-panel__title focus:outline-none">
        Les communes
      </h2>
      <p className="dm-panel__sub">Touche une pastille pour voir qui y vit.</p>
      {sorted.length ? (
        <div className="dm-communes">
          {sorted.map((g) => (
            <button key={g.cle} type="button" className="dm-commune" onClick={() => choose(g.cle)}>
              <span>{g.nom}</span>
              <b>{g.personnes.length}</b>
            </button>
          ))}
        </div>
      ) : (
        person
      )}
    </>
  );
}

function Rows({ people, moi: me, withDistance }: { people: Person[]; moi: Directory["moi"]; withDistance: boolean }) {
  const myMunicipality = me.municipality_key;
  return (
    <div className="dm-rows">
      {people.map((p) => {
        // Les positions sont celles des communes : deux communes voisines peuvent
        // tomber au même point, d'où « Ta commune » sur le nom, pas sur la distance.
        const side =
          p.id === me.id
            ? "C'est toi"
            : !withDistance || p.km === null
              ? null
              : myMunicipality === p.cle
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
            {side && (
              <span className="dm-row__km">
                <span className="sr-only">, </span>
                {side}
              </span>
            )}
          </Link>
        );
      })}
    </div>
  );
}

export function Pinned({ taille: size = 14 }: { taille?: number }) {
  return (
    <svg
      width={size}
      height={size}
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
