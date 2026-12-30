import { useQueryClient } from "@tanstack/react-query";
import { useSetBookmark } from "../../api/bookmarks";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { Icon } from "../../ui/Icon";
import { focus } from "../academy/directory/Layout";

// My bookmark on a contact's card, in the Contacts lens and in the Academy one:
// `path` and `queryKey` are those of the card it stands on.
export function ContactBookmark({ path, queryKey, bookmarked }: { path: string; queryKey: readonly unknown[]; bookmarked: boolean }) {
  const client = useQueryClient();
  const [said, say] = useAnnouncer();
  const [refused, setRefused, refusedKey] = useAlertText();
  const set = useSetBookmark(path, (now) => {
    client.setQueryData<{ bookmarked: boolean }>(queryKey, (card) => card && { ...card, bookmarked: now });
    setRefused(null);
    say(now ? "Signet posé." : "Signet retiré.");
  });
  return (
    <>
      {refused && <p key={refusedKey} role="alert" className="m-0 text-sm font-semibold text-alerte">{refused}</p>}
      <span role="status" className="sr-only">{said}</span>
      <button
        type="button"
        aria-label="Signet"
        aria-pressed={bookmarked}
        title={bookmarked ? "Retirer le signet" : "Mettre un signet"}
        aria-disabled={set.isPending || undefined}
        onClick={() => !set.isPending && set.mutate(!bookmarked, { onError: () => setRefused("Le signet n'a pas pu être enregistré. Réessaie.") })}
        className={`inline-flex aspect-square h-11 flex-none items-center justify-center rounded-full border border-encre/20 hover:bg-survol-liste aria-disabled:opacity-60 px-0! md:h-[38px] ${bookmarked ? "text-prune [&_path]:fill-current" : "text-encre"} ${focus}`}
      >
        <Icon name="bookmarks" size={17} />
      </button>
    </>
  );
}
