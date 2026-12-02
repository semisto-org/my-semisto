import { useEffect, useRef, useState, type FormEvent } from "react";
import { useSearchParams } from "react-router";
import { useAjouterLieu, useLieuxAcademy, type LieuAcademy, type LieuxAcademy } from "../../../api/academyLentille";
import { ApiError } from "../../../api/client";
import { bouton, carte, ChromeLentille, focus, Maillon } from "./Chrome";

// Academy › Réglages › Lieux, d'après l'écran v1 `/academio/locations` : la liste
// calme des lieux de formation du hub (nom, adresse et notes, type, places,
// hébergement), et « Ajouter un lieu » qui se déplie en tête de liste (nom,
// adresse, notes). `?new=1` l'ouvre à l'arrivée, comme en v1 (Annuaire › Lieux
// y mène). La fiche complète d'un lieu (édition, suppression) reste l'écran v1.

const pluriel = (n: number) => `${n} lieu${n > 1 ? "x" : ""}`;

export function Lieux() {
  const [params] = useSearchParams();
  const [ouvert, setOuvert] = useState(params.has("new"));
  const declencheur = useRef<HTMLButtonElement>(null);
  const [annonce, setAnnonce] = useState("");

  const fermer = (rendreFocus: boolean) => {
    setOuvert(false);
    if (rendreFocus) requestAnimationFrame(() => declencheur.current?.focus());
  };

  return (
    <ChromeLentille<LieuxAcademy>
      onglet="settings"
      sousOnglet="locations"
      rubrique={
        <>
          <Maillon>Réglages</Maillon>
          <Maillon courant>Lieux</Maillon>
        </>
      }
      requete={useLieuxAcademy}
      charger="Chargement des lieux…"
      echec="Impossible de charger les lieux."
      actions={() => (
        <button
          ref={declencheur}
          type="button"
          aria-expanded={ouvert}
          aria-controls="nouveau-lieu"
          onClick={() => (ouvert ? fermer(false) : setOuvert(true))}
          className={`${bouton} bg-encre text-white`}
        >
          Ajouter un lieu
        </button>
      )}
    >
      {(d) => (
        <>
          <p role="status" className="sr-only">
            {annonce}
          </p>
          {ouvert && (
            <NouveauLieu
              onAnnuler={() => fermer(true)}
              onAjoute={(nom) => {
                setAnnonce(`Lieu « ${nom} » ajouté.`);
                fermer(true);
              }}
            />
          )}
          {d.lieux.length === 0 ? (
            <div className={`${carte} flex flex-col items-start gap-3 p-6`}>
              <h2 className="m-0 text-xl font-black text-brand-800">Aucun lieu de formation</h2>
              <p className="m-0 text-loam-700">Ajoute les lieux où se déroulent tes formations pour les réutiliser.</p>
              {!ouvert && (
                <button type="button" onClick={() => setOuvert(true)} className={`${bouton} border border-loam-900/20 text-loam-900`}>
                  Ajouter un lieu
                </button>
              )}
            </div>
          ) : (
            <section aria-labelledby="titre-lieux" className="flex flex-col gap-2">
              <h2 id="titre-lieux" className="m-0 text-sm font-normal text-loam-600">
                {pluriel(d.lieux.length)}
              </h2>
              <ul className={`${carte} m-0 list-none overflow-hidden p-0`}>
                {d.lieux.map((l) => (
                  <Ligne key={l.id} lieu={l} />
                ))}
              </ul>
            </section>
          )}
        </>
      )}
    </ChromeLentille>
  );
}

