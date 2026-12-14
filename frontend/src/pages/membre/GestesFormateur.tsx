import { createContext, useContext, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { ApiError } from "../../api/client";
import { tailleLisible } from "../../api/envoiDirect";
import { useAlbumSession, useDeposerDocuments, useRetirerDocument, type OutilsFormateur } from "../../api/memberActivities";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";

// Les gestes du formateur sur une activité (v1 `academy/_document_upload`,
// `_document_item`, `_session_album`, ISC-267/269) : déposer des documents
// destinés aux participant·es, en retirer un, poser l'album photo d'une
// session. Ils servent la fiche (un formateur qui la lit sans y être inscrit)
// et l'Espace formateur ; `cle` est la requête relue après chaque geste.

const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const etiquette = "block text-xs font-semibold uppercase tracking-wide text-texte-discret";
const champ = `mt-1.5 block min-h-11 w-full rounded-lg border border-filet-champ bg-white px-3 py-2 text-sm text-encre ${focus}`;
const aide = "m-0 mt-1 text-xs text-texte-discret";
const primaire = `inline-flex min-h-11 items-center rounded-full bg-encre px-4 text-sm font-semibold text-white hover:bg-encre-douce ${focus}`;
const secondaire = `inline-flex min-h-11 items-center rounded-lg px-3 text-sm font-medium text-texte-discret hover:text-encre ${focus}`;
const TITRE_DEPOT = "activite-depot-titre";

type Contexte = { activityId: number; outils: OutilsFormateur; cle: readonly unknown[]; annoncer: (m: string) => void };
const GestesContexte = createContext<Contexte | null>(null);

function messageDe(err: unknown, repli: string) {
  const message = err instanceof ApiError ? (err.details.error as { message?: unknown } | undefined)?.message : null;
  return typeof message === "string" ? message : repli;
}

// Le fournisseur : sans `outils` (pas formateur, ou prise d'identité), aucun geste ne s'affiche.
export function GestesFormateur({
  activityId,
  outils,
  cle,
  children,
}: {
  activityId: number;
  outils: OutilsFormateur | null;
  cle: readonly unknown[];
  children: ReactNode;
}) {
  const [annonce, annoncer] = useAnnouncer();
  if (!outils) return <>{children}</>;
  return (
    <GestesContexte.Provider value={{ activityId, outils, cle, annoncer }}>
      {children}
      <p role="status" className="sr-only" data-testid="formateur-annonce">
        {annonce}
      </p>
    </GestesContexte.Provider>
  );
}

// « Ajouter un document » : plusieurs fichiers, une cible (général ou une session), un nom facultatif.
export function DepotDocuments() {
  const g = useContext(GestesContexte);
  if (!g) return null;
  return <FormulaireDepot g={g} />;
}

function FormulaireDepot({ g }: { g: Contexte }) {
  const id = useId();
  const champFichiers = useRef<HTMLInputElement>(null);
  const formulaire = useRef<HTMLFormElement>(null);
  const [fichiers, setFichiers] = useState<File[]>([]);
  const [cible, setCible] = useState("");
  const [nom, setNom] = useState("");
  const [progres, setProgres] = useState<number | null>(null);
  const [erreur, setErreur, erreurN] = useAlertText();
  const deposer = useDeposerDocuments(g.activityId, g.cle);
  const limite = tailleLisible(g.outils.max_bytes);

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (deposer.isPending) return;
    const tropLourd = fichiers.find((f) => f.size > g.outils.max_bytes);
    const probleme =
      fichiers.length === 0 ? "Choisis au moins un fichier." : tropLourd ? `Le fichier « ${tropLourd.name} » dépasse la limite de ${limite}.` : null;
    if (probleme) {
      setErreur(probleme);
      champFichiers.current?.focus();
      return;
    }
    setErreur(null);
    setProgres(0);
    deposer.mutate(
      { files: fichiers, session_id: cible, name: nom, onProgress: setProgres },
      {
        onSuccess: ({ notice }) => {
          setProgres(null);
          formulaire.current?.reset();
          setFichiers([]);
          setNom("");
          g.annoncer(notice);
        },
        onError: (err) => {
          setProgres(null);
          setErreur(messageDe(err, "Les documents n'ont pas pu être déposés. Réessaie dans un instant."));
          champFichiers.current?.focus();
        },
      },
    );
  };

  return (
    <section aria-labelledby={TITRE_DEPOT} className="rounded-2xl border border-encre/10 bg-white p-5" data-testid="formateur-depot">
      <h3 id={TITRE_DEPOT} tabIndex={-1} className="m-0 text-lg font-[family-name:var(--font-display)] font-medium text-encre focus:outline-none">
        Ajouter un document
      </h3>
      <form ref={formulaire} noValidate onSubmit={envoyer} className="mt-4 flex flex-col gap-4">
        <div>
          <label htmlFor={`${id}-fichiers`} className={etiquette}>
            Fichier(s)
          </label>
          <input
            ref={champFichiers}
            id={`${id}-fichiers`}
            type="file"
            multiple
            onChange={(e) => {
              setFichiers(Array.from(e.target.files ?? []));
              setErreur(null);
            }}
            aria-invalid={erreur ? true : undefined}
            aria-describedby={erreur ? `${id}-aide ${id}-erreur` : `${id}-aide`}
            className={`${champ} py-2`}
          />
          <p id={`${id}-aide`} className={aide}>
            Plusieurs fichiers d'un coup, {limite} au maximum par fichier.
          </p>
        </div>
        <div>
          <label htmlFor={`${id}-cible`} className={etiquette}>
            Rattacher à
          </label>
          <select id={`${id}-cible`} value={cible} onChange={(e) => setCible(e.target.value)} className={champ}>
            <option value="">Général (non lié à une session)</option>
            {g.outils.sessions.map((s) => (
              <option key={s.id} value={s.id}>
                {s.label}
              </option>
            ))}
          </select>
        </div>
        <div>
          <label htmlFor={`${id}-nom`} className={etiquette}>
            Nom
          </label>
          <input
            id={`${id}-nom`}
            type="text"
            maxLength={255}
            autoComplete="off"
            value={nom}
            onChange={(e) => setNom(e.target.value)}
            aria-describedby={`${id}-nom-aide`}
            className={champ}
          />
          <p id={`${id}-nom-aide`} className={aide}>
            Facultatif : sans nom, celui du fichier est repris.
          </p>
        </div>
        {erreur && (
          <p key={erreurN} id={`${id}-erreur`} role="alert" className="m-0 text-sm font-medium text-[#B01A19]" data-testid="formateur-depot-erreur">
            {erreur}
          </p>
        )}
        {progres !== null && deposer.isPending && (
          <p className="m-0 text-sm text-texte-discret" data-testid="formateur-depot-progres">
            Envoi : {Math.round(progres * 100)} %
          </p>
        )}
        <div>
          <button type="submit" aria-disabled={deposer.isPending || undefined} className={primaire}>
            {deposer.isPending ? "Envoi en cours…" : "Envoyer"}
          </button>
        </div>
      </form>
    </section>
  );
}

