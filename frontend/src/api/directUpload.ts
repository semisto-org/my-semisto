import { checksumOf } from "../lib/md5";
import { api, ApiError } from "./client";

// L'envoi direct d'un fichier (app/controllers/api/v1/direct_uploads_controller.rb) :
// 1. POST /direct_uploads réserve un blob à MOI pour CE hub et rend `upload_url`,
//    `headers` et un `signed_id` ;
// 2. les octets partent par PUT à `upload_url`, tels quels, sans jeton ;
// 3. le `signed_id` accompagne le message (`files`, `voice_note`).
// Le PUT passe par XMLHttpRequest : c'est le seul à dire sa progression.

// La borne du serveur (`ApiDirectUpload::MAX_BYTES`), dite avant tout envoi.
export const MAX_SIZE = 100 * 1024 * 1024;

// Un envoi réservé pour un usage (`ApiDirectUpload::PURPOSES`) porte sa propre
// borne, et son fichier ne s'attache qu'à cet usage.
// Les usages de l'espace membre (`ApiDirectUpload::MEMBER_PURPOSES`) sont ceux que
// la session du portail, sans compte d'équipe, a le droit de réserver : sans eux,
// son envoi est refusé (422 invalid_purpose).
//
// `project_upload` : un fichier de coffre de projet, envoyé ou remplacé par l'ÉQUIPE
// seulement (jamais par le portail), jusqu'au plafond de la v1
// (`Upload::STANDALONE_MAX_BYTES`, 5 Go).
export const PROJECT_FILE_MAX_SIZE = 5 * 1024 ** 3;
export const SIZES_BY_USAGE = {
  training_document: 200 * 1024 * 1024,
  project_upload: PROJECT_FILE_MAX_SIZE,
  // A photo of an Academy venue (`TrainingLocationPhoto::MAX_BYTES`), the team only.
  venue_photo: 15 * 1024 * 1024,
  member_avatar: MAX_SIZE,
  marketplace_photo: MAX_SIZE,
  mission_update_photo: MAX_SIZE,
  mission_photo: MAX_SIZE,
  expense_receipt: MAX_SIZE,
  notebook_manuscript: MAX_SIZE,
  notebook_pdf: MAX_SIZE,
} as const;
export type Usage = keyof typeof SIZES_BY_USAGE;

type Booking = { signed_id: string; upload_url: string; headers: Record<string, string> };

export async function sendFile(
  file: File,
  {
    hubId,
    signal,
    progres: progress,
    usage,
    etape: step,
  }: {
    hubId: number | null;
    signal?: AbortSignal;
    progres?: (fraction: number) => void;
    usage?: Usage;
    // « empreinte » : le fichier est lu pour son checksum, avant le premier octet envoyé.
    etape?: (e: "empreinte" | "envoi") => void;
  },
): Promise<string> {
  if (file.size > (usage ? SIZES_BY_USAGE[usage] : MAX_SIZE)) throw new ApiError(422, "too_large");
  step?.("empreinte");
  const checksum = await checksumOf(file, signal);
  const r = await api<Booking>("/direct_uploads", {
    method: "POST",
    hubId,
    signal,
    body: { filename: file.name, byte_size: file.size, checksum, content_type: file.type || undefined, purpose: usage },
  });
  step?.("envoi");
  await new Promise<void>((ok, ko) => {
    const xhr = new XMLHttpRequest();
    xhr.open("PUT", r.upload_url);
    for (const [name, value] of Object.entries(r.headers)) xhr.setRequestHeader(name, value);
    xhr.upload.onprogress = (e) => {
      if (e.lengthComputable) progress?.(e.loaded / e.total);
    };
    xhr.onload = () => (xhr.status >= 200 && xhr.status < 300 ? ok() : ko(new ApiError(xhr.status, "upload_failed")));
    xhr.onerror = () => ko(new ApiError(0, "upload_failed"));
    xhr.onabort = () => ko(new DOMException("Envoi annulé", "AbortError"));
    signal?.addEventListener("abort", () => xhr.abort(), { once: true });
    if (signal?.aborted) return xhr.abort();
    xhr.send(file);
  });
  progress?.(1);
  return r.signed_id;
}

// « 340 Ko », « 1,2 Mo » : la taille comme `number_to_human_size` de la v1.
export function readableSize(bytes: number): string {
  const number = (n: number) => new Intl.NumberFormat("fr-BE", { maximumFractionDigits: n < 10 ? 1 : 0 }).format(n);
  if (bytes < 1024) return `${bytes} octet${bytes > 1 ? "s" : ""}`;
  if (bytes < 1024 * 1024) return `${number(bytes / 1024)} Ko`;
  if (bytes < 1024 ** 3) return `${number(bytes / 1024 ** 2)} Mo`;
  return `${number(bytes / 1024 ** 3)} Go`;
}
