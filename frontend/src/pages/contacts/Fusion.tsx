import { useEffect, useRef, useState } from "react";
import { Link, useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import { useComparaison, useFusionner, type Comparaison, type FicheFusion, type ResultatFusion } from "../../api/contactsFusion";
import { useMe } from "../../api/me";
import { bouton, carte, focus, Lien, pluriel, Vide } from "../academy/annuaire/Cadre";
import { Recherche, useFiltres } from "../academy/annuaire/Filtres";
import { Confirmation, EnTete, FicheResume, messageErreur, Refus } from "./FusionUi";

// v2 (C3) : FUSIONNER DEUX FICHES, d'après l'écran v1 `/contacto/merges/new`.
// D'abord la fiche à fusionner (recherche) ; puis la fiche à garder, les
// doublons repérés d'abord, les autres fiches du même type ensuite (recherche).
// Chaque fiche montre ses coordonnées, sa date et ce qu'elle porte. La fusion
// est définitive : elle se confirme dans la page.

export function Fusion() {
  const me = useMe();
  const lentille = me.data ? me.data.grants.includes("contacto") : null;
  const { params, poser } = useFiltres();
  const contactId = params.get("contact_id");
  const q = params.get("q") ?? "";
  const [fait, setFait] = useState<ResultatFusion | null>(null);
  const requete = useComparaison(contactId, q, lentille === true && fait === null);
  const titre = useRef<HTMLHeadingElement>(null);
  const refuse = lentille === false || (requete.error instanceof ApiError && requete.error.status === 403);
  const introuvable = requete.error instanceof ApiError && requete.error.status === 404;
  const d = requete.data;
  const naviguer = useNavigate();
  // Changer d'étape (choisir la fiche en double, ou en changer) ne doit pas
  // laisser le focus sur BODY : une fois les nouvelles données arrivées, il va
  // au titre de l'étape, ce qui l'annonce.
  const precedent = useRef(contactId);
  const pret = (d && !requete.isPlaceholderData) || introuvable;
  useEffect(() => {
    if (precedent.current === contactId || !pret) return;
    precedent.current = contactId;
    const cible = introuvable ? "fusion-introuvable" : d?.perdant ? "perdant-titre" : null;
    (cible ? document.getElementById(cible) : titre.current)?.focus();
  }, [contactId, pret, introuvable, d]);

  return (
    <div className="flex min-w-0 max-w-[1100px] flex-col gap-6">
      <EnTete
        titre="Fusionner des contacts"
        titreRef={titre}
        sousTitre={
          contactId
            ? "Choisis la fiche à garder : celle-ci y sera fusionnée, puis supprimée."
            : "Choisis d'abord la fiche en double, celle qui disparaîtra."
        }
      />

      {refuse ? (
        <Refus />
      ) : fait ? (
        <Fait
          r={fait}
          onAutre={() => {
            setFait(null);
            naviguer("/contacts/fusion");
            window.setTimeout(() => titre.current?.focus(), 0);
          }}
        />
      ) : introuvable ? (
        <div role="alert" className={`${carte} p-6`}>
          <h2 id="fusion-introuvable" tabIndex={-1} className="m-0 text-xl font-black text-loam-900 focus:outline-none">
            Fiche introuvable
          </h2>
          <p className="mb-3 mt-2 text-loam-700">Cette fiche n'existe pas, ou plus, dans ce hub.</p>
          <Link to="/contacts/fusion" className={`${bouton} border border-loam-900/20 text-loam-900`}>
            Choisir une autre fiche
          </Link>
        </div>
      ) : requete.isPending ? (
        <p role="status" className="m-0 text-loam-600">
          Chargement des fiches…
        </p>
      ) : requete.isError && !d ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les fiches.</p>
          <button type="button" onClick={() => void requete.refetch().then(() => titre.current?.focus())} className={`${bouton} bg-brand-600 text-white`}>
            Réessayer
          </button>
        </div>
      ) : d ? (
        <>
          {d.groupes_doublons > 0 && !d.perdant && (
            <Link
              to="/contacts/doublons"
              className={`flex min-h-11 items-center gap-3 rounded-2xl border border-brand-200 px-4 py-3 text-sm font-semibold text-brand-800 no-underline hover:border-brand-400 ${focus}`}
              data-testid="fusion-vers-doublons"
            >
              {d.groupes_doublons === 1
                ? "1 groupe de doublons repéré : le fusionner en un geste, avec toutes les infos côte à côte"
                : `${d.groupes_doublons} groupes de doublons repérés : les fusionner groupe par groupe, avec toutes les infos côte à côte`}
            </Link>
          )}
          {d.perdant ? (
            <Comparer d={d} onFait={setFait} poser={poser} chargement={requete.isPlaceholderData} />
          ) : (
            <Choisir d={d} poser={poser} params={params} chargement={requete.isPlaceholderData} />
          )}
        </>
      ) : null}
    </div>
  );
}

