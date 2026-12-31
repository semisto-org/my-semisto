import { useState } from "react";
import { useParams } from "react-router";
import { useProgramChange, useSessionProgram, type ProgramDay, type ProgramItem, type SessionProgram } from "../../api/academyProgram";
import { ApiError } from "../../api/client";
import { RichText } from "../../components/RichText";
import { dayName, timeSpan } from "../../lib/program";
import { Switch } from "../../ui/Fields";
import { SearchableList } from "../../ui/SearchableList";
import { SideDrawer } from "../../ui/Drawer";
import { button as buttonClass, createButton as createButtonClass, card as cardClass, focus } from "./AcademyLayout";
import { SessionHeader, AppLink } from "./SessionHeader";
import { SessionThread } from "./Attendances";
import { ProgramItemForm } from "./ProgramItemForm";

// The « Déroulement » tab of a session (asked by the Academy coordination on
// 2026-12-25): what happens, day by day and moment by moment, for a week like
// Focus as for a single day. A moment opens in a drawer to be corrected. The
// switch shows the programme to participants in My Semisto.

export function Program() {
  const { id } = useParams();
  const page = useSessionProgram(id);
  const missing = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);

  return (
    <div className="flex max-w-page flex-col gap-6">
      <SessionThread id={id} nom={page.data?.entete.session.nom} page="Déroulement" />
      {page.data ? (
        <>
          <SessionHeader entete={page.data.entete} actif="program" />
          <Content program={page.data} />
        </>
      ) : missing ? (
        <p className="m-0 text-encre-douce">Cette session est introuvable, ou tu n'y as pas accès.</p>
      ) : page.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger le déroulement.</p>
          <button type="button" onClick={() => void page.refetch()} className={`${buttonClass} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du déroulement…
        </p>
      )}
    </div>
  );
}

type Drawer = { item: number | null; day: string; starts: string; turn: number };

const lastEnd = (day: ProgramDay | undefined) => {
  const last = day?.items.at(-1);
  return last?.ends ?? "";
};

function Content({ program }: { program: SessionProgram }) {
  const [drawer, setDrawer] = useState<Drawer | null>(null);
  const [said, setSaid] = useState("");
  const [refusal, setRefusal] = useState<string | null>(null);
  const change = useProgramChange(program);
  const { days, writable } = program;
  const edited = drawer?.item ? days.flatMap((d) => d.items).find((i) => i.id === drawer.item) : undefined;
  const add = (day: ProgramDay | undefined) => setDrawer({ item: null, day: day?.date ?? "", starts: lastEnd(day), turn: 0 });
  const failed = () => setRefusal("L'enregistrement n'a pas abouti. Réessaie dans un instant.");
  const filled = days.some((d) => d.items.length > 0);

  const share = (shared: boolean) => {
    if (change.isPending) return;
    setRefusal(null);
    change.mutate({ action: "share", shared }, { onSuccess: () => setSaid(shared ? "Les participant·es voient le déroulement." : "Le déroulement est réservé à l'équipe."), onError: failed });
  };
  const moveDay = (from: string, to: string) => {
    if (change.isPending) return;
    setRefusal(null);
    change.mutate({ action: "move_day", from, to }, { onSuccess: () => setSaid(`Tout est déplacé au ${dayName(to).toLowerCase()}.`), onError: failed });
  };

  return (
    <div className="flex flex-col gap-5">
      <div className="flex flex-wrap items-start justify-between gap-x-6 gap-y-3">
        <div className="flex min-w-0 flex-col gap-1">
          <h2 className="m-0 text-2xl font-black text-encre">Déroulement</h2>
          <p className="m-0 text-[15px] text-texte-discret">Ce qui se passe, jour par jour : l'heure, le contenu et qui anime.</p>
        </div>
        {writable && (
          <button type="button" onClick={() => add(days.find((d) => d.in_session && d.items.length === 0) ?? days[0])} className={`${createButtonClass} max-sm:w-full`} data-testid="program-add">
            Ajouter un moment
          </button>
        )}
      </div>

      {writable && (
        <div className="flex flex-wrap items-center gap-x-4 gap-y-1 rounded-champ bg-tuile-lavande px-4 py-2" data-testid="program-share">
          <Switch label="Montrer aux participant·es" checked={program.shared} onChange={share} disabled={change.isPending} />
          <p className="m-0 pb-2 text-secondaire text-encre-douce sm:py-2">
            {!program.shared ? "Pour l'instant, seule l'équipe le voit." : filled ? "Visible sur la page de l'activité, dans My Semisto." : "Il apparaîtra dans My Semisto dès le premier moment ajouté."}
          </p>
        </div>
      )}
      <p role="status" className="sr-only" data-testid="program-said">
        {said}
      </p>
      {refusal && (
        <p role="alert" className="m-0 rounded-champ bg-tuile-rose px-4 py-3 text-courant font-bold text-ton-erreur">
          {refusal}
        </p>
      )}

      {days.length === 0 ? (
        <div className={`${cardClass} px-5 py-10 text-center`} data-testid="program-empty">
          <p className="m-0 text-lg font-black text-encre">Cette session n'a pas encore de date</p>
          <p className="m-0 mt-1 text-[15px] text-texte-discret">
            {writable ? (
              <>
                Ajoute ses séances dans l'<AppLink url={program.overview_url} className={`font-bold text-prune underline ${focus}`}>Aperçu</AppLink> : un jour s'ouvre ici pour chacune.
              </>
            ) : (
              "Son déroulement viendra avec ses séances."
            )}
          </p>
        </div>
      ) : (
        <ol className="m-0 flex list-none flex-col gap-4 p-0" data-testid="program-days">
          {days.map((d) => (
            <li key={d.date}>
              <Day day={d} program={program} onAdd={() => add(d)} onOpen={(i) => setDrawer({ item: i.id, day: i.day, starts: "", turn: 0 })} onMove={(to) => moveDay(d.date, to)} />
            </li>
          ))}
        </ol>
      )}

      {drawer && (!drawer.item || edited) && (
        <SideDrawer titleId="program-item-title" onClose={() => setDrawer(null)}>
          <ProgramItemForm
            key={drawer.turn}
            program={program}
            item={edited}
            day={drawer.day}
            starts={drawer.starts}
            onClose={() => setDrawer(null)}
            onDone={(text, next) => {
              setSaid(text);
              setDrawer(next ? { item: null, ...next, turn: drawer.turn + 1 } : null);
            }}
          />
        </SideDrawer>
      )}
    </div>
  );
}

function Day({ day, program, onAdd, onOpen, onMove }: { day: ProgramDay; program: SessionProgram; onAdd: () => void; onOpen: (item: ProgramItem) => void; onMove: (to: string) => void }) {
  const { writable } = program;
  const inSession = program.days.filter((d) => d.in_session);
  const rank = inSession.indexOf(day);
  const titleId = `program-day-${day.date}`;
  const classSessions = day.class_sessions.filter((s) => s.title && s.title !== program.entete.session.nom);
  const written = day.class_sessions.filter((s) => s.day_program_html);

  return (
    <section aria-labelledby={titleId} className={`${cardClass} grid gap-x-6 gap-y-3 p-[18px] sm:p-[22px] lg:grid-cols-[210px_1fr]`} data-testid="program-day">
      <header className="flex min-w-0 items-start justify-between gap-3 lg:flex-col lg:justify-start">
        <div className="min-w-0">
          <p className={`m-0 text-sur-titre font-black uppercase tracking-[0.1em] ${day.in_session ? "text-texte-discret" : "text-ton-attention"}`}>
            {day.in_session ? (inSession.length > 1 ? `Jour ${rank + 1}` : "La journée") : "Hors des dates"}
          </p>
          <h3 id={titleId} className="m-0 mt-0.5 text-[19px] font-black leading-tight text-encre">
            {dayName(day.date)}
          </h3>
          {classSessions.map((s) => (
            <p key={s.id} className="m-0 mt-1 text-secondaire text-texte-discret [overflow-wrap:anywhere]">
              {s.title}
            </p>
          ))}
        </div>
        {writable && (
          <button type="button" onClick={onAdd} aria-label={`Ajouter un moment, ${dayName(day.date).toLowerCase()}`} className={`${buttonClass} flex-none border border-encre/20 bg-white text-encre lg:mt-1`}>
            <span aria-hidden="true">+</span> Ajouter
          </button>
        )}
      </header>

      <div className="flex min-w-0 flex-col gap-3">
        {!day.in_session && writable && (
          <div className="flex flex-col gap-2 rounded-champ bg-tuile-ble px-4 py-3">
            <p className="m-0 text-courant text-encre">Les séances ne couvrent plus ce jour.</p>
            {inSession.length > 0 && (
              <SearchableList
                label={`Déplacer tout le ${dayName(day.date).toLowerCase()} vers`}
                compact
                options={[{ valeur: "", libelle: "Tout déplacer vers…" }, ...inSession.map((d) => ({ valeur: d.date, libelle: dayName(d.date) }))]}
                valeur=""
                onChoose={(to) => to && onMove(to)}
                className="max-w-xs"
              />
            )}
          </div>
        )}
        {written.map((s) => (
          <div key={s.id} className="rounded-champ bg-fond-vide px-4 py-3" data-testid="program-seance-text">
            <div className="flex flex-wrap items-baseline justify-between gap-x-4">
              <p className="m-0 text-secondaire font-bold text-encre-douce">Déroulé écrit dans la séance</p>
              {writable && (
                <AppLink url={s.url} className={`inline-flex min-h-11 items-center text-secondaire font-bold text-prune underline md:min-h-0 ${focus}`}>
                  Modifier dans la séance
                </AppLink>
              )}
            </div>
            <RichText html={s.day_program_html!} level={4} className="text-[15px] text-encre" />
          </div>
        ))}
        {day.items.length > 0 ? (
          <ol className="-mb-3 -mt-1 flex list-none flex-col p-0 lg:-mt-3">
            {day.items.map((i) => (
              <Moment key={i.id} item={i} onOpen={writable ? () => onOpen(i) : undefined} />
            ))}
          </ol>
        ) : (
          written.length === 0 && <p className="m-0 rounded-champ bg-fond-vide px-4 py-3.5 text-[15px] text-texte-discret">Rien de prévu pour l'instant.</p>
        )}
      </div>
    </section>
  );
}

// The button covers its whole row; a link written in the note stays above it.
function Moment({ item, onOpen }: { item: ProgramItem; onOpen: (() => void) | undefined }) {
  return (
    <li className={`group relative grid gap-x-4 gap-y-0.5 border-t border-encre/7 px-2 py-3 first:border-t-0 sm:grid-cols-[116px_1fr] ${onOpen ? "hover:bg-survol-liste" : ""}`} data-testid="program-item">
      <p className="m-0 text-secondaire font-bold leading-6 tabular-nums text-prune">{timeSpan(item.starts, item.ends)}</p>
      <div className="min-w-0">
        <div className="flex flex-wrap items-baseline gap-x-3">
          <h4 className="m-0 text-base font-bold leading-6 text-encre [overflow-wrap:anywhere]">
            {onOpen ? (
              <button type="button" onClick={onOpen} aria-label={`Modifier ${item.title}`} className={`rounded-md text-left font-bold text-encre after:absolute after:inset-0 after:content-[''] group-hover:underline ${focus}`}>
                {item.title}
              </button>
            ) : (
              item.title
            )}
          </h4>
          {item.facilitators.length > 0 && <p className="m-0 text-secondaire text-texte-discret">avec {item.facilitators.join(", ")}</p>}
        </div>
        {item.details_html && <RichText html={item.details_html} level={5} className="text-[15px] text-encre-douce [&>:first-child]:mt-0.5 [&>:last-child]:mb-0 [&_a]:relative [&_a]:z-[1]" />}
      </div>
    </li>
  );
}
