import { useBookmarkMail, type MailConversation } from "../../api/mail";
import { Icon } from "../../ui/Icon";
import { useToast } from "../../ui/Feedback";
import { square } from "./Gestures";
import { popoverItem } from "./Popover";

// My own bookmark on a conversation: a button on a wide screen, a line of the
// menu (`onPicked` closes it) on a phone.
export function BookmarkButton({ conversation: { id, bookmarked }, onPicked }: { conversation: MailConversation; onPicked?: () => void }) {
  const toast = useToast();
  const set = useBookmarkMail(id);
  const label = bookmarked ? "Retirer le signet" : "Mettre un signet";
  const toggle = () => {
    if (set.isPending) return;
    // The menu closes and takes this button away: the promise still answers.
    set.mutateAsync(!bookmarked).then(
      () => toast(bookmarked ? "Signet retiré" : "Conversation dans tes signets", undefined, "signets"),
      () => toast("Le signet n'a pas pu être enregistré. Réessaie.", undefined, "signets"),
    );
    onPicked?.();
  };
  const filled = bookmarked ? "[&_path]:fill-current" : "";
  if (onPicked) return <button type="button" className={popoverItem} onClick={toggle}><span className={`inline-flex ${filled}`}><Icon name="bookmarks" size={16} /></span>{label}</button>;
  return (
    <button type="button" aria-label="Signet" aria-pressed={bookmarked} data-hint={label} onClick={toggle} className={`${square} ${filled} focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune`}>
      <Icon name="bookmarks" size={15} />
    </button>
  );
}
