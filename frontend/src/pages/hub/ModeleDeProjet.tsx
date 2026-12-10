import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { useParams } from "react-router";
import { ApiError } from "../../api/client";
import { envoyerFichier } from "../../api/envoiDirect";
import {
  useAjouterListeAuModele,
  useAjouterTacheAuModele,
  useModele,
  useModifierModele,
  type ListeDuModele,
  type PageModele,
} from "../../api/hubReglages";
import { useMe } from "../../api/me";
import { RichText } from "../../components/RichText";
import { useAnnouncer } from "../../lib/announce";
import { type EditeurHandle } from "../messagerie/EditeurRiche";
import { corpsVide } from "../messagerie/riche";
import { Lien } from "../academy/CadreAcademy";
import { Corps } from "../projet/ecriture";
import { bouton, carte, champ, etiquette, focus, raison, useAdminDuHub } from "./CadreReglages";

// La page d'un MODÈLE de projet (v1 `projects#show` sur un modèle), pour les admins du hub :
// son nom, sa description (l'éditeur riche), ses outils, et pour l'outil Tâches ses listes et
// leurs tâches, avec les gestes qui construisent un modèle (renommer, décrire, ajouter une liste,
// ajouter une tâche). Un modèle n'est pas un projet : il ne paraît ni dans les listes de projets,
// ni dans la recherche, ni dans Mes tâches ; cette page est sa seule porte. Messages, documents,
// fichiers et cartes d'un modèle s'éditent encore dans la page v1 du modèle (lien en bas).

const MODELES = "/app/hub/reglages/modeles";

export function ModeleDeProjet() {
  const { id } = useParams();
  const modeleId = Number(id);
  const admin = useAdminDuHub();
  const requete = useModele(modeleId, admin === true && Number.isInteger(modeleId));
  const titre = useRef<HTMLHeadingElement>(null);
  const m = requete.data;

  return (
    <div className="flex min-w-0 max-w-[960px] flex-col gap-6">
      <nav aria-label="Fil d'Ariane" className="text-sm text-loam-600">
        <ol className="m-0 flex list-none flex-wrap items-center gap-x-2 p-0">
          <li className="flex items-center gap-x-2">
            <Lien url="/app/hub/settings" className={`inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`}>
              Réglages du hub
            </Lien>
            <span aria-hidden="true">›</span>
          </li>
          <li className="flex items-center gap-x-2">
            <Lien url={MODELES} className={`inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`}>
              Modèles de projet
            </Lien>
            <span aria-hidden="true">›</span>
          </li>
          <li aria-current="page">{m?.name ?? "Modèle"}</li>
        </ol>
      </nav>
      <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(1.75rem,6vw,2.6rem)] font-black leading-tight text-loam-900 focus:outline-none">
        {m?.name ?? "Modèle de projet"}
      </h1>

      {admin === false || (requete.error instanceof ApiError && requete.error.status === 403) ? (
        <div role="alert" className={`${carte} p-6`}>
          <h2 className="m-0 text-xl font-black text-loam-900">Accès réservé</h2>
          <p className="mb-0 mt-2 text-loam-700">Les modèles de projet sont réservés aux admins du hub.</p>
        </div>
      ) : requete.error instanceof ApiError && requete.error.status === 404 ? (
        <div role="alert" className={`${carte} p-6`}>
          <h2 className="m-0 text-xl font-black text-loam-900">Modèle introuvable</h2>
          <p className="mb-0 mt-2 text-loam-700">Ce modèle n'existe pas dans ce hub.</p>
        </div>
      ) : requete.isPending ? (
        <p role="status" className="m-0 text-loam-600">
          Chargement…
        </p>
      ) : !m ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger ce modèle.</p>
          <button type="button" onClick={() => void requete.refetch().then(() => titre.current?.focus())} className={`${bouton} bg-brand-600 text-white`}>
            Réessayer
          </button>
        </div>
      ) : (
        <Contenu m={m} />
      )}
    </div>
  );
}

