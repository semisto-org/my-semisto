import type { ReactNode } from "react";
import type { UseQueryResult } from "@tanstack/react-query";
import { ApiError } from "../../../api/client";
import { Button } from "../../../ui/Button";
import { card as cardClass } from "../directory/Layout";

// What the venue screens without tabs say before they have their data: access
// reserved, not found, loading, failed.
export function Reserved<T>({ allowed, request, loading, failure, children }: { allowed: boolean | null; request: UseQueryResult<T>; loading: string; failure: string; children: (data: T) => ReactNode }) {
  const status = request.error instanceof ApiError ? request.error.status : null;
  const panel = (title: string, text: string) => (
    <div role="alert" className={`${cardClass} p-6`}>
      <h1 className="m-0 text-xl font-black text-encre">{title}</h1>
      <p className="mb-0 mt-2 text-encre-douce">{text}</p>
    </div>
  );
  if (allowed === false || status === 403) return panel("Accès réservé", "L'Academy est réservée aux personnes qui en ont l'accès dans ce hub. Demande-le à un·e admin du hub.");
  if (status === 404) return panel("Lieu introuvable", "Ce lieu n'est pas parmi les lieux de ce hub.");
  if (request.data !== undefined) return children(request.data);
  if (request.isError) {
    return (
      <div role="alert" className="flex flex-wrap items-center gap-3">
        <p className="m-0">{failure}</p>
        <Button onClick={() => void request.refetch()}>Réessayer</Button>
      </div>
    );
  }
  return (
    <p role="status" className="m-0 text-texte-discret">
      {loading}
    </p>
  );
}
