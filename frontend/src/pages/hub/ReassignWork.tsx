import { useId, useRef, useState, type FormEvent } from "react";
import { ApiError } from "../../api/client";
import { useApplyReassignment, useReassignment, type ReassignAction, type Reassignment } from "../../api/hubSettings";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { bouton, CadreReglages, carte, champ, etiquette, useAdminDuHub, useFocusApres, useRefus } from "./CadreReglages";
import { Announcement, useAnnouncement } from "./SimpleSettings";

// « Réassigner le travail de quelqu'un », après l'écran v1
// (`hub_settings/reassignments/new`), en deux temps : de qui (et éventuellement
// dans un seul projet), puis combien, avant de choisir quoi en faire :
// transférer, libérer ou ajouter quelqu'un à côté. Le décompte se dit avant
// d'agir, et le geste se confirme dans la page : il ne s'annule pas.
// Admins du hub.

export function ReassignWork() {
  const admin = useAdminDuHub();
  const [personId, setPersonId] = useState<number | null>(null);
  const [projectId, setProjectId] = useState<number | null>(null);
  const query = useReassignment(personId, projectId, admin === true);
  return (
    <CadreReglages titre="Réassigner le travail de quelqu'un" ecran="reaffecter" admin={admin} requete={query}>
      {(d) => (
        <>
          <p className="m-0 max-w-2xl text-loam-700">
            Transférer toutes les tâches et cartes d'une personne à quelqu'un d'autre, les libérer, ou ajouter une deuxième personne dessus. À utiliser quand
            quelqu'un quitte l'association, ou la rejoint.
          </p>
          <Step1 d={d} personId={personId} projectId={projectId} setPersonId={setPersonId} setProjectId={setProjectId} />
          {personId && d.person_id === personId && <Step2 key={`${personId}-${projectId ?? "all"}`} d={d} personId={personId} projectId={projectId} loading={query.isFetching} />}
        </>
      )}
    </CadreReglages>
  );
}

function Step1({
  d,
  personId,
  projectId,
  setPersonId,
  setProjectId,
}: {
  d: Reassignment;
  personId: number | null;
  projectId: number | null;
  setPersonId: (id: number | null) => void;
  setProjectId: (id: number | null) => void;
}) {
  return (
    <section aria-labelledby="reassign-step1" className={`${carte} flex flex-col gap-4 p-5`} data-testid="reassign-step1">
      <h2 id="reassign-step1" className="m-0 text-lg font-black text-loam-900">
        Étape 1 : de qui, et où
      </h2>
      <div className="grid gap-4 sm:grid-cols-2">
        <div className="flex min-w-0 flex-col gap-1">
          <label htmlFor="reassign-person" className={etiquette}>
            Le travail de qui ?
          </label>
          <select
            id="reassign-person"
            value={personId ?? ""}
            onChange={(e) => setPersonId(e.target.value ? Number(e.target.value) : null)}
            className={champ}
          >
            <option value="">Choisir une personne…</option>
            {d.people.map((p) => (
              <option key={p.id} value={p.id}>
                {p.name}
              </option>
            ))}
          </select>
        </div>
        <div className="flex min-w-0 flex-col gap-1">
          <label htmlFor="reassign-project" className={etiquette}>
            Seulement dans un projet
          </label>
          <select
            id="reassign-project"
            value={projectId ?? ""}
            onChange={(e) => setProjectId(e.target.value ? Number(e.target.value) : null)}
            className={champ}
          >
            <option value="">Tous ses projets</option>
            {d.projects.map((p) => (
              <option key={p.id} value={p.id}>
                {p.pole ? `${p.name} (${p.pole})` : p.name}
              </option>
            ))}
          </select>
        </div>
      </div>
    </section>
  );
}

