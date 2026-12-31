import { useEffect, useRef, useState, type FormEvent } from "react";
import { useNavigate } from "react-router";
import {
  useArchiveTemplate,
  useCreateTemplate,
  useDuplicateTemplate,
  useDiscardTemplate,
  useProjectFromTemplate,
  useTemplateSettings,
  useRenameTemplate,
  useRestoreTemplate,
  type ProjectTemplate,
} from "../../api/hubSettingsScreens";
import { AppLink } from "../academy/AcademyLayout";
import { buttonClass, SettingsFrame, cardClass, field as fieldClass, label as labelClass, focus, subtleLink as subtleLinkClass, reason, useHubAdmin, useFocusAfter, useRefusal } from "./SettingsLayout";

// Les Modèles de projet, d'après les écrans v1 `/hub_settings/templates` et
// `/hub_settings/templates/archived` : la grille des modèles actifs (filtrable),
// un projet lancé depuis l'un d'eux, renommer, dupliquer, archiver, mettre à la
// corbeille (restaurable depuis la corbeille du hub) ; en bas, les archivés, qui
// se restaurent. Admins du hub.

const withoutAccents = (t: string) => t.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();

export function Templates() {
  const admin = useHubAdmin();
  const query = useTemplateSettings(admin === true);
  const [announcement, setAnnouncement] = useState("");
  const [filter, setFilter] = useState("");

  return (
    <SettingsFrame title="Modèles de projet" screen="modeles" admin={admin} query={query}>
      {(d) => {
        const q = withoutAccents(filter.trim());
        const templates = q ? d.templates.filter((m) => withoutAccents(m.name).includes(q)) : d.templates;
        return (
          <>
            <p role="status" className="m-0 font-bold text-encre empty:sr-only">
              {announcement}
            </p>
            <p className="m-0 text-sm text-texte-discret">Crée des modèles réutilisables et lance de nouveaux projets à partir d'eux.</p>
            <NewTemplate announce={setAnnouncement} />
            <section aria-labelledby="modeles-liste" className="flex flex-col gap-3">
              <h2 id="modeles-liste" tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
                Modèles actifs <span className="font-normal text-texte-discret">({d.templates.length})</span>
              </h2>
              <div className="flex max-w-md flex-col gap-1">
                <label htmlFor="modeles-filtre" className={labelClass}>
                  Filtrer les modèles
                </label>
                <input id="modeles-filtre" type="search" value={filter} onChange={(e) => setFilter(e.target.value)} className={fieldClass} />
              </div>
              {d.templates.length === 0 ? (
                <p className={`${cardClass} m-0 px-4 py-3 text-sm text-texte-discret`}>Aucun modèle pour l'instant. Crée le premier.</p>
              ) : templates.length === 0 ? (
                <p role="status" className="m-0 text-sm text-texte-discret">
                  Aucun modèle ne correspond au filtre.
                </p>
              ) : (
                <ul className="m-0 grid list-none gap-4 p-0 [grid-template-columns:repeat(auto-fill,minmax(min(100%,300px),1fr))]">
                  {templates.map((m, i) => (
                    <TemplateCard key={m.id} template={m} neighbour={templates[i + 1] ?? templates[i - 1]} announce={setAnnouncement} />
                  ))}
                </ul>
              )}
            </section>
            <Archives archives={d.archives} announce={setAnnouncement} />
          </>
        );
      }}
    </SettingsFrame>
  );
}

