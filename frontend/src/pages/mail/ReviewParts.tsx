import { useState } from "react";
import { useReviewGesture, type MailOverview, type MailPerson, type MailReview } from "../../api/mail";
import { Avatar } from "../../ui/Avatar";
import { Button, FOCUS } from "../../ui/Button";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { Icon } from "../../ui/Icon";
import { compare } from "./diff";
import { Inline } from "./FormattedText";
import { SearchList } from "./Gestures";
import { byWord, picturesIn } from "./markup";
import { Popover } from "./Popover";

// « Faire relire »: an email a colleague reads before it leaves. One person at a
// time writes in it: the reviewer while it is asked, its author otherwise.

/** What its author wrote, told to them. */
export const yours = (r: MailReview) => (r.conversation_id === null ? "ton email" : "ta réponse");
export const nameOf = (p: MailPerson | null) => p?.short_name ?? "Un ancien membre";
const what = (r: MailReview) => (r.conversation_id === null ? "cet email" : "cette réponse");

/** Whom one asked last: often the same person. */
const LAST = (me: number) => `my-semisto:mail-reviewer:${me}`;
const lastReviewer = (me: number) => {
  try {
    return Number(window.localStorage.getItem(LAST(me))) || null;
  } catch {
    return null;
  }
};

/** The button and what it asks: who reads it, and a word for them. */
export function ReviewButton({ overview, busy, onAsk }: { overview: MailOverview; busy: boolean; onAsk: (reviewer: MailPerson, note: string) => void }) {
  const others = overview.people.filter((p) => p.id !== overview.me);
  if (others.length === 0) return null;
  return (
    <Popover label="Faire relire" side="top" align="right" width="w-80" sheet="phone" className="inline-flex h-[38px] items-center gap-1.5 whitespace-nowrap rounded-full border border-encre/15 bg-white px-[13px] text-secondaire font-bold text-encre hover:bg-canevas" trigger={<><Icon name="oeil" size={16} />Faire relire</>}>
      {(close) => (
        <ReviewChoices
          me={overview.me}
          others={others}
          busy={busy}
          onAsk={(reviewer, note) => {
            try { window.localStorage.setItem(LAST(overview.me), String(reviewer.id)); } catch { /* Asked again next time. */ }
            close();
            onAsk(reviewer, note);
          }}
        />
      )}
    </Popover>
  );
}

function ReviewChoices({ me, others, busy, onAsk }: { me: number; others: MailPerson[]; busy: boolean; onAsk: (reviewer: MailPerson, note: string) => void }) {
  const [reviewer, setReviewer] = useState<MailPerson | null>(() => others.find((p) => p.id === lastReviewer(me)) ?? (others.length === 1 ? others[0]! : null));
  const [note, setNote] = useState("");
  if (!reviewer) {
    return (
      <SearchList
        label="Personnes"
        search="Qui relit ?"
        none="Personne de ce nom"
        choices={others.map((p) => ({ id: p.id, label: p.name, lead: <Avatar name={p.name} size={24} outline={false} /> }))}
        onPick={(id) => setReviewer(others.find((p) => p.id === id) ?? null)}
      />
    );
  }
  return (
    <form
      className="flex flex-col gap-3 p-2"
      onSubmit={(e) => {
        e.preventDefault();
        if (!busy) onAsk(reviewer, note.trim());
      }}
    >
      <div className="flex items-center gap-2.5">
        <Avatar name={reviewer.name} size={28} outline={false} />
        <span className="min-w-0 flex-1 truncate text-courant font-bold">{reviewer.name}</span>
        {others.length > 1 && <button type="button" onClick={() => setReviewer(null)} className={`min-h-11 flex-none rounded px-1 text-secondaire font-bold text-prune underline hover:text-encre md:min-h-7 ${FOCUS}`}>Changer</button>}
      </div>
      <textarea
        aria-label={`Un mot pour ${reviewer.short_name}`}
        placeholder={`Un mot pour ${reviewer.short_name} (facultatif)`}
        rows={3}
        maxLength={1000}
        // One finds the field already open.
        autoFocus
        value={note}
        onChange={(e) => setNote(e.target.value)}
        onKeyDown={(e) => {
          if (e.key !== "Enter" || !(e.metaKey || e.ctrlKey)) return;
          e.preventDefault();
          e.stopPropagation();
          if (!busy) onAsk(reviewer, note.trim());
        }}
        className="w-full resize-none rounded-champ border border-encre/14 bg-white px-3 py-2 text-base text-encre placeholder:text-texte-discret focus:border-prune focus:outline-1 focus:outline-prune md:text-courant"
      />
      <Button type="submit" variant="primary" className="max-md:h-11">Demander la relecture</Button>
    </form>
  );
}

