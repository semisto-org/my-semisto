import { useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useWorkflowType, type ActionWorkflow, type DejaEnPlace, type EtapeType, type PhaseWorkflow } from "../../api/academyTypes";
import { useMe } from "../../api/me";
import { ACCENT, AccesReserve, Ariane, bouton, carte, ErreurChargement, focus, Introuvable } from "./Entete";

// Le workflow d'un type d'activité, en lecture, d'après la toile de l'écran v1
// `/academio/types/:id/workflow` : les six phases dans l'ordre de vie d'une
// session, leurs étapes (moment, et ce que chacune crée : tâches, emails,
// événements) et les emails automatiques déjà en place. Régler une étape,
// partir du workflow conseillé ou en copier un restent des gestes de l'écran v1.

const PUCES: Record<ActionWorkflow["genre"], string> = {
  task: "bg-loam-100 text-loam-800",
  email: "bg-brand-50 text-brand-800",
  event: "bg-humus-50 text-humus-700",
};

export function TypeWorkflow() {
  const { id: brut } = useParams();
  const id = Number(brut);
  const me = useMe();
  const lentille = me.data ? me.data.grants.includes("academio") : null;
  const workflow = useWorkflowType(id, lentille === true && Number.isInteger(id));

  const refuse = lentille === false || (workflow.error instanceof ApiError && workflow.error.status === 403);
  const absent = !Number.isInteger(id) || (workflow.error instanceof ApiError && workflow.error.status === 404);
  const w = workflow.data;
  const total = w ? w.phases.reduce((n, p) => n + p.etapes.length, 0) : 0;

  return (
    <div className="flex max-w-[1280px] flex-col gap-6">
      <Ariane
        miettes={[
          { libelle: "Academy", vers: "/academy" },
          { libelle: "Types d'activité", vers: "/academy/types" },
          ...(w ? [{ libelle: w.type.nom, vers: `/academy/types/${w.type.id}` }] : []),
          { libelle: "Workflow" },
        ]}
      />
      {refuse ? (
        <AccesReserve />
      ) : absent ? (
        <Introuvable retour="/academy/types" />
      ) : workflow.isPending ? (
        <p role="status" className="m-0 text-loam-600">
          Chargement du workflow…
        </p>
      ) : workflow.isError || !w ? (
        <ErreurChargement quoi="le workflow" reessayer={() => void workflow.refetch()} />
      ) : (
        <>
          <header className="flex flex-wrap items-end justify-between gap-4">
            <div className="flex min-w-0 flex-col gap-1">
              <p className="m-0 flex items-center gap-2 text-xs font-bold uppercase tracking-[0.13em] text-loam-600">
                <span aria-hidden="true" className="inline-block h-2.5 w-2.5 rounded-full" style={{ background: w.type.couleur }} />
                <span className="break-words">{w.type.nom}</span>
              </p>
              <h1 className="m-0 text-[clamp(1.9rem,5vw,2.6rem)] font-black leading-tight" style={{ color: ACCENT }}>
                Workflow
              </h1>
              <p className="m-0 text-loam-700">{total === 0 ? "Aucune étape" : `${total} étape${total > 1 ? "s" : ""}`}</p>
            </div>
            {total > 0 && (
              <a href={w.url_v1} className={`${bouton} bg-encre text-white`}>
                Modifier le workflow
              </a>
            )}
          </header>

          {total === 0 && (
            <section aria-labelledby="workflow-vide" className={`${carte} max-w-3xl p-4 sm:p-6`}>
              <h2 id="workflow-vide" className="m-0 text-lg font-black text-loam-900">
                Pas encore de workflow pour cette activité
              </h2>
              <p className="mb-3 mt-1 text-loam-700">
                Pars du déroulé conseillé : définir l'essentiel, publier, infos pratiques aux participant·es et à l'équipe, fin de journée, dépenses, clôture. Tu
                l'ajustes ensuite étape par étape.
              </p>
              <a href={w.url_v1} className={`${bouton} bg-brand-600 text-white`}>
                Créer le workflow
              </a>
            </section>
          )}

          <ol className="m-0 flex max-w-3xl list-none flex-col gap-4 p-0" aria-label="Phases du workflow">
            {w.phases.map((p, i) => (
              <Phase key={p.cle} phase={p} numero={i + 1} />
            ))}
          </ol>
        </>
      )}
    </div>
  );
}

