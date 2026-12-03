import { useEffect, useRef, useState } from "react";
import { ApiError } from "../../api/client";
import { useDoublons, useFusionner, type GroupeDoublons } from "../../api/contactsFusion";
import { useMe } from "../../api/me";
import { bouton, carte, focus, Lien, pluriel, Vide } from "../academy/annuaire/Cadre";
import { Confirmation, EnTete, FicheResume, messageErreur, Refus } from "./FusionUi";

// v2 (C3) : les DOUBLONS de la lentille Contacts, d'après l'écran v1
// `/contacto/duplicates` : les groupes de fiches qui se ressemblent
// (`ContactDoublons`), la fiche à garder proposée (celle qui porte le plus),
// et la fusion d'un groupe en un geste. Une fiche rapprochée par erreur (un
// couple qui partage un téléphone) se décoche. La fusion est définitive : elle
// se confirme dans la page, et elle est tout ou rien.

const NBSP = " ";

export function Doublons() {
  const me = useMe();
  const lentille = me.data ? me.data.grants.includes("contacto") : null;
  const requete = useDoublons(lentille === true);
  const titre = useRef<HTMLHeadingElement>(null);
  const statut = useRef<HTMLParagraphElement>(null);
  const [annonce, setAnnonce] = useState("");
  const refuse = lentille === false || (requete.error instanceof ApiError && requete.error.status === 403);
  const d = requete.data;

  const annoncer = (texte: string) => {
    setAnnonce((a) => (a === texte ? `${texte}${NBSP}` : texte));
    // Le groupe fusionné disparaît : le focus va au message, jamais perdu.
    window.setTimeout(() => statut.current?.focus(), 0);
  };

  return (
    <div className="flex min-w-0 max-w-[1100px] flex-col gap-6">
      <EnTete
        titre="Doublons"
        titreRef={titre}
        sousTitre={d && !refuse ? (d.total === 0 ? "Aucun doublon repéré" : pluriel(d.total, "groupe de fiches qui se ressemblent", "groupes de fiches qui se ressemblent")) : undefined}
        actions={
          <Lien url="/app/contacts/fusion" className={`${bouton} border border-loam-900/20 text-loam-900`}>
            Fusionner deux fiches
          </Lien>
        }
      />

      <p
        ref={statut}
        tabIndex={-1}
        role="status"
        className={`m-0 rounded-2xl bg-lichen-100 px-4 py-3 text-sm font-semibold text-lichen-700 [overflow-wrap:anywhere] focus:outline-none ${annonce ? "" : "sr-only"}`}
        data-testid="doublons-annonce"
      >
        {annonce}
      </p>

      {refuse ? (
        <Refus />
      ) : requete.isPending ? (
        <p role="status" className="m-0 text-loam-600">
          Recherche des doublons…
        </p>
      ) : requete.isError && !d ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les doublons.</p>
          <button type="button" onClick={() => void requete.refetch().then(() => titre.current?.focus())} className={`${bouton} bg-brand-600 text-white`}>
            Réessayer
          </button>
        </div>
      ) : d ? (
        <>
          <p className="m-0 max-w-3xl text-sm leading-relaxed text-loam-700">
            Chaque groupe rassemble des fiches qui partagent une adresse, un nom (casse, accents et ordre ignorés), un téléphone, un numéro de TVA ou une
            raison sociale. Choisis la fiche à garder et coche celles à fusionner : leurs inscriptions, recettes, dépenses, ventes, factures, subsides,
            designs, rôles Academy, étiquettes, liens et commentaires passent sur la fiche gardée, ses champs vides sont complétés, puis elles sont supprimées. C'est définitif.
          </p>
          {d.groupes.length === 0 ? (
            <Vide titre="Aucun doublon" texte="Aucune fiche ne ressemble à une autre dans ce hub." />
          ) : (
            <ul className="m-0 flex list-none flex-col gap-4 p-0" data-testid="doublons-groupes">
              {d.groupes.map((g) => (
                <li key={g.cle}>
                  <Groupe g={g} onFusionne={annoncer} />
                </li>
              ))}
            </ul>
          )}
        </>
      ) : null}
    </div>
  );
}

