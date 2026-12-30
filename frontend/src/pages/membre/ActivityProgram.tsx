import type { SharedProgram } from "../../api/academyProgram";
import { RichText } from "../../components/RichText";
import { dayName, timeSpan } from "../../lib/program";

// The programme of an activity, day by day, as its participants and facilitators
// read it once the team shares it (`program`, null before that).
export function ActivityProgram({ program }: { program: SharedProgram | null | undefined }) {
  if (!program) return null;
  return (
    <section className="rounded-2xl border border-encre/10 bg-white p-6" aria-labelledby="activity-program" data-testid="activity-program">
      <h2 id="activity-program" className="m-0 font-[family-name:var(--font-display)] text-lg font-medium text-encre">
        Déroulement
      </h2>
      <ol className="m-0 mt-4 flex list-none flex-col gap-6 p-0">
        {program.days.map((d) => (
          <li key={d.date}>
            <h3 className="m-0 text-base font-semibold text-encre">{dayName(d.date)}</h3>
            <ul className="m-0 mt-2 flex list-none flex-col gap-3 border-l-2 border-tuile-lavande py-0.5 pl-4">
              {d.items.map((i) => (
                <li key={i.id} className="grid gap-x-4 sm:grid-cols-[116px_1fr]">
                  <p className="m-0 text-sm font-semibold leading-6 tabular-nums text-prune">{timeSpan(i.starts, i.ends)}</p>
                  <div className="min-w-0 text-sm leading-6 text-encre-douce">
                    <p className="m-0 font-semibold text-encre [overflow-wrap:anywhere]">
                      {i.title}
                      {i.facilitators.length > 0 && <span className="font-normal text-texte-discret"> avec {i.facilitators.join(", ")}</span>}
                    </p>
                    {i.details_html && <RichText html={i.details_html} level={4} className="[&>:first-child]:mt-0.5 [&>:last-child]:mb-0" />}
                  </div>
                </li>
              ))}
            </ul>
          </li>
        ))}
      </ol>
    </section>
  );
}
