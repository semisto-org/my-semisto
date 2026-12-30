import { useId, useState } from "react";
import { Link } from "react-router";
import type { LastTime, MeetingPage } from "../../api/meetings";
import { card as cardClass, focus } from "../academy/AcademyLayout";
import { sectionTitle as sectionTitleClass } from "./Common";

// « La dernière fois », after the v1 `last_times/_section`: what the previous
// edition of the same type left behind. The summary of its minutes and how many
// tasks each person settled (each person opens on their own tasks, the v1
// modal). What is still open, from that edition and the ones before, is sorted
// in `MeetingTriage`. Open before the meeting, folded during and after it.

const linkClass = `inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`;

// `unfolded`: read in its own window, there is nothing to unfold.
export function MeetingLastTime({ m, unfolded = false }: { m: MeetingPage; unfolded?: boolean }) {
  const recap = m.last_time;
  const [open, setOpen] = useState(unfolded || (m.status !== "running" && m.status !== "ended"));
  const panel = useId();
  if (!recap) return null;
  return (
    <section aria-labelledby="meeting-last-time" className={`${cardClass} flex flex-col gap-3 bg-fond-vide p-5`} data-testid="last-time">
      <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-1">
        <h2 id="meeting-last-time" className={sectionTitleClass}>
          <button
            type="button"
            aria-expanded={open}
            aria-controls={panel}
            onClick={() => setOpen((o) => !o)}
            className={`inline-flex min-h-11 items-center gap-2 rounded-lg text-left ${focus}`}
          >
            <span aria-hidden="true" className={`inline-block text-sm text-texte-discret transition ${open ? "" : "-rotate-90"}`}>
              ▾
            </span>
            La dernière fois
          </button>
        </h2>
        <Link to={recap.previous.url.replace(/^\/app/, "")} className={`${linkClass} break-words`} data-testid="last-time-link">
          {recap.previous.label}
        </Link>
      </div>
      <div id={panel} hidden={!open}>
        {open && <Body recap={recap} />}
      </div>
    </section>
  );
}

function Body({ recap }: { recap: LastTime }) {
  return (
    <div className="flex flex-col gap-4">
      {recap.summary_paragraphs.length > 0 ? (
        <div className="flex flex-col gap-2 text-encre" data-testid="last-time-summary">
          {recap.summary_paragraphs.map((p, i) => (
            <p key={i} className="m-0 break-words">
              {p}
            </p>
          ))}
        </div>
      ) : (
        <p className="m-0 italic text-texte-discret">Pas de compte rendu écrit pour cette édition.</p>
      )}

      {recap.total > 0 && (
        <div className="border-t border-encre/10 pt-3">
          {recap.tallies_title && <h3 className="m-0 text-sm font-bold text-encre-douce">{recap.tallies_title}</h3>}
          <ul className="m-0 mt-2 flex list-none flex-col gap-1 p-0" data-testid="last-time-tallies">
            {recap.tallies.map((t) => (
              <Tally key={t.owner_id ?? "sans"} t={t} />
            ))}
          </ul>
          {recap.tallies.every((t) => t.outstanding === 0) && <p className="m-0 mt-2 text-ton-succes">Tout a été soldé depuis la dernière fois.</p>}
        </div>
      )}

      {recap.minutes && (
        <p className="m-0">
          <Link to={recap.previous.url.replace(/^\/app/, "")} className={linkClass}>
            Voir le compte rendu
          </Link>
        </p>
      )}
    </div>
  );
}

// One person's tally: « n faites sur n », what is still open, and their tasks
// on demand (the v1 detail modal), each with its state in a word.
function Tally({ t }: { t: LastTime["tallies"][number] }) {
  const [seen, setSeen] = useState(false);
  const detail = useId();
  const row = (
    <span className="flex flex-wrap items-center gap-x-3 gap-y-1">
      <span className={`min-w-24 [overflow-wrap:anywhere] ${t.owner ? "text-encre" : "italic text-texte-discret"}`}>{t.owner ?? "Sans porteur"}</span>
      <span className="sr-only">,</span>{" "}
      <span aria-hidden="true" className="h-1.5 w-28 flex-none overflow-hidden rounded-full bg-encre/10">
        <span className="block h-full rounded-full bg-vert-action" style={{ width: `${t.percent}%` }} />
      </span>
      <span className="text-encre-douce">{t.count_label}</span>
      {t.open_label && <span className="sr-only">,</span>}{" "}
      {t.open_label && <span className="rounded-full bg-tuile-ble px-2.5 py-0.5 text-xs font-bold text-ton-attention">{t.open_label}</span>}
    </span>
  );
  if (!t.owner || t.actions.length === 0) return <li className="py-1">{row}</li>;
  return (
    <li>
      <button
        type="button"
        aria-expanded={seen}
        aria-controls={detail}
        onClick={() => setSeen((v) => !v)}
        className={`flex min-h-11 w-full items-center rounded-lg px-2 text-left hover:bg-survol-liste ${focus}`}
      >
        <span className="sr-only">Les tâches de</span>{" "}
        {row}
      </button>
      <ul id={detail} hidden={!seen} className="m-0 mb-2 ml-2 flex list-none flex-col gap-1.5 border-l-2 border-encre/10 p-0 pl-3">
        {t.actions.map((a) => (
          <li key={a.id} className="flex flex-wrap items-start justify-between gap-x-3 gap-y-1">
            <span className="min-w-0 flex-1 break-words text-sm text-encre">{a.body}</span>
            <span className={`flex-none rounded-full px-2.5 py-0.5 text-xs font-bold ${a.settled ? "bg-tuile-pousse text-ton-succes" : "bg-tuile-ble text-ton-attention"}`}>
              {a.state_label}
            </span>
          </li>
        ))}
      </ul>
    </li>
  );
}
