import { useEffect, useId, useState, type FormEvent } from "react";
import { usePromouvoirGroupe, useTransformerEnGroupe, type TacheProjet } from "../../api/projectTodoset";
import { useUpdateTodo } from "../../api/projectTodo";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { ChoixPersonnes } from "../academy/Reglages";

// Les gestes qui changent la nature d'un conteneur de tâches (une liste devient
// un groupe d'une autre liste, un groupe devient une liste) et l'assignation
// d'une tâche depuis sa ligne, sans ouvrir sa page.

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-full px-4 text-bouton font-bold focus-visible:outline-2 focus-visible:outline-prune md:min-h-9";
const principal = `${bouton} bg-vert-action text-white aria-disabled:cursor-wait aria-disabled:opacity-70`;
const secondaire = `${bouton} border border-encre/14 bg-white text-encre`;
const panneau = "my-2 flex flex-col gap-3 rounded-xl border border-encre/10 bg-canevas/60 p-3";

const surEchap = (fermer: () => void) => (e: React.KeyboardEvent) => {
  if (e.key === "Escape" && !e.defaultPrevented) {
    e.preventDefault();
    fermer();
  }
};

// « Transformer en groupe d'une autre liste » : la liste rejoint la liste choisie
// comme groupe, avec ses tâches et ses commentaires.
export function TransformerEnGroupe({
  liste,
  autres,
  avecDescription,
  hubId,
  projetId,
  annoncer,
  onFermer,
  onFait,
}: {
  liste: { id: number; title: string };
  autres: { id: number; title: string }[];
  avecDescription: boolean;
  hubId: number;
  projetId: string;
  annoncer: (message: string) => void;
  onFermer: () => void;
  onFait?: (cibleId: number) => void;
}) {
  const id = useId();
  const transformer = useTransformerEnGroupe(projetId);
  const [choix, setChoix] = useState("");
  const [erreur, setErreur] = useState<string | null>(null);
  const options = [{ valeur: "", libelle: "Choisis une liste" }, ...autres.map((l) => ({ valeur: String(l.id), libelle: l.title }))];
  useEffect(() => {
    document.getElementById(`${id}-champ`)?.focus();
  }, [id]);
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (transformer.isPending) return;
    if (!choix) return setErreur("Choisis la liste qui va accueillir ce groupe.");
    const cible = autres.find((l) => String(l.id) === choix)!;
    setErreur(null);
    transformer.mutate(
      { listeId: liste.id, cibleId: cible.id, hubId },
      {
        onSuccess: () => {
          annoncer(`« ${liste.title} » est maintenant un groupe de la liste « ${cible.title} ».`);
          if (onFait) onFait(cible.id);
          else onFermer();
        },
        onError: () => setErreur("La liste n'a pas pu devenir un groupe. Rien n'a été modifié."),
      },
    );
  };
  return (
    <form noValidate onSubmit={envoyer} onKeyDown={surEchap(onFermer)} aria-label={`Transformer la liste « ${liste.title} » en groupe d'une autre liste`} className={panneau}>
      {autres.length === 0 ? (
        <p className="m-0 text-encre-douce">Il n'y a aucune autre liste dans ces tâches.</p>
      ) : (
        <>
          <ListeCherchable
            etiquette="Devenir un groupe de la liste"
            etiquetteVisible="text-sm font-bold text-encre"
            options={options}
            valeur={choix}
            onChoisir={(v) => {
              setChoix(v);
              setErreur(null);
            }}
            inputId={`${id}-champ`}
            invalid={erreur ? true : undefined}
            describedBy={`${id}-aide${erreur ? ` ${id}-erreur` : ""}`}
            className="sm:max-w-md"
            compact
          />
          <p id={`${id}-aide`} className="m-0 text-sm text-encre-douce">
            Ses tâches, accomplies comprises, et ses commentaires la suivent. Si elle a des groupes, ils deviennent des groupes de la liste choisie.
            {avecDescription && " Sa description, elle, ne sera pas gardée : un groupe n'a qu'un nom."}
          </p>
        </>
      )}
      {erreur && (
        <p id={`${id}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        {autres.length > 0 && (
          <button type="submit" aria-disabled={transformer.isPending || undefined} className={principal}>
            {transformer.isPending ? "Transformation…" : "Transformer en groupe"}
          </button>
        )}
        <button type="button" onClick={onFermer} className={secondaire}>
          Annuler
        </button>
      </div>
    </form>
  );
}

// « Transformer en liste » : le groupe devient une liste à part entière, au pied des listes.
export function usePromouvoir(projetId: string, hubId: number, annoncer: (message: string) => void) {
  const promouvoir = usePromouvoirGroupe(projetId);
  return {
    enCours: promouvoir.isPending,
    lancer: (groupe: { id: number; title: string }, apres?: () => void) => {
      if (promouvoir.isPending) return;
      promouvoir.mutate(
        { groupeId: groupe.id, hubId },
        {
          onSuccess: () => {
            annoncer(`Le groupe « ${groupe.title} » est maintenant une liste.`);
            apres?.();
          },
          onError: () => annoncer(`Le groupe « ${groupe.title} » n'a pas pu devenir une liste.`),
        },
      );
    },
  };
}

// Assigner depuis la ligne : les personnes de l'espace, cherchables, puis « Enregistrer ».
export function AssignerTache({
  t,
  personnes,
  hubId,
  projetId,
  annoncer,
  onFermer,
}: {
  t: TacheProjet;
  personnes: { id: number; name: string }[];
  hubId: number;
  projetId: string;
  annoncer: (message: string) => void;
  onFermer: () => void;
}) {
  const id = useId();
  const enregistrer = useUpdateTodo(projetId, t.id);
  const [choisis, setChoisis] = useState<number[]>(t.assignees.map((a) => a.id));
  const [erreur, setErreur] = useState<string | null>(null);
  // Quelqu'un d'assigné qui n'est plus proposé reste dans la liste : enregistrer ne le retire pas en silence.
  const proposables = [...personnes, ...t.assignees.filter((a) => !personnes.some((p) => p.id === a.id))].map((p) => ({ id: p.id, nom: p.name }));
  useEffect(() => {
    document.getElementById(id)?.querySelector<HTMLInputElement>("input")?.focus();
  }, [id]);
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (enregistrer.isPending) return;
    setErreur(null);
    enregistrer.mutate(
      { hubId, fields: { assignee_ids: choisis } },
      {
        onSuccess: () => {
          const noms = proposables.filter((p) => choisis.includes(p.id)).map((p) => p.nom);
          annoncer(noms.length ? `« ${t.title} » est assignée à ${noms.join(", ")}.` : `« ${t.title} » n'est plus assignée à personne.`);
          onFermer();
        },
        onError: () => setErreur("L'assignation n'a pas pu être enregistrée."),
      },
    );
  };
  return (
    <form id={id} noValidate onSubmit={envoyer} onKeyDown={surEchap(onFermer)} aria-label={`Assigner « ${t.title} »`} className={panneau}>
      <ChoixPersonnes
        titre="Assignée à"
        aideTexte="Tape un nom pour chercher. Chaque personne assignée est prévenue."
        proposables={proposables}
        choisis={choisis}
        onChange={setChoisis}
      />
      {erreur && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={enregistrer.isPending || undefined} className={principal}>
          {enregistrer.isPending ? "Enregistrement…" : "Enregistrer"}
        </button>
        <button type="button" onClick={onFermer} className={secondaire}>
          Annuler
        </button>
      </div>
    </form>
  );
}
