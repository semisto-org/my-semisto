import { useEffect, useId, useRef, useState } from "react";
import {
  useAjouterSousTache,
  useCocherSousTache,
  useCorrigerSousTache,
  useOrdonnerSousTaches,
  useRetirerSousTache,
  type PageDeCarte,
  type SousTache,
} from "../../api/projectCardTable";
import { useAlertText } from "../../lib/announce";
import { completingClasses, useTaskCheckOff } from "../../lib/taskCompletion";
import { ChoixPersonnes } from "../academy/Reglages";
import { champ, discret, echeanceLongue, etiquette, principal, refus, secondaire, useFocusApres } from "./cartes";

// Les sous-tâches d'une carte (v1 cards/show + subtasks) : cocher, ajouter avec
// échéance et personnes, corriger en place (titre, échéance, personnes avec
// recherche), réordonner au clavier (Monter / Descendre, l'ordre est écrit
// d'un coup) et retirer. Tout passe par les portes existantes : POST
// /recordings/:id/subtasks, PATCH /todos/:id, PATCH .../subtasks/reorder.

export type CtxSousTaches = {
  page: PageDeCarte;
  projetId: string;
  writable: boolean;
  hubId: number;
  annoncer: (t: string) => void;
};

// Les personnes du projet ; une personne déjà assignée mais sortie du projet
// reste proposée : enregistrer ne la retire pas en silence.
function proposables(page: PageDeCarte) {
  const offertes = page.personnes.flatMap((p) => (p.id ? [{ id: p.id, nom: p.name }] : []));
  const sorties = page.sous_taches
    .flatMap((s) => s.assignees)
    .filter((p) => p.id && !offertes.some((q) => q.id === p.id))
    .map((p) => ({ id: p.id!, nom: p.name }));
  return [...offertes, ...sorties.filter((p, i) => sorties.findIndex((q) => q.id === p.id) === i)];
}

const idsDe = (s: SousTache) => s.assignees.flatMap((p) => (p.id ? [p.id] : []));

