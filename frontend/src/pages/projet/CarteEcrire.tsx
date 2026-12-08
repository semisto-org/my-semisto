import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useAjouterCarte, useTableauDeCartes, type NouvelleCarte } from "../../api/projectCardTable";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { Echec, echecInitial } from "../../ui/Echec";
import { ChoixPersonnes } from "../academy/Reglages";
import { EditeurRiche, type EditeurHandle } from "../messagerie/EditeurRiche";
import { texteDe } from "../messagerie/riche";
import { bouton, champ, etiquette, focus, principal, refus, secondaire } from "./cartes";

// « Ajouter une carte » : le formulaire de la modale v1 (titre, assignés,
// échéance, notes, sous-tâches), dans une page. « Enregistrer et nouvelle »
// reste sur la page, vide, dans la même colonne.

type LigneSousTache = { cle: number; title: string; due_on: string; assignees: number[] };

export function CarteEcrire() {
  const { id = "", tableId = "" } = useParams();
  const [params] = useSearchParams();
  const valide = [id, tableId].every((n) => /^[1-9]\d*$/.test(n));
  const requete = useTableauDeCartes(valide ? id : "", valide ? tableId : "");
  const donnees = requete.data;
  const titreH1 = useRef<HTMLHeadingElement>(null);
  const [annonce, annoncer] = useAnnouncer();

  const introuvable = !valide || (!donnees && requete.error instanceof ApiError && [403, 404].includes(requete.error.status));
  useEffect(() => {
    if (donnees || introuvable) titreH1.current?.focus();
  }, [donnees?.tableau.id, introuvable]); // eslint-disable-line react-hooks/exhaustive-deps
  return (
    <div className="flex max-w-[760px] flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane">
        <Link to={`/projets/${id}/tableaux/${tableId}`} className={`inline-flex min-h-11 items-center gap-1 text-sm font-bold text-brand-700 no-underline hover:underline ${focus}`}>
          <span aria-hidden="true">←</span>
          {donnees ? donnees.tableau.title : "Tableau de cartes"}
        </Link>
      </nav>
      <p role="status" className="sr-only">
        {annonce}
      </p>
      <h1 ref={titreH1} tabIndex={-1} className="m-0 text-2xl font-black text-brand-800 focus:outline-none">
        Ajouter une carte
      </h1>
      {introuvable ? (
        <p className="m-0 text-loam-700">Ce tableau est introuvable, ou tu n'y as pas accès.</p>
      ) : donnees ? (
        donnees.projet.writable ? (
          <Formulaire key={tableId} projetId={id} tableId={tableId} donnees={donnees} colonneInitiale={Number(params.get("colonne"))} annoncer={annoncer} />
        ) : (
          <p className="m-0 text-loam-700">Tu lis ce projet sans pouvoir y écrire.</p>
        )
      ) : echecInitial(requete) ? (
        <Echec quoi="le tableau" requete={requete} />
      ) : (
        <p role="status" className="text-loam-500">
          Chargement…
        </p>
      )}
    </div>
  );
}

