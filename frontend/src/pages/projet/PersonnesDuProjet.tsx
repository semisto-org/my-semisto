import { NomDePersonne } from "../../components/NomDePersonne";
import { useEffect, useId, useRef, useState } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  useAjouterPersonnes,
  useChangerRole,
  useMesNotifications,
  usePersonnesDuProjet,
  useRetirerPersonne,
  useSortirDuGroupe,
  type MembreDuProjet,
  type MotifRetrait,
  type PersonnesDuProjet as Donnees,
  type RoleProjet,
} from "../../api/projectPeople";
import { useAnnouncer } from "../../lib/announce";
import { Avatar } from "../../ui/Avatar";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { ChoixPersonnes } from "../academy/Reglages";
import { aide, bouton, carte, champ, etiquette, focus, useAlerte } from "./ecriture";
import { Acces, GestesPersonne, Groupes } from "./PersonnesGroupes";

// « A, B et C », comme `to_sentence` en v1.
export const enPhrase = (noms: string[]) => (noms.length < 2 ? (noms[0] ?? "") : `${noms.slice(0, -1).join(", ")} et ${noms.at(-1)}`);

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

const titreCarte = "m-0 text-lg font-black text-encre";
const pastille = "rounded-full px-2 py-0.5 text-xs font-bold";
const ROLES: Record<RoleProjet, string> = { admin: "Admin du projet", member: "Membre" };

const refus = (e: unknown, defaut: string) => {
  if (!(e instanceof ApiError)) return defaut;
  switch (e.code) {
    case "not_allowed":
    case "forbidden":
      return "Seul·e un·e admin du hub peut faire ce geste ici.";
    case "last_member":
      return MOTIFS.last_member(true);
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
      return defaut;
  }
};

// Le refus 422 `member_protected` porte ses raisons (error.messages), à dire telles quelles.
const raisonsDuRefus = (e: unknown): string | null => {
  if (!(e instanceof ApiError) || e.code !== "member_protected") return null;
  const messages = (e.details as { error?: { messages?: unknown } }).error?.messages;
  return Array.isArray(messages) && messages.length > 0 ? messages.join(" ") : null;
};

const MOTIFS: Record<Exclude<MotifRetrait, "not_allowed" | "owner">, (moi: boolean, groupes?: string[]) => string> = {
  last_member: (moi) =>
    moi
      ? "Tu es la dernière personne sur ce projet : invite quelqu'un avant de partir, sinon plus personne ne saura qu'il existe."
      : "Dernière personne du projet : elle reste.",
  last_project_admin: (moi) =>
    moi ? "Tu es le dernier admin de ce projet : nomme d'abord quelqu'un d'autre admin du projet." : "Dernier admin du projet : nomme d'abord quelqu'un d'autre.",
  carried_by_groups: (_moi, groupes = []) => `Accès par ${groupes.length > 1 ? "les groupes" : "le groupe"} ${enPhrase(groupes.map((g) => `« ${g} »`))}.`,
};