const quiet = `min-h-11 flex-none rounded px-0.5 text-left text-secondaire font-bold text-prune underline hover:text-encre @min-[44rem]/mail:min-h-6 ${FOCUS}`;

/** At the top of the editor, for the one who writes in it now. */
export function ReviewBanner({ review: r, corrections, onCorrections, onDropped }: { review: MailReview; /** Those are shown instead of the text. */ corrections: boolean; onCorrections: (shown: boolean) => void; onDropped: () => void }) {
  const drop = useReviewGesture(r);
  const [dropping, setDropping] = useState(false);
  const asked = r.status === "asked";
  return (
    <div className={`mt-2 flex-none rounded-champ px-3 py-2.5 text-courant text-encre ${asked ? "bg-tuile-ble" : r.status === "approved" ? "bg-tuile-pousse" : "bg-canevas"}`}>
      <div className="flex flex-wrap items-center gap-x-3 gap-y-0.5">
        {asked ? <Avatar name={r.author?.name ?? "Ancien membre"} size={24} outline={false} /> : r.status === "approved" && <Avatar name={r.reviewer?.name ?? "Ancien membre"} size={24} outline={false} />}
        <p className="m-0 min-w-0 flex-[1_1_12rem]">
          {asked ? <><strong className="font-black">{nameOf(r.author)}</strong> te demande de relire {what(r)}.</>
            : r.status === "approved" ? <><strong className="font-black">{nameOf(r.reviewer)}</strong> a relu : {r.before ? "c'est bon, avec des corrections." : "c'est bon, sans rien changer."}</>
            : "Tu as repris ton texte."}
        </p>
        {r.before && !asked && <button type="button" className={quiet} onClick={() => onCorrections(!corrections)}>{corrections ? "Revenir au texte" : "Voir les corrections"}</button>}
        {!asked && !dropping && <button type="button" className={quiet} onClick={() => setDropping(true)}>Abandonner</button>}
      </div>
      {asked && r.note && <p className="m-0 mt-1.5 whitespace-pre-wrap text-courant leading-normal [overflow-wrap:anywhere]">« {r.note} »</p>}
      {dropping && (
        <div className="mt-2">
          <ConfirmationEnLigne texte={`Supprimer ${what(r)} ?`} libelle="Supprimer" danger nommeeParLaQuestion envoi={drop.isPending} onConfirmer={() => drop.mutate({ gesture: "drop" }, { onSuccess: onDropped })} onAnnuler={() => setDropping(false)} />
          {drop.isError && <p role="alert" className="m-0 mt-1 text-secondaire font-bold text-alerte">Ça n'a pas marché. Réessaie.</p>}
        </div>
      )}
    </div>
  );
}

/** What the reviewer changed, in the place of the text. */
export function Corrections({ review: r }: { review: MailReview }) {
  if (!r.before) return null;
  // Those the text shows are told with it.
  const besides = (files: string[], body: string) => files.filter((f) => !picturesIn(body).includes(f)).join(", ");
  const names = (people: MailReview["to"]) => people.map((p) => p.email ?? "").join(", ");
  const parts: [string, string, string][] = [
    ["À", names(r.before.to), names(r.to)],
    ["Cc", names(r.before.cc), names(r.cc)],
    ["Cci", names(r.before.bcc), names(r.bcc)],
    ["Objet", r.before.subject ?? "", r.subject ?? ""],
    ["Fichiers", besides(r.before.files, r.before.body), besides(r.files.map((f) => f.filename), r.body)],
    ["Texte", byWord(r.before.body), byWord(r.body)],
  ];
  return (
    <div role="group" aria-label="Corrections" className="mail-text flex flex-none flex-col gap-2.5 pb-3 pt-3">
      {parts.filter(([, before, after]) => before !== after).map(([label, before, after]) => (
        <div key={label}>
          {label !== "Texte" && <p className="m-0 text-secondaire text-texte-discret">{label}</p>}
          <p className="text-corps leading-normal text-encre">
            {compare(before, after).map((piece, i, all) => {
              const words = label === "Texte" ? <Inline text={piece.text} /> : piece.text;
              return piece.kind === "same" ? <span key={i}>{words}</span>
              : piece.kind === "added" ? <ins key={i} className={`rounded-[4px] bg-tuile-pousse no-underline ${/\S$/.test(all[i - 1]?.kind === "removed" ? all[i - 1]!.text : "") ? "ml-1" : ""}`}><span className="sr-only">ajouté : </span>{words}</ins>
              : <del key={i} className="rounded-[4px] bg-alerte/8 text-alerte line-through"><span className="sr-only">retiré : </span>{words}</del>;
            })}
          </p>
        </div>
      ))}
    </div>
  );
}
