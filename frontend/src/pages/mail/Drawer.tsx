import type { ReactNode } from "react";
import { Avatar } from "../../ui/Avatar";
import { Button, FOCUS } from "../../ui/Button";
import { Icon } from "../../ui/Icon";

// The top and the bottom that the drawers of the Mail space share.

export function DrawerHead({ titleId, title, avatar, children, onClose }: { titleId: string; title: string; avatar?: string; children?: ReactNode; onClose: () => void }) {
  return (
    <header className="flex flex-none items-center gap-3 border-b border-encre/10 px-4 py-4 md:px-7 md:py-5">
      {avatar && <Avatar name={avatar} size={44} outline={false} />}
      <div className="min-w-0 flex-1">
        <h2 id={titleId} className="m-0 text-h2 font-black leading-tight text-encre [overflow-wrap:anywhere]">{title}</h2>
        {children}
      </div>
      <button type="button" aria-label="Fermer" data-hint="Fermer" onClick={onClose} className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-[10px] border border-encre/14 bg-white text-encre hover:bg-canevas md:h-9 md:w-9 ${FOCUS}`}>
        <Icon name="fermer" size={16} />
      </button>
    </header>
  );
}

/** Under a form: leave it, or send it. */
export function DrawerFoot({ label, busy, waiting = busy, onCancel }: { label: string; busy: boolean; waiting?: boolean; onCancel: () => void }) {
  return (
    <div className="flex flex-none items-center justify-end gap-2 border-t border-encre/10 px-4 py-3.5 pb-[max(0.875rem,env(safe-area-inset-bottom))] md:px-7">
      <Button className="max-md:h-11" onClick={onCancel}>Annuler</Button>
      <Button type="submit" variant="primary" className="max-md:h-11" aria-disabled={busy || undefined}>{waiting ? "Un instant…" : label}</Button>
    </div>
  );
}
