import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { useParams } from "react-router";
import { ApiError } from "../../api/client";
import { sendFile } from "../../api/directUpload";
import {
  useAddListToTemplate,
  useAddTaskToTemplate,
  useTemplate,
  useEditTemplate,
  type TemplateList,
  type TemplatePage,
} from "../../api/hubSettingsScreens";
import { useMe } from "../../api/me";
import { RichText } from "../../components/RichText";
import { useAnnouncer } from "../../lib/announce";
import { type EditorHandle } from "../messaging/RichEditor";
import { emptyBody } from "../messaging/rich";
import { AppLink } from "../academy/AcademyLayout";
import { Body } from "../project/editing";
import { buttonClass, cardClass, field as fieldClass, label as labelClass, focus, reason, useHubAdmin } from "./SettingsLayout";

// La page d'un MODÈLE de projet (v1 `projects#show` sur un modèle), pour les admins du hub :
// son nom, sa description (l'éditeur riche), ses outils, et pour l'outil Tâches ses listes et
// leurs tâches, avec les gestes qui construisent un modèle (renommer, décrire, ajouter une liste,
// ajouter une tâche). Un modèle n'est pas un projet : il ne paraît ni dans les listes de projets,
// ni dans la recherche, ni dans Mes tâches ; cette page est sa seule porte. Messages, documents,
// fichiers et cartes d'un modèle s'éditent encore dans la page v1 du modèle (lien en bas).

const TEMPLATES = "/app/hub/settings/templates";

