import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../api/client";
import { usePin, type Project } from "../api/myProjects";
import { useFolder, useEditFolder, useDeleteFolder, type FolderActivity, type RowFolder } from "../api/projectFolders";
import { itYa, dayOf } from "../lib/dates";
import { useAnnouncer } from "../lib/announce";
import { Avatar } from "../ui/Avatar";
import { ConfirmationOnline } from "../ui/InlineConfirmation";
import { Grid } from "./Projects";
import { useArrivalAnnouncement } from "./project/arrivalAnnouncement";

// La page d'un dossier de projets, d'après `folders#show` de la v1 : le nom, la
// couleur et l'icône du dossier (« Renommer » les change), « Supprimer » (avec
// confirmation : ses projets sortent du dossier, ils ne sont pas supprimés), les
// projets du dossier que je peux ouvrir, la porte de ses archivés et l'activité
// du dossier seul. Le hub est celui de l'adresse (`?hub=`), comme « Projets
// archivés » : un dossier appartient à UN hub.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const buttonClass = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focus}`;
const fieldClass = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-base text-encre sm:text-[15px] ${focus}`;
const labelClass = "text-sm font-bold text-encre";

const projectNumber = (n: number) => `${n} projet${n > 1 ? "s" : ""}`;
const longDay = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric", timeZone: "Europe/Brussels" }).format(new Date(iso));

export function ProjectFolder() {
  const { id } = useParams();
  const folderId = Number(id);
  const [params] = useSearchParams();
  const hubParam = Number(params.get("hub"));
  const hubRequest = Number.isInteger(hubParam) && hubParam > 0 ? hubParam : null;
  const query = useFolder(folderId, hubRequest);
  const d = query.data;
  const h1 = useRef<HTMLHeadingElement>(null);
  const [announcement, announce] = useAnnouncer();
  useEffect(() => h1.current?.focus(), []);
  useArrivalAnnouncement(Boolean(d), h1, announce);
  const err = query.error instanceof ApiError ? query.error : null;
  const notFound = !Number.isInteger(folderId) || folderId <= 0 || (err !== null && [403, 404].includes(err.status));

  return (
    <div className="flex max-w-page flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link to="/projects" className={`inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline ${focus}`}>
          <span aria-hidden="true">←</span>
          Projets
        </Link>
        {d && (
          <>
            <span aria-hidden="true" className="text-texte-discret">›</span>
            <span aria-current="page" className="inline-flex min-h-11 items-center gap-1.5 font-bold text-encre" data-testid="dossier-courant">
              <Glyph dossier={d.dossier} small />
              {d.dossier.name}
            </span>
          </>
        )}
      </nav>
      <p role="status" className="sr-only">
        {announcement}
      </p>
      {notFound ? (
        <>
          <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-encre focus:outline-none">
            Dossier introuvable
          </h1>
          <p className="m-0 text-encre-douce">
            Ce dossier est introuvable, ou tu n'y as pas accès.{" "}
            <Link to="/projects" className={`font-bold text-prune underline ${focus}`}>
              Voir les projets
            </Link>
          </p>
        </>
      ) : query.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger ce dossier.</p>
          <button type="button" onClick={() => void query.refetch().finally(() => h1.current?.focus())} className={`${buttonClass} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : !d ? (
        <>
          <h1 ref={h1} tabIndex={-1} className="sr-only focus:outline-none">
            Dossier
          </h1>
          <p role="status" className="text-texte-discret">
            Chargement du dossier…
          </p>
        </>
      ) : (
        <Page d={d} h1={h1} announce={announce} />
      )}
    </div>
  );
}

type Data = NonNullable<ReturnType<typeof useFolder>["data"]>;

function Glyph({ dossier: folder, small = false }: { dossier: RowFolder; small?: boolean }) {
  return (
    <span
      aria-hidden="true"
      className={`flex flex-none items-center justify-center text-white ${small ? "size-6 rounded-md text-sm" : "size-12 rounded-xl text-2xl"}`}
      style={{ background: folder.color }}
    >
      {folder.icon ?? "▤"}
    </span>
  );
}

