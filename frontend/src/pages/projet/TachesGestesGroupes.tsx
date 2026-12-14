import { useId, useMemo, useRef, useState } from "react";
import { ApiError } from "../../api/client";
import { compteRendu, useGesteGroupe, type GesteGroupe, type TodosetProjet } from "../../api/projectTodoset";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { champ, focus } from "./ecriture";

// Les gestes GROUPÉS de l'outil Tâches (v1 #791) : on coche des tâches, à travers
// les listes de la page, et la barre propose d'assigner, poser ou décaler une
// échéance, déplacer, archiver ou mettre à la corbeille d'un coup. Chaque geste
// appelle POST /todosets/:id/todos/bulk, qui rejoue les mêmes règles que le geste
// unitaire ; la barre ne décide de rien.

const petit = `inline-flex min-h-11 items-center justify-center rounded-full border border-encre/20 bg-white px-3 text-sm font-bold text-encre hover:bg-survol-liste aria-disabled:opacity-60 ${focus}`;

const messageDErreur = (e: unknown): string => {
  if (e instanceof ApiError) {
    if (e.code === "read_only_project") return "Tu lis ce projet sans pouvoir y écrire.";
    if (e.code === "empty_selection") return "Ces tâches ne sont plus là. Recharge la page puis réessaie.";
    if (e.code === "not_project_members") return "Cette personne ne voit pas le projet : elle ne peut pas recevoir les tâches.";
    if (e.code === "confirmation_required") return "Mettre des tâches à la corbeille demande une confirmation.";
  }
  return "Le geste n'a pas pu être appliqué. Rien n'a été modifié.";
};

const nombre = (n: number) => (n > 1 ? `${n} tâches sélectionnées` : `${n} tâche sélectionnée`);