function Groupe({ g, onFusionne }: { g: GroupeDoublons; onFusionne: (message: string) => void }) {
  const [garder, setGarder] = useState(g.proposee_id);
  const [absorber, setAbsorber] = useState<Set<number>>(() => new Set(g.fiches.filter((f) => f.id !== g.proposee_id).map((f) => f.id)));
  const [confirmer, setConfirmer] = useState(false);
  const [erreur, setErreur] = useState<{ texte: string; n: number } | null>(null);
  const fusionner = useFusionner();
  const declencheur = useRef<HTMLButtonElement>(null);
  const alerte = useRef<HTMLParagraphElement>(null);
  const titreId = `${g.cle}-titre`;
  const gardee = g.fiches.find((f) => f.id === garder)!;
  const cochees = g.fiches.filter((f) => f.id !== garder && absorber.has(f.id));

  useEffect(() => {
    if (erreur) alerte.current?.focus();
  }, [erreur]);

  const choisirGardee = (id: number) => {
    setGarder(id);
    setConfirmer(false);
    setAbsorber((avant) => {
      const s = new Set(avant);
      s.delete(id);
      return s;
    });
  };
  const basculer = (id: number) => {
    setConfirmer(false);
    setAbsorber((avant) => {
      const s = new Set(avant);
      if (s.has(id)) s.delete(id);
      else s.add(id);
      return s;
    });
  };
  const refuser = (texte: string) => setErreur((avant) => ({ texte, n: (avant?.n ?? 0) + 1 }));

  const lancer = () => {
    if (cochees.length === 0) return refuser("Coche au moins une fiche à fusionner.");
    setErreur(null);
    setConfirmer(true);
  };

  const valider = () => {
    fusionner.mutate(
      { garder_id: garder, absorber_ids: cochees.map((f) => f.id) },
      {
        onSuccess: (r) => onFusionne(r.message),
        onError: (e) => {
          setConfirmer(false);
          const ae = e instanceof ApiError ? e : null;
          refuser(messageErreur(ae?.code ?? null, (ae?.details as { error?: { message?: string } } | undefined)?.error?.message));
        },
      },
    );
  };

  return (
    <section aria-labelledby={titreId} className={`${carte} p-4 sm:p-5`} data-testid="groupe-doublons" data-groupe={g.cle}>
      <h2 id={titreId} className="m-0 text-lg font-black text-loam-900 [overflow-wrap:anywhere]">
        {g.fiches.map((f) => f.nom).join(", ")}
      </h2>
      <ul className="m-0 mt-2 flex list-none flex-wrap gap-2 p-0" aria-label="Pourquoi elles se ressemblent">
        {g.raisons.map((r) => (
          <li key={r.cle} className="rounded-full bg-loam-900/5 px-2.5 py-0.5 text-xs font-semibold text-loam-700">
            {r.libelle}
          </li>
        ))}
      </ul>

      <fieldset className="m-0 mt-3 border-0 p-0">
        <legend className="sr-only">Fiche à garder et fiches à fusionner</legend>
        <ul className="m-0 list-none divide-y divide-loam-900/5 p-0">
          {g.fiches.map((f) => {
            const gardeeIci = f.id === garder;
            return (
              <li key={f.id} className="flex flex-col gap-2 py-3 sm:flex-row sm:items-center sm:gap-4" data-testid="fiche-doublon" data-fiche-id={f.id}>
                <FicheResume fiche={f} />
                <div className="flex flex-wrap items-center gap-2 sm:flex-none">
                  <label className={`inline-flex min-h-11 cursor-pointer items-center gap-2 rounded-full border px-3 text-sm font-semibold ${gardeeIci ? "border-brand-600 bg-brand-50 text-brand-800" : "border-loam-900/15 text-loam-700"}`}>
                    <input type="radio" name={`garder-${g.cle}`} checked={gardeeIci} onChange={() => choisirGardee(f.id)} aria-label={`Garder ${f.nom}${f.id === g.proposee_id ? " (proposée)" : ""}`} className={`h-5 w-5 accent-brand-600 ${focus}`} />
                    Garder
                    {f.id === g.proposee_id && <span className="text-xs font-normal text-loam-600">{" (proposée)"}</span>}
                  </label>
                  {gardeeIci ? (
                    <span className="inline-flex min-h-11 items-center px-3 text-sm text-loam-600">absorbe les fiches cochées</span>
                  ) : (
                    <label className="inline-flex min-h-11 cursor-pointer items-center gap-2 rounded-full border border-loam-900/15 px-3 text-sm font-semibold text-loam-700">
                      <input type="checkbox" checked={absorber.has(f.id)} onChange={() => basculer(f.id)} aria-label={`Fusionner ${f.nom}`} className={`h-5 w-5 accent-danger-700 ${focus}`} />
                      Fusionner
                    </label>
                  )}
                </div>
              </li>
            );
          })}
        </ul>
      </fieldset>

      {erreur && (
        <p key={erreur.n} ref={alerte} tabIndex={-1} role="alert" className="m-0 mt-2 text-sm font-semibold text-danger-700 focus:outline-none" data-testid="groupe-erreur">
          {erreur.texte}
        </p>
      )}

      <div className="mt-3 flex flex-col items-stretch gap-3 sm:items-end">
        {confirmer ? (
          <Confirmation
            titre={`Fusionner ${pluriel(cochees.length, "fiche", "fiches")} dans « ${gardee.nom} » ?`}
            enCours={fusionner.isPending}
            onConfirmer={valider}
            onAnnuler={() => {
              setConfirmer(false);
              window.setTimeout(() => declencheur.current?.focus(), 0);
            }}
            testId={`confirmer-${g.cle}`}
          >
            <p className="m-0">
              {cochees.map((f) => `« ${f.nom} »`).join(", ")} {cochees.length > 1 ? "passeront" : "passera"} sur la fiche gardée, puis{" "}
              {cochees.length > 1 ? "seront supprimées" : "sera supprimée"}. C'est définitif.
            </p>
          </Confirmation>
        ) : (
          <button ref={declencheur} type="button" onClick={lancer} className={`${bouton} bg-encre text-white`} data-testid="groupe-fusionner">
            Fusionner le groupe
          </button>
        )}
      </div>
    </section>
  );
}
