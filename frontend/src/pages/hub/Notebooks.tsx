import { useEffect, useRef, useState, type FormEvent } from "react";
import { ApiError } from "../../api/client";
import { sendFile, MAX_SIZE } from "../../api/directUpload";
import {
  useCreateNotebook,
  useDeleteNotebook,
  useNotebookReaders,
  useNotebooksSettings,
  usePublishNotebook,
  useUpdateNotebook,
  type MemberCandidate,
  type Notebook,
  type NotebookFields,
} from "../../api/hubSettingsScreens";
import { SearchableList } from "../../ui/SearchableList";
import { AppLink } from "../academy/AcademyLayout";
import { DocumentEditor, type EditorHandle } from "../messaging/RichEditor";
import { buttonClass, createButtonClass, SettingsFrame, cardClass, field as fieldClass, label as labelClass, subtleLink as subtleLinkClass, reason, useHubAdmin, useFocusAfter, useRefusal } from "./SettingsLayout";

type FocusAfter = ReturnType<typeof useFocusAfter>;

// The hub's carnets, after v1 `/hub_settings/carnets` (list, new, edit, show):
// members' proposals in the editorial circuit first (their gestures live in the
// My Semisto workshop, as in v1), then drafts and online carnets with who read
// them, then the declined proposals. A carnet is written through `Carnet#apply`
// (the API): title, description (rich text, as v1), the ORDERED authors and the
// PDF, sent first by direct upload. Creating offers « Mettre en ligne » or
// « Enregistrer le brouillon », as v1.

export function Notebooks() {
  const admin = useHubAdmin();
  const query = useNotebooksSettings(admin === true);
  const [announcement, setAnnouncement] = useState("");
  // A carnet that leaves a list (deleted, or put online from the declined
  // ones) unmounts: the page, which stays, moves the focus after the render.
  const focusAfter = useFocusAfter();

  return (
    <SettingsFrame title="Carnets" screen="notebooks" admin={admin} query={query}>
      {(d) => (
        <>
          <p role="status" className="m-0 font-bold text-encre empty:sr-only">
            {announcement}
          </p>
          <nav aria-label="Autour des carnets" className="flex flex-wrap gap-x-4">
            <AppLink url="/app/hub/settings/notebook-team" className={subtleLinkClass}>
              Équipe éditoriale
            </AppLink>
            <AppLink url="/app/hub/settings/notebook-requests" className={subtleLinkClass}>
              Sujets demandés{d.open_requests > 0 ? ` (${d.open_requests})` : ""}
            </AppLink>
          </nav>
          {d.proposals.length > 0 && (
            <section aria-labelledby="notebooks-proposals" className="flex flex-col gap-3">
              <h2 id="notebooks-proposals" className="m-0 text-lg font-bold text-encre">
                {d.proposals.length === 1 ? "1 proposition de membre en cours" : `${d.proposals.length} propositions de membres en cours`}
              </h2>
              <ul className="m-0 flex list-none flex-col gap-3 p-0">
                {d.proposals.map((p) => (
                  <ProposalCard key={p.id} notebook={p} />
                ))}
              </ul>
            </section>
          )}
          <section aria-labelledby="notebooks-list" className="flex flex-col gap-3">
            <h2 id="notebooks-list" tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
              Carnets du hub <span className="font-normal text-texte-discret">({d.notebooks.length})</span>
            </h2>
            {d.notebooks.length === 0 ? (
              <p className={`${cardClass} m-0 px-4 py-3 text-sm text-texte-discret`}>Aucun carnet pour l'instant. Dépose le premier avec « Nouveau carnet ».</p>
            ) : (
              <ul className="m-0 flex list-none flex-col gap-3 p-0">
                {d.notebooks.map((c, i) => (
                  <NotebookCard
                    key={c.id}
                    notebook={c}
                    candidates={d.candidates}
                    next={d.notebooks[i + 1] ?? d.notebooks[i - 1]}
                    announce={setAnnouncement}
                    focus={focusAfter}
                  />
                ))}
              </ul>
            )}
          </section>
          <NewNotebook candidates={d.candidates} announce={setAnnouncement} />
          {d.declined.length > 0 && <Declined notebooks={d.declined} announce={setAnnouncement} focus={focusAfter} />}
        </>
      )}
    </SettingsFrame>
  );
}

