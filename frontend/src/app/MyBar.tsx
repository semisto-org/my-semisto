import { useEffect, useId, useRef, useState } from "react";
import { Link, NavLink, useLocation } from "react-router";
import { SANS_FILTRE, useAgenda, type EvenementAVenir } from "../api/agenda";
import { useCocher, useOuvertes, type Tache } from "../api/myTasks";
import { useAnnouncer } from "../lib/announce";
import { ajouterJours, dateLongue, ecartEnJours, echeance, heure, jourDe } from "../lib/dates";
import { ouvrirRecording } from "../lib/v1";
import { Icon } from "../ui/Icon";

// My Bar, d'après les maquettes « My Bar · panneau Mes tâches ouvert » et
// « My Bar · panneau Agenda ouvert » : la barre personnelle en bas de chaque
// écran. Tâches et Agenda s'ouvrent en panneau au-dessus d'elle ; Signets,
// Notes et Heures mènent à leur page. À droite, le prochain événement.

type Panneau = "taches" | "agenda" | null;
type Segment = "jour" | "retard" | "semaine";

const onglet =
  "relative inline-flex h-10 items-center gap-2 rounded-full px-3 text-[13px] font-bold whitespace-nowrap focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white";
const ongletInactif = "text-brand-100 hover:bg-white/10";
const ongletActif = "bg-white text-brand-900";

export function MyBar({ decale }: { decale: boolean }) {
  const [ouvert, setOuvert] = useState<Panneau>(null);
  const racine = useRef<HTMLDivElement>(null);
  const base = useId();
  const location = useLocation();
  const aujourdhui = jourDe(new Date());

  const ouvertes = useOuvertes();
  const agenda = useAgenda(aujourdhui, ajouterJours(aujourdhui, 13), { ...SANS_FILTRE, scope: "moi" });

  const taches = (ouvertes.data?.taches ?? []).filter((t) => t.due_on);
  const urgentes = taches.filter((t) => ecartEnJours(t.due_on!, aujourdhui) <= 0).length;
  const evenements = agenda.data ? [...agenda.data.a_venir.cette_semaine, ...agenda.data.a_venir.semaine_prochaine].filter((e) => !e.cancelled) : [];
  const prochain = evenements[0];

  // Changer d'écran referme le panneau.
  useEffect(() => setOuvert(null), [location.pathname]);

  // Échap ou un clic hors de la barre referme le panneau ; Échap rend le focus à son onglet.
  useEffect(() => {
    if (!ouvert) return;
    const surTouche = (e: KeyboardEvent) => {
      if (e.key !== "Escape") return;
      setOuvert(null);
      document.getElementById(`${base}-${ouvert}`)?.focus();
    };
    const surClic = (e: MouseEvent) => {
      if (!racine.current?.contains(e.target as Node)) setOuvert(null);
    };
    document.addEventListener("keydown", surTouche);
    document.addEventListener("mousedown", surClic);
    return () => {
      document.removeEventListener("keydown", surTouche);
      document.removeEventListener("mousedown", surClic);
    };
  }, [ouvert, base]);

  const basculer = (p: Exclude<Panneau, null>) => setOuvert((o) => (o === p ? null : p));

  return (
    <div
      ref={racine}
      data-shell-fond=""
      className={`fixed bottom-3.5 left-28 z-20 hidden md:block print:hidden ${decale ? "right-24 lg:right-[29rem]" : "right-24"}`}
    >
      {ouvert === "taches" && (
        <PanneauTaches id={`${base}-panneau-taches`} taches={taches} aujourdhui={aujourdhui} chargement={ouvertes.isPending} />
      )}
      {ouvert === "agenda" && (
        <PanneauAgenda id={`${base}-panneau-agenda`} evenements={evenements} aujourdhui={aujourdhui} chargement={agenda.isPending} />
      )}

      <nav aria-label="My Bar" className="flex h-14 items-center gap-1 rounded-full bg-encre px-2 text-white shadow-[0_14px_36px_rgba(43,40,64,.32)]">
        <button
          type="button"
          id={`${base}-taches`}
          aria-expanded={ouvert === "taches"}
          aria-controls={`${base}-panneau-taches`}
          onClick={() => basculer("taches")}
          className={`${onglet} ${ouvert === "taches" ? ongletActif : ongletInactif}`}
        >
          <Icon name="taches" size={18} />
          Tâches
          {urgentes > 0 && (
            <em className="rounded-full bg-danger-500 px-1.5 text-[11px] font-extrabold not-italic text-white">
              {urgentes}
              <span className="sr-only"> pour aujourd'hui ou en retard</span>
            </em>
          )}
        </button>
        <button
          type="button"
          id={`${base}-agenda`}
          aria-expanded={ouvert === "agenda"}
          aria-controls={`${base}-panneau-agenda`}
          onClick={() => basculer("agenda")}
          className={`${onglet} ${ouvert === "agenda" ? ongletActif : ongletInactif}`}
        >
          <Icon name="agenda" size={18} />
          Agenda
        </button>
        <NavLink to="/bookmarks" className={({ isActive }) => `${onglet} ${isActive ? ongletActif : ongletInactif}`}>
          <Icon name="signets" size={18} />
          Signets
        </NavLink>
        <NavLink to="/notes" className={({ isActive }) => `${onglet} ${isActive ? ongletActif : ongletInactif}`}>
          <Icon name="notes" size={18} />
          Notes
        </NavLink>
        <NavLink to="/my/timesheets" className={({ isActive }) => `${onglet} ${isActive ? ongletActif : ongletInactif}`}>
          <Icon name="heures" size={18} />
          Heures
        </NavLink>

        <span className="flex-1" />

        {prochain && (
          <Link
            to="/agenda"
            className="inline-flex h-[38px] min-w-0 max-w-[300px] items-center gap-2 rounded-full border-[1.5px] border-dashed border-vertpale/70 px-3 text-[13px] font-bold text-vertpale hover:bg-white/10 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white"
          >
            <span className="sr-only">Prochain événement : </span>
            <span className="truncate">
              {prochain.all_day ? "" : `${heure(prochain.starts_at)} · `}
              {prochain.title}
            </span>
          </Link>
        )}
      </nav>
    </div>
  );
}