// « Supprimer » sur un document : une confirmation dans la page, puis la corbeille.
export function RetraitDocument({ documentId, nom }: { documentId: number; nom: string }) {
  const g = useContext(GestesContexte);
  if (!g) return null;
  return <Retrait g={g} documentId={documentId} nom={nom} />;
}

function Retrait({ g, documentId, nom }: { g: Contexte; documentId: number; nom: string }) {
  const bouton = useRef<HTMLButtonElement>(null);
  const [ouvert, setOuvert] = useState(false);
  const [erreur, setErreur, erreurN] = useAlertText();
  const retirer = useRetirerDocument(g.activityId, g.cle);
  return (
    <span className={`flex flex-col items-end gap-2 ${ouvert ? "basis-full" : "flex-none"}`}>
      {!ouvert && (
        <button
          ref={bouton}
          type="button"
          aria-label={`Supprimer ${nom}`}
          onClick={() => setOuvert(true)}
          className={`inline-flex min-h-11 flex-none items-center rounded-lg px-2 text-sm font-semibold text-[#B01A19] underline ${focus}`}
        >
          Supprimer
        </button>
      )}
      {ouvert && (
        <ConfirmationEnLigne
          texte={`Supprimer « ${nom} » ?`}
          libelle="Supprimer"
          danger
          envoi={retirer.isPending}
          testId="formateur-retrait"
          onConfirmer={() =>
            // `mutateAsync` : la ligne s'en va avec la relecture, la suite doit courir quand même.
            retirer.mutateAsync(documentId).then(
              ({ notice }) => {
                g.annoncer(notice);
                document.getElementById(TITRE_DEPOT)?.focus();
              },
              (err) => setErreur(messageDe(err, "Le document n'a pas pu être supprimé. Réessaie dans un instant.")),
            )
          }
          onAnnuler={() => {
            setOuvert(false);
            setErreur(null);
            requestAnimationFrame(() => bouton.current?.focus());
          }}
        />
      )}
      {erreur && (
        <span key={erreurN} role="alert" className="text-sm font-medium text-[#B01A19]">
          {erreur}
        </span>
      )}
    </span>
  );
}

