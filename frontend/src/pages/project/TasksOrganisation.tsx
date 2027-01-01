import { useEffect, useId, useRef, useState, type FormEvent, type RefObject } from "react";
import { useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import { useAddGroup, useArchiveGroup, useMoveTool, useRenameGroup } from "../../api/projectTodoset";
import { Icon } from "../../ui/Icon";
import { SearchableList } from "../../ui/SearchableList";
import { useFocusAfter } from "./cards";

// Organiser l'outil Tâches d'un projet : déplacer toutes ses listes vers un autre
// projet (v1 `todosets#move`, ISC-889), ajouter et renommer un groupe dans une
// liste (v1 `todo_groups`, #649), monter ou descendre une liste ou un groupe
// (v1 `reorder` par glisser-déposer, #738) : ici par deux boutons, au clavier.

const focusable = "focus-visible:outline-2 focus-visible:outline-prune";
const buttonClass = `inline-flex min-h-11 items-center justify-center rounded-full px-3 text-[15px] font-bold ${focusable}`;
const subtleClass = `${buttonClass} border border-encre/14 bg-white text-encre-douce hover:text-encre`;
const refusalOf = (e: unknown, defaultValue: string) => (e instanceof ApiError && e.code === "read_only_project" ? "Tu lis ce projet sans pouvoir y écrire." : defaultValue);

type Destination = { id: number; name: string; hq: boolean };

// « Déplacer… » du ••• de la page v1 : l'outil entier change de projet, avec ses
// listes ET ses tâches libres. Ce que le geste emmène est dit avant d'être commis.
export function MoveLists({
  todosetId,
  hubId,
  projectId,
  nbLists,
  destinations,
  announce,
}: {
  todosetId: number;
  hubId: number;
  projectId: string;
  nbLists: number;
  destinations: Destination[];
  announce: (message: string) => void;
}) {
  const move = useMoveTool(projectId);
  const navigate = useNavigate();
  const id = useId();
  const [open, setOpen] = useState(false);
  const [choice, setChoice] = useState("");
  const [missing, setMissing] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  const title = useRef<HTMLHeadingElement>(null);
  const field = `${id}-projet`;

  useEffect(() => {
    if (open) title.current?.focus();
  }, [open]);

  if (destinations.length === 0) return null;

  const close = () => {
    setOpen(false);
    setChoice("");
    setMissing(false);
    setError(null);
    window.setTimeout(() => trigger.current?.focus());
  };

  const validate = (e: FormEvent) => {
    e.preventDefault();
    if (move.isPending) return;
    const d = destinations.find((x) => String(x.id) === choice);
    if (!d) {
      setMissing(true);
      window.setTimeout(() => document.getElementById(field)?.focus());
      return;
    }
    setError(null);
    move.mutate(
      { todosetId, target: d.id, hubId },
      {
        onSuccess: () => navigate(`/projects/${d.id}/tasks`, { state: { announcement: `Listes déplacées dans le projet ${d.name}.` } }),
        onError: (err) => {
          setError(refusalOf(err, "Les listes n'ont pas pu être déplacées. Rien n'a été changé."));
          announce("Le déplacement n'a pas pu être fait.");
        },
      },
    );
  };

  return (
    <div className="flex flex-col gap-2">
      {/* A migration gesture: a quiet link, not the widest button of the page (audit design, lot 6). */}
      <button
        ref={trigger}
        type="button"
        aria-expanded={open}
        onClick={() => (open ? close() : setOpen(true))}
        className="inline-flex min-h-11 items-center self-start text-sm text-texte-discret underline decoration-encre/20 underline-offset-4 hover:text-encre md:min-h-8 focus-visible:outline-2 focus-visible:outline-prune"
      >
        Déplacer les listes vers un autre projet
      </button>
      {open && (
        <form
          noValidate
          onSubmit={validate}
          onKeyDown={(e) => {
            if (e.key === "Escape") {
              e.preventDefault();
              close();
            }
          }}
          aria-labelledby={`${id}-titre`}
          className="flex flex-col gap-3 rounded-xl border border-encre/10 bg-white p-4"
        >
          <h2 id={`${id}-titre`} ref={title} tabIndex={-1} className="m-0 text-base font-black text-encre focus:outline-none">
            Déplacer les listes vers un autre projet
          </h2>
          <p className="m-0 text-sm text-encre-douce">
            {nbLists === 0
              ? "Les tâches libres de cet outil partent dans le projet choisi."
              : nbLists === 1
                ? "La liste de cet outil et ses tâches partent dans le projet choisi, avec les tâches libres."
                : `Les ${nbLists} listes de cet outil et leurs tâches partent dans le projet choisi, avec les tâches libres.`}
          </p>
          <SearchableList
            label="Projet de destination"
            visibleLabel="text-sm font-bold text-encre"
            options={[{ value: "", label: "Choisir un projet" }, ...destinations.map((d) => ({ value: String(d.id), label: d.hq ? `${d.name} (agenda du hub)` : d.name }))]}
            value={choice}
            onChoose={(v) => {
              setChoice(v);
              setMissing(false);
            }}
            inputId={field}
            invalid={missing}
            describedBy={missing ? `${id}-manque` : undefined}
          />
          {missing && (
            <p id={`${id}-manque`} className="m-0 text-sm font-bold text-alerte">
              Choisis le projet de destination.
            </p>
          )}
          {error && (
            <p role="alert" className="m-0 text-sm font-bold text-alerte">
              {error}
            </p>
          )}
          <div className="flex flex-wrap gap-2">
            <button type="submit" aria-disabled={move.isPending || undefined} className={`${buttonClass} bg-encre px-4 text-white aria-disabled:opacity-60`}>
              {move.isPending ? "Déplacement…" : "Déplacer"}
            </button>
            <button type="button" onClick={close} className={subtleClass}>
              Annuler
            </button>
          </div>
        </form>
      )}
    </div>
  );
}

// « Ajouter un groupe » (v1 #649) : un titre, un conteneur nommé dans la liste.
// Créé, le groupe prend le focus sur son titre une fois l'onglet rechargé.
// Optional controlled open (sansBouton) when the trigger lives in a ··· menu.
export function AddGroup({
  listId,
  titleList,
  hubId,
  projectId,
  announce,
  opened: openProp,
  onOpenChange,
  withoutButton = false,
  focusBack,
  step = false,
}: {
  listId: number;
  titleList: string;
  hubId: number;
  projectId: string;
  announce: (message: string) => void;
  opened?: boolean;
  onOpenChange?: (open: boolean) => void;
  withoutButton?: boolean;
  focusBack?: RefObject<HTMLElement | null>;
  // The groups of a mini-project are its steps.
  step?: boolean;
}) {
  const add = useAddGroup(projectId);
  const id = useId();
  const [internalOpen, setInternalOpen] = useState(false);
  const check = openProp !== undefined;
  const open = check ? !!openProp : internalOpen;
  const setOpen = (v: boolean) => {
    if (!check) setInternalOpen(v);
    onOpenChange?.(v);
  };
  const [title, setTitle] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [nError, setNError] = useState(0);
  const [target, setTarget] = useState<string | null>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  const field = useRef<HTMLInputElement>(null);
  const closeAgain = useRef(false);

  useEffect(() => {
    if (open) field.current?.focus();
    else if (closeAgain.current) {
      closeAgain.current = false;
      (trigger.current ?? focusBack?.current)?.focus();
    }
  }, [open, focusBack]);

  // Le groupe créé apparaît au rechargement de l'onglet : son titre prend le focus.
  useEffect(() => {
    if (target === null) return;
    const el = document.getElementById(target);
    if (!el) return;
    el.focus();
    setTarget(null);
  });

  const close = () => {
    closeAgain.current = true;
    setOpen(false);
    setTitle("");
    setError(null);
  };

  const fail = (text: string) => {
    setError(text);
    setNError((n) => n + 1);
    field.current?.focus();
  };

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (add.isPending) return;
    const name = title.trim();
    if (!name) return fail(step ? "Donne un nom à l'étape." : "Donne un nom au groupe.");
    setError(null);
    add.mutate(
      { listId: listId, title: name, hubId },
      {
        onSuccess: (r) => {
          setOpen(false);
          setTitle("");
          announce(step ? `Étape « ${name} » ajoutée.` : `Groupe « ${name} » ajouté à la liste « ${titleList} ».`);
          setTarget(`groupe-${r.recording.id}`);
        },
        onError: (err) => fail(refusalOf(err, step ? "L'étape n'a pas pu être ajoutée. Réessaie." : "Le groupe n'a pas pu être ajouté. Réessaie.")),
      },
    );
  };

  if (!open) {
    if (withoutButton) return null;
    if (step) {
      return (
        <button ref={trigger} type="button" onClick={() => setOpen(true)} className={`inline-flex min-h-11 items-center gap-2 self-start rounded text-[15px] font-bold text-prune ${focusable}`}>
          <Icon name="add" size={17} />
          <span className="underline underline-offset-[3px]">Ajouter une étape</span>
        </button>
      );
    }
    return (
      <button ref={trigger} type="button" onClick={() => setOpen(true)} className={subtleClass}>
        Ajouter un groupe <span className="sr-only">à la liste {titleList}</span>
      </button>
    );
  }
  return (
    <form
      noValidate
      onSubmit={send}
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          close();
        }
      }}
      aria-label={step ? `Ajouter une étape à ${titleList}` : `Ajouter un groupe à la liste ${titleList}`}
      className="flex w-full flex-col gap-2 rounded-xl border border-encre/10 bg-fond-vide/60 p-3"
    >
      <label htmlFor={`${id}-titre`} className="text-sm font-bold text-encre">
        {step ? "Nom de l'étape" : "Nom du groupe"}
      </label>
      <input
        ref={field}
        id={`${id}-titre`}
        type="text"
        value={title}
        autoComplete="off"
        maxLength={500}
        readOnly={add.isPending}
        aria-invalid={error ? true : undefined}
        aria-describedby={error ? `${id}-erreur` : undefined}
        onChange={(e) => setTitle(e.target.value)}
        className={`min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-base font-bold text-encre sm:text-[15px] ${focusable}`}
      />
      {error && (
        <p key={nError} id={`${id}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={add.isPending || undefined} className={`${buttonClass} bg-encre px-4 text-white aria-disabled:opacity-60`}>
          {add.isPending ? "Ajout…" : step ? "Ajouter l'étape" : "Ajouter le groupe"}
        </button>
        <button type="button" onClick={close} className={subtleClass}>
          Annuler
        </button>
      </div>
    </form>
  );
}

// Renommer un groupe (v1 `todo_groups#update`) : le titre se corrige en place.
export function RenameGroup({
  groupId,
  currentTitle,
  hubId,
  projectId,
  announce,
}: {
  groupId: number;
  currentTitle: string;
  hubId: number;
  projectId: string;
  announce: (message: string) => void;
}) {
  const rename = useRenameGroup(projectId);
  const id = useId();
  const [open, setOpen] = useState(false);
  const [title, setTitle] = useState(currentTitle);
  const [error, setError] = useState<string | null>(null);
  const [nError, setNError] = useState(0);
  const trigger = useRef<HTMLButtonElement>(null);
  const field = useRef<HTMLInputElement>(null);
  const back = useRef<"declencheur" | "titre" | null>(null);

  useEffect(() => {
    if (open) {
      field.current?.focus();
      field.current?.select();
    } else if (back.current) {
      const either = back.current;
      back.current = null;
      (either === "titre" ? document.getElementById(`groupe-${groupId}`) : trigger.current)?.focus();
    }
  }, [open, groupId]);

  const close = (either: "declencheur" | "titre") => {
    back.current = either;
    setOpen(false);
    setError(null);
  };

  const fail = (text: string) => {
    setError(text);
    setNError((n) => n + 1);
    field.current?.focus();
  };

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (rename.isPending) return;
    const name = title.trim();
    if (!name) return fail("Donne un nom au groupe.");
    if (name === currentTitle) return close("declencheur");
    setError(null);
    rename.mutate(
      { groupId: groupId, title: name, hubId },
      {
        onSuccess: () => {
          announce(`Groupe renommé : « ${name} ».`);
          close("titre");
        },
        onError: (err) => fail(refusalOf(err, "Le groupe n'a pas pu être renommé. Réessaie.")),
      },
    );
  };

  if (!open) {
    return (
      <button
        ref={trigger}
        type="button"
        onClick={() => {
          setTitle(currentTitle);
          setOpen(true);
        }}
        className={subtleClass}
      >
        Renommer <span className="sr-only">le groupe {currentTitle}</span>
      </button>
    );
  }
  return (
    <form
      noValidate
      onSubmit={send}
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          close("declencheur");
        }
      }}
      aria-label={`Renommer le groupe ${currentTitle}`}
      className="flex w-full flex-col gap-2"
    >
      <label htmlFor={`${id}-titre`} className="text-sm font-bold text-encre">
        Nouveau nom du groupe
      </label>
      <input
        ref={field}
        id={`${id}-titre`}
        type="text"
        value={title}
        autoComplete="off"
        maxLength={500}
        readOnly={rename.isPending}
        aria-invalid={error ? true : undefined}
        aria-describedby={error ? `${id}-erreur` : undefined}
        onChange={(e) => setTitle(e.target.value)}
        className={`min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-base font-bold text-encre sm:text-[15px] ${focusable}`}
      />
      {error && (
        <p key={nError} id={`${id}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={rename.isPending || undefined} className={`${buttonClass} bg-encre px-4 text-white aria-disabled:opacity-60`}>
          {rename.isPending ? "Enregistrement…" : "Renommer"}
        </button>
        <button type="button" onClick={() => close("declencheur")} className={subtleClass}>
          Annuler
        </button>
      </div>
    </form>
  );
}

// Archiver un groupe (v1 `_todo_group_menu` « Archiver », direct : un rangement réversible). Le groupe
// et ses tâches quittent l'onglet ; le focus passe au titre de la liste, qui reste.
export function ArchiveGroup({
  groupId,
  titleGroup,
  listId,
  hubId,
  projectId,
  announce,
}: {
  groupId: number;
  titleGroup: string;
  listId: number;
  hubId: number;
  projectId: string;
  announce: (message: string) => void;
}) {
  const archive = useArchiveGroup(projectId);
  const id = useId();
  const after = useFocusAfter();
  const [error, setError] = useState<string | null>(null);
  const [nError, setNError] = useState(0);

  const send = () => {
    if (archive.isPending) return;
    setError(null);
    archive.mutate(
      { groupId: groupId, hubId },
      {
        onSuccess: () => {
          announce(`Groupe « ${titleGroup} » archivé.`);
          after(() => document.getElementById(`liste-${listId}`));
        },
        onError: (err) => {
          setError(refusalOf(err, "Le groupe n'a pas pu être archivé. Réessaie."));
          setNError((n) => n + 1);
        },
      },
    );
  };

  return (
    <>
      <button type="button" aria-disabled={archive.isPending || undefined} aria-describedby={error ? `${id}-erreur` : undefined} onClick={send} className={subtleClass}>
        Archiver <span className="sr-only">le groupe {titleGroup}</span>
      </button>
      {error && (
        <p key={nError} id={`${id}-erreur`} role="alert" className="m-0 basis-full text-sm font-bold text-alerte">
          {error}
        </p>
      )}
    </>
  );
}

// Monter ou descendre d'un cran, l'équivalent clavier du glisser-déposer v1.
// Un bouton au bout de sa course reste là, désactivé pour les lecteurs d'écran
// (`aria-disabled`) : le focus ne s'envole pas quand on atteint le haut ou le bas.
export function OrderButtons({
  idBase,
  kind,
  name,
  index,
  total,
  busy,
  onMove,
}: {
  // Les boutons s'appellent `${idBase}-haut` et `${idBase}-bas` (le focus y revient).
  idBase: string;
  kind: "liste" | "groupe";
  name: string;
  index: number;
  total: number;
  busy: boolean;
  onMove: (to: "haut" | "bas") => void;
}) {
  if (total < 2) return null;
  const first = index === 0;
  const last = index === total - 1;
  const classe = `inline-flex min-h-11 min-w-11 items-center justify-center rounded-lg border border-encre/14 bg-white px-3 text-[15px] font-bold text-encre-douce hover:text-encre aria-disabled:opacity-40 ${focusable}`;
  const article = kind === "liste" ? "la liste" : "le groupe";
  return (
    <span role="group" aria-label={`Ordre ${kind === "liste" ? "de la liste" : "du groupe"} ${name}`} className="inline-flex flex-wrap gap-1">
      <button
        id={`${idBase}-haut`}
        type="button"
        aria-disabled={first || busy || undefined}
        onClick={() => !first && !busy && onMove("haut")}
        aria-label={`Monter ${article} ${name}`}
        className={classe}
      >
        <span aria-hidden="true">↑</span>
        <span className="ml-1">Monter</span>
      </button>
      <button
        id={`${idBase}-bas`}
        type="button"
        aria-disabled={last || busy || undefined}
        onClick={() => !last && !busy && onMove("bas")}
        aria-label={`Descendre ${article} ${name}`}
        className={classe}
      >
        <span aria-hidden="true">↓</span>
        <span className="ml-1">Descendre</span>
      </button>
    </span>
  );
}
