import { useEffect, useMemo, useState, type CSSProperties, type ReactNode } from "react";
import { Link } from "react-router";
import { SANS_FILTRE, useAgenda, type Agenda, type Evenement } from "../../api/agenda";
import { ajouterJours, FUSEAU, heure, jourDe, jourSemaineCourt, joursEntre, lundiDe, numeroDuJour, plage } from "../../lib/dates";
import { ouvrirRecording } from "../../lib/v1";
import { initials } from "../../ui/Avatar";

// « Cette semaine chez Semisto » de l'accueil, d'après la maquette « 4 · Coordination » : la
// semaine en grille horaire (lundi à dimanche), tous les hubs réunis, chaque
// événement à sa place et à sa durée, la ligne rouge de l'heure qu'il est.
// Couleur = le pôle, comme dans l'Agenda. Un événement auquel la personne ne
// participe pas est dessiné en contour. On avance et recule d'une semaine sans
// quitter l'accueil ; « Seulement tes événements » demande au serveur la même
// portée que « Ce qui me concerne » dans l'Agenda.

const HEURE_PX = 40;
const DEBUT_DEFAUT = 8;
const FIN_DEFAUT = 19;
const HAUTEUR_MIN = 30;
// La durée la plus courte qu'on dessine : celle de HAUTEUR_MIN, pour que deux
// blocs qui se touchent (9:00-9:30 puis 9:30-10:00) ne se recouvrent jamais.
const DUREE_MIN = (HAUTEUR_MIN / HEURE_PX) * 60;
const MINUIT = 24 * 60;

const carte = "rounded-2xl border border-loam-900/10 bg-white p-6 shadow-sm";
const rond =
  "inline-flex size-11 items-center justify-center rounded-full border border-loam-900/20 bg-white text-loam-900 hover:bg-loam-50 focus-visible:outline-2 focus-visible:outline-brand-600 sm:size-8";
const pilule =
  "inline-flex min-h-11 items-center rounded-full border border-loam-900/20 bg-white px-3 text-[13px] font-bold text-loam-900 hover:bg-loam-50 focus-visible:outline-2 focus-visible:outline-brand-600 sm:min-h-8";

// Minutes depuis minuit, à Bruxelles.
function minutesDe(iso: string): number {
  const parts = new Intl.DateTimeFormat("en-GB", { hour: "2-digit", minute: "2-digit", hourCycle: "h23", timeZone: FUSEAU }).formatToParts(new Date(iso));
  const h = Number(parts.find((p) => p.type === "hour")?.value ?? 0);
  const m = Number(parts.find((p) => p.type === "minute")?.value ?? 0);
  return h * 60 + m;
}

// Un lien de visio en guise de lieu se dit « visio », comme dans la maquette.
function lieu(e: Evenement): string | null {
  if (!e.location) return e.project || null;
  return /^https?:\/\//i.test(e.location.trim()) ? "visio" : e.location;
}

function joursDe(e: Evenement): [string, string] {
  const du = jourDe(e.starts_at);
  const au = e.ends_at ? jourDe(e.ends_at) : du;
  return [du, au < du ? du : au];
}

// Un événement sur plusieurs jours, ou « journée », va dans le bandeau du haut.
const enBandeau = (e: Evenement) => {
  const [du, au] = joursDe(e);
  return e.all_day || au > du;
};

type Place = { e: Evenement; debut: number; fin: number; colonne: number; colonnes: number };

// Les événements horaires d'un jour, rangés en colonnes quand ils se chevauchent.
function placer(evenements: Evenement[]): Place[] {
  const places: Place[] = evenements
    .map((e) => {
      const debut = minutesDe(e.starts_at);
      const fin = Math.min(MINUIT, e.ends_at ? Math.max(minutesDe(e.ends_at), debut + DUREE_MIN) : debut + 60);
      return { e, debut, fin, colonne: 0, colonnes: 1 };
    })
    .sort((a, b) => a.debut - b.debut || b.fin - a.fin);
  let groupe: Place[] = [];
  let finGroupe = -1;
  const fermer = () => {
    const n = Math.max(1, ...groupe.map((p) => p.colonne + 1));
    for (const p of groupe) p.colonnes = n;
  };
  for (const p of places) {
    if (p.debut >= finGroupe && groupe.length) {
      fermer();
      groupe = [];
    }
    const prises = new Set(groupe.filter((q) => q.fin > p.debut).map((q) => q.colonne));
    let c = 0;
    while (prises.has(c)) c++;
    p.colonne = c;
    groupe.push(p);
    finGroupe = Math.max(finGroupe, p.fin);
  }
  if (groupe.length) fermer();
  return places;
}

