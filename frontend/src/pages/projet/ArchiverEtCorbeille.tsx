import { useRef, useState } from "react";
import { useNavigate } from "react-router";
import { useMutation, useQueryClient, type QueryKey } from "@tanstack/react-query";
import { api } from "../../api/client";
import { useAlertText } from "../../lib/announce";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { useFocusApres, refus } from "./cartes";
import { boutonSecondaire, focus } from "./ecriture";
import type { Annoncer } from "./FilDuRecording";

// Archiver (ou restaurer) et mettre à la corbeille un élément du projet : le
// menu ••• de la v1 (archiver, corbeille), à plat, pour les pages qui n'ont pas
// leur propre bloc (e-mail transféré, rétrospective). Visible seulement si
// l'écriture est permise ; le signet, le lien, l'historique, la mise en avant,
// déplacer et copier viennent de `GestesDeLElement`.

type Props = {
  recordingId: number;
  hubId: number;
  writable: boolean;
  // « e-mail », « rétrospective » : le nom de l'élément dans les phrases.
  genre: string;
  feminin: boolean;
  // null : l'élément ne reste pas lisible une fois archivé (on le quitte).
  archive: boolean | null;
  // La page de l'élément et les listes à recharger après un geste.
  page: QueryKey;
  listes: readonly QueryKey[];
  // Où l'on va après la corbeille (et après l'archivage si `archive` est null).
  sortie: string;
  annoncer: Annoncer;
};

const cap = (t: string) => t.charAt(0).toUpperCase() + t.slice(1);

export function ArchiverEtCorbeille({ recordingId, hubId, writable, genre, feminin, archive, page, listes, sortie, annoncer }: Props) {
  const client = useQueryClient();
  const navigate = useNavigate();
  const [confirmer, setConfirmer] = useState(false);
  const [erreur, setErreur, cle] = useAlertText();
  const declencheur = useRef<HTMLButtonElement>(null);
  const apres = useFocusApres();
  const quitter = archive === null;
  const archiveActuel = archive === true;

  const recharger = async (retirerLaPage: boolean) => {
    if (retirerLaPage) client.removeQueries({ queryKey: page });
    await Promise.all([...(retirerLaPage ? [] : [page]), ...listes].map((queryKey) => client.invalidateQueries({ queryKey })));
  };
  const archiver = useMutation({
    mutationFn: (voulu: boolean) => api(`/recordings/${recordingId}/${voulu ? "archive" : "restore"}`, { method: "POST", hubId }),
    onSuccess: (_r, voulu) => recharger(voulu && quitter),
  });
  const jeter = useMutation({
    mutationFn: () => api(`/recordings/${recordingId}`, { method: "DELETE", hubId }),
    onSuccess: () => recharger(true),
  });

  if (!writable) return null;
  const ce = `${feminin ? "cette" : "cet"} ${genre}`;
  const accord = (m: string) => (feminin ? `${m}e` : m);
  const occupe = archiver.isPending || jeter.isPending;

  const basculer = () => {
    if (occupe) return;
    setErreur(null);
    const voulu = !archiveActuel;
    archiver.mutate(voulu, {
      onSuccess: () => {
        const phrase = `${cap(genre)} ${voulu ? accord("archivé") : accord("restauré")}.`;
        if (voulu && quitter) navigate(sortie, { state: { annonce: phrase } });
        else annoncer(phrase);
      },
      onError: (e) => setErreur(refus(e, `${cap(ce)} n'a pas pu être ${voulu ? accord("archivé") : accord("restauré")}.`)),
    });
  };

  return (
    <div className="flex flex-col gap-2">
      <ul aria-label={`Gestes sur ${ce}`} className="m-0 flex list-none flex-wrap items-center gap-2 p-0">
        <li>
          <button type="button" aria-disabled={occupe || undefined} onClick={basculer} className={boutonSecondaire}>
            {archiveActuel ? `Restaurer ${ce}` : `Archiver ${ce}`}
          </button>
        </li>
        <li>
          <button
            ref={declencheur}
            type="button"
            aria-expanded={confirmer}
            onClick={() => setConfirmer(true)}
            className={`inline-flex min-h-11 items-center justify-center rounded-full bg-white px-4 text-[15px] font-bold text-red-800 ring-1 ring-inset ring-red-200 ${focus}`}
          >
            Mettre {ce} à la corbeille
          </button>
        </li>
      </ul>
      {confirmer && (
        <ConfirmationEnLigne
          texte={`Mettre ${ce} à la corbeille ?`}
          libelle={`Mettre ${ce} à la corbeille`}
          nommeeParLaQuestion
          danger
          envoi={jeter.isPending}
          onConfirmer={() =>
            jeter.mutate(undefined, {
              onSuccess: () => navigate(sortie, { state: { annonce: `${cap(genre)} ${accord("mis")} à la corbeille.` } }),
              onError: (e) => {
                setConfirmer(false);
                setErreur(refus(e, `${cap(ce)} n'a pas pu être ${accord("mis")} à la corbeille.`));
                apres(() => declencheur.current);
              },
            })
          }
          onAnnuler={() => {
            setConfirmer(false);
            apres(() => declencheur.current);
          }}
        />
      )}
      {erreur && (
        <p key={cle} role="alert" className="m-0 text-sm font-bold text-red-700">
          {erreur}
        </p>
      )}
    </div>
  );
}
