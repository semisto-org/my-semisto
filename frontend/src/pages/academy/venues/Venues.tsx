import { useEffect, useMemo, useState, type ReactNode } from "react";
import { Link } from "react-router";
import { useVenues, type OpenSession, type VenueList } from "../../../api/academyVenues";
import { useWideScreen } from "../../../lib/wideScreen";
import { Button, classesButton, ButtonContent } from "../../../ui/Button";
import { Chip } from "../../../ui/Chip";
import { Icon } from "../../../ui/Icon";
import { Modal } from "../../../ui/Modal";
import { EmptyState } from "../../../ui/Feedback";
import { Frame, card as cardClass, focus, useLens } from "../directory/Layout";
import { createButton as createButtonClass } from "../AcademyLayout";
import { useChoose } from "./choose";
import { CriteriaFields, NEW_ACTIVITY } from "./CriteriaFields";
import { COMPARE_MAX, useCriteria, VENUES, type Criteria } from "./criteria";
import { judge, NEEDS, ORIGINS, summary, VERDICTS, type Judged, type Verdict } from "./fit";
import { isFar, VenuesMap } from "./VenuesMap";

// Academy › Annuaire › Lieux (mock-up of 2026-12-30): what one is looking for on
// top, the venues sorted by how well they suit on the left, the same ones on
// the map on the right. On a phone, the map or the list.

export function Venues() {
  const allowed = useLens();
  const request = useVenues(allowed === true);
  const criteria = useCriteria();
  return (
    <Frame
      subtab="venues"
      lentille={allowed}
      query={request}
      phoneHeader={
        <header className="flex items-center justify-between px-1 md:hidden">
          <div>
            <Link to="/academy/directory" className={`inline-flex min-h-6 items-center text-[13px] text-texte-discret no-underline ${focus}`}>
              Academy · Annuaire
            </Link>
            <h1 className="m-0 text-[28px] font-black leading-[1.1] tracking-[-.02em]">Lieux</h1>
          </div>
          {request.data && (
            <Link to={`${VENUES}/new`} aria-label="Nouveau lieu" className={`flex size-[46px] items-center justify-center rounded-2xl bg-encre text-bourgeon ${focus} focus-visible:outline-offset-2`}>
              <Icon name="add" size={22} />
            </Link>
          )}
        </header>
      }
      actions={() => (
        <Link to={`${VENUES}/new`} className={createButtonClass}>
          <span aria-hidden="true">+</span>Nouveau lieu
        </Link>
      )}
    >
      {(d) => <Content d={d} c={criteria} />}
    </Frame>
  );
}

// No address and nothing else known: only named in the « sans adresse » block.
const bare = (v: Judged) => !v.address && v.capacity === null && !v.cover_url;

