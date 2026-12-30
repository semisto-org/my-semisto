import { useEffect, useRef, useState, type ReactNode, type RefObject } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { ApiError } from "../../api/client";
import {
  accessKey,
  useEnableInHub,
  useAddToProject,
  useAccessContact,
  useImpersonation,
  usePromoteContact,
  useProjectRemove,
  type AccessContact,
} from "../../api/contacts";
import {
  useChangeRole,
  useConnectionLink,
  useRemovePerson,
  useSetProjectRole,
  useSetProjectsAccess,
  type ProjectRole,
  type ProjectsAccess,
} from "../../api/hubSettingsScreens";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { SearchableList } from "../../ui/SearchableList";
import { button as buttonClass, card as cardClass, focus, AppLink, plural } from "../academy/directory/Layout";
import { field as fieldClass } from "../hub/SettingsLayout";
import { LenseAccess } from "../hub/People";

// v2 (C4) : l'onglet Accès de la fiche d'une personne, d'après la maquette
// « Fiche contact et accès » et les gestes v1 de la fiche (`contacts/_detail`).
// Réservé aux admins du hub. Quatre blocs : My Semisto (l'espace membre et
// l'ouverture en son nom), le hub (actif ou non, rôle, lentilles, lien de
// connexion, départ), ses projets du hub, et « Ce que X voit ».
//
// Les gestes des Réglages du hub sont repris tels quels (lentilles, rôle,
// départ, lien de connexion) : mêmes routes, mêmes gardes côté serveur.

const blockTitleClass = "m-0 text-lg font-black text-encre focus:outline-none";
const secondaryClass = `${buttonClass} border border-encre/20 text-encre aria-disabled:opacity-60`;
const mainClass = `${buttonClass} bg-encre text-white aria-disabled:opacity-60`;

const MESSAGES: Record<string, string> = {
  email_required: "Il faut une adresse e-mail pour l'activer dans le hub : ajoute-la avec « Modifier ».",
  not_in_hub: "Active d'abord la personne dans le hub.",
  last_member: "C'est la dernière personne du projet : un projet ne reste jamais sans humain.",
  carried_by_groups: "Un groupe lié au projet la porte : retire-la du groupe d'abord.",
  last_admin: "Le hub garde au moins un·e admin : nomme quelqu'un d'autre avant.",
  impersonation_unavailable: "Il faut une adresse e-mail et une fiche membre reliée pour ouvrir My Semisto en son nom.",
  screen_only: "Ce geste ne se fait que depuis l'écran.",
  last_project_admin: "C'est le dernier admin de ce projet : nomme d'abord quelqu'un d'autre admin du projet.",
};
// C0: the two access levels, as the screen names them.
const PROJECTS_ACCESS_LABELS: Record<ProjectsAccess, string> = { own: "Ses projets", all: "Tous les projets" };
const PROJECT_ROLE_LABELS: Record<ProjectRole, string> = { admin: "Admin du projet", member: "Membre" };
const message = (x: unknown, defaultValue: string) => (x instanceof ApiError && MESSAGES[x.code]) || defaultValue;

// Une alerte qui prend le focus ; la même deux fois de suite se relit.
function useAlert() {
  const [error, setError] = useState<{ texte: string; n: number } | null>(null);
  const ref = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (error) ref.current?.focus();
  }, [error]);
  const set = (text: string | null) => setError((a) => (text ? { texte: text, n: (a?.n ?? 0) + 1 } : null));
  const render = error ? (
    <p key={error.n} ref={ref} role="alert" tabIndex={-1} className="m-0 text-sm font-bold text-encre focus:outline-none">
      {error.texte}
    </p>
  ) : null;
  return [render, set] as const;
}