function couleurDe(donnees: Agenda, e: Evenement) {
  return donnees.poles.find((p) => p.key === e.pole)?.color ?? "#5b5781";
}

function LienEvenement({ e, className, style, children, label }: { e: Evenement; className: string; style?: CSSProperties; children: ReactNode; label: string }) {
  if (e.openable)
    return (
      <a href={ouvrirRecording(e.id)} className={className} style={style} aria-label={label}>
        {children}
      </a>
    );
  if (e.website_url)
    return (
      <a href={e.website_url} className={className} style={style} aria-label={`${label} (page de l'activité, nouvel onglet)`} target="_blank" rel="noreferrer noopener">
        {children}
      </a>
    );
  return (
    <span className={className} style={style} aria-label={label} role="group">
      {children}
    </span>
  );
}

// Le contraste WCAG d'une couleur de pôle avec le blanc : sous 4,5:1 (la mangue,
// par exemple), le texte passe à l'encre, en plein comme en contour.
function luminance(hex: string): number {
  const n = hex.replace("#", "");
  const canal = (i: number) => {
    const c = parseInt(n.slice(i, i + 2), 16) / 255;
    return c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
  };
  return 0.2126 * canal(0) + 0.7152 * canal(2) + 0.0722 * canal(4);
}
const ENCRE = "#1a1a1a";
const lisibleSurBlanc = (hex: string) => /^#[0-9a-f]{6}$/i.test(hex) && 1.05 / (luminance(hex) + 0.05) >= 4.5;

function styleDe(couleur: string, e: Evenement): CSSProperties {
  const texte = lisibleSurBlanc(couleur) ? couleur : ENCRE;
  if (e.cancelled) return { background: "#fff", border: `2px dashed ${couleur}`, color: texte };
  if (e.mine) return { background: couleur, color: lisibleSurBlanc(couleur) ? "#fff" : ENCRE };
  return { background: "#fff", border: `2px solid ${couleur}`, color: texte };
}

function Organisateurs({ e }: { e: Evenement }) {
  const noms = e.organizers.slice(0, 3);
  const reste = Math.max(0, e.participants - noms.length);
  if (noms.length === 0 && reste === 0) return null;
  return (
    <span className="mt-1 flex" aria-hidden="true">
      {noms.map((n, i) => (
        <i key={n} className={`inline-flex size-5 items-center justify-center rounded-full bg-loam-700 text-[8px] font-extrabold not-italic text-white ring-[1.5px] ring-white ${i ? "-ml-[5px]" : ""}`} title={n}>
          {initials(n)}
        </i>
      ))}
      {reste > 0 && <i className="-ml-[5px] inline-flex h-5 min-w-5 items-center justify-center rounded-full bg-loam-900 px-1 text-[8px] font-extrabold not-italic text-white ring-[1.5px] ring-white">+{reste}</i>}
    </span>
  );
}

function libelle(e: Evenement, nomDuHub: (id: number) => string | null) {
  const quand = e.all_day ? "journée" : e.ends_at ? `${heure(e.starts_at)} à ${heure(e.ends_at)}` : heure(e.starts_at);
  return [e.cancelled ? `Annulé : ${e.title}` : e.title, quand, lieu(e), nomDuHub(e.hub_id), e.mine ? null : "tu n'y participes pas"].filter(Boolean).join(", ");
}

