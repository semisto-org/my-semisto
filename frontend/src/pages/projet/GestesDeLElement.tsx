import { useEffect, useId, useRef, useState, type RefObject } from "react";
import { useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import { useGesteDuRecording, useGestesDuRecording, type EvenementDeLElement, type GestesDuRecording } from "../../api/gestesDuRecording";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { lienDansLaBibliotheque } from "../../api/bibliotheque";
import { dateEtHeure, type Annoncer } from "./FilDuRecording";
import { RangerDansLaBibliotheque } from "./RangerDansLaBibliotheque";
import { Icon, type IconName } from "../../ui/Icon";

// Les gestes ••• communs à tout élément d'un projet, écrits une fois sur la
// spine et rendus ici une fois pour toutes les pages d'élément : mettre en
// avant sur la page du projet, déplacer, copier vers un autre projet (liste
// avec recherche des projets où l'on écrit, le QG en tête), lien public et
// historique. Ce que la personne peut faire, le serveur le dit (`gestures`) :
// sans écriture dans le projet, seul l'historique reste lisible.

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-full bg-white px-4 text-[15px] font-bold text-encre ring-1 ring-inset ring-encre/14 hover:ring-prune/40 focus-visible:outline-2 focus-visible:outline-prune aria-disabled:opacity-60";

// En colonne (la page d'un message du collectif) : une liste de gestes comme un menu.
const ligneDeMenu =
  "flex min-h-11 w-full items-center gap-3 rounded-[10px] px-3 text-left text-[14px] font-bold text-encre hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune aria-disabled:opacity-60 md:min-h-10";

const ACTIONS: Record<string, string> = {
  created: "a créé l'élément",
  updated: "a modifié l'élément",
  commented: "a commenté",
  moved: "a déplacé l'élément",
  trashed: "a mis l'élément à la corbeille",
  restored: "a restauré l'élément",
  pinned: "a épinglé l'élément",
  spotlighted: "a mis l'élément en avant",
  unspotlighted: "a retiré la mise en avant",
  comments_closed: "a clos les commentaires",
  comments_reopened: "a rouvert les commentaires",
  completed: "a terminé l'élément",
  reopened: "a rouvert l'élément",
  published: "a publié l'élément",
  unpublished: "a dépublié l'élément",
  forwarded: "a transféré l'élément",
  answered: "a répondu",
};

// Copie dans le presse-papiers et l'annonce : un seul chemin pour l'adresse de
// l'élément et pour celle du lien public.
export function copierTexte(texte: string, annoncer: Annoncer) {
  const impossible = () => annoncer("Le lien n'a pas pu être copié : copie-le à la main.");
  // Sans presse-papiers (page non sécurisée, vieux navigateur), la personne est prévenue au lieu de ne rien entendre.
  if (!navigator.clipboard?.writeText) return impossible();
  navigator.clipboard.writeText(texte).then(() => annoncer("Lien copié."), impossible);
}

const phrase = (e: EvenementDeLElement) => `${e.actor ?? "Quelqu'un"} ${ACTIONS[e.action] ?? "a modifié l'élément"}`;

type Props = {
  recordingId: number;
  hubId: number;
  // Les requêtes de la page à recharger après un geste (mise en avant…).
  annoncer: Annoncer;
  // « ce message », « ce document » : le texte des confirmations.
  nom: string;
  // La page où l'on tombe après un déplacement hors du projet.
  apresDeplacement?: (projetCibleId: number) => string;
  // Le signet vit ailleurs sur la page (l'icône à côté du titre d'une liste).
  sansSignet?: boolean;
  // « Copier le lien » vit ailleurs sur la page (l'icône à côté du titre d'une liste).
  sansCopieDuLien?: boolean;
  // L'historique s'ouvre depuis un menu de la page : chaque nouvelle `demande` l'ouvre, et le focus revient à `retour`.
  historique?: { demande: number; retour: RefObject<HTMLElement | null> };
  // Les gestes en une colonne de lignes de menu, au lieu d'une rangée de boutons.
  colonne?: boolean;
};

export function GestesDeLElement({ recordingId, hubId, annoncer, nom, apresDeplacement, sansSignet, sansCopieDuLien, historique, colonne }: Props) {
  const requete = useGestesDuRecording(recordingId, hubId);
  const gestes = requete.data;
  // Les écrans voisins (ou une réponse inattendue) ne doivent rien casser.
  if (!gestes || typeof gestes.writable !== "boolean") return null;
  return <Corps gestes={gestes} recordingId={recordingId} hubId={hubId} annoncer={annoncer} nom={nom} apresDeplacement={apresDeplacement} sansSignet={sansSignet} sansCopieDuLien={sansCopieDuLien} historique={historique} colonne={colonne} />;
}

type Panneau = "deplacer" | "copier" | "bibliotheque" | "lien" | "historique" | null;

function Corps({ gestes, recordingId, hubId, annoncer, nom, apresDeplacement, sansSignet, sansCopieDuLien, historique, colonne }: Props & { gestes: GestesDuRecording }) {
  const b = colonne ? ligneDeMenu : bouton;
  // En colonne, chaque ligne porte son icône, comme un menu.
  const ic = (nom: IconName) => (colonne ? <span className="inline-flex text-encre-douce"><Icon name={nom} size={16} /></span> : null);
  const geste = useGesteDuRecording(recordingId);
  const navigate = useNavigate();
  const [panneau, setPanneau] = useState<Panneau>(null);
  const [erreur, setErreur] = useState<string | null>(null);
  const [nErreur, setNErreur] = useState(0);
  const titrePanneau = useRef<HTMLHeadingElement>(null);
  const declencheurs = useRef<Partial<Record<Exclude<Panneau, null>, HTMLButtonElement | null>>>({});

  const refus = (e: unknown, defaut: string) => {
    const code = e instanceof ApiError ? e.code : "";
    setErreur(
      code === "read_only_project"
        ? "Tu lis ce projet sans pouvoir y écrire."
        : code === "spotlight_cap"
          ? "Dix éléments mis en avant au maximum sur la page du projet : retire-en un d'abord."
          : code === "spotlight_members_only"
            ? "Seuls les membres du projet peuvent mettre en avant."
            : code === "impersonation_refused"
              ? "Ce geste se fait en son nom propre, pas pendant une prise d'identité."
              : code === "not_shareable"
                ? "Cet élément ne peut pas être partagé par lien public."
                : defaut,
    );
    setNErreur((n) => n + 1);
  };

  const ouvrir = (p: Exclude<Panneau, null>) => setPanneau((actuel) => (actuel === p ? null : p));
  const fermer = () => {
    const p = panneau;
    setPanneau(null);
    if (p === "historique" && historique) window.setTimeout(() => historique.retour.current?.focus());
    else if (p) window.setTimeout(() => declencheurs.current[p]?.focus());
  };
  const demande = historique?.demande ?? 0;
  useEffect(() => {
    if (demande > 0) setPanneau("historique");
  }, [demande]);
  useEffect(() => {
    if (panneau) titrePanneau.current?.focus();
  }, [panneau]);

  const miseEnAvant = () => {
    if (geste.isPending) return;
    setErreur(null);
    const voulu = !gestes.spotlighted;
    geste.mutate(
      { hubId, chemin: "spotlight", method: voulu ? "POST" : "DELETE" },
      {
        onSuccess: () => annoncer(voulu ? `Mis en avant sur la page du projet.` : "Retiré de la page du projet."),
        onError: (e) => refus(e, "La mise en avant n'a pas pu être enregistrée."),
      },
    );
  };

  // Le signet (v1 : « Signet » dans la barre de l'élément) : posé ou retiré par la même route que
  // la liste « Signets », aussi sur un projet qu'on ne fait que lire.
  const signet = () => {
    if (geste.isPending) return;
    setErreur(null);
    const voulu = !gestes.bookmarked;
    geste.mutate(
      { hubId, chemin: "bookmark", method: voulu ? "POST" : "DELETE" },
      {
        onSuccess: () => annoncer(voulu ? "Signet posé." : "Signet retiré."),
        onError: (e) => refus(e, "Le signet n'a pas pu être enregistré."),
      },
    );
  };

  return (
    <section id="gestes-de-l-element" aria-label="Autres gestes sur l'élément" className="flex flex-col gap-2 print:hidden">
      <ul className={colonne ? "m-0 flex list-none flex-col p-0" : "m-0 flex list-none flex-wrap items-center gap-2 p-0"}>
        {!sansSignet && (
          <li>
            <button type="button" aria-pressed={gestes.bookmarked ?? false} aria-disabled={geste.isPending || undefined} onClick={signet} className={b}>
              {ic("signets")}
              {gestes.bookmarked ? "Retirer le signet" : "Mettre un signet"}
            </button>
          </li>
        )}
        {(gestes.spotlightable || (gestes.spotlighted && gestes.unspotlightable)) && (
          <li>
            <button type="button" aria-pressed={gestes.spotlighted} aria-disabled={geste.isPending || undefined} onClick={miseEnAvant} className={b}>
              {ic("etoile")}
              {gestes.spotlighted ? "Ne plus mettre en avant" : "Mettre en avant"}
            </button>
          </li>
        )}
        {gestes.movable && (
          <li>
            <button ref={(n) => void (declencheurs.current.deplacer = n)} type="button" aria-expanded={panneau === "deplacer"} onClick={() => ouvrir("deplacer")} className={b}>
              {ic("deplacer")}
              Déplacer vers un autre projet
            </button>
          </li>
        )}
        {gestes.library_movable && (
          <li>
            <button ref={(n) => void (declencheurs.current.bibliotheque = n)} type="button" aria-expanded={panneau === "bibliotheque"} onClick={() => ouvrir("bibliotheque")} className={b}>
              {ic("bibliotheque")}
              Ranger dans la Bibliothèque
            </button>
          </li>
        )}
        {gestes.copyable && (
          <li>
            <button ref={(n) => void (declencheurs.current.copier = n)} type="button" aria-expanded={panneau === "copier"} onClick={() => ouvrir("copier")} className={b}>
              {ic("copier")}
              Copier vers un autre projet
            </button>
          </li>
        )}
        {gestes.shareable && (
          <li>
            <button ref={(n) => void (declencheurs.current.lien = n)} type="button" aria-expanded={panneau === "lien"} onClick={() => ouvrir("lien")} className={b}>
              {ic("oeil")}
              Lien public
            </button>
          </li>
        )}
        {!sansCopieDuLien && (
          <li>
            <button type="button" onClick={() => copierTexte(window.location.href, annoncer)} className={b}>
              {ic("lien")}
              Copier le lien
            </button>
          </li>
        )}
        {!historique && (
          <li>
            <button ref={(n) => void (declencheurs.current.historique = n)} type="button" aria-expanded={panneau === "historique"} onClick={() => ouvrir("historique")} className={b}>
              {ic("heures")}
              Historique des modifications
            </button>
          </li>
        )}
      </ul>

      {(panneau === "deplacer" || panneau === "copier") && (
        <Destination
          copie={panneau === "copier"}
          nom={nom}
          gestes={gestes}
          titre={titrePanneau}
          enCours={geste.isPending}
          onAnnuler={fermer}
          onValider={(projetId, projetNom) => {
            setErreur(null);
            const copie = panneau === "copier";
            geste.mutate(
              { hubId, chemin: copie ? "copy" : "move", method: copie ? "POST" : "PATCH", body: { target_project_id: projetId } },
              {
                onSuccess: () => {
                  if (copie) {
                    setPanneau(null);
                    annoncer(`Copie faite dans le projet ${projetNom}.`);
                    window.setTimeout(() => declencheurs.current.copier?.focus());
                  } else {
                    navigate(apresDeplacement ? apresDeplacement(projetId) : `/projects/${projetId}`, { state: { annonce: `Déplacé dans le projet ${projetNom}.` } });
                  }
                },
                onError: (e) => refus(e, copie ? "La copie n'a pas pu être faite." : "Le déplacement n'a pas pu être fait."),
              },
            );
          }}
        />
      )}

      {panneau === "bibliotheque" && gestes.library_movable && (
        <RangerDansLaBibliotheque
          ids={[recordingId]}
          nom={nom}
          titre={titrePanneau}
          onAnnuler={fermer}
          onFini={(ranges, dossier) => {
            const item = ranges[0];
            if (item) navigate(lienDansLaBibliotheque(item), { state: { annonce: `Rangé dans la Bibliothèque : ${dossier.chemin}.` } });
          }}
        />
      )}

      {panneau === "lien" && gestes.shareable && (
        <LienPublic gestes={gestes} hubId={hubId} recordingId={recordingId} annoncer={annoncer} titre={titrePanneau} onFermer={fermer} onRefus={refus} />
      )}

      {panneau === "historique" && (
        <div role="region" aria-labelledby="historique-titre" className="rounded-xl border border-encre/10 bg-white p-4">
          <h2 id="historique-titre" ref={titrePanneau} tabIndex={-1} className="m-0 text-base font-black text-encre focus:outline-none">
            Historique des modifications
          </h2>
          {gestes.events.length === 0 ? (
            <p className="m-0 mt-2 text-sm text-texte-discret">Rien n'a encore été noté sur {nom}.</p>
          ) : (
            <ul className="m-0 mt-2 flex list-none flex-col gap-1 p-0 text-sm text-encre">
              {gestes.events.map((e) => (
                <li key={e.id} className="[overflow-wrap:anywhere]">
                  {phrase(e)} · <time dateTime={e.created_at}>{dateEtHeure(e.created_at)}</time>
                </li>
              ))}
            </ul>
          )}
          <button type="button" onClick={fermer} className={`${bouton} mt-3`}>
            Fermer l'historique
          </button>
        </div>
      )}

      {gestes.writable && gestes.notified && (
        <p data-testid="notified" className={`m-0 text-sm text-texte-discret ${colonne ? "px-3 pb-2 pt-1" : ""}`}>
          {gestes.notified.length > 0 ? (
            <>
              Prévenus : <span className="text-encre">{gestes.notified.join(", ")}</span>
            </>
          ) : (
            "Personne n'a été prévenu"
          )}
        </p>
      )}

      {erreur && (
        <p key={nErreur} role="alert" className="m-0 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
    </section>
  );
}

function Destination({
  copie, nom, gestes, titre, enCours, onAnnuler, onValider,
}: {
  copie: boolean;
  nom: string;
  gestes: GestesDuRecording;
  titre: React.RefObject<HTMLHeadingElement | null>;
  enCours: boolean;
  onAnnuler: () => void;
  onValider: (projetId: number, projetNom: string) => void;
}) {
  const [choix, setChoix] = useState("");
  const [manque, setManque] = useState(false);
  const id = useId();
  const champ = `${id}-projet`;
  const options = [
    { valeur: "", libelle: "Choisir un projet" },
    ...gestes.destinations.map((d) => ({ valeur: String(d.id), libelle: d.hq ? `${d.name} (agenda du hub)` : d.name })),
  ];
  const verbe = copie ? "Copier" : "Déplacer";
  return (
    <form
      aria-labelledby={`${id}-titre`}
      className="flex flex-col gap-3 rounded-xl border border-encre/10 bg-white p-4"
      onSubmit={(e) => {
        e.preventDefault();
        if (enCours) return;
        const d = gestes.destinations.find((x) => String(x.id) === choix);
        if (!d) {
          setManque(true);
          window.setTimeout(() => document.getElementById(champ)?.focus());
          return;
        }
        onValider(d.id, d.name);
      }}
    >
      <h2 id={`${id}-titre`} ref={titre} tabIndex={-1} className="m-0 text-base font-black text-encre focus:outline-none">
        {copie ? `Copier ${nom} vers un autre projet` : `Déplacer ${nom} vers un autre projet`}
      </h2>
      {gestes.destinations.length === 0 ? (
        <p className="m-0 text-sm text-encre-douce">Tu n'écris dans aucun autre projet de ce hub.</p>
      ) : (
        <>
          <ListeCherchable
            etiquette="Projet de destination"
            etiquetteVisible="text-sm font-bold text-encre"
            options={options}
            valeur={choix}
            onChoisir={(v) => {
              setChoix(v);
              setManque(false);
            }}
            inputId={champ}
            invalid={manque}
            describedBy={manque ? `${id}-manque` : undefined}
          />
          {manque && (
            <p id={`${id}-manque`} className="m-0 text-sm font-bold text-alerte">
              Choisis le projet de destination.
            </p>
          )}
        </>
      )}
      <div className="flex flex-wrap gap-2">
        {gestes.destinations.length > 0 && (
          <button type="submit" aria-disabled={enCours || undefined} className="inline-flex min-h-11 items-center justify-center rounded-full bg-encre px-4 text-[15px] font-bold text-white focus-visible:outline-2 focus-visible:outline-prune">
            {verbe}
          </button>
        )}
        <button type="button" onClick={onAnnuler} className={bouton}>
          Annuler
        </button>
      </div>
    </form>
  );
}

function LienPublic({
  gestes, hubId, recordingId, annoncer, titre, onFermer, onRefus,
}: {
  gestes: GestesDuRecording;
  hubId: number;
  recordingId: number;
  annoncer: Annoncer;
  titre: React.RefObject<HTMLHeadingElement | null>;
  onFermer: () => void;
  onRefus: (e: unknown, defaut: string) => void;
}) {
  const geste = useGesteDuRecording(recordingId);
  const lien = gestes.public_link;
  const [commentaires, setCommentaires] = useState(false);
  const [confirmer, setConfirmer] = useState(false);
  const id = useId();
  // Le bouton qui bascule le lien (« Désactiver » puis « Réactiver ») : un seul
  // des deux existe à la fois, il reçoit le focus quand l'autre disparaît.
  const declencheur = useRef<HTMLButtonElement>(null);
  const adresse = useRef<HTMLInputElement>(null);
  // Où poser le focus quand le lien aura changé (le bouton cliqué n'existe plus).
  const focusApres = useRef<"bascule" | "adresse" | null>(null);
  useEffect(() => {
    const cible = focusApres.current;
    if (!cible || !lien) return;
    focusApres.current = null;
    (cible === "adresse" ? adresse.current : declencheur.current)?.focus();
  }, [lien?.active, lien?.token]); // eslint-disable-line react-hooks/exhaustive-deps
  const creer = () => {
    focusApres.current = "adresse";
    geste.mutate(
      { hubId, chemin: "public_link", method: "POST", body: { include_comments: gestes.minutes_only ? false : commentaires } },
      {
        onSuccess: () => annoncer("Lien public créé."),
        onError: (e) => {
          focusApres.current = null;
          onRefus(e, "Le lien public n'a pas pu être créé.");
        },
      },
    );
  };
  const basculer = (actif: boolean) => {
    focusApres.current = "bascule";
    geste.mutate(
      { hubId, chemin: "public_link", method: "PATCH", body: { active: actif } },
      {
        onSuccess: () => {
          setConfirmer(false);
          annoncer(actif ? "Lien public réactivé." : "Lien public désactivé.");
        },
        onError: (e) => {
          focusApres.current = null;
          onRefus(e, "Le lien public n'a pas pu être modifié.");
        },
      },
    );
  };
  const copier = () => {
    if (lien) copierTexte(lien.url, annoncer);
  };
  return (
    <div role="region" aria-labelledby={`${id}-titre`} className="flex flex-col gap-3 rounded-xl border border-encre/10 bg-white p-4">
      <h2 id={`${id}-titre`} ref={titre} tabIndex={-1} className="m-0 text-base font-black text-encre focus:outline-none">
        Lien public
      </h2>
      {!lien ? (
        <>
          <p className="m-0 text-sm text-encre-douce">
            {gestes.minutes_only
              ? "Le lien publie le compte rendu seul. Les commentaires ne sont jamais publiés."
              : "Toute personne qui a le lien peut lire cet élément, sans compte."}
          </p>
          {!gestes.minutes_only && (
            <label className="inline-flex min-h-11 items-center gap-2 text-sm text-encre">
              <input type="checkbox" checked={commentaires} onChange={(e) => setCommentaires(e.target.checked)} className="size-5" />
              Inclure les commentaires
            </label>
          )}
          <div>
            <button type="button" aria-disabled={geste.isPending || undefined} onClick={() => !geste.isPending && creer()} className={bouton}>
              Obtenir un lien public
            </button>
          </div>
        </>
      ) : (
        <>
          <p className="m-0 text-sm text-encre">
            {lien.active ? "Le lien est actif." : "Le lien est désactivé : l'adresse ne répond plus."}
            {!gestes.minutes_only && (lien.include_comments ? " Les commentaires sont inclus." : " Les commentaires ne sont pas inclus.")}
          </p>
          <label className="flex flex-col gap-1 text-sm font-bold text-encre">
            Adresse du lien
            <input ref={adresse} type="text" readOnly value={lien.url} onFocus={(e) => e.currentTarget.select()} className="min-h-11 w-full max-w-xl rounded-lg border border-filet-champ bg-fond-vide px-3 text-sm font-normal text-encre-douce" />
          </label>
          <div className="flex flex-wrap gap-2">
            <button type="button" onClick={copier} className={bouton}>
              Copier le lien public
            </button>
            {lien.active && (
              <a href={lien.url} target="_blank" rel="noopener noreferrer" className={bouton}>
                Ouvrir
                <span className="sr-only"> (nouvel onglet)</span>
              </a>
            )}
            {lien.active ? (
              <button ref={declencheur} type="button" aria-expanded={confirmer} onClick={() => setConfirmer(true)} className={bouton}>
                Désactiver le lien
              </button>
            ) : (
              <button ref={declencheur} type="button" aria-disabled={geste.isPending || undefined} onClick={() => !geste.isPending && basculer(true)} className={bouton}>
                Réactiver le lien
              </button>
            )}
          </div>
          {confirmer && (
            <ConfirmationEnLigne
              texte="Désactiver le lien public ? L'adresse ne répondra plus."
              libelle="Désactiver le lien"
              danger
              envoi={geste.isPending}
              onConfirmer={() => basculer(false)}
              onAnnuler={() => {
                setConfirmer(false);
                window.setTimeout(() => declencheur.current?.focus());
              }}
            />
          )}
        </>
      )}
      <div>
        <button type="button" onClick={onFermer} className={bouton}>
          Fermer
        </button>
      </div>
    </div>
  );
}
