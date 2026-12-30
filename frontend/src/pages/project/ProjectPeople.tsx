import { SegmentedControl } from "../../ui/Fields";
import { PersonName } from "../../components/PersonName";
import { useEffect, useId, useRef, useState } from "react";
import { Breadcrumb } from "../../ui/Navigation";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  useAddPeople,
  useChangeRole,
  useMyNotifications,
  useProjectPeople,
  useRemovePerson,
  useGroupExit,
  type ProjectMember,
  type RemovalReason,
  type ProjectPeople as Data,
  type ProjectRole,
} from "../../api/projectPeople";
import { useAnnouncer } from "../../lib/announce";
import { Avatar } from "../../ui/Avatar";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { PeopleChoice } from "../academy/Settings";
import { help as helpClass, button as buttonClass, card as cardClass, field as fieldClass, label as labelClass, focus, useAlert } from "./editing";
import { Access, PersonActions, Groups } from "./PeopleGroups";

// « A, B et C », comme `to_sentence` en v1.
export const inSentence = (names: string[]) => (names.length < 2 ? (names[0] ?? "") : `${names.slice(0, -1).join(", ")} et ${names.at(-1)}`);

// « Les personnes du projet », d'après la v1 (projects/people et les gestes de
// la page projet) et le modèle d'accès de #122 :
//   · la liste : chaque personne, son rôle dans le projet (« Admin du projet »
//     ou « Membre »), le·la propriétaire, toi, et les groupes qui la portent ;
//   · ajouter des personnes du hub : qui écrit le projet. L'admin du hub invite
//     aussi par e-mail, et choisit le rôle dans le hub d'un nouveau compte ;
//   · changer le rôle dans le projet et retirer quelqu'un d'autre : admin du
//     hub. Se retirer : tout membre. Le rôle montré et changé ici est celui du
//     PROJET (modèle d'accès C0, #122) ; qui est admin du hub le porte en
//     pastille à part, et ce rôle-là se change dans les réglages du hub ;
//   · le·la propriétaire et soi-même n'ont pas de sélecteur de rôle, et le·la
//     propriétaire n'est jamais proposé·e au retrait par un autre (v1) ;
//   · mes notifications pour ce projet, coupées ou rallumées ici ;
//   · la phrase d'accès et sa bascule (admin du hub, confirmée), la grille des
//     groupes du hub (chercher, créer, lier, délier) et, sur chaque autre
//     personne, la sourdine et le message : voir PersonnesGroupes ;
//   · ce que le serveur refuserait (dernière personne, dernier admin du projet,
//     accès porté par un groupe) est dit d'avance, à la place du bouton ;
//   · qui n'est pas admin du hub lit à qui demander.

const cardTitleClass = "m-0 text-lg font-black text-encre";
const badgeClass = "rounded-full px-2 py-0.5 text-xs font-bold";
const ROLES: Record<ProjectRole, string> = { admin: "Admin du projet", member: "Membre" };

const refusal = (e: unknown, defaultValue: string) => {
  if (!(e instanceof ApiError)) return defaultValue;
  switch (e.code) {
    case "not_allowed":
    case "forbidden":
      return "Seul·e un·e admin du hub peut faire ce geste ici.";
    case "last_member":
      return REASONS.last_member(true);
    case "last_project_admin":
      return "C'est le dernier admin de ce projet : nomme d'abord quelqu'un d'autre admin du projet.";
    case "carried_by_groups":
      return "Cette personne a accès par un groupe lié : retire-la du groupe, ou délie le groupe du projet.";
    case "user_not_in_hub":
      return "Cette personne ne fait pas partie du hub.";
    case "read_only_project":
    case "not_found":
      return "Tu lis ce projet sans pouvoir y ajouter quelqu'un.";
    default:
      return defaultValue;
  }
};

