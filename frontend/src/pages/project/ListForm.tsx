import { useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { useLibraryGroups } from "../../api/library";
import { useProjectTasks, type TaskList } from "../../api/projectTodoset";
import { useUpdateTodolist } from "../../api/projectTodolist";
import { useCreateHubList, useUpdateHubList, type ListFields } from "../../api/hubTodolists";
import { Button } from "../../ui/Button";
import { CLASSES_FIELD, SegmentedControl, TextField } from "../../ui/Fields";
import { SearchableList } from "../../ui/SearchableList";
import { COLLECTIVE } from "./taskBucket";

// The form of a list of the hub's « Tâches » section (Michael, 2027-01-01). Creating
// asks which kind: « En continu » (a name) or « Mini-projet » (an objective in one
// sentence, someone responsible, an end). Editing keeps the kind it is given. Both
// say who sees the list: the whole team, or some groups.

const label = "text-libelle font-black text-encre";

const REFUSALS: Record<string, string> = {
  title_required: "Donne un nom à la liste.",
  invalid_date: "Cette date n'existe pas.",
  unknown_person: "Cette personne n'est plus membre active du collectif.",
  unknown_group: "Un des groupes n'existe plus. Recharge la page.",
  would_lock_you_out: "Coche au moins un groupe dont tu fais partie : sinon tu perdrais toi-même l'accès à cette liste.",
};

export type ListFormMode = "create" | "mini" | "access";

export function ListForm({
  mode,
  mini: startsMini = false,
  list,
  hubId,
  onDone,
  onCancel,
}: {
  // create: a new list; mini: everything of a mini-project (or turning a list into one); access: only who sees a list.
  mode: ListFormMode;
  mini?: boolean;
  list?: TaskList;
  hubId: number;
  onDone: (id: number, title: string) => void;
  onCancel: () => void;
}) {
  const id = useId();
  const [kind, setKind] = useState<"ongoing" | "mini">(mode === "mini" || startsMini ? "mini" : "ongoing");
  const mini = kind === "mini" && mode !== "access";
  const [title, setTitle] = useState(list?.title ?? "");
  const [objective, setObjective] = useState(list?.objective ?? "");
  const [responsible, setResponsible] = useState(list?.responsible ? String(list.responsible.id) : "");
  const [endsOn, setEndsOn] = useState(list?.ends_on ?? "");
  const [groups, setGroups] = useState<number[] | null>(list?.access_groups?.length ? list.access_groups.map((g) => g.id) : null);
  const [error, setError] = useState<{ field: string; text: string; n: number } | null>(null);
  const form = useRef<HTMLFormElement>(null);

  const create = useCreateHubList(hubId);
  const update = useUpdateHubList(hubId, list?.id ?? 0);
  const rename = useUpdateTodolist(COLLECTIVE, list?.id ?? 0);
  const sending = create.isPending || update.isPending || rename.isPending;
  // Everyone who can be given the list: the section knows them, even for a list already kept to some groups.
  const people = useProjectTasks(COLLECTIVE).data?.todoset?.people ?? [];
  const options = [{ value: "", label: "Personne pour l'instant" }, ...people.map((p) => ({ value: String(p.id), label: p.name }))];
  if (list?.responsible && !people.some((p) => p.id === list.responsible!.id)) options.push({ value: String(list.responsible.id), label: list.responsible.name });

  const refuse = (field: string, text: string) => {
    setError((e) => ({ field, text, n: (e?.n ?? 0) + 1 }));
    window.setTimeout(() => form.current?.querySelector<HTMLElement>(`[id="${id}-${field}"]`)?.focus());
  };
  const errorOf = (field: string) => (error?.field === field ? error.text : undefined);

  const send = async (e: FormEvent) => {
    e.preventDefault();
    if (sending) return;
    const name = title.trim();
    if (mode !== "access" && !name) return refuse("title", mini ? "Donne un nom au mini-projet." : "Donne un nom à la liste.");
    if (groups?.length === 0) return refuse("group_ids", "Coche au moins un groupe.");
    setError(null);
    const fields: ListFields = {
      group_ids: groups ?? [],
      ...(mini ? { mini_project: true, objective: objective.trim() || null, responsible_id: responsible ? Number(responsible) : null, ends_on: endsOn || null } : {}),
    };
    try {
      if (mode === "create") {
        const page = await create.mutateAsync({ title: name, ...fields });
        return onDone(page.list.id, name);
      }
      if (mode === "mini" && name !== list!.title) await rename.mutateAsync({ hubId, title: name });
      await update.mutateAsync(fields);
      onDone(list!.id, name);
    } catch (err) {
      const refused = err instanceof ApiError ? err : null;
      const field = { title_required: "title", invalid_date: "ends_on", unknown_person: "responsible", unknown_group: "group_ids", would_lock_you_out: "group_ids" }[refused?.code ?? ""];
      refuse(field ?? "form", REFUSALS[refused?.code ?? ""] ?? (mode === "create" ? "La liste n'a pas pu être créée. Réessaie." : "Rien n'a pu être enregistré. Réessaie."));
    }
  };

  const heading = mode === "create" ? "Nouvelle liste" : mode === "access" ? `Qui voit « ${list!.title} » ?` : list!.mini_project ? "Modifier le mini-projet" : "Transformer en mini-projet";
  const action = mode === "create" ? (mini ? "Créer le mini-projet" : "Créer la liste") : mode === "mini" && !list!.mini_project ? "Transformer" : "Enregistrer";

  return (
    <form
      ref={form}
      noValidate
      onSubmit={(e) => void send(e)}
      onKeyDown={(e) => {
        if (e.key === "Escape" && !e.defaultPrevented) {
          e.preventDefault();
          e.stopPropagation();
          onCancel();
        }
      }}
      aria-labelledby={`${id}-heading`}
      className="mx-auto flex w-full max-w-[640px] flex-col gap-5"
    >
      <h2 id={`${id}-heading`} className="m-0 text-2xl font-black leading-tight text-encre [overflow-wrap:anywhere]">
        {heading}
      </h2>

      {mode === "create" && (
        <div className="flex flex-col gap-2">
          <SegmentedControl
            label="Sorte de liste"
            choice={[
              { value: "ongoing", label: "En continu" },
              { value: "mini", label: "Mini-projet" },
            ]}
            value={kind}
            onChange={setKind}
          />
          <p className="m-0 text-secondaire text-texte-discret">
            {mini ? "Un objectif, une personne responsable, une fin : par exemple un événement ou un chantier." : "Le travail courant, sans date de fin."}
          </p>
        </div>
      )}

      {mode !== "access" && (
        <TextField
          id={`${id}-title`}
          label={mini ? "Nom du mini-projet" : "Nom de la liste"}
          value={title}
          autoFocus
          autoComplete="off"
          maxLength={500}
          error={errorOf("title")}
          onChange={(e) => setTitle(e.target.value)}
        />
      )}

      {mini && (
        <>
          <TextField
            id={`${id}-objective`}
            label="Objectif, en une phrase"
            value={objective}
            autoComplete="off"
            maxLength={200}
            placeholder="À quoi verra-t-on que c'est réussi ?"
            onChange={(e) => setObjective(e.target.value)}
          />
          <div className="grid grid-cols-1 gap-5 sm:grid-cols-[minmax(0,1fr)_200px]">
            <div>
              <SearchableList
                compact
                label="Personne responsable"
                visibleLabel={label}
                options={options}
                value={responsible}
                onChoose={setResponsible}
                inputId={`${id}-responsible`}
                invalid={!!errorOf("responsible")}
                describedBy={errorOf("responsible") ? `${id}-responsible-error` : undefined}
              />
              {errorOf("responsible") && <Refusal id={`${id}-responsible-error`}>{errorOf("responsible")}</Refusal>}
            </div>
            <div className="flex flex-col gap-1.5">
              <label htmlFor={`${id}-ends_on`} className={label}>
                Date de fin
              </label>
              <input
                id={`${id}-ends_on`}
                type="date"
                value={endsOn}
                onChange={(e) => setEndsOn(e.target.value)}
                aria-invalid={errorOf("ends_on") ? true : undefined}
                aria-describedby={errorOf("ends_on") ? `${id}-ends_on-error` : undefined}
                className={CLASSES_FIELD}
              />
              {errorOf("ends_on") && <Refusal id={`${id}-ends_on-error`}>{errorOf("ends_on")}</Refusal>}
            </div>
          </div>
        </>
      )}

      <Access id={id} groups={groups} setGroups={(g) => (setGroups(g), setError(null))} error={errorOf("group_ids")} closing={mode !== "create" && !list?.access_groups?.length} withLegend={mode !== "access"} />

      {errorOf("form") && (
        <p key={error!.n} role="alert" className="m-0 text-secondaire font-bold text-alerte">
          {errorOf("form")}
        </p>
      )}
      <div className="flex flex-wrap justify-end gap-2">
        <Button className="max-md:h-11" onClick={onCancel}>Annuler</Button>
        <Button type="submit" variant={mode === "create" ? "create" : "primary"} className="max-md:h-11" aria-disabled={sending || undefined}>
          {sending ? "Un instant…" : action}
        </Button>
      </div>
    </form>
  );
}

function Refusal({ id, children }: { id: string; children: ReactNode }) {
  return (
    <p id={id} role="alert" className="m-0 mt-1.5 text-secondaire font-bold text-alerte">
      {children}
    </p>
  );
}

// `groups` null: the whole team. `closing`: an open list being kept to some groups, which withdraws it from the others.
function Access({
  id,
  groups,
  setGroups,
  error,
  closing,
  withLegend,
}: {
  id: string;
  groups: number[] | null;
  setGroups: (g: number[] | null) => void;
  error?: string;
  closing: boolean;
  withLegend: boolean;
}) {
  const restricted = groups !== null;
  const query = useLibraryGroups();
  const all = query.data ?? [];
  const choice = (checked: boolean, pick: () => void, title: string, hint: string) => (
    <label className={`flex min-h-11 cursor-pointer items-start gap-3 rounded-champ border px-3.5 py-2.5 ${checked ? "border-prune bg-survol-liste" : "border-encre/15 bg-white"}`}>
      <input type="radio" name={`${id}-access`} checked={checked} onChange={pick} className="mt-1 size-4 flex-none accent-prune" />
      <span className="min-w-0 text-courant text-encre">
        <span className="font-bold">{title}</span>
        <span className="block text-secondaire text-texte-discret">{hint}</span>
      </span>
    </label>
  );
  return (
    <fieldset className="m-0 flex min-w-0 flex-col gap-2 border-0 p-0">
      <legend className={withLegend ? `mb-1.5 p-0 ${label}` : "sr-only"}>Accès</legend>
      <div className="grid gap-2 sm:grid-cols-2">
        {choice(!restricted, () => setGroups(null), "Toute l'équipe", "Tous les membres actifs du collectif.")}
        {choice(restricted, () => setGroups(groups ?? []), "Certains groupes", "Par exemple le CA. Les autres ne voient rien de la liste.")}
      </div>
      {restricted && (
        <div id={`${id}-group_ids`} tabIndex={-1} role="group" aria-label="Groupes" aria-describedby={error ? `${id}-group_ids-error` : undefined} className="rounded-champ bg-fond-vide p-2 focus:outline-none">
          {query.isPending ? (
            <p className="m-0 p-2 text-secondaire text-texte-discret">Chargement des groupes…</p>
          ) : query.isError ? (
            <p className="m-0 p-2 text-secondaire text-alerte">Les groupes n'ont pas pu être chargés.</p>
          ) : all.length === 0 ? (
            <p className="m-0 p-2 text-secondaire text-texte-discret">
              Le collectif n'a encore aucun groupe.{" "}
              <Link to="/hub/settings/groups" className="font-bold text-prune underline">
                Créer un groupe
              </Link>
            </p>
          ) : (
            <ul className="m-0 grid list-none gap-x-2 p-0 sm:grid-cols-2">
              {all.map((g) => (
                <li key={g.id}>
                  <label className="flex min-h-11 cursor-pointer items-center gap-2.5 rounded-ligne px-2 text-courant text-encre hover:bg-white">
                    <input type="checkbox" checked={groups.includes(g.id)} onChange={(e) => setGroups(e.target.checked ? [...groups, g.id] : groups.filter((x) => x !== g.id))} className="size-4 flex-none accent-prune" />
                    <span className="min-w-0">
                      <span className="font-bold">{g.name}</span>{" "}
                      <span className="text-secondaire text-texte-discret">
                        {g.members_count} personne{g.members_count > 1 ? "s" : ""}
                        {g.member ? ", dont toi" : ""}
                      </span>
                    </span>
                  </label>
                </li>
              ))}
            </ul>
          )}
          <p className="m-0 px-2 pb-1 pt-2 text-secondaire text-texte-discret">
            La personne qui a créé la liste et la personne responsable y gardent toujours accès.
            {closing && " Les personnes qui perdent l'accès ne seront plus assignées à ses tâches."}
          </p>
        </div>
      )}
      {error && <Refusal id={`${id}-group_ids-error`}>{error}</Refusal>}
    </fieldset>
  );
}
