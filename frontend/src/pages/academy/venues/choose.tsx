import { useEffect, useRef, useState, type ReactNode } from "react";
import { useNavigate } from "react-router";
import { useSetSessionVenue, type OpenSession } from "../../../api/academyVenues";
import { ButtonContent, classesButton } from "../../../ui/Button";
import { useToast } from "../../../ui/Feedback";
import { shortRange } from "../../../lib/dates";
import { withoutAccents } from "../newSession/SearchField";
import { focus } from "../AcademyLayout";

// « Choisir ce lieu »: for a session that exists, it is written at once and can
// be undone; for a new activity, its form opens with the venue filled in.
export function useChoose() {
  const navigate = useNavigate();
  const toast = useToast();
  const write = useSetSessionVenue();
  return {
    pending: write.isPending,
    choose: (venue: { id: number; name: string }, session: OpenSession | null) => {
      if (!session) return void navigate(`/academy/sessions/new?venue=${venue.id}`);
      if (write.isPending) return;
      if (session.venue_id === venue.id) return toast(`${venue.name} est déjà le lieu de « ${session.name} ».`, undefined, "venue");
      const failed = () => toast("Le lieu n'a pas été enregistré. Réessaie.", undefined, "venue");
      write.mutate(
        { session: session.id, venue: venue.id },
        {
          onSuccess: () =>
            toast(
              `${venue.name} : lieu de « ${session.name} ».`,
              () => write.mutate({ session: session.id, venue: session.venue_id }, { onError: failed }),
              "venue",
            ),
          onError: failed,
        },
      );
    },
  };
}

// The button of a venue's sheet: with no session in mind yet, it asks which one.
export function ChooseButton({ venue, session, sessions, up = false, className = "" }: {
  venue: { id: number; name: string };
  session: OpenSession | null;
  sessions: OpenSession[];
  // On a phone the button is at the bottom of the screen: the list opens above it.
  up?: boolean;
  className?: string;
}) {
  const [open, setOpen] = useState(false);
  const [query, setQuery] = useState("");
  const box = useRef<HTMLDivElement>(null);
  const button = useRef<HTMLButtonElement>(null);
  const { choose, pending } = useChoose();

  useEffect(() => {
    if (!open) return;
    box.current?.querySelector<HTMLElement>("[data-choice], input")?.focus();
    const outside = (e: PointerEvent) => !box.current?.contains(e.target as Node) && setOpen(false);
    document.addEventListener("pointerdown", outside);
    return () => document.removeEventListener("pointerdown", outside);
  }, [open]);

  const found = sessions.filter((s) => withoutAccents(s.name).includes(withoutAccents(query.trim())));
  const pick = (s: OpenSession | null) => {
    setOpen(false);
    button.current?.focus();
    choose(venue, s);
  };
  const choice = (s: OpenSession | null, text: ReactNode) => (
    <li key={s?.id ?? 0}>
      <button type="button" data-choice="" onClick={() => pick(s)} className={`block min-h-11 w-full rounded-xl px-3 py-2 text-left text-sm font-bold text-encre hover:bg-canevas ${focus}`}>
        {text}
      </button>
    </li>
  );

  return (
    <div
      ref={box}
      className={`relative ${className}`}
      onKeyDown={(e) => {
        if (e.key !== "Escape" || !open) return;
        e.stopPropagation();
        setOpen(false);
        button.current?.focus();
      }}
    >
      <button
        ref={button}
        type="button"
        aria-expanded={session ? undefined : open}
        aria-disabled={pending || undefined}
        onClick={() => {
          if (session) return choose(venue, session);
          setQuery("");
          setOpen(!open);
        }}
        className={`${classesButton("primary", !up)} ${up ? "!h-12 w-full !justify-between !pl-5 !pr-2 !text-[15px]" : ""}`}
      >
        <ButtonContent variant="primary" header={!up}>Choisir ce lieu</ButtonContent>
      </button>
      {open && (
        <div className={`absolute right-0 z-30 w-[18.5rem] max-w-[calc(100vw-24px)] rounded-[14px] bg-white p-1.5 shadow-menu ${up ? "bottom-full mb-2 !w-full" : "top-full mt-1.5"}`}>
          <p className="mx-3 my-1.5 text-[13px] text-texte-discret">Pour quelle session ?</p>
          {sessions.length > 6 && (
            <input
              type="search"
              value={query}
              onChange={(e) => setQuery(e.target.value)}
              aria-label="Chercher une session"
              placeholder="Chercher une session"
              autoComplete="off"
              className={`mx-1.5 mb-1.5 block h-11 w-[calc(100%-12px)] rounded-champ border border-filet-champ bg-white px-3 text-base text-encre placeholder:text-texte-discret md:h-10 md:text-sm ${focus}`}
            />
          )}
          <ul className="m-0 max-h-72 list-none overflow-y-auto p-0">
            {!query.trim() && choice(null, "Une nouvelle activité")}
            {found.map((s) => {
              const dates = shortRange(s.starts_on, s.ends_on);
              return choice(s, <>{s.name}{dates && <span className="block text-[13px] font-normal text-texte-discret">{dates}</span>}</>);
            })}
            {query.trim() && !found.length && <li className="px-3 py-2 text-sm text-texte-discret">Aucune session à ce nom.</li>}
          </ul>
        </div>
      )}
    </div>
  );
}
