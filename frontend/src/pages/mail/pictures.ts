import type { MailFile } from "../../api/mail";
import { picturesIn, withoutPictures } from "./markup";

// The files of an email, and among them the pictures its text shows. The text
// names them (`![photo.jpg](attached 480)`), so no two files share a name.

/** What every mail program can show in a text, `OutgoingEmail::PICTURES` on the server. */
export const PICTURE_TYPES = ["image/png", "image/jpeg", "image/gif", "image/webp"];
export const isPicture = (type: string) => PICTURE_TYPES.includes(type);
/** The width of the text in most mail programs. */
const WIDTH_MAX = 600;

type Written = { body: string; files: MailFile[] };

/** One more picture in the text. */
export const pictureFile = (file: File, signed_id: string): MailFile => ({ filename: file.name, byte_size: file.size, signed_id, placed: true, picture_url: `/rails/active_storage/blobs/redirect/${signed_id}/${encodeURIComponent(file.name)}` });

/** Shown by the text, on its own line or among the words: not in the list of attachments. */
const shown = ({ body, files }: Written) => {
  const names = picturesIn(body);
  return new Set(files.filter((f) => f.picture_url && names.includes(f.filename)));
};
export const attachments = <T extends Written>(email: T): MailFile[] => files(email, (f, inText) => !inText.has(f));
const files = (email: Written, keep: (f: MailFile, inText: Set<MailFile>) => boolean) => {
  const inText = shown(email);
  return email.files.filter((f) => keep(f, inText));
};

/** As the editor opens it: its pictures known as such, and none that did not come along. */
export function opened<T extends Written>(email: T): T {
  const inText = shown(email);
  const all = email.files.map((f) => (inText.has(f) ? { ...f, placed: true as const } : f));
  return { ...email, files: all, body: withoutPictures(email.body, (name) => all.some((f) => f.placed && f.filename === name)) };
}

/** What leaves: a picture taken out of the text stays behind, yet « Annuler » finds it again. */
export const leaving = (email: Written) => files(email, (f, inText) => !f.placed || inText.has(f));

/** The text was replaced as a whole: the pictures it showed become attachments. */
export const freed = (email: Written, body: string) => {
  const names = picturesIn(body);
  return leaving(email).map((f) => (f.placed && !names.includes(f.filename) ? { ...f, placed: undefined } : f));
};

/** The name the server will give it (`ActiveStorage::Filename#sanitized`), one that no other file has. */
export function freeName(name: string, taken: (name: string) => boolean): string {
  const whole = name.normalize("NFC").trim().replace(/[\u202e\0%$|:;/<>?*"\t\r\n\\]/g, "-") || "fichier";
  const dot = whole.lastIndexOf(".");
  const [stem, end] = dot > 0 ? [whole.slice(0, dot), whole.slice(dot)] : [whole, ""];
  let free = whole;
  for (let i = 2; taken(free); i++) free = `${stem}-${i}${end}`;
  return free;
}

/** How wide it shows, or null when the browser cannot read it. */
export const widthOf = (url: string) =>
  new Promise<number | null>((done) => {
    const image = new Image();
    image.onload = () => done(image.naturalWidth ? Math.min(image.naturalWidth, WIDTH_MAX) : null);
    image.onerror = () => done(null);
    image.src = url;
  });

/** Files copied from the desk or a screenshot. A table of a spreadsheet comes with its picture: its text wins. */
export function pastedFiles(data: DataTransfer | null): File[] {
  const found = [...(data?.files ?? [])];
  const text = data?.getData("text/plain").trim() ?? "";
  return !text || text.split(/[\r\n]+/).every((line) => found.some((f) => f.name === line.split("/").at(-1))) ? found : [];
}
