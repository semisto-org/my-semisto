import { useEffect, useRef, useState, type ReactNode } from "react";
import {
  useArchiveProject,
  useUnarchiveProject,
  useProjectSettings,
  useSettleProject,
  useSetProjectRole,
  type ProjectRole,
  type ArchiveProject,
  type HubProject,
  type ProjectSetting,
} from "../../api/hubSettingsScreens";
import { ApiError } from "../../api/client";
import { AppLink } from "../academy/AcademyLayout";
import { buttonClass, SettingsFrame, cardClass, field as fieldClass, label as labelClass, focus, subtleLink as subtleLinkClass, reason, useHubAdmin, useFocusAfter, useRefusal } from "./SettingsLayout";

// « Projets du hub », d'après l'écran v1 `/hub_settings/projects` : qui a accès
// à quoi, sans ouvrir les projets un par un. En haut les projets ouverts à tout
// le hub, puis ceux sur invitation, en bas les archivés. Les réglages qui tiennent
// en un geste (accès, veille de Nova, suivi du temps, mise en avant) se basculent
// ici ; le reste mène aux réglages du projet. Jamais les modèles. Admins du hub.

// C0: a member's role in a project, as the screen names it.
const PROJECT_ROLE_LABELS: Record<ProjectRole, string> = { admin: "Admin du projet", member: "Membre" };
const LAST_PROJECT_ADMIN = "c'est le dernier admin de ce projet : nomme d'abord quelqu'un d'autre admin du projet.";

const withoutAccents = (t: string) => t.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();
const members = (n: number) => (n === 0 ? "Personne" : n === 1 ? "1 membre" : `${n} membres`);

export function HubProjects() {
  const admin = useHubAdmin();
  const query = useProjectSettings(admin === true);
  const [announcement, setAnnouncement] = useState("");
  const [search, setSearch] = useState("");

  return (
    <SettingsFrame title="Projets du hub" screen="projets" admin={admin} query={query}>
      {(d) => {
        const q = withoutAccents(search.trim());
        const guard = <T extends { name: string; pole: string | null }>(ps: T[]) =>
          q ? ps.filter((p) => withoutAccents(`${p.name} ${p.pole ?? ""}`).includes(q)) : ps;
        const open = guard(d.opened);
        const invitation = guard(d.invitation);
        const archives = guard(d.archives);
        const total = d.opened.length + d.invitation.length;
        return (
          <>
            <p role="status" className="m-0 font-bold text-encre empty:sr-only">
              {announcement}
            </p>
            <p className="m-0 text-sm text-texte-discret">
              {total === 1 ? "1 projet" : `${total} projets`}. Qui a accès à quoi, et les réglages de chaque projet. Clique sur un réglage pour l'activer
              ou le couper ; pour changer l'équipe, ouvre le projet.
            </p>
            <div className="flex max-w-md flex-col gap-1">
              <label htmlFor="projets-recherche" className={labelClass}>
                Chercher un projet
              </label>
              <input
                id="projets-recherche"
                type="search"
                value={search}
                onChange={(e) => setSearch(e.target.value)}
                aria-describedby="projets-recherche-compte"
                className={fieldClass}
              />
              <span id="projets-recherche-compte" className="text-sm text-texte-discret" aria-live="polite">
                {q ? `${open.length + invitation.length + archives.length} projet(s) trouvé(s)` : ""}
              </span>
            </div>
            <Section id="projets-ouverts" title="Ouverts à tout le hub" help="Tous les membres du hub y ont accès, sans invitation." account={open.length}>
              {open.map((p, i) => (
                <ProjectCard key={p.id} project={p} neighbour={open[i + 1] ?? open[i - 1]} section="projets-ouverts" announce={setAnnouncement} />
              ))}
            </Section>
            <Section id="projets-invitation" title="Sur invitation" help="Seuls les membres invités y ont accès." account={invitation.length}>
              {invitation.map((p, i) => (
                <ProjectCard key={p.id} project={p} neighbour={invitation[i + 1] ?? invitation[i - 1]} section="projets-invitation" announce={setAnnouncement} />
              ))}
            </Section>
            <Section
              id="projets-archives"
              title="Archivés"
              help="Sortis de l'accueil, leur contenu reste consultable. Désarchiver les remet en circulation."
              account={archives.length}
              empty="Aucun projet archivé."
            >
              {archives.map((p, i) => (
                <ArchiveRow key={p.id} project={p} neighbour={archives[i + 1] ?? archives[i - 1]} announce={setAnnouncement} />
              ))}
            </Section>
          </>
        );
      }}
    </SettingsFrame>
  );
}

function Section({ id, title, help, account, empty = "Aucun projet ici.", children }: { id: string; title: string; help: string; account: number; empty?: string; children: ReactNode }) {
  return (
    <section aria-labelledby={id} className="flex flex-col gap-3">
      <div className="flex flex-col gap-1">
        <h2 id={id} tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
          {title} <span className="font-normal text-texte-discret">({account})</span>
        </h2>
        <p className="m-0 text-sm text-texte-discret">{help}</p>
      </div>
      {account === 0 ? <p className={`${cardClass} m-0 px-4 py-3 text-sm text-texte-discret`}>{empty}</p> : <ul className="m-0 flex list-none flex-col gap-3 p-0">{children}</ul>}
    </section>
  );
}

