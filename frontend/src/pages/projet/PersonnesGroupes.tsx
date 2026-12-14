import { useEffect, useId, useRef, useState } from "react";
import { useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import { useOuvrirDirect } from "../../api/messagerie";
import {
  useChangerAcces,
  useCreerGroupe,
  useLierGroupe,
  useSourdine,
  type GroupeDuHub,
  type MembreDuProjet,
  type PersonnesDuProjet as Donnees,
} from "../../api/projectPeople";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { lienMessagerie } from "../messagerie/Fil";
import { aide, bouton, boutonSecondaire, carte, champ, etiquette, focus, useAlerte } from "./ecriture";

// Les gestes de la page « Personnes » de la v1 (`projects/people#show`) qui
// n'étaient pas encore en React : la bascule d'accès de la phrase « Ce projet
// est… », la grille des groupes du hub (créer, lier au projet, délier), la
// sourdine (« Shhh ») et le message à une personne.

const titreCarte = "m-0 text-lg font-black text-encre";
const sansAccents = (t: string) =>
  t
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase();

type Section = { d: Donnees; annoncer: (t: string) => void };

const refusAcces = (e: unknown) => {
  if (e instanceof ApiError) {
    if (e.code === "forbidden" || e.code === "screen_only") return "Seul·e un·e admin du hub change l'accès d'un projet.";
    if (e.code === "hq_access_fixed" || e.code === "builder_access_fixed") return "L'accès de ce projet ne se change pas : il reste ouvert à tout le hub.";
  }
  return "L'accès n'a pas pu être changé. Réessaie dans un instant.";
};

// La phrase d'accès, avec sa bascule pour les admins du hub. Changer l'accès
// ouvre ou ferme le projet à tout le hub : le geste est confirmé en disant ce
// qu'il change.
export function Acces({ d, annoncer }: Section) {
  const ouvert = d.projet.access === "all_access";
  const changer = useChangerAcces(d.projet.id, d.projet.hub_id);
  const [confirmer, setConfirmer] = useState(false);
  const [alerte, setAlerte, nAlerte] = useAlerte();
  const bascule = useRef<HTMLButtonElement>(null);
  const [rendreFocus, setRendreFocus] = useState(0);
  useEffect(() => {
    if (rendreFocus > 0) bascule.current?.focus();
  }, [rendreFocus]);
  const cible = ouvert ? "invite_only" : "all_access";

  return (
    <div className="flex flex-col gap-2" data-testid="acces-du-projet">
      <p className="m-0 text-[15px] text-encre">
        Ce projet est <strong>{ouvert ? "accessible à tout le hub" : "sur invitation"}</strong>.{" "}
        {ouvert ? "Tous les membres du hub y ont accès." : "Seules les personnes ci-dessous y ont accès."}{" "}
        {d.projet.hq && "L'Agenda et le fil du hub y vivent : son accès ne se change pas."}
      </p>
      {d.peut_changer_acces && !confirmer && (
        <div>
          <button
            ref={bascule}
            type="button"
            onClick={() => (setAlerte(null), setConfirmer(true))}
            className={`${boutonSecondaire} aria-disabled:opacity-60`}
          >
            {ouvert ? "Passer sur invitation" : "Passer en accès à tout le hub"}
          </button>
        </div>
      )}
      {confirmer && (
        <ConfirmationEnLigne
          texte={
            ouvert
              ? "Passer ce projet sur invitation ? Les membres du hub qui ne figurent pas dans la liste n'y auront plus accès."
              : "Ouvrir ce projet à tout le hub ? Tous les membres du hub y auront accès, sans invitation."
          }
          libelle={ouvert ? "Passer sur invitation" : "Ouvrir à tout le hub"}
          danger={ouvert}
          envoi={changer.isPending}
          nommeeParLaQuestion
          onConfirmer={() => {
            if (changer.isPending) return;
            changer.mutate(cible, {
              onSuccess: () => {
                setConfirmer(false);
                setRendreFocus((n) => n + 1);
                annoncer(cible === "all_access" ? "Le projet est maintenant accessible à tout le hub." : "Le projet est maintenant sur invitation.");
              },
              onError: (e) => {
                setConfirmer(false);
                setRendreFocus((n) => n + 1);
                setAlerte(refusAcces(e));
              },
            });
          }}
          onAnnuler={() => {
            setConfirmer(false);
            setRendreFocus((n) => n + 1);
          }}
        />
      )}
      {alerte && (
        <p key={nAlerte} role="alert" className="m-0 rounded-lg bg-tuile-rose p-3 text-sm font-bold text-ton-erreur">
          {alerte}
        </p>
      )}
    </div>
  );
}

// La sourdine et le message d'une personne, sur la ligne de chaque autre
// membre (v1 : cloche et bulle). Se met-on en sourdine soi-même ? Non.
export function GestesPersonne({ m, d, annoncer, alerter }: { m: MembreDuProjet; d: Donnees; annoncer: (t: string) => void; alerter: (t: string) => void }) {
  const naviguer = useNavigate();
  const sourdine = useSourdine(d.projet.id, d.projet.hub_id);
  const ouvrir = useOuvrirDirect(d.projet.hub_id);
  if (m.moi) return null;

  const basculer = () => {
    if (sourdine.isPending) return;
    sourdine.mutate(
      { userId: m.id, muet: !m.sourdine },
      {
        onSuccess: () => annoncer(m.sourdine ? `Les notifications de ${m.name} sont réactivées.` : `${m.name} est en sourdine.`),
        onError: () => alerter(`La sourdine de ${m.name} n'a pas pu être changée. Réessaie dans un instant.`),
      },
    );
  };
  const ecrire = () => {
    if (ouvrir.isPending) return;
    ouvrir.mutate(
      { personnes: [m.id] },
      {
        onSuccess: (c) => naviguer(lienMessagerie("direct", c.id, d.projet.hub_id), { state: { focusTitre: true } }),
        onError: (e) => alerter(e instanceof ApiError && e.status === 403 ? `Tu ne peux pas écrire à ${m.name}.` : "La conversation n'a pas pu s'ouvrir. Réessaie dans un instant."),
      },
    );
  };

  return (
    <>
      <button
        type="button"
        aria-pressed={m.sourdine}
        aria-disabled={sourdine.isPending || undefined}
        onClick={basculer}
        className={`${bouton} ${m.sourdine ? "bg-tuile-ble text-ton-attention ring-1 ring-inset ring-ton-attention/30" : "bg-white text-encre ring-1 ring-inset ring-encre/14"}`}
      >
        {/* Le nom reste constant ; l'état se lit par aria-pressed. */}
        <span className="sr-only">Sourdine pour {m.name}</span>
        <span aria-hidden="true">{m.sourdine ? "En sourdine" : "Sourdine"}</span>
      </button>
      <button type="button" aria-disabled={ouvrir.isPending || undefined} onClick={ecrire} className={`${bouton} bg-white text-encre ring-1 ring-inset ring-prune/40`}>
        Écrire <span className="sr-only">à {m.name}</span>
      </button>
    </>
  );
}

const nbPersonnes = (n: number) => (n < 2 ? `${n} personne` : `${n} personnes`);

// La grille des groupes du hub, en liste avec recherche. Lire : tout le monde.
// Créer, lier, délier : admins du hub. Un projet ouvert à tout le hub n'a rien
// à gagner d'un groupe lié : la phrase le dit à la place du bouton.
export function Groupes({ d, annoncer }: Section) {
  const ids = useId();
  const [recherche, setRecherche] = useState("");
  const [confirmer, setConfirmer] = useState<number | null>(null);
  const [cible, setCible] = useState<{ id: number; n: number } | null>(null);
  const lier = useLierGroupe(d.projet.id, d.projet.hub_id);
  const [alerte, setAlerte, nAlerte] = useAlerte();
  const ouvert = d.projet.access === "all_access";
  const peutGerer = d.peut_gerer_groupes && !ouvert;

  useEffect(() => {
    if (cible) document.querySelector<HTMLButtonElement>(`[data-groupe-geste="${cible.id}"]`)?.focus();
  }, [cible]);
  const viser = (id: number) => setCible((x) => ({ id, n: (x?.n ?? 0) + 1 }));

  const q = sansAccents(recherche.trim());
  const visibles = d.groupes_du_hub.filter((g) => !q || sansAccents(`${g.name} ${g.handle}`).includes(q));

  const confirmerGeste = (g: GroupeDuHub) => {
    if (lier.isPending) return;
    setAlerte(null);
    lier.mutate(
      { groupId: g.id, lier: !g.lie },
      {
        onSuccess: () => {
          setConfirmer(null);
          viser(g.id);
          annoncer(g.lie ? `Le groupe « ${g.name} » est retiré du projet.` : `Le groupe « ${g.name} » est ajouté au projet.`);
        },
        onError: (e) => {
          setConfirmer(null);
          viser(g.id);
          setAlerte(
            e instanceof ApiError && e.code === "last_human_member"
              ? "Ce groupe porte la dernière personne du projet : invite quelqu'un d'autre avant de le retirer."
              : e instanceof ApiError && (e.code === "forbidden" || e.status === 403)
                ? "Seul·e un·e admin du hub lie ou délie un groupe."
                : `Le groupe « ${g.name} » n'a pas pu être ${g.lie ? "retiré du" : "ajouté au"} projet.`,
          );
        },
      },
    );
  };

  return (
    <section aria-labelledby={`${ids}-titre`} className={`${carte} flex flex-col gap-4`} data-testid="groupes-du-projet">
      <h2 id={`${ids}-titre`} className={titreCarte}>
        Groupes
      </h2>
      <p className={aide} data-testid="groupes-intro">
        {ouvert ? "Ce projet est ouvert à tout le hub : y lier un groupe n'ajouterait aucun accès." : "Un groupe ajouté au projet y invite toutes ses personnes, et l'appartenance reste vivante."}
      </p>
      {d.groupes_du_hub.length === 0 ? (
        <p className="m-0 text-sm text-encre-douce">Aucun groupe pour l'instant.</p>
      ) : (
        <>
          <div className="flex flex-col gap-1">
            <label htmlFor={`${ids}-recherche`} className={etiquette}>
              Chercher un groupe
            </label>
            <input id={`${ids}-recherche`} type="search" value={recherche} onChange={(e) => setRecherche(e.target.value)} className={`${champ} sm:w-80`} />
          </div>
          <p role="status" className="sr-only">
            {q ? `${visibles.length} groupe${visibles.length > 1 ? "s" : ""} trouvé${visibles.length > 1 ? "s" : ""}.` : ""}
          </p>
          {visibles.length === 0 ? (
            <p className="m-0 text-sm text-encre-douce">Aucun groupe ne correspond.</p>
          ) : (
            <ul className="m-0 grid list-none gap-3 p-0 sm:grid-cols-2">
              {visibles.map((g) => (
                <li
                  key={g.id}
                  data-testid="groupe-du-projet"
                  data-lie={g.lie}
                  className={`flex flex-col gap-2 rounded-xl border p-3 ${g.lie ? "border-prune/30 bg-tuile-lavande/50" : "border-encre/10 bg-white"}`}
                >
                  <div className="flex items-center justify-between gap-2">
                    <span className="min-w-0 font-bold text-encre [overflow-wrap:anywhere]">{g.name}</span>
                    <code className="flex-none text-xs text-texte-discret">@{g.handle}</code>
                  </div>
                  <p className="m-0 text-sm text-encre-douce [overflow-wrap:anywhere]">
                    {g.membres === 0 ? "Aucun membre" : `${g.apercu.join(", ")}${g.membres > g.apercu.length ? ` et ${g.membres - g.apercu.length} autre${g.membres - g.apercu.length > 1 ? "s" : ""}` : ""}`}
                  </p>
                  <p className="m-0 flex flex-wrap items-center gap-x-2 gap-y-1 text-xs">
                    {g.lie ? (
                      <>
                        <span className="rounded-full bg-tuile-lavande px-2 py-0.5 font-bold text-prune">Dans ce projet</span>
                        <span className="text-encre-douce">{g.derives_ici < 2 ? `${g.derives_ici} personne ici par ce groupe` : `${g.derives_ici} personnes ici par ce groupe`}</span>
                      </>
                    ) : (
                      g.membres > 0 && <span className="text-encre-douce">{nbPersonnes(g.membres)}</span>
                    )}
                  </p>
                  {peutGerer && confirmer !== g.id && (
                    <div>
                      <button
                        type="button"
                        data-groupe-geste={g.id}
                        aria-disabled={lier.isPending || undefined}
                        onClick={() => (setAlerte(null), setConfirmer(g.id))}
                        className={g.lie ? `${bouton} bg-white text-alerte ring-2 ring-inset ring-alerte` : `${boutonSecondaire}`}
                      >
                        {g.lie ? "Retirer du projet" : "Ajouter au projet"} <span className="sr-only">: {g.name}</span>
                      </button>
                    </div>
                  )}
                  {peutGerer && confirmer === g.id && (
                    <ConfirmationEnLigne
                      texte={
                        g.lie
                          ? `Retirer « ${g.name} » de ce projet ? Les personnes qui n'y sont que par ce groupe perdront l'accès.`
                          : `Ajouter « ${g.name} » à ce projet ? Toutes ses personnes y seront invitées.`
                      }
                      libelle={g.lie ? "Retirer le groupe" : "Ajouter le groupe"}
                      danger={g.lie}
                      envoi={lier.isPending}
                      nommeeParLaQuestion
                      onConfirmer={() => confirmerGeste(g)}
                      onAnnuler={() => {
                        setConfirmer(null);
                        viser(g.id);
                      }}
                    />
                  )}
                </li>
              ))}
            </ul>
          )}
        </>
      )}
      {alerte && (
        <p key={nAlerte} role="alert" className="m-0 rounded-lg bg-tuile-rose p-3 text-sm font-bold text-ton-erreur">
          {alerte}
        </p>
      )}
      {d.peut_gerer_groupes && <NouveauGroupe d={d} annoncer={annoncer} />}
    </section>
  );
}

function NouveauGroupe({ d, annoncer }: Section) {
  const ids = useId();
  const creer = useCreerGroupe(d.projet.id, d.projet.hub_id);
  const [nom, setNom] = useState("");
  const [erreur, setErreur] = useState<string | null>(null);
  const champNom = useRef<HTMLInputElement>(null);

  const envoyer = () => {
    if (creer.isPending) return;
    const propre = nom.trim();
    if (!propre) {
      setErreur("Donne un nom au groupe.");
      champNom.current?.focus();
      return;
    }
    setErreur(null);
    creer.mutate(propre, {
      onSuccess: () => {
        setNom("");
        annoncer(`Le groupe « ${propre} » est créé. Ajoute-le au projet pour y inviter ses personnes.`);
        champNom.current?.focus();
      },
      onError: (e) => {
        const messages = e instanceof ApiError && Array.isArray(e.details.messages) ? (e.details.messages as string[]).join(" ") : null;
        setErreur(messages ?? (e instanceof ApiError && e.status === 403 ? "Seul·e un·e admin du hub crée un groupe." : "Le groupe n'a pas pu être créé. Ta saisie est gardée."));
        champNom.current?.focus();
      },
    });
  };

  return (
    <form
      noValidate
      onSubmit={(e) => {
        e.preventDefault();
        envoyer();
      }}
      className="flex flex-col gap-1"
    >
      <label htmlFor={`${ids}-nom`} className={etiquette}>
        Nouveau groupe
      </label>
      <div className="flex flex-wrap items-start gap-2">
        <input
          ref={champNom}
          id={`${ids}-nom`}
          value={nom}
          onChange={(e) => (setNom(e.target.value), setErreur(null))}
          readOnly={creer.isPending}
          aria-invalid={erreur ? true : undefined}
          aria-describedby={erreur ? `${ids}-erreur` : undefined}
          placeholder="Ex. Cercle design"
          className={`${champ} sm:w-72`}
        />
        <button type="submit" aria-disabled={creer.isPending || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60 ${focus}`}>
          {creer.isPending ? "Création…" : "Créer"}
        </button>
      </div>
      {erreur && (
        <p id={`${ids}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
    </form>
  );
}
