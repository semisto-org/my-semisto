import { fireEvent } from "@testing-library/react";

// The text of an email in the tests: its editor is not a field with a value.

// jsdom measures nothing; the editor asks where the caret is, to scroll to it.
const nowhere = () => ({ top: 0, bottom: 0, left: 0, right: 0, width: 0, height: 0 }) as DOMRect;
Range.prototype.getClientRects ??= () => [nowhere()] as unknown as DOMRectList;
Range.prototype.getBoundingClientRect ??= nowhere;

/** What is written, one line per paragraph, without the marks. */
export const bodyOf = (editor: Element) => [...editor.querySelectorAll("p")].map((p) => p.textContent).join("\n");

/** Everything is replaced, as if pasted over a whole selection. */
export function write(editor: Element, text: string, html = "") {
  fireEvent.focus(editor);
  fireEvent.keyDown(editor, { key: "a", ctrlKey: true });
  paste(editor, text, html);
}

export function paste(editor: Element, text: string, html = "", files: File[] = []) {
  fireEvent.paste(editor, { clipboardData: { files, getData: (type: string) => (type === "text/html" ? html : /plain|Text/.test(type) ? text : "") } });
}
