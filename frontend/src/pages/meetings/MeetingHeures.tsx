import { Link } from "react-router";
import type { EventTimesheetLine, EventTimesheets, MeetingPage } from "../../api/meetings";
import { focus } from "../academy/CadreAcademy";

// « Heures pointées » sur la fiche d'un événement ou d'une réunion, d'après la
// v1 (`timesheets/_section`, ISC-1457 à 1459) : la question n'est pas « qu'a-t-on
// décidé » mais « puis-je jeter cette fiche ? ». Visible par tout lecteur de la
// fiche. Deux ensembles, jamais mélangés : les lignes RATTACHÉES (un fait, le
// seul ensemble que le total additionne) et les PRÉSUMÉES (même projet, même
// jour, rattachées à rien : une hypothèse, dite avec ce mot). Réunion terminée,
// les rattachées passent sur la ligne de chaque personne (v1
// `_participants_stream`) et la section ne garde que les présumées. « Modifier »
// n'est offert que sur ses propres lignes : l'écran d'édition n'en accepte pas
// d'autres.

const lien = `inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`;

export function MeetingHeures({ m }: { m: MeetingPage }) {
  const h = m.timesheets;
  if (!h) return null;
  return (
    <>
      {h.linked_in_participants && h.people.length > 0 && <HeuresParPersonne m={m} h={h} />}
      {h.section && <HeuresSection m={m} h={h} />}
    </>
  );
}

function Nature({ l }: { l: EventTimesheetLine }) {
  return <span data-testid="event-timesheet-nature">{l.nature_label}</span>;
}

// Ce qui distingue deux « Modifier » : la date quand elle sort du jour de
// l'événement, sinon les heures et la nature.
const precisionDe = (l: EventTimesheetLine) => (l.on_event_day ? `${l.hours_label}, ${l.nature_label}` : `${l.date_label}, ${l.hours_label}`);

function Modifier({ l, m, testId, precision }: { l: EventTimesheetLine; m: MeetingPage; testId: string; precision?: string }) {
  if (!l.mine) return null;
  return (
    <Link to={`/timesheets/${l.id}/edit?retour=${m.id}`} className={lien} data-testid={testId}>
      Modifier{" "}
      <span className="sr-only">ces heures{precision ? ` (${precision})` : ""}</span>
    </Link>
  );
}

function HeuresSection({ m, h }: { m: MeetingPage; h: EventTimesheets }) {
  return (
    <section aria-labelledby="event-timesheets-title" className="flex flex-col gap-3 border-t border-encre/7 pt-6" data-testid="event-timesheets-section">
      <div className="flex flex-wrap items-baseline gap-x-3">
        <h2 id="event-timesheets-title" className="m-0 text-xl font-extrabold text-encre">
          Heures pointées
        </h2>
        {h.total_label && !h.linked_in_participants && <span className="text-sm text-texte-discret">{h.total_label}</span>}
      </div>
      {!h.linked_in_participants &&
        (h.linked.length > 0 ? (
          <ul className="m-0 list-none divide-y divide-encre/7 overflow-hidden rounded-xl border border-encre/10 bg-white p-0" data-testid="event-timesheets-linked">
            {h.linked.map((l) => (
              <li key={l.id} className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1 px-4 py-2 text-sm" data-testid="event-timesheet-row" data-user-id={l.user_id}>
                <span className="min-w-0">
                  <span className="font-medium text-encre" data-testid="event-timesheet-who">{l.who}</span>
                  {" · "}
                  <span className="text-texte-discret" data-testid="event-timesheet-date">{l.date_label}</span>
                  {l.note && (
                    <>
                      {" · "}
                      <span className="text-texte-discret" data-testid="event-timesheet-note">{l.note}</span>
                    </>
                  )}
                </span>
                <span className="flex flex-wrap items-center gap-x-2 text-texte-discret">
                  <span className="tabular-nums">{l.hours_label}</span>
                  {" · "}
                  <Nature l={l} />
                  {l.kilometers_label && (
                    <>
                      {" · "}
                      <span data-testid="event-timesheet-km">{l.kilometers_label}</span>
                    </>
                  )}
                  <Modifier l={l} m={m} testId="event-timesheet-edit" precision={precisionDe(l)} />
                </span>
              </li>
            ))}
          </ul>
        ) : (
          <p className="m-0 rounded-xl bg-fond-vide px-4 py-3 text-sm text-encre-douce" data-testid="event-timesheets-empty">
            Aucune ligne d'heures n'est rattachée à cet événement.
          </p>
        ))}
      {h.presumed.length > 0 && (
        <div className="flex flex-col gap-2" data-testid="event-timesheets-presumed">
          <p className="m-0 text-sm text-texte-discret" data-testid="event-timesheets-presumed-hint">
            {h.presumed_hint}
          </p>
          <ul className="m-0 list-none divide-y divide-encre/7 overflow-hidden rounded-xl border border-dashed border-encre/10 bg-white p-0">
            {h.presumed.map((l) => (
              <li key={l.id} className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1 px-4 py-2 text-sm" data-testid="event-timesheet-presumed-row" data-user-id={l.user_id}>
                <span className="min-w-0">
                  <span className="font-medium text-encre">{l.who}</span>
                  {l.note && (
                    <>
                      {" · "}
                      <span className="text-texte-discret">{l.note}</span>
                    </>
                  )}
                </span>
                <span className="flex flex-wrap items-center gap-x-2 text-texte-discret">
                  <span className="tabular-nums">{l.hours_label}</span>
                  <Modifier l={l} m={m} testId="event-timesheet-presumed-edit" precision={precisionDe(l)} />
                </span>
              </li>
            ))}
          </ul>
        </div>
      )}
      <p className="m-0 text-xs text-texte-discret" data-testid="event-timesheets-delete-hint">
        {h.delete_hint}
      </p>
    </section>
  );
}