const panneau = "absolute bottom-[4.25rem] w-[min(26rem,calc(100vw-9rem))] rounded-2xl border border-brand-100 bg-white p-4 text-brand-900 shadow-[0_18px_44px_rgba(43,40,64,.22)]";

function TitrePanneau({ icone, titre, vers, lien }: { icone: "taches" | "agenda"; titre: string; vers: string; lien: string }) {
  return (
    <h2 className="mb-3 flex items-center gap-2 text-[15px] font-extrabold">
      <Icon name={icone} size={18} />
      {titre}
      <Link to={vers} className="ml-auto text-[13px] font-bold text-brand-600 hover:underline">
        {lien} →
      </Link>
    </h2>
  );
}

function PanneauTaches({ id, taches, aujourdhui, chargement }: { id: string; taches: Tache[]; aujourdhui: string; chargement: boolean }) {
  const cocher = useCocher();
  const [annonce, annoncer] = useAnnouncer();

  const ecart = (t: Tache) => ecartEnJours(t.due_on!, aujourdhui);
  const parSegment: Record<Segment, Tache[]> = {
    jour: taches.filter((t) => ecart(t) === 0),
    retard: taches.filter((t) => ecart(t) < 0),
    semaine: taches.filter((t) => ecart(t) >= 0 && ecart(t) <= 6),
  };
  // Le panneau s'ouvre sur le premier segment qui a quelque chose à montrer.
  const [segment, setSegment] = useState<Segment>(() =>
    parSegment.jour.length ? "jour" : parSegment.retard.length ? "retard" : "semaine",
  );
  const lignes = [...parSegment[segment]].sort((a, b) => a.due_on!.localeCompare(b.due_on!));
  const segments: { cle: Segment; libelle: string }[] = [
    { cle: "jour", libelle: "Pour aujourd'hui" },
    { cle: "retard", libelle: "En retard" },
    { cle: "semaine", libelle: "Cette semaine" },
  ];

  return (
    <section id={id} aria-label="Mes tâches" className={`${panneau} left-2`}>
      <TitrePanneau icone="taches" titre="Tâches" vers="/taches" lien="Tout voir" />
      <div role="group" aria-label="Échéance" className="mb-2 flex gap-1 rounded-full bg-brand-50 p-1">
        {segments.map((s) => (
          <button
            key={s.cle}
            type="button"
            aria-pressed={segment === s.cle}
            onClick={() => setSegment(s.cle)}
            className={`flex-1 rounded-full px-2 py-1.5 text-[12.5px] font-bold ${segment === s.cle ? "bg-white text-brand-900 shadow-sm" : "text-brand-600 hover:text-brand-900"}`}
          >
            {s.libelle}
            {s.cle === "retard" && parSegment.retard.length > 0 && (
              <em className="ml-1 rounded-full bg-danger-500 px-1.5 text-[11px] font-extrabold not-italic text-white">{parSegment.retard.length}</em>
            )}
          </button>
        ))}
      </div>

      {chargement ? (
        <p className="py-4 text-sm text-brand-600">Chargement…</p>
      ) : lignes.length === 0 ? (
        <p className="py-4 text-sm text-brand-600">Rien ici. Profite.</p>
      ) : (
        <ul className="max-h-72 overflow-y-auto">
          {lignes.map((t) => (
            <li key={t.id} className="flex items-start gap-3 border-b border-brand-50 py-2.5 last:border-0">
              {t.completable ? (
                <input
                  type="checkbox"
                  aria-label={`Terminer « ${t.title} »`}
                  className="mt-0.5 size-[18px] shrink-0 accent-feuille-500"
                  disabled={cocher.isPending}
                  onChange={() =>
                    cocher.mutate({ id: t.id, hubId: t.hub_id, fait: true }, { onSuccess: () => annoncer(`« ${t.title} » terminée.`) })
                  }
                />
              ) : (
                <span className="mt-0.5 size-[18px] shrink-0" />
              )}
              <span className="min-w-0">
                {t.lien ? (
                  <Link to={t.lien} className="block text-sm font-bold hover:underline">
                    {t.title}
                  </Link>
                ) : (
                  <b className="block text-sm">{t.title}</b>
                )}
                <small className={`block text-xs ${ecart(t) < 0 ? "font-bold text-danger-500" : "text-brand-600"}`}>
                  {t.prioritaire && "★ "}
                  {echeance(t.due_on!, aujourdhui)}
                  {t.project && ` · ${t.project}`}
                </small>
              </span>
            </li>
          ))}
        </ul>
      )}
      <Link to="/taches" className="mt-2 flex items-center rounded-xl border border-dashed border-brand-200 px-3 py-2 text-sm text-brand-600 hover:border-brand-400 hover:text-brand-900">
        Ajouter une tâche…
      </Link>
      <p aria-live="polite" className="sr-only">
        {annonce}
      </p>
    </section>
  );
}

