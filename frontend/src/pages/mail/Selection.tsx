import { useEffect, useRef, useState, type DragEvent, type ReactNode } from "react";
import { flushSync } from "react-dom";
import { useBatchMail, type MailBatch, type MailBin, type MailConversation, type MailOverview, type MailStatus } from "../../api/mail";
import { Icon, type IconName } from "../../ui/Icon";
import { useToast } from "../../ui/Retours";
import { binProblem } from "./Bin";
import { addressName } from "./format";
import { PeopleList, round } from "./Gestures";
import { Popover } from "./Popover";
import { destinations, TransferPanel, transferProblem, type TransferTo } from "./Transfer";

// Several conversations at once: ticked in the list, or taken with the mouse and
// put down on a mailbox.

export type Selection = ReturnType<typeof useSelection>;

/** `where`: another view or status empties the selection. `onMoved`: to another mailbox, or `away` from every list. */
export function useSelection(where: string, onMoved: (ids: number[], away: boolean) => void) {
  const batch = useBatchMail();
  const toast = useToast();
  /** null: one reads, one does not select. */
  const [chosen, setChosen] = useState<MailConversation[] | null>(null);
  const [dragged, setDragged] = useState<MailConversation[] | null>(null);
  const last = useRef<number | null>(null);
  useEffect(() => setChosen(null), [where]);

  const has = (id: number) => !!chosen?.some((c) => c.id === id);
  const stop = () => setChosen(null);

  // `rows` with the shift key: all those between the last one ticked and this one.
  const toggle = (row: MailConversation, rows?: MailConversation[]) => {
    const from = rows?.findIndex((c) => c.id === last.current) ?? -1;
    const to = rows?.findIndex((c) => c.id === row.id) ?? -1;
    last.current = row.id;
    if (rows && from >= 0 && to >= 0) {
      const between = rows.slice(Math.min(from, to), Math.max(from, to) + 1);
      setChosen((c) => [...(c ?? []), ...between.filter((b) => !c?.some((x) => x.id === b.id))]);
    } else setChosen((c) => (c?.some((x) => x.id === row.id) ? c.filter((x) => x.id !== row.id) : [...(c ?? []), row]));
  };

  const run = (rows: MailConversation[], change: Omit<MailBatch, "conversation_ids">, said: string, undo?: (done: MailConversation[]) => void) =>
    batch.mutate(
      { conversation_ids: rows.map((c) => c.id), ...change },
      {
        onSuccess: ({ done, refused }) => {
          const away = !!change.bin || !!change.restore;
          if (done.length === 0) return toast((away ? binProblem : transferProblem)(refused[0]?.code), undefined, "mail");
          const left = refused.length === 0 ? "" : refused.length === 1 ? ". Une n'a pas pu l'être." : `. ${refused.length} n'ont pas pu l'être.`;
          toast(`${counted(done.length, said)}${left}`, undo && (() => undo(rows.filter((c) => done.includes(c.id)))), "mail");
          stop();
          if (change.mailbox_id || away) onMoved(done, away);
        },
        onError: () => toast("Ça n'a pas marché. Réessaie.", undefined, "mail"),
      },
    );

  /** Takes back a transfer, and gives each one to who had it when that had changed. */
  const undoMove = (rows: MailConversation[], reassigned: boolean) => {
    const groups = new Map<number | null | undefined, number[]>();
    for (const c of rows) {
      const person = reassigned ? (c.assignee?.id ?? null) : undefined;
      groups.set(person, [...(groups.get(person) ?? []), c.id]);
    }
    groups.forEach((ids, person) =>
      batch.mutate(
        { conversation_ids: ids, undo_transfer: true, ...(person === undefined ? {} : { assignee_id: person }) },
        {
          onSuccess: ({ refused }) => refused.length > 0 && toast(refused[0]!.code === "being_moved" ? "Le transfert est en cours. Tu pourras le refaire en sens inverse dans un instant." : transferProblem(refused[0]!.code), undefined, "mail"),
          onError: () => toast("Ça n'a pas marché. Réessaie.", undefined, "mail"),
        },
      ),
    );
  };

  const move = (rows: MailConversation[], { mailbox, ...person }: TransferTo) => {
    const going = rows.filter((c) => c.mailbox.id !== mailbox.id);
    if (going.length === 0) return;
    run(going, { mailbox_id: mailbox.id, ...person }, `transférée(s) vers ${mailbox.name}`, (done) => undoMove(done, person.assignee_id !== undefined));
  };

  const restore = (rows: MailConversation[]) => run(rows, { restore: true }, "remise(s) dans leur boîte");
  const throwAway = (rows: MailConversation[], as: MailBin["as"]) =>
    run(rows, { bin: as }, as === "spam" ? "signalée(s) comme spam" : "supprimée(s)", (done) =>
      batch.mutate({ conversation_ids: done.map((c) => c.id), restore: true }, { onError: () => toast("Ça n'a pas marché. Réessaie.", undefined, "mail") }));

  return {
    chosen, dragged, has, toggle, stop, move, undoMove, restore, throwAway,
    start: () => setChosen([]),
    all: (rows: MailConversation[]) => setChosen(rows),
    drag: setDragged,
    assign: (rows: MailConversation[], id: number | null, name: string) => run(rows, { assignee_id: id }, id === null ? "remise(s) à attribuer" : `attribuée(s) à ${name}`),
    file: (rows: MailConversation[], status: "to_handle" | "done", from: MailStatus | null) =>
      run(rows, { status }, status === "done" ? "traitée(s)" : "à traiter", from && from !== "waiting" ? (done) => batch.mutate({ conversation_ids: done.map((c) => c.id), status: from }) : undefined),
  };
}