export function ProjectTemplate() {
  const { id } = useParams();
  const templateId = Number(id);
  const admin = useHubAdmin();
  const query = useTemplate(templateId, admin === true && Number.isInteger(templateId));
  const title = useRef<HTMLHeadingElement>(null);
  const m = query.data;

  return (
    <div className="flex min-w-0 max-w-[960px] flex-col gap-6">
      <nav aria-label="Fil d'Ariane" className="text-sm text-texte-discret">
        <ol className="m-0 flex list-none flex-wrap items-center gap-x-2 p-0">
          <li className="flex items-center gap-x-2">
            <AppLink url="/app/hub/settings" className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
              Réglages du hub
            </AppLink>
            <span aria-hidden="true">›</span>
          </li>
          <li className="flex items-center gap-x-2">
            <AppLink url={TEMPLATES} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
              Modèles de projet
            </AppLink>
            <span aria-hidden="true">›</span>
          </li>
          <li aria-current="page">{m?.name ?? "Modèle"}</li>
        </ol>
      </nav>
      <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(1.75rem,6vw,2.6rem)] font-black leading-tight text-encre focus:outline-none">
        {m?.name ?? "Modèle de projet"}
      </h1>

      {admin === false || (query.error instanceof ApiError && query.error.status === 403) ? (
        <div role="alert" className={`${cardClass} p-6`}>
          <h2 className="m-0 text-xl font-black text-encre">Accès réservé</h2>
          <p className="mb-0 mt-2 text-encre-douce">Les modèles de projet sont réservés aux admins du hub.</p>
        </div>
      ) : query.error instanceof ApiError && query.error.status === 404 ? (
        <div role="alert" className={`${cardClass} p-6`}>
          <h2 className="m-0 text-xl font-black text-encre">Modèle introuvable</h2>
          <p className="mb-0 mt-2 text-encre-douce">Ce modèle n'existe pas dans ce hub.</p>
        </div>
      ) : query.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : !m ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger ce modèle.</p>
          <button type="button" onClick={() => void query.refetch().then(() => title.current?.focus())} className={`${buttonClass} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : (
        <Content m={m} />
      )}
    </div>
  );
}

function Content({ m }: { m: TemplatePage }) {
  const [announcement, announce] = useAnnouncer();
  return (
    <>
      <p role="status" className="m-0 font-bold text-encre empty:sr-only">
        {announcement}
      </p>
      {m.status === "archived" && <p className="m-0 text-sm text-encre-douce">Ce modèle est archivé : restaure-le depuis la liste des modèles pour lancer des projets avec.</p>}
      <p className="m-0 text-sm text-texte-discret">
        Ce modèle n'est pas un projet : il ne figure ni dans la liste des projets, ni dans la recherche, ni dans Mes tâches. Lance un projet depuis lui dans la{" "}
        <AppLink url={TEMPLATES} className={`font-bold text-prune underline ${focus}`}>
          liste des modèles
        </AppLink>
        .
      </p>
      <NameAndDescription m={m} announce={announce} />
      <section aria-labelledby="modele-outils" className={`${cardClass} flex flex-col gap-2 p-5`}>
        <h2 id="modele-outils" className="m-0 text-lg font-bold text-encre">
          Outils
        </h2>
        {m.tools.length === 0 ? (
          <p className="m-0 text-sm text-texte-discret">Aucun outil dans ce modèle.</p>
        ) : (
          <ul className="m-0 flex list-none flex-wrap gap-2 p-0">
            {m.tools.map((o) => (
              <li key={o.kind} className="rounded-full bg-tuile-lavande px-3 py-1 text-sm text-encre">
                {o.name}
              </li>
            ))}
          </ul>
        )}
      </section>
      <Lists m={m} announce={announce} />
      <p className="m-0 text-sm text-texte-discret">
        Les messages, documents, fichiers et cartes d'un modèle se modifient encore dans la{" "}
        <a href={`/projects/${m.id}`} className={`font-bold text-prune underline ${focus}`}>
          page v1 du modèle
        </a>
        .
      </p>
    </>
  );
}

function NameAndDescription({ m, announce }: { m: TemplatePage; announce: (t: string) => void }) {
  const ids = useId();
  const edit = useEditTemplate();
  const me = useMe();
  const [name, setName] = useState(m.name);
  const [error, setError] = useState<string | null>(null);
  const [alert, setAlert] = useState<string | null>(null);
  const editor = useRef<EditorHandle>(null);
  const touched = useRef(false);
  const nameField = useRef<HTMLInputElement>(null);
  const alertRef = useRef<HTMLParagraphElement>(null);

  useEffect(() => setName(m.name), [m.name]);
  useEffect(() => {
    if (error) nameField.current?.focus();
  }, [error]);
  useEffect(() => {
    if (alert) alertRef.current?.focus();
  }, [alert]);

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (edit.isPending) return;
    setAlert(null);
    if (!name.trim()) {
      setError("Donne un nom au modèle.");
      return;
    }
    setError(null);
    if (m.description_editable && editor.current?.inProgress()) {
      setAlert("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant d'enregistrer.");
      return;
    }
    const body: { id: number; name: string; description?: string } = { id: m.id, name: name.trim() };
    const withDescription = m.description_editable && touched.current;
    if (withDescription) {
      const html = editor.current?.html() ?? "";
      body.description = emptyBody(html) ? "" : html;
    }
    edit.mutate(body, {
      onSuccess: () => {
        if (withDescription) touched.current = false;
        announce("Modèle enregistré.");
      },
      onError: (x) => setAlert(`Modèle pas enregistré : ${reason(x, "ta saisie est gardée, réessaie.")}`),
    });
  };

  return (
    <section aria-labelledby={`${ids}-titre`} className={`${cardClass} flex flex-col gap-4 p-5`}>
      <h2 id={`${ids}-titre`} className="m-0 text-lg font-bold text-encre">
        Nom et description
      </h2>
      <form noValidate onSubmit={send} className="flex flex-col gap-4">
        <div className="flex max-w-xl flex-col gap-1">
          <label htmlFor={`${ids}-nom`} className={labelClass}>
            Nom du modèle
          </label>
          <input
            id={`${ids}-nom`}
            ref={nameField}
            value={name}
            onChange={(e) => setName(e.target.value)}
            aria-invalid={error ? true : undefined}
            aria-describedby={error ? `${ids}-nom-erreur` : undefined}
            className={fieldClass}
          />
          {error && (
            <p id={`${ids}-nom-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
              {error}
            </p>
          )}
        </div>
        {m.description_editable ? (
          <Body
            ids={ids}
            editor={editor}
            initial={m.description_source_html ?? m.description_html ?? ""}
            libelle="Description"
            upload={(f) => sendFile(f, { hubId: me.data?.current_hub?.id ?? null })}
            onChange={() => {
              touched.current = true;
            }}
          />
        ) : (
          <div className="flex flex-col gap-1">
            <p className="m-0 text-sm text-encre-douce">La description porte un élément que cet écran ne sait pas garder (une vidéo ou un cadre intégré) : elle reste telle quelle.</p>
            {m.description_html && <RichText html={m.description_html} />}
          </div>
        )}
        {alert && (
          <p ref={alertRef} role="alert" tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
            {alert}
          </p>
        )}
        <div>
          <button type="submit" aria-disabled={edit.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
            Enregistrer
          </button>
        </div>
      </form>
    </section>
  );
}

function Lists({ m, announce }: { m: TemplatePage; announce: (t: string) => void }) {
  if (m.todoset_id === null) {
    return (
      <section aria-labelledby="modele-listes" className={`${cardClass} flex flex-col gap-2 p-5`}>
        <h2 id="modele-listes" className="m-0 text-lg font-bold text-encre">
          Listes de tâches
        </h2>
        <p className="m-0 text-sm text-texte-discret">Ce modèle n'a pas l'outil Tâches : ajoute-le depuis la page v1 du modèle pour y poser des listes.</p>
      </section>
    );
  }
  return (
    <section aria-labelledby="modele-listes" className="flex flex-col gap-4">
      <h2 id="modele-listes" tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
        Listes de tâches <span className="font-normal text-texte-discret">({m.listes.length})</span>
      </h2>
      <NewList todosetId={m.todoset_id} announce={announce} />
      {m.listes.length === 0 ? (
        <p className={`${cardClass} m-0 px-4 py-3 text-sm text-texte-discret`}>Aucune liste pour l'instant. Crée la première.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-4 p-0">
          {m.listes.map((l) => (
            <List key={l.id} liste={l} announce={announce} />
          ))}
        </ul>
      )}
    </section>
  );
}