// Réunion terminée : les heures de chacun sur sa ligne (v1 `_participants_stream`).
function HeuresParPersonne({ m, h }: { m: MeetingPage; h: EventTimesheets }) {
  return (
    <section aria-labelledby="meeting-hours-title" className="flex flex-col gap-3" data-testid="meeting-participants-hours">
      <h2 id="meeting-hours-title" className="m-0 text-xl font-extrabold text-encre">
        Heures de chacun
      </h2>
      <ul className="m-0 list-none divide-y divide-encre/7 rounded-xl border border-encre/10 bg-white p-0">
        {h.people.map((p) => (
          <li key={p.user_id} className="flex flex-wrap items-center justify-between gap-x-4 gap-y-1 px-4 py-2 text-sm" data-testid="meeting-participant" data-user-id={p.user_id}>
            <span className="min-w-0 font-medium text-encre">
              {p.name}
              {p.organizer && <span className="ml-2 rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-prune" data-testid="meeting-organizer-badge">Organisateur·rice</span>}
              {p.attended && <span className="font-normal text-texte-discret"> · présent·e pendant la réunion</span>}
              {!p.invited && <span className="ml-2 rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-encre-douce" data-testid="meeting-also-here-badge">Aussi là</span>}
            </span>
            <span className="flex flex-col items-end gap-x-3 text-texte-discret">
              {p.timesheets.length === 0 && <span className="text-xs" data-testid="meeting-participant-no-hours">Pas d'heures pointées</span>}
              {p.timesheets.map((l) => (
                <span key={l.id} className="flex flex-wrap items-center justify-end gap-x-2" data-testid="event-timesheet-row" data-user-id={l.user_id}>
                  {!l.on_event_day && (
                    <>
                      <span className="text-texte-discret" data-testid="event-timesheet-date">{l.date_label}</span>
                      {" · "}
                    </>
                  )}
                  <span className="tabular-nums text-encre">{l.hours_label}</span>
                  {" · "}
                  <Nature l={l} />
                  {l.kilometers_label && (
                    <>
                      {" · "}
                      <span data-testid="event-timesheet-km">{l.kilometers_label}</span>
                    </>
                  )}
                  <Modifier l={l} m={m} testId="event-timesheet-edit" precision={precisionDe(l)} />
                </span>
              ))}
            </span>
          </li>
        ))}
      </ul>
      {h.total_label && (
        <p className="m-0 text-xs text-texte-discret" data-testid="event-timesheets-count">
          Heures pointées : {h.total_label}
        </p>
      )}
    </section>
  );
}
