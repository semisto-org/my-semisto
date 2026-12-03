import { Link, useParams } from "react-router";
import { useMeetingType, type MeetingTypeDetail } from "../../api/meetings";
import { carte, focus } from "../academy/CadreAcademy";
import { Breadcrumb, dateLabel, LoadState } from "./Common";

// The page of a meeting type, after the v1 `meeting_types#show` screen: its
// useful links, its editions with how many of their tasks are done, and the
// decisions register, the « Décisions » sections of the minutes end to end.

const plural = (n: number, one: string, many: string) => `${n} ${n > 1 ? many : one}`;

export function MeetingType() {
  const { id } = useParams();
  const type = useMeetingType(id);
  return (
    <div className="flex max-w-[960px] flex-col gap-6 pb-10">
      <Breadcrumb
        steps={[
          { label: "Agenda", to: "/agenda" },
          { label: "Réunions", to: "/meetings" },
        ]}
        current={type.data?.name ?? "Type de réunion"}
      />
      <LoadState query={type} what="Ce type de réunion">
        {type.data && <Detail t={type.data} />}
      </LoadState>
    </div>
  );
}

function Detail({ t }: { t: MeetingTypeDetail }) {
  return (
    <>
      <header>
        <h1 className="m-0 break-words text-[clamp(1.75rem,5vw,2.5rem)] font-extrabold leading-tight text-encre">{t.name}</h1>
        {t.description && <p className="m-0 mt-1 max-w-2xl break-words text-loam-600">{t.description}</p>}
        <p className="m-0 mt-2 text-loam-600" data-testid="meeting-type-tally">
          {plural(t.editions.length, "édition", "éditions")}
          {t.total_actions > 0 && ` · ${t.settled_actions} ${t.settled_actions > 1 ? "faites" : "faite"} sur ${t.total_actions}`}
        </p>
      </header>

      {t.links.length > 0 && (
        <section aria-labelledby="type-liens">
          <h2 id="type-liens" className="m-0 text-xl font-extrabold text-loam-800">
            Liens utiles
          </h2>
          <ul className="m-0 mt-2 flex list-none flex-wrap gap-x-4 p-0">
            {t.links.map((l) => (
              <li key={l.id}>
                <a
                  href={l.url}
                  {...(l.internal ? {} : { target: "_blank", rel: "noopener noreferrer" })}
                  className={`inline-flex min-h-11 items-center break-all font-bold text-brand-700 underline ${focus}`}
                >
                  {l.label}
                  {!l.internal && <span className="sr-only"> (s'ouvre dans un nouvel onglet)</span>}
                </a>
              </li>
            ))}
          </ul>
        </section>
      )}

      <section aria-labelledby="type-editions">
        <h2 id="type-editions" className="m-0 text-xl font-extrabold text-loam-800">
          Les éditions
        </h2>
        {t.editions.length === 0 ? (
          <p className="m-0 mt-2 italic text-loam-600">Aucune édition visible pour ce type.</p>
        ) : (
          <ul className={`${carte} m-0 mt-3 list-none divide-y divide-loam-100 p-0`} data-testid="meeting-type-editions">
            {t.editions.map((e) => (
              <li key={e.recording_id} className="flex flex-wrap items-center gap-x-4 gap-y-1 px-5 py-3">
                <Link to={`/meetings/${e.recording_id}`} className={`inline-flex min-h-11 items-center break-words font-bold text-brand-700 underline ${focus}`}>
                  {e.title}
                </Link>
                {e.starts_at && <span className="text-sm text-loam-600">{dateLabel(e.starts_at)}</span>}
                {e.actions_total > 0 ? (
                  <span className="ml-auto flex items-center gap-2.5 text-sm text-loam-700">
                    <span aria-hidden="true" className="h-1.5 w-24 flex-none overflow-hidden rounded-full bg-loam-200">
                      <span className="block h-full rounded-full bg-feuille-500" style={{ width: `${e.completion_percent}%` }} />
                    </span>
                    {e.actions_settled} {e.actions_settled > 1 ? "faites" : "faite"} sur {e.actions_total}
                  </span>
                ) : (
                  <span className="ml-auto text-sm italic text-loam-600">aucune tâche relevée</span>
                )}
              </li>
            ))}
          </ul>
        )}
      </section>

      <section aria-labelledby="type-decisions">
        <h2 id="type-decisions" className="m-0 text-xl font-extrabold text-loam-800">
          Registre des décisions
        </h2>
        <p className="m-0 mt-1 text-sm text-loam-600">Les sections « Décisions » des comptes rendus, bout à bout, extraites telles quelles, jamais résumées.</p>
        {t.decisions.length === 0 ? (
          <p className="m-0 mt-2 italic text-loam-600">Aucune décision consignée pour l'instant.</p>
        ) : (
          <ul className="m-0 mt-3 flex list-none flex-col gap-2 p-0" data-testid="meeting-type-decisions">
            {t.decisions.map((d, i) => (
              <li key={`${d.recording_id}-${i}`} className="rounded-xl bg-loam-50 px-4 py-3">
                <p className="m-0 whitespace-pre-line break-words text-loam-900">{d.decision}</p>
                <p className="m-0 mt-1 text-sm text-loam-600">
                  <Link to={`/meetings/${d.recording_id}`} className={`inline-flex min-h-11 items-center underline ${focus}`}>
                    {d.edition_title}
                    {d.starts_at ? `, ${dateLabel(d.starts_at)}` : ""}
                  </Link>
                </p>
              </li>
            ))}
          </ul>
        )}
      </section>
    </>
  );
}