function PanneauAgenda({ id, evenements, aujourdhui, chargement }: { id: string; evenements: EvenementAVenir[]; aujourdhui: string; chargement: boolean }) {
  const jours = [...new Set(evenements.map((e) => e.jour))].slice(0, 5);
  const libelleJour = (j: string) => {
    const e = ecartEnJours(j, aujourdhui);
    return e === 0 ? "Aujourd'hui" : e === 1 ? "Demain" : dateLongue(j);
  };
  return (
    <section id={id} aria-label="Mon agenda" className={`${panneau} left-24`}>
      <TitrePanneau icone="agenda" titre="Agenda" vers="/agenda" lien="Ouvrir l'agenda" />
      {chargement ? (
        <p className="py-4 text-sm text-brand-600">Chargement…</p>
      ) : jours.length === 0 ? (
        <p className="py-4 text-sm text-brand-600">Rien de prévu ces deux prochaines semaines.</p>
      ) : (
        <div className="max-h-80 overflow-y-auto">
          {jours.map((j) => (
            <section key={j} className="mb-2">
              <h3 className="mb-1 text-[12px] font-bold uppercase tracking-[.08em] text-brand-500">{libelleJour(j)}</h3>
              <ul>
                {evenements
                  .filter((e) => e.jour === j)
                  .map((e) => (
                    <li key={e.id} className="flex gap-3 py-1.5">
                      <span className="w-12 shrink-0 text-sm font-bold tabular-nums">{e.all_day ? "Journée" : heure(e.starts_at)}</span>
                      <span className="min-w-0">
                        {e.openable ? (
                          <a href={ouvrirRecording(e.id)} className="block truncate text-sm font-bold hover:underline">
                            {e.title}
                          </a>
                        ) : (
                          <b className="block truncate text-sm">{e.title}</b>
                        )}
                        <small className="block truncate text-xs text-brand-600">
                          {e.en_cours && <span className="font-bold text-feuille-600">En cours · </span>}
                          {[e.location, e.project].filter(Boolean).join(" · ")}
                        </small>
                      </span>
                    </li>
                  ))}
              </ul>
            </section>
          ))}
        </div>
      )}
    </section>
  );
}