export function CalendrierDeLaSemaine({ aujourdhui }: { aujourdhui: string }) {
  const [lundi, setLundi] = useState(() => lundiDe(aujourdhui));
  const [seulementMoi, setSeulementMoi] = useState(false);
  const [hubsEteints, setHubsEteints] = useState<Set<number>>(new Set());
  const dimanche = ajouterJours(lundi, 6);
  const agenda = useAgenda(lundi, dimanche, { ...SANS_FILTRE, scope: seulementMoi ? "moi" : "tout" });
  const jours = joursEntre(lundi, dimanche);

  // La ligne de l'heure qu'il est, rafraîchie chaque minute.
  const [maintenant, setMaintenant] = useState(() => new Date());
  useEffect(() => {
    const t = window.setInterval(() => setMaintenant(new Date()), 60_000);
    return () => window.clearInterval(t);
  }, []);

  const donnees = agenda.data;
  const plusieursHubs = (donnees?.hubs.length ?? 0) > 1;
  const nomDuHub = (id: number) => (plusieursHubs ? (donnees?.hubs.find((h) => h.id === id)?.name ?? null) : null);
  const visibles = useMemo(() => (donnees?.evenements ?? []).filter((e) => !hubsEteints.has(e.hub_id)), [donnees, hubsEteints]);

  const bandeau = visibles.filter(enBandeau);
  const horaires = visibles.filter((e) => !enBandeau(e));
  const parJour = new Map(jours.map((j) => [j, placer(horaires.filter((e) => jourDe(e.starts_at) === j))]));

  // La plage d'heures : 8 h à 19 h, élargie pour ne rien couper.
  const tous = [...parJour.values()].flat();
  const debutH = Math.min(DEBUT_DEFAUT, ...tous.map((p) => Math.floor(p.debut / 60)));
  const finH = Math.min(24, Math.max(FIN_DEFAUT, ...tous.map((p) => Math.ceil(p.fin / 60))));
  const hauteur = (finH - debutH) * HEURE_PX;
  const y = (minutes: number) => ((minutes - debutH * 60) / 60) * HEURE_PX;

  const jourCourant = jourDe(maintenant);
  const colonneDuJour = jours.indexOf(jourCourant);
  const minuteCourante = minutesDe(maintenant.toISOString());
  const ligneMaintenant = colonneDuJour >= 0 && minuteCourante >= debutH * 60 && minuteCourante <= finH * 60;

  const polesDeLaSemaine = (donnees?.poles ?? []).filter((p) => visibles.some((e) => e.pole === p.key));
  const basculerHub = (id: number) =>
    setHubsEteints((s) => {
      const n = new Set(s);
      if (n.has(id)) n.delete(id);
      else n.add(id);
      return n;
    });

  return (
    <section aria-labelledby="t-semaine" className={carte}>
      <p className="mb-2.5 text-[13px] font-bold uppercase tracking-[.12em] text-brand-600">Cette semaine chez Semisto</p>
      <div className="mb-3.5 flex flex-wrap items-center gap-2">
        <h2 id="t-semaine" className="m-0 mr-3 text-[30px] font-black leading-tight text-brand-800">
          Agenda
        </h2>
        <span className="inline-flex items-center gap-1.5">
          <button type="button" className={rond} aria-label="Semaine précédente" onClick={() => setLundi(ajouterJours(lundi, -7))}>
            <svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
              <polyline points="15 18 9 12 15 6" />
            </svg>
          </button>
          <button type="button" className={pilule} onClick={() => setLundi(lundiDe(aujourdhui))}>
            Aujourd'hui
          </button>
          <button type="button" className={rond} aria-label="Semaine suivante" onClick={() => setLundi(ajouterJours(lundi, 7))}>
            <svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
              <polyline points="9 18 15 12 9 6" />
            </svg>
          </button>
        </span>
        <span className="ml-1 text-sm font-black text-loam-900" aria-live="polite">
          {plage(lundi, dimanche)}
        </span>
        <Link to={`/agenda?vue=semaine&date=${lundi}${seulementMoi ? "&scope=moi" : ""}`} className="ml-auto inline-flex min-h-11 items-center text-[13px] font-bold text-brand-600 no-underline hover:underline focus-visible:outline-2 focus-visible:outline-brand-600">
          Ouvrir l'agenda <span aria-hidden="true">&nbsp;→</span>
        </Link>
      </div>

      {agenda.isError && !donnees ? (
        <div role="alert" className="flex flex-wrap items-center gap-3 py-6">
          <p className="m-0">Impossible de charger ta semaine.</p>
          <button type="button" onClick={() => void agenda.refetch()} className="min-h-11 rounded-lg bg-brand-600 px-4 font-bold text-white">
            Réessayer
          </button>
        </div>
      ) : !donnees ? (
        <p role="status" className="m-0 py-10 text-center text-loam-500">
          Chargement de ta semaine…
        </p>
      ) : (
        <div tabIndex={0} role="region" aria-label="Grille de la semaine" className="-mx-2 overflow-x-auto px-2 pb-1 focus-visible:outline-2 focus-visible:outline-brand-600">
          <div className="min-w-[640px]" aria-busy={agenda.isFetching}>
            {/* En-tête des jours */}
            <div className="grid grid-cols-[34px_repeat(7,1fr)] gap-x-1">
              <span />
              {jours.map((j) => (
                <span key={j} className="pb-2 pl-1.5 text-xs font-bold text-loam-500">
                  {jourSemaineCourt(j)}{" "}
                  <b aria-current={j === aujourdhui ? "date" : undefined} className={j === aujourdhui ? "rounded-full bg-loam-900 px-[7px] py-px text-white" : "text-loam-900"}>{numeroDuJour(j) === 1 ? "1er" : numeroDuJour(j)}</b>
                </span>
              ))}
            </div>

            {/* Journées et événements sur plusieurs jours */}
            {bandeau.length > 0 && (
              <ul className="m-0 mb-2 grid list-none grid-cols-[34px_repeat(7,1fr)] gap-x-1 gap-y-1 p-0">
                {bandeau.map((e) => {
                  const [du, au] = joursDe(e);
                  const a = Math.max(0, jours.indexOf(du < lundi ? lundi : du));
                  const b = jours.indexOf(au > dimanche ? dimanche : au);
                  return (
                    <li key={e.id} style={{ gridColumn: `${a + 2} / ${b + 3}` }}>
                      <LienEvenement
                        e={e}
                        label={libelle(e, nomDuHub)}
                        className={`block truncate rounded-lg px-2 py-1 text-[11.5px] font-black no-underline hover:brightness-105 focus-visible:outline-2 focus-visible:outline-offset-1 focus-visible:outline-brand-600 ${e.cancelled ? "line-through" : ""}`}
                        style={styleDe(couleurDe(donnees, e), e)}
                      >
                        {!e.all_day && jourDe(e.starts_at) >= lundi && <span className="font-bold">{heure(e.starts_at)} · </span>}
                        {e.title}
                      </LienEvenement>
                    </li>
                  );
                })}
              </ul>
            )}

            {/* La grille horaire */}
            <div className="relative grid grid-cols-[34px_repeat(7,1fr)] gap-x-1" style={{ height: hauteur }}>
              {jours.map((j, i) => (
                <span key={j} aria-hidden="true" className={`row-start-1 h-full rounded-[10px] ${j === aujourdhui ? "bg-brand-50" : ""}`} style={{ gridColumn: i + 2 }} />
              ))}
              {Array.from({ length: finH - debutH + 1 }, (_, k) => (
                <span key={`l${k}`} aria-hidden="true" className="pointer-events-none absolute right-0 left-[38px] border-t border-loam-900/[.06]" style={{ top: k * HEURE_PX }} />
              ))}
              {Array.from({ length: finH - debutH + 1 }, (_, k) => debutH + k)
                .filter((h) => h % 2 === 0 && h < finH)
                .map((h) => (
                  <span key={`h${h}`} aria-hidden="true" className="absolute left-0 -translate-y-1.5 text-[10.5px] text-loam-400" style={{ top: (h - debutH) * HEURE_PX }}>
                    {h} h
                  </span>
                ))}

              {jours.map((j, i) => (
                <ul key={j} aria-label={`Événements du ${jourSemaineCourt(j).toLowerCase()} ${numeroDuJour(j)}`} className="relative row-start-1 m-0 list-none p-0" style={{ gridColumn: i + 2 }}>
                  {parJour.get(j)!.map((p) => {
                    const h = Math.max(HAUTEUR_MIN, y(p.fin) - Math.max(0, y(p.debut)));
                    // Un bloc court tard le soir remonte pour rester dans la grille.
                    const top = Math.min(Math.max(0, y(p.debut)), hauteur - h);
                    const largeur = 100 / p.colonnes;
                    const grand = h >= 56;
                    return (
                      <li key={p.e.id} className="absolute" style={{ top, height: h, left: `calc(${largeur * p.colonne}% + 2px)`, width: `calc(${largeur}% - 4px)` }}>
                        <LienEvenement
                          e={p.e}
                          label={libelle(p.e, nomDuHub)}
                          className="flex h-full flex-col overflow-hidden rounded-[9px] px-[7px] py-[5px] text-[11px] leading-tight no-underline hover:brightness-105 focus-visible:outline-2 focus-visible:outline-offset-1 focus-visible:outline-brand-600"
                          style={styleDe(couleurDe(donnees, p.e), p.e)}
                        >
                          <b className={`block truncate text-[11.5px] font-black ${p.e.cancelled ? "line-through" : ""}`}>{p.e.title}</b>
                          <span className="block truncate">
                            {heure(p.e.starts_at)}
                            {lieu(p.e) ? ` · ${lieu(p.e)}` : ""}
                          </span>
                          {grand && <Organisateurs e={p.e} />}
                        </LienEvenement>
                      </li>
                    );
                  })}
                </ul>
              ))}

              {ligneMaintenant && (
                <span
                  aria-hidden="true"
                  className="pointer-events-none absolute z-[2] border-t-2 border-[#e2422f] before:absolute before:-top-[5px] before:-left-1 before:size-2 before:rounded-full before:bg-[#e2422f]"
                  style={{ top: y(minuteCourante), left: `calc(38px + (100% - 38px) / 7 * ${colonneDuJour})`, width: "calc((100% - 38px) / 7)" }}
                />
              )}
            </div>

            {visibles.length === 0 && (
              <p className="m-0 mt-3 text-sm text-loam-500">{seulementMoi ? "Rien à ton agenda cette semaine." : "Aucun événement cette semaine."}</p>
            )}
          </div>
        </div>
      )}

      {/* Légende et filtres */}
      <div className="mt-3 flex flex-wrap items-center gap-x-3.5 gap-y-1 text-xs text-loam-600">
        {plusieursHubs &&
          donnees!.hubs.map((h) => (
            <button
              key={h.id}
              type="button"
              aria-pressed={!hubsEteints.has(h.id)}
              onClick={() => basculerHub(h.id)}
              className={`inline-flex min-h-11 items-center gap-1.5 rounded-full border px-3 font-bold sm:min-h-7 focus-visible:outline-2 focus-visible:outline-brand-600 ${hubsEteints.has(h.id) ? "border-loam-900/15 bg-white text-loam-400 line-through" : "border-brand-600/30 bg-brand-50 text-brand-800"}`}
            >
              <span aria-hidden="true">{hubsEteints.has(h.id) ? "○" : "●"}</span>
              {h.name}
            </button>
          ))}
        {polesDeLaSemaine.map((p) => (
          <span key={p.key} className="inline-flex items-center">
            <i aria-hidden="true" className="mr-1.5 inline-block size-[9px] rounded-[3px]" style={{ background: p.color }} />
            {p.label}
          </span>
        ))}
        <label className="ml-auto inline-flex min-h-11 cursor-pointer items-center gap-2 font-bold text-loam-700 sm:min-h-7">
          <input type="checkbox" checked={seulementMoi} onChange={(ev) => setSeulementMoi(ev.target.checked)} className="size-4 accent-brand-600" />
          Seulement tes événements
        </label>
      </div>
    </section>
  );
}
