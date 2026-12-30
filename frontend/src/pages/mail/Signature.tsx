import { useId, useState, type FormEvent } from "react";
import { useMailSignature, useSaveMailSignature } from "../../api/mail";
import { Button } from "../../ui/Button";
import { Skeleton } from "../../ui/Feedback";
import { parse, serialize } from "./markup";
import { Sheet } from "./Popover";
import { TextBox } from "./TextBox";

// « Ma signature »: one per person, under the emails they write from any mailbox.

type Props = {
  /** What they sign with when it is empty. */
  firstName: string;
  onSaved: (signature: string | null) => void;
  onClose: () => void;
};

export function SignatureSheet({ firstName, onSaved, onClose }: Props) {
  const { data, isError } = useMailSignature();
  // As the editor writes it: the composer looks for it at the end of the text.
  const start = data && serialize(parse(data.signature ?? data.suggestion));
  const [typed, setTyped] = useState<string | null>(null);
  const body = typed ?? start ?? "";
  const save = useSaveMailSignature();
  const ids = useId();
  const tooLong = body.length > 2000;

  const submit = (e: FormEvent) => {
    e.preventDefault();
    // The composer around it is not what is being sent.
    e.stopPropagation();
    if (!data || save.isPending || tooLong) return;
    // It shows under the text: nothing more to say.
    save.mutate(body, { onSuccess: (signature) => { onSaved(signature); onClose(); } });
  };
  return (
    // A click beside it loses nothing that was written.
    <Sheet label="Ma signature" width="md:w-[520px]" onClose={() => (typed === null || typed === start) && onClose()}>
      <form noValidate onSubmit={submit} onKeyDown={(e) => { if (e.key === "Enter" && (e.metaKey || e.ctrlKey)) { e.stopPropagation(); submit(e); } }} className="max-h-[calc(100dvh-5rem)] overflow-y-auto px-1 pb-1 pt-1.5 md:px-[18px] md:pb-[18px] md:pt-5">
        <h2 className="m-0 text-h2 font-black leading-tight text-encre">Ma signature</h2>
        <p id={`${ids}-what`} className="m-0 mb-4 mt-1 text-courant text-texte-discret">Ton nom, ton rôle, ton téléphone, le site : ce qu'on lit en bas de tes emails, dans toutes les boîtes.</p>
        <span id={`${ids}-body`} className="sr-only">Texte de la signature</span>
        {data ? (
          <TextBox labelledBy={`${ids}-body`} describedBy={`${ids}-what ${ids}-help`} invalid={tooLong} value={body} onChange={setTyped} className="min-h-32" />
        ) : isError ? (
          <p className="m-0 text-courant text-encre">La signature n'a pas pu être chargée. Réessaie plus tard.</p>
        ) : (
          <Skeleton lignes={4} label="Chargement de la signature" />
        )}
        <p id={`${ids}-help`} className={`m-0 mt-1.5 text-secondaire ${tooLong ? "font-bold text-alerte" : "text-texte-discret"}`}>{tooLong ? "2 000 caractères au plus." : `Laisse vide pour signer « ${firstName} ».`}</p>
        {save.isError && <p role="alert" className="m-0 mt-3 text-secondaire font-bold text-alerte">La signature n'a pas été enregistrée. Réessaie.</p>}
        <div className="mt-6 flex items-center justify-end gap-2">
          <Button className="max-md:h-11" onClick={onClose}>Annuler</Button>
          <Button type="submit" variant="primary" className="max-md:h-11" aria-disabled={!data || save.isPending || undefined}>{save.isPending ? "Un instant…" : "Enregistrer"}</Button>
        </div>
      </form>
    </Sheet>
  );
}
