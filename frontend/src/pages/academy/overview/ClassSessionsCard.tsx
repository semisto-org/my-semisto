import { useState, type RefObject } from "react";
import type { PreviewClassSession } from "../../../api/academyPreview";
import { dayOf, shortMonth, dayNumber } from "../../../lib/dates";
import { FOCUS } from "../../../ui/Button";
import { Card } from "../../../ui/Card";
import { Chip } from "../../../ui/Chip";
import { CardHead, HeadLink, homeCard, line, muted } from "../../home/parts";
import { AppLink } from "../SessionHeader";
import { classSessionTime } from "./days";

// « Prochaines séances »: the next ones, cancelled ones struck through; the past ones are one click away.
// Once none is left ahead, all of them show. « Ajouter une séance » is there for whoever writes in the session.

const SHOWN = 4;
const footLink = `inline-flex min-h-11 items-center text-courant font-bold text-prune underline underline-offset-2 hover:text-encre ${FOCUS}`;

export function ClassSessionsCard({ class_sessions: classSessions, addUrl, programTo, heading }: { class_sessions: PreviewClassSession[]; addUrl: string | null; programTo: string; heading: RefObject<HTMLSpanElement | null> }) {
  const [all, setAll] = useState(false);
  const today = dayOf(new Date());
  const next = classSessions.filter((s) => dayOf(s.finish ?? s.start) >= today);
  const shown = all || next.length === 0 ? classSessions : next.slice(0, SHOWN);
  if (classSessions.length === 0 && !addUrl) return null;
  if (classSessions.length === 0) {
    return (
      <Card className="flex flex-wrap items-center justify-between gap-x-4 px-4! py-3! md:px-[26px]!">
        <span ref={heading} tabIndex={-1} className="font-bold text-encre outline-none">
          Aucune séance pour l'instant.
        </span>
        <AppLink url={addUrl!} className={footLink}>
          Ajouter une séance
        </AppLink>
      </Card>
    );
  }
  return (
    <Card className={homeCard} aria-labelledby="seances-title">
      <CardHead
        id="seances-title"
        title={
          <span ref={heading} tabIndex={-1} className="outline-none">
            {all || next.length === 0 ? "Séances" : "Prochaines séances"}
          </span>
        }
      >
        <HeadLink to={programTo}>Programme</HeadLink>
      </CardHead>
      <ul className="m-0 list-none p-0">
        {shown.map((s) => (
          <li key={s.id} className={line}>
            <ClassSession s={s} />
          </li>
        ))}
      </ul>
      {(addUrl || shown.length < classSessions.length || all) && (
        <div className={`flex flex-wrap items-center gap-x-6 ${line}`}>
          {addUrl && (
            <AppLink url={addUrl} className={footLink}>
              Ajouter une séance
            </AppLink>
          )}
          {(all || shown.length < classSessions.length) && (
            <button type="button" aria-expanded={all} onClick={() => setAll((x) => !x)} className={`${footLink} cursor-pointer border-0 bg-transparent p-0`}>
              {all ? "Seulement les prochaines" : `Voir les ${classSessions.length} séances`}
            </button>
          )}
        </div>
      )}
    </Card>
  );
}

function ClassSession({ s }: { s: PreviewClassSession }) {
  const day = dayOf(s.start);
  const detail = [classSessionTime(s), s.location].filter(Boolean).join(", ");
  return (
    <AppLink url={s.url} data-testid="seance" className={`group flex min-h-11 items-center gap-3.5 py-3 text-encre no-underline ${FOCUS}`}>
      <span className="flex size-[46px] flex-none flex-col items-center justify-center rounded-menu bg-pole-academy-teinte text-h3-carte font-black leading-none text-pole-academy-texte">
        {dayNumber(day)}
        <span className="mt-0.5 text-[11px] font-bold">{shortMonth(day)}</span>
      </span>
      <span className="min-w-0 flex-1">
        <span className={`block text-base font-bold leading-snug [overflow-wrap:anywhere] group-hover:underline ${s.canceled ? "text-texte-discret line-through" : ""}`}>{s.title}</span>
        {detail && <span className={`block ${muted}`}>{detail}</span>}
        {s.meeting_point && <span className={`block ${muted}`}>{s.meeting_point}</span>}
      </span>
      {s.canceled && <Chip tone="danger">Annulée</Chip>}
    </AppLink>
  );
}
