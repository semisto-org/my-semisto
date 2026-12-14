import { useId, useState } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { useCarry, useCarryAll, type LastTime, type MeetingPage } from "../../api/meetings";
import { bouton, carte, focus } from "../academy/CadreAcademy";
import { refusal, useRefocus, type Feedback } from "./Common";

// « La dernière fois », after the v1 `last_times/_section`: what the previous
// edition of the same type left behind. The summary of its minutes, how many
// tasks each person settled (each person opens on their own tasks, the v1
// modal), and only the tasks still open, which whoever writes in the project
// carries forward into this meeting's tasks, one by one or all at once. Open
// before the meeting, folded during and after it, as in v1.

const secondaire = `${bouton} border-2 border-prune bg-white text-prune aria-disabled:cursor-wait aria-disabled:opacity-70`;
const lien = `inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`;

function carryRefusal(error: unknown): string {
  const code = error instanceof ApiError ? error.code : null;
  if (code === "not_previous_edition") return "Cette tâche ne vient pas de l'édition précédente : la page vient d'être relue.";
  if (code === "already_settled") return "Cette tâche a été soldée entre-temps : la page vient d'être relue.";
  return refusal(error);
}

export function MeetingLastTime({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const recap = m.last_time;
  const [ouvert, setOuvert] = useState(m.status !== "running" && m.status !== "ended");
  const panneau = useId();
  if (!recap) return null;
  return (
    <section aria-labelledby="meeting-last-time" className={`${carte} flex flex-col gap-3 bg-fond-vide p-5`} data-testid="last-time">
      <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-1">
        <h2 id="meeting-last-time" className="m-0 text-xl font-extrabold text-encre">
          <button
            type="button"
            aria-expanded={ouvert}
            aria-controls={panneau}
            onClick={() => setOuvert((o) => !o)}
            className={`inline-flex min-h-11 items-center gap-2 rounded-lg text-left ${focus}`}
          >
            <span aria-hidden="true" className={`inline-block text-sm text-texte-discret transition ${ouvert ? "" : "-rotate-90"}`}>
              ▾
            </span>
            La dernière fois
          </button>
        </h2>
        <Link to={recap.previous.url.replace(/^\/app/, "")} className={`${lien} break-words`} data-testid="last-time-link">
          {recap.previous.label}
        </Link>
      </div>
      <div id={panneau} hidden={!ouvert}>
        {ouvert && <Body m={m} recap={recap} feedback={feedback} />}
      </div>
    </section>
  );
}

function Body({ m, recap, feedback }: { m: MeetingPage; recap: LastTime; feedback: Feedback }) {
  const carry = useCarry(m.id);
  const carryAll = useCarryAll(m.id);
  const refocus = useRefocus();
  const occupe = carry.isPending || carryAll.isPending;
  const restantes = recap.outstanding.filter((a) => !a.carried);

  const reprendre = (id: number, body: string) => {
    if (occupe) return;
    carry.mutate(id, {
      onSuccess: () => {
        feedback.announce(`« ${body} » rejoint les tâches de cette réunion.`);
        refocus(`last-time-carried-${id}`);
      },
      onError: (e) => feedback.refuse(carryRefusal(e)),
    });
  };

  const toutReprendre = () => {
    if (occupe) return;
    carryAll.mutate(undefined, {
      onSuccess: (r) => {
        const n = r.meeting_actions.length;
        feedback.announce(n > 1 ? `${n} tâches rejoignent les tâches de cette réunion.` : n === 1 ? "Une tâche rejoint les tâches de cette réunion." : "Tout était déjà repris.");
        refocus("last-time-open");
      },
      onError: (e) => feedback.refuse(carryRefusal(e)),
    });
  };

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
        <>
          <div className="border-t border-encre/10 pt-3">
            {recap.tallies_title && <h3 className="m-0 text-sm font-bold text-encre-douce">{recap.tallies_title}</h3>}
            <ul className="m-0 mt-2 flex list-none flex-col gap-1 p-0" data-testid="last-time-tallies">
              {recap.tallies.map((t) => (
                <Tally key={t.owner_id ?? "sans"} t={t} />
              ))}
            </ul>
          </div>

          <div className="border-t border-encre/10 pt-3">
            {recap.outstanding.length > 0 ? (
              <>
                <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-2">
                  <h3 id="last-time-open" data-focus="last-time-open" tabIndex={-1} className="m-0 text-sm font-bold text-encre-douce outline-none">
                    Encore ouvertes
                  </h3>
                  {recap.can_carry && restantes.length > 0 && (
                    <button type="button" aria-disabled={occupe || undefined} onClick={toutReprendre} className={secondaire}>
                      {carryAll.isPending ? "Reprise en cours…" : "Tout reprendre"}
                    </button>
                  )}
                </div>
                <ul className="m-0 mt-2 flex list-none flex-col gap-2 p-0" data-testid="last-time-outstanding">
                  {recap.outstanding.map((a) => (
                    <li key={a.id} className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1">
                      <p className="m-0 min-w-0 flex-1 break-words text-encre">
                        {a.body} <span className="text-texte-discret [overflow-wrap:anywhere]">({a.owner ?? "Sans porteur"})</span>
                      </p>
                      {a.carried ? (
                        <span data-focus={`last-time-carried-${a.id}`} tabIndex={-1} className="inline-flex min-h-11 items-center text-sm font-bold text-ton-succes outline-none">
                          <span aria-hidden="true">✓&nbsp;</span>Reprise
                        </span>
                      ) : (
                        recap.can_carry && (
                          <button type="button" aria-disabled={occupe || undefined} onClick={() => reprendre(a.id, a.body)} className={secondaire}>
                            Reprendre{" "}
                            <span className="sr-only">« {a.body} »</span>
                          </button>
                        )
                      )}
                    </li>
                  ))}
                </ul>
                {recap.can_carry && <p className="m-0 mt-2 text-sm text-texte-discret">Reprends-les ici : elles rejoignent les tâches de cette réunion, avec leur porteur.</p>}
              </>
            ) : (
              <p className="m-0 text-ton-succes">Tout a été soldé depuis la dernière fois.</p>
            )}
          </div>
        </>
      )}

      {recap.minutes && (
        <p className="m-0">
          <Link to={recap.previous.url.replace(/^\/app/, "")} className={lien}>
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
  const [vu, setVu] = useState(false);
  const detail = useId();
  const ligne = (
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
  if (!t.owner || t.actions.length === 0) return <li className="py-1">{ligne}</li>;
  return (
    <li>
      <button
        type="button"
        aria-expanded={vu}
        aria-controls={detail}
        onClick={() => setVu((v) => !v)}
        className={`flex min-h-11 w-full items-center rounded-lg px-2 text-left hover:bg-survol-liste ${focus}`}
      >
        <span className="sr-only">Les tâches de</span>{" "}
        {ligne}
      </button>
      <ul id={detail} hidden={!vu} className="m-0 mb-2 ml-2 flex list-none flex-col gap-1.5 border-l-2 border-encre/10 p-0 pl-3">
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