export function Access({ id }: { id: number }) {
  const query = useAccessContact(id);
  const [announcement, setAnnouncement] = useState("");
  // Le même message deux fois de suite se relit (espace insécable alterné).
  const announce = (t: string) => setAnnouncement((a) => (t && a === t ? `${t}\u00a0` : t));

  if (query.isPending)
    return (
      <p role="status" className="m-0 text-texte-discret">
        Chargement des accès…
      </p>
    );
  if (query.isError || !query.data)
    return (
      <div role="alert" className="flex flex-wrap items-center gap-3">
        <p className="m-0">Impossible de charger les accès.</p>
        <button type="button" onClick={() => void query.refetch()} className={mainClass}>
          Réessayer
        </button>
      </div>
    );

  const a = query.data;
  return (
    <div className="grid min-w-0 grid-cols-1 gap-4 lg:grid-cols-[minmax(0,1fr)_320px]" data-testid="onglet-acces-contenu">
      <div className="flex min-w-0 flex-col gap-4">
        <MySemisto a={a} announce={announce} />
        <Hub a={a} announce={announce} />
        <Projects a={a} announce={announce} />
      </div>
      <Sees a={a} />
      <p role="status" className="sr-only">
        {announcement}
      </p>
    </div>
  );
}

function Block({
  titre: title,
  titleRef,
  id,
  children,
  testId,
}: {
  titre: string;
  titleRef?: RefObject<HTMLHeadingElement | null>;
  id: string;
  children: ReactNode;
  testId?: string;
}) {
  return (
    <section aria-labelledby={id} className={`${cardClass} flex min-w-0 flex-col gap-3 p-5 sm:p-6`} data-testid={testId}>
      <h2 id={id} ref={titleRef} tabIndex={-1} className={blockTitleClass}>
        {title}
      </h2>
      {children}
    </section>
  );
}

type Props = { a: AccessContact; announce: (t: string) => void };