function NewTemplate({ announce }: { announce: (t: string) => void }) {
  const create = useCreateTemplate();
  const [name, setName] = useState("");
  const refusal = useRefusal("modele-nouveau-erreur");

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (create.isPending) return;
    const n = name.trim();
    if (!n) {
      refusal.set("Nom du modèle : à remplir.", "modele-nouveau-nom");
      return;
    }
    refusal.set(null);
    announce("");
    create.mutateAsync(n).then(
      (r) => {
        setName("");
        announce(`Modèle « ${n} » créé.`);
        requestAnimationFrame(() => document.getElementById(`modele-${r.template.id}-titre`)?.focus());
      },
      (x) => refusal.set(`Pas créé : ${reason(x, "réessaie.")}`),
    );
  };

  return (
    <section aria-labelledby="modele-nouveau" className={`${cardClass} p-4 sm:p-5`}>
      <h2 id="modele-nouveau" className="m-0 mb-3 text-lg font-bold text-encre">
        Nouveau modèle
      </h2>
      <form onSubmit={send} noValidate aria-labelledby="modele-nouveau" className="flex flex-wrap items-end gap-3">
        <div className="flex min-w-0 flex-1 basis-60 flex-col gap-1">
          <label htmlFor="modele-nouveau-nom" className={labelClass}>
            Nom du modèle
          </label>
          <input
            id="modele-nouveau-nom"
            value={name}
            aria-required="true"
            onChange={(e) => {
              setName(e.target.value);
              if (refusal.faulty("modele-nouveau-nom")) refusal.set(null);
            }}
            {...refusal.mark("modele-nouveau-nom")}
            className={fieldClass}
          />
        </div>
        <button type="submit" aria-disabled={create.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {create.isPending ? "Création…" : "Créer le modèle"}
        </button>
        {refusal.message}
      </form>
    </section>
  );
}

