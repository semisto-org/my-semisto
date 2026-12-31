import { useRef, useState } from "react";
import { useNavigate } from "react-router";
import { useMutation, useQueryClient, type QueryKey } from "@tanstack/react-query";
import { api } from "../../api/client";
import { useAlertText } from "../../lib/announce";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { useFocusAfter, refusal } from "./cards";
import { secondaryButton as secondaryButtonClass, focus } from "./editing";
import type { Announce } from "./RecordingThread";

// Archiver (ou restaurer) et mettre à la corbeille un élément du projet : le
// menu ••• de la v1 (archiver, corbeille), à plat, pour les pages qui n'ont pas
// leur propre bloc (e-mail transféré, rétrospective). Visible seulement si
// l'écriture est permise ; le signet, le lien, l'historique, la mise en avant,
// déplacer et copier viennent de `ItemActions`.

type Props = {
  recordingId: number;
  hubId: number;
  writable: boolean;
  // « e-mail », « rétrospective » : le nom de l'élément dans les phrases.
  kind: string;
  feminine: boolean;
  // null : l'élément ne reste pas lisible une fois archivé (on le quitte).
  archive: boolean | null;
  // La page de l'élément et les listes à recharger après un geste.
  page: QueryKey;
  lists: readonly QueryKey[];
  // Où l'on va après la corbeille (et après l'archivage si `archive` est null).
  output: string;
  announce: Announce;
};

const cap = (t: string) => t.charAt(0).toUpperCase() + t.slice(1);

export function ArchiveAndTrash({ recordingId, hubId, writable, kind: kind, feminine, archive, page, lists: lists, output, announce }: Props) {
  const client = useQueryClient();
  const navigate = useNavigate();
  const [confirm, setConfirm] = useState(false);
  const [error, setError, key] = useAlertText();
  const trigger = useRef<HTMLButtonElement>(null);
  const after = useFocusAfter();
  const leave = archive === null;
  const archiveCurrent = archive === true;

  const reload = async (removePage: boolean) => {
    if (removePage) client.removeQueries({ queryKey: page });
    await Promise.all([...(removePage ? [] : [page]), ...lists].map((queryKey) => client.invalidateQueries({ queryKey })));
  };
  const archiveIt = useMutation({
    mutationFn: (wanted: boolean) => api(`/recordings/${recordingId}/${wanted ? "archive" : "restore"}`, { method: "POST", hubId }),
    onSuccess: (_r, wanted) => reload(wanted && leave),
  });
  const discard = useMutation({
    mutationFn: () => api(`/recordings/${recordingId}`, { method: "DELETE", hubId }),
    onSuccess: () => reload(true),
  });

  if (!writable) return null;
  const current = `${feminine ? "cette" : "cet"} ${kind}`;
  const agreement = (m: string) => (feminine ? `${m}e` : m);
  const busy = archiveIt.isPending || discard.isPending;

  const toggle = () => {
    if (busy) return;
    setError(null);
    const wanted = !archiveCurrent;
    archiveIt.mutate(wanted, {
      onSuccess: () => {
        const sentence = `${cap(kind)} ${wanted ? agreement("archivé") : agreement("restauré")}.`;
        if (wanted && leave) navigate(output, { state: { announcement: sentence } });
        else announce(sentence);
      },
      onError: (e) => setError(refusal(e, `${cap(current)} n'a pas pu être ${wanted ? agreement("archivé") : agreement("restauré")}.`)),
    });
  };

  return (
    <div className="flex flex-col gap-2">
      <ul aria-label={`Gestes sur ${current}`} className="m-0 flex list-none flex-wrap items-center gap-2 p-0">
        <li>
          <button type="button" aria-disabled={busy || undefined} onClick={toggle} className={secondaryButtonClass}>
            {archiveCurrent ? `Restaurer ${current}` : `Archiver ${current}`}
          </button>
        </li>
        <li>
          <button
            ref={trigger}
            type="button"
            aria-expanded={confirm}
            onClick={() => setConfirm(true)}
            className={`inline-flex min-h-11 items-center justify-center rounded-full bg-white px-4 text-[15px] font-bold text-alerte ring-2 ring-inset ring-alerte ${focus}`}
          >
            Mettre {current} à la corbeille
          </button>
        </li>
      </ul>
      {confirm && (
        <ConfirmationOnline
          text={`Mettre ${current} à la corbeille ?`}
          label={`Mettre ${current} à la corbeille`}
          namedByQuestion
          danger
          sending={discard.isPending}
          onConfirm={() =>
            discard.mutate(undefined, {
              onSuccess: () => navigate(output, { state: { announcement: `${cap(kind)} ${agreement("mis")} à la corbeille.` } }),
              onError: (e) => {
                setConfirm(false);
                setError(refusal(e, `${cap(current)} n'a pas pu être ${agreement("mis")} à la corbeille.`));
                after(() => trigger.current);
              },
            })
          }
          onCancel={() => {
            setConfirm(false);
            after(() => trigger.current);
          }}
        />
      )}
      {error && (
        <p key={key} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
    </div>
  );
}
