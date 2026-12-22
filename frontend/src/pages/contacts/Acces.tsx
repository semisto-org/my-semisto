import { useEffect, useRef, useState, type ReactNode, type RefObject } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { ApiError } from "../../api/client";
import {
  accesKey,
  useActiverDansLeHub,
  useAjouterAuProjet,
  useContactAcces,
  usePriseIdentite,
  usePromouvoirContact,
  useRetirerDuProjet,
  type ContactAcces,
} from "../../api/contacts";
import {
  useChangerRole,
  useLienConnexion,
  useRetirerPersonne,
  useSetProjectRole,
  useSetProjectsAccess,
  type ProjectRole,
  type ProjectsAccess,
} from "../../api/hubReglages";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { bouton, carte, focus, Lien, pluriel } from "../academy/annuaire/Cadre";
import { champ } from "../hub/CadreReglages";
import { AccesLentilles } from "../hub/Personnes";

// v2 (C4) : l'onglet Accès de la fiche d'une personne, d'après la maquette
// « Fiche contact et accès » et les gestes v1 de la fiche (`contacts/_detail`).
// Réservé aux admins du hub. Quatre blocs : My Semisto (l'espace membre et
// l'ouverture en son nom), le hub (actif ou non, rôle, lentilles, lien de
// connexion, départ), ses projets du hub, et « Ce que X voit ».
//
// Les gestes des Réglages du hub sont repris tels quels (lentilles, rôle,
// départ, lien de connexion) : mêmes routes, mêmes gardes côté serveur.

const titreBloc = "m-0 text-lg font-black text-encre focus:outline-none";
const secondaire = `${bouton} border border-encre/20 text-encre aria-disabled:opacity-60`;
const principal = `${bouton} bg-encre text-white aria-disabled:opacity-60`;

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
const message = (x: unknown, defaut: string) => (x instanceof ApiError && MESSAGES[x.code]) || defaut;

// Une alerte qui prend le focus ; la même deux fois de suite se relit.
function useAlerte() {
  const [erreur, setErreur] = useState<{ texte: string; n: number } | null>(null);
  const ref = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (erreur) ref.current?.focus();
  }, [erreur]);
  const poser = (texte: string | null) => setErreur((a) => (texte ? { texte, n: (a?.n ?? 0) + 1 } : null));
  const rendu = erreur ? (
    <p key={erreur.n} ref={ref} role="alert" tabIndex={-1} className="m-0 text-sm font-bold text-encre focus:outline-none">
      {erreur.texte}
    </p>
  ) : null;
  return [rendu, poser] as const;
}

export function Acces({ id }: { id: number }) {
  const requete = useContactAcces(id);
  const [annonce, setAnnonce] = useState("");
  // Le même message deux fois de suite se relit (espace insécable alterné).
  const annoncer = (t: string) => setAnnonce((a) => (t && a === t ? `${t}\u00a0` : t));

  if (requete.isPending)
    return (
      <p role="status" className="m-0 text-texte-discret">
        Chargement des accès…
      </p>
    );
  if (requete.isError || !requete.data)
    return (
      <div role="alert" className="flex flex-wrap items-center gap-3">
        <p className="m-0">Impossible de charger les accès.</p>
        <button type="button" onClick={() => void requete.refetch()} className={principal}>
          Réessayer
        </button>
      </div>
    );

  const a = requete.data;
  return (
    <div className="grid min-w-0 grid-cols-1 gap-4 lg:grid-cols-[minmax(0,1fr)_320px]" data-testid="onglet-acces-contenu">
      <div className="flex min-w-0 flex-col gap-4">
        <MySemisto a={a} annoncer={annoncer} />
        <Hub a={a} annoncer={annoncer} />
        <Projets a={a} annoncer={annoncer} />
      </div>
      <Voit a={a} />
      <p role="status" className="sr-only">
        {annonce}
      </p>
    </div>
  );
}