function TemplateCard({ template, neighbour, announce }: { template: ProjectTemplate; neighbour?: ProjectTemplate; announce: (t: string) => void }) {
  const rename = useRenameTemplate();
  const duplicate = useDuplicateTemplate();
  const archiveIt = useArchiveTemplate();
  const discard = useDiscardTemplate();
  const launch = useProjectFromTemplate();
  const navigate = useNavigate();
  const [mode, setMode] = useState<"lecture" | "renommer" | "archiver" | "jeter">("lecture");
  const [name, setName] = useState(template.name);
  const [projectName, setProjectName] = useState("");
  const question = useRef<HTMLParagraphElement>(null);
  const idT = `modele-${template.id}-titre`;
  const nameId = `modele-${template.id}-nom`;
  const refusal = useRefusal(`modele-${template.id}-erreur`);
  useEffect(() => {
    if (mode === "renommer") document.getElementById(nameId)?.focus();
    if (mode === "archiver" || mode === "jeter") question.current?.focus();
  }, [mode, nameId]);

  const returnFocus = useFocusAfter();
  const back = (what: string) => returnFocus(`modele-${template.id}-${what}`);
  const afterDeparture = () =>
    requestAnimationFrame(() => ((neighbour && document.getElementById(`modele-${neighbour.id}-titre`)) ?? document.getElementById("modeles-liste"))?.focus());

  const sendName = (e: FormEvent) => {
    e.preventDefault();
    if (rename.isPending) return;
    const n = name.trim();
    if (!n) {
      refusal.set("Nom du modèle : à remplir.", nameId);
      return;
    }
    refusal.set(null);
    announce("");
    rename.mutate(
      { id: template.id, name: n },
      {
        onSuccess: () => {
          setMode("lecture");
          announce(`Modèle renommé en « ${n} ».`);
          back("renommer");
        },
        onError: (x) => refusal.set(`Pas renommé : ${reason(x, "réessaie.")}`),
      },
    );
  };

  const launchDuplication = () => {
    if (duplicate.isPending) return;
    refusal.set(null);
    announce("");
    duplicate.mutateAsync(template.id).then(
      (r) => {
        announce(`Modèle « ${template.name} » dupliqué.`);
        requestAnimationFrame(() => document.getElementById(`modele-${r.template.id}-titre`)?.focus());
      },
      (x) => refusal.set(`Pas dupliqué : ${reason(x, "réessaie.")}`),
    );
  };

  const confirmDeparture = () => {
    const action = mode === "archiver" ? archiveIt : discard;
    if (action.isPending) return;
    refusal.set(null);
    announce("");
    const archive = mode === "archiver";
    action.mutateAsync(template.id).then(
      () => {
        announce(archive ? `Modèle « ${template.name} » archivé.` : `Modèle « ${template.name} » mis à la corbeille. Il se restaure depuis la corbeille du hub.`);
        afterDeparture();
      },
      (x) => {
        setMode("lecture");
        refusal.set(`${archive ? "Pas archivé" : "Pas mis à la corbeille"} : ${reason(x, "réessaie.")}`);
      },
    );
  };

  const createProject = (e: FormEvent) => {
    e.preventDefault();
    if (launch.isPending) return;
    refusal.set(null);
    announce("");
    launch.mutate(
      { template_id: template.id, name: projectName.trim() },
      {
        onSuccess: (r) => navigate(`/projects/${r.project.id}`),
        onError: (x) => refusal.set(`Projet pas créé : ${reason(x, "réessaie.")}`),
      },
    );
  };

  return (
    <li className={`${cardClass} flex flex-col gap-3 p-4`} aria-labelledby={idT}>
      <div className="flex flex-col gap-1">
        <h3 id={idT} tabIndex={-1} className="m-0 break-words text-lg font-bold focus:outline-none">
          <AppLink url={template.page} className={`inline-flex min-h-11 min-w-11 items-center text-encre underline ${focus}`}>
            {template.name}
          </AppLink>
        </h3>
        {template.tools.length > 0 && <p className="m-0 text-sm text-texte-discret">Outils : {template.tools.join(", ")}</p>}
      </div>

      {mode === "renommer" ? (
        <form onSubmit={sendName} noValidate aria-label={`Renommer ${template.name}`} className="flex flex-wrap items-end gap-2">
          <div className="flex min-w-0 flex-1 basis-40 flex-col gap-1">
            <label htmlFor={nameId} className={labelClass}>
              Nouveau nom
            </label>
            <input
              id={nameId}
              value={name}
              onChange={(e) => {
                setName(e.target.value);
                if (refusal.faulty(nameId)) refusal.set(null);
              }}
              {...refusal.mark(nameId)}
              className={fieldClass}
            />
          </div>
          <button type="submit" aria-disabled={rename.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
            Enregistrer
          </button>
          <button
            type="button"
            onClick={() => {
              refusal.set(null);
              setName(template.name);
              setMode("lecture");
              back("renommer");
            }}
            className={subtleLinkClass}
          >
            Annuler
          </button>
        </form>
      ) : (
        <div className="flex flex-wrap items-center gap-1">
          <button id={`modele-${template.id}-renommer`} type="button" onClick={() => setMode("renommer")} aria-label={`Renommer ${template.name}`} className={`${buttonClass} px-3 text-prune hover:bg-survol-liste`}>
            Renommer
          </button>
          <button
            type="button"
            onClick={launchDuplication}
            aria-disabled={duplicate.isPending || undefined}
            aria-label={`Dupliquer ${template.name}`}
            className={`${buttonClass} px-3 text-prune hover:bg-survol-liste aria-disabled:opacity-60`}
          >
            {duplicate.isPending ? "Duplication…" : "Dupliquer"}
          </button>
          {mode === "lecture" && (
            <>
              <button id={`modele-${template.id}-archiver`} type="button" onClick={() => setMode("archiver")} aria-label={`Archiver ${template.name}`} className={`${buttonClass} px-3 text-encre-douce hover:bg-survol-liste`}>
                Archiver
              </button>
              <button
                id={`modele-${template.id}-jeter`}
                type="button"
                onClick={() => setMode("jeter")}
                aria-label={`Mettre ${template.name} à la corbeille`}
                className={`${buttonClass} px-3 text-alerte hover:bg-tuile-rose`}
              >
                Mettre à la corbeille
              </button>
            </>
          )}
        </div>
      )}

      {(mode === "archiver" || mode === "jeter") && (
        <div className="flex flex-wrap items-center gap-3 rounded-xl bg-fond-vide p-3">
          <p ref={question} tabIndex={-1} className="m-0 basis-full text-sm font-bold text-encre focus:outline-none">
            {mode === "archiver"
              ? "Archiver ce modèle ? Il sortira de la liste et de « Créer depuis un modèle »."
              : "Mettre ce modèle à la corbeille ? Il se restaure depuis la corbeille du hub."}
          </p>
          <button
            type="button"
            onClick={confirmDeparture}
            aria-disabled={archiveIt.isPending || discard.isPending || undefined}
            className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}
          >
            {mode === "archiver" ? "Archiver le modèle" : "Mettre à la corbeille"}
          </button>
          <button
            type="button"
            onClick={() => {
              const what = mode;
              setMode("lecture");
              back(what);
            }}
            className={subtleLinkClass}
          >
            Annuler
          </button>
        </div>
      )}

      <form onSubmit={createProject} noValidate aria-label={`Lancer un projet depuis ${template.name}`} className="mt-auto flex flex-wrap items-end gap-2 border-t border-encre/10 pt-3">
        <div className="flex min-w-0 flex-1 basis-40 flex-col gap-1">
          <label htmlFor={`modele-${template.id}-projet`} className={labelClass}>
            Nom du nouveau projet
          </label>
          <input
            id={`modele-${template.id}-projet`}
            value={projectName}
            onChange={(e) => setProjectName(e.target.value)}
            placeholder={`${template.name} (copie)`}
            className={fieldClass}
          />
        </div>
        <button type="submit" aria-disabled={launch.isPending || undefined} className={`${buttonClass} border border-encre/10 text-prune hover:bg-survol-liste aria-disabled:opacity-60`}>
          {launch.isPending ? "Création…" : "Lancer le projet"}
        </button>
      </form>
      {refusal.message}
    </li>
  );
}

