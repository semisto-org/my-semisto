import { useState } from "react";
import type { MemberCandidate } from "../../api/hubSettingsScreens";
import { field as fieldClass, label as labelClass } from "./SettingsLayout";

// Choosing members of the hub for a role (marketplace moderators, the carnets
// editorial team): a searchable list of checkboxes, by name or email, accents
// and case ignored. What is checked is the whole role: the form sends the full
// list, and the server keeps only members enrolled in the hub.

const plain = (text: string) =>
  text
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase();

export function MemberChecklist({
  idPrefix,
  legend,
  hint,
  candidates,
  selected,
  onChange,
}: {
  idPrefix: string;
  legend: string;
  hint?: string;
  candidates: MemberCandidate[];
  selected: number[];
  onChange: (ids: number[]) => void;
}) {
  const [search, setSearch] = useState("");
  const q = plain(search.trim());
  const visible = q ? candidates.filter((c) => plain(`${c.name} ${c.email}`).includes(q)) : candidates;
  const chosen = candidates.filter((c) => selected.includes(c.id));

  return (
    <fieldset className="m-0 flex min-w-0 flex-col gap-2 border-0 p-0" aria-describedby={hint ? `${idPrefix}-hint` : undefined}>
      <legend className={`${labelClass} mb-1 p-0`}>{legend}</legend>
      {hint && (
        <p id={`${idPrefix}-hint`} className="m-0 text-sm text-texte-discret">
          {hint}
        </p>
      )}
      <p className="m-0 text-sm text-encre">
        {chosen.length === 0 ? "Personne pour l'instant." : `Retenus (${chosen.length}) : ${chosen.map((c) => c.name).join(", ")}.`}
      </p>
      <div className="flex flex-col gap-1 sm:w-80">
        <label htmlFor={`${idPrefix}-search`} className="text-sm text-encre-douce">
          Chercher un membre
        </label>
        <input id={`${idPrefix}-search`} type="search" value={search} onChange={(e) => setSearch(e.target.value)} className={fieldClass} />
      </div>
      {/* The filtering is said, only while a search is typed (WCAG 4.1.3). */}
      <p role="status" className="sr-only">
        {q ? (visible.length === 0 ? "Personne ne correspond." : visible.length === 1 ? "1 membre affiché." : `${visible.length} membres affichés.`) : ""}
      </p>
      <ul className="m-0 flex max-h-64 list-none flex-col gap-0.5 overflow-y-auto rounded-xl border border-encre/10 p-1">
        {visible.map((c) => (
          <li key={c.id}>
            <label className="flex min-h-11 cursor-pointer items-center gap-3 rounded-lg px-3 hover:bg-survol-liste focus-within:outline-2 focus-within:outline-prune">
              <input
                type="checkbox"
                checked={selected.includes(c.id)}
                onChange={(e) => onChange(e.target.checked ? [...selected, c.id] : selected.filter((x) => x !== c.id))}
                className="h-4 w-4 flex-none focus:outline-none"
              />
              <span className="flex min-w-0 flex-col">
                <span className="break-words text-encre">{c.name}</span>
                <span className="break-all text-xs text-texte-discret">{c.email}</span>
              </span>
            </label>
          </li>
        ))}
        {visible.length === 0 && <li className="px-3 py-2 text-texte-discret">{candidates.length === 0 ? "Aucun membre dans ce hub." : "Personne ne correspond."}</li>}
      </ul>
    </fieldset>
  );
}
