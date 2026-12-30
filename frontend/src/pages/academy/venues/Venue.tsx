import { useState, type ReactNode } from "react";
import { Link, useParams } from "react-router";
import { useVenue, type Venue as VenueData, type VenuePhoto, type VenueSheet } from "../../../api/academyVenues";
import { RichText } from "../../../components/RichText";
import { yearMonth } from "../../../lib/dates";
import { useWideScreen } from "../../../lib/wideScreen";
import { textDirectionsLink } from "../../../lib/directions";
import { classesButton } from "../../../ui/Button";
import { Chip } from "../../../ui/Chip";
import { Icon, type IconName } from "../../../ui/Icon";
import { Breadcrumb } from "../../../ui/Navigation";
import { card as cardClass, focus, AppLink, useLens } from "../AcademyLayout";
import { AddPhoto } from "./AddPhoto";
import { ChooseButton } from "./choose";
import { useCriteria, VENUES } from "./criteria";
import { distance, NEEDS, ORIGINS, tariffs, type Need } from "./fit";
import { PointMap } from "./PointMap";
import { Reserved } from "./Reserved";

// The sheet of a venue: its photos first, what is there, how to get there, what
// it costs, the team's notes for the day, and « Choisir ce lieu ».

export function Venue() {
  const id = Number(useParams().id);
  const allowed = useLens();
  const request = useVenue(Number.isInteger(id) ? id : 0, allowed === true);
  return (
    <div className="flex min-w-0 max-w-page flex-col gap-4 md:gap-6">
      <Reserved allowed={allowed} request={request} loading="Chargement du lieu…" failure="Impossible de charger le lieu.">
        {(d) => <Sheet key={d.venue.id} d={d} />}
      </Reserved>
    </div>
  );
}

const capital = (text: string) => text.charAt(0).toUpperCase() + text.slice(1);

function subtitle(v: VenueData) {
  const place = v.kind && v.town ? `${capital(v.kind)} à ${v.town}` : v.kind ? capital(v.kind) : v.town;
  const point = v.point;
  const from = point && ORIGINS.slice(0, 2).map((o) => `${distance(o.point, point)} km de ${o.name}`).join(", ");
  return [place, from && `${from} à vol d'oiseau`].filter(Boolean).join(" · ");
}