// Le refus 422 `member_protected` porte ses raisons (error.messages), à dire telles quelles.
const refusalReasons = (e: unknown): string | null => {
  if (!(e instanceof ApiError) || e.code !== "member_protected") return null;
  const messages = (e.details as { error?: { messages?: unknown } }).error?.messages;
  return Array.isArray(messages) && messages.length > 0 ? messages.join(" ") : null;
};

const REASONS: Record<Exclude<RemovalReason, "not_allowed" | "owner">, (me: boolean, groups?: string[]) => string> = {
  last_member: (me) =>
    me
      ? "Tu es la dernière personne sur ce projet : invite quelqu'un avant de partir, sinon plus personne ne saura qu'il existe."
      : "Dernière personne du projet : elle reste.",
  last_project_admin: (me) =>
    me ? "Tu es le dernier admin de ce projet : nomme d'abord quelqu'un d'autre admin du projet." : "Dernier admin du projet : nomme d'abord quelqu'un d'autre.",
  carried_by_groups: (_me, groups = []) => `Accès par ${groups.length > 1 ? "les groupes" : "le groupe"} ${inSentence(groups.map((g) => `« ${g} »`))}.`,
};

export function ProjectPeople() {
  const { id } = useParams();
  const projectId = Number(id);
  const valid = Number.isInteger(projectId) && projectId > 0;
  const query = useProjectPeople(projectId);
  const h1 = useRef<HTMLHeadingElement>(null);
  useEffect(() => h1.current?.focus(), []);
  const d = query.data;
  const error = query.error instanceof ApiError ? query.error : null;
  const closed = !valid || (error && [403, 404].includes(error.status));

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      <Breadcrumb
        items={[
          { libelle: "Projets", to: "/projects" },
          ...(valid ? [{ libelle: d?.projet.name ?? "Le projet", to: `/projects/${projectId}` }] : []),
          { libelle: "Personnes" },
        ]}
      />
      <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-encre focus:outline-none">
        Personnes du projet
      </h1>
      {closed ? (
        <p className="m-0 text-encre-douce">
          Ce projet est introuvable, ou tu n'y as pas accès.{" "}
          <Link to="/projects" className={`font-bold text-prune underline ${focus}`}>
            Voir les projets
          </Link>
        </p>
      ) : d ? (
        <Content d={d} />
      ) : query.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les personnes du projet.</p>
          <button type="button" onClick={() => void query.refetch().finally(() => h1.current?.focus())} className={`${buttonClass} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : (
        <p role="status" className="text-texte-discret">
          Chargement des personnes…
        </p>
      )}
    </div>
  );
}

function Content({ d }: { d: Data }) {
  const [announcement, announce] = useAnnouncer();
  return (
    <>
      <p role="status" className="sr-only">
        {announcement}
      </p>
      <Access d={d} announce={announce} />
      <Members d={d} announce={announce} />
      {d.mes_notifications !== null && <MyNotifications d={d} announce={announce} />}
      {d.peut_ajouter && <Add d={d} announce={announce} />}
      <Groups d={d} announce={announce} />
      {!d.admin_du_hub && d.admins_du_hub.length > 0 && (
        <p className="m-0 text-sm text-encre-douce">
          Seuls les admins du hub ajoutent ou retirent quelqu'un ici. Être propriétaire du projet n'y donne pas droit. Pour un changement, demande
          à {inSentence(d.admins_du_hub.map((a) => a.name))}.
        </p>
      )}
    </>
  );
}

type Section = { d: Data; announce: (t: string) => void };

function Members({ d, announce }: Section) {
  const ids = useId();
  const navigate = useNavigate();
  const title = useRef<HTMLHeadingElement>(null);
  const change = useChangeRole(d.projet.id, d.projet.hub_id);
  const remove = useRemovePerson(d.projet.id, d.projet.hub_id);
  const exit = useGroupExit(d.projet.id, d.projet.hub_id);
  const [confirm, setConfirm] = useState<number | null>(null);
  // « Sortir la personne du groupe » (v1) : la confirmation porte sur (personne, groupe).
  const [confirmGroup, setConfirmGroup] = useState<{ userId: number; groupId: number } | null>(null);
  const [alert, setAlert, nAlert] = useAlert();
  // Le focus suit le geste, dans un effet à compteur : après un retrait, le
  // titre de la liste ; après une confirmation refermée, le bouton qui l'a ouverte.
  const [target, setTarget] = useState<{ quoi: "titre" | number; n: number } | null>(null);
  useEffect(() => {
    if (!target) return;
    if (target.quoi === "titre") title.current?.focus();
    else document.querySelector<HTMLButtonElement>(`[data-remove="${target.quoi}"]`)?.focus();
  }, [target]);
  const aim = (what: "titre" | number) => setTarget((x) => ({ quoi: what, n: (x?.n ?? 0) + 1 }));
  const [groupTarget, setGroupTarget] = useState<{ cle: string; n: number } | null>(null);
  useEffect(() => {
    if (groupTarget) document.querySelector<HTMLButtonElement>(`[data-leave="${groupTarget.cle}"]`)?.focus();
  }, [groupTarget]);

  const confirmOutput = (m: ProjectMember, g: { id: number; name: string }) => {
    if (exit.isPending) return;
    setAlert(null);
    exit.mutate(
      { groupId: g.id, userId: m.id },
      {
        onSuccess: () => {
          setConfirmGroup(null);
          announce(`${m.name} est sorti·e du groupe « ${g.name} ».`);
          aim("titre");
        },
        onError: (e) => {
          setConfirmGroup(null);
          setGroupTarget((x) => ({ cle: `${m.id}-${g.id}`, n: (x?.n ?? 0) + 1 }));
          const reasons = refusalReasons(e);
          setAlert(
            reasons
              ? `${m.name} ne peut pas sortir du groupe « ${g.name} » : ${reasons}`
              : e instanceof ApiError && e.status === 403
                ? "Seul·e un·e admin du hub peut faire ce geste ici."
                : `${m.name} n'a pas pu sortir du groupe « ${g.name} ». Réessaie dans un instant.`,
          );
        },
      },
    );
  };

  const changeRole = (m: ProjectMember, role: ProjectRole) => {
    if (change.isPending) return;
    setAlert(null);
    change.mutate(
      { userId: m.id, role },
      {
        onSuccess: () => announce(`${m.name} est maintenant ${role === "admin" ? "admin du projet" : "membre"}.`),
        onError: (e) => setAlert(refusal(e, `Le rôle de ${m.name} n'a pas pu être changé.`)),
      },
    );
  };

  const confirmRemoval = (m: ProjectMember) => {
    if (remove.isPending) return;
    setAlert(null);
    remove.mutate(m.id, {
      onSuccess: () => {
        setConfirm(null);
        if (m.moi) {
          navigate("/projects", { state: { annonce: `Tu as quitté « ${d.projet.name} ».` } });
          return;
        }
        announce(`${m.name} est retiré·e du projet.`);
        aim("titre");
      },
      onError: (e) => setAlert(refusal(e, `${m.name} n'a pas pu être retiré·e du projet.`)),
    });
  };

  return (
    <section aria-labelledby={`${ids}-titre`} className={`${cardClass} flex flex-col gap-4`}>
      <h2 ref={title} tabIndex={-1} id={`${ids}-titre`} className={`${cardTitleClass} focus:outline-none`}>
        Membres du projet
      </h2>
      {d.membres.length === 0 ? (
        <p className="m-0 text-encre-douce">Personne n'est encore membre de ce projet.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col divide-y divide-encre/10 p-0">
          {d.membres.map((m) => {
            const canRemove = m.retrait === null;
            const reason =
              m.retrait && m.retrait !== "not_allowed" && m.retrait !== "owner" && (m.moi || d.admin_du_hub) ? REASONS[m.retrait](m.moi, m.groupes.map((g) => g.name)) : null;
            // Ni le·la propriétaire, ni soi-même : leur rôle se lit, il ne se change pas d'ici (v1).
            const roleChoice = d.admin_du_hub && !m.createur && !m.moi;
            return (
              <li key={m.id} className="flex flex-col gap-2 py-3 first:pt-0 last:pb-0">
                <div className="flex min-w-0 flex-wrap items-center gap-x-3 gap-y-2">
                  <span aria-hidden="true" className="flex-none">
                    <Avatar name={m.name} size={36} />
                  </span>
                  <span className="min-w-0 flex-1 basis-40 font-bold text-encre [overflow-wrap:anywhere]">
                    <PersonName id={m.id} name={m.name} hubId={d.projet.hub_id} className="inline-flex min-h-11 items-center text-encre" />
                    {m.moi && <span className="font-normal text-texte-discret"> (toi)</span>}
                    {m.email && <span className="block text-sm font-normal text-encre-douce [overflow-wrap:anywhere]">{m.email}</span>}
                  </span>
                  <span className="flex flex-wrap gap-1.5">
                    {m.createur && <span className={`${badgeClass} bg-tuile-ble text-ton-attention`}>Propriétaire</span>}
                    {!roleChoice && (
                      <span className={`${badgeClass} ${m.role === "admin" ? "bg-tuile-lavande text-prune" : "bg-encre/7 text-encre-douce"}`}>{ROLES[m.role]}</span>
                    )}
                    {m.admin_hub && <span className={`${badgeClass} bg-encre-douce text-white`}>Admin du hub</span>}
                  </span>
                </div>
                {m.groupes.length > 0 && <p className={helpClass}>{REASONS.carried_by_groups(m.moi, m.groupes.map((g) => g.name))}</p>}
                {d.admin_du_hub && m.groupes.length > 0 && (
                  <div className="flex flex-wrap items-start gap-2">
                    {m.groupes.map((g) => {
                      const key = `${m.id}-${g.id}`;
                      const open = confirmGroup?.userId === m.id && confirmGroup.groupId === g.id;
                      return open ? (
                        <ConfirmationOnline
                          key={g.id}
                          texte={`Sortir ${m.name} du groupe « ${g.name} » ? Cette personne perd l'accès aux projets qu'elle n'a que par ce groupe.`}
                          libelle="Sortir du groupe"
                          danger
                          envoi={exit.isPending}
                          onConfirm={() => confirmOutput(m, g)}
                          onCancel={() => {
                            setConfirmGroup(null);
                            setGroupTarget((x) => ({ cle: key, n: (x?.n ?? 0) + 1 }));
                          }}
                          namedByQuestion
                        />
                      ) : (
                        <button
                          key={g.id}
                          type="button"
                          data-leave={key}
                          onClick={() => setConfirmGroup({ userId: m.id, groupId: g.id })}
                          className={`${buttonClass} bg-white text-alerte ring-2 ring-inset ring-alerte`}
                        >
                          <span aria-hidden="true">Retirer de « {g.name} »</span>
                          <span className="sr-only">Retirer {m.name} du groupe « {g.name} »</span>
                        </button>
                      );
                    })}
                  </div>
                )}
                {(roleChoice || canRemove || reason || !m.moi) && (
                  <div className="flex flex-wrap items-center gap-2">
                    <PersonActions m={m} d={d} announce={announce} alert={setAlert} />
                    {roleChoice && (
                      <>
                        <SegmentedControl<ProjectRole>
                          label={`Rôle de ${m.name} dans le projet`}
                          choix={[
                            { valeur: "member", libelle: ROLES.member },
                            { valeur: "admin", libelle: ROLES.admin },
                          ]}
                          valeur={m.role}
                          onChange={(v) => !change.isPending && v !== m.role && changeRole(m, v)}
                        />
                      </>
                    )}
                    {canRemove && confirm !== m.id && (
                      <button
                        type="button"
                        data-remove={m.id}
                        onClick={() => setConfirm(m.id)}
                        className={`${buttonClass} bg-white text-alerte ring-2 ring-inset ring-alerte`}
                      >
                        {m.moi ? "Quitter ce projet" : <span>Retirer<span className="sr-only"> {m.name}</span> du projet</span>}
                      </button>
                    )}
                    {reason && <p className="m-0 text-sm text-encre-douce">{reason}</p>}
                  </div>
                )}
                {confirm === m.id && (
                  <ConfirmationOnline
                    texte={m.moi ? "Te retirer de ce projet ?" : `Retirer ${m.name} de ce projet ? Cette personne n'y aura plus accès.`}
                    libelle={m.moi ? "Me retirer" : "Retirer"}
                    danger
                    envoi={remove.isPending}
                    onConfirm={() => confirmRemoval(m)}
                    onCancel={() => {
                      setConfirm(null);
                      aim(m.id);
                    }}
                    namedByQuestion
                  />
                )}
              </li>
            );
          })}
        </ul>
      )}
      {alert && (
        <p key={nAlert} role="alert" className="m-0 rounded-lg bg-tuile-rose p-3 text-sm font-bold text-ton-erreur">
          {alert}
        </p>
      )}
      {d.admin_du_hub && (
        <p className={helpClass}>
          Le rôle choisi ici est celui du projet.{" "}
          <Link to="/hub/settings/people" className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
            Changer le rôle dans le hub
          </Link>
        </p>
      )}
    </section>
  );
}