function Contenu({ m }: { m: PageModele }) {
  const [annonce, annoncer] = useAnnouncer();
  return (
    <>
      <p role="status" className="m-0 font-bold text-loam-800 empty:sr-only">
        {annonce}
      </p>
      {m.status === "archived" && <p className="m-0 text-sm text-loam-700">Ce modèle est archivé : restaure-le depuis la liste des modèles pour lancer des projets avec.</p>}
      <p className="m-0 text-sm text-loam-600">
        Ce modèle n'est pas un projet : il ne figure ni dans la liste des projets, ni dans la recherche, ni dans Mes tâches. Lance un projet depuis lui dans la{" "}
        <Lien url={MODELES} className={`font-bold text-brand-700 underline ${focus}`}>
          liste des modèles
        </Lien>
        .
      </p>
      <NomEtDescription m={m} annoncer={annoncer} />
      <section aria-labelledby="modele-outils" className={`${carte} flex flex-col gap-2 p-5`}>
        <h2 id="modele-outils" className="m-0 text-lg font-bold text-loam-900">
          Outils
        </h2>
        {m.tools.length === 0 ? (
          <p className="m-0 text-sm text-loam-600">Aucun outil dans ce modèle.</p>
        ) : (
          <ul className="m-0 flex list-none flex-wrap gap-2 p-0">
            {m.tools.map((o) => (
              <li key={o.kind} className="rounded-full bg-loam-100 px-3 py-1 text-sm text-loam-800">
                {o.name}
              </li>
            ))}
          </ul>
        )}
      </section>
      <Listes m={m} annoncer={annoncer} />
      <p className="m-0 text-sm text-loam-600">
        Les messages, documents, fichiers et cartes d'un modèle se modifient encore dans la{" "}
        <a href={`/projects/${m.id}`} className={`font-bold text-brand-700 underline ${focus}`}>
          page v1 du modèle
        </a>
        .
      </p>
    </>
  );
}

function NomEtDescription({ m, annoncer }: { m: PageModele; annoncer: (t: string) => void }) {
  const ids = useId();
  const modifier = useModifierModele();
  const me = useMe();
  const [nom, setNom] = useState(m.name);
  const [erreur, setErreur] = useState<string | null>(null);
  const [alerte, setAlerte] = useState<string | null>(null);
  const editeur = useRef<EditeurHandle>(null);
  const touchee = useRef(false);
  const champNom = useRef<HTMLInputElement>(null);
  const refAlerte = useRef<HTMLParagraphElement>(null);

  useEffect(() => setNom(m.name), [m.name]);
  useEffect(() => {
    if (erreur) champNom.current?.focus();
  }, [erreur]);
  useEffect(() => {
    if (alerte) refAlerte.current?.focus();
  }, [alerte]);

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (modifier.isPending) return;
    setAlerte(null);
    if (!nom.trim()) {
      setErreur("Donne un nom au modèle.");
      return;
    }
    setErreur(null);
    if (m.description_editable && editeur.current?.enCours()) {
      setAlerte("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant d'enregistrer.");
      return;
    }
    const corps: { id: number; name: string; description?: string } = { id: m.id, name: nom.trim() };
    const avecDescription = m.description_editable && touchee.current;
    if (avecDescription) {
      const html = editeur.current?.html() ?? "";
      corps.description = corpsVide(html) ? "" : html;
    }
    modifier.mutate(corps, {
      onSuccess: () => {
        if (avecDescription) touchee.current = false;
        annoncer("Modèle enregistré.");
      },
      onError: (x) => setAlerte(`Modèle pas enregistré : ${raison(x, "ta saisie est gardée, réessaie.")}`),
    });
  };

  return (
    <section aria-labelledby={`${ids}-titre`} className={`${carte} flex flex-col gap-4 p-5`}>
      <h2 id={`${ids}-titre`} className="m-0 text-lg font-bold text-loam-900">
        Nom et description
      </h2>
      <form noValidate onSubmit={envoyer} className="flex flex-col gap-4">
        <div className="flex max-w-xl flex-col gap-1">
          <label htmlFor={`${ids}-nom`} className={etiquette}>
            Nom du modèle
          </label>
          <input
            id={`${ids}-nom`}
            ref={champNom}
            value={nom}
            onChange={(e) => setNom(e.target.value)}
            aria-invalid={erreur ? true : undefined}
            aria-describedby={erreur ? `${ids}-nom-erreur` : undefined}
            className={champ}
          />
          {erreur && (
            <p id={`${ids}-nom-erreur`} role="alert" className="m-0 text-sm font-bold text-brand-700">
              {erreur}
            </p>
          )}
        </div>
        {m.description_editable ? (
          <Corps
            ids={ids}
            editeur={editeur}
            initial={m.description_source_html ?? m.description_html ?? ""}
            libelle="Description"
            televerser={(f) => envoyerFichier(f, { hubId: me.data?.current_hub?.id ?? null })}
            onChange={() => {
              touchee.current = true;
            }}
          />
        ) : (
          <div className="flex flex-col gap-1">
            <p className="m-0 text-sm text-loam-700">La description porte un élément que cet écran ne sait pas garder (une vidéo ou un cadre intégré) : elle reste telle quelle.</p>
            {m.description_html && <RichText html={m.description_html} />}
          </div>
        )}
        {alerte && (
          <p ref={refAlerte} role="alert" tabIndex={-1} className="m-0 font-bold text-brand-800 focus:outline-none">
            {alerte}
          </p>
        )}
        <div>
          <button type="submit" aria-disabled={modifier.isPending || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
            Enregistrer
          </button>
        </div>
      </form>
    </section>
  );
}