export function BarreGroupee({
  ids,
  todoset,
  hubId,
  projetId,
  annoncer,
  onVider,
  apres,
}: {
  ids: number[];
  todoset: TodosetProjet;
  hubId: number;
  projetId: string;
  annoncer: (message: string) => void;
  onVider: () => void;
  // Où poser le focus quand la barre disparaît (la sélection a été vidée).
  apres: () => void;
}) {
  const geste = useGesteGroupe(projetId);
  const id = useId();
  const [personne, setPersonne] = useState("");
  const [echeance, setEcheance] = useState("");
  const [jours, setJours] = useState("7");
  const [cible, setCible] = useState("");
  const [confirmer, setConfirmer] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  // Le champ en faute (sa saisie manque) : il porte `aria-invalid` et `aria-describedby`, et reprend le focus.
  const [enFaute, setEnFaute] = useState<"personne" | "echeance" | "jours" | "cible" | null>(null);
  const declencheurCorbeille = useRef<HTMLButtonElement>(null);
  const occupe = geste.isPending;

  const personnes = useMemo(
    () => [{ valeur: "", libelle: "Choisir une personne" }, ...(todoset.personnes ?? []).map((p) => ({ valeur: String(p.id), libelle: p.name }))],
    [todoset.personnes],
  );
  const cibles = useMemo(
    () => [
      { valeur: "", libelle: "Choisir une liste" },
      ...(todoset.cibles ?? []).map((c) => ({ valeur: String(c.id), libelle: c.liste ? `${c.liste} : ${c.title}` : c.title })),
    ],
    [todoset.cibles],
  );

  const lancer = (action: GesteGroupe, extra: { personne?: number; echeance?: string; jours?: number; cible?: number } = {}) => {
    if (occupe) return;
    setErreur(null);
    setEnFaute(null);
    geste.mutate(
      { todosetId: todoset.id, hubId, action, ids, ...extra },
      {
        onSuccess: (r) => {
          const absents = r.absent_assignees ?? [];
          const prevenir =
            absents.length === 0
              ? ""
              : absents.length === 1
                ? ` ${absents[0]!.name} est absent·e${absents[0]!.back_on ? `, de retour le ${absents[0]!.back_on.slice(8, 10)}/${absents[0]!.back_on.slice(5, 7)}` : ""}.`
                : ` ${absents.map((a) => a.name).join(", ")} sont absent·es.`;
          annoncer(`${compteRendu(action, r.count)}${prevenir}`);
          setConfirmer(false);
          onVider();
          apres();
        },
        onError: (e) => {
          const dit = messageDErreur(e);
          // Le role="alert" de la barre l'annonce : pas de seconde annonce.
          setErreur(dit);
          if (action === "trash") setConfirmer(false);
        },
      },
    );
  };

  const erreurId = `${id}-erreur`;
  const champId = (nom: string) => `${id}-${nom}`;
  const manque = (champ: "personne" | "echeance" | "jours" | "cible", message: string) => {
    setErreur(message);
    setEnFaute(champ);
    document.getElementById(champId(champ))?.focus();
  };
  const lie = (champ: "personne" | "echeance" | "jours" | "cible") =>
    enFaute === champ && erreur ? ({ "aria-invalid": true, "aria-describedby": erreurId } as const) : {};

  return (
    <section
      aria-label="Gestes sur les tâches sélectionnées"
      data-testid="barre-groupee"
      className="sticky top-2 z-20 flex flex-wrap items-end gap-x-4 gap-y-3 rounded-xl border border-prune/20 bg-tuile-lavande/95 px-3 py-3 shadow-sm backdrop-blur"
    >
      <p role="status" className="m-0 min-h-11 self-center text-sm font-bold text-encre">
        {nombre(ids.length)}
      </p>

      {personnes.length > 1 && (
        <div className="flex flex-wrap items-end gap-2">
          <ListeCherchable etiquette="Assigner à" etiquetteVisible="text-xs font-bold text-encre-douce" options={personnes} valeur={personne} onChoisir={setPersonne}
            className="w-56"
            inputId={champId("personne")}
            invalid={enFaute === "personne" && !!erreur}
            describedBy={enFaute === "personne" && erreur ? erreurId : undefined}
          />
          <button
            type="button"
            aria-disabled={occupe}
            onClick={() => (personne ? lancer("assign", { personne: Number(personne) }) : manque("personne", "Choisis d'abord une personne à assigner."))}
            className={petit}
          >
            Assigner
          </button>
        </div>
      )}

      <div className="flex flex-wrap items-end gap-2">
        <label className="flex flex-col gap-1 text-xs font-bold text-encre-douce">
          Échéance
          <input id={champId("echeance")} type="date" value={echeance} onChange={(e) => setEcheance(e.target.value)} className={`${champ} w-44`} {...lie("echeance")} />
        </label>
        <button
          type="button"
          aria-disabled={occupe}
          onClick={() => (echeance ? lancer("due", { echeance }) : manque("echeance", "Choisis d'abord une date d'échéance."))}
          className={petit}
        >
          Poser l'échéance
        </button>
      </div>

      <div className="flex flex-wrap items-end gap-2">
        <label className="flex flex-col gap-1 text-xs font-bold text-encre-douce">
          Décaler de (jours)
          <input id={champId("jours")} type="number" step={1} value={jours} onChange={(e) => setJours(e.target.value)} className={`${champ} w-24`} {...lie("jours")} />
        </label>
        <button
          type="button"
          aria-disabled={occupe}
          onClick={() => {
            const n = Number.parseInt(jours, 10);
            if (!Number.isFinite(n) || n === 0) return manque("jours", "Indique un nombre de jours différent de zéro.");
            lancer("shift", { jours: n });
          }}
          className={petit}
        >
          Décaler
        </button>
      </div>

      {cibles.length > 1 && (
        <div className="flex flex-wrap items-end gap-2">
          <ListeCherchable etiquette="Déplacer vers" etiquetteVisible="text-xs font-bold text-encre-douce" options={cibles} valeur={cible} onChoisir={setCible}
            className="w-64"
            inputId={champId("cible")}
            invalid={enFaute === "cible" && !!erreur}
            describedBy={enFaute === "cible" && erreur ? erreurId : undefined}
          />
          <button
            type="button"
            aria-disabled={occupe}
            onClick={() => (cible ? lancer("move", { cible: Number(cible) }) : manque("cible", "Choisis d'abord la liste où ranger ces tâches."))}
            className={petit}
          >
            Déplacer
          </button>
        </div>
      )}

      <div className="flex flex-wrap items-end gap-2">
        <button type="button" aria-disabled={occupe} onClick={() => lancer("archive")} className={petit}>
          Archiver
        </button>
        {confirmer ? (
          <ConfirmationEnLigne
            texte="Mettre les tâches sélectionnées à la corbeille ?"
            libelle="Mettre à la corbeille"
            danger
            envoi={occupe}
            onConfirmer={() => lancer("trash")}
            onAnnuler={() => {
              setConfirmer(false);
              window.setTimeout(() => declencheurCorbeille.current?.focus());
            }}
          />
        ) : (
          <button
            ref={declencheurCorbeille}
            type="button"
            aria-disabled={occupe}
            aria-expanded={false}
            onClick={() => setConfirmer(true)}
            className={petit.replace("border border-encre/20", "border-2 border-alerte").replace("text-encre hover:bg-survol-liste", "text-alerte hover:bg-tuile-rose hover:text-ton-erreur")}
          >
            Mettre à la corbeille
          </button>
        )}
      </div>

      <button
        type="button"
        onClick={() => {
          onVider();
          apres();
        }}
        className={`ml-auto inline-flex min-h-11 items-center px-2 text-sm text-texte-discret underline ${focus}`}
      >
        Tout décocher
      </button>

      {erreur && (
        <p id={erreurId} role="alert" className="m-0 basis-full text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
    </section>
  );
}