function Page({ d, h1, announce }: { d: Data; h1: React.RefObject<HTMLHeadingElement | null>; announce: (t: string) => void }) {
  const [mode, setMode] = useState<"lecture" | "renommer" | "supprimer">("lecture");
  const renameTrigger = useRef<HTMLButtonElement>(null);
  const deleteTrigger = useRef<HTMLButtonElement>(null);
  const remove = useDeleteFolder(d.dossier.id, d.hub.id);
  const navigate = useNavigate();
  const pin = usePin();
  const [alert, setAlert] = useState<string | null>(null);
  const [nAlert, setNAlert] = useState(0);
  const render = useRef<"renommer" | "supprimer" | null>(null);

  // Après « Annuler » ou un enregistrement, le focus retourne au bouton qui a ouvert le geste.
  useEffect(() => {
    if (mode !== "lecture" || !render.current) return;
    (render.current === "renommer" ? renameTrigger : deleteTrigger).current?.focus();
    render.current = null;
  }, [mode]);

  const close = (what: "renommer" | "supprimer") => {
    render.current = what;
    setMode("lecture");
  };

  const togglePinned = (p: Project) => {
    if (pin.isPending) return;
    pin.mutate(
      { id: p.id, hubId: p.hub_id, epingle: !p.starred },
      {
        onSuccess: () => announce(p.starred ? `${p.name} désépinglé.` : `${p.name} épinglé.`),
        onError: () => announce(`Impossible de modifier l'épingle de ${p.name}.`),
      },
    );
  };

  const confirmDeletion = () => {
    if (remove.isPending) return;
    setAlert(null);
    remove.mutate(undefined, {
      onSuccess: () => navigate("/projects", { state: { annonce: `Dossier « ${d.dossier.name} » supprimé. Ses projets ont été déclassés.` } }),
      onError: () => {
        setAlert("Le dossier n'a pas pu être supprimé. Réessaie.");
        setNAlert((n) => n + 1);
        close("supprimer");
      },
    });
  };

  return (
    <>
      <header className="flex flex-wrap items-end justify-between gap-4 border-b border-encre/10 pb-6">
        <div className="flex items-center gap-3.5">
          <Glyph dossier={d.dossier} />
          <div className="min-w-0">
            <h1 ref={h1} tabIndex={-1} className="m-0 break-words text-[clamp(1.6rem,5vw,2.1rem)] font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none">
              {d.dossier.name}
            </h1>
            <p className="m-0 mt-1 text-sm text-texte-discret">
              {projectNumber(d.projets.length)} · {d.hub.name}
            </p>
          </div>
        </div>
        {mode === "lecture" && (
          <div className="flex flex-wrap items-center gap-2.5">
            <button
              ref={renameTrigger}
              type="button"
              aria-expanded={false}
              onClick={() => setMode("renommer")}
              className={`${buttonClass} border border-encre/20 bg-white text-encre`}
            >
              Renommer
            </button>
            <button
              ref={deleteTrigger}
              type="button"
              onClick={() => setMode("supprimer")}
              className={`${buttonClass} border border-alerte/30 bg-white text-alerte`}
            >
              Supprimer
            </button>
          </div>
        )}
      </header>

      {alert && (
        <p key={nAlert} role="alert" className="m-0 text-sm font-bold text-alerte">
          {alert}
        </p>
      )}

      {mode === "renommer" && <Rename d={d} onFinished={(text) => (announce(text), close("renommer"))} onCancel={() => close("renommer")} />}
      {mode === "supprimer" && (
        <ConfirmationOnline
          texte="Supprimer ce dossier ? Ses projets ne seront pas supprimés, juste déclassés."
          libelle="Supprimer le dossier"
          danger
          envoi={remove.isPending}
          onConfirm={confirmDeletion}
          onCancel={() => close("supprimer")}
          testId="dossier-confirmer-suppression"
        />
      )}

      <div className="flex flex-col items-start gap-10 lg:flex-row">
        <div className="min-w-0 flex-1">
          {d.projets.length > 0 ? (
            <Grid
              projets={d.projets}
              hubName={() => null}
              vue="tous"
              togglePinned={togglePinned}
              busy={pin.isPending}
            />
          ) : (
            <p className="m-0 rounded-2xl border border-encre/10 bg-white p-5 text-encre-douce">Dossier vide.</p>
          )}
          {d.archives_total > 0 && (
            <p className="mt-8">
              <Link
                to={`/projects/archives?folder=${d.dossier.id}&hub=${d.hub.id}`}
                data-testid="folder-archived-link"
                className={`inline-flex min-h-11 items-center text-sm font-bold text-prune underline ${focus}`}
              >
                {d.archives_total > 1 ? `Voir les projets archivés (${d.archives_total})` : "Voir le projet archivé (1)"}
              </Link>
            </p>
          )}
        </div>
        <aside aria-labelledby="dossier-activite" className="w-full flex-none lg:w-[330px]">
          <h2 id="dossier-activite" className="m-0 mb-3.5 text-xs font-bold uppercase tracking-[0.12em] text-texte-discret">
            Activité du dossier
          </h2>
          <Activity lignes={d.activite} />
        </aside>
      </div>
    </>
  );
}