function Content({ d, c }: { d: VenueList; c: Criteria }) {
  const wide = useWideScreen();
  const needs = c.needs.join();
  const venues = useMemo(
    () => judge(d.venues, c.people, c.needs, c.origin.point),
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [d.venues, c.people, needs, c.origin],
  );
  const session = d.sessions.find((s) => s.id === c.session) ?? null;
  const onMap = venues.filter((v) => v.point);
  const selected = venues.find((v) => v.id === c.selected) ?? onMap.find((v) => !isFar(v)) ?? null;
  const listed = venues.filter((v) => !bare(v));
  const addressless = venues.filter((v) => !v.address);
  const lost = d.locating ? [] : venues.filter((v) => v.address && !v.point);

  if (d.venues.length === 0) {
    return <EmptyState titre="Aucun lieu pour l'instant" sentence="Ajoute le premier : son nom et son adresse suffisent pour le voir sur la carte." />;
  }

  const groups = (["fits", "check", "unfit"] as Verdict[]).map((verdict) => ({ verdict, venues: listed.filter((v) => v.verdict === verdict) })).filter((g) => g.venues.length);
  const blocks = (
    <>
      {groups.map((g) => (
        <Group key={g.verdict} verdict={g.verdict} venues={g.venues} selected={selected?.id ?? null} c={c} wide={wide} />
      ))}
      {addressless.length > 0 && (
        <Unplaced title={addressless.length > 1 ? `${addressless.length} lieux sans adresse` : "1 lieu sans adresse"} venues={addressless} />
      )}
      {lost.length > 0 && (
        <Unplaced title={lost.length > 1 ? `${lost.length} adresses introuvables` : "1 adresse introuvable"} venues={lost} />
      )}
    </>
  );

  if (!wide) return <Phone d={d} c={c} venues={venues} selected={selected} session={session}>{blocks}</Phone>;

  return (
    <>
      <Search d={d} c={c} />
      <div className="flex flex-wrap items-start gap-6">
        <div className="flex min-w-0 flex-[1_1_400px] flex-col gap-5">{blocks}</div>
        <div className="sticky top-4 min-w-0 flex-[1.15_1_440px]">
          <VenuesMap venues={onMap} selected={selected?.id ?? null} onSelect={c.select} cardHeight={selected ? 160 : 0} className="h-[640px] max-h-[calc(100vh-7rem)]">
            <MapTools c={c} far={onMap.filter(isFar)} />
            {selected && <MapCard v={selected} c={c} session={session} />}
          </VenuesMap>
          <Legend locating={d.locating} />
        </div>
      </div>
      <CompareDock c={c} venues={d.venues.map((v) => v.id)} />
    </>
  );
}

const SHOWN_CHIPS = 5;

function Search({ d, c }: { d: VenueList; c: Criteria }) {
  const without = d.sessions.filter((s) => s.venue_id === null);
  const shown = without.slice(0, SHOWN_CHIPS);
  return (
    <section aria-label="Ce que je cherche" className={`${cardClass} relative z-10 px-[22px] py-[18px]`}>
      <CriteriaFields criteria={c} sessions={d.sessions} />
      {without.length > 0 && (
        <div className="mt-4 flex flex-wrap items-center gap-2 border-t border-encre/8 pt-3.5">
          <span className="mr-1 text-sm">{without.length > 1 ? `${without.length} sessions n'ont pas encore de lieu :` : "1 session n'a pas encore de lieu :"}</span>
          {shown.map((s) => {
            const on = s.id === c.session;
            return (
              <button
                key={s.id}
                type="button"
                aria-pressed={on}
                onClick={() => c.setSession(on ? null : s)}
                className={`min-h-[34px] rounded-full px-3.5 text-[13px] font-bold ${on ? "bg-ton-attention text-white" : "bg-tuile-ble text-ton-attention"} ${focus} focus-visible:outline-offset-2`}
              >
                {s.name}
              </button>
            );
          })}
          {without.length > shown.length && <span className="text-[13px] text-texte-discret">et {without.length - shown.length} dans la liste</span>}
        </div>
      )}
    </section>
  );
}

const SHOWN_ROWS = 4;
const kilometres = (v: Judged) => (v.km === null ? null : `${v.km} km`);
const place = (v: Judged) => [v.town, v.kind].filter(Boolean).join(" · ");
const sessionsHeld = (v: Judged) =>
  v.upcoming_count > 0 ? `${v.upcoming_count} ${v.upcoming_count > 1 ? "sessions" : "session"} à venir` : v.past_count > 0 ? "Déjà venu·es" : "";

