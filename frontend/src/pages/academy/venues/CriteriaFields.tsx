import { useEffect, useId, useState } from "react";
import type { OpenSession } from "../../../api/academyVenues";
import { plageCourte } from "../../../lib/dates";
import { Icon } from "../../../ui/Icon";
import { SearchSelect } from "../../../ui/SearchSelect";
import { focus } from "../CadreAcademy";
import type { Criteria } from "./criteria";
import { NEEDS } from "./fit";

export const NEW_ACTIVITY = "Une nouvelle activité";
const label = "mb-[7px] block text-[12.5px] font-black leading-tight text-encre";

// « Je cherche un lieu pour … »: the session, how many people, what is needed.
export function CriteriaFields({ criteria: c, sessions }: { criteria: Criteria; sessions: OpenSession[] }) {
  const id = useId();
  const options = [
    { valeur: "", libelle: NEW_ACTIVITY },
    ...sessions.map((s) => ({
      valeur: String(s.id),
      libelle: [s.name, plageCourte(s.starts_on, s.ends_on)].filter(Boolean).join(" · "),
      groupe: s.venue_id === null ? "Sans lieu" : "Avec un lieu",
    })),
  ].sort((a, b) => Number(a.valeur !== "") - Number(b.valeur !== "") || Number(("groupe" in a && a.groupe) === "Avec un lieu") - Number(("groupe" in b && b.groupe) === "Avec un lieu"));

  return (
    <div className="flex flex-wrap items-end gap-x-[26px] gap-y-4">
      <div className="min-w-0 flex-[1_1_300px]">
        <SearchSelect
          etiquette="Je cherche un lieu pour"
          etiquetteVisible={`${label} !mb-[3px]`}
          options={options}
          valeur={c.session ? String(c.session) : ""}
          onChoisir={(v) => c.setSession(sessions.find((s) => String(s.id) === v) ?? null)}
          testId="venue-session"
        />
      </div>
      <div className="flex-none">
        <label htmlFor={`${id}-people`} className={label}>
          Participant·es
        </label>
        <People id={`${id}-people`} value={c.people} onChange={c.setPeople} />
      </div>
      <div role="group" aria-labelledby={`${id}-needs`} className="min-w-0 flex-[2_1_420px]">
        <p id={`${id}-needs`} className={`${label} mt-0`}>
          Il me faut
        </p>
        <div className="flex flex-wrap gap-2">
          {NEEDS.map((need) => {
            const on = c.needs.includes(need.key);
            return (
              <button
                key={need.key}
                type="button"
                aria-pressed={on}
                onClick={() => c.toggleNeed(need.key)}
                className={`min-h-11 rounded-full border px-4 text-sm font-bold md:min-h-10 ${on ? "border-encre bg-encre text-white" : "border-encre/20 bg-white text-encre hover:bg-canevas"} ${focus} focus-visible:outline-offset-2`}
              >
                {need.label}
              </button>
            );
          })}
        </div>
      </div>
    </div>
  );
}

function People({ id, value, onChange }: { id: string; value: number; onChange: (n: number) => void }) {
  // What is typed stays as typed; an empty field is not « 1 ».
  const [text, setText] = useState(String(value));
  useEffect(() => setText(String(value)), [value]);
  const step = `flex w-[42px] items-center justify-center bg-transparent text-prune hover:bg-canevas ${focus} focus-visible:-outline-offset-2`;
  return (
    <div className="flex h-11 overflow-hidden rounded-champ border border-filet-champ bg-white md:h-10">
      <button type="button" aria-label="Une personne de moins" onClick={() => onChange(value - 1)} className={step}>
        <span aria-hidden="true" className="h-0.5 w-3 rounded bg-current" />
      </button>
      <input
        id={id}
        inputMode="numeric"
        autoComplete="off"
        value={text}
        onChange={(e) => {
          const typed = e.target.value.replace(/\D/g, "").slice(0, 3);
          setText(typed);
          if (Number(typed) > 0) onChange(Number(typed));
        }}
        onBlur={() => setText(String(value))}
        className={`w-10 border-0 bg-transparent p-0 text-center text-base font-black text-encre ${focus} focus-visible:-outline-offset-2`}
      />
      <button type="button" aria-label="Une personne de plus" onClick={() => onChange(value + 1)} className={step}>
        <Icon name="ajouter" size={15} />
      </button>
    </div>
  );
}