function Step2({ d, personId, projectId, loading }: { d: Reassignment; personId: number; projectId: number | null; loading: boolean }) {
  const apply = useApplyReassignment();
  const [action, setAction] = useState<ReassignAction>("reassign");
  const [targetId, setTargetId] = useState<number | null>(null);
  const [confirming, setConfirming] = useState(false);
  const [message, announce, alertRef] = useAnnouncement();
  const refusal = useRefus("reassign-target-error");
  const focusAfter = useFocusApres();
  const applyButton = useRef<HTMLButtonElement>(null);
  const hintBase = useId();
  const counts = d.counts;
  const needsTarget = action !== "unassign";

  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (apply.isPending) return;
    if (needsTarget && !targetId) return refusal.poser("Choisis la personne qui reprend le travail.", "reassign-target");
    refusal.poser(null);
    setConfirming(true);
  };

  const run = () => {
    if (apply.isPending) return;
    apply.mutate(
      { person_id: personId, project_id: projectId, mass_action: action, target_id: needsTarget ? targetId : null },
      {
        onSuccess: (r) => {
          setConfirming(false);
          announce(r.hub_reassignment.message);
          focusAfter("reassign-step2");
        },
        onError: (x) => {
          setConfirming(false);
          const detail = x instanceof ApiError ? (x.details.error as { message?: string } | undefined)?.message : undefined;
          if (x instanceof ApiError && x.code === "screen_only") return announce("Ce changement se fait depuis l'écran de My Semisto.", true);
          announce(detail ?? "Le changement n'a pas pu être appliqué. Réessaie.", true);
        },
      },
    );
  };

  return (
    <section aria-labelledby="reassign-step2" className={`${carte} flex flex-col gap-4 p-5`} data-testid="reassign-step2">
      <h2 id="reassign-step2" tabIndex={-1} className="m-0 text-lg font-black text-loam-900 focus:outline-none">
        Étape 2 : ce qu'on en fait
      </h2>
      {/* The count, said before acting. */}
      <p role="status" className="m-0 text-loam-700" data-testid="reassign-counts">
        {loading ? "" : counts?.text}
      </p>
      <Announcement message={message} alertRef={alertRef} />
      {counts && counts.total === 0 ? (
        <p className="m-0 text-loam-600" data-testid="reassign-nothing">
          Rien à réassigner ici.
        </p>
      ) : (
        <form noValidate onSubmit={submit} className="flex flex-col gap-4">
          <fieldset className="m-0 flex min-w-0 flex-col gap-1 border-0 p-0">
            <legend className={etiquette}>Que faire de ce travail ?</legend>
            {d.actions.map((a) => (
              <label key={a.key} className="flex min-h-11 items-start gap-3 py-1 text-[15px] text-loam-800">
                <input
                  type="radio"
                  name="mass_action"
                  value={a.key}
                  checked={action === a.key}
                  onChange={() => setAction(a.key)}
                  aria-labelledby={`${hintBase}-${a.key}-label`}
                  aria-describedby={`${hintBase}-${a.key}`}
                  className="mt-1 h-5 w-5 flex-none accent-brand-600"
                />
                <span>
                  <span id={`${hintBase}-${a.key}-label`} className="font-bold">
                    {a.label}
                  </span>
                  <span id={`${hintBase}-${a.key}`} className="block text-sm text-loam-600">
                    {a.hint}
                  </span>
                </span>
              </label>
            ))}
          </fieldset>
          {needsTarget && (
            <div className="flex max-w-md flex-col gap-1">
              <label htmlFor="reassign-target" className={etiquette}>
                Vers qui ?
              </label>
              <select
                id="reassign-target"
                value={targetId ?? ""}
                onChange={(e) => setTargetId(e.target.value ? Number(e.target.value) : null)}
                className={champ}
                {...refusal.marque("reassign-target")}
              >
                <option value="">Choisir une personne…</option>
                {d.people
                  .filter((p) => p.id !== personId)
                  .map((p) => (
                    <option key={p.id} value={p.id}>
                      {p.name}
                    </option>
                  ))}
              </select>
              {refusal.message}
            </div>
          )}
          <p className="m-0">
            <button
              ref={applyButton}
              type="submit"
              aria-expanded={confirming}
              aria-disabled={apply.isPending || loading || undefined}
              className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}
            >
              Appliquer
            </button>
          </p>
          {confirming && counts && (
            <ConfirmationEnLigne
              texte={`Cette action touche ${counts.total} élément(s) et ne s'annule pas. Continuer ?`}
              libelle="Appliquer"
              envoi={apply.isPending}
              onConfirmer={run}
              onAnnuler={() => {
                setConfirming(false);
                focusAfter(() => applyButton.current);
              }}
              testId="reassign-confirm"
            />
          )}
        </form>
      )}
    </section>
  );
}
