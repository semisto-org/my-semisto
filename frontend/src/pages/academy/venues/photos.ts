import { ApiError } from "../../../api/client";
import { sendFile } from "../../../api/directUpload";

// What the server accepts (`TrainingLocationPhoto`). An iPhone turns its HEIC
// photos into JPEG by itself when only these are asked for.
export const PHOTO_TYPES = "image/jpeg,image/png,image/webp";
export const MAX_PHOTOS = 20;
export const MAX_CAPTION = 200;

export const uploadPhoto = (file: File, progress?: (fraction: number) => void, signal?: AbortSignal) =>
  sendFile(file, { hubId: null, usage: "venue_photo", progress: progress, signal });

export function photoProblem(error: unknown): string {
  const code = error instanceof ApiError ? error.code : null;
  if (code === "too_large") return "Cette photo dépasse 15 Mo.";
  if (code === "not_an_image") return "Ce fichier n'est pas une photo.";
  if (code === "too_many_photos") return `${MAX_PHOTOS} photos au plus par lieu.`;
  return "La photo n'est pas partie. Réessaie.";
}