// Mes notifications pour ce projet, comme le bouton de la v1 sur ma ligne.
function MyNotifications({ d, announce }: Section) {
  const toggle = useMyNotifications(d.projet.id, d.projet.hub_id);
  const active = toggle.isPending && toggle.variables !== undefined ? toggle.variables : !!d.mes_notifications;
  return (
    <section aria-labelledby="mes-notifications-titre" className={`${cardClass} flex flex-col gap-2`}>
      <h2 id="mes-notifications-titre" className={cardTitleClass}>
        Tes notifications
      </h2>
      <div className="flex flex-wrap items-center gap-3">
        <button
          type="button"
          role="switch"
          aria-checked={active}
          aria-label="Notifications de ce projet"
          aria-describedby="mes-notifications-aide"
          aria-disabled={toggle.isPending || undefined}
          onClick={() => {
            if (toggle.isPending) return;
            toggle.mutate(!active, {
              onSuccess: (n) => announce(n ? "Notifications activées pour ce projet." : "Notifications désactivées pour ce projet."),
            });
          }}
          className={`${buttonClass} ${active ? "bg-encre text-white" : "bg-white text-encre ring-1 ring-inset ring-encre/14"}`}
        >
          {/* Le nom reste constant ; l'état se lit par aria-checked. */}
          <span aria-hidden="true">{active ? "Notifications activées" : "Notifications désactivées"}</span>
        </button>
        <p id="mes-notifications-aide" className={helpClass}>
          Activer ou couper les notifications de ce projet, sans le quitter.
        </p>
      </div>
      {toggle.isError && (
        <p key={toggle.submittedAt} role="alert" className="m-0 text-sm font-bold text-alerte">
          Le réglage n'a pas pu être changé. Réessaie dans un instant.
        </p>
      )}
    </section>
  );
}

