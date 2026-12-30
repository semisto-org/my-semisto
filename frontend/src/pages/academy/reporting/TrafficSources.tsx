import { useState, type ReactNode } from "react";
import { useTrafficSources, type TrafficCount, type TrafficSourcesPostponement } from "../../../api/academyReporting";
import { day, sourceName } from "../SessionFunnel";
import { card as cardClass, focus, plural } from "./Shared";

// Reporting › Canaux, what Plausible saw: visitors of the course pages and forms
// by source, and the registrations each source brought. Loaded on its own: a slow
// Plausible never holds the answers of the registrants back.

const FIRST = 8;
const number = new Intl.NumberFormat("fr-BE");
const columns = "grid grid-cols-[minmax(0,1fr)_4.5rem_5.5rem] items-baseline gap-x-3";

export function TrafficSources() {
  const q = useTrafficSources();
  return (
    <section aria-labelledby="traffic-title" className={`${cardClass} min-w-0 p-5 md:p-6`} data-testid="traffic-sources">
      <h2 id="traffic-title" className="m-0 text-xl font-black text-encre">
        D'où viennent les visites
      </h2>
      <p className="m-0 mt-1 text-sm text-texte-discret">
        Pages des formations et formulaires d'inscription{q.data ? `, depuis le ${day(q.data.since)}` : ""}. Compté par Plausible : un ordre de grandeur.
      </p>
      <div className="mt-5">
        {q.isPending ? (
          <p role="status" className="m-0 text-sm text-texte-discret">
            Lecture des statistiques…
          </p>
        ) : q.isError || q.data.error ? (
          <Note>Plausible ne répond pas pour l'instant. Les visites reviendront plus tard.</Note>
        ) : !q.data.configured ? (
          <Note>Les visites ne sont pas branchées : il manque la clé de l'API Plausible dans les réglages du serveur.</Note>
        ) : q.data.sources.length === 0 ? (
          <p className="m-0 text-encre-douce">Pas encore de visite sur la période.</p>
        ) : (
          <Sources report={q.data} />
        )}
      </div>
    </section>
  );
}

function Sources({ report }: { report: TrafficSourcesPostponement }) {
  const [all, setAll] = useState(false);
  const max = Math.max(...report.sources.map((s) => s.visitors), 1);
  const shown = all ? report.sources : report.sources.slice(0, FIRST);
  const lost = report.payment_return_registrations;
  const seen = report.sources.reduce((sum, s) => sum + s.registrations, lost);

  return (
    <>
      <div aria-hidden="true" className={`${columns} text-xs font-bold text-texte-discret`}>
        <span>Source</span>
        <span className="text-right">Visiteurs</span>
        <span className="text-right">Inscriptions</span>
      </div>
      <ul className="m-0 mt-3 flex list-none flex-col gap-4 p-0">
        {shown.map((source) => (
          <li key={source.name} data-testid="traffic-source">
            <Row count={source} label={sourceName(source.name)} strong />
            <div aria-hidden="true" className="mt-1.5 h-2.5 overflow-hidden rounded-full bg-encre/7">
              <div className="h-full rounded-full bg-prune" style={{ width: `${(source.visitors / max) * 100}%` }} />
            </div>
            {source.campaigns.length > 0 && (
              <ul aria-label={`Campagnes de ${sourceName(source.name)}`} className="m-0 mt-2 flex list-none flex-col gap-1.5 p-0">
                {source.campaigns.map((campaign) => (
                  <li key={campaign.name} className="text-sm">
                    <Row count={campaign} label={campaign.name} />
                  </li>
                ))}
              </ul>
            )}
          </li>
        ))}
      </ul>
      {report.sources.length > FIRST && (
        <button type="button" onClick={() => setAll(!all)} className={`mt-4 min-h-11 cursor-pointer rounded-full border-0 bg-fond-vide px-4 text-[15px] font-bold text-encre md:min-h-[38px] md:text-bouton ${focus}`}>
          {all ? "Voir moins" : `Voir les ${report.sources.length} sources`}
        </button>
      )}
      <p className="m-0 mt-5 border-0 border-t border-solid border-encre/7 pt-4 text-sm text-texte-discret">
        Plausible a vu {number.format(seen)} {plural(seen, "inscription", "inscriptions")} sur {number.format(report.online_registrations)} en ligne.
        {lost > 0 && ` Pour ${number.format(lost)} d'entre elles, la source s'est perdue au retour du paiement.`}
      </p>
    </>
  );
}

function Row({ count, label, strong = false }: { count: TrafficCount; label: string; strong?: boolean }) {
  return (
    <div className={columns}>
      <span className={`[overflow-wrap:anywhere] ${strong ? "font-bold text-encre" : "pl-3 text-encre-douce"}`}>{label}</span>
      <span className="text-right tabular-nums text-texte-discret">
        {number.format(count.visitors)}
        <span className="sr-only"> {plural(count.visitors, "visiteur", "visiteurs")}</span>
      </span>
      <span className={`text-right tabular-nums ${count.registrations > 0 ? "font-bold text-encre" : "text-texte-discret"}`}>
        {number.format(count.registrations)}
        <span className="sr-only"> {plural(count.registrations, "inscription", "inscriptions")}</span>
      </span>
    </div>
  );
}

function Note({ children }: { children: ReactNode }) {
  return <p className="m-0 rounded-2xl bg-tuile-ble px-4 py-3 text-sm text-encre-douce">{children}</p>;
}