function Sheet({ d }: { d: VenueSheet }) {
  const v = d.venue;
  const c = useCriteria();
  const wide = useWideScreen();
  const [adding, setAdding] = useState(false);
  const session = d.sessions.find((s) => s.id === c.session) ?? null;
  const edit = `${VENUES}/${v.id}/edit`;
  const types = d.types.filter((t) => v.compatible_type_ids.includes(t.id));

  return (
    <>
      <header className="flex flex-col md:gap-1">
        {wide ? (
          <Breadcrumb items={[{ libelle: "Lieux", to: c.to() }, { libelle: v.name }]} />
        ) : (
          <Link to={c.to()} className={`-mt-2 inline-flex min-h-11 items-center gap-1 self-start text-sm font-bold text-prune no-underline ${focus}`}>
            <Icon name="chevronLeft" size={18} />
            Lieux
          </Link>
        )}
        <div className="flex flex-wrap items-end justify-between gap-x-6 gap-y-3.5">
          <div className="min-w-0 max-md:px-1">
            <h1 className="m-0 text-[28px] font-black leading-[1.08] tracking-[-.02em] [overflow-wrap:anywhere] md:text-[44px]">{v.name}</h1>
            <p className="m-0 mt-1.5 text-sm text-texte-discret md:text-[15px]">{subtitle(v)}</p>
          </div>
          {wide && (
            <div data-page-actions="" className="flex flex-wrap gap-2">
              <Link to={edit} className={classesButton("secondary", true)}>
                <Icon name="pencil" size={15} />
                Modifier
              </Link>
              <ChooseButton venue={v} session={session} sessions={d.sessions} />
            </div>
          )}
        </div>
      </header>

      {wide ? <Gallery photos={v.photos} name={v.name} onAdd={() => setAdding(true)} /> : <Swipe photos={v.photos} name={v.name} onAdd={() => setAdding(true)} />}

      {!wide && (
        <div className="flex gap-2">
          {v.address && (
            <a href={textDirectionsLink(v.address)} target="_blank" rel="noopener noreferrer" className={`${classesButton("secondary")} !h-[46px] flex-1 !px-2`}>
              <Icon name="place" size={17} />
              Itinéraire
            </a>
          )}
          <button type="button" onClick={() => setAdding(true)} className={`${classesButton("secondary")} !h-[46px] flex-1 !px-2`}>
            <Icon name="camera" size={17} />
            Ajouter une photo
          </button>
          <Link to={edit} aria-label="Modifier" className={`${classesButton("secondary")} !h-[46px] !w-[46px] flex-none !px-0`}>
            <Icon name="pencil" size={17} />
          </Link>
        </div>
      )}

      <div className="flex flex-wrap items-start gap-4 md:gap-6">
        <div className="flex min-w-0 flex-[1.7_1_440px] flex-col gap-4 max-md:basis-full md:gap-6">
          <Facts v={v} edit={edit} />
          <Card title="Le jour J" hint="Notes de l'équipe, visibles seulement par les organisateur·rices">
            {v.day_notes_html ? <RichText html={v.day_notes_html} /> : <Missing edit={edit}>Où se garer, qui a la clé, comment allumer le chauffage…</Missing>}
          </Card>
          <History history={v.history} />
        </div>
        <aside className="flex min-w-0 flex-[1_1_280px] flex-col gap-4 max-md:basis-full md:gap-6">
          <section aria-labelledby="venue-way" className={`${cardClass} overflow-hidden`}>
            {v.point && <PointMap point={v.point} label={v.address || v.name} className="h-[190px]" />}
            <div className="px-5 py-[18px]">
              <h2 id="venue-way" className="m-0 mb-1.5 text-[17px] font-black">
                Venir
              </h2>
              {v.address ? <p className="m-0 text-sm leading-normal">{v.address}</p> : <Missing edit={edit}>Pas encore d'adresse.</Missing>}
              {v.has_public_transport !== null && (
                <p className="m-0 whitespace-pre-line text-sm leading-normal">
                  {v.has_public_transport ? v.public_transport_details || "Bus ou train à proximité." : "Pas de bus ni de train à proximité."}
                </p>
              )}
              {v.address && wide && (
                <a href={textDirectionsLink(v.address)} target="_blank" rel="noopener noreferrer" className={`${classesButton("secondary")} mt-3`}>
                  <Icon name="place" size={15} />
                  Itinéraire
                </a>
              )}
            </div>
          </section>
          <section aria-labelledby="venue-cost" className={`${cardClass} px-5 py-[18px]`}>
            <h2 id="venue-cost" className="m-0 mb-2 text-[17px] font-black">
              Coût
            </h2>
            {v.pricing.trim() ? (
              <ul className="m-0 list-none p-0">
                {tariffs(v.pricing).map((t, i) =>
                  t.amount ? (
                    <li key={i} className="flex justify-between gap-3 border-t border-encre/8 py-2 text-sm">
                      <span>{t.label}</span>
                      <strong className="text-right">{t.amount}</strong>
                    </li>
                  ) : (
                    <li key={i} className="pt-2 text-[13px] text-texte-discret">
                      {t.label}
                    </li>
                  ),
                )}
              </ul>
            ) : (
              <Missing edit={edit}>Pas encore renseigné.</Missing>
            )}
          </section>
          {(types.length > 0 || v.booking_contact || v.website_url) && (
            <section aria-labelledby="venue-for" className={`${cardClass} px-5 py-[18px]`}>
              <h2 id="venue-for" className="m-0 mb-2.5 text-[17px] font-black">
                {types.length > 0 ? "Convient pour" : "Contact"}
              </h2>
              {types.length > 0 && (
                <ul className="m-0 mb-3 flex list-none flex-wrap gap-1.5 p-0">
                  {types.map((t) => (
                    <li key={t.id}>
                      <Chip>{t.name}</Chip>
                    </li>
                  ))}
                </ul>
              )}
              {v.booking_contact && (
                <p className="m-0 text-sm [overflow-wrap:anywhere]">
                  Réserver : <Contact text={v.booking_contact} />
                </p>
              )}
              {v.website_url && (
                <p className="m-0 mt-1 text-sm [overflow-wrap:anywhere]">
                  <a href={v.website_url} target="_blank" rel="noopener noreferrer" className={`text-prune underline ${focus}`}>
                    {v.website_url.replace(/^https?:\/\/(www\.)?/, "").replace(/\/$/, "")}
                  </a>
                </p>
              )}
            </section>
          )}
          {v.old_photo_urls.length > 0 && (
            <section aria-labelledby="venue-links" className={`${cardClass} px-5 py-[18px]`}>
              <h2 id="venue-links" className="m-0 mb-2 text-[17px] font-black">
                Liens vers des photos
              </h2>
              <ul className="m-0 list-none p-0 text-sm">
                {v.old_photo_urls.map((url) => (
                  <li key={url}>
                    <a href={url} target="_blank" rel="noopener noreferrer" className={`inline-flex min-h-8 max-w-full items-center text-prune underline ${focus}`}>
                      <span className="truncate">{url.replace(/^https?:\/\//, "")}</span>
                    </a>
                  </li>
                ))}
              </ul>
            </section>
          )}
        </aside>
      </div>

      {!wide && (
        // Above the app's own bar at the bottom of a phone.
        <div className="sticky bottom-[calc(3.75rem+env(safe-area-inset-bottom))] z-[9] -mx-3 border-t border-encre/10 bg-white px-3 py-2.5">
          <ChooseButton venue={v} session={session} sessions={d.sessions} up />
        </div>
      )}
      {adding && <AddPhoto venue={v} onClose={() => setAdding(false)} />}
    </>
  );
}

function Card({ title, hint, children }: { title: string; hint?: string; children: ReactNode }) {
  return (
    <section aria-label={title} className={`${cardClass} px-[18px] py-[18px] md:px-6 md:py-[22px]`}>
      <h2 className="m-0 text-lg font-black md:text-[19px]">{title}</h2>
      {hint && <p className="m-0 mt-0.5 text-[13px] text-texte-discret">{hint}</p>}
      <div className="mt-3">{children}</div>
    </section>
  );
}

function Missing({ edit, children }: { edit: string; children: ReactNode }) {
  return (
    <p className="m-0 text-sm text-texte-discret">
      {children}{" "}
      <Link to={edit} className={`font-bold text-prune underline max-md:inline-flex max-md:min-h-11 max-md:items-center ${focus}`}>
        Compléter
      </Link>
    </p>
  );
}

const HERE: Record<Exclude<Need, "transport">, { title: string; icon: IconName }> = {
  room: { title: "Salle", icon: "room" },
  accommodation: { title: "Dormir sur place", icon: "bed" },
  kitchen: { title: "Cuisine", icon: "pot" },
  forest_garden: { title: "Jardin-forêt", icon: "tree" },
};

function Facts({ v, edit }: { v: VenueData; edit: string }) {
  const order = ["room", "accommodation", "kitchen", "forest_garden"] as const;
  const rules = order.map((key) => ({ ...NEEDS.find((n) => n.key === key)!, ...HERE[key], id: key }));
  const there = rules.filter((r) => v[r.fact]);
  const lacking = rules.filter((r) => v[r.fact] === false).map((r) => r.lacking);
  const unknown = [v.capacity === null && "le nombre de places", ...rules.filter((r) => v[r.fact] === null).map((r) => r.unknown)].filter(Boolean);
  const people = v.capacity === null ? null : `${v.capacity} pers.`;
  const list = new Intl.ListFormat("fr", { type: "conjunction" });

  return (
    <Card title="Ce qu'on y trouve">
      {(there.length > 0 || people) && (
        <ul className="m-0 list-none p-0">
          {people && !v.has_room && <Fact icon="contacts" title="Places" side={people} />}
          {there.map((r) => (
            <Fact key={r.id} icon={r.icon} title={r.title} details={v[r.details] as string} side={r.id === "room" ? people : null} />
          ))}
        </ul>
      )}
      {lacking.length > 0 && <p className="m-0 border-t border-encre/8 pt-3 text-sm text-texte-discret">{capital(lacking.join(", "))}.</p>}
      {unknown.length > 0 && (
        <div className={there.length > 0 || people || lacking.length > 0 ? "mt-3 border-t border-encre/8 pt-3" : ""}>
          <Missing edit={edit}>On ne sait pas encore pour {list.format(unknown as string[])}.</Missing>
        </div>
      )}
    </Card>
  );
}

function Fact({ icon, title, details, side }: { icon: IconName; title: string; details?: string; side: string | null }) {
  return (
    <li className="flex gap-3.5 border-t border-encre/8 py-[13px]">
      <span className="flex-none pt-px text-prune">
        <Icon name={icon} size={20} />
      </span>
      <span className="min-w-0 flex-1">
        <strong>{title}</strong>
        {details && <span className="mt-0.5 block whitespace-pre-line text-sm text-encre-douce">{details}</span>}
      </span>
      {side && <span className="flex-none text-right text-sm font-bold">{side}</span>}
    </li>
  );
}

const SHOWN_HISTORY = 6;

function History({ history }: { history: VenueData["history"] }) {
  const [all, setAll] = useState(false);
  const shown = all ? history : history.slice(0, SHOWN_HISTORY);
  const when = (h: VenueData["history"][number]) => {
    const people = h.cancelled ? "annulée" : `${h.people} ${h.upcoming ? "inscrit·e" : "participant·e"}${h.people > 1 ? "s" : ""}`;
    return [h.starts_on ? capital(yearMonth(h.starts_on)) : "Sans date", people].join(" · ");
  };
  return (
    <Card title="Nos activités ici">
      {history.length === 0 ? (
        <p className="m-0 text-sm text-texte-discret">Aucune pour l'instant.</p>
      ) : (
        <ul className="m-0 list-none p-0">
          {shown.map((h) => (
            <li key={h.id} className="flex flex-wrap items-center justify-between gap-x-3.5 gap-y-1 border-t border-encre/8 py-[11px]">
              <AppLink url={h.url} className={`text-[15px] font-bold text-encre underline-offset-2 hover:underline [&:not(:hover)]:no-underline ${focus}`}>
                {h.name}
              </AppLink>
              <span className="text-sm text-texte-discret">{when(h)}</span>
            </li>
          ))}
        </ul>
      )}
      {history.length > shown.length && (
        <button type="button" onClick={() => setAll(true)} className={`min-h-11 border-t border-encre/8 text-sm font-bold text-prune underline ${focus}`}>
          Voir les {history.length} activités
        </button>
      )}
    </Card>
  );
}

function Contact({ text }: { text: string }) {
  const value = text.trim();
  const contactLink = /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(value) ? `mailto:${value}` : /^https?:\/\/\S+$/i.test(value) ? value : /^\+?[\d\s./()-]{8,}$/.test(value) ? `tel:${value.replace(/[^\d+]/g, "")}` : null;
  return contactLink ? (
    <a href={contactLink} className={`text-prune underline ${focus}`}>
      {value}
    </a>
  ) : (
    <>{value}</>
  );
}

// ── The photos ─────────────────────────────────────────────────────────────

// The app's own viewer enlarges any image that carries `data-enlarge`.
const enlarge = (p: VenuePhoto) => ({ tabIndex: 0, role: "button", "data-enlarge": "", "aria-label": p.caption ? `Agrandir la photo : ${p.caption}` : "Agrandir la photo" });
const named = (p: VenuePhoto, name: string) => p.caption || `Photo de ${name}`;

function NoPhoto({ onAdd }: { onAdd: () => void }) {
  return (
    <button
      type="button"
      onClick={onAdd}
      className={`flex h-[180px] w-full flex-col items-center justify-center gap-1.5 rounded-carte border-[1.5px] border-dashed border-filet-champ bg-fond-vide px-4 text-center text-encre hover:bg-white md:h-[220px] ${focus}`}
    >
      <Icon name="camera" size={26} />
      <strong className="text-[15px]">Ajouter une photo</strong>
      <span className="text-[13px] text-texte-discret">La salle, l'entrée, le terrain : ce qui aide à choisir</span>
    </button>
  );
}

function Gallery({ photos, name, onAdd }: { photos: VenuePhoto[]; name: string; onAdd: () => void }) {
  const [at, setAt] = useState(0);
  const i = Math.min(at, photos.length - 1);
  const photo = photos[i];
  if (!photo) return <NoPhoto onAdd={onAdd} />;
  const turn = (by: number) => setAt((i + by + photos.length) % photos.length);
  const arrow = `flex size-[34px] items-center justify-center rounded-full text-encre hover:bg-canevas ${focus}`;
  return (
    <section aria-label="Photos" className="flex flex-col gap-2.5">
      <figure className="relative m-0 h-[440px] overflow-hidden rounded-carte bg-encre">
        <img key={photo.id} src={photo.url} alt={named(photo, name)} {...enlarge(photo)} className={`block size-full cursor-zoom-in object-cover ${focus} focus-visible:-outline-offset-4`} />
        {photo.caption && <figcaption className="pointer-events-none absolute bottom-4 left-4 max-w-[70%] rounded-menu bg-encre/86 px-4 py-[9px] text-[15px] leading-snug text-white">{photo.caption}</figcaption>}
        {photos.length > 1 && (
          <div className="absolute bottom-4 right-4 flex items-center gap-1.5 rounded-full bg-white p-1">
            <button type="button" aria-label="Photo précédente" onClick={() => turn(-1)} className={arrow}>
              <Icon name="chevronLeft" size={18} />
            </button>
            <span role="status" className="text-[13px] font-bold">
              {i + 1} sur {photos.length}
            </span>
            <button type="button" aria-label="Photo suivante" onClick={() => turn(1)} className={arrow}>
              <Icon name="chevronRight" size={18} />
            </button>
          </div>
        )}
      </figure>
      <ul className="m-0 grid list-none grid-cols-[repeat(auto-fill,minmax(140px,1fr))] gap-2.5 p-0">
        {photos.length > 1 &&
          photos.map((p, n) => (
            <li key={p.id} className="min-w-0">
              <button type="button" aria-label={`Voir : ${named(p, name)}`} aria-pressed={n === i} onClick={() => setAt(n)} className={`block w-full rounded-champ text-left text-[13px] text-encre ${focus} focus-visible:outline-offset-4`}>
                <img src={p.thumb_url} alt="" loading="lazy" className={`mb-[5px] block h-[86px] w-full rounded-champ bg-fond-vide object-cover ring-prune ${n === i ? "ring-[3px]" : ""}`} />
                <span className="block truncate">{p.caption}</span>
              </button>
            </li>
          ))}
        <li>
          <button
            type="button"
            onClick={onAdd}
            className={`flex h-[86px] w-full flex-col items-center justify-center gap-1 rounded-champ border-[1.5px] border-dashed border-filet-champ text-[13px] font-bold text-prune hover:bg-white ${focus}`}
          >
            <Icon name="camera" size={20} />
            Ajouter
          </button>
        </li>
      </ul>
    </section>
  );
}

function Swipe({ photos, name, onAdd }: { photos: VenuePhoto[]; name: string; onAdd: () => void }) {
  if (photos.length === 0) return <NoPhoto onAdd={onAdd} />;
  return (
    <div role="region" aria-label="Photos" tabIndex={0} className={`-mx-3 flex snap-x snap-mandatory gap-2.5 overflow-x-auto px-3 pb-1 [scrollbar-width:none] ${focus}`}>
      {photos.map((p) => (
        <figure key={p.id} className={`m-0 flex-none snap-center ${photos.length > 1 ? "w-[82vw]" : "w-full"}`}>
          <img src={p.url} alt={named(p, name)} loading="lazy" {...enlarge(p)} className={`block h-[220px] w-full rounded-[20px] bg-fond-vide object-cover ${focus}`} />
          {p.caption && <figcaption className="px-1 pt-[7px] text-sm leading-snug">{p.caption}</figcaption>}
        </figure>
      ))}
    </div>
  );
}