// L'album photo d'une session : ajouter, modifier ou retirer (vide) le lien.
export function AlbumFormateur({ sessionId, valeur }: { sessionId: number; valeur: string | null }) {
  const g = useContext(GestesContexte);
  if (!g || valeur === null) return null;
  return <Album g={g} sessionId={sessionId} valeur={valeur} />;
}

function Album({ g, sessionId, valeur }: { g: Contexte; sessionId: number; valeur: string }) {
  const id = useId();
  const bouton = useRef<HTMLButtonElement>(null);
  const champLien = useRef<HTMLInputElement>(null);
  const [ouvert, setOuvert] = useState(false);
  const [lien, setLien] = useState(valeur);
  const [erreur, setErreur, erreurN] = useAlertText();
  const enregistrer = useAlbumSession(g.activityId, g.cle);
  const fermer = () => {
    setOuvert(false);
    setErreur(null);
    requestAnimationFrame(() => bouton.current?.focus());
  };

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (enregistrer.isPending) return;
    setErreur(null);
    enregistrer.mutate(
      { sessionId, url: lien },
      {
        onSuccess: ({ notice }) => {
          fermer();
          g.annoncer(notice);
        },
        onError: (err) => {
          setErreur(messageDe(err, "L'album n'a pas pu être enregistré. Réessaie dans un instant."));
          champLien.current?.focus();
        },
      },
    );
  };

  return (
    <div className="mt-2" data-testid="formateur-album">
      <button
        ref={bouton}
        type="button"
        aria-expanded={ouvert}
        aria-controls={`${id}-form`}
        onClick={() => {
          setLien(valeur);
          setOuvert((o) => !o);
        }}
        className={`inline-flex min-h-11 items-center text-sm font-semibold text-[#2D6A4F] underline ${focus}`}
      >
        {valeur ? "Modifier l'album photo" : "Ajouter l'album photo"}
      </button>
      {ouvert && (
        <form
          id={`${id}-form`}
          noValidate
          onSubmit={envoyer}
          onKeyDown={(e) => {
            if (e.key === "Escape") {
              e.preventDefault();
              fermer();
            }
          }}
          aria-label="Album photo de la session"
          className="mt-2 flex flex-col gap-2"
        >
          <label htmlFor={`${id}-lien`} className={etiquette}>
            Lien de l'album
          </label>
          <input
            ref={champLien}
            id={`${id}-lien`}
            type="url"
            inputMode="url"
            value={lien}
            onChange={(e) => setLien(e.target.value)}
            placeholder="https://photos.app.goo.gl/…"
            aria-invalid={erreur ? true : undefined}
            aria-describedby={erreur ? `${id}-aide ${id}-erreur` : `${id}-aide`}
            className={champ}
          />
          <p id={`${id}-aide`} className={aide}>
            Laisse vide pour retirer le lien.
          </p>
          {erreur && (
            <p key={erreurN} id={`${id}-erreur`} role="alert" className="m-0 text-sm font-medium text-[#B01A19]" data-testid="formateur-album-erreur">
              {erreur}
            </p>
          )}
          <div className="flex flex-wrap items-center gap-2">
            <button type="submit" aria-disabled={enregistrer.isPending || undefined} className={primaire}>
              {enregistrer.isPending ? "Enregistrement…" : "Valider"}
            </button>
            <button type="button" onClick={fermer} className={secondaire}>
              Annuler
            </button>
          </div>
        </form>
      )}
    </div>
  );
}
