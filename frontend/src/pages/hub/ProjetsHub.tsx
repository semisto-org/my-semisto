import { useEffect, useRef, useState, type ReactNode } from "react";
import {
  useArchiverProjet,
  useDesarchiverProjet,
  useReglagesProjets,
  useReglerProjet,
  useSetProjectRole,
  type ProjectRole,
  type ProjetArchive,
  type ProjetHub,
  type ReglageProjet,
} from "../../api/hubReglages";
import { ApiError } from "../../api/client";
import { Lien } from "../academy/CadreAcademy";
import { bouton, CadreReglages, carte, champ, etiquette, focus, lienDiscret, raison, useAdminDuHub, useFocusApres, useRefus } from "./CadreReglages";

// « Projets du hub », d'après l'écran v1 `/hub_settings/projects` : qui a accès
// à quoi, sans ouvrir les projets un par un. En haut les projets ouverts à tout
// le hub, puis ceux sur invitation, en bas les archivés. Les réglages qui tiennent
// en un geste (accès, veille de Nova, suivi du temps, mise en avant) se basculent
// ici ; le reste mène aux réglages du projet. Jamais les modèles. Admins du hub.

// C0: a member's role in a project, as the screen names it.
const PROJECT_ROLE_LABELS: Record<ProjectRole, string> = { admin: "Admin du projet", member: "Membre" };
const LAST_PROJECT_ADMIN = "c'est le dernier admin de ce projet : nomme d'abord quelqu'un d'autre admin du projet.";

const sansAccents = (t: string) => t.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();
const membres = (n: number) => (n === 0 ? "Personne" : n === 1 ? "1 membre" : `${n} membres`);

export function ProjetsHub() {
  const admin = useAdminDuHub();
  const requete = useReglagesProjets(admin === true);
  const [annonce, setAnnonce] = useState("");
  const [recherche, setRecherche] = useState("");

  return (
    <CadreReglages titre="Projets du hub" ecran="projets" admin={admin} requete={requete}>
      {(d) => {
        const q = sansAccents(recherche.trim());
        const garde = <T extends { nom: string; pole: string | null }>(ps: T[]) =>
          q ? ps.filter((p) => sansAccents(`${p.nom} ${p.pole ?? ""}`).includes(q)) : ps;
        const ouverts = garde(d.ouverts);
        const invitation = garde(d.invitation);
        const archives = garde(d.archives);
        const total = d.ouverts.length + d.invitation.length;
        return (
          <>
            <p role="status" className="m-0 font-bold text-encre empty:sr-only">
              {annonce}
            </p>
            <p className="m-0 text-sm text-texte-discret">
              {total === 1 ? "1 projet" : `${total} projets`}. Qui a accès à quoi, et les réglages de chaque projet. Clique sur un réglage pour l'activer
              ou le couper ; pour changer l'équipe, ouvre le projet.
            </p>
            <div className="flex max-w-md flex-col gap-1">
              <label htmlFor="projets-recherche" className={etiquette}>
                Chercher un projet
              </label>
              <input
                id="projets-recherche"
                type="search"
                value={recherche}
                onChange={(e) => setRecherche(e.target.value)}
                aria-describedby="projets-recherche-compte"
                className={champ}
              />
              <span id="projets-recherche-compte" className="text-sm text-texte-discret" aria-live="polite">
                {q ? `${ouverts.length + invitation.length + archives.length} projet(s) trouvé(s)` : ""}
              </span>
            </div>
            <Section id="projets-ouverts" titre="Ouverts à tout le hub" aide="Tous les membres du hub y ont accès, sans invitation." compte={ouverts.length}>
              {ouverts.map((p, i) => (
                <CarteProjet key={p.id} projet={p} voisin={ouverts[i + 1] ?? ouverts[i - 1]} section="projets-ouverts" annoncer={setAnnonce} />
              ))}
            </Section>
            <Section id="projets-invitation" titre="Sur invitation" aide="Seuls les membres invités y ont accès." compte={invitation.length}>
              {invitation.map((p, i) => (
                <CarteProjet key={p.id} projet={p} voisin={invitation[i + 1] ?? invitation[i - 1]} section="projets-invitation" annoncer={setAnnonce} />
              ))}
            </Section>
            <Section
              id="projets-archives"
              titre="Archivés"
              aide="Sortis de l'accueil, leur contenu reste consultable. Désarchiver les remet en circulation."
              compte={archives.length}
              vide="Aucun projet archivé."
            >
              {archives.map((p, i) => (
                <LigneArchive key={p.id} projet={p} voisin={archives[i + 1] ?? archives[i - 1]} annoncer={setAnnonce} />
              ))}
            </Section>
          </>
        );
      }}
    </CadreReglages>
  );
}