function Fait({ r, onAutre }: { r: ResultatFusion; onAutre: () => void }) {
  const message = useRef<HTMLParagraphElement>(null);
  useEffect(() => message.current?.focus(), []);
  return (
    <div className={`${carte} flex flex-col gap-3 p-6`}>
      <p ref={message} tabIndex={-1} role="status" className="m-0 font-semibold text-lichen-700 [overflow-wrap:anywhere] focus:outline-none" data-testid="fusion-faite">
        {r.message}
      </p>
      <FicheResume fiche={r.gardee} />
      <div className="flex flex-wrap gap-2">
        <Lien url={r.gardee.url} className={`${bouton} bg-encre text-white`}>
          Ouvrir la fiche gardée
        </Lien>
        <button type="button" onClick={onAutre} className={`${bouton} border border-loam-900/20 text-loam-900`} data-testid="fusion-autre">
          Fusionner d'autres fiches
        </button>
      </div>
    </div>
  );
}

// Premier temps : la fiche en double. Un lien par fiche, la recherche affine.
function Choisir({ d, poser, params, chargement }: { d: Comparaison; poser: (c: string, v: string) => void; params: URLSearchParams; chargement: boolean }) {
  const vers = (id: number) => {
    const p = new URLSearchParams(params);
    p.delete("q");
    p.set("contact_id", String(id));
    return `?${p.toString()}`;
  };
  return (
    <>
      <div className="flex flex-col gap-2">
        <Recherche onChercher={(v) => poser("q", v)} testId="fusion-recherche" />
        <p role="status" aria-busy={chargement} className="m-0 text-sm text-loam-600" data-testid="fusion-compte">
          {d.total > d.candidats.length
            ? `Les ${d.candidats.length} premières fiches sur ${d.total} : affine la recherche.`
            : pluriel(d.total, "fiche", "fiches", "Aucune fiche")}
        </p>
      </div>
      {d.candidats.length === 0 ? (
        <Vide titre="Aucun contact" texte={d.q ? `Aucune fiche ne correspond à « ${d.q} ».` : "Aucune fiche à fusionner dans ce hub."} />
      ) : (
        <ul className="m-0 grid list-none gap-3 p-0 [grid-template-columns:repeat(auto-fill,minmax(min(100%,320px),1fr))]" aria-label="Fiche en double">
          {d.candidats.map((f) => (
            <li key={f.id}>
              <Link
                to={vers(f.id)}
                className={`${carte} flex min-h-11 items-center gap-3 px-4 py-3 text-loam-900 no-underline hover:shadow-md ${focus}`}
                data-testid="fusion-candidat"
              >
                <FicheResume fiche={f} lien={false} />
                <span className="sr-only">: la fusionner dans une autre fiche</span>
              </Link>
            </li>
          ))}
        </ul>
      )}
    </>
  );
}