function Listes({ m, annoncer }: { m: PageModele; annoncer: (t: string) => void }) {
  if (m.todoset_id === null) {
    return (
      <section aria-labelledby="modele-listes" className={`${carte} flex flex-col gap-2 p-5`}>
        <h2 id="modele-listes" className="m-0 text-lg font-bold text-loam-900">
          Listes de tâches
        </h2>
        <p className="m-0 text-sm text-loam-600">Ce modèle n'a pas l'outil Tâches : ajoute-le depuis la page v1 du modèle pour y poser des listes.</p>
      </section>
    );
  }
  return (
    <section aria-labelledby="modele-listes" className="flex flex-col gap-4">
      <h2 id="modele-listes" tabIndex={-1} className="m-0 text-lg font-bold text-loam-900 focus:outline-none">
        Listes de tâches <span className="font-normal text-loam-600">({m.listes.length})</span>
      </h2>
      <NouvelleListe todosetId={m.todoset_id} annoncer={annoncer} />
      {m.listes.length === 0 ? (
        <p className={`${carte} m-0 px-4 py-3 text-sm text-loam-600`}>Aucune liste pour l'instant. Crée la première.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-4 p-0">
          {m.listes.map((l) => (
            <Liste key={l.id} liste={l} annoncer={annoncer} />
          ))}
        </ul>
      )}
    </section>
  );
}