function Group({ verdict, venues, selected, c, wide }: { verdict: Verdict; venues: Judged[]; selected: number | null; c: Criteria; wide: boolean }) {
  const [all, setAll] = useState(false);
  const rich = venues.filter((v) => v.cover_url || v.capacity !== null);
  const poor = venues.filter((v) => !rich.includes(v));
  const shown = all ? poor : poor.slice(0, SHOWN_ROWS);
  return (
    <section aria-label={VERDICTS[verdict].group} className="flex flex-col gap-2.5">
      <h2 className="m-0 text-[19px] font-black leading-tight">
        {VERDICTS[verdict].group} <span className="text-sm font-normal text-texte-discret">{venues.length}</span>
      </h2>
      {rich.map((v) => (wide ? <Rich key={v.id} v={v} on={v.id === selected} c={c} /> : <PhoneCard key={v.id} v={v} c={c} />))}
      {poor.length > 0 && (
        <div className={`${cardClass} overflow-hidden`}>
          <ul className="m-0 list-none p-0">
            {shown.map((v) => (
              <li key={v.id} className="flex items-center gap-3 border-b border-encre/7 px-4 py-2.5 last:border-0" data-testid="venue">
                <Name v={v} c={c} wide={wide} className="min-w-0 flex-1 text-left no-underline text-encre">
                  <span className="block text-[15px] font-bold">{v.name}</span>
                  <span className="block text-[13px] text-texte-discret">{[place(v), kilometres(v)].filter(Boolean).join(" · ") || "Sans adresse"}</span>
                  <span className={`block text-[13px] ${VERDICTS[v.verdict].text}`}>{v.why}</span>
                </Name>
                <Link to={`${VENUES}/${v.id}/edit`} className={`inline-flex min-h-11 flex-none items-center text-[13px] font-bold text-prune underline md:min-h-8 ${focus}`}>
                  Compléter<span className="sr-only"> {v.name}</span>
                </Link>
              </li>
            ))}
          </ul>
          {poor.length > shown.length && (
            <button type="button" onClick={() => setAll(true)} className={`min-h-11 w-full bg-fond-vide text-sm font-bold text-prune hover:bg-canevas ${focus} focus-visible:-outline-offset-2`}>
              {poor.length - shown.length > 1 ? `Voir les ${poor.length - shown.length} autres` : "Voir le dernier"}
            </button>
          )}
        </div>
      )}
    </section>
  );
}

// A venue on the map shows there; one that is not (or on a phone) opens its sheet.
function Name({ v, c, wide, className, children }: { v: Judged; c: Criteria; wide: boolean; className: string; children: ReactNode }) {
  return wide && v.point ? (
    <button type="button" onClick={() => c.select(v.id)} className={`${className} ${focus} rounded`}>
      {children}
    </button>
  ) : (
    <Link to={c.to(`/${v.id}`)} className={`${className} ${focus} rounded`}>
      {children}
    </Link>
  );
}

function Photo({ v, className, iconSize = 20 }: { v: Judged; className: string; iconSize?: number }) {
  if (v.cover_url) return <img src={v.cover_url} alt="" loading="lazy" className={`bg-fond-vide object-cover ${className}`} />;
  return (
    <span className={`flex items-center justify-center bg-tuile-pousse text-ton-succes ${className}`}>
      <Icon name="tree" size={iconSize} />
    </span>
  );
}

function Rich({ v, on, c }: { v: Judged; on: boolean; c: Criteria }) {
  return (
    <article className={`flex gap-3.5 rounded-carte bg-white p-2.5 shadow-carte-douce ring-prune ${on ? "ring-2" : ""}`} data-testid="venue">
      <div className="relative min-h-[124px] w-[138px] flex-none overflow-hidden rounded-menu">
        <Photo v={v} className="absolute inset-0 size-full" iconSize={30} />
        {v.photos_count > 0 && (
          <span className="absolute bottom-[7px] left-[7px] inline-flex items-center gap-1 rounded-full bg-encre/82 px-2 py-[3px] text-xs font-bold text-white">
            <Icon name="image" size={13} />
            {v.photos_count}
            <span className="sr-only">{v.photos_count > 1 ? "photos" : "photo"}</span>
          </span>
        )}
      </div>
      <div className="flex min-w-0 flex-1 flex-col gap-[3px] pb-0.5 pr-1.5 pt-1">
        <div className="flex items-baseline justify-between gap-2.5">
          <Name v={v} c={c} wide className="min-w-0 text-left text-[17px] font-black leading-tight text-encre no-underline hover:underline">
            {v.name}
          </Name>
          <span className="flex-none text-[13px] text-texte-discret">{kilometres(v)}</span>
        </div>
        <p className="m-0 text-[13px] text-texte-discret">{place(v)}</p>
        <p className="m-0 mt-0.5 line-clamp-2 text-sm leading-snug">{summary(v)}</p>
        <p className={`m-0 text-[13px] leading-snug ${VERDICTS[v.verdict].text}`}>{v.why}</p>
        <div className="mt-auto flex flex-wrap items-center justify-between gap-2 pt-1.5">
          <span className="text-[13px] text-encre-douce">{sessionsHeld(v)}</span>
          <CompareToggle v={v} c={c} />
        </div>
      </div>
    </article>
  );
}

