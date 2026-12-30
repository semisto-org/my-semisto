import { useEffect, useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useCreateRetrospective, useRetrospectives, type RetroKind, type RetrospectivesPage } from "../../api/projectRetrospectives";
import { SearchableList } from "../../ui/SearchableList";
import { button as buttonClass, focus } from "../academy/AcademyLayout";
import { Breadcrumb, LoadState, useFeedback } from "../meetings/Common";
import { useArrivalAnnouncement, useFocusToArrival } from "./arrivalAnnouncement";
import { ToolActions } from "./ToolActions";

// The « Rétrospective » tool of a project, after the v1 screens: the list of
// its retros (`retrospective_boards#show`, newest first, the create button on
// the right) and « Nouvelle rétrospective » (`retrospectives#new`). A project
// may hold several boards: `?board=` picks one, the first one otherwise.

export const primary = `${buttonClass} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`;
export const link = `inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`;
export const titleClass = "m-0 min-w-0 text-2xl font-black text-encre outline-none [overflow-wrap:anywhere]";

export const retrosPath = (projectId: number | string, boardId: number | null, rest = "") =>
  `/projects/${projectId}/retrospectives${rest}${boardId ? `?board=${boardId}` : ""}`;

export function useBoardId(): number | null {
  const [search] = useSearchParams();
  const n = Number(search.get("board"));
  return Number.isInteger(n) && n > 0 ? n : null;
}

const plural = (n: number, zero: string, one: string, many: string) => (n === 0 ? zero : n === 1 ? `${n} ${one}` : `${n} ${many}`);

export function Frame({ current, steps, children }: { current: string; steps: { label: string; to: string }[]; children: ReactNode }) {
  return (
    <div className="flex min-w-0 max-w-[920px] flex-col gap-5 pb-10">
      <Breadcrumb steps={steps} current={current} />
      {children}
    </div>
  );
}

// ── The list ──────────────────────────────────────────────────────────────────

export function Retrospectives() {
  const { id } = useParams();
  const projectId = Number(id);
  const boardId = useBoardId();
  const query = useRetrospectives(projectId, boardId);
  const data = query.data;
  const { feedback, regions } = useFeedback();
  const h1 = useRef<HTMLHeadingElement>(null);
  useArrivalAnnouncement(!!data, h1, feedback.announce);
  useFocusToArrival(data ? data.board.id : null, h1);
  return (
    <Frame current={data?.board.title ?? "Rétrospectives"} steps={[{ label: data?.project.name ?? "Projet", to: `/projects/${projectId}` }]}>
      {regions}
      <LoadState query={query} what="Cet outil Rétrospective">
        {data && <List data={data} boardId={boardId} h1={h1} announce={feedback.announce} />}
      </LoadState>
    </Frame>
  );
}

function List({ data, boardId, h1, announce }: { data: RetrospectivesPage; boardId: number | null; h1: React.RefObject<HTMLHeadingElement | null>; announce: (t: string) => void }) {
  const p = data.project.id;
  const create = data.project.writable && (
    <Link to={retrosPath(p, boardId, "/new")} className={`${primary} no-underline`}>
      Nouvelle rétrospective
    </Link>
  );
  return (
    <>
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h1 ref={h1} tabIndex={-1} className={titleClass}>
          {data.board.title}
        </h1>
        {create && <div className="ml-auto">{create}</div>}
      </div>
      <ToolActions recordingId={data.board.id} hubId={data.project.hub_id} announce={announce} />
      <p className="m-0 max-w-3xl text-encre-douce">
        Une séance de 1 h 30, 1 à 2 semaines après la remise, avec toute l'équipe projet. On comprend d'abord ce qui s'est passé, puis on décide ; on
        termine avec 3 tâches maximum.
      </p>
      {data.boards.length > 1 && (
        <nav aria-label="Outils Rétrospective du projet" className="flex flex-wrap gap-x-4">
          {data.boards.map((b, i) => (
            <Link key={b.id} to={retrosPath(p, i === 0 ? null : b.id)} aria-current={b.id === data.board.id ? "page" : undefined} className={link}>
              {b.title}
            </Link>
          ))}
        </nav>
      )}
      {data.retrospectives.length === 0 ? (
        <div className="flex flex-col items-start gap-2 rounded-vide bg-fond-vide p-5">
          <h2 className="m-0 text-lg font-extrabold text-encre">Aucune rétrospective pour l'instant.</h2>
          <p className="m-0 text-encre-douce">Prépare la première 1 à 2 semaines après la remise, une fois le feedback client reçu.</p>
          {create}
        </div>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="retro-list">
          {data.retrospectives.map((r) => (
            <li key={r.id} className="relative min-w-0 rounded-xl border border-encre/10 bg-white p-4 hover:bg-survol-liste">
              <div className="flex flex-wrap items-center gap-2">
                <Link
                  to={retrosPath(p, boardId, `/${r.id}`)}
                  className={`inline-flex min-h-11 min-w-0 items-center font-bold text-encre no-underline [overflow-wrap:anywhere] after:absolute after:inset-0 after:content-[''] hover:underline ${focus}`}
                >
                  {r.title}
                </Link>
                <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-semibold text-prune">{r.kind_label}</span>
              </div>
              <p className="m-0 mt-1 text-sm text-texte-discret [overflow-wrap:anywhere]">
                {r.held_on_label ?? "date à fixer"}
                {r.facilitator && ` · Facilitation : ${r.facilitator.name}`}
                {` · ${plural(r.notes_count, "aucun post-it", "post-it", "post-its")}`}
                {` · ${plural(r.actions_count, "aucune tâche", "tâche", "tâches")}`}
              </p>
            </li>
          ))}
        </ul>
      )}
    </>
  );
}

