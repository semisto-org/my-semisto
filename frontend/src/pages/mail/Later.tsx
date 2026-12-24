import { useState } from "react";
import { champDateHeure } from "../../lib/dates";
import { Button } from "../../ui/Button";
import { TextField } from "../../ui/Champs";
import { Icon } from "../../ui/Icon";
import { dayIn, reminderDay } from "./format";
import { Popover, popoverItem } from "./Popover";

// « Envoyer plus tard »: tomorrow or Monday at the start of the day, or when one likes.

const MORNING = "08:00";

/** The days offered: tomorrow, and the Monday after it. */
export function mornings(now = new Date()): [string, string][] {
  const weekday = new Date(`${dayIn(0, now)}T00:00:00Z`).getUTCDay();
  const monday = dayIn((8 - weekday) % 7 || 7, now);
  const tomorrow = dayIn(1, now);
  return [["Demain matin", tomorrow], ...(monday === tomorrow ? [] : [["Lundi matin", monday] as [string, string]])];
}

/** `onPick` receives « 2027-01-04T08:00 ». */
export function LaterButton({ side, className, onPick }: { side: "top" | "bottom"; className: string; onPick: (at: string) => void }) {
  return (
    <Popover label="Envoyer plus tard" side={side} width="w-80" sheet="phone" className={className} trigger={<Icon name="agenda" size={16} />}>
      {(close) => <LaterChoices onPick={(at) => { close(); onPick(at); }} />}
    </Popover>
  );
}

function LaterChoices({ onPick }: { onPick: (at: string) => void }) {
  const [picking, setPicking] = useState(false);
  const [day, setDay] = useState(dayIn(1));
  const [hour, setHour] = useState(MORNING);
  const [late, setLate] = useState(false);
  return (
    <>
      <p className="m-0 px-2.5 pb-1 pt-1.5 text-libelle font-bold text-texte-discret">Envoyer plus tard</p>
      {mornings().map(([label, date]) => (
        <button key={label} type="button" className={popoverItem} onClick={() => onPick(`${date}T${MORNING}`)}>
          <span className="flex-1">{label}</span>
          <span className="text-libelle text-texte-discret">{reminderDay(date)}, {MORNING}</span>
        </button>
      ))}
      {picking ? (
        <form
          noValidate
          className="flex flex-col gap-3 px-2.5 pb-2 pt-1.5"
          onSubmit={(e) => {
            e.preventDefault();
            const at = `${day}T${hour}`;
            // Both in Brussels, whatever the clock of this device says.
            if (!day || !hour || at <= champDateHeure(new Date().toISOString())) return setLate(true);
            onPick(at);
          }}
        >
          <div className="grid grid-cols-[minmax(0,1fr)_6.5rem] gap-2">
            <TextField label="Jour" type="date" autoFocus min={dayIn(0)} value={day} onChange={(e) => { setDay(e.target.value); setLate(false); }} />
            <TextField label="Heure" type="time" value={hour} onChange={(e) => { setHour(e.target.value); setLate(false); }} />
          </div>
          {late && <p role="alert" className="m-0 text-secondaire font-bold text-alerte">Choisis un moment à venir.</p>}
          <Button type="submit" variant="primary" className="max-md:h-11">Programmer</Button>
        </form>
      ) : (
        <button type="button" className={popoverItem} onClick={() => setPicking(true)}>Choisir le moment</button>
      )}
    </>
  );
}
