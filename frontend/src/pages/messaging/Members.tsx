import { useEffect, useId, useMemo, useRef, useState } from "react";
import { useChannelMembers } from "../../api/messaging";
import { Avatar } from "../../ui/Avatar";

// The members of a channel, in its header: the first faces and the count
// (Slack-like); a click opens the list, people online first, with a search
// field from 9 people on. Escape or a click outside closes it.
const SEARCH_OF = 9;
const withoutAccents = (t: string) => t.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();

export function ChannelMembers({ hubId, id }: { hubId: number | null; id: number }) {
  const members = useChannelMembers(hubId, id);
  const [open, setOpen] = useState(false);
  const [q, setQ] = useState("");
  const box = useRef<HTMLDivElement>(null);
  const button = useRef<HTMLButtonElement>(null);
  const title = useId();

  useEffect(() => {
    if (!open) return;
    const outside = (e: PointerEvent) => {
      if (box.current && !box.current.contains(e.target as Node)) setOpen(false);
    };
    document.addEventListener("pointerdown", outside);
    return () => document.removeEventListener("pointerdown", outside);
  }, [open]);
  useEffect(() => setQ(""), [open, id]);

  const list = members.data ?? [];
  const sorted = useMemo(() => [...list].sort((a, b) => Number(b.en_ligne) - Number(a.en_ligne)), [list]);
  const visible = q.trim() ? sorted.filter((m) => withoutAccents(m.name).includes(withoutAccents(q.trim()))) : sorted;
  if (list.length === 0) return null;

  const online = list.filter((m) => m.en_ligne).length;
  const label = `${list.length} ${list.length > 1 ? "membres" : "membre"}`;
  const faces = sorted.slice(0, 3);

  return (
    <div ref={box} className="relative">
      <button
        ref={button}
        type="button"
        aria-expanded={open}
        aria-haspopup="dialog"
        aria-label={`Membres du canal : ${label}${online ? `, dont ${online} en ligne` : ""}`}
        title="Membres du canal"
        onClick={() => setOpen((o) => !o)}
        onKeyDown={(e) => {
          if (e.key === "Escape" && open) {
            e.stopPropagation();
            setOpen(false);
          }
        }}
        className="inline-flex h-11 items-center gap-1.5 rounded-lg px-2 text-pastille font-bold text-encre-douce hover:bg-survol-liste md:h-[29px] md:rounded-icone md:border md:border-encre/20 md:bg-white md:pl-1 md:pr-2.5 md:hover:bg-canevas focus-visible:outline-2 focus-visible:outline-prune"
      >
        <span aria-hidden="true" className="inline-flex">
          {faces.map((m, i) => (
            <span key={m.id} className={`rounded-full ring-2 ring-white ${i > 0 ? "-ml-1.5 hidden sm:inline-flex" : "inline-flex"}`}>
              <Avatar name={m.name} size={20} />
            </span>
          ))}
        </span>
        <span aria-hidden="true">{list.length}</span>
      </button>
      {open && (
        <div
          role="dialog"
          aria-labelledby={title}
          onKeyDown={(e) => {
            if (e.key === "Escape") {
              e.stopPropagation();
              setOpen(false);
              button.current?.focus();
            }
          }}
          className="absolute right-0 top-full z-30 mt-2 w-72 rounded-[14px] bg-white p-2 shadow-menu"
        >
          <p id={title} className="m-0 flex items-baseline justify-between px-2 pb-1.5 pt-1 text-pastille font-bold text-encre">
            {label}
            {online > 0 && <span className="font-normal text-texte-discret">{online} en ligne</span>}
          </p>
          {list.length >= SEARCH_OF && (
            <label className="mb-1 block px-1">
              <span className="sr-only">Chercher un membre</span>
              <input
                type="search"
                autoFocus
                value={q}
                onChange={(e) => setQ(e.target.value)}
                placeholder="Chercher un membre"
                className="h-[30px] w-full rounded-ligne border border-encre/12 bg-white px-2.5 text-pastille text-encre placeholder:text-texte-discret focus-visible:outline-2 focus-visible:outline-prune"
              />
            </label>
          )}
          <ul className="relative m-0 max-h-72 list-none overflow-y-auto p-0">
            {visible.map((m) => (
              <li key={m.id} className="flex min-h-9 items-center gap-2.5 rounded-ligne px-2 text-courant text-encre">
                <Avatar name={m.name} size={24} present={m.en_ligne} />
                <span className="min-w-0 flex-1 truncate">
                  {m.name}
                  {m.moi && <span className="text-texte-discret"> (toi)</span>}
                </span>
                {m.en_ligne && <span className="sr-only">en ligne</span>}
              </li>
            ))}
            {visible.length === 0 && <li className="px-2 py-2 text-pastille text-texte-discret">Personne de ce nom dans le canal.</li>}
          </ul>
        </div>
      )}
    </div>
  );
}
