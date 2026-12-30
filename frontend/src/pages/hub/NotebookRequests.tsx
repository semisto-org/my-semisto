import { useEffect, useRef, useState, type FormEvent } from "react";
import { useNotebookRequestAction, useNotebookRequestsSettings, type NotebookRequest, type NotebookRequestsSettings } from "../../api/hubSettingsScreens";
import { SearchableList } from "../../ui/SearchableList";
import { buttonClass, SettingsFrame, cardClass, subtleLink as subtleLinkClass, reason, useHubAdmin, useFocusAfter, useRefusal } from "./SettingsLayout";

// The topics members ask a carnet about, after v1 `/hub_settings/carnet_requests`:
// open requests most voted first (fulfilled by an online carnet, closed, or
// deleted with their votes), then the resolved ones, which can be reopened.
// Every gesture is the API's (`CarnetRequest#fulfill!`, `close!`, `reopen!`).

export function NotebookRequests() {
  const admin = useHubAdmin();
  const query = useNotebookRequestsSettings(admin === true);
  const [announcement, setAnnouncement] = useState("");
  return (
    <SettingsFrame titre="Sujets demandés" screen="notebook_requests" admin={admin} query={query}>
      {(d) => (
        <>
          <p role="status" className="m-0 font-bold text-encre empty:sr-only">
            {announcement}
          </p>
          <OpenRequests settings={d} announce={setAnnouncement} />
          <ResolvedRequests settings={d} announce={setAnnouncement} />
        </>
      )}
    </SettingsFrame>
  );
}

function OpenRequests({ settings, announce }: { settings: NotebookRequestsSettings; announce: (t: string) => void }) {
  // A request that is resolved or deleted leaves the list: the list, which
  // stays, moves the focus after the render that removed it.
  const focusAfter = useFocusAfter();
  return (
    <section aria-labelledby="requests-open" className="flex flex-col gap-3">
      <h2 id="requests-open" tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
        Demandes ouvertes <span className="font-normal text-texte-discret">({settings.open.length})</span>
      </h2>
      {settings.open.length === 0 ? (
        <p className={`${cardClass} m-0 px-4 py-3 text-sm text-texte-discret`}>Aucune demande ouverte.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-3 p-0">
          {settings.open.map((r, i) => {
            const next = settings.open[i + 1] ?? settings.open[i - 1];
            return (
              <OpenRequest
                key={r.id}
                request={r}
                carnets={settings.published_carnets}
                announce={announce}
                leave={() => focusAfter(() => (next && document.getElementById(`request-${next.id}-title`)) ?? document.getElementById("requests-open"))}
              />
            );
          })}
        </ul>
      )}
    </section>
  );
}