function Rename({ d, onFinished, onCancel }: { d: Data; onFinished: (announcement: string) => void; onCancel: () => void }) {
  const ids = useId();
  const edit = useEditFolder(d.dossier.id, d.hub.id);
  const [name, setName] = useState(d.dossier.name);
  const [color, setColor] = useState(d.dossier.color);
  const [icon, setIcon] = useState(d.dossier.icon ?? "");
  const [error, setError] = useState<string | null>(null);
  const [nError, setNError] = useState(0);
  const nameField = useRef<HTMLInputElement>(null);
  useEffect(() => nameField.current?.focus(), []);

  const fail = (text: string) => {
    setError(text);
    setNError((n) => n + 1);
    nameField.current?.focus();
  };

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (edit.isPending) return;
    const title = name.trim();
    if (!title) return fail("Donne un nom au dossier.");
    setError(null);
    edit.mutate(
      { name: title, color: color, icon: icon.trim() },
      {
        onSuccess: () => onFinished("Dossier mis à jour."),
        onError: (e) => fail(e instanceof ApiError && e.status === 422 ? "Le dossier n'a pas pu être enregistré : vérifie le nom et l'icône." : "Le dossier n'a pas pu être enregistré. Réessaie."),
      },
    );
  };

  return (
    <form
      noValidate
      aria-label="Renommer le dossier"
      onSubmit={send}
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          onCancel();
        }
      }}
      className="flex max-w-xl flex-col gap-4 rounded-2xl border border-encre/10 bg-white p-4 shadow-sm"
    >
      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-nom`} className={labelClass}>
          Nom du dossier
        </label>
        <input
          ref={nameField}
          id={`${ids}-nom`}
          type="text"
          value={name}
          maxLength={200}
          autoComplete="off"
          aria-invalid={error ? true : undefined}
          aria-describedby={error ? `${ids}-erreur` : undefined}
          onChange={(e) => setName(e.target.value)}
          className={fieldClass}
        />
        {error && (
          <p key={nError} id={`${ids}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
            {error}
          </p>
        )}
      </div>
      <div className="flex flex-wrap items-end gap-4">
        <div className="flex flex-col gap-1">
          <label htmlFor={`${ids}-couleur`} className={labelClass}>
            Couleur
          </label>
          <input id={`${ids}-couleur`} type="color" value={color} onChange={(e) => setColor(e.target.value)} className={`h-11 w-16 cursor-pointer rounded-lg border border-filet-champ bg-white p-1 ${focus}`} />
        </div>
        <div className="flex flex-col gap-1">
          <label htmlFor={`${ids}-icone`} className={labelClass}>
            Icône du dossier (emoji)
          </label>
          <input
            id={`${ids}-icone`}
            type="text"
            value={icon}
            maxLength={8}
            placeholder="🌱"
            autoComplete="off"
            onChange={(e) => setIcon(e.target.value)}
            className={`${fieldClass} w-24 text-center`}
          />
        </div>
      </div>
      <div className="flex flex-wrap items-center gap-2">
        <button type="submit" aria-disabled={edit.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
          {edit.isPending ? "Enregistrement…" : "Enregistrer"}
        </button>
        <button type="button" onClick={onCancel} className={`${buttonClass} border border-encre/14 bg-white text-encre-douce`}>
          Annuler
        </button>
      </div>
    </form>
  );
}

function Activity({ lignes: rows }: { lignes: FolderActivity[] }) {
  if (rows.length === 0) {
    return <p className="m-0 rounded-2xl border border-encre/7 bg-fond-vide/60 px-4 py-8 text-center text-texte-discret">Rien de récent pour l'instant.</p>;
  }
  const days: { jour: string; lignes: FolderActivity[] }[] = [];
  for (const l of rows) {
    const day = dayOf(l.le);
    const last = days[days.length - 1];
    if (last && last.jour === day) last.lignes.push(l);
    else days.push({ jour: day, lignes: [l] });
  }
  return (
    <div className="flex flex-col gap-2 rounded-2xl border border-encre/7 bg-fond-vide/60 px-3.5 pb-3.5 pt-1.5" data-testid="folder-activity">
      {days.map((j) => (
        <section key={j.jour} aria-label={longDay(j.lignes[0]!.le)}>
          <h3 className="m-0 px-1 pb-1 pt-3.5 text-xs font-bold uppercase tracking-[0.08em] text-texte-discret">{longDay(j.lignes[0]!.le)}</h3>
          <ul className="m-0 flex list-none flex-col p-0">
            {j.lignes.map((l) => (
              <li key={l.id}>
                <Row l={l} />
              </li>
            ))}
          </ul>
        </section>
      ))}
    </div>
  );
}

function Row({ l }: { l: FolderActivity }) {
  const content = (
    <>
      <Avatar name={l.acteur ?? "?"} size={28} />
      <span className="min-w-0 flex-1">
        <span className="block text-xs leading-snug text-encre-douce">
          <span className="font-bold">{l.acteur ?? "Quelqu'un"}</span> {l.texte}
        </span>
        <span className="mt-0.5 flex items-center gap-1.5 text-xs text-texte-discret">
          <span className="min-w-0 truncate">{l.contexte}</span>
          <span className="ml-auto flex-none">{itYa(l.le)}</span>
        </span>
      </span>
    </>
  );
  const classe = `flex min-h-11 gap-3 rounded-lg px-1.5 py-2 no-underline hover:bg-white ${focus}`;
  if (!l.lien) return <div className={classe}>{content}</div>;
  return "app" in l.lien ? (
    <Link to={l.lien.app} className={classe}>
      {content}
    </Link>
  ) : (
    <a href={l.lien.v1} className={classe}>
      {content}
    </a>
  );
}
