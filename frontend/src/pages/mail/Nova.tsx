import { useEffect, useRef, useState } from "react";
import { useAskNova, useDropNovaDraft, type MailNovaDraft } from "../../api/mail";
import { FOCUS } from "../../ui/Button";
import { Icon } from "../../ui/Icon";

// Nova in the Mail space: she prepares an answer in the editor, a person reads it
// again and sends it.

const SOURCES: Record<MailNovaDraft["sources"][number], string> = {
  academy: "agenda de l'Academy",
  exchanges: "échanges précédents",
  comments: "commentaires de l'équipe",
  templates: "réponses types",
  knowledge: "savoirs de l'équipe",
};

/** Whose text the editor holds: kept with the draft. */
export type FromNova = { id: number; sources: MailNovaDraft["sources"] };

export function NovaMark({ size = 22 }: { size?: number }) {
  return (
    <span aria-hidden="true" style={{ width: size, height: size }} className="inline-flex flex-none items-center justify-center rounded-full bg-tuile-pousse text-encre">
      <Icon name="espaceExperience" size={Math.round(size * 0.68)} />
    </span>
  );
}

const link = `min-h-11 flex-none rounded px-0.5 text-secondaire font-bold text-prune underline hover:text-encre @min-[44rem]/mail:min-h-6 ${FOCUS}`;

type Props = {
  conversationId: number;
  /** What she has prepared, or is preparing, for this conversation. */
  prepared: MailNovaDraft | null;
  /** What is written now; `blank` when nobody wrote anything. */
  body: string;
  blank: boolean;
  used: FromNova | undefined;
  onUse: (draft: MailNovaDraft) => void;
  onErase: () => void;
};

export function NovaRow({ conversationId, prepared, body, blank, used, onUse, onErase }: Props) {
  const ask = useAskNova(conversationId);
  const drop = useDropNovaDraft(conversationId);
  // The text as it stood when one asked: untouched since, her answer takes its place.
  const [asked, setAsked] = useState<string | null>(null);
  const erased = useRef<number | null>(null);
  const ready = prepared?.status === "ready" && prepared.id !== used?.id && prepared.id !== erased.current ? prepared : null;
  const working = ask.isPending || prepared?.status === "working";
  const failed = asked !== null && !working && (ask.isError || prepared?.status === "failed");

  const take = useRef(onUse);
  take.current = onUse;
  const free = blank || body === asked;
  useEffect(() => {
    if (ready && free) take.current(ready);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [ready?.id, free]);

  const start = () => {
    setAsked(body);
    ask.mutate(blank ? "" : body);
  };
  const erase = () => {
    erased.current = used?.id ?? prepared?.id ?? null;
    setAsked(null);
    drop.mutate();
    onErase();
  };

  const said = working ? (
    <span className="animate-pulse motion-reduce:animate-none">Nova prépare un brouillon…</span>
  ) : failed ? (
    "Nova n'a pas réussi."
  ) : ready && !free ? (
    "Nova a préparé un brouillon."
  ) : used ? (
    <>
      <strong className="font-black">Brouillon de Nova</strong>, à relire.{used.sources.length > 0 && ` ${used.sources.length > 1 ? "Sources" : "Source"} : ${used.sources.map((s) => SOURCES[s]).join(", ")}`}
    </>
  ) : null;

  if (said === null) {
    return (
      <button type="button" onClick={start} data-hint="Nova lit la conversation et propose une réponse, à partir de tes notes si tu en as écrit" className={`mt-1.5 flex min-h-11 flex-none items-center gap-2 self-start rounded-ligne pr-1.5 text-secondaire font-bold text-prune hover:text-encre @min-[44rem]/mail:min-h-7 ${FOCUS}`}>
        <NovaMark />
        Rédiger avec Nova
      </button>
    );
  }
  return (
    <div className="mt-1.5 flex flex-none flex-wrap items-center gap-x-4 gap-y-0 text-secondaire text-encre @min-[44rem]/mail:min-h-7">
      <p role="status" className="m-0 flex min-w-0 flex-[1_1_14rem] items-center gap-2"><NovaMark /><span className="min-w-0">{said}</span></p>
      {!working && (
        <span className="flex flex-none gap-4 pl-[30px] @min-[44rem]/mail:pl-0">
          {failed ? (
            <button type="button" className={link} onClick={start}>Réessayer</button>
          ) : ready && !free ? (
            <button type="button" className={link} onClick={() => onUse(ready)}>Remplacer mon texte</button>
          ) : (
            <>
              <button type="button" className={link} onClick={start}>Refaire</button>
              <button type="button" className={link} onClick={erase}>Effacer</button>
            </>
          )}
        </span>
      )}
    </div>
  );
}