const counted = (n: number, said: string) => `${n} conversation${n > 1 ? "s" : ""} ${said.replaceAll("(s)", n > 1 ? "s" : "")}`;

/** What one does with those ticked. `status`: the one they all have, when the view says so. */
export function SelectionActions({ selection, overview, status, binned, compact }: { selection: Selection; overview: MailOverview; status: MailStatus | null; /** They are in the trash. */ binned: boolean; compact: boolean }) {
  const rows = selection.chosen ?? [];
  const none = rows.length === 0;
  const back = status === "done";
  const personal = rows.length > 0 && rows.every((c) => c.mailbox.personal);
  const boxes = destinations(overview, [...new Set(rows.map((c) => c.mailbox.id))]);
  const shape = compact ? `${round} border border-encre/14 shadow-none!` : "inline-flex h-[38px] items-center gap-2 whitespace-nowrap rounded-full border border-encre/14 bg-white px-4 text-courant font-bold text-encre hover:bg-canevas";
  const look = `${shape} ${none ? "pointer-events-none opacity-45" : ""}`;
  const face = (icon: IconName, label: string) => (
    <>
      <Icon name={icon} size={compact ? 20 : 16} />
      {!compact && label}
    </>
  );
  const gesture = `${look} focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune`;
  if (binned) {
    return (
      <div inert={none || undefined}>
        <button type="button" onClick={() => selection.restore(rows)} aria-label={compact ? "Remettre dans leur boîte" : undefined} className={gesture}>{face("inboxTray", "Remettre dans leur boîte")}</button>
      </div>
    );
  }
  return (
    <div className={`flex ${compact ? "gap-1.5" : "max-w-md flex-wrap justify-center gap-2.5"}`} inert={none || undefined}>
      {!personal && (
        <Popover label="Attribuer" sheet="always" className={look} trigger={face("espaceMembre", "Attribuer")}>
          {(close) => (
            <div className="px-1 pb-1 pt-1.5 md:p-3">
              <h3 className="m-0 mb-3 text-h3-carte font-black text-encre">Attribuer à</h3>
              <PeopleList
                me={overview.me}
                people={overview.people}
                assignee={undefined}
                onPick={(id) => { close(); selection.assign(rows, id, id === overview.me ? "toi" : (overview.people.find((p) => p.id === id)?.short_name ?? "")); }}
              />
            </div>
          )}
        </Popover>
      )}
      {boxes.length > 0 && (
        <Popover label="Transférer" sheet="always" className={look} trigger={face("transfer", "Transférer")}>
          {(close) => (
            <TransferPanel
              mailboxes={boxes}
              overview={overview}
              assignee={undefined}
              hint={`Les emails originaux changent de boîte, avec leurs pièces jointes${personal ? ". Toute l'équipe pourra les lire." : " et leurs commentaires."} Tes correspondants ne voient rien.`}
              onCancel={close}
              onTransfer={(to) => { close(); selection.move(rows, to); }}
            />
          )}
        </Popover>
      )}
      <button
        type="button"
        aria-label={compact ? (back ? "Remettre à traiter" : "Marquer comme traitées") : undefined}
        onClick={() => selection.file(rows, back ? "to_handle" : "done", status)}
        className={gesture}
      >
        {face(back ? "inboxTray" : "check", back ? "Remettre à traiter" : "Traité")}
      </button>
      {!compact && <button type="button" onClick={() => selection.throwAway(rows, "spam")} className={gesture}>{face("spam", "Spam")}</button>}
      <button type="button" aria-label={compact ? "Supprimer" : undefined} onClick={() => selection.throwAway(rows, "trash")} className={gesture}>{face("corbeille", "Supprimer")}</button>
    </div>
  );
}

const NUMBERS = ["", "", "deux", "trois", "quatre", "cinq", "six", "sept", "huit", "neuf", "dix"];