function Add({ d, announce }: Section) {
  const ids = useId();
  const add = useAddPeople(d.projet.id, d.projet.hub_id, d.admin_du_hub);
  const [chosen, setChosen] = useState<number[]>([]);
  const [emails, setEmails] = useState("");
  const [role, setRole] = useState<"member" | "admin">("member");
  const [error, setError] = useState<string | null>(null);
  const [nErrors, setNErrors] = useState(0);
  const [alert, setAlert, nAlert] = useAlert();
  const emailField = useRef<HTMLTextAreaElement>(null);
  const busy = add.isPending;

  useEffect(() => {
    if (nErrors === 0) return;
    // Le premier champ du formulaire : la recherche de personnes, ou les e-mails.
    const search = document.querySelector<HTMLInputElement>(`[data-addition="${CSS.escape(ids)}"] input[type=search]`);
    (search ?? emailField.current)?.focus();
  }, [nErrors, ids]);

  const addresses = emails
    .split(/[\s,;]+/)
    .map((e) => e.trim().toLowerCase())
    .filter(Boolean);

  const send = () => {
    if (busy) return;
    setAlert(null);
    if (chosen.length === 0 && addresses.length === 0) {
      setError(d.admin_du_hub ? "Choisis au moins une personne, ou renseigne une adresse e-mail." : "Choisis au moins une personne.");
      setNErrors((n) => n + 1);
      return;
    }
    setError(null);
    add.mutate(
      { userIds: chosen, emails: d.admin_du_hub ? addresses : [], role },
      {
        onSuccess: (r) => {
          setChosen([]);
          setEmails("");
          const sentence =
            r.ajoutes === 0 ? "Ces personnes font déjà partie du projet." : r.ajoutes === 1 ? "1 personne a été ajoutée au projet." : `${r.ajoutes} personnes ont été ajoutées au projet.`;
          if (r.refusees.length > 0) setAlert(`Adresse invalide, ignorée : ${r.refusees.join(", ")}.`);
          announce(sentence);
        },
        onError: (e) => setAlert(refusal(e, "Les personnes n'ont pas pu être ajoutées. Ta saisie est gardée.")),
      },
    );
  };

  return (
    <section aria-labelledby={`${ids}-titre`} className={`${cardClass} flex flex-col gap-4`}>
      <h2 id={`${ids}-titre`} className={cardTitleClass}>
        Ajouter des personnes
      </h2>
      <form
        noValidate
        onSubmit={(e) => {
          e.preventDefault();
          send();
        }}
        className="flex flex-col gap-4"
        data-addition={ids}
      >
        {d.candidats.length > 0 ? (
          <PeopleChoice
            titre="Personnes du hub à ajouter"
            textHelp={d.admin_du_hub ? "Elles ont accès aussitôt et reçoivent un e-mail." : "Elles ont accès aussitôt."}
            proposable={d.candidats.map((c) => ({ id: c.id, nom: c.name }))}
            chosen={chosen}
            onChange={(x) => (setChosen(x), setError(null))}
          />
        ) : (
          <p className="m-0 text-sm text-encre-douce">Toutes les personnes du hub font déjà partie du projet.</p>
        )}
        {d.admin_du_hub && (
          <>
            <div className="flex flex-col gap-1">
              <label htmlFor={`${ids}-emails`} className={labelClass}>
                Inviter par e-mail
              </label>
              <textarea
                ref={emailField}
                id={`${ids}-emails`}
                value={emails}
                onChange={(e) => (setEmails(e.target.value), setError(null))}
                readOnly={busy}
                rows={2}
                aria-describedby={`${ids}-emails-aide`}
                className={`${fieldClass} py-2`}
              />
              <p id={`${ids}-emails-aide`} className={helpClass}>
                Une adresse par ligne. Un compte est créé au besoin, et la personne reçoit l'invitation.
              </p>
            </div>
            <div className="flex flex-col gap-1">
              <span className={labelClass} aria-hidden="true">
                Rôle dans le hub d'un nouveau compte
              </span>
              <SegmentedControl<"member" | "admin">
                label="Rôle dans le hub d'un nouveau compte"
                choix={[
                  { valeur: "member", libelle: "Membre" },
                  { valeur: "admin", libelle: "Admin" },
                ]}
                valeur={role}
                onChange={setRole}
              />
              <p className={helpClass}>Il ne change pas le rôle d'une personne déjà dans le hub.</p>
            </div>
          </>
        )}
        {error && (
          <p key={nErrors} role="alert" className="m-0 text-sm font-bold text-alerte">
            {error}
          </p>
        )}
        {alert && (
          <p key={nAlert} role="alert" className="m-0 rounded-lg bg-tuile-rose p-3 text-sm font-bold text-ton-erreur">
            {alert}
          </p>
        )}
        <div>
          <button type="submit" aria-disabled={busy || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
            {busy ? "Ajout…" : "Ajouter au projet"}
          </button>
        </div>
      </form>
    </section>
  );
}