function NouvelleListe({ todosetId, annoncer }: { todosetId: number; annoncer: (t: string) => void }) {
  const id = useId();
  const ajouter = useAjouterListeAuModele();
  const [titre, setTitre] = useState("");
  const [erreur, setErreur] = useState<string | null>(null);
  const champRef = useRef<HTMLInputElement>(null);
  useEffect(() => {
    if (erreur) champRef.current?.focus();
  }, [erreur]);

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (ajouter.isPending) return;
    if (!titre.trim()) {
      setErreur("Donne un nom à la liste.");
      return;
    }
    setErreur(null);
    ajouter.mutate(
      { todosetId, title: titre.trim() },
      {
        onSuccess: () => {
          annoncer(`Liste « ${titre.trim()} » ajoutée.`);
          setTitre("");
          champRef.current?.focus();
        },
        onError: (x) => setErreur(`Liste pas ajoutée : ${raison(x, "réessaie.")}`),
      },
    );
  };

  return (
    <form noValidate onSubmit={envoyer} aria-label="Nouvelle liste" className="flex flex-wrap items-end gap-2">
      <div className="flex min-w-0 max-w-md flex-1 basis-60 flex-col gap-1">
        <label htmlFor={`${id}-titre`} className={etiquette}>
          Nom de la nouvelle liste
        </label>
        <input
          id={`${id}-titre`}
          ref={champRef}
          value={titre}
          onChange={(e) => setTitre(e.target.value)}
          aria-invalid={erreur ? true : undefined}
          aria-describedby={erreur ? `${id}-erreur` : undefined}
          className={champ}
        />
        {erreur && (
          <p id={`${id}-erreur`} role="alert" className="m-0 text-sm font-bold text-brand-700">
            {erreur}
          </p>
        )}
      </div>
      <button type="submit" aria-disabled={ajouter.isPending || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
        Nouvelle liste
      </button>
    </form>
  );
}

function Liste({ liste, annoncer }: { liste: ListeDuModele; annoncer: (t: string) => void }) {
  const id = useId();
  const ajouter = useAjouterTacheAuModele();
  const [titre, setTitre] = useState("");
  const [erreur, setErreur] = useState<string | null>(null);
  const champRef = useRef<HTMLInputElement>(null);
  useEffect(() => {
    if (erreur) champRef.current?.focus();
  }, [erreur]);

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (ajouter.isPending) return;
    if (!titre.trim()) {
      setErreur("Donne un titre à la tâche.");
      return;
    }
    setErreur(null);
    ajouter.mutate(
      { listeId: liste.id, title: titre.trim() },
      {
        onSuccess: () => {
          annoncer(`Tâche « ${titre.trim()} » ajoutée à ${liste.title}.`);
          setTitre("");
          champRef.current?.focus();
        },
        onError: (x) => setErreur(`Tâche pas ajoutée : ${raison(x, "réessaie.")}`),
      },
    );
  };

  return (
    <li className={`${carte} flex flex-col gap-3 p-4`} aria-labelledby={`${id}-nom`}>
      <h3 id={`${id}-nom`} className="m-0 break-words text-base font-bold text-loam-900">
        {liste.title}
      </h3>
      {liste.todos.length === 0 ? (
        <p className="m-0 text-sm text-loam-600">Aucune tâche dans cette liste.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-1 p-0">
          {liste.todos.map((t) => (
            <li key={t.id} className="text-[15px] text-loam-800">
              {t.title}
            </li>
          ))}
        </ul>
      )}
      <form noValidate onSubmit={envoyer} aria-label={`Ajouter une tâche à ${liste.title}`} className="flex flex-wrap items-end gap-2">
        <div className="flex min-w-0 flex-1 basis-60 flex-col gap-1">
          <label htmlFor={`${id}-titre`} className={etiquette}>
            Nouvelle tâche
          </label>
          <input
            id={`${id}-titre`}
            ref={champRef}
            value={titre}
            onChange={(e) => setTitre(e.target.value)}
            aria-invalid={erreur ? true : undefined}
            aria-describedby={erreur ? `${id}-erreur` : undefined}
            className={champ}
          />
          {erreur && (
            <p id={`${id}-erreur`} role="alert" className="m-0 text-sm font-bold text-brand-700">
              {erreur}
            </p>
          )}
        </div>
        <button type="submit" aria-disabled={ajouter.isPending || undefined} className={`${bouton} bg-white text-brand-800 ring-1 ring-inset ring-brand-300 aria-disabled:opacity-60`}>
          Ajouter la tâche
        </button>
      </form>
    </li>
  );
}