/** In place of the conversation, on a wide screen. */
export function SelectionPane(props: { selection: Selection; overview: MailOverview; status: MailStatus | null; binned: boolean }) {
  const n = props.selection.chosen?.length ?? 0;
  return (
    <div className="flex flex-1 flex-col items-center justify-center p-8 text-center">
      <span aria-hidden="true" className="mb-[18px] inline-flex h-[52px] w-[52px] items-center justify-center rounded-full bg-tuile-lavande text-prune"><Icon name="inboxTray" size={22} /></span>
      <h2 aria-live="polite" className="m-0 text-h2 font-black text-encre">{n === 0 ? "Coche des conversations" : `${n} conversation${n > 1 ? "s" : ""} sélectionnée${n > 1 ? "s" : ""}`}</h2>
      <p className="m-0 mb-[18px] mt-1 text-courant text-texte-discret">{n > 1 ? `Tout ce que tu fais ici s'applique aux ${NUMBERS[n] ?? n}.` : n === 1 ? "Coche-en d'autres pour les traiter ensemble." : "Tu pourras les traiter ensemble."}</p>
      <SelectionActions {...props} compact={false} />
    </div>
  );
}

/** Under the list, on a phone. */
export function SelectionBar(props: { selection: Selection; overview: MailOverview; status: MailStatus | null; binned: boolean }) {
  const n = props.selection.chosen?.length ?? 0;
  return (
    <div className="flex flex-none items-center gap-2 border-t border-encre/10 px-3 py-2.5 @min-[44rem]/mail:hidden">
      <p role="status" className="m-0 min-w-0 flex-1 truncate pl-1 text-courant font-bold text-encre">{n === 0 ? "Aucune sélectionnée" : `${n} sélectionnée${n > 1 ? "s" : ""}`}</p>
      <SelectionActions {...props} compact />
    </div>
  );
}

export const CheckMark = ({ on }: { on: boolean }) => (
  <span aria-hidden="true" className={`inline-flex h-5 w-5 flex-none items-center justify-center rounded-[6px] ${on ? "bg-encre text-bourgeon" : "border border-filet-champ bg-white"}`}>
    {on && <Icon name="check" size={14} />}
  </span>
);

// A finger scrolls the list: only a mouse picks a row up.
const MOUSE = () => typeof window.matchMedia === "function" && window.matchMedia("(pointer: fine)").matches;

/** What makes a row of the list something one can take; the card under the mouse comes with it. */
export function useDragRows(selection: Selection) {
  const card = useRef<HTMLDivElement>(null);
  const grab = (row: MailConversation) => ({
    draggable: MOUSE() && !row.moving,
    onDragStart: (e: DragEvent) => {
      const rows = selection.has(row.id) ? selection.chosen!.filter((c) => !c.moving) : [row];
      flushSync(() => selection.drag(rows));
      e.dataTransfer.effectAllowed = "move";
      e.dataTransfer.setData("text/plain", rows.map((c) => addressName(c.correspondent)).join(", "));
      if (card.current) e.dataTransfer.setDragImage(card.current, 0, 0);
    },
    onDragEnd: () => selection.drag(null),
  });
  const [first, ...others] = selection.dragged ?? [];
  const ghost: ReactNode = first && (
    <div ref={card} aria-hidden="true" className="pointer-events-none fixed -left-[2000px] top-0 w-[300px] pb-3 pl-3 pr-3 pt-4">
      <div className="relative">
        {others.length > 0 && <span className="absolute inset-0 translate-x-2 translate-y-2 rounded-menu border border-encre/8 bg-white" />}
        <div className="relative rounded-menu border border-encre/8 bg-white px-4 pb-4 pt-3 shadow-menu">
          <p className="m-0 truncate text-corps font-black text-encre">{addressName(first.correspondent)}</p>
          <p className="m-0 truncate text-courant text-encre-douce">{others.length === 0 ? (first.subject ?? "Sans objet") : others.length === 1 ? "et une autre conversation" : `et ${others.length} autres conversations`}</p>
        </div>
        {others.length > 0 && <span className="absolute -right-2 -top-3 inline-flex h-7 min-w-7 items-center justify-center rounded-full bg-encre px-1.5 text-secondaire font-black text-bourgeon">{others.length + 1}</span>}
      </div>
    </div>
  );
  return { grab, ghost };
}

/** A mailbox on which conversations can be put down. */
export function useDrop(enabled: boolean, onDrop: () => void) {
  const [over, setOver] = useState(false);
  useEffect(() => { if (!enabled) setOver(false); }, [enabled]);
  if (!enabled) return { over: false, zone: {} };
  return {
    over,
    zone: {
      onDragOver: (e: DragEvent) => { e.preventDefault(); e.dataTransfer.dropEffect = "move"; setOver(true); },
      onDragLeave: (e: DragEvent) => { if (!e.currentTarget.contains(e.relatedTarget as Node | null)) setOver(false); },
      onDrop: (e: DragEvent) => { e.preventDefault(); setOver(false); onDrop(); },
    },
  };
}