// L'espace membre (v1 `_portal_toggle`) : on promeut, on ne rétrograde pas.
// Puis « Ouvrir My Semisto au nom de » (v1 `impersonate`).
function MySemisto({ a, announce }: Props) {
  const client = useQueryClient();
  const promote = usePromoteContact();
  const takeover = useImpersonation(a.contact.id);
  const [confirm, setConfirm] = useState(false);
  const trigger = useRef<HTMLButtonElement>(null);
  const title = useRef<HTMLHeadingElement>(null);
  const [alert, setError] = useAlert();
  const state = a.my_semisto.etat;

  const launchPromotion = () =>
    promote.mutate(a.contact.id, {
      onSuccess: () => {
        setConfirm(false);
        announce(`${a.contact.nom} est maintenant membre de l'ASBL.`);
        // Le bouton disparaît avec la confirmation : le focus va au titre du bloc.
        title.current?.focus();
        void client.invalidateQueries({ queryKey: accessKey(a.contact.id) });
        void client.invalidateQueries({ queryKey: ["contacts", "fiche", a.contact.id] });
      },
      onError: () => setError("La promotion n'a pas abouti. Réessaie."),
    });

  // L'onglet s'ouvre DANS le geste (sinon le navigateur le bloque), puis
  // reçoit l'adresse du jeton ; un refus le referme.
  // Pour une personne active du hub (superadmin seulement), c'est la prise
  // d'identité d'équipe : le serveur bascule la session de CE navigateur, l'app
  // se recharge ici même, sous le bandeau « Quitter ».
  const team = a.prise_identite.mode === "team";
  const openInSonName = () => {
    if (takeover.isPending) return;
    setError(null);
    const tab = team ? null : window.open("about:blank", "_blank");
    if (tab) tab.opener = null;
    takeover.mutate(undefined, {
      onSuccess: (r) => {
        if (r.mode === "team") {
          window.location.assign(r.redirect);
          return;
        }
        if (tab) tab.location.href = r.url;
        else window.open(r.url, "_blank", "noopener");
        announce(`My Semisto s'ouvre au nom de ${a.contact.prenom} dans un nouvel onglet, pour ${Math.round(r.expire_dans / 60)} minutes.`);
      },
      onError: (x) => {
        tab?.close();
        setError(message(x, "My Semisto n'a pas pu s'ouvrir en son nom. Réessaie."));
      },
    });
  };

  return (
    <Block titre="Espace membre My Semisto" id="t-acces-my-semisto" titleRef={title} testId="acces-my-semisto">
      {state === "membre" ? (
        <p className="m-0 text-encre">
          <span className="font-bold text-ton-succes">Membre de l'ASBL.</span> Son espace membre est ouvert.
        </p>
      ) : state === "sans_email" ? (
        <p className="m-0 text-encre-douce">Sans adresse e-mail, pas d'espace membre. Ajoute-la avec « Modifier ».</p>
      ) : (
        <>
          <p className="m-0 text-encre-douce">Pas membre de l'ASBL : son espace membre n'est pas ouvert.</p>
          <div>
            <button
              ref={trigger}
              type="button"
              aria-expanded={confirm}
              onClick={() => setConfirm((o) => !o)}
              className={secondaryClass}
              data-testid="promouvoir"
            >
              Promouvoir en membre
            </button>
          </div>
          {confirm && (
            <ConfirmationOnline
              texte={`Promouvoir ${a.contact.nom} en membre de l'ASBL ? L'adhésion est offerte et un e-mail de bienvenue lui est envoyé.`}
              libelle="Promouvoir"
              envoi={promote.isPending}
              testId="confirmer-promotion"
              onConfirm={launchPromotion}
              onCancel={() => {
                setConfirm(false);
                trigger.current?.focus();
              }}
            />
          )}
        </>
      )}
      {a.prise_identite.possible && (
        <div className="flex flex-col gap-1 border-t border-encre/10 pt-3">
          <div>
            <button
              type="button"
              onClick={openInSonName}
              aria-disabled={takeover.isPending || undefined}
              aria-label={
                team ? `Ouvrir My Semisto au nom de ${a.contact.prenom}` : `Ouvrir My Semisto au nom de ${a.contact.prenom}, dans un nouvel onglet`
              }
              className={secondaryClass}
              data-testid="prise-identite"
            >
              {takeover.isPending ? "Ouverture…" : `Ouvrir My Semisto au nom de ${a.contact.prenom}`}
            </button>
          </div>
          <p className="m-0 text-sm text-texte-discret" data-testid="prise-identite-aide">
            {team
              ? `Tu vois tout ce que ${a.contact.prenom} voit, et tu agis à sa place. Noté dans l'activité de la fiche ; « Quitter » y met fin.`
              : a.prise_identite.partielle
                ? `Son espace membre seulement : l'application de l'équipe ne s'ouvre en son nom que pour un superadmin. Un lien valable 5 minutes, noté dans l'activité de la fiche.`
                : "Un lien valable 5 minutes, noté dans l'activité de la fiche."}
          </p>
        </div>
      )}
      {alert}
    </Block>
  );
}