// Second temps : la fiche à garder, puis la confirmation.
function Comparer({ d, onFait, poser, chargement }: { d: Comparaison; onFait: (r: ResultatFusion) => void; poser: (c: string, v: string) => void; chargement: boolean }) {
  const perdant = d.perdant!;
  const [gagnant, setGagnant] = useState<number | null>(d.suggestions[0]?.id ?? null);
  const [confirmer, setConfirmer] = useState(false);
  const [erreur, setErreur] = useState<{ texte: string; n: number } | null>(null);
  const fusionner = useFusionner();
  const declencheur = useRef<HTMLButtonElement>(null);
  const alerte = useRef<HTMLParagraphElement>(null);
  const [connues, setConnues] = useState<Record<number, FicheFusion>>({});
  useEffect(() => {
    setConnues((avant) => {
      const s = { ...avant };
      [...d.suggestions, ...d.candidats].forEach((f) => (s[f.id] = f));
      return s;
    });
  }, [d]);
  useEffect(() => {
    if (erreur) alerte.current?.focus();
  }, [erreur]);
  const choisie = gagnant ? connues[gagnant] : undefined;
  const refuser = (texte: string) => setErreur((avant) => ({ texte, n: (avant?.n ?? 0) + 1 }));
  const t = perdant.transfert;

  const valider = () => {
    if (!gagnant) return;
    fusionner.mutate(
      { garder_id: gagnant, absorber_ids: [perdant.id] },
      {
        onSuccess: onFait,
        onError: (e) => {
          setConfirmer(false);
          const ae = e instanceof ApiError ? e : null;
          refuser(messageErreur(ae?.code ?? null, (ae?.details as { error?: { message?: string } } | undefined)?.error?.message));
        },
      },
    );
  };

  const option = (f: FicheFusion) => (
    <li key={f.id}>
      <label className={`flex min-h-11 cursor-pointer items-start gap-3 rounded-2xl border px-4 py-3 ${gagnant === f.id ? "border-brand-600 bg-brand-50" : "border-loam-900/15 bg-white"}`}>
        <input
          type="radio"
          name="gagnant"
          checked={gagnant === f.id}
          onChange={() => {
            setGagnant(f.id);
            setConfirmer(false);
            setErreur(null);
          }}
          className={`mt-3 h-5 w-5 flex-none accent-brand-600 ${focus}`}
          data-testid="fusion-gagnant"
        />
        <FicheResume fiche={f} lien={false} />
      </label>
    </li>
  );

  return (
    <>
      <section aria-labelledby="perdant-titre" className="rounded-[22px] border-2 border-danger-500/30 bg-danger-50 p-4 sm:p-5" data-testid="fusion-perdant">
        <h2 id="perdant-titre" tabIndex={-1} className="m-0 text-xs font-bold uppercase tracking-wider text-danger-700 focus:outline-none">
          Fiche fusionnée puis supprimée : <span className="normal-case [overflow-wrap:anywhere]">{perdant.nom}</span>
        </h2>
        <div className="mt-2 flex">
          <FicheResume fiche={perdant} />
        </div>
        <ul className="m-0 mt-2 list-none p-0 text-sm text-loam-800">
          <li>{pluriel(t.inscriptions, "inscription passe", "inscriptions passent", "Aucune inscription à reprendre")}{t.inscriptions ? " sur la fiche gardée" : ""}</li>
          <li>{pluriel(t.etiquettes, "étiquette passe", "étiquettes passent", "Aucune étiquette à reprendre")}{t.etiquettes ? " sur la fiche gardée" : ""}</li>
          <li>{pluriel(t.liens, "lien passe", "liens passent", "Aucun lien à reprendre")}{t.liens ? " sur la fiche gardée" : ""}</li>
        </ul>
        <p className="mb-0 mt-2 text-sm text-loam-700">
          Ses recettes, dépenses, ventes, factures, subsides, designs, rôles Academy et commentaires suivent aussi. Une adresse, un téléphone ou un membre différents passent aux notes de la fiche gardée.
        </p>
        <Link to="/contacts/fusion" className={`mt-2 inline-flex min-h-11 items-center text-sm font-semibold text-brand-700 underline underline-offset-2 ${focus}`}>
          Choisir une autre fiche à fusionner
        </Link>
      </section>

      <fieldset className="m-0 flex min-w-0 flex-col gap-4 border-0 p-0">
        <legend className="mb-2 text-lg font-black text-loam-900">Fiche à garder</legend>
        {d.suggestions.length > 0 && (
          <div>
            <h3 className="m-0 mb-2 text-xs font-bold uppercase tracking-wider text-loam-600">Doublons probables</h3>
            <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="fusion-suggestions">
              {d.suggestions.map(option)}
            </ul>
          </div>
        )}
        <div className="flex flex-col gap-2">
          <h3 className="m-0 text-xs font-bold uppercase tracking-wider text-loam-600">{d.suggestions.length > 0 ? "Ou une autre fiche" : "Les fiches du même type"}</h3>
          <Recherche onChercher={(v) => poser("q", v)} testId="fusion-recherche" />
          <p role="status" aria-busy={chargement} className="m-0 text-sm text-loam-600">
            {d.total > d.candidats.length ? `Les ${d.candidats.length} premières fiches sur ${d.total} : affine la recherche.` : pluriel(d.total, "fiche", "fiches", "Aucune autre fiche")}
          </p>
          {d.candidats.length > 0 && (
            <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="fusion-candidats">
              {d.candidats.map(option)}
            </ul>
          )}
        </div>
      </fieldset>

      {erreur && (
        <p key={erreur.n} ref={alerte} tabIndex={-1} role="alert" className="m-0 text-sm font-semibold text-danger-700 focus:outline-none" data-testid="fusion-erreur">
          {erreur.texte}
        </p>
      )}

      <div className="flex flex-col items-stretch gap-3 sm:items-end">
        {confirmer && choisie ? (
          <Confirmation
            titre={`Fusionner « ${perdant.nom} » dans « ${choisie.nom} » ?`}
            enCours={fusionner.isPending}
            onConfirmer={valider}
            onAnnuler={() => {
              setConfirmer(false);
              window.setTimeout(() => declencheur.current?.focus(), 0);
            }}
            testId="confirmer-fusion"
          >
            <p className="m-0">« {perdant.nom} » passera sur « {choisie.nom} », puis sera supprimée. C'est définitif.</p>
          </Confirmation>
        ) : (
          <button
            ref={declencheur}
            type="button"
            onClick={() => {
              if (!choisie) return refuser("Choisis la fiche à garder.");
              setErreur(null);
              setConfirmer(true);
            }}
            className={`${bouton} bg-encre text-white`}
            data-testid="fusion-lancer"
          >
            Fusionner
          </button>
        )}
      </div>
    </>
  );
}