function NewList({ todosetId, announce }: { todosetId: number; announce: (t: string) => void }) {
  const id = useId();
  const add = useAddListToTemplate();
  const [title, setTitle] = useState("");
  const [error, setError] = useState<string | null>(null);
  const fieldRef = useRef<HTMLInputElement>(null);
  useEffect(() => {
    if (error) fieldRef.current?.focus();
  }, [error]);

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (add.isPending) return;
    if (!title.trim()) {
      setError("Donne un nom à la liste.");
      return;
    }
    setError(null);
    add.mutate(
      { todosetId, title: title.trim() },
      {
        onSuccess: () => {
          announce(`Liste « ${title.trim()} » ajoutée.`);
          setTitle("");
          fieldRef.current?.focus();
        },
        onError: (x) => setError(`Liste pas ajoutée : ${reason(x, "réessaie.")}`),
      },
    );
  };

  return (
    <form noValidate onSubmit={send} aria-label="Nouvelle liste" className="flex flex-wrap items-end gap-2">
      <div className="flex min-w-0 max-w-md flex-1 basis-60 flex-col gap-1">
        <label htmlFor={`${id}-titre`} className={labelClass}>
          Nom de la nouvelle liste
        </label>
        <input
          id={`${id}-titre`}
          ref={fieldRef}
          value={title}
          onChange={(e) => setTitle(e.target.value)}
          aria-invalid={error ? true : undefined}
          aria-describedby={error ? `${id}-erreur` : undefined}
          className={fieldClass}
        />
        {error && (
          <p id={`${id}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
            {error}
          </p>
        )}
      </div>
      <button type="submit" aria-disabled={add.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
        Nouvelle liste
      </button>
    </form>
  );
}

function List({ liste: list, announce }: { liste: TemplateList; announce: (t: string) => void }) {
  const id = useId();
  const add = useAddTaskToTemplate();
  const [title, setTitle] = useState("");
  const [error, setError] = useState<string | null>(null);
  const fieldRef = useRef<HTMLInputElement>(null);
  useEffect(() => {
    if (error) fieldRef.current?.focus();
  }, [error]);

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (add.isPending) return;
    if (!title.trim()) {
      setError("Donne un titre à la tâche.");
      return;
    }
    setError(null);
    add.mutate(
      { listeId: list.id, title: title.trim() },
      {
        onSuccess: () => {
          announce(`Tâche « ${title.trim()} » ajoutée à ${list.title}.`);
          setTitle("");
          fieldRef.current?.focus();
        },
        onError: (x) => setError(`Tâche pas ajoutée : ${reason(x, "réessaie.")}`),
      },
    );
  };

  return (
    <li className={`${cardClass} flex flex-col gap-3 p-4`} aria-labelledby={`${id}-nom`}>
      <h3 id={`${id}-nom`} className="m-0 break-words text-base font-bold text-encre">
        {list.title}
      </h3>
      {list.todos.length === 0 ? (
        <p className="m-0 text-sm text-texte-discret">Aucune tâche dans cette liste.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-1 p-0">
          {list.todos.map((t) => (
            <li key={t.id} className="text-[15px] text-encre">
              {t.title}
            </li>
          ))}
        </ul>
      )}
      <form noValidate onSubmit={send} aria-label={`Ajouter une tâche à ${list.title}`} className="flex flex-wrap items-end gap-2">
        <div className="flex min-w-0 flex-1 basis-60 flex-col gap-1">
          <label htmlFor={`${id}-titre`} className={labelClass}>
            Nouvelle tâche
          </label>
          <input
            id={`${id}-titre`}
            ref={fieldRef}
            value={title}
            onChange={(e) => setTitle(e.target.value)}
            aria-invalid={error ? true : undefined}
            aria-describedby={error ? `${id}-erreur` : undefined}
            className={fieldClass}
          />
          {error && (
            <p id={`${id}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
              {error}
            </p>
          )}
        </div>
        <button type="submit" aria-disabled={add.isPending || undefined} className={`${buttonClass} bg-white text-encre ring-1 ring-inset ring-prune/40 aria-disabled:opacity-60`}>
          Ajouter la tâche
        </button>
      </form>
    </li>
  );
}