function Archives({ archives, announce }: { archives: ProjectTemplate[]; announce: (t: string) => void }) {
  return (
    <section aria-labelledby="modeles-archives" className="flex flex-col gap-3">
      <div className="flex flex-col gap-1">
        <h2 id="modeles-archives" tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
          Modèles archivés <span className="font-normal text-texte-discret">({archives.length})</span>
        </h2>
        <p className="m-0 text-sm text-texte-discret">Les modèles archivés n'apparaissent plus dans la liste ni dans « Créer depuis un modèle ».</p>
      </div>
      {archives.length === 0 ? (
        <p className={`${cardClass} m-0 px-4 py-3 text-sm text-texte-discret`}>Aucun modèle archivé.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0">
          {archives.map((m, i) => (
            <ArchiveRow key={m.id} template={m} neighbour={archives[i + 1] ?? archives[i - 1]} announce={announce} />
          ))}
        </ul>
      )}
    </section>
  );
}

function ArchiveRow({ template, neighbour, announce }: { template: ProjectTemplate; neighbour?: ProjectTemplate; announce: (t: string) => void }) {
  const restore = useRestoreTemplate();
  const refusal = useRefusal(`archive-${template.id}-erreur`);
  const launch = () => {
    if (restore.isPending) return;
    refusal.set(null);
    announce("");
    restore.mutateAsync(template.id).then(
      () => {
        announce(`Modèle « ${template.name} » restauré.`);
        requestAnimationFrame(() =>
          (document.getElementById(`modele-${template.id}-titre`) ?? (neighbour && document.getElementById(`archive-${neighbour.id}-restaurer`)) ?? document.getElementById("modeles-archives"))?.focus(),
        );
      },
      (x) => refusal.set(`Pas restauré : ${reason(x, "réessaie.")}`),
    );
  };
  return (
    <li className={`${cardClass} flex flex-col gap-2 px-4 py-2`}>
      <div className="flex flex-wrap items-center justify-between gap-2">
        <span className="min-w-0 break-words text-encre">{template.name}</span>
        <button
          id={`archive-${template.id}-restaurer`}
          type="button"
          onClick={launch}
          aria-disabled={restore.isPending || undefined}
          aria-label={`Restaurer ${template.name}`}
          className={`${buttonClass} border border-encre/10 px-3 text-sm text-encre hover:bg-survol-liste aria-disabled:opacity-60`}
        >
          {restore.isPending ? "Envoi…" : "Restaurer"}
        </button>
      </div>
      {refusal.message}
    </li>
  );
}
