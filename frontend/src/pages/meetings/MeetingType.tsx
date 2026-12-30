import { Link, useParams } from "react-router";
import { useMeetingType, type MeetingTypeDetail } from "../../api/meetings";
import { Chip } from "../../ui/Chip";
import { card as cardClass, focus } from "../academy/AcademyLayout";
import { Breadcrumb, dateLabel, LoadState, UsefulLinks } from "./Common";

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
          { label: "Types de réunions", to: "/meetings" },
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
        {t.description && <p className="m-0 mt-1 max-w-2xl break-words text-texte-discret">{t.description}</p>}
        <p className="m-0 mt-2 text-texte-discret" data-testid="meeting-type-tally">
          {plural(t.editions.length, "édition", "éditions")}
          {t.total_actions > 0 && ` · ${t.settled_actions} ${t.settled_actions > 1 ? "faites" : "faite"} sur ${t.total_actions}`}
        </p>
      </header>

      <UsefulLinks id="type-liens" links={t.links} />

      <section aria-labelledby="type-editions">
        <h2 id="type-editions" className="m-0 text-xl font-extrabold text-encre">
          Les éditions
        </h2>
        {t.editions.length === 0 ? (
          <p className="m-0 mt-2 italic text-texte-discret">Aucune édition visible pour ce type.</p>
        ) : (
          <ul className={`${cardClass} m-0 mt-3 list-none divide-y divide-encre/7 p-0`} data-testid="meeting-type-editions">
            {t.editions.map((e) => (
              <li key={e.recording_id} className="flex flex-wrap items-center gap-x-4 gap-y-1 px-5 py-3">
                <Link to={`/meetings/${e.recording_id}`} className={`inline-flex min-h-11 min-w-11 items-center break-words font-bold text-prune underline ${focus}`}>
                  {e.title}
                </Link>
                {e.starts_at && <span className="text-sm text-texte-discret">{dateLabel(e.starts_at)}</span>}
                {e.actions_total > 0 ? (
                  <span className="ml-auto flex items-center gap-2.5 text-sm text-encre-douce">
                    <span aria-hidden="true" className="h-1.5 w-24 flex-none overflow-hidden rounded-full bg-encre/10">
                      <span className="block h-full rounded-full bg-ton-succes" style={{ width: `${e.completion_percent}%` }} />
                    </span>
                    {e.actions_settled} {e.actions_settled > 1 ? "faites" : "faite"} sur {e.actions_total}
                  </span>
                ) : (
                  <span className="ml-auto text-sm italic text-texte-discret">aucune tâche relevée</span>
                )}
                {e.recap_summary && (
                  <div className="mb-1 flex w-full flex-col gap-1.5 text-sm leading-relaxed text-encre-douce" data-testid="meeting-type-edition-summary">
                    {e.recap_summary
                      .split(/\n\s*\n/)
                      .filter((p) => p.trim())
                      .map((p, i) => (
                        <p key={i} className="m-0 break-words">
                          {p.trim()}
                        </p>
                      ))}
                  </div>
                )}
              </li>
            ))}
          </ul>
        )}
      </section>

      <section aria-labelledby="type-decisions">
        <h2 id="type-decisions" className="m-0 text-xl font-extrabold text-encre">
          Registre des décisions
        </h2>
        <p className="m-0 mt-1 text-sm text-texte-discret">
          Consignées en séance ou écrites dans un compte rendu, chacune une seule fois.{" "}
          <Link to={`/decisions?type=${t.id}`} className={`font-bold text-prune underline ${focus}`}>
            Chercher et modifier
          </Link>
        </p>
        {t.decisions.length === 0 ? (
          <p className="m-0 mt-2 italic text-texte-discret">Aucune décision consignée pour l'instant.</p>
        ) : (
          <ul className="m-0 mt-3 flex list-none flex-col gap-2 p-0" data-testid="meeting-type-decisions">
            {t.decisions.map((d, i) => (
              <li key={`${d.recording_id}-${i}`} className="rounded-xl bg-fond-vide px-4 pb-1 pt-3 md:pb-3">
                <p className="m-0 whitespace-pre-line break-words text-encre">
                  {d.decision}
                  {d.superseded && <Chip tone="warning" className="ml-2">Remplacée</Chip>}
                </p>
                <p className="m-0 text-sm text-texte-discret md:mt-1">
                  <Link to={`/meetings/${d.recording_id}`} className={`inline-flex min-h-11 items-center underline md:min-h-0 ${focus}`}>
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
