import { useRef, useState, type FormEvent } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../../api/client";
import { useSaveIdea, useIdeaRecord, type IdeaRecord } from "../../../api/academyIdeas";
import { sendFile } from "../../../api/directUpload";
import { DocumentEditor } from "../../messaging/RichEditor";
import { sanitize } from "../../messaging/rich";
import { button as buttonClass, card as cardClass, ChromeLens, focus } from "../lens/Chrome";

// Academy › Idées › noter une idée ou la modifier, d'après l'écran v1
// `/academio/ideas/:id/edit` : le titre, la catégorie (avec les catégories déjà
// utilisées en suggestions), les tags séparés par des virgules et les notes en
// éditeur riche. Tout s'enregistre d'un bouton (POST ou PATCH /academio/ideas) et
// ramène au carnet, qui annonce l'enregistrement. Des notes que l'éditeur ne sait
// pas garder (une vidéo, un cadre intégré) restent telles quelles, sans être renvoyées.

const fieldClass = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre aria-[invalid=true]:border-alerte ${focus}`;
const labelClass = "text-sm font-bold text-encre";
const helpClass = "m-0 text-xs text-texte-discret";

export function IdeaPage() {
  const parameter = useParams().id;
  const id = parameter === undefined ? null : Number(parameter);

  return (
    <ChromeLens<IdeaRecord>
      tab="ideas"
      thread={[
        { label: "Idées", to: "/academy/ideas" },
        { label: id === null ? "Noter une idée" : "Modifier l'idée" },
      ]}
      // eslint-disable-next-line react-hooks/rules-of-hooks
      query={(active) => useIdeaRecord(id, active)}
      load="Chargement de l'idée…"
      failure="Impossible de charger l'idée."
      notFound="Cette idée n'est pas dans le carnet de ce hub."
    >
      {(d) => (
        <>
          <h2 className="m-0 break-words text-[clamp(1.6rem,4vw,2.2rem)] font-black leading-tight text-encre">{d.idea ? d.idea.title : "Noter une idée"}</h2>
          <Form key={d.idea?.id ?? "nouvelle"} d={d} />
        </>
      )}
    </ChromeLens>
  );
}

function Form({ d }: { d: IdeaRecord }) {
  const idea = d.idea;
  const [title, setTitle] = useState(idea?.title ?? "");
  const [category, setCategory] = useState(idea?.category ?? "");
  const [tags, setTags] = useState((idea?.tags ?? []).join(", "));
  const notes = useRef(idea?.notes_source_html ?? "");
  const [titleError, setTitleError] = useState(false);
  const [errors, setErrors] = useState<string[]>([]);
  const titleRef = useRef<HTMLInputElement>(null);
  const errorRef = useRef<HTMLDivElement>(null);
  const save = useSaveIdea(idea?.id ?? null);
  const navigate = useNavigate();
  const editableFields = idea ? idea.notes_editable : true;

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (save.isPending) return;
    setErrors([]);
    const text = title.trim();
    setTitleError(!text);
    if (!text) return titleRef.current?.focus();
    save.mutate(
      {
        title: text,
        category: category.trim(),
        tags: tags.split(",").map((t) => t.trim().replace(/^#/, "")).filter(Boolean),
        // Le texte brut d'avant l'éditeur est remplacé par les notes riches ; on n'écrit
        // pas `content`, qui n'est plus montré.
        ...(editableFields ? { notes: notes.current } : {}),
      },
      {
        onSuccess: () => navigate(d.return_to.replace(/^\/app/, ""), { state: { announcement: idea ? "Idée mise à jour." : "Idée notée dans le carnet." } }),
        onError: (err) => {
          const details = err instanceof ApiError ? (err.details as { error?: { messages?: string[] } }) : undefined;
          const messages = details?.error?.messages;
          const refusal = err instanceof ApiError && err.code === "notes_not_editable" ? ["Ces notes portent un élément que cet écran ne sait pas garder : elles restent telles quelles."] : null;
          setErrors(refusal ?? (messages?.length ? messages : ["L'enregistrement n'a pas abouti. Ce que tu as saisi est gardé, réessaie."]));
          window.requestAnimationFrame(() => errorRef.current?.focus());
        },
      },
    );
  };

  return (
    <form onSubmit={send} noValidate aria-label={idea ? "Modifier l'idée" : "Noter une idée"} className={`${cardClass} flex max-w-2xl flex-col gap-5 p-4 sm:p-6`}>
      {errors.length > 0 && (
        <div ref={errorRef} tabIndex={-1} role="alert" className={`rounded-lg border border-alerte/30 bg-tuile-rose p-3 text-sm text-ton-erreur ${focus}`}>
          <p className="m-0 font-bold">L'idée n'est pas enregistrée.</p>
          <ul className="m-0 mt-1 pl-5">
            {errors.map((m) => (
              <li key={m}>{m}</li>
            ))}
          </ul>
        </div>
      )}

      <div className="flex flex-col gap-1">
        <label htmlFor="idee-titre" className={labelClass}>
          Titre
        </label>
        <input
          ref={titleRef}
          id="idee-titre"
          value={title}
          onChange={(e) => {
            setTitle(e.target.value);
            if (e.target.value.trim()) setTitleError(false);
          }}
          required
          aria-required="true"
          aria-invalid={titleError ? true : undefined}
          aria-describedby={titleError ? "idee-titre-erreur" : undefined}
          autoComplete="off"
          className={fieldClass}
        />
        {titleError && (
          <p id="idee-titre-erreur" className="m-0 text-sm font-bold text-alerte">
            Donne un titre à l'idée.
          </p>
        )}
      </div>

      <div className="flex flex-col gap-1">
        <label htmlFor="idee-categorie" className={labelClass}>
          Catégorie
        </label>
        <input id="idee-categorie" list="idee-categories" value={category} onChange={(e) => setCategory(e.target.value)} autoComplete="off" className={fieldClass} />
        <datalist id="idee-categories">
          {d.categories.map((c) => (
            <option key={c} value={c} />
          ))}
        </datalist>
      </div>

      <div className="flex flex-col gap-1">
        <label htmlFor="idee-tags" className={labelClass}>
          Tags
        </label>
        <input id="idee-tags" value={tags} onChange={(e) => setTags(e.target.value)} aria-describedby="idee-tags-aide" placeholder="printemps, verger" autoComplete="off" className={fieldClass} />
        <p id="idee-tags-aide" className={helpClass}>
          Sépare les tags par des virgules.
        </p>
      </div>

      <div className="flex flex-col gap-1">
        <span id="idee-notes-label" className={labelClass}>
          Notes
        </span>
        {editableFields ? (
          <div className="rounded-xl border border-encre/20 bg-white">
            <DocumentEditor
              id="idee-notes"
              label="Notes"
              labelledBy="idee-notes-label"
              initial={idea?.notes_source_html ?? ""}
              upload={(f) => sendFile(f, { hubId: null })}
              onChange={(html) => {
                notes.current = html;
              }}
            />
          </div>
        ) : (
          <>
            <div
              role="group"
              aria-labelledby="idee-notes-label"
              className="break-words rounded-xl border border-encre/10 bg-fond-vide/60 px-3 py-2 text-[15px] text-encre"
              dangerouslySetInnerHTML={{ __html: sanitize(idea?.notes ?? "", true) }}
            />
            <p className={helpClass}>Ces notes portent un élément que cet écran ne sait pas garder (une vidéo ou un cadre intégré) : elles restent telles quelles.</p>
          </>
        )}
      </div>

      <div className="flex flex-wrap items-center gap-3 border-t border-encre/10 pt-4">
        <button type="submit" aria-disabled={save.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {save.isPending ? "Enregistrement…" : "Enregistrer"}
        </button>
        <Link to="/academy/ideas" className={`inline-flex min-h-11 items-center text-[15px] text-encre-douce underline ${focus}`}>
          Annuler
        </Link>
        <p role="status" className="sr-only">
          {save.isPending ? "Enregistrement de l'idée…" : ""}
        </p>
      </div>
    </form>
  );
}
