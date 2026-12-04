import { useEffect, useId, useRef, useState, type ReactNode } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  useAjouterCoauteur,
  useCorbeille,
  useCreerChapitre,
  useCreerPage,
  useDeplacerChapitre,
  useEditionChapitre,
  useEditionPage,
  useModifierChapitre,
  useModifierPage,
  useNouvellePage,
  usePlaybook,
  useRestaurer,
  useRetirerCoauteur,
  useSupprimerChapitre,
  useSupprimerPage,
  type EditionChapitre,
  type Membre,
  type PageAEcrire,
  type Sens,
  type StatutPossible,
} from "../../api/playbook";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import type { EditeurHandle } from "../messagerie/EditeurRiche";
import { texteDe } from "../messagerie/riche";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import { aide, bouton, boutonSecondaire, carte, champ, ChampTitre, Corps, etiquette, focus, lienDiscret } from "../projet/ecriture";
import { Attente, Cadre, numero, surtitre, titreH1 } from "./Playbook";

// Écrire le Playbook, d'après la v1 : créer un chapitre (playbook_chapters/new),
// le modifier avec ses co-auteurs, son rang et sa corbeille
// (playbook_chapters/edit), écrire ou modifier une page (playbook_pages/_form,
// edit) et la corbeille des admins (playbook/corbeille). Les droits sont ceux
// du serveur ; un texte qui porte des pièces jointes se modifie dans
// l'ancienne version, qui seule sait les garder.

const erreurDeChamp = "m-0 text-sm font-bold text-red-700";
const ADMINS = "Seuls les admins du hub gèrent les chapitres du Playbook.";

const message = (e: unknown) => (e instanceof ApiError ? (e.details as { error?: { message?: string; field?: string } }).error : undefined);

// Une alerte qui prend le focus à chaque refus (effet sur le compteur).
function Alerte({ texte, n }: { texte: string | null; n: number }) {
  const ref = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (n > 0 && texte) ref.current?.focus();
  }, [n, texte]);
  if (!texte) return null;
  return (
    <p key={n} ref={ref} tabIndex={-1} role="alert" className="m-0 text-sm font-bold text-red-700 focus:outline-none">
      {texte}
    </p>
  );
}

function EnTete({ retour, retourLibelle, titre, h1, sur }: { retour: string; retourLibelle: string; titre: string; h1: React.RefObject<HTMLHeadingElement | null>; sur?: string }) {
  return (
    <>
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link to={retour} className={`inline-flex min-h-11 items-center gap-1 font-bold text-brand-700 no-underline hover:underline ${focus}`}>
          <span aria-hidden="true">←</span> <span className="[overflow-wrap:anywhere]">{retourLibelle}</span>
        </Link>
      </nav>
      <header className="flex flex-col gap-1">
        {sur && <p className={surtitre}>{sur}</p>}
        <h1 ref={h1} tabIndex={-1} className={titreH1}>
          {titre}
        </h1>
      </header>
    </>
  );
}

// Le texte riche : dans l'éditeur, ou, s'il porte des pièces jointes, un lien
// vers le formulaire de l'ancienne version.
function TexteRiche({ ids, editeur, editable, initial, v1, libelle, aideTexte }: { ids: string; editeur: React.RefObject<EditeurHandle | null>; editable: boolean; initial: string; v1: string | null; libelle: string; aideTexte?: string }) {
  if (!editable)
    return (
      <div className="flex flex-col gap-1 rounded-xl border border-loam-200 bg-loam-50 px-4 py-3 text-sm text-loam-700">
        <p className="m-0 font-bold text-loam-800">{libelle}</p>
        <p className="m-0">Ce texte porte des images, des vidéos ou des documents : il se modifie dans l'ancienne version, pour ne pas les perdre.</p>
        {v1 && (
          <p className="m-0">
            <a href={v1} className={`inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`}>
              Modifier le texte dans l'ancienne version
            </a>
          </p>
        )}
      </div>
    );
  return (
    <div className="flex flex-col gap-1">
      <Corps ids={ids} editeur={editeur} initial={initial} libelle={libelle} />
      {aideTexte && <p className={aide}>{aideTexte}</p>}
      {v1 && (
        <p className="m-0">
          <a href={v1} className={`inline-flex min-h-11 items-center text-sm font-bold text-brand-700 underline ${focus}`}>
            Ajouter une image ou un document dans l'ancienne version
          </a>
        </p>
      )}
    </div>
  );
}

