import { useEffect, useRef, useState, type FormEvent } from "react";
import { useBasculerOutil, useNommerOutil, useReglagesOutils, type Outil } from "../../api/hubReglages";
import { bouton, CadreReglages, carte, champ, etiquette, lienDiscret, raison, useAdminDuHub, useRefus } from "./CadreReglages";

// Les Outils des Réglages du hub, d'après l'écran v1 `/hub_settings/tools`.
// Deux gestes, qui ne valent pas pour la même chose : le NOM vaut pour les
// prochains projets ; la BASCULE vaut tout de suite, dans tout le hub, y compris
// dans les projets qui ont déjà l'outil. Rien n'est supprimé : réactiver ramène
// l'outil et son contenu. Un outil posé par un autre outil (palette, liste de
// participants) n'a pas de bascule, il reste renommable. Admins du hub.

const usage = (n: number) => (n === 0 ? "Aucun projet ne l'utilise" : n === 1 ? "1 projet l'utilise" : `${n} projets l'utilisent`);

export function Outils() {
  const admin = useAdminDuHub();
  const requete = useReglagesOutils(admin === true);
  const [annonce, setAnnonce] = useState("");

  return (
    <CadreReglages titre="Outils" ecran="outils" admin={admin} requete={requete}>
      {(d) => (
        <>
          <p role="status" className="m-0 font-bold text-encre empty:sr-only">
            {annonce}
          </p>
          <section aria-labelledby="outils-liste" className="flex flex-col gap-3">
            <h2 id="outils-liste" className="m-0 text-lg font-bold text-encre">
              Outils des projets <span className="font-normal text-texte-discret">({d.outils.length})</span>
            </h2>
            <p className="m-0 text-sm text-texte-discret">
              Un nouveau nom vaut pour les prochains projets. Désactiver un outil le retire tout de suite de tous les projets du hub, y compris ceux qui
              l'ont déjà, et il cesse d'être proposé à l'installation. Rien n'est supprimé : le réactiver le ramène avec son contenu.
            </p>
            <ul className="m-0 flex list-none flex-col gap-3 p-0">
              {d.outils.map((o) => (
                <LigneOutil key={o.cle} outil={o} annoncer={setAnnonce} />
              ))}
            </ul>
          </section>
        </>
      )}
    </CadreReglages>
  );
}