function PdfLink({ notebook }: { notebook: Notebook }) {
  if (!notebook.pdf) return null;
  return (
    <a href={notebook.pdf.download_url} className={`${subtleLinkClass} break-all`}>
      {notebook.pdf.filename}
      <span className="ml-1 whitespace-nowrap text-texte-discret no-underline">({notebook.pdf.size_label})</span>
    </a>
  );
}

function ProposalCard({ notebook }: { notebook: Notebook }) {
  return (
    <li aria-labelledby={`proposal-${notebook.id}-title`} className={`${cardClass} flex flex-col gap-2 px-4 py-3`}>
      <div className="flex flex-wrap items-baseline gap-x-3 gap-y-1">
        <h3 id={`proposal-${notebook.id}-title`} className="m-0 min-w-0 break-words text-base font-bold text-encre">
          {notebook.title}
        </h3>
        <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-sm font-bold text-encre">{notebook.stage_label}</span>
      </div>
      <p className="m-0 text-sm text-texte-discret">{notebook.proposed_label}</p>
      <PdfLink notebook={notebook} />
      {notebook.description_text && <p className="m-0 line-clamp-3 text-sm text-encre-douce">{notebook.description_text}</p>}
      <div>
        <a href={notebook.workshop_url} aria-label={`Ouvrir l'atelier pour ${notebook.title}`} className={`${buttonClass} border border-encre/10 text-prune hover:bg-survol-liste`}>
          Ouvrir l'atelier
        </a>
      </div>
    </li>
  );
}

