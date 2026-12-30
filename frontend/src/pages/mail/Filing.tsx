import { useId, useState, type FormEvent } from "react";
import { ApiError } from "../../api/client";
import { useFileMailAttachment, useMailFilingSeats, type MailAttachment, type MailPlace } from "../../api/mail";
import { Failure, initialFailure } from "../../ui/Failure";
import { Icon } from "../../ui/Icon";
import { SearchableList } from "../../ui/SearchableList";
import { Skeleton, useToast } from "../../ui/Feedback";
import { SideDrawer } from "../../ui/Drawer";
import { DrawerFoot, DrawerHead } from "./Drawer";
import { fileSize } from "./format";
import { placeOptions } from "./Tasks";

// « Ranger » the files of an email: a copy in the Bibliothèque or in a project.

export function FilingDrawer({ files, onClose }: { files: MailAttachment[]; onClose: () => void }) {
  const seats = useMailFilingSeats();
  const titleId = useId();
  return (
    <SideDrawer titleId={titleId} onClose={onClose}>
      <div className="flex h-full flex-col">
        <DrawerHead titleId={titleId} title={files.length > 1 ? `Ranger ${files.length} fichiers` : "Ranger le fichier"} onClose={onClose} />
        {initialFailure(seats) ? (
          <div className="px-4 py-5 md:px-7"><Failure quoi="les dossiers et les projets" query={seats} /></div>
        ) : !seats.data ? (
          <div className="px-4 py-5 md:px-7"><Skeleton lignes={4} label="Chargement" /></div>
        ) : (
          <FilingForm files={files} places={seats.data} onClose={onClose} />
        )}
      </div>
    </SideDrawer>
  );
}

function refusal(error: unknown, name: string): string {
  const code = error instanceof ApiError ? error.code : null;
  if (code === "place_refused") return "Tu ne peux plus ranger de fichier à cet endroit. Choisis-en un autre.";
  if (code === "attachment_gone") return `${name} n'est plus dans Gmail.`;
  if (code === "too_large") return `${name} est trop lourd pour être rangé.`;
  if (code === "impersonation_refused") return "On ne range pas de fichier au nom de quelqu'un d'autre.";
  return `${name} n'a pas été rangé. Réessaie.`;
}

function FilingForm({ files, places: seats, onClose }: { files: MailAttachment[]; places: MailPlace[]; onClose: () => void }) {
  const [place, setPlace] = useState("");
  const [tried, setTried] = useState(false);
  // One after the other: those already there are not copied twice.
  const [filed, setFiled] = useState<number[]>([]);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const file = useFileMailAttachment();
  const toast = useToast();
  const errorId = useId();
  const options = placeOptions(seats, "À la racine");
  const left = files.filter((f) => !filed.includes(f.id));

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    setTried(true);
    if (!place || busy) return;
    setBusy(true);
    setError(null);
    for (const f of left) {
      try {
        await file.mutateAsync({ id: f.id, place });
        setFiled((ids) => [...ids, f.id]);
      } catch (problem) {
        setError(refusal(problem, f.filename));
        setBusy(false);
        return;
      }
    }
    const chosen = seats.find((p) => p.value === place);
    const where = chosen?.name ? `dans ${chosen.name}` : "dans la Bibliothèque";
    toast(files.length > 1 ? `${files.length} fichiers rangés ${where}` : `${files[0]!.filename} est ${where}`, undefined, "mail");
    onClose();
  };

  return (
    <form noValidate onSubmit={(e) => void submit(e)} className="flex min-h-0 flex-1 flex-col">
      <div className="flex min-h-0 flex-1 flex-col gap-5 overflow-y-auto px-4 py-5 md:px-7 md:py-6">
        <ul aria-label="Fichiers" className="m-0 flex list-none flex-col gap-2 p-0">
          {files.map((f) => (
            <li key={f.id} className="flex min-w-0 items-center gap-2.5 text-courant text-encre">
              <span aria-hidden="true" className="flex-none text-texte-discret"><Icon name={filed.includes(f.id) ? "check" : "trombone"} size={16} /></span>
              <span className="min-w-0 truncate font-bold">{f.filename}</span>
              <span className="flex-none text-secondaire text-texte-discret">{filed.includes(f.id) ? "Rangé" : fileSize(f.byte_size)}</span>
            </li>
          ))}
        </ul>
        <div className="flex flex-col gap-1.5">
          <SearchableList etiquette="Où" visibleLabel="text-libelle font-black text-encre" compact options={[{ valeur: "", libelle: "Choisir un endroit" }, ...options]} valeur={place} onChoose={setPlace} invalid={tried && !place} describedBy={tried && !place ? errorId : undefined} />
          {tried && !place && <p id={errorId} className="m-0 text-secondaire font-bold text-alerte">Choisis où le ranger.</p>}
        </div>
        {error && <p role="alert" className="m-0 text-secondaire font-bold text-alerte">{error}</p>}
      </div>
      <DrawerFoot label="Ranger" busy={busy} onCancel={onClose} />
    </form>
  );
}
