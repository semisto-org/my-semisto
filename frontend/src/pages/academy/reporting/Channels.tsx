import { useReferralChannels, type ReferralChannelsPostponement } from "../../../api/academyReporting";
import { TrafficSources } from "./TrafficSources";
import { ChromeReporting, Tile, card as cardClass, plural, rate } from "./Shared";

// Reporting › Canaux : how registrants heard about the activity, over all the
// sessions of the hub. Shares are out of the people who answered; several
// channels can be ticked, so they can add up to more than 100 %. Next to what
// people say, what Plausible saw: visitors and registrations by source.

export function Channels() {
  return (
    <ChromeReporting subtab="channels" query={useReferralChannels} load="Chargement des canaux…">
      {(report) => (
        <div className="grid min-w-0 items-start gap-6 xl:grid-cols-2">
          <Report report={report} />
          <TrafficSources />
        </div>
      )}
    </ChromeReporting>
  );
}

function Report({ report }: { report: ReferralChannelsPostponement }) {
  if (report.asked === 0) {
    return (
      <div className={`${cardClass} flex flex-col gap-2 p-6`} data-testid="channels-empty">
        <h2 className="m-0 text-xl font-black text-encre">Pas encore de réponse</h2>
        <p className="m-0 max-w-2xl text-encre-douce">
          La question « {report.question} » est posée sur le formulaire d'inscription de toutes les activités. Les canaux apparaîtront ici dès la prochaine inscription en ligne.
        </p>
      </div>
    );
  }

  // The strongest channel first; « Autre » always closes the list.
  const ranked = [...report.channels].sort((a, b) => Number(a.key === "other") - Number(b.key === "other") || b.count - a.count);

  return (
    <div className="flex min-w-0 flex-col gap-6">
      <dl className="m-0 grid grid-cols-2 gap-3" data-testid="channels-totals">
        <Tile libelle="Ont répondu" valeur={String(report.answered)} tint="text-prune" aide={`sur ${report.asked} ${plural(report.asked, "inscription", "inscriptions")} en ligne`} />
        <Tile libelle="Sans réponse" valeur={String(report.unanswered)} tint="text-encre" aide="La question est facultative." />
      </dl>

      <section aria-labelledby="channels-title" className={`${cardClass} p-5 md:p-6`}>
        <h2 id="channels-title" className="m-0 text-xl font-black text-encre">
          {report.question}
        </h2>
        <p className="m-0 mt-1 text-sm text-texte-discret">Part des personnes qui ont répondu. Plusieurs choix possibles : le total peut dépasser 100&nbsp;%.</p>
        <ul className="m-0 mt-5 flex list-none flex-col gap-4 p-0">
          {ranked.map((channel) => (
            <li key={channel.key} data-testid="channel">
              <div className="flex items-baseline justify-between gap-4">
                <span className="font-bold text-encre">{channel.label}</span>
                <span className="whitespace-nowrap tabular-nums text-texte-discret">
                  {channel.count} {plural(channel.count, "personne", "personnes")}
                  {channel.share !== null && <span className="ml-3 inline-block min-w-12 text-right font-bold text-encre">{rate(channel.share)}</span>}
                </span>
              </div>
              <div aria-hidden="true" className="mt-1.5 h-2.5 overflow-hidden rounded-full bg-encre/7">
                <div className="h-full rounded-full bg-prune" style={{ width: `${(channel.share ?? 0) * 100}%` }} />
              </div>
            </li>
          ))}
        </ul>
      </section>

      {report.others.length > 0 && (
        <section aria-labelledby="channels-others-title" className={`${cardClass} p-5 md:p-6`} data-testid="channels-others">
          <h2 id="channels-others-title" className="m-0 text-xl font-black text-encre">
            Ce que « Autre » veut dire
          </h2>
          <ul className="m-0 mt-3 list-none divide-y divide-encre/7 p-0">
            {report.others.map((other) => (
              <li key={other.text} className="flex items-baseline justify-between gap-4 py-2.5">
                <span className="min-w-0 text-encre [overflow-wrap:anywhere]">{other.text}</span>
                <span className="tabular-nums text-texte-discret">{other.count}</span>
              </li>
            ))}
          </ul>
        </section>
      )}
    </div>
  );
}