// Le hub : actif ou non, le rôle, les lentilles d'ici, le lien de connexion
// et le départ. Les gestes sont ceux des Réglages (Personnes et rôles).
function Hub({ a, announce }: Props) {
  const h = a.hub;
  const enable = useEnableInHub(a.contact.id);
  const changeRole = useChangeRole();
  const setProjectsAccess = useSetProjectsAccess();
  const remove = useRemovePerson();
  const link = useConnectionLink();
  const [confirm, setConfirm] = useState<null | "activer" | "retirer" | "role">(null);
  const title = useRef<HTMLHeadingElement>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  const roleCheckbox = useRef<HTMLInputElement>(null);
  const [alert, setError] = useAlert();
  const busy = enable.isPending || changeRole.isPending || setProjectsAccess.isPending || remove.isPending || link.isPending;

  const close = (render: RefObject<HTMLElement | null> = trigger) => {
    setConfirm(null);
    render.current?.focus();
  };

  const launchActivation = () => {
    if (busy) return;
    setError(null);
    enable.mutate(undefined, {
      onSuccess: (r) => {
        setConfirm(null);
        announce(
          r.invite
            ? `${a.contact.nom} est invité·e dans le hub : l'invitation est partie par e-mail.`
            : `${a.contact.nom} est maintenant actif·ve dans le hub.`,
        );
        title.current?.focus();
      },
      onError: (x) => setError(message(x, "L'activation n'a pas abouti. Réessaie.")),
    });
  };

  const role = (v: "admin" | "member") => {
    if (busy || !h.membership_id) return;
    setError(null);
    changeRole.mutate(
      { id: h.membership_id, role: v },
      {
        onSuccess: () => {
          setConfirm(null);
          announce(v === "admin" ? `${a.contact.nom} est admin du hub.` : `${a.contact.nom} est membre du hub.`);
          roleCheckbox.current?.focus();
        },
        onError: (x) => setError(`Rôle inchangé. ${message(x, "Le rôle n'a pas pu être changé. Réessaie.")}`),
      },
    );
  };

  const changeProjectsAccess = (level: ProjectsAccess) => {
    if (busy || !h.membership_id) return;
    setError(null);
    announce("");
    setProjectsAccess.mutate(
      { id: h.membership_id, projectsAccess: level },
      {
        onSuccess: () => announce(`Projets de ${a.contact.nom} : ${PROJECTS_ACCESS_LABELS[level]}.`),
        onError: (x) => setError(`Niveau inchangé. ${message(x, "Le niveau Projets n'a pas pu être changé. Réessaie.")}`),
      },
    );
  };

  const launchRemoval = () => {
    if (busy || !h.membership_id) return;
    setError(null);
    remove.mutateAsync(h.membership_id).then(
      () => {
        setConfirm(null);
        announce(`${a.contact.nom} a été retiré·e du hub.`);
        title.current?.focus();
      },
      (x: unknown) => setError(`Pas retiré·e. ${message(x, "La personne n'a pas pu être retirée. Réessaie.")}`),
    );
  };

  const sendLink = () => {
    if (busy || !h.membership_id) return;
    setError(null);
    announce("");
    link.mutate(h.membership_id, {
      onSuccess: () => announce(`Lien de connexion envoyé à ${a.contact.nom}.`),
      onError: () => setError("Le lien de connexion n'est pas parti. Réessaie."),
    });
  };

  return (
    <Block titre={`Hub ${h.nom}`} id="t-acces-hub" titleRef={title} testId="acces-hub">
      {!h.actif ? (
        <>
          <p className="m-0 text-encre-douce">{a.compte ? "A un compte My Semisto, mais n'est pas actif·ve dans ce hub." : "Pas encore de compte My Semisto."}</p>
          {a.activer.possible ? (
            <>
              <div>
                <button
                  ref={trigger}
                  type="button"
                  aria-expanded={a.activer.nouveau_compte ? confirm === "activer" : undefined}
                  aria-disabled={busy || undefined}
                  onClick={() => (a.activer.nouveau_compte ? setConfirm((c) => (c === "activer" ? null : "activer")) : launchActivation())}
                  className={mainClass}
                  data-testid="activer"
                >
                  {enable.isPending && !confirm ? "Activation…" : "Activer dans le hub"}
                </button>
              </div>
              {confirm === "activer" && (
                <ConfirmationOnline
                  texte={`Créer le compte de ${a.contact.nom} et lui envoyer une invitation par e-mail ?`}
                  libelle="Créer et inviter"
                  envoi={enable.isPending}
                  testId="confirmer-activation"
                  onConfirm={launchActivation}
                  onCancel={() => close()}
                />
              )}
            </>
          ) : (
            <p className="m-0 text-sm text-texte-discret">Il faut une adresse e-mail pour l'activer : ajoute-la avec « Modifier ».</p>
          )}
        </>
      ) : (
        <>
          <p className="m-0 text-encre">
            <span className="font-bold text-ton-succes">Actif·ve dans le hub.</span> Ouvre l'application de l'équipe.
          </p>
          <div className="flex flex-col gap-1">
            <label className="inline-flex min-h-11 cursor-pointer items-center gap-3 self-start text-[15px] font-bold text-encre">
              <input
                ref={roleCheckbox}
                type="checkbox"
                checked={h.role === "admin"}
                aria-disabled={changeRole.isPending || h.seul_admin || undefined}
                aria-describedby={h.seul_admin ? "acces-seul-admin" : "acces-role-aide"}
                onChange={(e) => {
                  if (h.seul_admin || changeRole.isPending) return;
                  const v = e.target.checked ? "admin" : "member";
                  // Se retirer soi-même le rôle d'admin ferme cet onglet : on le confirme.
                  if (h.moi && v === "member") setConfirm("role");
                  else role(v);
                }}
                className="h-5 w-5 accent-vert-action"
                data-testid="role-admin"
              />
              Admin du hub
            </label>
            {h.projects_access && (
              <fieldset className="m-0 flex flex-col gap-1 border-0 p-0 pt-2" aria-describedby="acces-projects-access-aide" data-testid="acces-projects-access">
                <legend className="p-0 text-[15px] font-bold text-encre">Niveau Projets</legend>
                <div className="flex flex-wrap gap-x-4">
                  {(["own", "all"] as const).map((level) => (
                    <label key={level} className="inline-flex min-h-11 items-center gap-2 text-[15px] text-encre">
                      <input
                        type="radio"
                        name="acces-projects-access"
                        value={level}
                        checked={h.projects_access === level}
                        aria-disabled={setProjectsAccess.isPending || undefined}
                        onChange={() => changeProjectsAccess(level)}
                        className="h-4 w-4 accent-prune"
                      />
                      {PROJECTS_ACCESS_LABELS[level]}
                    </label>
                  ))}
                </div>
                <p id="acces-projects-access-aide" className="m-0 text-sm text-texte-discret">
                  « Tous les projets » ouvre aussi, en lecture seule, les autres projets du hub.
                </p>
              </fieldset>
            )}
            {h.seul_admin ? (
              <p id="acces-seul-admin" className="m-0 text-sm text-texte-discret">
                Seul·e admin du hub : ce rôle reste tant qu'il n'y a pas d'autre admin.
              </p>
            ) : (
              <p id="acces-role-aide" className="m-0 text-sm text-texte-discret">
                Un·e admin ouvre les réglages du hub et gère les personnes.
              </p>
            )}
            {confirm === "role" && (
              <ConfirmationOnline
                texte="Redevenir membre ? Tu ne pourras plus ouvrir les réglages du hub ni cet onglet."
                libelle="Redevenir membre"
                envoi={changeRole.isPending}
                onConfirm={() => role("member")}
                onCancel={() => close(roleCheckbox)}
              />
            )}
          </div>
          {h.membership_id !== undefined && (
            <LenseAccess membershipId={h.membership_id} nom={a.contact.nom} granted={h.lentilles ?? []} lentilles={a.lentilles} announce={announce} />
          )}
          <div className="flex flex-wrap gap-2 border-t border-encre/10 pt-3">
            <button type="button" onClick={sendLink} aria-disabled={busy || undefined} className={secondaryClass} data-testid="lien-connexion">
              {link.isPending ? "Envoi…" : "Envoyer un lien de connexion"}
            </button>
            <button
              ref={trigger}
              type="button"
              aria-expanded={confirm === "retirer"}
              onClick={() => setConfirm((c) => (c === "retirer" ? null : "retirer"))}
              className={`${buttonClass} border border-encre/20 text-encre`}
              data-testid="retirer-du-hub"
            >
              Retirer du hub
            </button>
          </div>
          {confirm === "retirer" && (
            <ConfirmationOnline
              texte={`Retirer ${a.contact.nom} de ce hub ? Ses accès au hub et à ses projets sont coupés ; son compte et ce qu'elle a écrit restent.`}
              libelle="Retirer du hub"
              danger
              envoi={remove.isPending}
              testId="confirmer-retrait-hub"
              onConfirm={launchRemoval}
              onCancel={() => close()}
            />
          )}
        </>
      )}
      {alert}
    </Block>
  );
}