export function PersonnesDuProjet() {
  const { id } = useParams();
  const projetId = Number(id);
  const valide = Number.isInteger(projetId) && projetId > 0;
  const requete = usePersonnesDuProjet(projetId);
  const h1 = useRef<HTMLHeadingElement>(null);
  useEffect(() => h1.current?.focus(), []);
  const d = requete.data;
  const erreur = requete.error instanceof ApiError ? requete.error : null;
  const ferme = !valide || (erreur && [403, 404].includes(erreur.status));

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link
          to={valide ? `/projets/${projetId}` : "/projets"}
          className={`inline-flex min-h-11 min-w-0 items-center gap-1 font-bold text-prune no-underline [overflow-wrap:anywhere] hover:underline ${focus}`}
        >
          <span aria-hidden="true">←</span>
          {d?.projet.name ?? (valide ? "Le projet" : "Projets")}
        </Link>
      </nav>
      <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-encre focus:outline-none">
        Personnes du projet
      </h1>
      {ferme ? (
        <p className="m-0 text-encre-douce">
          Ce projet est introuvable, ou tu n'y as pas accès.{" "}
          <Link to="/projets" className={`font-bold text-prune underline ${focus}`}>
            Voir les projets
          </Link>
        </p>
      ) : d ? (
        <Contenu d={d} />
      ) : requete.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les personnes du projet.</p>
          <button type="button" onClick={() => void requete.refetch().finally(() => h1.current?.focus())} className={`${bouton} bg-encre text-white`}>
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

function Contenu({ d }: { d: Donnees }) {
  const [annonce, annoncer] = useAnnouncer();
  return (
    <>
      <p role="status" className="sr-only">
        {annonce}
      </p>
      <Acces d={d} annoncer={annoncer} />
      <Membres d={d} annoncer={annoncer} />
      {d.mes_notifications !== null && <MesNotifications d={d} annoncer={annoncer} />}
      {d.peut_ajouter && <Ajouter d={d} annoncer={annoncer} />}
      <Groupes d={d} annoncer={annoncer} />
      {!d.admin_du_hub && d.admins_du_hub.length > 0 && (
        <p className="m-0 text-sm text-encre-douce">
          Seuls les admins du hub ajoutent ou retirent quelqu'un ici. Être propriétaire du projet n'y donne pas droit. Pour un changement, demande
          à {enPhrase(d.admins_du_hub.map((a) => a.name))}.
        </p>
      )}
    </>
  );
}

type Section = { d: Donnees; annoncer: (t: string) => void };

function Membres({ d, annoncer }: Section) {
  const ids = useId();
  const navigate = useNavigate();
  const titre = useRef<HTMLHeadingElement>(null);
  const changer = useChangerRole(d.projet.id, d.projet.hub_id);
  const retirer = useRetirerPersonne(d.projet.id, d.projet.hub_id);
  const sortir = useSortirDuGroupe(d.projet.id, d.projet.hub_id);
  const [confirmer, setConfirmer] = useState<number | null>(null);
  // « Sortir la personne du groupe » (v1) : la confirmation porte sur (personne, groupe).
  const [confirmerGroupe, setConfirmerGroupe] = useState<{ userId: number; groupId: number } | null>(null);
  const [alerte, setAlerte, nAlerte] = useAlerte();
  // Le focus suit le geste, dans un effet à compteur : après un retrait, le
  // titre de la liste ; après une confirmation refermée, le bouton qui l'a ouverte.
  const [cible, setCible] = useState<{ quoi: "titre" | number; n: number } | null>(null);
  useEffect(() => {
    if (!cible) return;
    if (cible.quoi === "titre") titre.current?.focus();
    else document.querySelector<HTMLButtonElement>(`[data-retirer="${cible.quoi}"]`)?.focus();
  }, [cible]);
  const viser = (quoi: "titre" | number) => setCible((x) => ({ quoi, n: (x?.n ?? 0) + 1 }));
  const [cibleGroupe, setCibleGroupe] = useState<{ cle: string; n: number } | null>(null);
  useEffect(() => {
    if (cibleGroupe) document.querySelector<HTMLButtonElement>(`[data-sortir="${cibleGroupe.cle}"]`)?.focus();
  }, [cibleGroupe]);

  const confirmerSortie = (m: MembreDuProjet, g: { id: number; name: string }) => {
    if (sortir.isPending) return;
    setAlerte(null);
    sortir.mutate(
      { groupId: g.id, userId: m.id },
      {
        onSuccess: () => {
          setConfirmerGroupe(null);
          annoncer(`${m.name} est sorti·e du groupe « ${g.name} ».`);
          viser("titre");
        },
        onError: (e) => {
          setConfirmerGroupe(null);
          setCibleGroupe((x) => ({ cle: `${m.id}-${g.id}`, n: (x?.n ?? 0) + 1 }));
          const raisons = raisonsDuRefus(e);
          setAlerte(
            raisons
              ? `${m.name} ne peut pas sortir du groupe « ${g.name} » : ${raisons}`
              : e instanceof ApiError && e.status === 403
                ? "Seul·e un·e admin du hub peut faire ce geste ici."
                : `${m.name} n'a pas pu sortir du groupe « ${g.name} ». Réessaie dans un instant.`,
          );
        },
      },
    );
  };

  const changerRole = (m: MembreDuProjet, role: RoleProjet) => {
    if (changer.isPending) return;
    setAlerte(null);
    changer.mutate(
      { userId: m.id, role },
      {
        onSuccess: () => annoncer(`${m.name} est maintenant ${role === "admin" ? "admin du projet" : "membre"}.`),
        onError: (e) => setAlerte(refus(e, `Le rôle de ${m.name} n'a pas pu être changé.`)),
      },
    );
  };

  const confirmerRetrait = (m: MembreDuProjet) => {
    if (retirer.isPending) return;
    setAlerte(null);
    retirer.mutate(m.id, {
      onSuccess: () => {
        setConfirmer(null);
        if (m.moi) {
          navigate("/projets", { state: { annonce: `Tu as quitté « ${d.projet.name} ».` } });
          return;
        }
        annoncer(`${m.name} est retiré·e du projet.`);
        viser("titre");
      },
      onError: (e) => setAlerte(refus(e, `${m.name} n'a pas pu être retiré·e du projet.`)),
    });
  };

  return (
    <section aria-labelledby={`${ids}-titre`} className={`${carte} flex flex-col gap-4`}>
      <h2 ref={titre} tabIndex={-1} id={`${ids}-titre`} className={`${titreCarte} focus:outline-none`}>
        Membres du projet
      </h2>
      {d.membres.length === 0 ? (
        <p className="m-0 text-encre-douce">Personne n'est encore membre de ce projet.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col divide-y divide-encre/10 p-0">
          {d.membres.map((m) => {
            const peutRetirer = m.retrait === null;
            const motif =
              m.retrait && m.retrait !== "not_allowed" && m.retrait !== "owner" && (m.moi || d.admin_du_hub) ? MOTIFS[m.retrait](m.moi, m.groupes.map((g) => g.name)) : null;
            // Ni le·la propriétaire, ni soi-même : leur rôle se lit, il ne se change pas d'ici (v1).
            const choixRole = d.admin_du_hub && !m.createur && !m.moi;
            return (
              <li key={m.id} className="flex flex-col gap-2 py-3 first:pt-0 last:pb-0">
                <div className="flex min-w-0 flex-wrap items-center gap-x-3 gap-y-2">
                  <span aria-hidden="true" className="flex-none">
                    <Avatar name={m.name} size={36} />
                  </span>
                  <span className="min-w-0 flex-1 basis-40 font-bold text-encre [overflow-wrap:anywhere]">
                    <NomDePersonne id={m.id} name={m.name} hubId={d.projet.hub_id} className="inline-flex min-h-11 items-center text-encre" />
                    {m.moi && <span className="font-normal text-texte-discret"> (toi)</span>}
                    {m.email && <span className="block text-sm font-normal text-encre-douce [overflow-wrap:anywhere]">{m.email}</span>}
                  </span>
                  <span className="flex flex-wrap gap-1.5">
                    {m.createur && <span className={`${pastille} bg-tuile-ble text-ton-attention`}>Propriétaire</span>}
                    {!choixRole && (
                      <span className={`${pastille} ${m.role === "admin" ? "bg-tuile-lavande text-prune" : "bg-encre/7 text-encre-douce"}`}>{ROLES[m.role]}</span>
                    )}
                    {m.admin_hub && <span className={`${pastille} bg-encre-douce text-white`}>Admin du hub</span>}
                  </span>
                </div>
                {m.groupes.length > 0 && <p className={aide}>{MOTIFS.carried_by_groups(m.moi, m.groupes.map((g) => g.name))}</p>}
                {d.admin_du_hub && m.groupes.length > 0 && (
                  <div className="flex flex-wrap items-start gap-2">
                    {m.groupes.map((g) => {
                      const cle = `${m.id}-${g.id}`;
                      const ouvert = confirmerGroupe?.userId === m.id && confirmerGroupe.groupId === g.id;
                      return ouvert ? (
                        <ConfirmationEnLigne
                          key={g.id}
                          texte={`Sortir ${m.name} du groupe « ${g.name} » ? Cette personne perd l'accès aux projets qu'elle n'a que par ce groupe.`}
                          libelle="Sortir du groupe"
                          danger
                          envoi={sortir.isPending}
                          onConfirmer={() => confirmerSortie(m, g)}
                          onAnnuler={() => {
                            setConfirmerGroupe(null);
                            setCibleGroupe((x) => ({ cle, n: (x?.n ?? 0) + 1 }));
                          }}
                          nommeeParLaQuestion
                        />
                      ) : (
                        <button
                          key={g.id}
                          type="button"
                          data-sortir={cle}
                          onClick={() => setConfirmerGroupe({ userId: m.id, groupId: g.id })}
                          className={`${bouton} bg-white text-alerte ring-2 ring-inset ring-alerte`}
                        >
                          <span aria-hidden="true">Retirer de « {g.name} »</span>
                          <span className="sr-only">Retirer {m.name} du groupe « {g.name} »</span>
                        </button>
                      );
                    })}
                  </div>
                )}
                {(choixRole || peutRetirer || motif || !m.moi) && (
                  <div className="flex flex-wrap items-center gap-2">
                    <GestesPersonne m={m} d={d} annoncer={annoncer} alerter={setAlerte} />
                    {choixRole && (
                      <>
                        <label htmlFor={`${ids}-role-${m.id}`} className="sr-only">
                          Rôle de {m.name} dans le projet
                        </label>
                        <select
                          id={`${ids}-role-${m.id}`}
                          value={m.role}
                          aria-disabled={changer.isPending || undefined}
                          onChange={(e) => changerRole(m, e.target.value as RoleProjet)}
                          className={`${champ} w-auto`}
                        >
                          <option value="member">{ROLES.member}</option>
                          <option value="admin">{ROLES.admin}</option>
                        </select>
                      </>
                    )}
                    {peutRetirer && confirmer !== m.id && (
                      <button
                        type="button"
                        data-retirer={m.id}
                        onClick={() => setConfirmer(m.id)}
                        className={`${bouton} bg-white text-alerte ring-2 ring-inset ring-alerte`}
                      >
                        {m.moi ? "Quitter ce projet" : <span>Retirer<span className="sr-only"> {m.name}</span> du projet</span>}
                      </button>
                    )}
                    {motif && <p className="m-0 text-sm text-encre-douce">{motif}</p>}
                  </div>
                )}
                {confirmer === m.id && (
                  <ConfirmationEnLigne
                    texte={m.moi ? "Te retirer de ce projet ?" : `Retirer ${m.name} de ce projet ? Cette personne n'y aura plus accès.`}
                    libelle={m.moi ? "Me retirer" : "Retirer"}
                    danger
                    envoi={retirer.isPending}
                    onConfirmer={() => confirmerRetrait(m)}
                    onAnnuler={() => {
                      setConfirmer(null);
                      viser(m.id);
                    }}
                    nommeeParLaQuestion
                  />
                )}
              </li>
            );
          })}
        </ul>
      )}
      {alerte && (
        <p key={nAlerte} role="alert" className="m-0 rounded-lg bg-tuile-rose p-3 text-sm font-bold text-ton-erreur">
          {alerte}
        </p>
      )}
      {d.admin_du_hub && (
        <p className={aide}>
          Le rôle choisi ici est celui du projet.{" "}
          <Link to="/hub/reglages/personnes" className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
            Changer le rôle dans le hub
          </Link>
        </p>
      )}
    </section>
  );
}

// Mes notifications pour ce projet, comme le bouton de la v1 sur ma ligne.
function MesNotifications({ d, annoncer }: Section) {
  const basculer = useMesNotifications(d.projet.id, d.projet.hub_id);
  const actives = basculer.isPending && basculer.variables !== undefined ? basculer.variables : !!d.mes_notifications;
  return (
    <section aria-labelledby="mes-notifications-titre" className={`${carte} flex flex-col gap-2`}>
      <h2 id="mes-notifications-titre" className={titreCarte}>
        Tes notifications
      </h2>
      <div className="flex flex-wrap items-center gap-3">
        <button
          type="button"
          role="switch"
          aria-checked={actives}
          aria-label="Notifications de ce projet"
          aria-describedby="mes-notifications-aide"
          aria-disabled={basculer.isPending || undefined}
          onClick={() => {
            if (basculer.isPending) return;
            basculer.mutate(!actives, {
              onSuccess: (n) => annoncer(n ? "Notifications activées pour ce projet." : "Notifications désactivées pour ce projet."),
            });
          }}
          className={`${bouton} ${actives ? "bg-encre text-white" : "bg-white text-encre ring-1 ring-inset ring-encre/14"}`}
        >
          {/* Le nom reste constant ; l'état se lit par aria-checked. */}
          <span aria-hidden="true">{actives ? "Notifications activées" : "Notifications désactivées"}</span>
        </button>
        <p id="mes-notifications-aide" className={aide}>
          Activer ou couper les notifications de ce projet, sans le quitter.
        </p>
      </div>
      {basculer.isError && (
        <p key={basculer.submittedAt} role="alert" className="m-0 text-sm font-bold text-alerte">
          Le réglage n'a pas pu être changé. Réessaie dans un instant.
        </p>
      )}
    </section>
  );
}

function Ajouter({ d, annoncer }: Section) {
  const ids = useId();
  const ajouter = useAjouterPersonnes(d.projet.id, d.projet.hub_id, d.admin_du_hub);
  const [choisis, setChoisis] = useState<number[]>([]);
  const [emails, setEmails] = useState("");
  const [role, setRole] = useState<"member" | "admin">("member");
  const [erreur, setErreur] = useState<string | null>(null);
  const [nErreurs, setNErreurs] = useState(0);
  const [alerte, setAlerte, nAlerte] = useAlerte();
  const champEmails = useRef<HTMLTextAreaElement>(null);
  const occupe = ajouter.isPending;

  useEffect(() => {
    if (nErreurs === 0) return;
    // Le premier champ du formulaire : la recherche de personnes, ou les e-mails.
    const recherche = document.querySelector<HTMLInputElement>(`[data-ajout="${CSS.escape(ids)}"] input[type=search]`);
    (recherche ?? champEmails.current)?.focus();
  }, [nErreurs, ids]);

  const adresses = emails
    .split(/[\s,;]+/)
    .map((e) => e.trim().toLowerCase())
    .filter(Boolean);

  const envoyer = () => {
    if (occupe) return;
    setAlerte(null);
    if (choisis.length === 0 && adresses.length === 0) {
      setErreur(d.admin_du_hub ? "Choisis au moins une personne, ou renseigne une adresse e-mail." : "Choisis au moins une personne.");
      setNErreurs((n) => n + 1);
      return;
    }
    setErreur(null);
    ajouter.mutate(
      { userIds: choisis, emails: d.admin_du_hub ? adresses : [], role },
      {
        onSuccess: (r) => {
          setChoisis([]);
          setEmails("");
          const phrase =
            r.ajoutes === 0 ? "Ces personnes font déjà partie du projet." : r.ajoutes === 1 ? "1 personne a été ajoutée au projet." : `${r.ajoutes} personnes ont été ajoutées au projet.`;
          if (r.refusees.length > 0) setAlerte(`Adresse invalide, ignorée : ${r.refusees.join(", ")}.`);
          annoncer(phrase);
        },
        onError: (e) => setAlerte(refus(e, "Les personnes n'ont pas pu être ajoutées. Ta saisie est gardée.")),
      },
    );
  };

  return (
    <section aria-labelledby={`${ids}-titre`} className={`${carte} flex flex-col gap-4`}>
      <h2 id={`${ids}-titre`} className={titreCarte}>
        Ajouter des personnes
      </h2>
      <form
        noValidate
        onSubmit={(e) => {
          e.preventDefault();
          envoyer();
        }}
        className="flex flex-col gap-4"
        data-ajout={ids}
      >
        {d.candidats.length > 0 ? (
          <ChoixPersonnes
            titre="Personnes du hub à ajouter"
            aideTexte={d.admin_du_hub ? "Elles ont accès aussitôt et reçoivent un e-mail." : "Elles ont accès aussitôt."}
            proposables={d.candidats.map((c) => ({ id: c.id, nom: c.name }))}
            choisis={choisis}
            onChange={(x) => (setChoisis(x), setErreur(null))}
          />
        ) : (
          <p className="m-0 text-sm text-encre-douce">Toutes les personnes du hub font déjà partie du projet.</p>
        )}
        {d.admin_du_hub && (
          <>
            <div className="flex flex-col gap-1">
              <label htmlFor={`${ids}-emails`} className={etiquette}>
                Inviter par e-mail
              </label>
              <textarea
                ref={champEmails}
                id={`${ids}-emails`}
                value={emails}
                onChange={(e) => (setEmails(e.target.value), setErreur(null))}
                readOnly={occupe}
                rows={2}
                aria-describedby={`${ids}-emails-aide`}
                className={`${champ} py-2`}
              />
              <p id={`${ids}-emails-aide`} className={aide}>
                Une adresse par ligne. Un compte est créé au besoin, et la personne reçoit l'invitation.
              </p>
            </div>
            <div className="flex flex-col gap-1">
              <label htmlFor={`${ids}-role`} className={etiquette}>
                Rôle dans le hub d'un nouveau compte
              </label>
              <select id={`${ids}-role`} value={role} onChange={(e) => setRole(e.target.value as "member" | "admin")} className={`${champ} sm:w-72`}>
                <option value="member">Membre</option>
                <option value="admin">Admin</option>
              </select>
              <p className={aide}>Il ne change pas le rôle d'une personne déjà dans le hub.</p>
            </div>
          </>
        )}
        {erreur && (
          <p key={nErreurs} role="alert" className="m-0 text-sm font-bold text-alerte">
            {erreur}
          </p>
        )}
        {alerte && (
          <p key={nAlerte} role="alert" className="m-0 rounded-lg bg-tuile-rose p-3 text-sm font-bold text-ton-erreur">
            {alerte}
          </p>
        )}
        <div>
          <button type="submit" aria-disabled={occupe || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
            {occupe ? "Ajout…" : "Ajouter au projet"}
          </button>
        </div>
      </form>
    </section>
  );
}
