import { useRef, useState } from "react";
import { ApiError } from "../../api/client";
import { MAX_SIZE, readableSize, sendFile } from "../../api/directUpload";
import { useAddListFiles, useRemoveListFile } from "../../api/hubTodolists";
import type { ListFile, ProjectTodolist } from "../../api/projectTodolist";
import { dayOf, listDate } from "../../lib/dates";
import { Icon } from "../../ui/Icon";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";

// The files of a list of the hub's « Tâches » section: what one needs at hand to do
// its tasks. A file opens with a click and leaves after a confirmation.

const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const MAX_FILES = 30;

const KINDS: [RegExp, string][] = [
  [/^image\//, "Image"],
  [/^video\//, "Vidéo"],
  [/^audio\//, "Audio"],
  [/pdf/, "PDF"],
  [/sheet|excel|csv/, "Tableur"],
  [/presentation|powerpoint/, "Présentation"],
  [/word|opendocument\.text|^text\//, "Document"],
  [/zip|compressed|tar/, "Archive"],
];
const kindOf = (type: string) => KINDS.find(([r]) => r.test(type))?.[1] ?? "Fichier";

export function ListFiles({ data, announce }: { data: ProjectTodolist; announce: (t: string) => void }) {
  const files = data.files ?? [];
  const hubId = data.project.hub_id;
  const writable = data.project.writable;
  const add = useAddListFiles(hubId, data.list.id);
  const remove = useRemoveListFile(hubId, data.list.id);
  const input = useRef<HTMLInputElement>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  const [sending, setSending] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [leaving, setLeaving] = useState<number | null>(null);

  const send = async (chosen: File[]) => {
    if (!chosen.length || sending) return;
    setError(null);
    if (files.length + chosen.length > MAX_FILES) return setError(`${MAX_FILES} fichiers au maximum par liste.`);
    const large = chosen.find((f) => f.size > MAX_SIZE);
    if (large) return setError(`« ${large.name} » dépasse ${readableSize(MAX_SIZE)}.`);
    try {
      const ids: string[] = [];
      for (const [i, f] of chosen.entries()) {
        setSending(chosen.length > 1 ? `Envoi de ${i + 1} sur ${chosen.length}…` : "Envoi…");
        ids.push(await sendFile(f, { hubId }));
      }
      await add.mutateAsync(ids);
      announce(chosen.length > 1 ? `${chosen.length} fichiers ajoutés.` : `« ${chosen[0]!.name} » ajouté.`);
    } catch (e) {
      setError(e instanceof ApiError && e.code === "too_many_files" ? `${MAX_FILES} fichiers au maximum par liste.` : "L'envoi n'a pas abouti. Réessaie.");
    } finally {
      setSending(null);
      if (input.current) input.current.value = "";
    }
  };

  const discard = (f: ListFile) => {
    if (remove.isPending) return;
    setError(null);
    remove.mutate(f.id, {
      onSuccess: () => {
        setLeaving(null);
        announce(`« ${f.name} » supprimé.`);
        trigger.current?.focus();
      },
      onError: () => setError("Le fichier n'a pas pu être supprimé. Réessaie."),
    });
  };

  return (
    <section aria-labelledby="t-fichiers" className="flex flex-col gap-2">
      <div className="flex min-h-11 items-center justify-between gap-3">
        <h2 id="t-fichiers" className="m-0 text-lg font-black leading-tight text-encre">
          Fichiers
        </h2>
        {writable && (
          <>
            <button
              ref={trigger}
              type="button"
              aria-disabled={sending ? true : undefined}
              onClick={() => !sending && input.current?.click()}
              className={`inline-flex min-h-11 items-center gap-2 rounded text-courant font-bold text-prune aria-disabled:opacity-70 ${focus}`}
            >
              {!sending && <Icon name="add" size={17} />}
              <span className={sending ? "" : "underline underline-offset-[3px]"}>{sending ?? "Ajouter"}</span>
              {!sending && <span className="sr-only"> un fichier</span>}
            </button>
            <input ref={input} type="file" multiple hidden aria-label="Choisir des fichiers" onChange={(e) => void send([...(e.target.files ?? [])])} />
          </>
        )}
      </div>
      {error && (
        <p role="alert" className="m-0 text-secondaire font-bold text-alerte">
          {error}
        </p>
      )}
      {files.length === 0 ? (
        <p className="m-0 text-secondaire text-texte-discret">Aucun fichier pour l'instant.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2.5 p-0">
          {files.map((f) => (
            <li key={f.id} className="group/fichier flex flex-wrap items-center">
              <a href={f.url} title={`${f.name} (${readableSize(f.size)})`} className={`flex min-h-11 min-w-0 flex-1 items-center gap-2.5 rounded-ligne text-encre no-underline ${focus}`}>
                <span aria-hidden="true" className="flex size-9 flex-none items-center justify-center rounded-[10px] bg-tuile-lavande text-encre">
                  <Icon name={f.type.startsWith("image/") ? "image" : "notes"} size={17} />
                </span>
                <span className="min-w-0">
                  <span className="block truncate text-courant font-bold leading-snug group-hover/fichier:underline">{f.name.replace(/\.[a-z0-9]{1,5}$/i, "")}</span>
                  <span className="block text-[13px] leading-snug text-texte-discret">
                    {kindOf(f.type)}, {listDate(dayOf(f.added_at))}
                  </span>
                </span>
              </a>
              {writable && leaving !== f.id && (
                <button
                  type="button"
                  aria-label={`Supprimer ${f.name}`}
                  title="Supprimer"
                  onClick={() => setLeaving(f.id)}
                  className={`inline-flex size-11 flex-none items-center justify-center rounded-full text-texte-discret hover:text-alerte sm:size-8 sm:opacity-0 sm:focus-visible:opacity-100 sm:group-hover/fichier:opacity-100 ${focus}`}
                >
                  <Icon name="trash" size={16} />
                </button>
              )}
              {leaving === f.id && (
                <div className="basis-full pt-2">
                  <ConfirmationOnline
                    text={`Supprimer « ${f.name} » pour de bon ?`}
                    label="Supprimer"
                    namedByQuestion
                    danger
                    sending={remove.isPending}
                    onConfirm={() => discard(f)}
                    onCancel={() => setLeaving(null)}
                  />
                </div>
              )}
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