function Formulaire({
  projetId,
  tableId,
  donnees,
  colonneInitiale,
  annoncer,
}: {
  projetId: string;
  tableId: string;
  donnees: NonNullable<ReturnType<typeof useTableauDeCartes>["data"]>;
  colonneInitiale: number;
  annoncer: (t: string) => void;
}) {
  const navigate = useNavigate();
  const ajouter = useAjouterCarte(projetId);
  // Terminé est terminal : on y arrive en déplaçant une carte, jamais en y posant.
  const colonnes = donnees.colonnes.filter((c) => c.kind !== "done");
  const [colonne, setColonne] = useState(String(colonnes.find((c) => c.id === colonneInitiale)?.id ?? colonnes[0]?.id ?? ""));
  const [titre, setTitre] = useState("");
  const [assignes, setAssignes] = useState<number[]>([]);
  const [echeance, setEcheance] = useState("");
  const [sous, setSous] = useState<LigneSousTache[]>([]);
  const [erreurTitre, setErreurTitre, cleTitre] = useAlertText();
  const [erreur, setErreur, cleErreur] = useAlertText();
  const [n, setN] = useState(0);
  const editeur = useRef<EditeurHandle>(null);
  const champTitre = useRef<HTMLInputElement>(null);
  const prochain = useRef(0);
  const id = useId();
  const personnes = donnees.personnes.flatMap((p) => (p.id ? [{ id: p.id, nom: p.name }] : []));

  const envoyer = (e: FormEvent, encore: boolean) => {
    e.preventDefault();
    if (ajouter.isPending) return;
    setErreur(null);
    if (!titre.trim()) {
      setErreurTitre("Donne un titre à la carte.");
      champTitre.current?.focus();
      return;
    }
    setErreurTitre(null);
    const html = editeur.current?.html() ?? "";
    const carte: NouvelleCarte = {
      title: titre.trim(),
      assignee_ids: assignes,
      due_on: echeance || undefined,
      content: texteDe(html) ? html : undefined,
      subtasks: sous
        .filter((s) => s.title.trim())
        .map((s) => ({ title: s.title.trim(), due_on: s.due_on || undefined, assignee_ids: s.assignees })),
    };
    ajouter.mutate(
      { hubId: donnees.projet.hub_id, colonneId: Number(colonne), carte },
      {
        onSuccess: () => {
          if (encore) {
            annoncer("Carte ajoutée. Le formulaire est vide pour la suivante.");
            setTitre("");
            setAssignes([]);
            setEcheance("");
            setSous([]);
            editeur.current?.vider();
            setN((x) => x + 1);
            champTitre.current?.focus();
          } else {
            navigate(`/projets/${projetId}/tableaux/${tableId}`, { state: { annonce: "Carte ajoutée." } });
          }
        },
        onError: (er) => setErreur(refus(er, er instanceof ApiError && er.status === 422 ? "La carte n'a pas pu être enregistrée : vérifie les champs." : "La carte n'a pas pu être enregistrée. Réessaie.")),
      },
    );
  };

  return (
    <form onSubmit={(e) => envoyer(e, false)} noValidate className="flex flex-col gap-5 rounded-2xl border border-loam-200/70 bg-white p-5 shadow-sm sm:p-7">
      <div className="flex flex-col gap-1">
        <label htmlFor={`${id}-colonne`} className={etiquette}>
          Colonne
        </label>
        <select id={`${id}-colonne`} value={colonne} onChange={(e) => setColonne(e.target.value)} className={champ}>
          {colonnes.map((c) => (
            <option key={c.id} value={c.id}>
              {c.name}
            </option>
          ))}
        </select>
      </div>

      <div className="flex flex-col gap-1">
        <label htmlFor={`${id}-titre`} className={etiquette}>
          Titre de la carte
        </label>
        <input
          id={`${id}-titre`}
          ref={champTitre}
          value={titre}
          onChange={(e) => setTitre(e.target.value)}
          aria-invalid={erreurTitre ? true : undefined}
          aria-describedby={erreurTitre ? `${id}-titre-erreur` : undefined}
          className={champ}
        />
        {erreurTitre && (
          <p id={`${id}-titre-erreur`} key={cleTitre} role="alert" className="m-0 text-sm font-bold text-red-700">
            {erreurTitre}
          </p>
        )}
      </div>

      <ChoixPersonnes titre="Assigner" aideTexte="Les personnes du projet. Chacune retrouve la carte dans « Mes tâches »." proposables={personnes} choisis={assignes} onChange={setAssignes} />

      <div className="flex flex-col gap-1">
        <label htmlFor={`${id}-echeance`} className={etiquette}>
          Échéance
        </label>
        <input id={`${id}-echeance`} type="date" value={echeance} onChange={(e) => setEcheance(e.target.value)} className={`${champ} w-auto`} />
      </div>

      <div className="flex flex-col gap-1">
        <span id={`${id}-notes`} className={etiquette}>
          Notes
        </span>
        <div className="rounded-lg border border-loam-300 bg-white">
          <EditeurRiche key={n} ref={editeur} id={`${id}-notes-zone`} label="Notes de la carte" labelledBy={`${id}-notes`} placeholder="Ajouter des détails…" initial="" />
        </div>
      </div>

      <fieldset className="m-0 flex flex-col gap-3 border-0 p-0">
        <legend className={etiquette}>Sous-tâches</legend>
        {sous.map((s, i) => (
          <div key={s.cle} className="flex flex-col gap-2 rounded-lg border border-loam-200 p-3">
            <div className="flex flex-wrap items-end gap-2">
              <div className="flex min-w-48 flex-1 flex-col gap-1">
                <label htmlFor={`${id}-s${s.cle}-titre`} className={etiquette}>
                  Titre de la sous-tâche {i + 1}
                </label>
                <input id={`${id}-s${s.cle}-titre`} value={s.title} onChange={(e) => setSous(sous.map((x) => (x.cle === s.cle ? { ...x, title: e.target.value } : x)))} className={champ} />
              </div>
              <div className="flex flex-col gap-1">
                <label htmlFor={`${id}-s${s.cle}-date`} className={etiquette}>
                  Échéance de la sous-tâche {i + 1}
                </label>
                <input id={`${id}-s${s.cle}-date`} type="date" value={s.due_on} onChange={(e) => setSous(sous.map((x) => (x.cle === s.cle ? { ...x, due_on: e.target.value } : x)))} className={`${champ} w-auto`} />
              </div>
              <button
                type="button"
                onClick={() => {
                  const reste = sous.filter((x) => x.cle !== s.cle);
                  setSous(reste);
                  annoncer(`Sous-tâche ${i + 1} retirée.`);
                  window.setTimeout(() => document.getElementById(`${id}-ajouter-sous`)?.focus());
                }}
                className={secondaire}
              >
                Retirer{" "}<span className="sr-only">la sous-tâche {i + 1}</span>
              </button>
            </div>
            <ChoixPersonnes
              titre={`Assigner la sous-tâche ${i + 1}`}
              aideTexte="Les personnes du projet."
              proposables={personnes}
              choisis={s.assignees}
              onChange={(ids) => setSous(sous.map((x) => (x.cle === s.cle ? { ...x, assignees: ids } : x)))}
            />
          </div>
        ))}
        <div>
          <button
            id={`${id}-ajouter-sous`}
            type="button"
            onClick={() => {
              const cle = prochain.current++;
              setSous([...sous, { cle, title: "", due_on: "", assignees: [] }]);
              window.setTimeout(() => document.getElementById(`${id}-s${cle}-titre`)?.focus());
            }}
            className={secondaire}
          >
            Ajouter une sous-tâche
          </button>
        </div>
      </fieldset>

      {erreur && (
        <p key={cleErreur} role="alert" className="m-0 text-sm font-bold text-red-700">
          {erreur}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={ajouter.isPending || undefined} className={principal}>
          {ajouter.isPending ? "Enregistrement…" : "Enregistrer la carte"}
        </button>
        <button type="button" aria-disabled={ajouter.isPending || undefined} onClick={(e) => envoyer(e as unknown as FormEvent, true)} className={secondaire}>
          Enregistrer et nouvelle
        </button>
        <Link to={`/projets/${projetId}/tableaux/${tableId}`} className={`${bouton} text-loam-800 underline`}>
          Annuler
        </Link>
      </div>
    </form>
  );
}
