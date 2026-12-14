import { useEffect, useId, useMemo, useRef, useState, type FormEvent } from "react";
import { useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { envoyerFichier } from "../../api/envoiDirect";
import {
  useAffecter,
  useBasculerLentille,
  useChangerRole,
  useInviter,
  useLienConnexion,
  usePoserAvatar,
  useReglagesPersonnes,
  useRetirerAvatar,
  useRetirerPersonne,
  type Lentille,
  type Personne,
  type ProjetAffectable,
  type ProjectsAccess,
  useSetProjectsAccess,
} from "../../api/hubReglages";
import { initials } from "../../ui/Avatar";
import { bouton, CadreReglages, carte, champ, etiquette, focus, lienDiscret, useAdminDuHub } from "./CadreReglages";

// C0: the projects level of a person, as the screen names it.
const PROJECTS_ACCESS_LABELS: Record<ProjectsAccess, string> = { own: "Ses projets", all: "Tous les projets" };

// « Personnes et rôles » des Réglages du hub, d'après l'écran v1
// `/hub_settings/people` (qui redirige ici, comme l'étape `invitation_assignments/new` vers `?affecter=`) : la liste des personnes du hub (nom, adresse de
// connexion, dernière visite), leur rôle, leurs lentilles, et par personne le
// lien de connexion, l'avatar et le retrait du hub. Puis l'invitation de
// plusieurs personnes avec un mot d'accompagnement, suivie de l'étape « Et
// maintenant, dans quels projets ? ». Réservé aux admins du hub.

const sansAccents = (t: string) =>
  t
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase();

const MESSAGES_ERREUR: Record<string, string> = {
  last_admin: "Le hub garde au moins un·e admin : nomme quelqu'un d'autre avant.",
};
const messageErreur = (x: unknown, defaut: string) => (x instanceof ApiError && MESSAGES_ERREUR[x.code]) || defaut;

export function Personnes() {
  const admin = useAdminDuHub();
  const requete = useReglagesPersonnes(admin === true);
  const h1 = useRef<HTMLHeadingElement>(null);
  const [annonce, setAnnonce] = useState("");
  const [recherche, setRecherche] = useState("");
  // Après un retrait, le focus va à la ligne qui prend sa place (ou au titre de
  // la liste), une fois la liste relue sans la personne.
  const [retiree, setRetiree] = useState<{ id: number; index: number; n: number } | null>(null);
  const focusPose = useRef(0);
  const [, setParams] = useSearchParams();
  const d = requete.data;

  const visibles = useMemo(() => {
    const q = sansAccents(recherche.trim());
    if (!d) return [];
    return q ? d.personnes.filter((p) => sansAccents(`${p.nom} ${p.email}`).includes(q)) : d.personnes;
  }, [d, recherche]);

  useEffect(() => {
    if (!retiree || !d || focusPose.current === retiree.n) return;
    if (d.personnes.some((p) => p.membership_id === retiree.id)) return;
    focusPose.current = retiree.n;
    const suivante = visibles[Math.min(retiree.index, visibles.length - 1)];
    const cible = (suivante && document.getElementById(`actions-${suivante.membership_id}`)) ?? document.getElementById("personnes-liste");
    cible?.focus();
  }, [d, retiree, visibles]);

  return (
    <CadreReglages titre="Personnes et rôles" ecran="personnes" admin={admin} requete={requete} h1={h1}>
      {(donnees) => (
        <>
          <p role="status" className="m-0 font-bold text-encre empty:sr-only">
            {annonce}
          </p>
          <section aria-labelledby="personnes-liste" className="flex flex-col gap-3">
            <div className="flex flex-wrap items-end justify-between gap-3">
              <h2 id="personnes-liste" tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
                Personnes du hub <span className="font-normal text-texte-discret">({donnees.personnes.length})</span>
              </h2>
              <div className="flex w-full min-w-0 flex-col gap-1 sm:w-72">
                <label htmlFor="personnes-recherche" className={etiquette}>
                  Chercher une personne
                </label>
                <input
                  id="personnes-recherche"
                  type="search"
                  value={recherche}
                  onChange={(e) => setRecherche(e.target.value)}
                  placeholder="Nom ou adresse"
                  className={champ}
                />
              </div>
            </div>
            <NoteLentilles lentilles={donnees.lentilles} />
            {visibles.length === 0 ? (
              <p className="m-0 rounded-xl border border-dashed border-encre/20 px-4 py-6 text-center text-encre-douce">Personne ne correspond à « {recherche.trim()} ».</p>
            ) : (
              <ul className={`${carte} m-0 list-none divide-y divide-loam-900/10 p-0`}>
                {visibles.map((p, index) => (
                  <Ligne
                    key={p.membership_id}
                    p={p}
                    lentilles={donnees.lentilles}
                    annoncer={setAnnonce}
                    retiree={(texte) => {
                      setAnnonce(texte);
                      setRetiree((r) => ({ id: p.membership_id, index, n: (r?.n ?? 0) + 1 }));
                    }}
                    roleRetire={() => h1.current?.focus()}
                    affecter={() => setParams({ affecter: String(p.user_id) })}
                  />
                ))}
              </ul>
            )}
          </section>
          <Inviter projets={donnees.projets} personnes={donnees.personnes} periodeCalme={donnees.periode_calme} annoncer={setAnnonce} />
        </>
      )}
    </CadreReglages>
  );
}

// Ce que donne une lentille, dit là où on l'attribue (v1 #1059) : seule celle
// du design en a besoin, sa portée dépasse les projets dont on est membre.
function NoteLentilles({ lentilles }: { lentilles: Lentille[] }) {
  const design = lentilles.find((l) => l.cle === "conceptio");
  if (!design) return null;
  return (
    <p className="m-0 rounded-xl border border-encre/10 bg-fond-vide px-4 py-3 text-sm text-encre-douce">
      L'accès « {design.libelle} » est le droit de coordination de l'équipe design : la personne voit et coordonne tous les chantiers design du hub, même
      ceux dont elle n'est pas membre (noter la prochaine étape, faire passer une phase). Un étudiant du cursus n'en a pas besoin : son exercice s'ouvre par son
      projet.
    </p>
  );
}

// L'image de l'avatar, et ses initiales quand elle ne charge pas (fichier absent du disque : repli de la v1, #254).
function Pastille({ p }: { p: Personne }) {
  const [cassee, setCassee] = useState(false);
  if (p.avatar_url && !cassee) return <img src={p.avatar_url} alt="" onError={() => setCassee(true)} className="h-11 w-11 flex-none rounded-full object-cover" />;
  return (
    <span aria-hidden="true" className="inline-flex h-11 w-11 flex-none items-center justify-center rounded-full bg-encre text-sm font-bold text-white">
      {initials(p.nom)}
    </span>
  );
}

type Confirmation = "retirer" | "avatar" | "role" | null;

function Ligne({
  p,
  lentilles,
  annoncer,
  retiree,
  roleRetire,
  affecter,
}: {
  p: Personne;
  lentilles: Lentille[];
  annoncer: (t: string) => void;
  retiree: (t: string) => void;
  roleRetire: () => void;
  affecter: () => void;
}) {
  const changerRole = useChangerRole();
  const setProjectsAccess = useSetProjectsAccess();
  const retirer = useRetirerPersonne();
  const lien = useLienConnexion();
  const poser = usePoserAvatar();
  const retirerAvatar = useRetirerAvatar();
  const [menu, setMenu] = useState(false);
  const [confirmer, setConfirmer] = useState<Confirmation>(null);
  const [envoiAvatar, setEnvoiAvatar] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const idMenu = useId();
  const actions = useRef<HTMLButtonElement>(null);
  const fichier = useRef<HTMLInputElement>(null);
  const question = useRef<HTMLParagraphElement>(null);
  const alerte = useRef<HTMLParagraphElement>(null);
  const occupe = changerRole.isPending || setProjectsAccess.isPending || retirer.isPending || lien.isPending || poser.isPending || retirerAvatar.isPending || envoiAvatar;

  useEffect(() => {
    if (erreur) alerte.current?.focus();
  }, [erreur]);
  useEffect(() => {
    if (confirmer) question.current?.focus();
  }, [confirmer]);

  const fermerMenu = (rendre = true) => {
    setMenu(false);
    if (rendre) requestAnimationFrame(() => actions.current?.focus());
  };
  const annuler = () => {
    setConfirmer(null);
    requestAnimationFrame(() => actions.current?.focus());
  };

  const role = (nouveau: "admin" | "member") => {
    if (occupe) return;
    setErreur(null);
    annoncer("");
    // Une promesse : se retirer le rôle d'admin ferme l'écran (la ligne se démonte).
    changerRole.mutateAsync({ id: p.membership_id, role: nouveau }).then(
      () => {
        setConfirmer(null);
        annoncer(`Rôle mis à jour : ${p.nom} est ${nouveau === "admin" ? "admin" : "membre"}.`);
        if (p.moi && nouveau === "member") roleRetire();
      },
      (x: unknown) => setErreur(`Rôle inchangé. ${messageErreur(x, "Le rôle n'a pas pu être changé. Réessaie.")}`),
    );
  };

  const changeProjectsAccess = (level: ProjectsAccess) => {
    if (occupe) return;
    setErreur(null);
    annoncer("");
    setProjectsAccess.mutate(
      { id: p.membership_id, projectsAccess: level },
      {
        onSuccess: () => annoncer(`Projets de ${p.nom} : ${PROJECTS_ACCESS_LABELS[level]}.`),
        onError: (x: unknown) => setErreur(`Niveau inchangé. ${messageErreur(x, "Le niveau Projets n'a pas pu être changé. Réessaie.")}`),
      },
    );
  };

  const lancerRetrait = () => {
    if (occupe) return;
    setErreur(null);
    // Une promesse et non les rappels de `mutate` : la ligne disparaît avec la
    // liste relue, et les rappels d'un composant démonté ne sont jamais appelés.
    retirer.mutateAsync(p.membership_id).then(
      () => retiree(`${p.nom} a été retiré·e du hub.`),
      (x: unknown) => setErreur(`Pas retiré·e. ${messageErreur(x, "La personne n'a pas pu être retirée. Réessaie.")}`),
    );
  };

  const envoyerLien = () => {
    fermerMenu();
    if (occupe) return;
    setErreur(null);
    annoncer("");
    lien.mutate(p.membership_id, {
      onSuccess: () => annoncer(`Lien de connexion envoyé à ${p.nom}.`),
      onError: () => setErreur("Le lien de connexion n'est pas parti. Réessaie."),
    });
  };

  const choisirAvatar = async (f: File | undefined) => {
    if (!f) return;
    if (fichier.current) fichier.current.value = "";
    setErreur(null);
    annoncer("");
    if (!["image/png", "image/jpeg", "image/webp", "image/gif"].includes(f.type)) {
      setErreur("Avatar inchangé : choisis une image PNG, JPEG, WebP ou GIF.");
      return;
    }
    if (f.size > 5 * 1024 * 1024) {
      setErreur("Avatar inchangé : l'image dépasse 5 Mo.");
      return;
    }
    setEnvoiAvatar(true);
    try {
      const signedId = await envoyerFichier(f, { hubId: null });
      await poser.mutateAsync({ id: p.membership_id, signedId });
      annoncer(`Avatar de ${p.nom} mis à jour.`);
      actions.current?.focus();
    } catch {
      setErreur("Avatar inchangé : l'image n'a pas pu être envoyée. Réessaie.");
    } finally {
      setEnvoiAvatar(false);
    }
  };

  const lancerRetraitAvatar = () => {
    if (occupe) return;
    setErreur(null);
    retirerAvatar.mutate(p.membership_id, {
      onSuccess: () => {
        annoncer(`Avatar de ${p.nom} retiré.`);
        annuler();
      },
      onError: () => setErreur("Avatar toujours là : il n'a pas pu être retiré. Réessaie."),
    });
  };

  return (
    <li className="relative flex flex-col gap-3 px-4 py-3" data-testid="personne">
      <div className="flex flex-wrap items-center gap-x-3 gap-y-2">
        <span className="flex min-w-0 flex-1 basis-56 items-center gap-3">
          <Pastille p={p} />
          <span className="flex min-w-0 flex-col">
            <span className="break-words font-bold text-encre">
              {p.nom}
              {p.moi && <span className="font-normal text-texte-discret"> (toi)</span>}
            </span>
            <span className="break-all text-sm text-texte-discret">
              <span className="text-texte-discret">Connexion : </span>
              {p.email}
            </span>
            <span className="text-sm text-texte-discret">{p.vu}</span>
          </span>
        </span>
        <div className="flex min-w-0 flex-wrap items-end gap-x-3 gap-y-2">
          <div className="flex flex-col gap-0.5">
            <label htmlFor={`role-${p.membership_id}`} className="text-xs font-bold text-texte-discret">
              Rôle <span className="sr-only">de {p.nom}</span>
            </label>
            <select
              id={`role-${p.membership_id}`}
              value={p.role}
              aria-disabled={changerRole.isPending || undefined}
              aria-describedby={p.seul_admin ? `seul-admin-${p.membership_id}` : undefined}
              onChange={(e) => {
                const v = e.target.value as "admin" | "member";
                // Se retirer soi-même le rôle d'admin ferme cet écran : on le confirme.
                if (p.moi && v === "member") setConfirmer("role");
                else role(v);
              }}
              className={`${champ} w-auto`}
            >
              <option value="member">Membre</option>
              <option value="admin">Admin</option>
            </select>
          </div>
          {/* C0 : le niveau Projets, en boutons radio comme sur la maquette. */}
          <fieldset className="m-0 flex min-w-0 flex-col gap-0.5 border-0 p-0" data-testid="projects-access" aria-disabled={setProjectsAccess.isPending || undefined}>
            <legend className="mb-0.5 p-0 text-xs font-bold text-texte-discret">
              Niveau Projets <span className="sr-only">de {p.nom}</span>
            </legend>
            <div className="flex flex-wrap gap-x-3">
              {(["own", "all"] as const).map((level) => (
                <label key={level} className="inline-flex min-h-11 items-center gap-2 text-sm text-encre">
                  <input
                    type="radio"
                    name={`projects-access-${p.membership_id}`}
                    value={level}
                    checked={p.projects_access === level}
                    onChange={() => changeProjectsAccess(level)}
                    className="h-4 w-4 accent-prune"
                  />
                  {PROJECTS_ACCESS_LABELS[level]}
                </label>
              ))}
            </div>
          </fieldset>
          {/* Le menu se place par rapport à la ligne : sur téléphone, il en prend la largeur. */}
          <div
            onKeyDown={(e) => {
              if (e.key === "Escape" && menu) {
                e.stopPropagation();
                fermerMenu();
              }
            }}
            onBlur={(e) => {
              if (menu && !e.currentTarget.contains(e.relatedTarget as Node | null)) setMenu(false);
            }}
          >
            <button
              ref={actions}
              id={`actions-${p.membership_id}`}
              type="button"
              aria-expanded={menu}
              aria-controls={idMenu}
              onClick={() => setMenu((m) => !m)}
              className={`${bouton} border border-encre/10 px-3 text-encre hover:bg-survol-liste`}
            >
              <span aria-hidden="true">···</span>
              <span className="sr-only">Actions pour {p.nom}</span>
            </button>
            {menu && (
              <ul id={idMenu} className="absolute left-4 right-4 z-10 m-0 mt-1 flex list-none sm:left-auto sm:w-64 flex-col gap-0.5 rounded-xl border border-encre/10 bg-white p-1 shadow-lg">
                <li>
                  <button type="button" onClick={envoyerLien} className={`flex min-h-11 w-full items-center rounded-lg px-3 text-left text-[15px] text-encre hover:bg-survol-liste ${focus}`}>
                    Envoyer un lien de connexion
                  </button>
                </li>
                <li>
                  <button
                    type="button"
                    onClick={() => {
                      fermerMenu(false);
                      affecter();
                    }}
                    className={`flex min-h-11 w-full items-center rounded-lg px-3 text-left text-[15px] text-encre hover:bg-survol-liste ${focus}`}
                  >
                    Mettre dans des projets
                  </button>
                </li>
                <li>
                  <button
                    type="button"
                    onClick={() => {
                      fermerMenu();
                      fichier.current?.click();
                    }}
                    className={`flex min-h-11 w-full items-center rounded-lg px-3 text-left text-[15px] text-encre hover:bg-survol-liste ${focus}`}
                  >
                    {p.avatar_url ? "Changer l'avatar" : "Ajouter un avatar"}
                  </button>
                </li>
                {p.avatar_url && (
                  <li>
                    <button
                      type="button"
                      onClick={() => {
                        fermerMenu(false);
                        setConfirmer("avatar");
                      }}
                      className={`flex min-h-11 w-full items-center rounded-lg px-3 text-left text-[15px] text-encre hover:bg-survol-liste ${focus}`}
                    >
                      Retirer l'avatar
                    </button>
                  </li>
                )}
                <li>
                  <button
                    type="button"
                    onClick={() => {
                      fermerMenu(false);
                      setConfirmer("retirer");
                    }}
                    className={`flex min-h-11 w-full items-center rounded-lg px-3 text-left text-[15px] text-encre hover:bg-survol-liste ${focus}`}
                  >
                    Retirer du hub
                  </button>
                </li>
              </ul>
            )}
            <input
              ref={fichier}
              type="file"
              accept="image/png,image/jpeg,image/webp,image/gif"
              tabIndex={-1}
              aria-hidden="true"
              className="sr-only"
              onChange={(e) => void choisirAvatar(e.target.files?.[0])}
            />
          </div>
        </div>
      </div>
      {p.seul_admin && (
        <p id={`seul-admin-${p.membership_id}`} className="m-0 text-sm text-texte-discret">
          Seul·e admin du hub : ce rôle reste tant qu'il n'y a pas d'autre admin.
        </p>
      )}
      {envoiAvatar && (
        <p role="status" className="m-0 text-sm text-texte-discret">
          Envoi de l'avatar…
        </p>
      )}
      <AccesLentilles membershipId={p.membership_id} nom={p.nom} accordees={p.lentilles} lentilles={lentilles} annoncer={annoncer} />
      {confirmer && (
        <div className="flex flex-wrap items-center gap-3 rounded-2xl border border-encre/14 bg-fond-vide px-4 py-3">
          <p ref={question} tabIndex={-1} className="m-0 basis-full font-bold text-encre focus:outline-none">
            {confirmer === "retirer"
              ? `Retirer ${p.nom} de ce hub ? Ses accès au hub et à ses projets sont coupés ; son compte et ce qu'elle a écrit restent.`
              : confirmer === "avatar"
                ? `Retirer l'avatar de ${p.nom} ? Ses initiales le remplacent.`
                : "Redevenir membre ? Tu ne pourras plus ouvrir les réglages du hub."}
          </p>
          <button
            type="button"
            onClick={confirmer === "retirer" ? lancerRetrait : confirmer === "avatar" ? lancerRetraitAvatar : () => role("member")}
            aria-disabled={occupe || undefined}
            className={`${bouton} bg-encre text-white`}
          >
            {confirmer === "retirer" ? (retirer.isPending ? "Retrait…" : "Retirer du hub") : confirmer === "avatar" ? (retirerAvatar.isPending ? "Retrait…" : "Retirer l'avatar") : changerRole.isPending ? "Changement…" : "Redevenir membre"}
          </button>
          <button type="button" onClick={annuler} className={lienDiscret}>
            Annuler
          </button>
        </div>
      )}
      {erreur && (
        <p ref={alerte} role="alert" tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
          {erreur}
        </p>
      )}
    </li>
  );
}

// Les lentilles d'une personne, une case à cocher par lentille gérable d'ici :
// cocher accorde, décocher retire (même grant tracé et même `Event` que la v1).
// Partagé avec l'onglet Accès de la fiche contact (C4).
export function AccesLentilles({
  membershipId,
  nom,
  accordees,
  lentilles,
  annoncer,
}: {
  membershipId: number;
  nom: string;
  accordees: string[];
  lentilles: Lentille[];
  annoncer: (t: string) => void;
}) {
  const basculer = useBasculerLentille();
  const [enCours, setEnCours] = useState<string | null>(null);
  const [erreur, setErreur] = useState<string | null>(null);
  const alerte = useRef<HTMLParagraphElement>(null);
  const idTitre = useId();
  useEffect(() => {
    if (erreur) alerte.current?.focus();
  }, [erreur]);

  const changer = (l: Lentille, accorder: boolean) => {
    if (enCours) return;
    setEnCours(l.cle);
    setErreur(null);
    annoncer("");
    basculer.mutate(
      { id: membershipId, lentille: l.cle, accorder },
      {
        onSuccess: () => annoncer(accorder ? `Accès « ${l.libelle} » donné à ${nom}.` : `Accès « ${l.libelle} » retiré à ${nom}.`),
        onError: () => setErreur(`Accès « ${l.libelle} » inchangé : réessaie.`),
        onSettled: () => setEnCours(null),
      },
    );
  };

  return (
    <fieldset className="m-0 flex min-w-0 flex-wrap items-center gap-x-1 gap-y-1 border-0 p-0">
      <legend id={idTitre} aria-label={`Accès de ${nom}`} className="float-left mr-2 p-0 text-sm font-bold text-encre-douce">
        Accès
      </legend>
      {lentilles.map((l) => {
        // Pendant l'envoi, la case montre déjà ce qu'on a demandé ; un refus la remet.
        const coche = enCours === l.cle ? !accordees.includes(l.cle) : accordees.includes(l.cle);
        return (
          <label
            key={l.cle}
            className={`inline-flex min-h-11 cursor-pointer items-center gap-2 rounded-full border px-3 text-sm font-bold focus-within:outline-2 focus-within:outline-prune ${
              coche ? "border-ton-succes/30 bg-tuile-pousse text-ton-succes" : "border-dashed border-encre/20 text-encre-douce"
            }`}
          >
            <input
              type="checkbox"
              checked={coche}
              aria-disabled={enCours !== null || undefined}
              onChange={(e) => changer(l, e.target.checked)}
              className="h-4 w-4 accent-vert-action focus:outline-none"
            />
            {l.libelle}
            {enCours === l.cle && <span className="sr-only">(en cours)</span>}
          </label>
        );
      })}
      {erreur && (
        <p ref={alerte} role="alert" tabIndex={-1} className="m-0 basis-full text-sm font-bold text-encre focus:outline-none">
          {erreur}
        </p>
      )}
    </fieldset>
  );
}

// ── Inviter, puis « dans quels projets ? » ─────────────────────────────────

type Rangee = { cle: number; first_name: string; last_name: string; email_address: string };
const vide = (cle: number): Rangee => ({ cle, first_name: "", last_name: "", email_address: "" });

function Inviter({ projets, personnes, periodeCalme, annoncer }: { projets: ProjetAffectable[]; personnes: Personne[]; periodeCalme: boolean; annoncer: (t: string) => void }) {
  const inviter = useInviter();
  const [rangees, setRangees] = useState<Rangee[]>([vide(0)]);
  const [note, setNote] = useState("");
  const [role, setRole] = useState<"admin" | "member">("member");
  // Chaque refus porte son numéro (n) : répété, il se rejoue, et le focus
  // part dans un effet, après le rendu qui pose aria-invalid et le message.
  const [erreur, poserErreur] = useState<{ cle: number | null; message: string; n: number } | null>(null);
  const setErreur = (e: { cle: number | null; message: string } | null) => poserErreur((av) => (e ? { ...e, n: (av?.n ?? 0) + 1 } : null));
  // `?affecter=12` (le geste « Mettre dans des projets » du menu d'une personne)
  // rouvre l'étape « dans quels projets ? » pour une personne DÉJÀ du hub, comme
  // la v1 `invitation_assignments/new` : les identifiants hors hub sont ignorés
  // (le serveur borne aussi au hub).
  const [params, setParams] = useSearchParams();
  const [apresInvitation, setEtape] = useState<{ ids: number[]; noms: string[]; resume: string } | null>(null);
  const ciblees = (params.get("affecter") ?? "").split(",").map(Number).filter(Number.isInteger);
  const vues = personnes.filter((p) => ciblees.includes(p.user_id));
  const depuisAdresse = vues.length === 0 ? null : { ids: vues.map((p) => p.user_id), noms: vues.map((p) => p.nom), resume: vues.length === 1 ? "1 personne du hub." : `${vues.length} personnes du hub.` };
  const etape = apresInvitation ?? depuisAdresse;
  const prochaine = useRef(1);
  const titre = useRef<HTMLHeadingElement>(null);
  // Le titre du formulaire reprend le focus une fois l'étape refermée (et l'adresse nettoyée).
  const focusTitre = useRef(false);
  useEffect(() => {
    if (!etape && focusTitre.current) {
      focusTitre.current = false;
      titre.current?.focus();
    }
  });
  const alerte = useRef<HTMLParagraphElement>(null);
  const aFocaliser = useRef<string | null>(null);

  useEffect(() => {
    if (!aFocaliser.current) return;
    document.getElementById(aFocaliser.current)?.focus();
    aFocaliser.current = null;
  });
  const tour = erreur?.n;
  useEffect(() => {
    if (!erreur) return;
    const fautive = erreur.cle === null ? undefined : rangees.find((r) => r.cle === erreur.cle);
    (fautive ? document.getElementById(`${champs(fautive)}-email`) : alerte.current)?.focus();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [tour]);

  const champs = (r: Rangee) => `invite-${r.cle}`;
  const modifier = (cle: number, k: keyof Omit<Rangee, "cle">, v: string) => {
    setRangees((rs) => rs.map((r) => (r.cle === cle ? { ...r, [k]: v } : r)));
    if (erreur?.cle === cle) setErreur(null);
  };
  const ajouterRangee = () => {
    const r = vide(prochaine.current++);
    setRangees((rs) => [...rs, r]);
    aFocaliser.current = `${champs(r)}-prenom`;
  };
  const retirerRangee = (i: number) => {
    const reste = rangees.filter((_, j) => j !== i);
    setRangees(reste);
    const voisine = reste[Math.min(i, reste.length - 1)];
    aFocaliser.current = voisine ? `${champs(voisine)}-email` : null;
  };

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (inviter.isPending) return;
    const remplies = rangees.filter((r) => r.first_name.trim() || r.last_name.trim() || r.email_address.trim());
    const sansAdresse = remplies.find((r) => !r.email_address.trim()) ?? (remplies.length === 0 ? rangees[0] : undefined);
    if (sansAdresse) {
      setErreur({ cle: sansAdresse.cle, message: "E-mail : à remplir." });
      return;
    }
    const malFormee = remplies.find((r) => !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(r.email_address.trim()));
    if (malFormee) {
      setErreur({ cle: malFormee.cle, message: "E-mail : cette adresse n'a pas la bonne forme." });
      return;
    }
    setErreur(null);
    annoncer("");
    inviter.mutate(
      {
        invitees: remplies.map((r) => ({ first_name: r.first_name.trim(), last_name: r.last_name.trim(), email_address: r.email_address.trim() })),
        role,
        note: note.trim(),
      },
      {
        onSuccess: (res) => {
          const touches = [...res.invited, ...res.added];
          const parties = [
            res.invited.length > 0 && (res.invited.length === 1 ? "1 personne invitée" : `${res.invited.length} personnes invitées`),
            res.added.length > 0 && (res.added.length === 1 ? "1 compte existant ajouté" : `${res.added.length} comptes existants ajoutés`),
          ].filter(Boolean);
          setRangees([vide(prochaine.current++)]);
          setNote("");
          setRole("member");
          setEtape({ ids: touches.map((u) => u.id), noms: touches.map((u) => u.name), resume: `${parties.join(", ")}.` });
        },
        onError: () => setErreur({ cle: null, message: "Personne n'a été ajouté·e : réessaie." }),
      },
    );
  };

  if (etape) {
    return (
      <EtapeProjets
        etape={etape}
        projets={projets}
        fin={(texte) => {
          setEtape(null);
          if (params.has("affecter")) {
            const reste = new URLSearchParams(params);
            reste.delete("affecter");
            setParams(reste, { replace: true });
          }
          annoncer(texte);
          focusTitre.current = true;
        }}
      />
    );
  }

  return (
    <section aria-labelledby="inviter-titre" className={`${carte} flex flex-col gap-4 p-4 sm:p-5`}>
      <h2 ref={titre} id="inviter-titre" tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
        Ajouter des personnes au hub
      </h2>
      <form onSubmit={envoyer} noValidate aria-labelledby="inviter-titre" className="flex flex-col gap-4">
        <ol className="m-0 flex list-none flex-col gap-3 p-0">
          {rangees.map((r, i) => {
            const id = champs(r);
            const enErreur = erreur?.cle === r.cle;
            return (
              <li key={r.cle} className="grid grid-cols-1 items-end gap-3 sm:grid-cols-[minmax(0,1fr)_minmax(0,1fr)_minmax(0,1.4fr)_auto]" aria-label={`Personne ${i + 1}`}>
                <div className="flex min-w-0 flex-col gap-1">
                  <label htmlFor={`${id}-prenom`} className={etiquette}>
                    Prénom
                  </label>
                  <input id={`${id}-prenom`} autoComplete="off" value={r.first_name} onChange={(e) => modifier(r.cle, "first_name", e.target.value)} className={champ} />
                </div>
                <div className="flex min-w-0 flex-col gap-1">
                  <label htmlFor={`${id}-nom`} className={etiquette}>
                    Nom
                  </label>
                  <input id={`${id}-nom`} autoComplete="off" value={r.last_name} onChange={(e) => modifier(r.cle, "last_name", e.target.value)} className={champ} />
                </div>
                <div className="flex min-w-0 flex-col gap-1">
                  <label htmlFor={`${id}-email`} className={etiquette}>
                    E-mail
                  </label>
                  <input
                    id={`${id}-email`}
                    type="email"
                    inputMode="email"
                    autoComplete="off"
                    aria-required="true"
                    aria-invalid={enErreur || undefined}
                    aria-describedby={enErreur ? `${id}-erreur` : undefined}
                    value={r.email_address}
                    onChange={(e) => modifier(r.cle, "email_address", e.target.value)}
                    className={champ}
                  />
                  {enErreur && (
                    <p key={erreur?.n} id={`${id}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
                      {erreur?.message}
                    </p>
                  )}
                </div>
                {rangees.length > 1 ? (
                  <button type="button" onClick={() => retirerRangee(i)} aria-label={`Retirer la personne ${i + 1}`} className={`${bouton} px-3 text-encre-douce hover:bg-survol-liste`}>
                    Retirer
                  </button>
                ) : (
                  <span className="hidden sm:block" />
                )}
              </li>
            );
          })}
        </ol>
        <div>
          <button type="button" onClick={ajouterRangee} className={`${bouton} border border-encre/10 text-prune hover:bg-survol-liste`}>
            + Une autre personne
          </button>
        </div>
        <div className="flex flex-col gap-1">
          <label htmlFor="inviter-note" className={etiquette}>
            Un mot d'accompagnement
          </label>
          <textarea id="inviter-note" rows={3} value={note} onChange={(e) => setNote(e.target.value)} aria-describedby="inviter-note-aide" className={`${champ} py-2`} />
          <p id="inviter-note-aide" className="m-0 text-sm text-texte-discret">
            Facultatif. Repris tel quel dans l'e-mail d'invitation : c'est ce qui fait la différence avec un e-mail automatique.
          </p>
        </div>
        <div className="flex flex-wrap items-end gap-3">
          <div className="flex flex-col gap-1">
            <label htmlFor="inviter-role" className={etiquette}>
              Rôle
            </label>
            <select id="inviter-role" value={role} onChange={(e) => setRole(e.target.value as "admin" | "member")} className={`${champ} w-auto min-w-32`}>
              <option value="member">Membre</option>
              <option value="admin">Admin</option>
            </select>
          </div>
          <button type="submit" aria-disabled={inviter.isPending || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
            {inviter.isPending ? "Ajout…" : "Ajouter au hub"}
          </button>
        </div>
        <p className="m-0 text-sm text-texte-discret">
          {periodeCalme
            ? "Période calme : les comptes sont créés mais aucun e-mail ne part. Utilise « Envoyer un lien de connexion » (menu ··· d'une personne) pour prévenir quelqu'un tout de suite."
            : "Chaque nouvelle personne reçoit une invitation avec un lien pour choisir son mot de passe. Un compte qui existe déjà est simplement ajouté au hub."}
        </p>
        {erreur && erreur.cle === null && (
          <p key={erreur.n} ref={alerte} role="alert" tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
            {erreur.message}
          </p>
        )}
      </form>
    </section>
  );
}

function EtapeProjets({ etape, projets, fin }: { etape: { ids: number[]; noms: string[]; resume: string }; projets: ProjetAffectable[]; fin: (annonce: string) => void }) {
  const affecter = useAffecter();
  const [choisis, setChoisis] = useState<number[]>([]);
  const [recherche, setRecherche] = useState("");
  const [erreur, setErreur] = useState<string | null>(null);
  const titre = useRef<HTMLHeadingElement>(null);
  const alerte = useRef<HTMLParagraphElement>(null);
  useEffect(() => titre.current?.focus(), []);
  useEffect(() => {
    if (erreur) alerte.current?.focus();
  }, [erreur]);

  const q = sansAccents(recherche.trim());
  const visibles = q ? projets.filter((p) => sansAccents(p.nom).includes(q)) : projets;
  const qui = new Intl.ListFormat("fr", { type: "conjunction" }).format(etape.noms);

  const valider = (e: FormEvent) => {
    e.preventDefault();
    if (affecter.isPending) return;
    if (choisis.length === 0) {
      fin(`${etape.resume} Aucun projet choisi.`);
      return;
    }
    setErreur(null);
    affecter.mutate(
      { user_ids: etape.ids, project_ids: choisis },
      {
        onSuccess: (r) => fin(`${etape.resume} Projets rejoints : ${r.project_ids.length}.`),
        onError: () => setErreur("Les projets n'ont pas été enregistrés : réessaie."),
      },
    );
  };

  return (
    <section aria-labelledby="projets-titre" className={`${carte} flex flex-col gap-4 p-4 sm:p-5`}>
      <div className="flex flex-col gap-1">
        <p className="m-0 font-bold text-ton-succes">{etape.resume}</p>
        <h2 ref={titre} id="projets-titre" tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
          Et maintenant, dans quels projets ?
        </h2>
        <p className="m-0 text-sm text-texte-discret">Coche les projets où mettre {qui}. Tu peux aussi passer cette étape.</p>
      </div>
      <form onSubmit={valider} aria-labelledby="projets-titre" className="flex flex-col gap-3">
        {projets.length > 0 ? (
          <>
            <div className="flex flex-col gap-1 sm:w-80">
              <label htmlFor="projets-recherche" className={etiquette}>
                Chercher un projet
              </label>
              <input id="projets-recherche" type="search" value={recherche} onChange={(e) => setRecherche(e.target.value)} className={champ} />
            </div>
            <fieldset className="m-0 min-w-0 border-0 p-0">
              <legend className="sr-only">Projets actifs du hub</legend>
              <ul className="m-0 flex max-h-80 list-none flex-col gap-0.5 overflow-y-auto rounded-xl border border-encre/10 p-1">
                {visibles.map((p) => (
                  <li key={p.id}>
                    <label className={`flex min-h-11 cursor-pointer items-center gap-3 rounded-lg px-3 hover:bg-survol-liste focus-within:outline-2 focus-within:outline-prune`}>
                      <input
                        type="checkbox"
                        checked={choisis.includes(p.id)}
                        onChange={(e) => setChoisis((c) => (e.target.checked ? [...c, p.id] : c.filter((x) => x !== p.id)))}
                        className="h-4 w-4 flex-none focus:outline-none"
                      />
                      <span aria-hidden="true" className="h-2.5 w-2.5 flex-none rounded-full" style={{ backgroundColor: p.couleur }} />
                      <span className="min-w-0 break-words">{p.nom}</span>
                    </label>
                  </li>
                ))}
                {visibles.length === 0 && <li className="px-3 py-2 text-texte-discret">Aucun projet ne correspond.</li>}
              </ul>
            </fieldset>
            <p className="m-0 text-sm text-texte-discret" aria-live="polite">
              {choisis.length === 0 ? "Aucun projet coché." : choisis.length === 1 ? "1 projet coché." : `${choisis.length} projets cochés.`}
            </p>
          </>
        ) : (
          <p className="m-0 text-encre-douce">Le hub n'a pas de projet actif pour l'instant.</p>
        )}
        <div className="flex flex-wrap items-center gap-3">
          {projets.length > 0 && (
            <button type="submit" aria-disabled={affecter.isPending || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
              {affecter.isPending ? "Enregistrement…" : "Ajouter aux projets"}
            </button>
          )}
          <button type="button" onClick={() => fin(`${etape.resume} Aucun projet choisi.`)} className={lienDiscret}>
            Passer cette étape
          </button>
        </div>
        {erreur && (
          <p ref={alerte} role="alert" tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
            {erreur}
          </p>
        )}
      </form>
    </section>
  );
}
