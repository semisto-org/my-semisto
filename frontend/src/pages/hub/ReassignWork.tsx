import { useId, useRef, useState, type FormEvent } from "react";
import { useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useApplyReassignment, useReassignment, type ReassignAction, type Reassignment } from "../../api/hubSettings";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { bouton, CadreReglages, carte, etiquette, useAdminDuHub, useFocusApres, useRefus } from "./CadreReglages";
import { Announcement, useAnnouncement } from "./SimpleSettings";

// « Réassigner le travail de quelqu'un », après l'écran v1
// (`hub_settings/reassignments/new`), en deux temps : de qui (et éventuellement
// dans un seul projet), puis combien, avant de choisir quoi en faire :
// transférer, libérer ou ajouter quelqu'un à côté. Le décompte se dit avant
// d'agir, et le geste se confirme dans la page : il ne s'annule pas.
// Admins du hub. `?person_id=` et `?project_id=` (la page v1, qui redirige ici) préchoisissent la personne et le
// projet : un id qui n'est pas un entier positif tombe, et l'API refuse (404) celui qui n'est pas du hub.

const idDeLAdresse = (v: string | null) => (v && /^\d+$/.test(v) && Number(v) > 0 ? Number(v) : null);

export function ReassignWork() {
  const admin = useAdminDuHub();
  const [adresse] = useSearchParams();
  const [personId, setPersonId] = useState<number | null>(() => idDeLAdresse(adresse.get("person_id")));
  const [projectId, setProjectId] = useState<number | null>(() => idDeLAdresse(adresse.get("project_id")));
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
        <ListeCherchable
          etiquette="Le travail de qui ?"
          etiquetteVisible={etiquette}
          inputId="reassign-person"
          options={[{ valeur: "", libelle: "Choisir une personne…" }, ...d.people.map((p) => ({ valeur: String(p.id), libelle: p.name }))]}
          valeur={personId ? String(personId) : ""}
          onChoisir={(v) => setPersonId(v ? Number(v) : null)}
        />
        <ListeCherchable
          etiquette="Seulement dans un projet"
          etiquetteVisible={etiquette}
          inputId="reassign-project"
          options={[{ valeur: "", libelle: "Tous ses projets" }, ...d.projects.map((p) => ({ valeur: String(p.id), libelle: p.pole ? `${p.name} (${p.pole})` : p.name }))]}
          valeur={projectId ? String(projectId) : ""}
          onChoisir={(v) => setProjectId(v ? Number(v) : null)}
        />
      </div>
    </section>
  );
}

function Step2({ d, personId, projectId, loading }: { d: Reassignment; personId: number; projectId: number | null; loading: boolean }) {
  const apply = useApplyReassignment();
  const [action, setAction] = useState<ReassignAction>("reassign");
  const [targetId, setTargetId] = useState<number | null>(null);
  const [confirming, setConfirming] = useState(false);
  // Once the gesture is said, the count stays quiet: one status at a time.
  const [done, setDone] = useState(false);
  const [message, announce, alertRef] = useAnnouncement();
  const refusal = useRefus("reassign-target-error");
  const focusAfter = useFocusApres();
  const applyButton = useRef<HTMLButtonElement>(null);
  const hintBase = useId();
  const counts = d.counts;
  const needsTarget = action !== "unassign";

  const submit = (e: FormEvent) => {
    e.preventDefault();
    // While the count reloads, nothing is confirmed against a stale number.
    if (apply.isPending || loading) return;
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
          setDone(true);
          announce(r.hub_reassignment.message);
          focusAfter("reassign-step2");
        },
        onError: (x) => {
          setConfirming(false);
          const detail = x instanceof ApiError ? (x.details.error as { message?: string } | undefined)?.message : undefined;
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
        {loading || done ? "" : counts?.text}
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
              <ListeCherchable
                etiquette="Vers qui ?"
                etiquetteVisible={etiquette}
                inputId="reassign-target"
                options={[{ valeur: "", libelle: "Choisir une personne…" }, ...d.people.filter((p) => p.id !== personId).map((p) => ({ valeur: String(p.id), libelle: p.name }))]}
                valeur={targetId ? String(targetId) : ""}
                onChoisir={(v) => setTargetId(v ? Number(v) : null)}
                invalid={refusal.fautif("reassign-target")}
                describedBy={refusal.fautif("reassign-target") ? "reassign-target-error" : undefined}
              />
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
              texte={question(action, counts.total, nameOf(d, personId), nameOf(d, targetId), d.projects.find((p) => p.id === projectId)?.name)}
              nommeeParLaQuestion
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

const nameOf = (d: Reassignment, id: number | null) => d.people.find((p) => p.id === id)?.name ?? "";

// « de Léa », « d'Alice ».
const de = (name: string) => (/^[aeiouyàâäéèêëîïôöûü]/i.test(name) ? `d'${name}` : `de ${name}`);

// The confirmation names the gesture, the people and how much it touches.
export function question(action: ReassignAction, total: number, person: string, target: string, project?: string) {
  const what = total === 1 ? "l'élément" : `les ${total} éléments`;
  const where = project ? ` dans ${project}` : "";
  const ask =
    action === "unassign"
      ? `Libérer ${what} ${de(person)}${where} ?`
      : action === "add"
        ? `Ajouter ${target} à côté ${de(person)} sur ${what}${where} ?`
        : `Transférer ${what} ${de(person)} à ${target}${where} ?`;
  return `${ask} Ça ne s'annule pas.`;
}