// ── Nouvelle rétrospective ────────────────────────────────────────────────────

export function NewRetrospective() {
  const { id } = useParams();
  const projectId = Number(id);
  const boardId = useBoardId();
  const query = useRetrospectives(projectId, boardId);
  const data = query.data;
  const { feedback, regions } = useFeedback();
  return (
    <Frame
      current="Nouvelle rétrospective"
      steps={[
        { label: data?.project.name ?? "Projet", to: `/projects/${projectId}` },
        { label: data?.board.title ?? "Rétrospectives", to: retrosPath(projectId, boardId) },
      ]}
    >
      {regions}
      <LoadState query={query} what="Cet outil Rétrospective">
        {data &&
          (data.project.writable ? (
            <NewForm data={data} boardId={boardId} fail={feedback.refuse} />
          ) : (
            <>
              <h1 className={titleClass}>Nouvelle rétrospective</h1>
              <p className="m-0 text-encre-douce">Tu lis ce projet sans pouvoir y écrire : la rétrospective se prépare depuis un compte membre du projet.</p>
            </>
          ))}
      </LoadState>
    </Frame>
  );
}

function NewForm({ data, boardId, fail }: { data: RetrospectivesPage; boardId: number | null; fail: (t: string) => void }) {
  const navigate = useNavigate();
  const create = useCreateRetrospective(data.project.id, data.project.hub_id, data.board.id);
  const h1 = useRef<HTMLHeadingElement>(null);
  const [kind, setKind] = useState<RetroKind>("end_of_project");
  const [title, setTitle] = useState("");
  const [heldOn, setHeldOn] = useState(data.default_held_on);
  const [facilitator, setFacilitator] = useState("");
  useEffect(() => h1.current?.focus(), []);
  const placeholder = data.kinds.find((k) => k.value === kind)?.default_title ?? "";

  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (create.isPending) return;
    create.mutate(
      { title: title.trim(), kind, held_on: heldOn, facilitator_id: facilitator ? Number(facilitator) : null },
      {
        onSuccess: (r) =>
          navigate(retrosPath(data.project.id, boardId, `/${r.recording.id}`), {
            state: { annonce: "Rétrospective créée. La fiche projet est préremplie avec ce que My Semisto sait du projet." },
          }),
        onError: (x) =>
          fail(
            x instanceof ApiError && x.code === "read_only_project"
              ? "Tu lis ce projet sans pouvoir y écrire : la rétrospective n'a pas été créée."
              : "La rétrospective n'a pas pu être créée. Réessaie dans un instant.",
          ),
      },
    );
  };

  return (
    <form onSubmit={submit} noValidate className="flex max-w-xl flex-col gap-4" data-testid="retro-new-form">
      <h1 ref={h1} tabIndex={-1} className={titleClass}>
        Nouvelle rétrospective
      </h1>
      <fieldset className="m-0 flex flex-col gap-1 border-0 p-0">
        <legend className="mb-1 p-0 text-sm font-bold text-encre">Type de rétro</legend>
        {data.kinds.map((k) => (
          <label key={k.value} className="flex min-h-11 items-center gap-2 text-[15px] text-encre">
            <input
              type="radio"
              name="retro-kind"
              value={k.value}
              checked={kind === k.value}
              onChange={() => setKind(k.value)}
              className={`h-5 w-5 shrink-0 accent-prune ${focus}`}
            />
            {k.label}
          </label>
        ))}
      </fieldset>
      <div className="flex flex-col gap-1">
        <label htmlFor="retro-title" className="text-sm font-bold text-encre">
          Titre
        </label>
        <input
          id="retro-title"
          value={title}
          onChange={(e) => setTitle(e.target.value)}
          placeholder={placeholder}
          aria-describedby="retro-title-hint"
          className={`min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 ${focus}`}
        />
        <p id="retro-title-hint" className="m-0 text-sm text-texte-discret">
          Laissé vide, il devient « {placeholder} ».
        </p>
      </div>
      <div className="flex flex-col gap-1">
        <label htmlFor="retro-held-on" className="text-sm font-bold text-encre">
          Date de la séance
        </label>
        <input
          id="retro-held-on"
          type="date"
          value={heldOn}
          onChange={(e) => setHeldOn(e.target.value)}
          aria-describedby="retro-held-on-hint"
          className={`min-h-11 w-full min-w-0 max-w-60 rounded-lg border border-filet-champ bg-white px-3 ${focus}`}
        />
        <p id="retro-held-on-hint" className="m-0 text-sm text-texte-discret">
          1 à 2 semaines après la remise, une fois le feedback client reçu.
        </p>
      </div>
      <div className="flex flex-col gap-1">
        <span id="retro-facilitator-label" className="text-sm font-bold text-encre" aria-hidden="true">
          Facilitateur·rice
        </span>
        <SearchableList
          etiquette="Facilitateur·rice"
          inputId="retro-facilitator"
          options={[{ valeur: "", libelle: "À désigner" }, ...data.members.map((m) => ({ valeur: String(m.id), libelle: m.name }))]}
          valeur={facilitator}
          onChoose={setFacilitator}
          describedBy="retro-facilitator-hint"
          testId="retro-facilitator"
        />
        <p id="retro-facilitator-hint" className="m-0 text-sm text-texte-discret">
          Une personne qui n'est pas Project Manager ; elle garde le temps et distribue la parole.
        </p>
      </div>
      <div className="flex flex-wrap items-center gap-3 pt-1">
        <button type="submit" aria-disabled={create.isPending || undefined} className={primary}>
          {create.isPending ? "Création…" : "Créer la rétrospective"}
        </button>
        <Link to={retrosPath(data.project.id, boardId)} className={link}>
          Annuler
        </Link>
      </div>
    </form>
  );
}