function Ligne({ lieu: l }: { lieu: LieuAcademy }) {
  const secondaire = [l.adresse, l.description].filter(Boolean).join(" · ");
  return (
    <li className="flex flex-wrap items-center gap-x-4 gap-y-1 border-b border-loam-900/10 px-5 py-3 last:border-0">
      <div className="min-w-0 flex-1 basis-48">
        <a href={l.url} className={`inline-flex min-h-11 items-center font-bold text-loam-900 no-underline [overflow-wrap:anywhere] hover:text-brand-700 hover:underline ${focus}`}>
          {l.nom}
        </a>
        {secondaire && <p className="m-0 text-sm text-loam-600 [overflow-wrap:anywhere]">{secondaire}</p>}
      </div>
      {(l.type || l.capacite !== null || l.hebergement) && (
        <ul aria-label={`Fiche de ${l.nom}`} className="m-0 flex list-none flex-wrap items-center gap-1.5 p-0 text-xs text-loam-700">
          {l.type && <li className="rounded-full bg-loam-100 px-2 py-0.5">{l.type}</li>}
          {l.capacite !== null && <li className="rounded-full bg-loam-100 px-2 py-0.5">{`${l.capacite} places`}</li>}
          {l.hebergement && <li className="rounded-full bg-feuille-50 px-2 py-0.5 text-feuille-700">hébergement</li>}
        </ul>
      )}
    </li>
  );
}

function NouveauLieu({ onAnnuler, onAjoute }: { onAnnuler: () => void; onAjoute: (nom: string) => void }) {
  const ajouter = useAjouterLieu();
  const [nom, setNom] = useState("");
  const [adresse, setAdresse] = useState("");
  const [notes, setNotes] = useState("");
  const [erreur, setErreur] = useState<string | null>(null);
  const champNom = useRef<HTMLInputElement>(null);

  useEffect(() => champNom.current?.focus(), []);

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (ajouter.isPending) return;
    const texte = nom.trim();
    if (!texte) {
      setErreur("Donne un nom au lieu.");
      champNom.current?.focus();
      return;
    }
    setErreur(null);
    ajouter.mutate(
      { name: texte, address: adresse.trim(), description: notes.trim() },
      {
        onSuccess: () => onAjoute(texte),
        onError: (err) => {
          const messages = err instanceof ApiError ? (err.details as { error?: { messages?: string[] } }).error?.messages : undefined;
          setErreur(messages?.length ? messages.join(" ") : "Le lieu n'a pas pu être ajouté. Réessaie.");
          champNom.current?.focus();
        },
      },
    );
  };

  const champ = `min-h-11 w-full rounded-lg border border-loam-400 bg-white px-3 text-[15px] text-loam-900 placeholder:text-loam-500 ${focus}`;
  return (
    <section id="nouveau-lieu" aria-labelledby="titre-nouveau-lieu" className={`${carte} p-5`}>
      <h2 id="titre-nouveau-lieu" className="m-0 text-xl font-black text-brand-800">
        Ajouter un lieu
      </h2>
      <form
        onSubmit={envoyer}
        onKeyDown={(e) => {
          if (e.key === "Escape") {
            e.preventDefault();
            onAnnuler();
          }
        }}
        noValidate
        className="mt-4 flex flex-col gap-4"
      >
        <div className="grid gap-4 sm:grid-cols-3">
          <label className="flex min-w-0 flex-col gap-1 text-sm font-bold text-loam-700">
            Nom
            <input
              ref={champNom}
              value={nom}
              onChange={(e) => setNom(e.target.value)}
              required
              aria-invalid={erreur !== null}
              aria-describedby={erreur ? "erreur-lieu" : undefined}
              placeholder="Ferme des 4 Sources"
              autoComplete="off"
              className={`${champ} font-normal`}
            />
          </label>
          <label className="flex min-w-0 flex-col gap-1 text-sm font-bold text-loam-700">
            Adresse
            <input value={adresse} onChange={(e) => setAdresse(e.target.value)} autoComplete="off" className={`${champ} font-normal`} />
          </label>
          <label className="flex min-w-0 flex-col gap-1 text-sm font-bold text-loam-700">
            Notes
            <input value={notes} onChange={(e) => setNotes(e.target.value)} autoComplete="off" className={`${champ} font-normal`} />
          </label>
        </div>
        {erreur && (
          <p id="erreur-lieu" role="alert" className="m-0 text-sm text-danger-700">
            {erreur}
          </p>
        )}
        <div className="flex flex-wrap gap-2">
          <button type="submit" aria-disabled={ajouter.isPending} className={`${bouton} bg-brand-600 text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
            Ajouter le lieu
          </button>
          <button type="button" onClick={onAnnuler} className={`${bouton} border border-loam-900/15 bg-white text-loam-700`}>
            Annuler
          </button>
        </div>
      </form>
    </section>
  );
}
