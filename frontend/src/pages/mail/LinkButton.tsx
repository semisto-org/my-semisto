import { useId, useState, type KeyboardEvent, type RefObject } from "react";
import { Button, FOCUS } from "../../ui/Button";
import { TextField } from "../../ui/Champs";
import { Icon } from "../../ui/Icon";
import type { BodyHandle } from "./BodyEditor";
import { linkTo, shownAddress } from "./markup";
import { Popover } from "./Popover";

// A link in the text of an email: the words one reads, the address they lead to.

type Props = {
  editor: RefObject<BodyHandle | null>;
  /** The address of the one the caret is in. */
  link: string | null;
  asking: RefObject<(() => void) | null>;
  keys: string;
  className: string;
  boxed?: boolean;
};

export function LinkButton({ editor, link, asking, keys, className, boxed }: Props) {
  return (
    <>
      <Popover
        label={link ? "Modifier le lien" : "Lien"}
        hint={`${link ? "Modifier le lien" : "Lien"} (${keys})`}
        side="top"
        align="left"
        width={boxed ? "md:w-[410px]" : "w-[340px]"}
        sheet={boxed ? "always" : "phone"}
        className={`${className} aria-expanded:bg-tuile-lavande ${link ? "bg-tuile-lavande text-encre" : ""}`}
        trigger={<Icon name="lien" size={17} />}
        opener={asking}
        onLeave={() => editor.current?.focus()}
      >
        {(close) => <LinkFields editor={editor} close={close} />}
      </Popover>
      {link && (
        // Where it leads, without opening anything.
        <button type="button" tabIndex={-1} aria-hidden="true" data-hint={link} onMouseDown={(e) => e.preventDefault()} onClick={() => asking.current?.()} className="ml-1.5 min-h-8 min-w-0 truncate text-secondaire text-texte-discret hover:text-encre">
          {shownAddress(link).replace(/^https?:\/\//i, "")}
        </button>
      )}
    </>
  );
}

function LinkFields({ editor, close }: { editor: RefObject<BodyHandle | null>; close: () => void }) {
  const [before] = useState(() => editor.current?.link() ?? { text: "", href: null });
  // Words that are an address already say where they lead.
  const [address, setAddress] = useState(() => shownAddress(before.href ?? linkTo(before.text ?? "") ?? ""));
  const [text, setText] = useState(before.text ?? "");
  const [tried, setTried] = useState(false);
  const id = useId();
  const href = linkTo(address) ?? (before.href && address === shownAddress(before.href) ? before.href : null);

  const save = () => {
    setTried(true);
    if (!href) return document.getElementById(id)?.focus();
    close();
    editor.current?.setLink(href, before.text === null ? undefined : text.trim() || shownAddress(href));
  };
  const onKeyDown = (e: KeyboardEvent) => {
    if (e.key !== "Enter" || !(e.target instanceof HTMLInputElement)) return;
    e.preventDefault();
    e.stopPropagation();
    save();
  };
  return (
    <div className="flex flex-col gap-3 p-2" onKeyDown={onKeyDown}>
      <TextField
        id={id}
        label="Adresse"
        type="text"
        inputMode="url"
        autoComplete="off"
        autoCapitalize="none"
        spellCheck={false}
        placeholder="exemple.org"
        value={address}
        onChange={(e) => setAddress(e.target.value)}
        erreur={tried && !href ? (address.trim() ? "Cette adresse n'est pas valable." : "Colle ou écris une adresse.") : undefined}
      />
      {before.text !== null && <TextField label="Texte affiché" autoComplete="off" value={text} placeholder={address.trim() || undefined} onChange={(e) => setText(e.target.value)} />}
      <div className="flex flex-wrap items-center gap-2 pt-1">
        {before.href && (
          <button type="button" onClick={() => { close(); editor.current?.setLink(null); }} className={`min-h-11 rounded text-secondaire font-bold text-alerte hover:underline md:min-h-9 ${FOCUS}`}>Retirer le lien</button>
        )}
        <span className="flex-1" />
        <Button variant="primary" className="max-md:h-11" onClick={save}>{before.href ? "Enregistrer" : "Ajouter"}</Button>
      </div>
    </div>
  );
}