// Ses projets du hub : retirer (sous les gardes de l'API des projets) et
// ajouter à n'importe quel projet actif du hub.
function Projects({ a, announce }: Props) {
  const add = useAddToProject(a.contact.id);
  const remove = useProjectRemove(a.contact.id);
  const setProjectRole = useSetProjectRole();
  const [choice, setChoice] = useState("");
  const title = useRef<HTMLHeadingElement>(null);
  const [alert, setError] = useAlert();
  const busy = add.isPending || remove.isPending || setProjectRole.isPending;

  const launchAddition = () => {
    if (busy) return;
    const project = a.projets_ajoutables.find((p) => String(p.id) === choice);
    if (!project) {
      setError("Choisis d'abord un projet.");
      return;
    }
    setError(null);
    add.mutate(project.id, {
      onSuccess: () => {
        setChoice("");
        announce(`${a.contact.nom} est ajouté·e au projet « ${project.nom} ».`);
      },
      onError: (x) => setError(message(x, "L'ajout n'a pas abouti. Réessaie.")),
    });
  };

  const changeRole = (p: AccessContact["projets"][number], role: ProjectRole) => {
    if (busy || !a.hub.user_id) return;
    setError(null);
    announce("");
    setProjectRole.mutate(
      { projectId: p.id, userId: a.hub.user_id, role },
      {
        onSuccess: () => announce(`${a.contact.nom} : ${PROJECT_ROLE_LABELS[role]} de « ${p.nom} ».`),
        onError: (x) => setError(`Rôle inchangé. ${message(x, "Le rôle n'a pas pu être changé. Réessaie.")}`),
      },
    );
  };

  const launchRemoval = (p: AccessContact["projets"][number]) => {
    if (busy) return;
    setError(null);
    remove.mutate(p.id, {
      onSuccess: () => {
        announce(`${a.contact.nom} est retiré·e du projet « ${p.nom} ».`);
        title.current?.focus();
      },
      onError: (x) => setError(message(x, "Le retrait n'a pas abouti. Réessaie.")),
    });
  };

  return (
    <Block titre="Projets" id="t-acces-projets" titleRef={title} testId="acces-projets">
      {!a.hub.actif ? (
        <p className="m-0 text-encre-douce">Active la personne dans le hub pour l'ajouter à des projets.</p>
      ) : (
        <>
          {a.projets.length === 0 ? (
            <p className="m-0 text-encre-douce">Dans aucun projet du hub.</p>
          ) : (
            <ul className="m-0 flex list-none flex-col divide-y divide-encre/10 p-0">
              {a.projets.map((p) => {
                const reason = p.dernier_humain
                  ? "Dernière personne du projet."
                  : p.groupes.length > 0
                    ? `Porté·e par ${p.groupes.length > 1 ? "les groupes" : "le groupe"} ${p.groupes.join(", ")}.`
                    : null;
                return (
                  <li key={p.id} className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1 py-2" data-testid="acces-projet">
                    <span className="min-w-0">
                      <AppLink
                        url={p.url}
                        className={`inline-flex min-h-11 items-center font-bold text-encre underline-offset-2 hover:underline ${focus} [overflow-wrap:anywhere]`}
                      >
                        {p.nom}
                      </AppLink>
                      {p.archive && <span className="ml-2 rounded-full bg-tuile-lavande px-2 py-0.5 text-xs text-encre-douce">Archivé</span>}
                      {reason && (
                        <span id={`raison-${p.id}`} className="block text-sm text-texte-discret">
                          {reason}
                        </span>
                      )}
                    </span>
                    <span className="flex flex-wrap items-center gap-2">
                      <label htmlFor={`acces-role-${p.id}`} className="sr-only">
                        Rôle dans {p.nom}
                      </label>
                      <select
                        id={`acces-role-${p.id}`}
                        value={p.role}
                        aria-disabled={setProjectRole.isPending || undefined}
                        onChange={(e) => changeRole(p, e.target.value as ProjectRole)}
                        className={`${fieldClass} w-auto`}
                        data-testid="acces-projet-role"
                      >
                        <option value="member">{PROJECT_ROLE_LABELS.member}</option>
                        <option value="admin">{PROJECT_ROLE_LABELS.admin}</option>
                      </select>
                      <button
                        type="button"
                        onClick={() =>
                          reason
                            ? setError(`${reason} ${reason.startsWith("Dernière") ? MESSAGES.last_member : MESSAGES.carried_by_groups}`)
                            : launchRemoval(p)
                        }
                        aria-disabled={busy || reason !== null || undefined}
                        aria-describedby={reason ? `raison-${p.id}` : undefined}
                        aria-label={`Retirer du projet ${p.nom}`}
                        className={secondaryClass}
                      >
                        Retirer
                      </button>
                    </span>
                  </li>
                );
              })}
            </ul>
          )}
          {a.projets_ajoutables.length > 0 && (
            <div className="flex flex-wrap items-center gap-2 border-t border-encre/10 pt-3">
              <SearchableList
                etiquette="Ajouter à un projet"
                options={[{ valeur: "", libelle: "Choisir un projet…" }, ...a.projets_ajoutables.map((p) => ({ valeur: String(p.id), libelle: p.nom }))]}
                valeur={choice}
                onChoose={setChoice}
                testId="projet-a-ajouter"
                className="min-w-48 flex-1 basis-56"
              />
              <button type="button" onClick={launchAddition} aria-disabled={busy || undefined} className={mainClass} data-testid="ajouter-projet">
                {add.isPending ? "Ajout…" : "Ajouter"}
              </button>
            </div>
          )}
        </>
      )}
      {alert}
    </Block>
  );
}