const htmlDe = (editeur: React.RefObject<EditeurHandle | null>, initial: string) => {
  const html = editeur.current?.html() ?? initial;
  return texteDe(html) ? html : "";
};

// Nouveau chapitre (admins du hub)

export function PlaybookChapitreNouveau() {
  const accueil = usePlaybook();
  const h1 = useRef<HTMLHeadingElement>(null);
  const ids = useId();
  const navigate = useNavigate();
  const creer = useCreerChapitre();
  const editeur = useRef<EditeurHandle>(null);
  const champTitre = useRef<HTMLInputElement>(null);
  const [titre, setTitre] = useState("");
  const [erreurTitre, setErreurTitre] = useState<string>();
  const [nTitre, setNTitre] = useState(0);
  const [alerte, setAlerte, nAlerte] = useAlertText();
  useFocusALArrivee(accueil.data ? "nouveau-chapitre" : null, h1);

  if (!accueil.data)
    return (
      <Cadre courant="/app/playbook/chapitres/nouveau">
        <Attente requete={accueil} quoi="le Playbook" titre="Nouveau chapitre" introuvable="Ce hub n'a pas de Playbook, ou tu n'y as pas accès." h1={h1} />
      </Cadre>
    );

  const envoyer = (e: React.FormEvent) => {
    e.preventDefault();
    if (creer.isPending) return;
    setAlerte(null);
    if (!titre.trim()) {
      setErreurTitre("Donne un titre.");
      setNTitre((n) => n + 1);
      champTitre.current?.focus();
      return;
    }
    setErreurTitre(undefined);
    creer.mutate(
      { title: titre.trim(), description: htmlDe(editeur, "") },
      {
        onSuccess: (r) => navigate(`/playbook/chapitres/${r.playbook_chapter.id}`, { state: { annonce: r.notice } }),
        onError: (err) => setAlerte(message(err)?.message ?? "Le chapitre n'a pas pu être créé. Ton texte est gardé."),
      },
    );
  };

  return (
    <Cadre courant="/app/playbook/chapitres/nouveau">
      <EnTete retour="/playbook" retourLibelle="Playbook" titre="Nouveau chapitre" h1={h1} />
      {!accueil.data.gestion ? (
        <p className="m-0 text-loam-700">{ADMINS}</p>
      ) : (
        <form noValidate onSubmit={envoyer} className={`${carte} flex flex-col gap-5`}>
          <ChampTitre ids={ids} titre={titre} setTitre={setTitre} erreur={erreurTitre} cle={nTitre} occupe={creer.isPending} champTitre={champTitre} />
          <TexteRiche ids={ids} editeur={editeur} editable initial="" v1={null} libelle="Présentation du chapitre" />
          <div className="flex flex-wrap items-center gap-3">
            <button type="submit" aria-disabled={creer.isPending || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
              {creer.isPending ? "Création…" : "Créer le chapitre"}
            </button>
            <Link to="/playbook" className={lienDiscret}>
              Annuler
            </Link>
          </div>
          <Alerte texte={alerte} n={nAlerte} />
        </form>
      )}
    </Cadre>
  );
}

// Modifier un chapitre (admins du hub)

export function PlaybookChapitreModifier() {
  const id = numero(useParams().id);
  const requete = useEditionChapitre(id);
  const h1 = useRef<HTMLHeadingElement>(null);
  const d = requete.data;
  const [annonce, annoncer] = useAnnouncer();
  const interdit = !d && requete.error instanceof ApiError && requete.error.status === 403;
  useFocusALArrivee(d ? `modifier-chapitre-${d.id}` : interdit ? "interdit" : null, h1);
  const courant = `/app/playbook/chapitres/${id}`;

  if (interdit)
    return (
      <Cadre courant={courant}>
        <EnTete retour={`/playbook/chapitres/${id}`} retourLibelle="Le chapitre" titre="Modifier le chapitre" h1={h1} />
        <p className="m-0 text-loam-700">{ADMINS}</p>
      </Cadre>
    );
  if (!id || !d)
    return (
      <Cadre courant={courant}>
        <Attente
          requete={id ? requete : { ...requete, data: undefined, error: new ApiError(404, "not_found") }}
          quoi="le chapitre"
          titre="Chapitre introuvable"
          introuvable="Ce chapitre est introuvable, ou tu n'y as pas accès."
          h1={h1}
        />
      </Cadre>
    );
  return (
    <Cadre courant={courant}>
      <EnTete retour={`/playbook/chapitres/${d.id}`} retourLibelle={d.titre} titre="Modifier le chapitre" h1={h1} />
      <p role="status" className="sr-only">
        {annonce}
      </p>
      <FormulaireChapitre d={d} />
      <Coauteurs d={d} annoncer={annoncer} />
      <OrdreEtCorbeille d={d} annoncer={annoncer} />
    </Cadre>
  );
}

function FormulaireChapitre({ d }: { d: EditionChapitre }) {
  const ids = useId();
  const navigate = useNavigate();
  const modifier = useModifierChapitre(d.id);
  const editeur = useRef<EditeurHandle>(null);
  const champTitre = useRef<HTMLInputElement>(null);
  // Le formulaire part du chapitre tel qu'il était à l'ouverture.
  const [titre, setTitre] = useState(d.titre);
  const [initial] = useState(d.description.source_html ?? "");
  const [erreurTitre, setErreurTitre] = useState<string>();
  const [nTitre, setNTitre] = useState(0);
  const [alerte, setAlerte, nAlerte] = useAlertText();

  const envoyer = (e: React.FormEvent) => {
    e.preventDefault();
    if (modifier.isPending) return;
    setAlerte(null);
    if (!titre.trim()) {
      setErreurTitre("Donne un titre.");
      setNTitre((n) => n + 1);
      champTitre.current?.focus();
      return;
    }
    setErreurTitre(undefined);
    modifier.mutate(
      { title: titre.trim(), ...(d.description.editable ? { description: htmlDe(editeur, initial) } : {}) },
      {
        onSuccess: (r) => navigate(`/playbook/chapitres/${d.id}`, { state: { annonce: r.notice } }),
        onError: (err) => setAlerte(message(err)?.message ?? "Le chapitre n'a pas pu être enregistré. Ton texte est gardé."),
      },
    );
  };
  return (
    <form noValidate onSubmit={envoyer} className={`${carte} flex flex-col gap-5`}>
      <ChampTitre ids={ids} titre={titre} setTitre={setTitre} erreur={erreurTitre} cle={nTitre} occupe={modifier.isPending} champTitre={champTitre} />
      <TexteRiche ids={ids} editeur={editeur} editable={d.description.editable} initial={initial} v1={d.v1} libelle="Présentation du chapitre" />
      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={modifier.isPending || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
          {modifier.isPending ? "Enregistrement…" : "Enregistrer"}
        </button>
        <Link to={`/playbook/chapitres/${d.id}`} className={lienDiscret}>
          Annuler
        </Link>
      </div>
      <Alerte texte={alerte} n={nAlerte} />
    </form>
  );
}

// Les co-auteurs (v1 `playbook_chapters/edit`) : la liste, « Retirer » après
// confirmation, et l'ajout parmi l'équipe du hub. Après un geste, le focus va
// au titre de la section (la ligne retirée n'existe plus).
function Coauteurs({ d, annoncer }: { d: EditionChapitre; annoncer: (t: string) => void }) {
  const ids = useId();
  const ajouter = useAjouterCoauteur(d.id);
  const retirer = useRetirerCoauteur(d.id);
  const [choix, setChoix] = useState("");
  const [aRetirer, setARetirer] = useState<Membre | null>(null);
  const [alerte, setAlerte, nAlerte] = useAlertText();
  const titre = useRef<HTMLHeadingElement>(null);
  const [apres, setApres] = useState(0);
  useEffect(() => {
    if (apres > 0) titre.current?.focus();
  }, [apres]);
  const occupe = ajouter.isPending || retirer.isPending;
  const reussi = (notice: string) => {
    annoncer(notice);
    setApres((n) => n + 1);
  };
  const echec = (err: unknown) => setAlerte(message(err)?.message ?? "Le changement n'a pas pu être enregistré. Réessaie.");

  return (
    <section aria-labelledby={`${ids}-t`} className={`${carte} flex flex-col gap-3`} data-testid="playbook-coauteurs">
      <h2 ref={titre} id={`${ids}-t`} tabIndex={-1} className="m-0 text-lg font-black text-loam-900 focus:outline-none">
        Co-auteurs
      </h2>
      <p className="m-0 text-sm text-loam-700">Un co-auteur peut ajouter, modifier et supprimer les pages de ce chapitre.</p>
      {d.coauteurs.length > 0 && (
        <ul className="m-0 flex list-none flex-col divide-y divide-loam-100 p-0">
          {d.coauteurs.map((c) => (
            <li key={c.id} className="flex flex-col gap-2 py-1">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <span className="font-bold text-loam-800 [overflow-wrap:anywhere]">{c.nom}</span>
                <button
                  type="button"
                  aria-label={`Retirer ${c.nom}`}
                  aria-expanded={aRetirer?.id === c.id}
                  onClick={() => setARetirer(c)}
                  className={`inline-flex min-h-11 items-center rounded-lg px-3 text-sm text-loam-700 underline hover:text-red-700 ${focus}`}
                >
                  Retirer
                </button>
              </div>
              {aRetirer?.id === c.id && (
                <ConfirmationEnLigne
                  texte={`Retirer ${c.nom} des co-auteurs de ce chapitre ?`}
                  libelle="Retirer"
                  nommeeParLaQuestion
                  danger
                  envoi={retirer.isPending}
                  onConfirmer={() =>
                    retirer.mutate(c.id, {
                      onSuccess: (r) => {
                        setARetirer(null);
                        setAlerte(null);
                        reussi(r.notice);
                      },
                      onError: (err) => {
                        setARetirer(null);
                        echec(err);
                      },
                    })
                  }
                  onAnnuler={() => {
                    setARetirer(null);
                    window.setTimeout(() => document.querySelector<HTMLElement>(`[aria-label="Retirer ${CSS.escape(c.nom)}"]`)?.focus());
                  }}
                />
              )}
            </li>
          ))}
        </ul>
      )}
      {d.candidats.length > 0 && (
        <form
          className="flex flex-wrap items-end gap-2"
          onSubmit={(e) => {
            e.preventDefault();
            if (occupe) return;
            // « Ajouter » sans personne choisie : le dire, plutôt qu'un bouton muet.
            if (!choix) return setAlerte("Choisis d'abord la personne à ajouter.");
            setAlerte(null);
            ajouter.mutate(Number(choix), {
              onSuccess: (r) => {
                setChoix("");
                reussi(r.notice);
              },
              onError: echec,
            });
          }}
        >
          <div className="flex min-w-0 flex-1 flex-col gap-1">
            <label htmlFor={`${ids}-choix`} className={etiquette}>
              Ajouter un co-auteur
            </label>
            <select id={`${ids}-choix`} value={choix} onChange={(e) => setChoix(e.target.value)} className={champ}>
              <option value="">Choisir une personne</option>
              {d.candidats.map((m) => (
                <option key={m.id} value={m.id}>
                  {m.nom}
                </option>
              ))}
            </select>
          </div>
          <button type="submit" aria-disabled={occupe || !choix || undefined} className={boutonSecondaire}>
            Ajouter
          </button>
        </form>
      )}
      <Alerte texte={alerte} n={nAlerte} />
    </section>
  );
}

// Monter, descendre, supprimer le chapitre.
function OrdreEtCorbeille({ d, annoncer }: { d: EditionChapitre; annoncer: (t: string) => void }) {
  const ids = useId();
  const navigate = useNavigate();
  const deplacer = useDeplacerChapitre(d.id);
  const supprimer = useSupprimerChapitre(d.id);
  const [confirmer, setConfirmer] = useState(false);
  const [alerte, setAlerte, nAlerte] = useAlertText();
  const haut = useRef<HTMLButtonElement>(null);
  const bas = useRef<HTMLButtonElement>(null);
  const declencheur = useRef<HTMLButtonElement>(null);
  const [apres, setApres] = useState<{ sens: Sens; n: number } | null>(null);
  const { position, total } = d.rang;
  useEffect(() => {
    if (!apres) return;
    const voulu = apres.sens === "up" ? haut.current : bas.current;
    (voulu ?? (apres.sens === "up" ? bas.current : haut.current))?.focus();
  }, [apres, position]);

  const bouger = (sens: Sens) => {
    if (deplacer.isPending) return;
    setAlerte(null);
    deplacer.mutate(sens, {
      onSuccess: (r) => {
        annoncer(`${r.notice} Position ${r.playbook_chapter_edit.rang.position} sur ${r.playbook_chapter_edit.rang.total}.`);
        setApres((a) => ({ sens, n: (a?.n ?? 0) + 1 }));
      },
      onError: (err) => setAlerte(message(err)?.message ?? "L'ordre n'a pas pu être enregistré. Réessaie."),
    });
  };

  return (
    <section aria-labelledby={`${ids}-t`} className="flex flex-col gap-3 border-t border-loam-200 pt-5">
      <h2 id={`${ids}-t`} className="m-0 text-lg font-black text-loam-900">
        Place dans le Playbook
      </h2>
      <p className="m-0 text-sm text-loam-700">
        Chapitre {position} sur {total}.
      </p>
      {total > 1 && (
        <p className="m-0 flex flex-wrap gap-2">
          {position > 1 && (
            <button ref={haut} type="button" onClick={() => bouger("up")} aria-disabled={deplacer.isPending || undefined} className={boutonSecondaire}>
              Monter
            </button>
          )}
          {position < total && (
            <button ref={bas} type="button" onClick={() => bouger("down")} aria-disabled={deplacer.isPending || undefined} className={boutonSecondaire}>
              Descendre
            </button>
          )}
        </p>
      )}
      <div className="flex flex-col gap-2">
        <div>
          <button
            ref={declencheur}
            type="button"
            aria-expanded={confirmer}
            onClick={() => setConfirmer(true)}
            className={`${bouton} bg-white text-red-800 ring-1 ring-inset ring-red-200`}
          >
            Supprimer le chapitre
          </button>
        </div>
        {confirmer && (
          <ConfirmationEnLigne
            texte="Supprimer ce chapitre et ses pages ? Un admin pourra le récupérer depuis la corbeille du Playbook."
            libelle="Supprimer le chapitre"
            nommeeParLaQuestion
            danger
            envoi={supprimer.isPending}
            onConfirmer={() =>
              supprimer.mutate(undefined, {
                onSuccess: (r) => navigate(r.lien.replace(/^\/app/, ""), { state: { annonce: r.notice } }),
                onError: (err) => {
                  setConfirmer(false);
                  setAlerte(message(err)?.message ?? "Le chapitre n'a pas pu être supprimé.");
                },
              })
            }
            onAnnuler={() => {
              setConfirmer(false);
              window.setTimeout(() => declencheur.current?.focus());
            }}
          />
        )}
      </div>
      <Alerte texte={alerte} n={nAlerte} />
    </section>
  );
}

// Une page : nouvelle (admins et co-auteurs du chapitre) ou à modifier

export function PlaybookPageNouvelle() {
  const chapitreId = numero(useParams().id);
  const requete = useNouvellePage(chapitreId);
  const h1 = useRef<HTMLHeadingElement>(null);
  const d = requete.data;
  const creer = useCreerPage(chapitreId);
  useFocusALArrivee(d ? `nouvelle-page-${chapitreId}` : null, h1);
  const courant = `/app/playbook/chapitres/${chapitreId}`;
  if (!chapitreId || !d)
    return (
      <Cadre courant={courant}>
        <Attente
          requete={chapitreId ? requete : { ...requete, data: undefined, error: new ApiError(404, "not_found") }}
          quoi="le formulaire"
          titre="Écriture impossible"
          introuvable="Ce chapitre est introuvable, ou tu n'y écris pas : un admin du hub peut te nommer co-auteur."
          h1={h1}
        />
      </Cadre>
    );
  return (
    <Cadre courant={courant}>
      <EnTete retour={`/playbook/chapitres/${d.chapitre.id}`} retourLibelle={d.chapitre.titre} titre="Nouvelle page" h1={h1} sur={d.chapitre.titre} />
      <FormulairePage
        depart={{ title: "", status: "draft", key_page: false, review_on: null, author_ids: d.auteurs }}
        corps={{ editable: true, source_html: "" }}
        v1={null}
        statuts={d.statuts}
        membres={d.membres}
        annuler={`/playbook/chapitres/${d.chapitre.id}`}
        envoi={creer.isPending}
        envoyer={(p, faits) => creer.mutate(p, faits)}
      />
    </Cadre>
  );
}

export function PlaybookPageModifier() {
  const id = numero(useParams().id);
  const requete = useEditionPage(id);
  const h1 = useRef<HTMLHeadingElement>(null);
  const d = requete.data;
  const modifier = useModifierPage(id);
  const interdit = !d && requete.error instanceof ApiError && requete.error.status === 403;
  useFocusALArrivee(d ? `modifier-page-${d.id}` : interdit ? "interdit" : null, h1);
  const courant = `/app/playbook/pages/${id}`;
  if (interdit)
    return (
      <Cadre courant={courant}>
        <EnTete retour={`/playbook/pages/${id}`} retourLibelle="La page" titre="Modifier la page" h1={h1} />
        <p className="m-0 text-loam-700">Seuls les admins du hub et les co-auteurs du chapitre modifient ses pages.</p>
      </Cadre>
    );
  if (!id || !d)
    return (
      <Cadre courant={courant}>
        <Attente
          requete={id ? requete : { ...requete, data: undefined, error: new ApiError(404, "not_found") }}
          quoi="la page"
          titre="Page introuvable"
          introuvable="Cette page est introuvable, ou tu n'y as pas accès."
          h1={h1}
        />
      </Cadre>
    );
  return (
    <Cadre courant={courant}>
      <EnTete retour={`/playbook/pages/${d.id}`} retourLibelle={d.titre} titre="Modifier la page" h1={h1} sur={d.chapitre.titre} />
      <FormulairePage
        depart={{ title: d.titre, status: d.statut, key_page: d.page_cle, review_on: d.revision_le, author_ids: d.auteurs }}
        corps={d.corps}
        v1={d.v1}
        statuts={d.statuts}
        membres={d.membres}
        annuler={`/playbook/pages/${d.id}`}
        envoi={modifier.isPending}
        envoyer={(p, faits) => modifier.mutate(p, faits)}
      />
      <SupprimerPage id={d.id} />
    </Cadre>
  );
}

type Faits = { onSuccess: (r: { lien: string; notice: string }) => void; onError: (e: unknown) => void };

// Le formulaire de la v1 (`playbook_pages/_form`) : titre, contenu, puis les
// réglages (statut, date de révision, auteurs, page clé).
function FormulairePage({
  depart,
  corps,
  v1,
  statuts,
  membres,
  annuler,
  envoi,
  envoyer,
}: {
  depart: PageAEcrire;
  corps: { editable: boolean; source_html: string | null };
  v1: string | null;
  statuts: StatutPossible[];
  membres: Membre[];
  annuler: string;
  envoi: boolean;
  envoyer: (p: PageAEcrire, faits: Faits) => void;
}) {
  const ids = useId();
  const navigate = useNavigate();
  const editeur = useRef<EditeurHandle>(null);
  const champTitre = useRef<HTMLInputElement>(null);
  const champDate = useRef<HTMLInputElement>(null);
  const [titre, setTitre] = useState(depart.title);
  const [initial] = useState(corps.source_html ?? "");
  const [statut, setStatut] = useState(depart.status);
  const [cle, setCle] = useState(depart.key_page);
  const [revision, setRevision] = useState(depart.review_on ?? "");
  const [auteurs, setAuteurs] = useState<number[]>(depart.author_ids);
  const [erreurs, setErreurs] = useState<{ titre?: string; date?: string }>({});
  const [nErreurs, setNErreurs] = useState(0);
  const [alerte, setAlerte, nAlerte] = useAlertText();

  const refuser = (champ: "titre" | "date", texte: string) => {
    setErreurs({ [champ]: texte });
    setNErreurs((n) => n + 1);
    (champ === "titre" ? champTitre : champDate).current?.focus();
  };

  const soumettre = (e: React.FormEvent) => {
    e.preventDefault();
    if (envoi) return;
    setAlerte(null);
    if (!titre.trim()) return refuser("titre", "Donne un titre.");
    setErreurs({});
    envoyer(
      {
        title: titre.trim(),
        ...(corps.editable ? { body: htmlDe(editeur, initial) } : {}),
        status: statut,
        key_page: cle,
        review_on: revision || null,
        author_ids: auteurs,
      },
      {
        onSuccess: (r) => navigate(r.lien.replace(/^\/app/, ""), { state: { annonce: r.notice } }),
        onError: (err) => {
          const refus = message(err);
          if (refus?.field === "title") return refuser("titre", refus.message ?? "Donne un titre.");
          if (refus?.field === "review_on") return refuser("date", refus.message ?? "Donne une date valide.");
          setAlerte(refus?.message ?? "La page n'a pas pu être enregistrée. Ton texte est gardé.");
        },
      },
    );
  };

  const basculer = (id: number) => setAuteurs((a) => (a.includes(id) ? a.filter((x) => x !== id) : [...a, id]));

  return (
    <form noValidate onSubmit={soumettre} className={`${carte} flex flex-col gap-5`} data-testid="playbook-page-form">
      <ChampTitre ids={ids} titre={titre} setTitre={setTitre} erreur={erreurs.titre} cle={nErreurs} occupe={envoi} champTitre={champTitre} />
      <TexteRiche
        ids={ids}
        editeur={editeur}
        editable={corps.editable}
        initial={initial}
        v1={v1}
        libelle="Contenu"
        aideTexte="Un lien YouTube ou Vimeo seul sur sa ligne devient la vidéo. Pour une image ou un document, enregistre d'abord ton texte : l'ancienne version ne reprend que ce qui est enregistré."
      />

      <fieldset className="m-0 flex flex-col gap-4 rounded-xl border border-loam-200 p-4">
        <legend className="px-1 text-sm font-black text-loam-900">Réglages de la page</legend>
        <div className="grid gap-4 md:grid-cols-2">
          <Champ ids={ids} nom="statut" libelle="Statut" aideTexte="Seule une page publiée est visible par toute l'équipe.">
            {(props) => (
              <select {...props} value={statut} onChange={(e) => setStatut(e.target.value as PageAEcrire["status"])} className={champ}>
                {statuts.map((s) => (
                  <option key={s.cle} value={s.cle}>
                    {s.libelle}
                  </option>
                ))}
              </select>
            )}
          </Champ>
          <Champ ids={ids} nom="revision" libelle="Date de révision" aideTexte="À cette date, les auteurs reçoivent un rappel pour relire la page." erreur={erreurs.date} cle={nErreurs}>
            {(props) => <input {...props} ref={champDate} type="date" value={revision} onChange={(e) => setRevision(e.target.value)} className={champ} />}
          </Champ>
        </div>
        <fieldset className="m-0 flex flex-col gap-1 border-0 p-0">
          <legend className={`${etiquette} mb-1 p-0`}>Auteurs</legend>
          <p id={`${ids}-auteurs-aide`} className={aide}>
            Montrés en tête de la page et abonnés à son fil. Sans choix, c'est toi.
          </p>
          <div className="grid max-h-56 gap-1 overflow-y-auto rounded-lg border border-loam-200 p-2 sm:grid-cols-2" data-testid="playbook-choix-auteurs">
            {membres.map((m) => (
              <label key={m.id} className="flex min-h-11 items-center gap-2 rounded px-1.5 text-sm text-loam-800 hover:bg-loam-50">
                <input type="checkbox" checked={auteurs.includes(m.id)} onChange={() => basculer(m.id)} className="h-5 w-5 flex-none accent-brand-600" />
                <span className="[overflow-wrap:anywhere]">{m.nom}</span>
              </label>
            ))}
          </div>
        </fieldset>
        <label className="flex min-h-11 items-start gap-2 text-[15px] text-loam-800">
          <input type="checkbox" checked={cle} onChange={(e) => setCle(e.target.checked)} aria-describedby={`${ids}-cle-aide`} className="mt-1 h-5 w-5 flex-none accent-brand-600" />
          <span className="flex flex-col">
            <span className="font-bold">Page clé</span>
            <span id={`${ids}-cle-aide`} className="text-xs text-loam-600">
              Chacun est invité à confirmer « J'ai lu ».
            </span>
          </span>
        </label>
      </fieldset>

      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={envoi || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
          {envoi ? "Enregistrement…" : "Enregistrer"}
        </button>
        <Link to={annuler} className={lienDiscret}>
          Annuler
        </Link>
      </div>
      <Alerte texte={alerte} n={nAlerte} />
    </form>
  );
}

type PropsChamp = { id: string; "aria-describedby": string; "aria-invalid"?: true };

function Champ({ ids, nom, libelle, aideTexte, erreur, cle = 0, children }: { ids: string; nom: string; libelle: string; aideTexte: string; erreur?: string; cle?: number; children: (p: PropsChamp) => ReactNode }) {
  const id = `${ids}-${nom}`;
  return (
    <div className="flex flex-col gap-1">
      <label htmlFor={id} className={etiquette}>
        {libelle}
      </label>
      {children({ id, "aria-describedby": erreur ? `${id}-aide ${id}-erreur` : `${id}-aide`, ...(erreur ? { "aria-invalid": true as const } : {}) })}
      <p id={`${id}-aide`} className={aide}>
        {aideTexte}
      </p>
      {erreur && (
        <p key={cle} id={`${id}-erreur`} role="alert" className={erreurDeChamp}>
          {erreur}
        </p>
      )}
    </div>
  );
}

function SupprimerPage({ id }: { id: number }) {
  const navigate = useNavigate();
  const supprimer = useSupprimerPage(id);
  const [confirmer, setConfirmer] = useState(false);
  const [alerte, setAlerte, nAlerte] = useAlertText();
  const declencheur = useRef<HTMLButtonElement>(null);
  return (
    <section className="flex flex-col gap-2 border-t border-loam-200 pt-5">
      <div>
        <button
          ref={declencheur}
          type="button"
          aria-expanded={confirmer}
          onClick={() => setConfirmer(true)}
          className={`${bouton} bg-white text-red-800 ring-1 ring-inset ring-red-200`}
          data-testid="playbook-supprimer-page"
        >
          Supprimer la page
        </button>
      </div>
      <p className={aide}>Une page supprimée part à la corbeille du Playbook, où les admins peuvent toujours la récupérer.</p>
      {confirmer && (
        <ConfirmationEnLigne
          texte="Supprimer cette page ? Un admin pourra la récupérer depuis la corbeille du Playbook."
          libelle="Supprimer la page"
          nommeeParLaQuestion
          danger
          envoi={supprimer.isPending}
          onConfirmer={() =>
            supprimer.mutate(undefined, {
              onSuccess: (r) => navigate(r.lien.replace(/^\/app/, ""), { state: { annonce: r.notice } }),
              onError: (err) => {
                setConfirmer(false);
                setAlerte(message(err)?.message ?? "La page n'a pas pu être supprimée.");
              },
            })
          }
          onAnnuler={() => {
            setConfirmer(false);
            window.setTimeout(() => declencheur.current?.focus());
          }}
        />
      )}
      <Alerte texte={alerte} n={nAlerte} />
    </section>
  );
}

// La corbeille du Playbook (admins du hub) : rien n'y est jamais purgé.

export function PlaybookCorbeille() {
  const requete = useCorbeille();
  const restaurer = useRestaurer();
  const h1 = useRef<HTMLHeadingElement>(null);
  const d = requete.data;
  const [annonce, annoncer] = useAnnouncer();
  const [alerte, setAlerte, nAlerte] = useAlertText();
  const [apres, setApres] = useState(0);
  const liste = useRef<HTMLUListElement>(null);
  const interdit = !d && requete.error instanceof ApiError && requete.error.status === 403;
  useFocusALArrivee(d ? "corbeille" : interdit ? "interdit" : null, h1);
  // L'élément restauré quitte la liste : le focus va au premier « Restaurer »
  // qui reste, ou au titre quand la corbeille est vide.
  useEffect(() => {
    if (apres === 0) return;
    (liste.current?.querySelector<HTMLElement>("button") ?? h1.current)?.focus();
  }, [apres, d?.elements.length]);

  if (!d && !interdit)
    return (
      <Cadre courant="/app/playbook/corbeille">
        <Attente requete={requete} quoi="la corbeille" titre="Corbeille du Playbook" introuvable="Ce hub n'a pas de Playbook, ou tu n'y as pas accès." h1={h1} />
      </Cadre>
    );
  return (
    <Cadre courant="/app/playbook/corbeille">
      <EnTete retour="/playbook" retourLibelle="Playbook" titre="Corbeille du Playbook" h1={h1} />
      <p role="status" className="sr-only">
        {annonce}
      </p>
      {!d ? (
        <p className="m-0 text-loam-700">Seuls les admins du hub lisent la corbeille du Playbook.</p>
      ) : (
        <>
          <p className="m-0 max-w-[65ch] text-loam-700">{d.intro}</p>
          {d.elements.length === 0 ? (
            <p className="m-0 text-loam-600">{d.vide}</p>
          ) : (
            <ul ref={liste} className="m-0 flex list-none flex-col divide-y divide-loam-200 rounded-xl border border-loam-200 bg-white p-0" data-testid="playbook-corbeille">
              {d.elements.map((e) => (
                <li key={e.id} className="flex flex-wrap items-center justify-between gap-3 px-4 py-3">
                  <div className="min-w-0">
                    <p className="m-0 font-bold text-loam-800 [overflow-wrap:anywhere]">{e.titre}</p>
                    <p className="m-0 text-sm text-loam-600">
                      {[e.genre, e.chapitre, e.supprime_le].filter(Boolean).join(" · ")}
                    </p>
                  </div>
                  <button
                    type="button"
                    aria-label={`Restaurer « ${e.titre} »`}
                    aria-disabled={restaurer.isPending || undefined}
                    onClick={() => {
                      if (restaurer.isPending) return;
                      setAlerte(null);
                      restaurer.mutate(e.id, {
                        onSuccess: (r) => {
                          annoncer(r.notice);
                          setApres((n) => n + 1);
                        },
                        onError: (err) => setAlerte(message(err)?.message ?? "La restauration n'a pas pu se faire. Réessaie."),
                      });
                    }}
                    className={boutonSecondaire}
                  >
                    Restaurer
                  </button>
                </li>
              ))}
            </ul>
          )}
          <Alerte texte={alerte} n={nAlerte} />
        </>
      )}
    </Cadre>
  );
}
