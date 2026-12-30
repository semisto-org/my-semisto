import { useEffect, useId, useRef, useState } from "react";
import { useAddVenuePhoto } from "../../../api/academyVenues";
import { classesBouton, ContenuBouton } from "../../../ui/Button";
import { Icon } from "../../../ui/Icon";
import { Modale } from "../../../ui/Modale";
import { useToast } from "../../../ui/Retours";
import { focus } from "../CadreAcademy";
import { MAX_CAPTION, PHOTO_TYPES, photoProblem, uploadPhoto } from "./photos";

// One photo and its caption, from the sheet: on site, with a phone, without
// opening the whole form.

const SUBJECTS = ["La salle", "L'entrée", "Le terrain", "La cuisine", "Les chambres"];

export function AddPhoto({ venue, onClose }: { venue: { id: number; name: string }; onClose: () => void }) {
  const id = useId();
  const [file, setFile] = useState<File | null>(null);
  const [preview, setPreview] = useState<string | null>(null);
  const [caption, setCaption] = useState("");
  const [problem, setProblem] = useState<string | null>(null);
  const [sending, setSending] = useState<number | null>(null);
  const input = useRef<HTMLInputElement>(null);
  const leaving = useRef(new AbortController());
  const add = useAddVenuePhoto(venue.id);
  const toast = useToast();

  useEffect(() => {
    const controller = new AbortController();
    leaving.current = controller;
    return () => controller.abort();
  }, []);
  useEffect(() => {
    if (!file) return;
    const url = URL.createObjectURL(file);
    setPreview(url);
    return () => URL.revokeObjectURL(url);
  }, [file]);

  // « La salle », then « La salle : l'écran TV est à gauche ».
  const subject = SUBJECTS.find((s) => caption === s || caption.startsWith(`${s} : `));
  const rest = subject ? caption.slice(subject.length + 3) : caption;
  const pick = (s: string) => setCaption((s === subject ? rest : rest ? `${s} : ${rest}` : s).slice(0, MAX_CAPTION));

  const send = async () => {
    if (sending !== null) return;
    if (!file) return input.current?.click();
    const { signal } = leaving.current;
    setProblem(null);
    setSending(0);
    try {
      const image = await uploadPhoto(file, setSending, signal);
      await add.mutateAsync({ image, caption: caption.trim() });
      if (signal.aborted) return;
      toast("Photo ajoutée à la fiche.", undefined, "venue");
      onClose();
    } catch (error) {
      if (signal.aborted) return;
      setProblem(photoProblem(error));
      setSending(null);
    }
  };

  return (
    <Modale titreId={`${id}-title`} onFermer={onClose}>
      <div className="flex min-h-[calc(100dvh-24px-1rem)] flex-col gap-4 pb-5 text-encre sm:min-h-0">
        <div className="flex items-center justify-between gap-3">
          <h2 id={`${id}-title`} className="m-0 text-[26px] font-black leading-tight text-encre tracking-[-.02em]">
            Ajouter une photo
          </h2>
          <button type="button" onClick={onClose} aria-label="Fermer" className={`flex size-11 flex-none items-center justify-center rounded-full text-encre hover:bg-canevas ${focus}`}>
            <Icon name="fermer" size={18} />
          </button>
        </div>
        <input
          ref={input}
          type="file"
          accept={PHOTO_TYPES}
          className="sr-only"
          tabIndex={-1}
          aria-label="Choisir une photo"
          onChange={(e) => {
            const chosen = e.target.files?.[0];
            e.target.value = "";
            if (chosen) {
              setProblem(null);
              setFile(chosen);
            }
          }}
        />
        {preview ? (
          <div className="relative">
            <img src={preview} alt="Photo choisie" className="block h-[280px] w-full rounded-carte object-cover sm:h-[340px]" />
            <button type="button" onClick={() => input.current?.click()} aria-disabled={sending !== null || undefined} className={`${classesBouton("secondary")} absolute bottom-2.5 right-2.5 !h-11`}>
              Changer
            </button>
          </div>
        ) : (
          <button
            type="button"
            onClick={() => input.current?.click()}
            className={`flex h-[280px] w-full flex-col items-center justify-center gap-1.5 rounded-carte border-[1.5px] border-dashed border-filet-champ bg-fond-vide text-encre hover:bg-canevas ${focus}`}
          >
            <Icon name="camera" size={26} />
            <strong className="text-[15px]">Prendre ou choisir une photo</strong>
          </button>
        )}
        <div>
          <label htmlFor={`${id}-caption`} className="mb-1.5 block text-[13px] font-black">
            Légende
          </label>
          <textarea
            id={`${id}-caption`}
            rows={2}
            value={caption}
            maxLength={MAX_CAPTION}
            onChange={(e) => setCaption(e.target.value)}
            placeholder="Que voit-on ici ?"
            className={`block w-full resize-y rounded-champ border border-filet-champ bg-white px-3 py-2.5 text-base leading-snug text-encre placeholder:text-texte-discret ${focus}`}
          />
        </div>
        <div role="group" aria-labelledby={`${id}-subject`}>
          <p id={`${id}-subject`} className="m-0 mb-1.5 text-[13px] font-black">
            On y voit
          </p>
          <div className="flex flex-wrap gap-2">
            {SUBJECTS.map((s) => (
              <button
                key={s}
                type="button"
                aria-pressed={s === subject}
                onClick={() => pick(s)}
                className={`min-h-11 rounded-full border px-[15px] text-sm font-bold ${s === subject ? "border-encre bg-encre text-white" : "border-encre/20 bg-white text-encre hover:bg-canevas"} ${focus} focus-visible:outline-offset-2`}
              >
                {s}
              </button>
            ))}
          </div>
        </div>
        {problem && (
          <p role="alert" className="m-0 text-sm font-bold text-alerte">
            {problem}
          </p>
        )}
        <button
          type="button"
          onClick={() => void send()}
          aria-disabled={!file || sending !== null || undefined}
          className={`${classesBouton("primary")} mt-auto !h-12 !justify-between !pl-5 !pr-2 !text-[15px] aria-disabled:opacity-60 sm:self-end`}
        >
          <ContenuBouton variante="primary">{sending !== null ? `Envoi… ${Math.round(sending * 100)} %` : "Ajouter à la fiche"}</ContenuBouton>
        </button>
      </div>
    </Modale>
  );
}
