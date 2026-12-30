import { Link, useSearchParams } from "react-router";
import { useTimeline, type TimelineBar } from "../../api/reports";
import { addDays, dayOf } from "../../lib/dates";
import { Failure } from "../../ui/Failure";
import { card as cardClass, ReportFrame, longDate, inFailure, focus, input as inputClass } from "./shared";

// « Frise » (v1 `reports/lineup`) : une ligne par projet qui a du daté sur la
// fenêtre, sa barre couvrant l'étendue de ce qu'il porte (échéances de to-dos et
// de cartes, événements), les jalons pointés, et un repère « aujourd'hui ».
// ← / Aujourd'hui / → déplacent la fenêtre de quatre semaines, comme en v1.

const WEEKS = [4, 8, 12, 26];
const NOT_IN_DAYS = 28;
const buttonClass = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton text-encre ring-1 ring-inset ring-encre/15 hover:bg-survol-liste ${focus}`;
const KINDS = { todo: "To-do", card: "Carte", event: "Événement" } as const;

export function TimelineReport() {
  const [params, setParams] = useSearchParams();
  const raw = Number(params.get("weeks"));
  const weeks = Number.isInteger(raw) && raw >= 2 && raw <= 26 ? raw : 8;
  const on = /^\d{4}-\d{2}-\d{2}$/.test(params.get("on") ?? "") ? params.get("on")! : undefined;
  const query = useTimeline(on, weeks);
  const d = query.data;
  // Le centre se lit dans l'adresse (ou au jour du hub), pas dans la réponse :
  // après un échec il n'y a plus de réponse, et les flèches doivent rester utilisables.
  const center = on ?? dayOf(new Date());
  const go = (day: string | null) =>
    setParams((p) => {
      const n = new URLSearchParams(p);
      if (day) n.set("on", day);
      else n.delete("on");
      return n;
    });
  const changeWeeks = (value: string) =>
    setParams((p) => {
      const n = new URLSearchParams(p);
      n.set("weeks", value);
      return n;
    });

  return (
    <ReportFrame titre="Frise" intro="Ce qui est en jeu à travers les projets, sur les semaines passées et à venir." pret={!!d} cle="frise" busy={query.isPlaceholderData}>
      <div className="flex flex-wrap items-end gap-2" role="group" aria-label="Fenêtre de la frise">
        <button type="button" className={buttonClass} onClick={() => go(addDays(center, -NOT_IN_DAYS))} data-testid="frise-precedent">
          <span aria-hidden="true">←</span>
          <span className="sr-only">Quatre semaines plus tôt</span>
        </button>
        <button type="button" className={buttonClass} onClick={() => go(null)} data-testid="frise-aujourdhui">
          Aujourd'hui
        </button>
        <button type="button" className={buttonClass} onClick={() => go(addDays(center, NOT_IN_DAYS))} data-testid="frise-suivant">
          <span aria-hidden="true">→</span>
          <span className="sr-only">Quatre semaines plus tard</span>
        </button>
        <label className="flex flex-col gap-1 text-sm font-bold text-encre">
          Largeur de la fenêtre
          <select value={WEEKS.includes(weeks) ? weeks : ""} onChange={(e) => changeWeeks(e.target.value)} className={inputClass}>
            {!WEEKS.includes(weeks) && <option value="">{weeks} semaines</option>}
            {WEEKS.map((s) => (
              <option key={s} value={s}>
                {s} semaines
              </option>
            ))}
          </select>
        </label>
        {d && (
          <p className="m-0 min-h-11 content-center text-sm text-texte-discret" data-testid="frise-fenetre">
            Du {longDate(d.from)} au {longDate(d.to)}
          </p>
        )}
      </div>
      {inFailure(query) ? (
        <Failure quoi="ce rapport" query={query} testId="rapports-echec" />
      ) : !d ? null : d.bars.length === 0 ? (
        <p className={`m-0 ${cardClass} p-5 text-center text-encre-douce`} data-testid="rapport-vide">
          Aucun projet n'a d'échéance ni d'événement sur cette fenêtre.
        </p>
      ) : (
        <ul className="m-0 flex min-w-0 list-none flex-col gap-2 p-0" aria-label="Projets sur la frise" data-testid="frise">
          {d.bars.map((b) => (
            <Row key={b.project.id} barre={b} aujourdhui={d.today_percent} />
          ))}
        </ul>
      )}
    </ReportFrame>
  );
}

function Row({ barre: b, aujourdhui: today }: { barre: TimelineBar; aujourdhui: number }) {
  const n = b.milestones.length;
  return (
    <li className="flex min-w-0 flex-col gap-1 rounded-2xl bg-white px-4 py-3 ring-1 ring-inset ring-encre/10" data-testid="frise-ligne">
      <div className="flex min-w-0 items-baseline justify-between gap-3">
        <Link to={`/projects/${b.project.id}`} className={`inline-flex min-h-11 items-center font-bold text-encre hover:underline [overflow-wrap:anywhere] ${focus}`}>
          {b.project.name}
        </Link>
        <span className="shrink-0 text-xs text-texte-discret">{n === 1 ? "1 jalon" : `${n} jalons`}</span>
      </div>
      <div className="relative h-6 rounded-full bg-tuile-lavande" aria-hidden="true">
        <div className="absolute inset-y-0 w-0.5 bg-point-miel ring-1 ring-encre" style={{ left: `${today}%` }} data-testid="frise-aujourdhui-repere" />
        <div className="absolute inset-y-0 rounded-full bg-prune/25 ring-1 ring-prune/40" style={{ left: `${b.offset_percent}%`, width: `${b.width_percent}%` }} />
        {b.milestones.map((m, i) => (
          <span
            key={i}
            className="absolute top-1/2 h-2.5 w-2.5 -translate-x-1/2 -translate-y-1/2 rounded-full bg-encre"
            style={{ left: `${m.percent}%` }}
            title={`${longDate(m.date)} : ${m.title}`}
            data-testid="frise-jalon"
          />
        ))}
      </div>
      <details className="text-sm text-encre-douce">
        <summary className={`inline-flex min-h-11 cursor-pointer items-center font-bold ${focus}`}>
          Voir les jalons<span className="sr-only"> de {b.project.name}</span>
        </summary>
        <ul className="m-0 flex list-none flex-col gap-1 p-0 pb-2">
          {b.milestones.map((m, i) => (
            <li key={i} className="[overflow-wrap:anywhere]" data-testid="frise-jalon-texte">
              <span className="font-bold">{longDate(m.date)}</span> : {m.title.trim() || "Sans titre"}{" "}
              <span className="text-xs uppercase tracking-[0.08em] text-texte-discret">{KINDS[m.kind]}</span>
            </li>
          ))}
        </ul>
      </details>
    </li>
  );
}

