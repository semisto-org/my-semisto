import { checksumDe } from "../lib/md5";
import { api, ApiError } from "./client";

// L'envoi direct d'un fichier (app/controllers/api/v1/direct_uploads_controller.rb) :
// 1. POST /direct_uploads réserve un blob à MOI pour CE hub et rend `upload_url`,
//    `headers` et un `signed_id` ;
// 2. les octets partent par PUT à `upload_url`, tels quels, sans jeton ;
// 3. le `signed_id` accompagne le message (`files`, `voice_note`).
// Le PUT passe par XMLHttpRequest : c'est le seul à dire sa progression.

// La borne du serveur (`ApiDirectUpload::MAX_BYTES`), dite avant tout envoi.
export const TAILLE_MAX = 100 * 1024 * 1024;

// Un envoi réservé pour un usage (`ApiDirectUpload::PURPOSES`) porte sa propre
// borne, et son fichier ne s'attache qu'à cet usage.
// Les usages de l'espace membre (`ApiDirectUpload::MEMBER_PURPOSES`) sont ceux que
// la session du portail, sans compte d'équipe, a le droit de réserver : sans eux,
// son envoi est refusé (422 invalid_purpose).
//
// `project_upload` : un fichier de coffre de projet, envoyé ou remplacé par l'ÉQUIPE
// seulement (jamais par le portail), jusqu'au plafond de la v1
// (`Upload::STANDALONE_MAX_BYTES`, 5 Go).
export const TAILLE_MAX_FICHIER_PROJET = 5 * 1024 ** 3;
export const TAILLES_PAR_USAGE = {
  training_document: 200 * 1024 * 1024,
  project_upload: TAILLE_MAX_FICHIER_PROJET,
  // A photo of an Academy venue (`TrainingLocationPhoto::MAX_BYTES`), the team only.
  venue_photo: 15 * 1024 * 1024,
  member_avatar: TAILLE_MAX,
  marketplace_photo: TAILLE_MAX,
  mission_update_photo: TAILLE_MAX,
  mission_photo: TAILLE_MAX,
  expense_receipt: TAILLE_MAX,
  notebook_manuscript: TAILLE_MAX,
  notebook_pdf: TAILLE_MAX,
} as const;
export type Usage = keyof typeof TAILLES_PAR_USAGE;

type Reservation = { signed_id: string; upload_url: string; headers: Record<string, string> };

export async function envoyerFichier(
  fichier: File,
  {
    hubId,
    signal,
    progres,
    usage,
    etape,
  }: {
    hubId: number | null;
    signal?: AbortSignal;
    progres?: (fraction: number) => void;
    usage?: Usage;
    // « empreinte » : le fichier est lu pour son checksum, avant le premier octet envoyé.
    etape?: (e: "empreinte" | "envoi") => void;
  },
): Promise<string> {
  if (fichier.size > (usage ? TAILLES_PAR_USAGE[usage] : TAILLE_MAX)) throw new ApiError(422, "too_large");
  etape?.("empreinte");
  const checksum = await checksumDe(fichier, signal);
  const r = await api<Reservation>("/direct_uploads", {
    method: "POST",
    hubId,
    signal,
    body: { filename: fichier.name, byte_size: fichier.size, checksum, content_type: fichier.type || undefined, purpose: usage },
  });
  etape?.("envoi");
  await new Promise<void>((ok, ko) => {
    const xhr = new XMLHttpRequest();
    xhr.open("PUT", r.upload_url);
    for (const [nom, valeur] of Object.entries(r.headers)) xhr.setRequestHeader(nom, valeur);
    xhr.upload.onprogress = (e) => {
      if (e.lengthComputable) progres?.(e.loaded / e.total);
    };
    xhr.onload = () => (xhr.status >= 200 && xhr.status < 300 ? ok() : ko(new ApiError(xhr.status, "upload_failed")));
    xhr.onerror = () => ko(new ApiError(0, "upload_failed"));
    xhr.onabort = () => ko(new DOMException("Envoi annulé", "AbortError"));
    signal?.addEventListener("abort", () => xhr.abort(), { once: true });
    if (signal?.aborted) return xhr.abort();
    xhr.send(fichier);
  });
  progres?.(1);
  return r.signed_id;
}

// « 340 Ko », « 1,2 Mo » : la taille comme `number_to_human_size` de la v1.
export function tailleLisible(octets: number): string {
  const nombre = (n: number) => new Intl.NumberFormat("fr-BE", { maximumFractionDigits: n < 10 ? 1 : 0 }).format(n);
  if (octets < 1024) return `${octets} octet${octets > 1 ? "s" : ""}`;
  if (octets < 1024 * 1024) return `${nombre(octets / 1024)} Ko`;
  if (octets < 1024 ** 3) return `${nombre(octets / 1024 ** 2)} Mo`;
  return `${nombre(octets / 1024 ** 3)} Go`;
}