function ProjectCard({ project, neighbour, section, announce }: { project: HubProject; neighbour?: HubProject; section: string; announce: (t: string) => void }) {
  const settle = useSettleProject();
  const archive = useArchiveProject();
  const setProjectRole = useSetProjectRole();
  const [confirm, setConfirm] = useState(false);
  const question = useRef<HTMLParagraphElement>(null);
  const idT = `projet-${project.id}-titre`;
  const refusal = useRefusal(`projet-${project.id}-erreur`);
  const open = project.access === "all_access";
  useEffect(() => {
    if (confirm) question.current?.focus();
  }, [confirm]);

  // Après la liste relue (mutateAsync attend la relecture), le focus revient au même bouton : le
  // projet a pu changer de section, donc de composant, et seul un appel au document le retrouve.
  const afterReview = (what: string) => requestAnimationFrame(() => document.getElementById(`projet-${project.id}-${what}`)?.focus());
  // Un geste local (annuler) : le bouton réapparaît au rendu suivant, effet post-commit.
  const returnFocus = useFocusAfter();
  const back = (what: string) => returnFocus(`projet-${project.id}-${what}`);

  const toggle = (what: string, setting: ProjectSetting, says: string) => {
    if (settle.isPending) return;
    refusal.set(null);
    announce("");
    settle.mutateAsync({ id: project.id, ...setting }).then(
      () => {
        announce(says);
        afterReview(what);
      },
      (x) => {
        refusal.set(`Rien n'a changé : ${reason(x, "réessaie.")}`);
      },
    );
  };

  const changeRole = (userId: number, name: string, role: ProjectRole) => {
    if (setProjectRole.isPending) return;
    refusal.set(null);
    announce("");
    setProjectRole.mutateAsync({ projectId: project.id, userId, role }).then(
      () => {
        announce(`${name} : ${PROJECT_ROLE_LABELS[role]} de « ${project.name} ».`);
        afterReview(`role-${userId}`);
      },
      (x) => refusal.set(`Rôle inchangé : ${x instanceof ApiError && x.code === "last_project_admin" ? LAST_PROJECT_ADMIN : reason(x, "réessaie.")}`),
    );
  };

  const launchArchive = () => {
    if (archive.isPending) return;
    refusal.set(null);
    announce("");
    archive.mutateAsync(project.id).then(
      () => {
        announce(`« ${project.name} » est archivé. Il se désarchive en bas de cette page.`);
        requestAnimationFrame(() => ((neighbour && document.getElementById(`projet-${neighbour.id}-titre`)) ?? document.getElementById(section))?.focus());
      },
      (x) => {
        setConfirm(false);
        refusal.set(`Pas archivé : ${reason(x, "réessaie.")}`);
      },
    );
  };

  const settings: { key: string; label: string; active: boolean; setting: ProjectSetting }[] = [
    { key: "nova", label: "Veille de Nova", active: project.nova_watch, setting: { nova_watch: !project.nova_watch } },
    { key: "temps", label: "Suivi du temps", active: project.time_tracking, setting: { time_tracking_enabled: !project.time_tracking } },
  ];
  if (project.featured !== null) {
    settings.push({ key: "avant", label: "Mis en avant sur l'accueil", active: project.featured, setting: { featured: !project.featured } });
  }

  return (
    <li className={`${cardClass} flex flex-col gap-3 p-4 sm:p-5`} aria-labelledby={idT}>
      <div className="flex flex-wrap items-start justify-between gap-2">
        <div className="flex min-w-0 flex-1 basis-56 flex-col">
          <h3 id={idT} tabIndex={-1} className="m-0 break-words text-lg font-bold focus:outline-none">
            <AppLink url={project.page} className={`inline-flex min-h-11 min-w-11 items-center text-encre underline ${focus}`}>
              {project.name}
            </AppLink>
          </h3>
          {project.pole && <span className="text-sm text-texte-discret">Pôle : {project.pole}</span>}
        </div>
        <span className="flex flex-wrap items-center gap-2 text-sm">
          <span className={`rounded-full px-2 font-bold ${open ? "bg-tuile-pousse text-ton-succes" : "bg-tuile-ble text-ton-attention"}`}>
            {open ? "Ouvert à tout le hub" : "Sur invitation"}
          </span>
          <span className="text-texte-discret">{members(project.members.length)}</span>
        </span>
      </div>
      {project.members.length > 0 && (
        <ul aria-label={`Membres de ${project.name}`} className="m-0 flex list-none flex-wrap gap-1.5 p-0">
          {project.members.map((m) => (
            <li key={m.id} className="flex items-center gap-1.5 rounded-full bg-fond-vide py-0.5 pl-2.5 pr-1 text-sm text-encre">
              <span>{m.name}</span>
              <label htmlFor={`projet-${project.id}-role-${m.id}`} className="sr-only">
                Rôle de {m.name} dans {project.name}
              </label>
              <select
                id={`projet-${project.id}-role-${m.id}`}
                value={m.role}
                aria-disabled={setProjectRole.isPending || undefined}
                onChange={(e) => changeRole(m.id, m.name, e.target.value as ProjectRole)}
                className={`${fieldClass} min-h-11 w-auto py-0 text-sm`}
                data-testid="project-role"
              >
                <option value="member">{PROJECT_ROLE_LABELS.member}</option>
                <option value="admin">{PROJECT_ROLE_LABELS.admin}</option>
              </select>
            </li>
          ))}
        </ul>
      )}
      <div role="group" aria-label={`Réglages de ${project.name}`} className="flex flex-wrap items-center gap-2">
        {settings.map((r) => (
          <button
            key={r.key}
            id={`projet-${project.id}-${r.key}`}
            type="button"
            aria-pressed={r.active}
            aria-disabled={settle.isPending || undefined}
            onClick={() => toggle(r.key, r.setting, `${r.label} ${r.active ? "coupé" : "activé"} pour « ${project.name} ».`)}
            className={`${buttonClass} border px-3 text-sm ${r.active ? "border-prune bg-encre text-white" : "border-encre/10 text-encre-douce hover:bg-survol-liste"} aria-disabled:opacity-60`}
          >
            {r.active && <span aria-hidden="true">✓ </span>}
            {r.label}
          </button>
        ))}
        <button
          id={`projet-${project.id}-acces`}
          type="button"
          aria-disabled={settle.isPending || undefined}
          onClick={() =>
            toggle(
              "acces",
              { access: open ? "invite_only" : "all_access" },
              open ? `« ${project.name} » passe sur invitation.` : `« ${project.name} » est ouvert à tout le hub.`,
            )
          }
          className={`${buttonClass} border border-encre/10 px-3 text-sm text-encre hover:bg-survol-liste aria-disabled:opacity-60`}
        >
          {open ? "Passer sur invitation" : "Ouvrir à tout le hub"}
        </button>
        <AppLink url={project.settings_url} className={`${subtleLinkClass} px-2 font-bold text-prune`}>
          Réglages du projet
        </AppLink>
        {project.archivable && !confirm && (
          <button
            id={`projet-${project.id}-archiver`}
            type="button"
            onClick={() => setConfirm(true)}
            aria-label={`Archiver ${project.name}`}
            className={`${buttonClass} px-3 text-sm text-alerte hover:bg-tuile-rose sm:ml-auto`}
          >
            Archiver
          </button>
        )}
      </div>
      {confirm && (
        <div className="flex flex-wrap items-center gap-3 rounded-xl bg-fond-vide p-3">
          <p ref={question} tabIndex={-1} className="m-0 basis-full text-sm font-bold text-encre focus:outline-none">
            Archiver « {project.name} » ? Il quitte l'accueil de tout le hub, et se désarchive d'ici.
          </p>
          <button type="button" onClick={launchArchive} aria-disabled={archive.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
            {archive.isPending ? "Archivage…" : "Archiver le projet"}
          </button>
          <button
            type="button"
            onClick={() => {
              setConfirm(false);
              back("archiver");
            }}
            className={subtleLinkClass}
          >
            Annuler
          </button>
        </div>
      )}
      {refusal.message}
    </li>
  );
}

function ArchiveRow({ project, neighbour, announce }: { project: ArchiveProject; neighbour?: ArchiveProject; announce: (t: string) => void }) {
  const unarchive = useUnarchiveProject();
  const refusal = useRefusal(`archive-${project.id}-erreur`);

  const launch = () => {
    if (unarchive.isPending) return;
    refusal.set(null);
    announce("");
    unarchive.mutateAsync(project.id).then(
      () => {
        announce(`« ${project.name} » est de nouveau actif.`);
        // Le projet revient dans sa section : le focus le suit.
        requestAnimationFrame(() =>
          (document.getElementById(`projet-${project.id}-titre`) ?? (neighbour && document.getElementById(`archive-${neighbour.id}-desarchiver`)) ?? document.getElementById("projets-archives"))?.focus(),
        );
      },
      (x) => refusal.set(`Pas désarchivé : ${reason(x, "réessaie.")}`),
    );
  };

  return (
    <li className={`${cardClass} flex flex-col gap-2 px-4 py-2`}>
      <div className="flex flex-wrap items-center justify-between gap-2">
        <span className="flex min-w-0 flex-col">
          <AppLink url={project.page} className={`inline-flex min-h-11 items-center break-words text-encre underline ${focus}`}>
            {project.name}
          </AppLink>
          {project.pole && <span className="text-sm text-texte-discret">Pôle : {project.pole}</span>}
        </span>
        <button
          id={`archive-${project.id}-desarchiver`}
          type="button"
          onClick={launch}
          aria-disabled={unarchive.isPending || undefined}
          aria-label={`Désarchiver ${project.name}`}
          className={`${buttonClass} border border-encre/10 px-3 text-sm text-encre hover:bg-survol-liste aria-disabled:opacity-60`}
        >
          {unarchive.isPending ? "Envoi…" : "Désarchiver"}
        </button>
      </div>
      {refusal.message}
    </li>
  );
}
