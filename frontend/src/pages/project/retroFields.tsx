import { useState } from "react";
import type { RetroFields } from "../../api/projectRetrospectives";
import { focus } from "../academy/AcademyLayout";

// What every step of a retro shares: how a field saves itself as it is
// written (v1 `retro-autosave`), and a plain text field of the template.

export const fieldClass = `w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre read-only:bg-fond-vide ${focus}`;
export const labelClass = "text-sm font-bold text-encre";

export type Autosave = {
  // Saved after a pause in typing; `now` saves at once (a field left, a choice).
  queue: (key: string, fields: RetroFields) => void;
  now: (key: string, fields: RetroFields) => void;
  readOnly: boolean;
};

// A plain text field of the template: typed, it saves after a pause; left, at once.
export function TextField({
  id,
  label,
  value,
  field,
  autosave,
  rows,
  hint,
  wrap,
  context,
}: {
  id: string;
  label: string;
  // Said before the label to a screen reader (the row of a grid).
  context?: string;
  value: string;
  field: (v: string) => RetroFields;
  autosave: Autosave;
  rows?: number;
  hint?: string;
  wrap?: string;
}) {
  const [text, setText] = useState(value);
  const props = {
    id,
    value: text,
    readOnly: autosave.readOnly,
    "aria-describedby": hint ? `${id}-hint` : undefined,
    onChange: (e: { target: { value: string } }) => {
      setText(e.target.value);
      autosave.queue(id, field(e.target.value));
    },
    onBlur: () => {
      if (text !== value) autosave.now(id, field(text));
    },
  };
  return (
    <div className={`flex min-w-0 flex-col gap-1 ${wrap ?? ""}`}>
      <label htmlFor={id} className={labelClass}>
        {context && (
          <>
            <span className="sr-only">{context} :</span>{" "}
          </>
        )}
        {label}
      </label>
      {rows ? <textarea {...props} rows={rows} className={`${fieldClass} min-h-[4.5rem] py-2 [field-sizing:content]`} /> : <input {...props} className={`${fieldClass} min-h-11`} />}
      {hint && (
        <p id={`${id}-hint`} className="m-0 text-sm text-texte-discret">
          {hint}
        </p>
      )}
    </div>
  );
}