function LigneOutil({ outil, annoncer }: { outil: Outil; annoncer: (t: string) => void }) {
  const nommer = useNommerOutil();
  const basculer = useBasculerOutil();
  const [nom, setNom] = useState(outil.nom_personnalise ?? "");
  const [confirmer, setConfirmer] = useState(false);
  const question = useRef<HTMLParagraphElement>(null);
  const declencheur = useRef<HTMLButtonElement>(null);
  const idT = `outil-${outil.cle}-titre`;
  const idNom = `outil-${outil.cle}-nom`;
  const { poser: setErreur, message } = useRefus(`${idNom}-erreur`);
  // Après une bascule, la liste relue redonne le bouton (son libellé change) : le focus y revient.
  const [rendreFocus, setRendreFocus] = useState(0);
  useEffect(() => setNom(outil.nom_personnalise ?? ""), [outil.nom_personnalise]);
  useEffect(() => {
    if (confirmer) question.current?.focus();
  }, [confirmer]);
  useEffect(() => {
    if (rendreFocus) declencheur.current?.focus();
  }, [rendreFocus, outil.actif]);

  const enregistrer = (e: FormEvent) => {
    e.preventDefault();
    if (nommer.isPending) return;
    const n = nom.trim();
    if (n === (outil.nom_personnalise ?? "")) return;
    setErreur(null);
    annoncer("");
    nommer.mutate(
      { cle: outil.cle, name: n },
      {
        onSuccess: () => annoncer(n ? `Outil renommé en « ${n} » pour les prochains projets.` : `L'outil reprend son nom d'origine, « ${outil.nom_defaut} ».`),
        onError: (x) => setErreur(`Pas renommé : ${raison(x, "réessaie.")}`),
      },
    );
  };

  const lancerBascule = () => {
    if (basculer.isPending) return;
    const activer = !outil.actif;
    setErreur(null);
    annoncer("");
    basculer.mutate(
      { cle: outil.cle, enabled: activer },
      {
        onSuccess: () => {
          setConfirmer(false);
          annoncer(
            activer
              ? `« ${outil.nom} » est de nouveau actif dans ce hub.`
              : `« ${outil.nom} » est désactivé dans ce hub. Rien n'a été supprimé : le réactiver ramènera tout.`,
          );
          setRendreFocus((n) => n + 1);
        },
        onError: (x) => {
          setConfirmer(false);
          setErreur(`L'outil n'a pas changé d'état : ${raison(x, "réessaie.")}`);
        },
      },
    );
  };

  return (
    <li className={`${carte} flex flex-col gap-3 p-4 sm:p-5`} aria-labelledby={idT}>
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="flex min-w-0 flex-1 basis-48 flex-col">
          <h3 id={idT} className="m-0 break-words text-lg font-bold text-encre">
            {outil.nom}
          </h3>
          <span className="text-sm text-texte-discret">Par défaut : {outil.nom_defaut}</span>
          {outil.basculable && outil.projets !== null && <span className="text-sm text-encre-douce">{usage(outil.projets)}</span>}
        </div>
        {outil.basculable && (
          <div className="flex items-center gap-3">
            <span className={`text-sm font-bold ${outil.actif ? "text-ton-succes" : "text-ton-attention"}`}>{outil.actif ? "Actif" : "Désactivé"}</span>
            {!confirmer && (
              <button
                ref={declencheur}
                type="button"
                onClick={() => (outil.actif ? setConfirmer(true) : lancerBascule())}
                aria-disabled={basculer.isPending || undefined}
                aria-label={`${outil.actif ? "Désactiver" : "Réactiver"} ${outil.nom}`}
                className={`${bouton} ${outil.actif ? "border border-encre/10 text-encre hover:bg-survol-liste" : "bg-encre text-white"} aria-disabled:opacity-60`}
              >
                {outil.actif ? "Désactiver" : basculer.isPending ? "Réactivation…" : "Réactiver"}
              </button>
            )}
          </div>
        )}
      </div>
      {outil.basculable && outil.consequence && <p className="m-0 rounded-lg bg-tuile-ble px-3 py-2 text-sm text-ton-attention">{outil.consequence}</p>}
      {!outil.basculable && (
        <p className="m-0 text-sm text-texte-discret">Pas de bascule : cet outil se pose tout seul, à la demande d'un autre outil. Il reste renommable.</p>
      )}
      {confirmer && (
        <div className="flex flex-wrap items-center gap-3 rounded-xl bg-fond-vide p-3">
          <p ref={question} tabIndex={-1} className="m-0 basis-full text-sm font-bold text-encre focus:outline-none">
            Désactiver « {outil.nom} » dans tout le hub ? L'outil quitte les projets qui l'ont, sans rien perdre : tu pourras le réactiver.
          </p>
          <button type="button" onClick={lancerBascule} aria-disabled={basculer.isPending || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
            {basculer.isPending ? "Désactivation…" : "Désactiver l'outil"}
          </button>
          <button
            type="button"
            onClick={() => {
              setConfirmer(false);
              requestAnimationFrame(() => declencheur.current?.focus());
            }}
            className={lienDiscret}
          >
            Annuler
          </button>
        </div>
      )}
      <form onSubmit={enregistrer} noValidate className="flex flex-wrap items-end gap-3">
        <div className="flex min-w-0 flex-1 basis-56 flex-col gap-1">
          <label htmlFor={idNom} className={etiquette}>
            Nom pour les prochains projets
          </label>
          <input id={idNom} value={nom} onChange={(e) => setNom(e.target.value)} placeholder={outil.nom_defaut} aria-describedby={`${idNom}-aide`} className={champ} />
          <span id={`${idNom}-aide`} className="text-sm text-texte-discret">
            Vide, l'outil reprend son nom d'origine.
          </span>
        </div>
        <button
          type="submit"
          aria-disabled={nommer.isPending || undefined}
          aria-label={`Enregistrer le nom de ${outil.nom}`}
          className={`${bouton} border border-encre/10 text-prune hover:bg-survol-liste aria-disabled:opacity-60`}
        >
          {nommer.isPending ? "Envoi…" : "Enregistrer"}
        </button>
        {message}
      </form>
    </li>
  );
}
