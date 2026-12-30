import { useState, type RefObject } from "react";
import type { SeanceApercu } from "../../../api/academyApercu";
import { jourDe, moisCourt, numeroDuJour } from "../../../lib/dates";
import { FOCUS } from "../../../ui/Button";
import { Card } from "../../../ui/Card";
import { Chip } from "../../../ui/Chip";
import { CardHead, HeadLink, homeCard, line, muted } from "../../accueil/parts";
import { Lien } from "../EnteteSession";
import { seanceTime } from "./days";

// « Prochaines séances »: the next ones, cancelled ones struck through; the past ones are one click away.
// Once none is left ahead, all of them show. « Ajouter une séance » is there for whoever writes in the session.

const SHOWN = 4;
const footLink = `inline-flex min-h-11 items-center text-courant font-bold text-prune underline underline-offset-2 hover:text-encre ${FOCUS}`;

export function SeancesCard({ seances, addUrl, programTo, heading }: { seances: SeanceApercu[]; addUrl: string | null; programTo: string; heading: RefObject<HTMLSpanElement | null> }) {
  const [all, setAll] = useState(false);
  const today = jourDe(new Date());
  const next = seances.filter((s) => jourDe(s.fin ?? s.debut) >= today);
  const shown = all || next.length === 0 ? seances : next.slice(0, SHOWN);
  if (seances.length === 0 && !addUrl) return null;
  if (seances.length === 0) {
    return (
      <Card className="flex flex-wrap items-center justify-between gap-x-4 px-4! py-3! md:px-[26px]!">
        <span ref={heading} tabIndex={-1} className="font-bold text-encre outline-none">
          Aucune séance pour l'instant.
        </span>
        <Lien url={addUrl!} className={footLink}>
          Ajouter une séance
        </Lien>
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
            <Seance s={s} />
          </li>
        ))}
      </ul>
      {(addUrl || shown.length < seances.length || all) && (
        <div className={`flex flex-wrap items-center gap-x-6 ${line}`}>
          {addUrl && (
            <Lien url={addUrl} className={footLink}>
              Ajouter une séance
            </Lien>
          )}
          {(all || shown.length < seances.length) && (
            <button type="button" aria-expanded={all} onClick={() => setAll((x) => !x)} className={`${footLink} cursor-pointer border-0 bg-transparent p-0`}>
              {all ? "Seulement les prochaines" : `Voir les ${seances.length} séances`}
            </button>
          )}
        </div>
      )}
    </Card>
  );
}

function Seance({ s }: { s: SeanceApercu }) {
  const day = jourDe(s.debut);
  const detail = [seanceTime(s), s.lieu].filter(Boolean).join(", ");
  return (
    <Lien url={s.url} data-testid="seance" className={`group flex min-h-11 items-center gap-3.5 py-3 text-encre no-underline ${FOCUS}`}>
      <span className="flex size-[46px] flex-none flex-col items-center justify-center rounded-menu bg-pole-academy-teinte text-h3-carte font-black leading-none text-pole-academy-texte">
        {numeroDuJour(day)}
        <span className="mt-0.5 text-[11px] font-bold">{moisCourt(day)}</span>
      </span>
      <span className="min-w-0 flex-1">
        <span className={`block text-base font-bold leading-snug [overflow-wrap:anywhere] group-hover:underline ${s.annulee ? "text-texte-discret line-through" : ""}`}>{s.titre}</span>
        {detail && <span className={`block ${muted}`}>{detail}</span>}
        {s.point_rdv && <span className={`block ${muted}`}>{s.point_rdv}</span>}
      </span>
      {s.annulee && <Chip tone="danger">Annulée</Chip>}
    </Lien>
  );
}