function Section({ id, titre, aide, compte, vide = "Aucun projet ici.", children }: { id: string; titre: string; aide: string; compte: number; vide?: string; children: ReactNode }) {
  return (
    <section aria-labelledby={id} className="flex flex-col gap-3">
      <div className="flex flex-col gap-1">
        <h2 id={id} tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
          {titre} <span className="font-normal text-texte-discret">({compte})</span>
        </h2>
        <p className="m-0 text-sm text-texte-discret">{aide}</p>
      </div>
      {compte === 0 ? <p className={`${carte} m-0 px-4 py-3 text-sm text-texte-discret`}>{vide}</p> : <ul className="m-0 flex list-none flex-col gap-3 p-0">{children}</ul>}
    </section>
  );
}

function CarteProjet({ projet, voisin, section, annoncer }: { projet: ProjetHub; voisin?: ProjetHub; section: string; annoncer: (t: string) => void }) {
  const regler = useReglerProjet();
  const archiver = useArchiverProjet();
  const setProjectRole = useSetProjectRole();
  const [confirmer, setConfirmer] = useState(false);
  const question = useRef<HTMLParagraphElement>(null);
  const idT = `projet-${projet.id}-titre`;
  const refus = useRefus(`projet-${projet.id}-erreur`);
  const ouvert = projet.acces === "all_access";
  useEffect(() => {
    if (confirmer) question.current?.focus();
  }, [confirmer]);

  // Après la liste relue (mutateAsync attend la relecture), le focus revient au même bouton : le
  // projet a pu changer de section, donc de composant, et seul un appel au document le retrouve.
  const apresRelecture = (quoi: string) => requestAnimationFrame(() => document.getElementById(`projet-${projet.id}-${quoi}`)?.focus());
  // Un geste local (annuler) : le bouton réapparaît au rendu suivant, effet post-commit.
  const rendreFocus = useFocusApres();
  const retour = (quoi: string) => rendreFocus(`projet-${projet.id}-${quoi}`);

  const basculer = (quoi: string, reglage: ReglageProjet, dit: string) => {
    if (regler.isPending) return;
    refus.poser(null);
    annoncer("");
    regler.mutateAsync({ id: projet.id, ...reglage }).then(
      () => {
        annoncer(dit);
        apresRelecture(quoi);
      },
      (x) => {
        refus.poser(`Rien n'a changé : ${raison(x, "réessaie.")}`);
      },
    );
  };

  const changeRole = (userId: number, name: string, role: ProjectRole) => {
    if (setProjectRole.isPending) return;
    refus.poser(null);
    annoncer("");
    setProjectRole.mutateAsync({ projectId: projet.id, userId, role }).then(
      () => {
        annoncer(`${name} : ${PROJECT_ROLE_LABELS[role]} de « ${projet.nom} ».`);
        apresRelecture(`role-${userId}`);
      },
      (x) => refus.poser(`Rôle inchangé : ${x instanceof ApiError && x.code === "last_project_admin" ? LAST_PROJECT_ADMIN : raison(x, "réessaie.")}`),
    );
  };

  const lancerArchive = () => {
    if (archiver.isPending) return;
    refus.poser(null);
    annoncer("");
    archiver.mutateAsync(projet.id).then(
      () => {
        annoncer(`« ${projet.nom} » est archivé. Il se désarchive en bas de cette page.`);
        requestAnimationFrame(() => ((voisin && document.getElementById(`projet-${voisin.id}-titre`)) ?? document.getElementById(section))?.focus());
      },
      (x) => {
        setConfirmer(false);
        refus.poser(`Pas archivé : ${raison(x, "réessaie.")}`);
      },
    );
  };

  const reglages: { cle: string; libelle: string; actif: boolean; reglage: ReglageProjet }[] = [
    { cle: "nova", libelle: "Veille de Nova", actif: projet.nova_watch, reglage: { nova_watch: !projet.nova_watch } },
    { cle: "temps", libelle: "Suivi du temps", actif: projet.suivi_temps, reglage: { time_tracking_enabled: !projet.suivi_temps } },
  ];
  if (projet.mis_en_avant !== null) {
    reglages.push({ cle: "avant", libelle: "Mis en avant sur l'accueil", actif: projet.mis_en_avant, reglage: { featured: !projet.mis_en_avant } });
  }

  return (
    <li className={`${carte} flex flex-col gap-3 p-4 sm:p-5`} aria-labelledby={idT}>
      <div className="flex flex-wrap items-start justify-between gap-2">
        <div className="flex min-w-0 flex-1 basis-56 flex-col">
          <h3 id={idT} tabIndex={-1} className="m-0 break-words text-lg font-bold focus:outline-none">
            <Lien url={projet.page} className={`inline-flex min-h-11 min-w-11 items-center text-encre underline ${focus}`}>
              {projet.nom}
            </Lien>
          </h3>
          {projet.pole && <span className="text-sm text-texte-discret">Pôle : {projet.pole}</span>}
        </div>
        <span className="flex flex-wrap items-center gap-2 text-sm">
          <span className={`rounded-full px-2 font-bold ${ouvert ? "bg-tuile-pousse text-ton-succes" : "bg-tuile-ble text-ton-attention"}`}>
            {ouvert ? "Ouvert à tout le hub" : "Sur invitation"}
          </span>
          <span className="text-texte-discret">{membres(projet.membres.length)}</span>
        </span>
      </div>
      {projet.membres.length > 0 && (
        <ul aria-label={`Membres de ${projet.nom}`} className="m-0 flex list-none flex-wrap gap-1.5 p-0">
          {projet.membres.map((m) => (
            <li key={m.id} className="flex items-center gap-1.5 rounded-full bg-fond-vide py-0.5 pl-2.5 pr-1 text-sm text-encre">
              <span>{m.nom}</span>
              <label htmlFor={`projet-${projet.id}-role-${m.id}`} className="sr-only">
                Rôle de {m.nom} dans {projet.nom}
              </label>
              <select
                id={`projet-${projet.id}-role-${m.id}`}
                value={m.role}
                aria-disabled={setProjectRole.isPending || undefined}
                onChange={(e) => changeRole(m.id, m.nom, e.target.value as ProjectRole)}
                className={`${champ} min-h-11 w-auto py-0 text-sm`}
                data-testid="project-role"
              >
                <option value="member">{PROJECT_ROLE_LABELS.member}</option>
                <option value="admin">{PROJECT_ROLE_LABELS.admin}</option>
              </select>
            </li>
          ))}
        </ul>
      )}
      <div role="group" aria-label={`Réglages de ${projet.nom}`} className="flex flex-wrap items-center gap-2">
        {reglages.map((r) => (
          <button
            key={r.cle}
            id={`projet-${projet.id}-${r.cle}`}
            type="button"
            aria-pressed={r.actif}
            aria-disabled={regler.isPending || undefined}
            onClick={() => basculer(r.cle, r.reglage, `${r.libelle} ${r.actif ? "coupé" : "activé"} pour « ${projet.nom} ».`)}
            className={`${bouton} border px-3 text-sm ${r.actif ? "border-prune bg-encre text-white" : "border-encre/10 text-encre-douce hover:bg-survol-liste"} aria-disabled:opacity-60`}
          >
            {r.actif && <span aria-hidden="true">✓ </span>}
            {r.libelle}
          </button>
        ))}
        <button
          id={`projet-${projet.id}-acces`}
          type="button"
          aria-disabled={regler.isPending || undefined}
          onClick={() =>
            basculer(
              "acces",
              { access: ouvert ? "invite_only" : "all_access" },
              ouvert ? `« ${projet.nom} » passe sur invitation.` : `« ${projet.nom} » est ouvert à tout le hub.`,
            )
          }
          className={`${bouton} border border-encre/10 px-3 text-sm text-encre hover:bg-survol-liste aria-disabled:opacity-60`}
        >
          {ouvert ? "Passer sur invitation" : "Ouvrir à tout le hub"}
        </button>
        <Lien url={projet.reglages_url} className={`${lienDiscret} px-2 font-bold text-prune`}>
          Réglages du projet
        </Lien>
        {projet.archivable && !confirmer && (
          <button
            id={`projet-${projet.id}-archiver`}
            type="button"
            onClick={() => setConfirmer(true)}
            aria-label={`Archiver ${projet.nom}`}
            className={`${bouton} px-3 text-sm text-ton-erreur hover:bg-tuile-rose sm:ml-auto`}
          >
            Archiver
          </button>
        )}
      </div>
      {confirmer && (
        <div className="flex flex-wrap items-center gap-3 rounded-xl bg-fond-vide p-3">
          <p ref={question} tabIndex={-1} className="m-0 basis-full text-sm font-bold text-encre focus:outline-none">
            Archiver « {projet.nom} » ? Il quitte l'accueil de tout le hub, et se désarchive d'ici.
          </p>
          <button type="button" onClick={lancerArchive} aria-disabled={archiver.isPending || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
            {archiver.isPending ? "Archivage…" : "Archiver le projet"}
          </button>
          <button
            type="button"
            onClick={() => {
              setConfirmer(false);
              retour("archiver");
            }}
            className={lienDiscret}
          >
            Annuler
          </button>
        </div>
      )}
      {refus.message}
    </li>
  );
}

function LigneArchive({ projet, voisin, annoncer }: { projet: ProjetArchive; voisin?: ProjetArchive; annoncer: (t: string) => void }) {
  const desarchiver = useDesarchiverProjet();
  const refus = useRefus(`archive-${projet.id}-erreur`);

  const lancer = () => {
    if (desarchiver.isPending) return;
    refus.poser(null);
    annoncer("");
    desarchiver.mutateAsync(projet.id).then(
      () => {
        annoncer(`« ${projet.nom} » est de nouveau actif.`);
        // Le projet revient dans sa section : le focus le suit.
        requestAnimationFrame(() =>
          (document.getElementById(`projet-${projet.id}-titre`) ?? (voisin && document.getElementById(`archive-${voisin.id}-desarchiver`)) ?? document.getElementById("projets-archives"))?.focus(),
        );
      },
      (x) => refus.poser(`Pas désarchivé : ${raison(x, "réessaie.")}`),
    );
  };

  return (
    <li className={`${carte} flex flex-col gap-2 px-4 py-2`}>
      <div className="flex flex-wrap items-center justify-between gap-2">
        <span className="flex min-w-0 flex-col">
          <Lien url={projet.page} className={`inline-flex min-h-11 items-center break-words text-encre underline ${focus}`}>
            {projet.nom}
          </Lien>
          {projet.pole && <span className="text-sm text-texte-discret">Pôle : {projet.pole}</span>}
        </span>
        <button
          id={`archive-${projet.id}-desarchiver`}
          type="button"
          onClick={lancer}
          aria-disabled={desarchiver.isPending || undefined}
          aria-label={`Désarchiver ${projet.nom}`}
          className={`${bouton} border border-encre/10 px-3 text-sm text-encre hover:bg-survol-liste aria-disabled:opacity-60`}
        >
          {desarchiver.isPending ? "Envoi…" : "Désarchiver"}
        </button>
      </div>
      {refus.message}
    </li>
  );
}