function Phase({ phase, numero }: { phase: PhaseWorkflow; numero: number }) {
  const n = phase.etapes.length;
  return (
    <li data-testid={`phase-${phase.cle}`} className={`${carte} p-4 sm:p-5`}>
      <section aria-labelledby={`phase-${phase.cle}-titre`}>
        <div className="flex flex-wrap items-start gap-3">
          <span aria-hidden="true" className="grid h-7 w-7 flex-none place-items-center rounded-full bg-encre text-sm font-bold text-white">
            {numero}
          </span>
          <div className="min-w-0 flex-1">
            <h2 id={`phase-${phase.cle}-titre`} className="m-0 text-lg font-black text-loam-900">
              {phase.libelle}
            </h2>
            <p className="m-0 text-sm text-loam-600">{phase.indice.charAt(0).toUpperCase() + phase.indice.slice(1)}</p>
          </div>
          <span className="text-sm text-loam-600">{n === 0 ? "aucune étape" : `${n} étape${n > 1 ? "s" : ""}`}</span>
        </div>

        {phase.cle === "publish" && (
          <div className="mt-3 rounded-xl border border-success-100 bg-success-50 px-3.5 py-3 text-sm text-success-700">
            <p className="m-0 font-bold">Prête à publier</p>
            <p className="m-0">Une session ne se publie que si ses animateur·rices, ses lieux, les dates de ses séances et ses prix sont renseignés.</p>
          </div>
        )}

        {(n > 0 || phase.deja_en_place.length > 0) && (
          <ul className="m-0 mt-3 flex list-none flex-col gap-2 p-0">
            {phase.etapes.map((e) => (
              <Etape key={e.id} etape={e} />
            ))}
            {phase.deja_en_place.map((d) => (
              <Automatique key={d.cle} email={d} />
            ))}
          </ul>
        )}
      </section>
    </li>
  );
}

function Etape({ etape }: { etape: EtapeType }) {
  return (
    <li data-testid="etape" className="rounded-xl border border-loam-900/10 p-3">
      <div className="flex flex-wrap items-start gap-x-3 gap-y-1">
        <a href={etape.url_v1} className={`inline-flex min-h-11 min-w-0 flex-1 items-center break-words font-bold text-loam-900 underline-offset-2 hover:underline ${focus}`}>
          {etape.titre}
        </a>
        <span className="mt-2.5 flex-none rounded-full border border-loam-900/10 bg-loam-50 px-2 py-0.5 text-xs font-bold tabular-nums text-loam-800">{etape.moment}</span>
      </div>
      <p className="m-0 text-sm text-loam-600">{etape.moment_phrase.charAt(0).toUpperCase() + etape.moment_phrase.slice(1)}</p>
      {etape.actions.length > 0 && (
        <ul className="m-0 mt-2 flex list-none flex-wrap gap-1.5 p-0">
          {etape.actions.map((a) => (
            <li key={a.id} className={`inline-flex max-w-full items-center gap-1 break-words rounded-md px-1.5 py-0.5 text-xs ${PUCES[a.genre] ?? PUCES.task}`}>
              <span className="font-bold">{a.genre_libelle}</span>
              <span>· {a.titre}</span>
            </li>
          ))}
        </ul>
      )}
    </li>
  );
}

function Automatique({ email }: { email: DejaEnPlace }) {
  return (
    <li data-testid={`automatique-${email.cle}`} className={`rounded-xl border border-dashed border-loam-900/25 p-3 ${email.actif ? "" : "bg-loam-50"}`}>
      <p className="m-0 text-xs font-bold uppercase tracking-[0.08em] text-loam-600">Déjà en place</p>
      <div className="flex flex-wrap items-start gap-x-3 gap-y-1">
        <p className="m-0 min-w-0 flex-1 font-bold text-loam-900">{email.libelle}</p>
        <span className="flex-none rounded-full border border-loam-900/10 bg-loam-50 px-2 py-0.5 text-xs font-bold tabular-nums text-loam-800">{email.moment}</span>
      </div>
      <p className="m-0 mt-1 text-sm text-loam-700">{email.texte}</p>
      {email.remplace && email.actif && (
        <p className="m-0 mt-1 text-sm text-humus-700">Se tait dans les sessions dont le workflow est lancé : l'email d'infos pratiques ci-dessus le remplace.</p>
      )}
      <p className="m-0 mt-2 inline-flex items-center gap-1.5 text-sm font-bold">
        <span aria-hidden="true" className={`h-2 w-2 rounded-full ${email.actif ? "bg-success-500" : "bg-loam-300"}`} />
        <span className={email.actif ? "text-success-700" : "text-loam-700"}>{email.actif ? "Activé" : "Désactivé"}</span>
      </p>
    </li>
  );
}