function Bloc({
  titre,
  titreRef,
  id,
  children,
  testId,
}: {
  titre: string;
  titreRef?: RefObject<HTMLHeadingElement | null>;
  id: string;
  children: ReactNode;
  testId?: string;
}) {
  return (
    <section aria-labelledby={id} className={`${carte} flex min-w-0 flex-col gap-3 p-5 sm:p-6`} data-testid={testId}>
      <h2 id={id} ref={titreRef} tabIndex={-1} className={titreBloc}>
        {titre}
      </h2>
      {children}
    </section>
  );
}

type Props = { a: ContactAcces; annoncer: (t: string) => void };

// L'espace membre (v1 `_portal_toggle`) : on promeut, on ne rétrograde pas.
// Puis « Ouvrir My Semisto au nom de » (v1 `impersonate`).
function MySemisto({ a, annoncer }: Props) {
  const client = useQueryClient();
  const promouvoir = usePromouvoirContact();
  const prise = usePriseIdentite(a.contact.id);
  const [confirmer, setConfirmer] = useState(false);
  const declencheur = useRef<HTMLButtonElement>(null);
  const titre = useRef<HTMLHeadingElement>(null);
  const [alerte, setErreur] = useAlerte();
  const etat = a.my_semisto.etat;

  const lancerPromotion = () =>
    promouvoir.mutate(a.contact.id, {
      onSuccess: () => {
        setConfirmer(false);
        annoncer(`${a.contact.nom} est maintenant membre de l'ASBL.`);
        // Le bouton disparaît avec la confirmation : le focus va au titre du bloc.
        titre.current?.focus();
        void client.invalidateQueries({ queryKey: accesKey(a.contact.id) });
        void client.invalidateQueries({ queryKey: ["contacts", "fiche", a.contact.id] });
      },
      onError: () => setErreur("La promotion n'a pas abouti. Réessaie."),
    });

  // L'onglet s'ouvre DANS le geste (sinon le navigateur le bloque), puis
  // reçoit l'adresse du jeton ; un refus le referme.
  // Pour une personne active du hub (superadmin seulement), c'est la prise
  // d'identité d'équipe : le serveur bascule la session de CE navigateur, l'app
  // se recharge ici même, sous le bandeau « Quitter ».
  const equipe = a.prise_identite.mode === "team";
  const ouvrirEnSonNom = () => {
    if (prise.isPending) return;
    setErreur(null);
    const onglet = equipe ? null : window.open("about:blank", "_blank");
    if (onglet) onglet.opener = null;
    prise.mutate(undefined, {
      onSuccess: (r) => {
        if (r.mode === "team") {
          window.location.assign(r.redirect);
          return;
        }
        if (onglet) onglet.location.href = r.url;
        else window.open(r.url, "_blank", "noopener");
        annoncer(`My Semisto s'ouvre au nom de ${a.contact.prenom} dans un nouvel onglet, pour ${Math.round(r.expire_dans / 60)} minutes.`);
      },
      onError: (x) => {
        onglet?.close();
        setErreur(message(x, "My Semisto n'a pas pu s'ouvrir en son nom. Réessaie."));
      },
    });
  };

  return (
    <Bloc titre="Espace membre My Semisto" id="t-acces-my-semisto" titreRef={titre} testId="acces-my-semisto">
      {etat === "membre" ? (
        <p className="m-0 text-encre">
          <span className="font-bold text-ton-succes">Membre de l'ASBL.</span> Son espace membre est ouvert.
        </p>
      ) : etat === "sans_email" ? (
        <p className="m-0 text-encre-douce">Sans adresse e-mail, pas d'espace membre. Ajoute-la avec « Modifier ».</p>
      ) : (
        <>
          <p className="m-0 text-encre-douce">Pas membre de l'ASBL : son espace membre n'est pas ouvert.</p>
          <div>
            <button
              ref={declencheur}
              type="button"
              aria-expanded={confirmer}
              onClick={() => setConfirmer((o) => !o)}
              className={secondaire}
              data-testid="promouvoir"
            >
              Promouvoir en membre
            </button>
          </div>
          {confirmer && (
            <ConfirmationEnLigne
              texte={`Promouvoir ${a.contact.nom} en membre de l'ASBL ? L'adhésion est offerte et un e-mail de bienvenue lui est envoyé.`}
              libelle="Promouvoir"
              envoi={promouvoir.isPending}
              testId="confirmer-promotion"
              onConfirmer={lancerPromotion}
              onAnnuler={() => {
                setConfirmer(false);
                declencheur.current?.focus();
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
              onClick={ouvrirEnSonNom}
              aria-disabled={prise.isPending || undefined}
              aria-label={
                equipe ? `Ouvrir My Semisto au nom de ${a.contact.prenom}` : `Ouvrir My Semisto au nom de ${a.contact.prenom}, dans un nouvel onglet`
              }
              className={secondaire}
              data-testid="prise-identite"
            >
              {prise.isPending ? "Ouverture…" : `Ouvrir My Semisto au nom de ${a.contact.prenom}`}
            </button>
          </div>
          <p className="m-0 text-sm text-texte-discret" data-testid="prise-identite-aide">
            {equipe
              ? `Tu vois tout ce que ${a.contact.prenom} voit, et tu agis à sa place. Noté dans l'activité de la fiche ; « Quitter » y met fin.`
              : a.prise_identite.partielle
                ? `Son espace membre seulement : l'application de l'équipe ne s'ouvre en son nom que pour un superadmin. Un lien valable 5 minutes, noté dans l'activité de la fiche.`
                : "Un lien valable 5 minutes, noté dans l'activité de la fiche."}
          </p>
        </div>
      )}
      {alerte}
    </Bloc>
  );
}

// Le hub : actif ou non, le rôle, les lentilles d'ici, le lien de connexion
// et le départ. Les gestes sont ceux des Réglages (Personnes et rôles).
function Hub({ a, annoncer }: Props) {
  const h = a.hub;
  const activer = useActiverDansLeHub(a.contact.id);
  const changerRole = useChangerRole();
  const setProjectsAccess = useSetProjectsAccess();
  const retirer = useRetirerPersonne();
  const lien = useLienConnexion();
  const [confirmer, setConfirmer] = useState<null | "activer" | "retirer" | "role">(null);
  const titre = useRef<HTMLHeadingElement>(null);
  const declencheur = useRef<HTMLButtonElement>(null);
  const caseRole = useRef<HTMLInputElement>(null);
  const [alerte, setErreur] = useAlerte();
  const occupe = activer.isPending || changerRole.isPending || setProjectsAccess.isPending || retirer.isPending || lien.isPending;

  const fermer = (rendre: RefObject<HTMLElement | null> = declencheur) => {
    setConfirmer(null);
    rendre.current?.focus();
  };

  const lancerActivation = () => {
    if (occupe) return;
    setErreur(null);
    activer.mutate(undefined, {
      onSuccess: (r) => {
        setConfirmer(null);
        annoncer(
          r.invite
            ? `${a.contact.nom} est invité·e dans le hub : l'invitation est partie par e-mail.`
            : `${a.contact.nom} est maintenant actif·ve dans le hub.`,
        );
        titre.current?.focus();
      },
      onError: (x) => setErreur(message(x, "L'activation n'a pas abouti. Réessaie.")),
    });
  };

  const role = (v: "admin" | "member") => {
    if (occupe || !h.membership_id) return;
    setErreur(null);
    changerRole.mutate(
      { id: h.membership_id, role: v },
      {
        onSuccess: () => {
          setConfirmer(null);
          annoncer(v === "admin" ? `${a.contact.nom} est admin du hub.` : `${a.contact.nom} est membre du hub.`);
          caseRole.current?.focus();
        },
        onError: (x) => setErreur(`Rôle inchangé. ${message(x, "Le rôle n'a pas pu être changé. Réessaie.")}`),
      },
    );
  };

  const changeProjectsAccess = (level: ProjectsAccess) => {
    if (occupe || !h.membership_id) return;
    setErreur(null);
    annoncer("");
    setProjectsAccess.mutate(
      { id: h.membership_id, projectsAccess: level },
      {
        onSuccess: () => annoncer(`Projets de ${a.contact.nom} : ${PROJECTS_ACCESS_LABELS[level]}.`),
        onError: (x) => setErreur(`Niveau inchangé. ${message(x, "Le niveau Projets n'a pas pu être changé. Réessaie.")}`),
      },
    );
  };

  const lancerRetrait = () => {
    if (occupe || !h.membership_id) return;
    setErreur(null);
    retirer.mutateAsync(h.membership_id).then(
      () => {
        setConfirmer(null);
        annoncer(`${a.contact.nom} a été retiré·e du hub.`);
        titre.current?.focus();
      },
      (x: unknown) => setErreur(`Pas retiré·e. ${message(x, "La personne n'a pas pu être retirée. Réessaie.")}`),
    );
  };

  const envoyerLien = () => {
    if (occupe || !h.membership_id) return;
    setErreur(null);
    annoncer("");
    lien.mutate(h.membership_id, {
      onSuccess: () => annoncer(`Lien de connexion envoyé à ${a.contact.nom}.`),
      onError: () => setErreur("Le lien de connexion n'est pas parti. Réessaie."),
    });
  };

  return (
    <Bloc titre={`Hub ${h.nom}`} id="t-acces-hub" titreRef={titre} testId="acces-hub">
      {!h.actif ? (
        <>
          <p className="m-0 text-encre-douce">{a.compte ? "A un compte My Semisto, mais n'est pas actif·ve dans ce hub." : "Pas encore de compte My Semisto."}</p>
          {a.activer.possible ? (
            <>
              <div>
                <button
                  ref={declencheur}
                  type="button"
                  aria-expanded={a.activer.nouveau_compte ? confirmer === "activer" : undefined}
                  aria-disabled={occupe || undefined}
                  onClick={() => (a.activer.nouveau_compte ? setConfirmer((c) => (c === "activer" ? null : "activer")) : lancerActivation())}
                  className={principal}
                  data-testid="activer"
                >
                  {activer.isPending && !confirmer ? "Activation…" : "Activer dans le hub"}
                </button>
              </div>
              {confirmer === "activer" && (
                <ConfirmationEnLigne
                  texte={`Créer le compte de ${a.contact.nom} et lui envoyer une invitation par e-mail ?`}
                  libelle="Créer et inviter"
                  envoi={activer.isPending}
                  testId="confirmer-activation"
                  onConfirmer={lancerActivation}
                  onAnnuler={() => fermer()}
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
                ref={caseRole}
                type="checkbox"
                checked={h.role === "admin"}
                aria-disabled={changerRole.isPending || h.seul_admin || undefined}
                aria-describedby={h.seul_admin ? "acces-seul-admin" : "acces-role-aide"}
                onChange={(e) => {
                  if (h.seul_admin || changerRole.isPending) return;
                  const v = e.target.checked ? "admin" : "member";
                  // Se retirer soi-même le rôle d'admin ferme cet onglet : on le confirme.
                  if (h.moi && v === "member") setConfirmer("role");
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
            {confirmer === "role" && (
              <ConfirmationEnLigne
                texte="Redevenir membre ? Tu ne pourras plus ouvrir les réglages du hub ni cet onglet."
                libelle="Redevenir membre"
                envoi={changerRole.isPending}
                onConfirmer={() => role("member")}
                onAnnuler={() => fermer(caseRole)}
              />
            )}
          </div>
          {h.membership_id !== undefined && (
            <AccesLentilles membershipId={h.membership_id} nom={a.contact.nom} accordees={h.lentilles ?? []} lentilles={a.lentilles} annoncer={annoncer} />
          )}
          <div className="flex flex-wrap gap-2 border-t border-encre/10 pt-3">
            <button type="button" onClick={envoyerLien} aria-disabled={occupe || undefined} className={secondaire} data-testid="lien-connexion">
              {lien.isPending ? "Envoi…" : "Envoyer un lien de connexion"}
            </button>
            <button
              ref={declencheur}
              type="button"
              aria-expanded={confirmer === "retirer"}
              onClick={() => setConfirmer((c) => (c === "retirer" ? null : "retirer"))}
              className={`${bouton} border border-encre/20 text-encre`}
              data-testid="retirer-du-hub"
            >
              Retirer du hub
            </button>
          </div>
          {confirmer === "retirer" && (
            <ConfirmationEnLigne
              texte={`Retirer ${a.contact.nom} de ce hub ? Ses accès au hub et à ses projets sont coupés ; son compte et ce qu'elle a écrit restent.`}
              libelle="Retirer du hub"
              danger
              envoi={retirer.isPending}
              testId="confirmer-retrait-hub"
              onConfirmer={lancerRetrait}
              onAnnuler={() => fermer()}
            />
          )}
        </>
      )}
      {alerte}
    </Bloc>
  );
}

// Ses projets du hub : retirer (sous les gardes de l'API des projets) et
// ajouter à n'importe quel projet actif du hub.
function Projets({ a, annoncer }: Props) {
  const ajouter = useAjouterAuProjet(a.contact.id);
  const retirer = useRetirerDuProjet(a.contact.id);
  const setProjectRole = useSetProjectRole();
  const [choix, setChoix] = useState("");
  const titre = useRef<HTMLHeadingElement>(null);
  const [alerte, setErreur] = useAlerte();
  const occupe = ajouter.isPending || retirer.isPending || setProjectRole.isPending;

  const lancerAjout = () => {
    if (occupe) return;
    const projet = a.projets_ajoutables.find((p) => String(p.id) === choix);
    if (!projet) {
      setErreur("Choisis d'abord un projet.");
      return;
    }
    setErreur(null);
    ajouter.mutate(projet.id, {
      onSuccess: () => {
        setChoix("");
        annoncer(`${a.contact.nom} est ajouté·e au projet « ${projet.nom} ».`);
      },
      onError: (x) => setErreur(message(x, "L'ajout n'a pas abouti. Réessaie.")),
    });
  };

  const changeRole = (p: ContactAcces["projets"][number], role: ProjectRole) => {
    if (occupe || !a.hub.user_id) return;
    setErreur(null);
    annoncer("");
    setProjectRole.mutate(
      { projectId: p.id, userId: a.hub.user_id, role },
      {
        onSuccess: () => annoncer(`${a.contact.nom} : ${PROJECT_ROLE_LABELS[role]} de « ${p.nom} ».`),
        onError: (x) => setErreur(`Rôle inchangé. ${message(x, "Le rôle n'a pas pu être changé. Réessaie.")}`),
      },
    );
  };

  const lancerRetrait = (p: ContactAcces["projets"][number]) => {
    if (occupe) return;
    setErreur(null);
    retirer.mutate(p.id, {
      onSuccess: () => {
        annoncer(`${a.contact.nom} est retiré·e du projet « ${p.nom} ».`);
        titre.current?.focus();
      },
      onError: (x) => setErreur(message(x, "Le retrait n'a pas abouti. Réessaie.")),
    });
  };

  return (
    <Bloc titre="Projets" id="t-acces-projets" titreRef={titre} testId="acces-projets">
      {!a.hub.actif ? (
        <p className="m-0 text-encre-douce">Active la personne dans le hub pour l'ajouter à des projets.</p>
      ) : (
        <>
          {a.projets.length === 0 ? (
            <p className="m-0 text-encre-douce">Dans aucun projet du hub.</p>
          ) : (
            <ul className="m-0 flex list-none flex-col divide-y divide-encre/10 p-0">
              {a.projets.map((p) => {
                const raison = p.dernier_humain
                  ? "Dernière personne du projet."
                  : p.groupes.length > 0
                    ? `Porté·e par ${p.groupes.length > 1 ? "les groupes" : "le groupe"} ${p.groupes.join(", ")}.`
                    : null;
                return (
                  <li key={p.id} className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1 py-2" data-testid="acces-projet">
                    <span className="min-w-0">
                      <Lien
                        url={p.url}
                        className={`inline-flex min-h-11 items-center font-bold text-encre underline-offset-2 hover:underline ${focus} [overflow-wrap:anywhere]`}
                      >
                        {p.nom}
                      </Lien>
                      {p.archive && <span className="ml-2 rounded-full bg-tuile-lavande px-2 py-0.5 text-xs text-encre-douce">Archivé</span>}
                      {raison && (
                        <span id={`raison-${p.id}`} className="block text-sm text-texte-discret">
                          {raison}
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
                        className={`${champ} w-auto`}
                        data-testid="acces-projet-role"
                      >
                        <option value="member">{PROJECT_ROLE_LABELS.member}</option>
                        <option value="admin">{PROJECT_ROLE_LABELS.admin}</option>
                      </select>
                      <button
                        type="button"
                        onClick={() =>
                          raison
                            ? setErreur(`${raison} ${raison.startsWith("Dernière") ? MESSAGES.last_member : MESSAGES.carried_by_groups}`)
                            : lancerRetrait(p)
                        }
                        aria-disabled={occupe || raison !== null || undefined}
                        aria-describedby={raison ? `raison-${p.id}` : undefined}
                        aria-label={`Retirer du projet ${p.nom}`}
                        className={secondaire}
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
              <ListeCherchable
                etiquette="Ajouter à un projet"
                options={[{ valeur: "", libelle: "Choisir un projet…" }, ...a.projets_ajoutables.map((p) => ({ valeur: String(p.id), libelle: p.nom }))]}
                valeur={choix}
                onChoisir={setChoix}
                testId="projet-a-ajouter"
                className="min-w-48 flex-1 basis-56"
              />
              <button type="button" onClick={lancerAjout} aria-disabled={occupe || undefined} className={principal} data-testid="ajouter-projet">
                {ajouter.isPending ? "Ajout…" : "Ajouter"}
              </button>
            </div>
          )}
        </>
      )}
      {alerte}
    </Bloc>
  );
}

// « Ce que X voit » : un résumé, en lecture, de ce que ces accès lui ouvrent.
function Voit({ a }: { a: ContactAcces }) {
  const v = a.voit;
  const lignes: { oui: boolean; texte: string }[] = [
    { oui: v.espace_membre, texte: v.espace_membre ? "Son espace membre My Semisto" : "Pas d'espace membre" },
    { oui: v.application, texte: v.application ? `L'application de l'équipe du hub ${a.hub.nom}` : `Rien du hub ${a.hub.nom}` },
  ];
  if (v.application) {
    lignes.push({ oui: v.projets > 0, texte: pluriel(v.projets, "projet comme membre", "projets comme membre", "Aucun projet comme membre") });
    lignes.push({
      oui: v.projets_lisibles > 0,
      texte: pluriel(v.projets_lisibles, "projet du hub en lecture", "projets du hub en lecture", "Aucun projet du hub en lecture"),
    });
    lignes.push({
      oui: v.lentilles.length > 0,
      texte: v.lentilles.length > 0 ? `${v.lentilles.length > 1 ? "Les lentilles" : "La lentille"} ${v.lentilles.join(", ")}` : "Aucune lentille",
    });
    lignes.push({ oui: v.admin, texte: v.admin ? "Les réglages du hub" : "Pas les réglages du hub" });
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
        {lignes.map((l) => (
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