function CompareToggle({ v, c }: { v: Judged; c: Criteria }) {
  const on = c.compare.includes(v.id);
  const full = !on && c.compare.length >= COMPARE_MAX;
  return (
    <button
      type="button"
      aria-pressed={on}
      aria-disabled={full || undefined}
      aria-label={full ? `Trois lieux au plus à comparer : ${v.name}` : `${on ? "Retirer" : "Comparer"} ${v.name}`}
      onClick={() => !full && c.toggleCompare(v.id)}
      className={`min-h-[30px] rounded-full border border-encre/20 px-3 text-[12.5px] font-bold text-encre aria-disabled:opacity-50 ${on ? "bg-tuile-lavande" : "bg-white hover:bg-canevas"} ${focus} focus-visible:outline-offset-2`}
    >
      {on ? "✓ À comparer" : full ? "Trois lieux au plus" : "Comparer"}
    </button>
  );
}

function Unplaced({ title, venues }: { title: string; venues: Judged[] }) {
  const [open, setOpen] = useState(false);
  return (
    <section aria-label={title} className="rounded-carte bg-tuile-ble px-5 py-4">
      <div className="flex flex-wrap items-center justify-between gap-2.5">
        <div>
          <h2 className="m-0 text-[17px] font-black">{title}</h2>
          <p className="m-0 mt-0.5 text-sm text-encre-douce">{venues.length > 1 ? "Ils n'apparaissent pas encore sur la carte." : "Il n'apparaît pas encore sur la carte."}</p>
        </div>
        <Button aria-expanded={open} onClick={() => setOpen(!open)} className="max-md:!h-11">
          {open ? "Replier" : "Voir la liste"}
        </Button>
      </div>
      {open && (
        <ul className="m-0 mt-3 flex list-none flex-wrap gap-x-5 gap-y-1 p-0">
          {venues.map((v) => (
            <li key={v.id}>
              <Link to={`${VENUES}/${v.id}/edit`} className={`inline-flex min-h-11 items-center text-sm font-bold text-encre underline md:min-h-7 ${focus}`}>
                {v.name}
              </Link>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

const floating = "rounded-full bg-white shadow-[0_2px_10px_rgba(43,40,64,.16)]";

function MapTools({ c, far }: { c: Criteria; far: Judged[] }) {
  return (
    <div className="pointer-events-none absolute left-3.5 right-[70px] top-3.5 z-[500] flex flex-wrap gap-2 [&>*]:pointer-events-auto">
      <div role="group" aria-label="Distances depuis" className={`${floating} inline-flex items-center p-[3px]`}>
        <span aria-hidden="true" className="pl-[11px] pr-2 text-[13px] text-texte-discret">
          Depuis
        </span>
        {ORIGINS.map((o) => {
          const on = o.key === c.origin.key;
          return (
            <button
              key={o.key}
              type="button"
              aria-pressed={on}
              onClick={() => c.setOrigin(o.key)}
              className={`h-[30px] rounded-full px-3 text-[13px] font-bold ${on ? "bg-prune text-white" : "text-encre hover:bg-canevas"} ${focus} focus-visible:outline-offset-1`}
            >
              {o.name}
            </button>
          );
        })}
      </div>
      {far.map((v) => (
        <button key={v.id} type="button" onClick={() => c.select(v.id)} className={`${floating} inline-flex h-9 max-w-64 items-center gap-1.5 px-[13px] text-[13px] font-bold text-encre ${focus}`}>
          <Icon name="arrowRight" size={14} />
          <span className="truncate">
            {v.name}
            {v.km !== null && `, à ${v.km} km`}
          </span>
        </button>
      ))}
    </div>
  );
}

function MapCard({ v, c, session }: { v: Judged; c: Criteria; session: OpenSession | null }) {
  const { choose, pending } = useChoose();
  return (
    <section aria-label={v.name} className="absolute inset-x-3.5 bottom-[26px] z-[500] flex gap-3.5 rounded-[18px] bg-white p-2.5 shadow-[0_12px_30px_rgba(43,40,64,.22)]" data-testid="venue-card">
      {v.cover_url ? (
        <img src={v.cover_url} alt="" className="h-[126px] w-[168px] flex-none rounded-champ bg-fond-vide object-cover max-lg:w-[126px]" />
      ) : (
        <Link
          to={`${VENUES}/${v.id}/edit`}
          className={`flex h-[126px] w-[168px] flex-none flex-col items-center justify-center gap-1.5 rounded-champ border-[1.5px] border-dashed border-filet-champ bg-fond-vide text-[13px] font-bold text-prune no-underline max-lg:w-[126px] ${focus}`}
        >
          <Icon name="camera" size={20} />
          Ajouter une photo
        </Link>
      )}
      <div className="flex min-w-0 flex-1 flex-col gap-1 pb-0.5 pr-1 pt-[3px]">
        <div className="flex flex-wrap items-center gap-x-2.5 gap-y-1">
          <strong className="text-[17px] font-black leading-tight">{v.name}</strong>
          <Chip tone={VERDICTS[v.verdict].tone}>{VERDICTS[v.verdict].label}</Chip>
        </div>
        <p className="m-0 text-[13px] text-texte-discret">{[place(v), kilometres(v)].filter(Boolean).join(" · ")}</p>
        <p className="m-0 line-clamp-2 text-[13.5px] leading-snug">{v.why}</p>
        <div className="mt-auto flex flex-wrap gap-2 pt-1">
          <Button variant="primary" aria-disabled={pending || undefined} onClick={() => choose(v, session)}>
            Choisir ce lieu
          </Button>
          <Link to={c.to(`/${v.id}`)} className={classesButton("secondary")}>
            <ButtonContent variant="secondary">Voir la fiche</ButtonContent>
          </Link>
        </div>
      </div>
    </section>
  );
}

function Legend({ locating }: { locating: boolean }) {
  return (
    <p className="mx-1 mb-0 mt-2.5 flex flex-wrap gap-x-[18px] gap-y-1 text-[13px] text-texte-discret">
      <span>✓ convient</span>
      <span>? il manque une info</span>
      <span>× ne convient pas</span>
      <span>Distances à vol d'oiseau</span>
      <span role="status">{locating ? "Les adresses se placent sur la carte…" : ""}</span>
    </p>
  );
}

function CompareDock({ c, venues }: { c: Criteria; venues: number[] }) {
  const n = c.compare.filter((id) => venues.includes(id)).length;
  if (n === 0) return null;
  return (
    <div className="sur-encre fixed bottom-[18px] left-1/2 z-30 flex max-w-[calc(100vw-32px)] -translate-x-1/2 items-center gap-3.5 rounded-full bg-encre py-2 pl-5 pr-2 text-white shadow-my-bar max-md:bottom-24" data-testid="compare-dock">
      <span role="status" className="whitespace-nowrap text-sm font-bold">
        {n > 1 ? `${n} lieux à comparer` : "1 lieu à comparer"}
      </span>
      <button type="button" onClick={c.clearCompare} className="min-h-9 px-1.5 text-[13px] text-texte-sur-encre underline hover:text-white focus-visible:outline-2 focus-visible:outline-bourgeon">
        Vider
      </button>
      <Link to={c.to("/compare")} className="inline-flex min-h-[38px] items-center whitespace-nowrap rounded-full bg-bourgeon px-[18px] text-[13.5px] font-bold text-encre no-underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-bourgeon">
        Comparer
      </Link>
    </div>
  );
}

// ── On a phone ─────────────────────────────────────────────────────────────

function Phone({ d, c, venues, selected, session, children }: { d: VenueList; c: Criteria; venues: Judged[]; selected: Judged | null; session: OpenSession | null; children: ReactNode }) {
  const [view, setView] = useState<"map" | "list">("map");
  const [editing, setEditing] = useState(false);
  const needs = NEEDS.filter((n) => c.needs.includes(n.key)).map((n) => n.label.toLowerCase());
  const onMap = venues.filter((v) => v.point);
  return (
    <>
      <button type="button" onClick={() => setEditing(true)} className={`${cardClass} flex w-full items-center justify-between gap-2.5 px-4 py-[13px] text-left text-encre ${focus}`} data-testid="venue-criteria">
        <span className="min-w-0">
          <strong className="block truncate text-[15px]">{session?.name ?? NEW_ACTIVITY}</strong>
          <span className="block text-[13px] text-texte-discret">
            {c.people} participant·es{needs.length > 0 && ` · ${needs.join(", ")}`}
          </span>
        </span>
        <span className="text-sm font-bold text-prune">Changer</span>
      </button>
      <div role="group" aria-label="Affichage" className="flex rounded-full bg-white p-[3px] shadow-carte-douce">
        {(["map", "list"] as const).map((key) => (
          <button key={key} type="button" aria-pressed={view === key} onClick={() => setView(key)} className={`min-h-11 flex-1 rounded-full text-sm font-bold ${view === key ? "bg-prune text-white" : "text-encre"} ${focus}`}>
            {key === "map" ? "Carte" : "Liste"}
          </button>
        ))}
      </div>
      {view === "map" ? (
        <>
          <div>
            <VenuesMap venues={onMap} selected={selected?.id ?? null} onSelect={c.select} cardHeight={selected ? 76 : 0} className="h-[440px]" />
            {selected && (
              <div className="relative z-10 -mt-[76px] px-2">
                <PhoneCard v={selected} c={c} />
              </div>
            )}
          </div>
          <Legend locating={d.locating} />
        </>
      ) : (
        <div className="flex flex-col gap-5">{children}</div>
      )}
      {editing && <PhoneCriteria d={d} c={c} onClose={() => setEditing(false)} />}
    </>
  );
}

function PhoneCard({ v, c }: { v: Judged; c: Criteria }) {
  return (
    <Link to={c.to(`/${v.id}`)} className={`flex gap-3 rounded-[20px] bg-white p-[9px] text-encre no-underline shadow-carte-douce ${focus}`} data-testid="venue">
      <Photo v={v} className="size-[104px] flex-none rounded-menu" iconSize={28} />
      <span className="flex min-w-0 flex-1 flex-col gap-0.5">
        <span className="flex justify-between gap-2">
          <strong className="text-base font-black leading-tight">{v.name}</strong>
          <span className="flex-none text-[13px] text-texte-discret">{kilometres(v)}</span>
        </span>
        <span className="text-[13px] text-texte-discret">{v.town ?? v.kind}</span>
        <span className="line-clamp-2 text-[13.5px] leading-snug">{v.verdict === "fits" ? summary(v) : v.why}</span>
        <span className="mt-auto">
          <Chip tone={VERDICTS[v.verdict].tone}>{VERDICTS[v.verdict].label}</Chip>
        </span>
      </span>
    </Link>
  );
}

function PhoneCriteria({ d, c, onClose }: { d: VenueList; c: Criteria; onClose: () => void }) {
  // The phone turned on its side becomes a wide screen: the fields are then in the page.
  const wide = useWideScreen();
  useEffect(() => {
    if (wide) onClose();
  }, [wide, onClose]);
  return (
    <Modal titleId="venue-criteria-title" onClose={onClose}>
      <div className="flex flex-col gap-6 p-5">
        <h2 id="venue-criteria-title" className="m-0 text-xl font-black">
          Ce que je cherche
        </h2>
        <CriteriaFields criteria={c} sessions={d.sessions} />
        <button type="button" onClick={onClose} className={`${classesButton("primary")} !h-12 !justify-between !pl-5 !pr-2 !text-[15px]`}>
          <ButtonContent variant="primary">Voir les lieux</ButtonContent>
        </button>
      </div>
    </Modal>
  );
}