function OpenRequest({
  request,
  carnets: notebooks,
  announce,
  leave,
}: {
  request: NotebookRequest;
  carnets: { id: number; title: string }[];
  announce: (t: string) => void;
  leave: () => void;
}) {
  const act = useNotebookRequestAction();
  const [notebookId, setNotebookId] = useState("");
  const [confirming, setConfirming] = useState(false);
  const prefix = `request-${request.id}`;
  const refusal = useRefusal(`${prefix}-error`);
  const focusAfter = useFocusAfter();
  const question = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (confirming) question.current?.focus();
  }, [confirming]);

  const run = (action: "fulfill" | "close" | "delete", said: string, notebook_id?: number) => {
    if (act.isPending) return;
    refusal.set(null);
    announce("");
    act.mutateAsync({ id: request.id, action, carnet_id: notebook_id }).then(
      () => {
        announce(said);
        leave();
      },
      (x) => {
        setConfirming(false);
        refusal.set(`Rien n'a changé : ${reason(x, "réessaie.")}`, action === "fulfill" ? `${prefix}-carnet` : null);
      },
    );
  };

  const fulfill = (e: FormEvent) => {
    e.preventDefault();
    if (!notebookId) return refusal.set("Choisis le carnet qui répond à la demande.", `${prefix}-carnet`);
    run("fulfill", "Demande marquée réalisée.", Number(notebookId));
  };

  const options = [{ valeur: "", libelle: "Réalisée par…" }, ...notebooks.map((c) => ({ valeur: String(c.id), libelle: c.title }))];

  return (
    <li aria-labelledby={`${prefix}-title`} className={`${cardClass} flex flex-col gap-2 px-4 py-3`}>
      <div className="flex items-start gap-3">
        <span className="flex w-14 flex-none flex-col items-center rounded-xl bg-tuile-lavande py-1 text-encre">
          <span aria-hidden="true" className="text-lg font-bold leading-tight">
            {request.votes}
          </span>
          <span aria-hidden="true" className="text-xs">
            {request.votes_label.replace(/^\d+\s/, "")}
          </span>
          <span className="sr-only">{request.votes_label}</span>
        </span>
        <div className="flex min-w-0 flex-1 flex-col gap-1">
          <h3 id={`${prefix}-title`} tabIndex={-1} className="m-0 break-words text-base font-bold text-encre focus:outline-none">
            {request.title}
          </h3>
          <p className="m-0 text-sm text-texte-discret">{request.asked_label}</p>
          {request.description_text && <p className="m-0 line-clamp-3 text-sm text-encre-douce">{request.description_text}</p>}
        </div>
      </div>
      {confirming ? (
        <div className="flex flex-wrap items-center gap-3 rounded-xl bg-fond-vide p-3">
          <p ref={question} tabIndex={-1} className="m-0 basis-full text-sm font-bold text-encre focus:outline-none">
            Supprimer la demande « {request.title} » et ses votes ?
          </p>
          <button
            type="button"
            onClick={() => run("delete", "Demande supprimée.")}
            aria-disabled={act.isPending || undefined}
            className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}
          >
            {act.isPending ? "Suppression…" : "Supprimer la demande"}
          </button>
          <button
            type="button"
            onClick={() => {
              setConfirming(false);
              focusAfter(`${prefix}-delete`);
            }}
            className={subtleLinkClass}
          >
            Annuler
          </button>
        </div>
      ) : (
        <div className="flex flex-wrap items-center gap-2">
          {notebooks.length > 0 && (
            <form onSubmit={fulfill} noValidate aria-label={`Marquer réalisée ${request.title}`} className="flex flex-wrap items-center gap-2">
              <div className="w-64 max-w-full">
                <SearchableList
                  etiquette={`Le carnet qui répond à « ${request.title} »`}
                  options={options}
                  valeur={notebookId}
                  onChoose={setNotebookId}
                  inputId={`${prefix}-carnet`}
                  invalid={refusal.faulty(`${prefix}-carnet`)}
                  describedBy={refusal.faulty(`${prefix}-carnet`) ? `${prefix}-error` : undefined}
                />
              </div>
              <button type="submit" aria-disabled={act.isPending || undefined} className={`${buttonClass} px-3 text-prune hover:bg-survol-liste aria-disabled:opacity-60`}>
                Marquer réalisée
              </button>
            </form>
          )}
          <button
            type="button"
            onClick={() => run("close", "Demande close.")}
            aria-disabled={act.isPending || undefined}
            aria-label={`Clore ${request.title}`}
            className={`${buttonClass} px-3 text-encre-douce hover:bg-survol-liste aria-disabled:opacity-60`}
          >
            Clore
          </button>
          <button
            id={`${prefix}-delete`}
            type="button"
            onClick={() => {
              refusal.set(null);
              setConfirming(true);
            }}
            aria-label={`Supprimer ${request.title}`}
            className={`${buttonClass} px-3 text-encre-douce hover:bg-survol-liste`}
          >
            Supprimer
          </button>
        </div>
      )}
      {refusal.message}
    </li>
  );
}

function ResolvedRequests({ settings, announce }: { settings: NotebookRequestsSettings; announce: (t: string) => void }) {
  const act = useNotebookRequestAction();
  const focusAfter = useFocusAfter();
  const refusal = useRefusal("requests-resolved-error");
  if (settings.resolved.length === 0) return null;

  const reopen = (id: number) => {
    if (act.isPending) return;
    refusal.set(null);
    announce("");
    act.mutateAsync({ id, action: "reopen" }).then(
      () => {
        announce("Demande rouverte.");
        focusAfter(`request-${id}-title`);
      },
      (x) => refusal.set(`Pas rouverte : ${reason(x, "réessaie.")}`),
    );
  };

  return (
    <section aria-labelledby="requests-resolved" className="flex flex-col gap-3">
      <h2 id="requests-resolved" className="m-0 text-lg font-bold text-encre">
        Résolues
      </h2>
      <ul className={`${cardClass} m-0 flex list-none flex-col divide-y divide-encre/7 p-0`}>
        {settings.resolved.map((r) => (
          <li key={r.id} className="flex flex-wrap items-center gap-x-3 gap-y-1 px-4 py-2 text-sm text-encre-douce">
            <span className="min-w-0 flex-1 break-words">
              <span className="font-bold text-encre">{r.title}</span> · {r.state_label}
            </span>
            <button
              type="button"
              onClick={() => reopen(r.id)}
              aria-disabled={act.isPending || undefined}
              aria-label={`Rouvrir ${r.title}`}
              className={`${buttonClass} px-3 text-prune hover:bg-survol-liste aria-disabled:opacity-60`}
            >
              Rouvrir
            </button>
          </li>
        ))}
      </ul>
      {refusal.message}
    </section>
  );
}