function NotebookCard({
  notebook,
  candidates,
  next,
  announce,
  focus,
}: {
  notebook: Notebook;
  candidates: MemberCandidate[];
  next?: Notebook;
  announce: (t: string) => void;
  focus: FocusAfter;
}) {
  const publish = usePublishNotebook();
  const remove = useDeleteNotebook();
  const [mode, setMode] = useState<"read" | "edit" | "delete">("read");
  const [readersOpen, setReadersOpen] = useState(false);
  const prefix = `notebook-${notebook.id}`;
  const refusal = useRefusal(`${prefix}-error`);
  const focusAfter = useFocusAfter();
  const question = useRef<HTMLParagraphElement>(null);
  const busy = publish.isPending || remove.isPending;

  useEffect(() => {
    if (mode === "delete") question.current?.focus();
  }, [mode]);

  const togglePublished = () => {
    if (busy) return;
    refusal.set(null);
    announce("");
    const online = !notebook.published;
    publish.mutateAsync({ id: notebook.id, publish: online }).then(
      () => {
        announce(online ? "Carnet en ligne : les membres le trouvent dans My Semisto." : "Carnet retiré : les membres ne le voient plus.");
        // Read again (mutateAsync waits): the card may have moved, its button
        // changed; the card stays mounted, so its own effect finds the button.
        focusAfter(`${prefix}-publish`);
      },
      (x) => refusal.set(`Rien n'a changé : ${reason(x, "réessaie.")}`),
    );
  };

  const confirmDelete = () => {
    if (busy) return;
    refusal.set(null);
    announce("");
    remove.mutateAsync(notebook.id).then(
      () => {
        announce(`Carnet « ${notebook.title} » supprimé.`);
        focus(() => (next && document.getElementById(`notebook-${next.id}-title`)) ?? document.getElementById("notebooks-list"));
      },
      (x) => {
        setMode("read");
        refusal.set(`Pas supprimé : ${reason(x, "réessaie.")}`);
      },
    );
  };

  return (
    <li aria-labelledby={`${prefix}-title`} className={`${cardClass} flex flex-col gap-2 px-4 py-3`}>
      <div className="flex flex-wrap items-baseline gap-x-3 gap-y-1">
        <h3 id={`${prefix}-title`} tabIndex={-1} className="m-0 min-w-0 break-words text-base font-bold text-encre focus:outline-none">
          {notebook.title}
        </h3>
        <span className={`rounded-full px-2 py-0.5 text-sm font-bold ${notebook.published ? "bg-tuile-pousse text-ton-succes" : "bg-encre/7 text-encre-douce"}`}>
          {notebook.state_label}
        </span>
      </div>
      <p className="m-0 text-sm text-texte-discret">{notebook.authors_label}</p>
      <PdfLink notebook={notebook} />
      {mode !== "edit" && notebook.description_text && <p className="m-0 line-clamp-2 text-sm text-encre-douce">{notebook.description_text}</p>}
      {notebook.published && notebook.stats_label && (
        <div className="flex flex-col gap-1">
          <p className="m-0 text-sm text-texte-discret">{notebook.stats_label}</p>
          {notebook.stats_label !== "Pas encore lu." && (
            <div>
              <button
                type="button"
                aria-expanded={readersOpen}
                aria-controls={`${prefix}-readers`}
                onClick={() => setReadersOpen((o) => !o)}
                className={`${buttonClass} px-3 text-prune hover:bg-survol-liste`}
              >
                {readersOpen ? "Masquer les lecteurs" : "Voir les lecteurs"}
              </button>
              <div id={`${prefix}-readers`}>{readersOpen && <Readers id={notebook.id} title={notebook.title} />}</div>
            </div>
          )}
        </div>
      )}
      {mode === "edit" ? (
        <EditNotebook
          notebook={notebook}
          candidates={candidates}
          done={(saved) => {
            setMode("read");
            if (saved) announce("Carnet enregistré.");
            focusAfter(`${prefix}-edit`);
          }}
        />
      ) : mode === "delete" ? (
        <div className="flex flex-wrap items-center gap-3 rounded-xl bg-fond-vide p-3">
          <p ref={question} tabIndex={-1} className="m-0 basis-full text-sm font-bold text-encre focus:outline-none">
            Supprimer le carnet « {notebook.title} », son PDF et ses statistiques de lecture ? Les membres ne pourront plus le lire.
          </p>
          <button type="button" onClick={confirmDelete} aria-disabled={busy || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
            {remove.isPending ? "Suppression…" : "Supprimer le carnet"}
          </button>
          <button
            type="button"
            onClick={() => {
              setMode("read");
              focusAfter(`${prefix}-delete`);
            }}
            className={subtleLinkClass}
          >
            Annuler
          </button>
        </div>
      ) : (
        <div className="flex flex-wrap items-center gap-2">
          <button
            id={`${prefix}-publish`}
            type="button"
            onClick={togglePublished}
            aria-disabled={busy || undefined}
            aria-label={`${notebook.published ? "Retirer" : "Mettre en ligne"} ${notebook.title}`}
            className={`${buttonClass} ${notebook.published ? "px-3 text-encre-douce hover:bg-survol-liste" : "bg-encre text-white"} aria-disabled:opacity-60`}
          >
            {publish.isPending ? "Envoi…" : notebook.published ? "Retirer" : "Mettre en ligne"}
          </button>
          <button
            id={`${prefix}-edit`}
            type="button"
            onClick={() => {
              refusal.set(null);
              setMode("edit");
            }}
            aria-label={`Modifier ${notebook.title}`}
            className={`${buttonClass} px-3 text-prune hover:bg-survol-liste`}
          >
            Modifier
          </button>
          <button
            id={`${prefix}-delete`}
            type="button"
            onClick={() => {
              refusal.set(null);
              setMode("delete");
            }}
            aria-label={`Supprimer ${notebook.title}`}
            className={`${buttonClass} px-3 text-encre-douce hover:bg-survol-liste`}
          >
            Supprimer
          </button>
        </div>
      )}
      {mode !== "edit" && refusal.message}
    </li>
  );
}

const dateTime = new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit" });

function Readers({ id, title }: { id: number; title: string }) {
  const readers = useNotebookReaders(id, true);
  if (readers.isPending) return <p className="m-0 text-sm text-texte-discret">Chargement des lecteurs…</p>;
  if (readers.isError) return <p className="m-0 text-sm font-bold text-encre">Les lecteurs n'ont pas pu être lus : réessaie.</p>;
  if (readers.data.length === 0) return <p className="m-0 text-sm text-texte-discret">Personne n'a encore ouvert ce carnet.</p>;
  return (
    // A list rather than a table: at 320 px the three columns of v1 would
    // scroll sideways; each reader reads as one line instead.
    <ul aria-label={`Lecteurs de « ${title} »`} className="m-0 flex list-none flex-col divide-y divide-encre/7 p-0 text-sm">
      {readers.data.map((r) => (
        <li key={r.member_id} className="flex flex-wrap gap-x-2 py-2 text-encre-douce">
          <span className="break-words font-bold text-encre">{r.name}</span>
          <span>
            {r.opens} {r.opens > 1 ? "ouvertures" : "ouverture"} · dernière le {dateTime.format(new Date(r.last_read_at))}
          </span>
        </li>
      ))}
    </ul>
  );
}

function EditNotebook({ notebook, candidates, done }: { notebook: Notebook; candidates: MemberCandidate[]; done: (saved: boolean) => void }) {
  const update = useUpdateNotebook();
  return (
    <NotebookForm
      prefix={`notebook-${notebook.id}-form`}
      start={notebook}
      candidates={candidates}
      pending={update.isPending}
      submit={(fields) => update.mutateAsync({ id: notebook.id, ...fields }).then(() => done(true))}
      cancel={() => done(false)}
    />
  );
}

function NewNotebook({ candidates, announce }: { candidates: MemberCandidate[]; announce: (t: string) => void }) {
  const create = useCreateNotebook();
  const [open, setOpen] = useState(false);
  // The section stays mounted: its effect focuses the new carnet once shown.
  const focusAfter = useFocusAfter();

  return (
    <section aria-labelledby="notebook-new-heading" className="flex flex-col gap-3">
      <h2 id="notebook-new-heading" className="m-0 text-lg font-bold text-encre">
        Nouveau carnet
      </h2>
      {open ? (
        <div className={`${cardClass} px-4 py-3`}>
          <NotebookForm
            prefix="notebook-new"
            candidates={candidates}
            pending={create.isPending}
            submit={(fields) =>
              create.mutateAsync(fields).then((r) => {
                setOpen(false);
                announce(fields.published ? "Carnet en ligne : les membres le trouvent dans My Semisto." : "Carnet enregistré en brouillon. Les membres ne le voient pas encore.");
                focusAfter(`notebook-${r.notebook.id}-title`);
              })
            }
            cancel={() => {
              setOpen(false);
              focusAfter("notebook-new-open");
            }}
          />
        </div>
      ) : (
        <div>
          <button id="notebook-new-open" type="button" onClick={() => setOpen(true)} className={createButtonClass}>
            + Nouveau carnet
          </button>
        </div>
      )}
    </section>
  );
}

// The ordered authors: the chosen members in the order they sign, each movable
// and removable, and a searchable list to add one.
function AuthorPicker({
  prefix,
  candidates,
  ids,
  onChange,
}: {
  prefix: string;
  candidates: MemberCandidate[];
  ids: number[];
  onChange: (ids: number[]) => void;
}) {
  const focusAfter = useFocusAfter();
  // Each change to the list is said: the list moves under a screen reader too.
  const [said, setSaid] = useState("");
  const byId = new Map(candidates.map((c) => [c.id, c]));
  const chosen = ids.filter((id) => byId.has(id));
  const rank = (n: number) => (n === 1 ? "1er auteur" : `${n}e auteur`);
  const options = [{ value: "", label: "Ajouter un membre…" }, ...candidates.filter((c) => !ids.includes(c.id)).map((c) => ({ value: String(c.id), label: `${c.name} (${c.email})` }))];
  const move = (i: number, by: -1 | 1) => {
    const next = [...chosen];
    [next[i], next[i + by]] = [next[i + by]!, next[i]!];
    onChange(next);
    const lands = i + by;
    setSaid(`${byId.get(next[lands]!)!.name} passe ${rank(lands + 1)}.`);
    const edge = lands === 0 || lands === next.length - 1;
    focusAfter(`${prefix}-author-${next[lands]}-${edge ? (by === -1 ? "down" : "up") : by === -1 ? "up" : "down"}`);
  };
  return (
    <fieldset className="m-0 flex min-w-0 flex-col gap-2 border-0 p-0" aria-describedby={`${prefix}-authors-hint`}>
      <legend className={`${labelClass} mb-1 p-0`}>Auteurs</legend>
      <p id={`${prefix}-authors-hint`} className="m-0 text-sm text-texte-discret">
        Des membres de Semisto, dans l'ordre où ils signent.
      </p>
      {chosen.length === 0 ? (
        <p className="m-0 text-sm text-encre-douce">Aucun auteur</p>
      ) : (
        <ol className="m-0 flex list-none flex-col gap-1 p-0">
          {chosen.map((id, i) => {
            const c = byId.get(id)!;
            return (
              <li key={id} className="flex flex-wrap items-center gap-x-2 rounded-xl bg-fond-vide px-3 py-1">
                <span className="min-w-0 flex-1 break-words text-encre">
                  {i + 1}. {c.name}
                </span>
                <span className="flex">
                  <button
                    id={`${prefix}-author-${id}-up`}
                    type="button"
                    onClick={() => i > 0 && move(i, -1)}
                    aria-disabled={i === 0 || undefined}
                    aria-label={`Monter ${c.name}`}
                    className={`${buttonClass} min-w-11 px-2 text-encre-douce hover:bg-survol-liste aria-disabled:opacity-40`}
                  >
                    ↑
                  </button>
                  <button
                    id={`${prefix}-author-${id}-down`}
                    type="button"
                    onClick={() => i < chosen.length - 1 && move(i, 1)}
                    aria-disabled={i === chosen.length - 1 || undefined}
                    aria-label={`Descendre ${c.name}`}
                    className={`${buttonClass} min-w-11 px-2 text-encre-douce hover:bg-survol-liste aria-disabled:opacity-40`}
                  >
                    ↓
                  </button>
                  <button
                    type="button"
                    onClick={() => {
                      const rest = chosen.filter((x) => x !== id);
                      onChange(rest);
                      setSaid(`${c.name} retiré·e des auteurs.`);
                      const neighbour = rest[i] ?? rest[i - 1];
                      focusAfter(neighbour ? `${prefix}-author-${neighbour}-remove` : `${prefix}-authors-add`);
                    }}
                    id={`${prefix}-author-${id}-remove`}
                    aria-label={`Retirer ${c.name} des auteurs`}
                    className={`${buttonClass} px-3 text-encre-douce hover:bg-survol-liste`}
                  >
                    Retirer
                  </button>
                </span>
              </li>
            );
          })}
        </ol>
      )}
      <div className="sm:w-96">
        <SearchableList
          label="Ajouter un auteur"
          inputId={`${prefix}-authors-add`}
          options={options}
          value=""
          onChoose={(v) => {
            const added = v ? byId.get(Number(v)) : undefined;
            if (!added) return;
            onChange([...chosen, added.id]);
            setSaid(`${added.name} ajouté·e, ${rank(chosen.length + 1)}.`);
          }}
        />
      </div>
      <p role="status" className="sr-only">
        {said}
      </p>
    </fieldset>
  );
}

// The server names the refused field (`field`, or `fields` from the model's
// errors): the refusal goes on that input, which takes the focus.
const FIELD_IDS: Record<string, string> = { title: "title", pdf: "pdf" };
function faultyField(x: unknown, id: (name: string) => string): string | null {
  if (!(x instanceof ApiError)) return null;
  const error = (x.details as { error?: { field?: string; fields?: string[] } } | undefined)?.error;
  const name = [error?.field, ...(error?.fields ?? [])].find((f) => f && FIELD_IDS[f]);
  return name ? id(FIELD_IDS[name]!) : null;
}

function NotebookForm({
  prefix,
  start,
  candidates,
  pending,
  submit,
  cancel,
}: {
  prefix: string;
  start?: Notebook;
  candidates: MemberCandidate[];
  pending: boolean;
  submit: (fields: NotebookFields) => Promise<unknown>;
  cancel: () => void;
}) {
  const refusal = useRefusal(`${prefix}-error`);
  const [title, setTitle] = useState(start?.title ?? "");
  const [authors, setAuthors] = useState<number[]>(start?.author_ids ?? []);
  const [file, setFile] = useState<File | null>(null);
  const [progress, setProgress] = useState<number | null>(null);
  const editor = useRef<EditorHandle>(null);
  const busy = pending || progress !== null;
  const id = (name: string) => `${prefix}-${name}`;

  useEffect(() => {
    document.getElementById(id("title"))?.focus();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const send = async (published?: boolean) => {
    if (busy) return;
    const t = title.trim();
    if (!t) return refusal.set("Titre : à remplir.", id("title"));
    if (!start && !file) return refusal.set("Fichier PDF : à choisir.", id("pdf"));
    if (file && file.type !== "application/pdf") return refusal.set("Fichier PDF : ce fichier n'est pas un PDF.", id("pdf"));
    if (file && file.size > MAX_SIZE) return refusal.set("Fichier PDF : 100 Mo maximum.", id("pdf"));
    refusal.set(null);
    try {
      let pdf: string | undefined;
      if (file) {
        setProgress(0);
        pdf = await sendFile(file, { hubId: null, progress: (f) => setProgress(Math.round(f * 100)) });
        setProgress(null);
      }
      await submit({ title: t, description: editor.current?.html() ?? start?.description ?? "", author_ids: authors, ...(pdf ? { pdf } : {}), ...(published === undefined ? {} : { published }) });
    } catch (x) {
      setProgress(null);
      const upload = x instanceof ApiError && ["upload_failed", "too_large", "invalid_signed_id", "upload_incomplete"].includes(x.code);
      refusal.set(upload ? "Le PDF n'a pas pu être envoyé : réessaie." : `Pas enregistré : ${reason(x, "réessaie.")}`, upload ? id("pdf") : faultyField(x, id));
    }
  };

  const onSubmit = (e: FormEvent) => {
    e.preventDefault();
    void send(start ? undefined : false);
  };

  return (
    <form onSubmit={onSubmit} noValidate aria-label={start ? `Modifier ${start.title}` : "Nouveau carnet"} className="flex flex-col gap-4">
      <div className="flex flex-col gap-1">
        <label htmlFor={id("title")} className={labelClass}>
          Titre
        </label>
        <input
          id={id("title")}
          value={title}
          maxLength={200}
          aria-required="true"
          placeholder="Ex. La greffe des fruitiers, pas à pas"
          onChange={(e) => {
            setTitle(e.target.value);
            if (refusal.faulty(id("title"))) refusal.set(null);
          }}
          {...refusal.mark(id("title"))}
          className={fieldClass}
        />
      </div>
      <div className="flex flex-col gap-1">
        <span id={id("description-label")} className={labelClass}>
          Descriptif
        </span>
        <span id={id("description-hint")} className="text-sm text-texte-discret">
          Ce que le carnet raconte, en quelques lignes. Les membres le lisent avant d'ouvrir le carnet.
        </span>
        <DocumentEditor ref={editor} id={id("description")} label="Descriptif" labelledBy={id("description-label")} describedBy={id("description-hint")} initial={start?.description ?? ""} />
      </div>
      <AuthorPicker prefix={prefix} candidates={candidates} ids={authors} onChange={setAuthors} />
      <div className="flex flex-col gap-1">
        <label htmlFor={id("pdf")} className={labelClass}>
          Fichier PDF
        </label>
        {start?.pdf && (
          <p className="m-0 text-sm text-encre-douce">
            Actuel : <PdfLink notebook={start} />
          </p>
        )}
        <input
          id={id("pdf")}
          type="file"
          accept="application/pdf"
          onChange={(e) => {
            setFile(e.target.files?.[0] ?? null);
            if (refusal.faulty(id("pdf"))) refusal.set(null);
          }}
          {...refusal.mark(id("pdf"))}
          aria-describedby={refusal.faulty(id("pdf")) ? `${prefix}-error` : id("pdf-hint")}
          className={`block min-h-11 w-full text-sm text-encre-douce file:mr-3 file:min-h-11 file:rounded-full file:border-0 file:bg-tuile-lavande file:px-4 file:font-bold file:text-encre focus-visible:outline-2 focus-visible:outline-prune`}
        />
        <span id={id("pdf-hint")} className="text-sm text-texte-discret">
          {start ? "Choisis un fichier seulement pour remplacer le PDF actuel (100 Mo maximum)." : "100 Mo maximum."}
        </span>
        {progress !== null && (
          <p role="status" className="m-0 text-sm font-bold text-encre">
            Envoi du PDF… {progress} %
          </p>
        )}
      </div>
      <div className="flex flex-wrap items-center gap-3">
        {start ? (
          <button type="submit" aria-disabled={busy || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
            {busy ? "Envoi…" : "Enregistrer"}
          </button>
        ) : (
          <>
            <button type="button" onClick={() => void send(true)} aria-disabled={busy || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
              {busy ? "Envoi…" : "Mettre en ligne"}
            </button>
            <button type="submit" aria-disabled={busy || undefined} className={`${buttonClass} px-3 text-prune hover:bg-survol-liste aria-disabled:opacity-60`}>
              Enregistrer le brouillon
            </button>
          </>
        )}
        <button type="button" onClick={cancel} className={subtleLinkClass}>
          Annuler
        </button>
      </div>
      {refusal.message}
    </form>
  );
}

function Declined({ notebooks, announce, focus }: { notebooks: Notebook[]; announce: (t: string) => void; focus: FocusAfter }) {
  const [open, setOpen] = useState(false);
  return (
    <section aria-labelledby="notebooks-declined" className="flex flex-col gap-3">
      <h2 id="notebooks-declined" className="m-0 text-lg font-bold text-encre">
        <button
          type="button"
          aria-expanded={open}
          aria-controls="notebooks-declined-list"
          onClick={() => setOpen((o) => !o)}
          className={`${buttonClass} px-0 text-left text-lg text-encre hover:underline`}
        >
          {notebooks.length === 1 ? "1 proposition non retenue" : `${notebooks.length} propositions non retenues`}
        </button>
      </h2>
      <ul id="notebooks-declined-list" hidden={!open} className="m-0 flex list-none flex-col gap-2 p-0">
        {notebooks.map((n) => (
          <DeclinedItem key={n.id} notebook={n} announce={announce} focus={focus} />
        ))}
      </ul>
    </section>
  );
}

function DeclinedItem({ notebook, announce, focus }: { notebook: Notebook; announce: (t: string) => void; focus: FocusAfter }) {
  const publish = usePublishNotebook();
  const remove = useDeleteNotebook();
  const [confirming, setConfirming] = useState(false);
  const prefix = `declined-${notebook.id}`;
  const refusal = useRefusal(`${prefix}-error`);
  const focusAfter = useFocusAfter();
  const question = useRef<HTMLParagraphElement>(null);
  const busy = publish.isPending || remove.isPending;
  useEffect(() => {
    if (confirming) question.current?.focus();
  }, [confirming]);

  const putOnline = () => {
    if (busy) return;
    refusal.set(null);
    announce("");
    publish.mutateAsync({ id: notebook.id, publish: true }).then(
      () => {
        announce("Carnet en ligne : les membres le trouvent dans My Semisto.");
        focus(`notebook-${notebook.id}-title`);
      },
      (x) => refusal.set(`Pas mis en ligne : ${reason(x, "réessaie.")}`),
    );
  };
  const confirmDelete = () => {
    if (busy) return;
    refusal.set(null);
    announce("");
    remove.mutateAsync(notebook.id).then(
      () => {
        announce(`Carnet « ${notebook.title} » supprimé.`);
        focus(() => document.getElementById("notebooks-declined")?.querySelector("button") ?? document.getElementById("notebooks-list"));
      },
      (x) => {
        setConfirming(false);
        refusal.set(`Pas supprimé : ${reason(x, "réessaie.")}`);
      },
    );
  };

  return (
    <li aria-labelledby={`${prefix}-title`} className="flex flex-col gap-1 rounded-xl px-4 py-2 text-sm text-encre-douce">
      <h3 id={`${prefix}-title`} className="m-0 break-words text-[15px] font-bold text-encre">
        {notebook.title}
      </h3>
      <p className="m-0">{notebook.proposed_label}</p>
      {notebook.decline_note && <p className="m-0 italic">« {notebook.decline_note} »</p>}
      {confirming ? (
        <div className="flex flex-wrap items-center gap-3 rounded-xl bg-fond-vide p-3">
          <p ref={question} tabIndex={-1} className="m-0 basis-full font-bold text-encre focus:outline-none">
            Supprimer le carnet « {notebook.title} », son PDF et ses statistiques de lecture ? Les membres ne pourront plus le lire.
          </p>
          <button type="button" onClick={confirmDelete} aria-disabled={busy || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
            {remove.isPending ? "Suppression…" : "Supprimer le carnet"}
          </button>
          <button
            type="button"
            onClick={() => {
              setConfirming(false);
              focusAfter(`${prefix}-delete`);
            }}
            className={subtleLinkClass}
          >
            Annuler
          </button>
        </div>
      ) : (
        <div className="flex flex-wrap items-center gap-2">
          <button type="button" onClick={putOnline} aria-disabled={busy || undefined} aria-label={`Mettre en ligne ${notebook.title}`} className={`${buttonClass} px-3 text-prune hover:bg-survol-liste aria-disabled:opacity-60`}>
            {publish.isPending ? "Envoi…" : "Mettre en ligne"}
          </button>
          <button
            id={`${prefix}-delete`}
            type="button"
            onClick={() => setConfirming(true)}
            aria-label={`Supprimer ${notebook.title}`}
            className={`${buttonClass} px-3 text-encre-douce hover:bg-survol-liste`}
          >
            Supprimer
          </button>
        </div>
      )}
      {refusal.message}
    </li>
  );
}
