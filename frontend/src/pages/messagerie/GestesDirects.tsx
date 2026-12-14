import { useRef, useState, type ChangeEvent } from "react";
import { useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import { envoyerFichier, tailleLisible } from "../../api/envoiDirect";
import { useCouverture, useFichiersDirect, type Conversation, type FichierDeConversation } from "../../api/messagerie";
import { dateLongue, jourDe } from "../../lib/dates";
import { lienFil, lienVersMessage } from "./Fil";
import { Dialogue } from "./Gestion";

// Les derniers gestes v1 d'un message direct (`pings/show`, `pings/files`) :
// l'image de couverture d'un groupe, et « Voir tous les fichiers ».

// Gestion importe ce fichier : rien de lui n'est lu au chargement du module
// (seulement au rendu), sinon le paquet de production tombe sur un cycle.
const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const bouton = `inline-flex min-h-11 items-center justify-center rounded-full px-4 text-[15px] font-bold ${focus}`;
// Ce que la v1 sait réduire en visage (`variant`), donc ce que le serveur accepte.
const IMAGES = "image/png,image/jpeg,image/gif,image/webp";

// ── L'image de couverture d'un groupe ──────────────────────────────────────
// Comme la v1 (#890) : choisir l'image l'applique aussitôt, sans second bouton.
export function DialogueCouverture({ hubId, c, dire, fermer }: { hubId: number | null; c: Conversation; dire: (p: string) => void; fermer: () => void }) {
  const couverture = useCouverture(hubId, c.id);
  const [envoi, setEnvoi] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const champ = useRef<HTMLInputElement>(null);
  const occupe = envoi || couverture.isPending;

  const choisir = async (e: ChangeEvent<HTMLInputElement>) => {
    const fichier = e.target.files?.[0];
    e.target.value = "";
    if (!fichier || occupe) return;
    if (!IMAGES.split(",").includes(fichier.type)) return setErreur("Choisis une image JPEG, PNG, GIF ou WebP.");
    setErreur(null);
    setEnvoi(true);
    try {
      const signedId = await envoyerFichier(fichier, { hubId });
      await couverture.mutateAsync(signedId);
      dire(c.couverture ? "Image de couverture changée." : "Image de couverture posée.");
      fermer();
    } catch (x) {
      const code = x instanceof ApiError ? x.code : "";
      setErreur(
        code === "not_an_image" ? "Choisis une image JPEG, PNG, GIF ou WebP." : code === "too_large" ? "Cette image dépasse 100 Mo." : "L'image n'a pas pu être posée. Réessaie.",
      );
      champ.current?.focus();
    } finally {
      setEnvoi(false);
    }
  };

  const retirer = () => {
    if (occupe || !window.confirm("Retirer l'image de couverture de cette conversation ?")) return;
    couverture.mutate(null, {
      onSuccess: () => {
        dire("Image de couverture retirée.");
        fermer();
      },
      onError: () => setErreur("L'image n'a pas pu être retirée. Réessaie."),
    });
  };

  return (
    <Dialogue titre="Image de couverture" fermer={fermer}>
      {c.couverture ? (
        <img src={c.couverture} alt="Image de couverture actuelle" className="h-24 w-24 self-center rounded-full object-cover" />
      ) : (
        <p className="m-0 text-encre-douce">Ce groupe n'a pas encore d'image.</p>
      )}
      <p className="m-0 text-sm text-texte-discret" id={`aide-couverture-${c.id}`}>
        L'image qui représente cette conversation dans la liste des messages. Choisir un fichier l'applique aussitôt.
      </p>
      <label className={`${bouton} cursor-pointer bg-encre text-white has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-prune ${occupe ? "opacity-60" : ""}`}>
        {envoi ? "Envoi de l'image…" : c.couverture ? "Choisir une autre image" : "Choisir une image"}
        <input
          ref={champ}
          type="file"
          accept={IMAGES}
          onChange={choisir}
          aria-disabled={occupe}
          aria-describedby={`aide-couverture-${c.id}`}
          className="sr-only"
        />
      </label>
      <p role="status" className="sr-only">
        {envoi ? "Envoi de l'image…" : ""}
      </p>
      {erreur && (
        <p role="alert" className="m-0 text-sm font-bold text-ton-attention">
          {erreur}
        </p>
      )}
      {c.couverture && (
        <button type="button" onClick={retirer} aria-disabled={occupe} className={`${bouton} text-ton-attention underline aria-disabled:opacity-60`}>
          Retirer la couverture
        </button>
      )}
    </Dialogue>
  );
}

// ── « Voir tous les fichiers » ─────────────────────────────────────────────
export function DialogueFichiers({ hubId, c, fermer }: { hubId: number | null; c: Conversation; fermer: () => void }) {
  const fichiers = useFichiersDirect(hubId, c.id);
  const naviguer = useNavigate();
  const sansRetour = useRef(false);
  const voir = (f: FichierDeConversation) => {
    sansRetour.current = true;
    fermer();
    naviguer(f.dans_le_flux || !f.fil_racine_id ? lienVersMessage("direct", c.id, f.message_id, hubId) : lienFil("direct", c.id, f.fil_racine_id, hubId, `message=${f.message_id}`));
  };
  const liste = fichiers.data?.fichiers ?? [];

  return (
    <Dialogue titre="Fichiers de la conversation" fermer={fermer} sansRetour={sansRetour}>
      {fichiers.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des fichiers…
        </p>
      ) : fichiers.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les fichiers.</p>
          <button type="button" onClick={() => void fichiers.refetch()} className={`${bouton} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : liste.length === 0 ? (
        <p role="status" className="m-0 text-texte-discret">
          Aucun fichier posté ici.
        </p>
      ) : (
        <>
          <p role="status" className="m-0 text-sm text-texte-discret">
            {liste.length === 1 ? "1 fichier, le plus récent d'abord." : `${liste.length} fichiers, le plus récent d'abord.`}
          </p>
          <ul className="m-0 flex list-none flex-col gap-2 p-0">
            {liste.map((f) => (
              <li key={f.id} className="flex flex-wrap items-center gap-x-3 gap-y-1 rounded-xl border border-encre/10 p-2">
                {f.genre === "image" ? (
                  <img src={f.url} alt="" loading="lazy" className="h-14 w-14 flex-none rounded-lg object-cover" />
                ) : (
                  <span aria-hidden="true" className="flex h-14 w-14 flex-none items-center justify-center rounded-lg bg-tuile-lavande text-xs font-bold text-encre-douce">
                    {f.genre === "pdf" ? "PDF" : "📎"}
                  </span>
                )}
                <div className="flex min-w-0 flex-1 basis-40 flex-col">
                  <a href={f.telechargement} download={f.nom} className={`min-h-11 content-center font-bold text-prune underline [overflow-wrap:anywhere] ${focus}`}>
                    {f.nom}
                    <span className="sr-only">, télécharger</span>
                  </a>
                  <span className="text-xs text-texte-discret [overflow-wrap:anywhere]">
                    {[f.auteur?.name, dateLongue(jourDe(f.created_at)), tailleLisible(f.taille)].filter(Boolean).join(" · ")}
                  </span>
                </div>
                <button type="button" onClick={() => voir(f)} aria-label={`Voir le message de ${f.nom}`} className={`${bouton} ml-auto flex-none px-2 text-sm text-prune underline`}>
                  Voir le message
                </button>
              </li>
            ))}
          </ul>
        </>
      )}
    </Dialogue>
  );
}