// « Ce que X voit » : un résumé, en lecture, de ce que ces accès lui ouvrent.
function Sees({ a }: { a: AccessContact }) {
  const v = a.voit;
  const rows: { oui: boolean; texte: string }[] = [
    { oui: v.espace_membre, texte: v.espace_membre ? "Son espace membre My Semisto" : "Pas d'espace membre" },
    { oui: v.application, texte: v.application ? `L'application de l'équipe du hub ${a.hub.nom}` : `Rien du hub ${a.hub.nom}` },
  ];
  if (v.application) {
    rows.push({ oui: v.projets > 0, texte: plural(v.projets, "projet comme membre", "projets comme membre", "Aucun projet comme membre") });
    rows.push({
      oui: v.projets_lisibles > 0,
      texte: plural(v.projets_lisibles, "projet du hub en lecture", "projets du hub en lecture", "Aucun projet du hub en lecture"),
    });
    rows.push({
      oui: v.lentilles.length > 0,
      texte: v.lentilles.length > 0 ? `${v.lentilles.length > 1 ? "Les lentilles" : "La lentille"} ${v.lentilles.join(", ")}` : "Aucune lentille",
    });
    rows.push({ oui: v.admin, texte: v.admin ? "Les réglages du hub" : "Pas les réglages du hub" });
  }
  return (
    <aside
      aria-labelledby="t-acces-voit"
      className="flex flex-col gap-3 self-start rounded-[22px] border border-encre/10 bg-fond-vide p-5"
      data-testid="acces-voit"
    >
      <h2 id="t-acces-voit" className="m-0 text-base font-black text-encre">
        Ce que {a.contact.prenom} voit
      </h2>
      <ul className="m-0 flex list-none flex-col gap-2 p-0 text-sm">
        {rows.map((l) => (
          <li key={l.texte} className={`flex items-start gap-2 ${l.oui ? "text-encre" : "text-texte-discret"}`}>
            <span aria-hidden="true" className={`mt-0.5 flex-none font-bold ${l.oui ? "text-ton-succes" : "text-texte-discret"}`}>
              {l.oui ? "✓" : "–"}
            </span>
            <span className="[overflow-wrap:anywhere]">{l.texte}</span>
          </li>
        ))}
      </ul>
    </aside>
  );
}
