import { useId, useRef, useState } from "react";
import { notebookRefusal, type MemberHub } from "../../api/notebooks";
import { useAlertText } from "../../lib/announce";
import { DocumentEditor, type EditorHandle } from "../messaging/RichEditor";
import { field as fieldClass, fieldError as fieldErrorClass, fullPill as fullPillClass, useFocusAfterRender } from "./notebooksShared";

// Un sujet de carnet, à proposer (ProposerCarnet) ou à demander (SujetsDemandes),
// d'après les formulaires v1 (carnet_proposals/new, carnet_requests/index) :
// pour quel hub (quand le membre en a plusieurs), le sujet, son descriptif.
// Le premier hub est choisi d'avance, comme la v1. Un refus du serveur dit le
// champ fautif : le message le décrit et le focus y va.

type Body = { hub_id: number | null; title: string; description: string };
type Field = "hub" | "title" | "description";

export function TopicForm({
  hubs,
  libelles: labels,
  envoyer: send,
  inProgress,
  testId,
}: {
  hubs: MemberHub[];
  libelles: { sujet: string; example: string; descriptif: string; aide: string; bouton: string };
  envoyer: (body: Body) => Promise<unknown>;
  inProgress: boolean;
  testId: string;
}) {
  const id = useId();
  const [hub, setHub] = useState<number | null>(hubs[0]?.id ?? null);
  const [title, setTitle] = useState("");
  const description = useRef("");
  const [errors, setErrors] = useState<Partial<Record<Field, string>>>({});
  const [alert, setAlert, alertKey] = useAlertText();
  const { refs, lier: link, focus } = useFocusAfterRender<"hub" | "title" | "alerte">();
  // Le descriptif refusé : le focus va dans l'éditeur lui-même (sa zone éditable).
  const editor = useRef<EditorHandle>(null);

  const submit = async () => {
    if (inProgress) return;
    setAlert(null);
    // Le sujet est requis : le dire tout de suite, sans aller-retour.
    if (!title.trim()) {
      setErrors({ title: "Indique le sujet." });
      refs.current.title?.focus();
      return;
    }
    if (hubs.length > 1 && hub === null) {
      setErrors({ hub: "Choisis le hub de ce sujet." });
      refs.current.hub?.focus();
      return;
    }
    setErrors({});
    try {
      await send({ hub_id: hub, title: title, description: description.current });
    } catch (e) {
      const refusal = notebookRefusal(e);
      const byField: Partial<Record<Field, string>> = {};
      for (const [key, message] of Object.entries(refusal.champs)) {
        const c: Field | null = key === "title" ? "title" : key === "hub" || key === "base" ? "hub" : key === "description" ? "description" : null;
        if (c) byField[c] = message;
      }
      // Un hub où l'on n'adhère pas (`base`) sans sélecteur visible : l'alerte le dit.
      if (byField.hub && hubs.length <= 1) delete byField.hub;
      const first = (["hub", "title", "description"] as const).find((c) => byField[c]);
      setErrors(byField);
      if (first === "description") {
        editor.current?.focus();
      } else if (first) {
        refs.current[first]?.focus();
      } else {
        setAlert(refusal.message);
        focus("alerte");
      }
    }
  };

  const message = (c: Field) =>
    errors[c] ? (
      <p id={`${id}-${c}-erreur`} className={fieldErrorClass}>
        {errors[c]}
      </p>
    ) : null;

  return (
    <form
      noValidate
      className="flex flex-col gap-5"
      data-testid={testId}
      onSubmit={(e) => {
        e.preventDefault();
        void submit();
      }}
    >
      {alert && (
        <p key={alertKey} ref={link("alerte")} tabIndex={-1} role="alert" className="m-0 rounded-xl bg-tuile-rose px-4 py-3 text-sm font-semibold text-ton-erreur focus:outline-none">
          {alert}
        </p>
      )}
      {hubs.length > 1 && (
        <div>
          <label htmlFor={`${id}-hub`} className="mb-1 block text-sm font-semibold text-encre">
            Pour
          </label>
          <select
            id={`${id}-hub`}
            ref={link("hub")}
            className={fieldClass}
            value={hub ?? ""}
            aria-invalid={errors.hub ? true : undefined}
            aria-describedby={errors.hub ? `${id}-hub-erreur` : undefined}
            onChange={(e) => setHub(e.target.value ? Number(e.target.value) : null)}
          >
            {hubs.map((h) => (
              <option key={h.id} value={h.id}>
                {h.nom}
              </option>
            ))}
          </select>
          {message("hub")}
        </div>
      )}
      <div>
        <label htmlFor={`${id}-titre`} className="mb-1 block text-sm font-semibold text-encre">
          {labels.sujet}
        </label>
        <input
          id={`${id}-titre`}
          ref={link("title")}
          className={fieldClass}
          value={title}
          maxLength={200}
          required
          placeholder={labels.example}
          aria-invalid={errors.title ? true : undefined}
          aria-describedby={errors.title ? `${id}-title-erreur` : undefined}
          onChange={(e) => setTitle(e.target.value)}
        />
        {message("title")}
      </div>
      <div>
        <p id={`${id}-descriptif`} className="m-0 mb-1 text-sm font-semibold text-encre">
          {labels.descriptif}
        </p>
        <div>
          <DocumentEditor
            ref={editor}
            id={`${id}-description`}
            label={labels.descriptif}
            labelledBy={`${id}-descriptif`}
            describedBy={`${id}-aide${errors.description ? ` ${id}-description-erreur` : ""}`}
            invalid={!!errors.description}
            initial=""
            onChange={(html) => {
              description.current = html;
            }}
          />
        </div>
        <p id={`${id}-aide`} className="m-0 mt-1 text-xs text-texte-discret">
          {labels.aide}
        </p>
        {message("description")}
      </div>
      <div>
        <button type="submit" aria-disabled={inProgress || undefined} className={fullPillClass}>
          {inProgress ? "Envoi en cours…" : labels.bouton}
        </button>
      </div>
    </form>
  );
}