export function SousTaches({ ctx }: { ctx: CtxSousTaches }) {
  const { sous_taches: sous, carte } = ctx.page;
  const ajouter = useAjouterSousTache(ctx.projetId);
  const cocher = useCocherSousTache(ctx.projetId);
  const retirer = useRetirerSousTache(ctx.projetId);
  const ordonner = useOrdonnerSousTaches(ctx.projetId);
  const [titre, setTitre] = useState("");
  const [echeance, setEcheance] = useState("");
  const [choisis, setChoisis] = useState<number[]>([]);
  const [choixOuvert, setChoixOuvert] = useState(false);
  const [enEdition, setEnEdition] = useState<number | null>(null);
  const [erreur, setErreur, cle] = useAlertText();
  const champRef = useRef<HTMLInputElement>(null);
  const apres = useFocusApres();
  const id = useId();
  const faites = sous.filter((s) => s.completed).length;
  const offertes = proposables(ctx.page);

  const deplacer = (i: number, delta: -1 | 1) => {
    const j = i + delta;
    const s = sous[i]!;
    if (j < 0 || j >= sous.length || ordonner.isPending) return;
    setErreur(null);
    const ids = sous.map((x) => x.id);
    [ids[i], ids[j]] = [ids[j]!, ids[i]!];
    ordonner.mutate(
      { hubId: ctx.hubId, carteId: carte.id, ids },
      {
        onSuccess: () => {
          ctx.annoncer(`Sous-tâche « ${s.title} » déplacée : position ${j + 1} sur ${sous.length}.`);
          apres(() => document.getElementById(`${id}-${delta < 0 ? "monter" : "descendre"}-${s.id}`));
        },
        onError: (e) => {
          setErreur(refus(e, "La sous-tâche n'a pas pu être déplacée."));
          apres(() => document.getElementById(`${id}-${delta < 0 ? "monter" : "descendre"}-${s.id}`));
        },
      },
    );
  };

  return (
    <section aria-labelledby={`${id}-t`} className="mt-6">
      <h2 id={`${id}-t`} className="m-0 text-base font-bold text-encre">
        Sous-tâches{" "}
        {sous.length > 0 && (
          <span className="text-sm font-normal text-encre-douce">
            ({faites}/{sous.length})
          </span>
        )}
      </h2>
      {sous.length === 0 && <p className="m-0 mt-2 text-sm text-encre-douce">Aucune sous-tâche.</p>}
      <ul className="m-0 mt-2 flex list-none flex-col p-0">
        {sous.map((s, i) => (
          <li key={s.id} className="flex flex-wrap items-center gap-x-2">
            {enEdition === s.id ? (
              <EditionDeSousTache
                s={s}
                ctx={ctx}
                offertes={offertes}
                onFermer={() => {
                  setEnEdition(null);
                  apres(() => document.getElementById(`${id}-modifier-${s.id}`));
                }}
              />
            ) : (
              <LigneSousTache
                s={s}
                i={i}
                total={sous.length}
                ctx={ctx}
                id={id}
                cocherPending={cocher.isPending}
                ordonnerPending={ordonner.isPending}
                onCocher={(completed, onDone, onError) => {
                  if (cocher.isPending) return;
                  cocher.mutate(
                    { hubId: ctx.hubId, id: s.id, completed },
                    {
                      onSuccess: () => {
                        onDone();
                        ctx.annoncer(completed ? `Sous-tâche « ${s.title} » faite.` : `Sous-tâche « ${s.title} » rouverte.`);
                      },
                      onError: (e) => {
                        setErreur(refus(e, "La sous-tâche n'a pas pu être cochée."));
                        onError();
                      },
                    },
                  );
                }}
                onModifier={() => (setErreur(null), setEnEdition(s.id))}
                onMonter={() => deplacer(i, -1)}
                onDescendre={() => deplacer(i, 1)}
                onRetirer={() =>
                  retirer.mutate(
                    { hubId: ctx.hubId, carteId: carte.id, id: s.id },
                    {
                      onSuccess: () => {
                        ctx.annoncer(`Sous-tâche « ${s.title} » retirée.`);
                        apres(() => champRef.current);
                      },
                      onError: (e) => setErreur(refus(e, "La sous-tâche n'a pas pu être retirée.")),
                    },
                  )
                }
              />
            )}
          </li>
        ))}
      </ul>
      {ctx.writable && (
        <form
          noValidate
          onSubmit={(e) => {
            e.preventDefault();
            if (ajouter.isPending) return;
            if (!titre.trim()) {
              setErreur("Donne un titre à la sous-tâche.");
              champRef.current?.focus();
              return;
            }
            setErreur(null);
            const ajoute = titre.trim();
            ajouter.mutate(
              { hubId: ctx.hubId, carteId: carte.id, title: ajoute, due_on: echeance, assignee_ids: choisis },
              {
                onSuccess: () => {
                  ctx.annoncer(`Sous-tâche « ${ajoute} » ajoutée.`);
                  setTitre("");
                  setEcheance("");
                  setChoisis([]);
                  setChoixOuvert(false);
                  champRef.current?.focus();
                },
                onError: (er) => setErreur(refus(er, "La sous-tâche n'a pas pu être ajoutée.")),
              },
            );
          }}
          className="mt-2 flex flex-col gap-2"
        >
          <div className="flex flex-wrap items-end gap-2">
            <div className="flex min-w-48 flex-1 flex-col gap-1">
              <label htmlFor={`${id}-nouvelle`} className={etiquette}>
                Ajouter une sous-tâche
              </label>
              <input
                id={`${id}-nouvelle`}
                ref={champRef}
                value={titre}
                onChange={(e) => setTitre(e.target.value)}
                aria-invalid={erreur ? true : undefined}
                aria-describedby={erreur ? `${id}-erreur` : undefined}
                className={champ}
              />
            </div>
            <label className="flex flex-col gap-1">
              <span className={etiquette}>Échéance de la nouvelle sous-tâche</span>
              <input type="date" value={echeance} onChange={(e) => setEcheance(e.target.value)} className={`${champ} w-auto`} />
            </label>
            <button type="submit" aria-disabled={ajouter.isPending || undefined} className={secondaire}>
              Ajouter
            </button>
          </div>
          <div className="flex flex-wrap items-center gap-2">
            <button type="button" aria-expanded={choixOuvert} onClick={() => setChoixOuvert((o) => !o)} className={discret}>
              {choisis.length > 0 ? `Personnes de la nouvelle sous-tâche (${choisis.length})` : "Assigner la nouvelle sous-tâche"}
            </button>
          </div>
          {choixOuvert && (
            <ChoixPersonnes
              titre="Personnes de la nouvelle sous-tâche"
              aideTexte="Facultatif. Les personnes du projet : chacune retrouve la sous-tâche dans « Mes tâches »."
              proposables={offertes}
              choisis={choisis}
              onChange={setChoisis}
            />
          )}
        </form>
      )}
      {erreur && (
        <p id={`${id}-erreur`} key={cle} role="alert" className="m-0 mt-2 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
    </section>
  );
}

function LigneSousTache({
  s,
  i,
  total,
  ctx,
  id,
  cocherPending,
  ordonnerPending,
  onCocher,
  onModifier,
  onMonter,
  onDescendre,
  onRetirer,
}: {
  s: SousTache;
  i: number;
  total: number;
  ctx: CtxSousTaches;
  id: string;
  cocherPending: boolean;
  ordonnerPending: boolean;
  onCocher: (completed: boolean, onDone: () => void, onError: () => void) => void;
  onModifier: () => void;
  onMonter: () => void;
  onDescendre: () => void;
  onRetirer: () => void;
}) {
  const { completing, begin, cancel } = useTaskCheckOff();
  const flourish = completingClasses(completing, false);
  const done = s.completed || completing;
  const tick = () => {
    if (cocherPending || completing) return;
    if (s.completed) {
      onCocher(false, cancel, cancel);
      return;
    }
    begin(() => onCocher(true, cancel, cancel));
  };
  return (
    <>
      {ctx.writable ? (
        <label className={`inline-flex min-h-11 items-center gap-2 text-[15px] ${done ? "text-texte-discret line-through" : "text-encre"} ${flourish.row}`}>
          <input type="checkbox" checked={done} disabled={cocherPending || completing} onChange={tick} className={`h-5 w-5 ${flourish.box}`} />
          <span className={flourish.title}>{s.title}</span>
        </label>
      ) : (
        <span className={`inline-flex min-h-11 items-center text-[15px] ${s.completed ? "text-texte-discret line-through" : "text-encre"}`}>
          <span aria-hidden="true">{s.completed ? "☑ " : "☐ "}</span>
          {s.title}
          <span className="sr-only">{s.completed ? " (faite)" : " (à faire)"}</span>
        </span>
      )}
      {s.due_on && <span className="text-sm text-encre-douce">{echeanceLongue(s.due_on)}</span>}
      {s.assignees.length > 0 && <span className="text-sm text-encre-douce">{s.assignees.map((p) => p.name).join(", ")}</span>}
      {ctx.writable && (
        <>
          <button type="button" id={`${id}-modifier-${s.id}`} onClick={onModifier} className={discret}>
            Modifier <span className="sr-only">la sous-tâche {s.title}</span>
          </button>
          <button type="button" id={`${id}-monter-${s.id}`} aria-disabled={i === 0 || ordonnerPending || undefined} onClick={onMonter} className={discret}>
            Monter <span className="sr-only">la sous-tâche {s.title}</span>
          </button>
          <button
            type="button"
            id={`${id}-descendre-${s.id}`}
            aria-disabled={i === total - 1 || ordonnerPending || undefined}
            onClick={onDescendre}
            className={discret}
          >
            Descendre <span className="sr-only">la sous-tâche {s.title}</span>
          </button>
          <button type="button" onClick={onRetirer} className={discret}>
            Retirer <span className="sr-only">la sous-tâche {s.title}</span>
          </button>
        </>
      )}
    </>
  );
}

// Corriger une sous-tâche sans quitter la carte : titre, échéance, personnes.
function EditionDeSousTache({
  s,
  ctx,
  offertes,
  onFermer,
}: {
  s: SousTache;
  ctx: CtxSousTaches;
  offertes: { id: number; nom: string }[];
  onFermer: () => void;
}) {
  const corriger = useCorrigerSousTache(ctx.projetId);
  const [titre, setTitre] = useState(s.title);
  const [echeance, setEcheance] = useState(s.due_on ?? "");
  const [choisis, setChoisis] = useState<number[]>(idsDe(s));
  const [erreur, setErreur, cle] = useAlertText();
  const champRef = useRef<HTMLInputElement>(null);
  const id = useId();
  useEffect(() => champRef.current?.focus(), []);

  return (
    <form
      noValidate
      aria-label={`Modifier la sous-tâche « ${s.title} »`}
      onKeyDown={(e) => e.key === "Escape" && (e.preventDefault(), onFermer())}
      onSubmit={(e) => {
        e.preventDefault();
        if (corriger.isPending) return;
        if (!titre.trim()) {
          setErreur("Le titre ne peut pas être vide.");
          champRef.current?.focus();
          return;
        }
        setErreur(null);
        corriger.mutate(
          { hubId: ctx.hubId, id: s.id, title: titre.trim(), due_on: echeance, assignee_ids: choisis },
          {
            onSuccess: () => {
              ctx.annoncer(`Sous-tâche « ${titre.trim()} » enregistrée.`);
              onFermer();
            },
            onError: (er) => {
              setErreur(refus(er, "La sous-tâche n'a pas pu être enregistrée."));
              champRef.current?.focus();
            },
          },
        );
      }}
      className="my-2 flex w-full flex-col gap-2 rounded-xl border border-encre/10 bg-fond-vide/50 p-3"
    >
      <div className="flex flex-wrap items-end gap-2">
        <div className="flex min-w-48 flex-1 flex-col gap-1">
          <label htmlFor={`${id}-titre`} className={etiquette}>
            Titre de la sous-tâche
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
        </div>
        <label className="flex flex-col gap-1">
          <span className={etiquette}>Échéance de la sous-tâche</span>
          <input type="date" value={echeance} onChange={(e) => setEcheance(e.target.value)} className={`${champ} w-auto`} />
        </label>
      </div>
      <ChoixPersonnes
        titre="Personnes de la sous-tâche"
        aideTexte="Les personnes du projet. Chacune retrouve la sous-tâche dans « Mes tâches »."
        proposables={offertes}
        choisis={choisis}
        onChange={setChoisis}
      />
      {erreur && (
        <p id={`${id}-erreur`} key={cle} role="alert" className="m-0 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={corriger.isPending || undefined} className={principal}>
          {corriger.isPending ? "Enregistrement…" : "Enregistrer la sous-tâche"}
        </button>
        <button type="button" onClick={onFermer} className={secondaire}>
          Annuler
        </button>
      </div>
    </form>
  );
}
