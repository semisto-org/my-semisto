import { useRef, useState, type RefObject } from "react";
import { BodyEditor, FormatBar, NOWHERE, type BodyHandle } from "./BodyEditor";

// The editor of an email as a field of a form, its bar inside the frame.

type Props = { handle?: RefObject<BodyHandle | null>; value: string; onChange: (body: string) => void; labelledBy: string; describedBy: string; invalid?: boolean; className: string };

export function TextBox({ handle, invalid = false, className, ...props }: Props) {
  const own = useRef<BodyHandle>(null);
  const text = handle ?? own;
  const [here, setHere] = useState(NOWHERE);
  const askLink = useRef<(() => void) | null>(null);
  return (
    <div className={`overflow-hidden rounded-champ border bg-white focus-within:border-prune focus-within:outline-1 focus-within:outline-prune ${invalid ? "border-alerte" : "border-filet-champ"}`}>
      <BodyEditor ref={text} invalid={invalid} onHere={setHere} onLink={() => askLink.current?.()} className={`max-h-[45dvh] w-full overflow-y-auto px-3 py-2 text-base leading-normal text-encre md:text-courant ${className}`} {...props} />
      <FormatBar boxed editor={text} here={here} asking={askLink} className="gap-0.5 border-t border-encre/8 py-0.5 md:px-1.5 md:py-1" look="h-11 w-11 rounded-full md:h-[29px] md:w-[29px] md:rounded-icone" />
    </div>
  );
}
