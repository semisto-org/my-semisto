import { useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../../api/client";
import { useEnregistrerCodePromo, useFicheCodePromo, useSupprimerCodePromo, type FicheCodePromo } from "../../../api/academyIdees";
import { ChampRechercheMultiple } from "../nouvelle/ChampRecherche";
import { bouton, carte, ChromeLentille, focus, Maillon } from "../lentille/Chrome";

// Academy › Réglages › Codes promo › créer un code ou le modifier, d'après l'écran
// v1 `/academio/promo_codes/:id/edit` : le code, son libellé, la façon de réduire
// (prix final, pourcentage ou montant retiré), les activités où il s'applique
// (toutes si aucune n'est choisie), la validité, le plafond d'utilisations et
// l'état. Tout s'enregistre d'un bouton (POST ou PATCH /academio/promo_codes) et
// ramène à la liste, qui annonce l'enregistrement. Un code déjà servi ne se supprime
// pas (les inscriptions le citent) : on le désactive.

const LISTE = "/academy/reglages/codes-promo";
const champ = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre aria-[invalid=true]:border-alerte ${focus}`;
const etiquette = "text-sm font-bold text-encre";
const aide = "m-0 text-xs text-texte-discret";

type Genre = "percent" | "amount" | "price";
const GENRES: { cle: Genre; libelle: string }[] = [
  { cle: "price", libelle: "Prix final" },
  { cle: "percent", libelle: "Pourcentage de réduction" },
  { cle: "amount", libelle: "Montant retiré" },
];

export function CodePromoFiche() {
  const parametre = useParams().id;
  const id = parametre === undefined ? null : Number(parametre);

  return (
    <ChromeLentille<FicheCodePromo>
      onglet="settings"
      sousOnglet="promo_codes"
      rubrique={
        <>
          <Maillon>Réglages</Maillon>
          <Maillon url={`/app${LISTE}`}>Codes promo</Maillon>
          <Maillon courant>{id === null ? "Nouveau code" : "Modifier le code"}</Maillon>
        </>
      }
      // eslint-disable-next-line react-hooks/rules-of-hooks
      requete={(active) => useFicheCodePromo(id, active)}
      charger="Chargement du code…"
      echec="Impossible de charger le code."
      introuvable="Ce code n'est pas parmi les codes promo de ce hub."
    >
      {(d) => (
        <>
          <h2 className="m-0 break-words font-mono text-[clamp(1.6rem,4vw,2.2rem)] font-black leading-tight text-encre">{d.code ? d.code.code : "Nouveau code promo"}</h2>
          <Formulaire key={d.code?.id ?? "nouveau"} d={d} />
          {d.code && <Suppression d={d} />}
        </>
      )}
    </ChromeLentille>
  );
}

function Champ({ id, libelle, indice, erreur, children }: { id: string; libelle: string; indice?: string; erreur?: string; children: ReactNode }) {
  return (
    <div className="flex min-w-0 flex-col gap-1">
      <label htmlFor={id} className={etiquette}>
        {libelle}
      </label>
      {children}
      {indice && (
        <p id={`${id}-aide`} className={aide}>
          {indice}
        </p>
      )}
      {erreur && (
        <p id={`${id}-erreur`} className="m-0 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
    </div>
  );
}

const entier = (s: string) => /^\d+$/.test(s.trim());
const montant = (s: string) => /^\d+([.,]\d{1,2})?$/.test(s.trim());

function Formulaire({ d }: { d: FicheCodePromo }) {
  const c = d.code;
  const [code, setCode] = useState(c?.code ?? "");
  const [libelle, setLibelle] = useState(c?.libelle ?? "");
  const [genre, setGenre] = useState<Genre>(c?.genre ?? "price");
  const [pourcentage, setPourcentage] = useState(c?.pourcentage ?? "");
  const [euros, setEuros] = useState(c ? (c.genre === "price" ? c.prix_cible : c.montant_retire) : "");
  const [activites, setActivites] = useState<number[]>(c?.activites ?? []);
  const [du, setDu] = useState(c?.du ?? "");
  const [au, setAu] = useState(c?.au ?? "");
  const [plafond, setPlafond] = useState(c?.max_utilisations ?? "");
  const [actif, setActif] = useState(c ? c.actif : true);
  const [erreursChamps, setErreursChamps] = useState<Record<string, string>>({});
  const [erreurs, setErreurs] = useState<string[]>([]);
  const refs = useRef<Record<string, HTMLInputElement | null>>({});
  const refErreurs = useRef<HTMLDivElement>(null);
  const enregistrer = useEnregistrerCodePromo(c?.id ?? null);
  const navigate = useNavigate();

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (enregistrer.isPending) return;
    setErreurs([]);
    const fautes: [string, string][] = [];
    if (!code.trim()) fautes.push(["code", "Donne un code, par exemple PRINTEMPS25."]);
    if (genre === "percent" && !(entier(pourcentage) && Number(pourcentage) >= 1 && Number(pourcentage) <= 100))
      fautes.push(["pourcentage", "Le pourcentage est un nombre entier entre 1 et 100."]);
    if (genre !== "percent" && !montant(euros)) fautes.push(["euros", genre === "price" ? "Le prix final est un montant en euros, par exemple 790 ou 790,50." : "Le montant retiré est un montant en euros, par exemple 50 ou 50,50."]);
    if (plafond.trim() && !entier(plafond)) fautes.push(["plafond", "Le plafond est un nombre entier d'utilisations."]);
    if (du && au && au < du) fautes.push(["au", "La fin ne peut pas précéder le début."]);
    setErreursChamps(Object.fromEntries(fautes));
    // Le focus va au premier champ fautif, dans l'ordre de l'écran.
    if (fautes.length) return refs.current[fautes[0]![0]]?.focus();
    enregistrer.mutate(
      {
        code: code.trim(),
        label: libelle.trim(),
        discount_kind: genre,
        percent_off: genre === "percent" ? pourcentage.trim() : "",
        amount_euros: genre === "percent" ? "" : euros.trim(),
        starts_on: du,
        ends_on: au,
        max_uses: plafond.trim(),
        active: actif,
        activity_ids: activites,
      },
      {
        onSuccess: () => navigate(LISTE, { state: { annonce: c ? "Code promo mis à jour." : "Code promo créé." } }),
        onError: (err) => {
          const messages = err instanceof ApiError ? (err.details as { error?: { messages?: string[] } }).error?.messages : undefined;
          setErreurs(messages?.length ? messages : ["L'enregistrement n'a pas abouti. Ce que tu as saisi est gardé, réessaie."]);
          window.requestAnimationFrame(() => refErreurs.current?.focus());
        },
      },
    );
  };

  const decrit = (id: string, indice: boolean) => [indice && `${id}-aide`, erreursChamps[id.replace("code-", "")] && `${id}-erreur`].filter(Boolean).join(" ") || undefined;
  const invalide = (cle: string) => (erreursChamps[cle] ? true : undefined);
  const efface = (cle: string) => setErreursChamps((e) => ({ ...e, [cle]: "" }));

  return (
    <form onSubmit={envoyer} noValidate aria-label={c ? "Modifier le code promo" : "Nouveau code promo"} className={`${carte} flex max-w-2xl flex-col gap-5 p-4 sm:p-6`}>
      {erreurs.length > 0 && (
        <div ref={refErreurs} tabIndex={-1} role="alert" className={`rounded-lg border border-alerte/30 bg-tuile-rose p-3 text-sm text-ton-erreur ${focus}`}>
          <p className="m-0 font-bold">Le code n'est pas enregistré.</p>
          <ul className="m-0 mt-1 pl-5">
            {erreurs.map((m) => (
              <li key={m}>{m}</li>
            ))}
          </ul>
        </div>
      )}

      <div className="grid gap-4 sm:grid-cols-2">
        <Champ id="code-code" libelle="Code" erreur={erreursChamps.code || undefined}>
          <input
            ref={(el) => {
              refs.current.code = el;
            }}
            id="code-code"
            value={code}
            onChange={(e) => {
              setCode(e.target.value);
              efface("code");
            }}
            required
            aria-required="true"
            aria-invalid={invalide("code")}
            aria-describedby={decrit("code-code", false)}
            autoComplete="off"
            className={`${champ} font-mono uppercase`}
          />
        </Champ>
        <Champ id="code-libelle" libelle="Libellé" indice="Pour s'y retrouver ; jamais montré au public.">
          <input id="code-libelle" value={libelle} onChange={(e) => setLibelle(e.target.value)} aria-describedby="code-libelle-aide" autoComplete="off" className={champ} />
        </Champ>
      </div>

      <fieldset className="m-0 flex min-w-0 flex-col gap-1 border-0 p-0">
        <legend className={`${etiquette} mb-1 p-0`}>Ce que le code fait</legend>
        <div className="flex flex-wrap gap-x-5">
          {GENRES.map((g) => (
            <label key={g.cle} htmlFor={`code-genre-${g.cle}`} className="inline-flex min-h-11 cursor-pointer items-center gap-2 text-[15px] text-encre">
              <input id={`code-genre-${g.cle}`} type="radio" name="genre" checked={genre === g.cle} onChange={() => setGenre(g.cle)} className={`h-5 w-5 ${focus}`} />
              {g.libelle}
            </label>
          ))}
        </div>
      </fieldset>

      {genre === "percent" ? (
        <Champ id="code-pourcentage" libelle="Pourcentage" indice="Entier, de 1 à 100." erreur={erreursChamps.pourcentage || undefined}>
          <input
            ref={(el) => {
              refs.current.pourcentage = el;
            }}
            id="code-pourcentage"
            inputMode="numeric"
            value={pourcentage}
            onChange={(e) => {
              setPourcentage(e.target.value);
              efface("pourcentage");
            }}
            aria-invalid={invalide("pourcentage")}
            aria-describedby={decrit("code-pourcentage", true)}
            className={champ}
          />
        </Champ>
      ) : (
        <Champ
          id="code-euros"
          libelle={genre === "price" ? "Prix final (euros)" : "Montant retiré (euros)"}
          indice={genre === "price" ? "Le prix que paie la personne, quel que soit le tarif." : "Retiré du tarif choisi."}
          erreur={erreursChamps.euros || undefined}
        >
          <input
            ref={(el) => {
              refs.current.euros = el;
            }}
            id="code-euros"
            inputMode="decimal"
            value={euros}
            onChange={(e) => {
              setEuros(e.target.value);
              efface("euros");
            }}
            aria-invalid={invalide("euros")}
            aria-describedby={decrit("code-euros", true)}
            className={champ}
          />
        </Champ>
      )}

      <ChampRechercheMultiple
        libelle="Activités concernées"
        aide="Aucune activité choisie : le code vaut pour toutes les activités."
        options={d.activites_proposables.map((a) => ({ id: a.id, libelle: a.nom }))}
        valeurs={activites}
        onChange={setActivites}
        placeholder="Chercher une activité…"
        testid="activites"
      />

      <div className="grid gap-4 sm:grid-cols-3">
        <Champ id="code-du" libelle="Valable dès le">
          <input id="code-du" type="date" value={du} onChange={(e) => setDu(e.target.value)} className={champ} />
        </Champ>
        <Champ id="code-au" libelle="Jusqu'au" erreur={erreursChamps.au || undefined}>
          <input
            ref={(el) => {
              refs.current.au = el;
            }}
            id="code-au"
            type="date"
            value={au}
            onChange={(e) => {
              setAu(e.target.value);
              efface("au");
            }}
            aria-invalid={invalide("au")}
            aria-describedby={decrit("code-au", false)}
            className={champ}
          />
        </Champ>
        <Champ id="code-plafond" libelle="Utilisations maximum" indice="Vide : sans plafond." erreur={erreursChamps.plafond || undefined}>
          <input
            ref={(el) => {
              refs.current.plafond = el;
            }}
            id="code-plafond"
            inputMode="numeric"
            value={plafond}
            onChange={(e) => {
              setPlafond(e.target.value);
              efface("plafond");
            }}
            aria-invalid={invalide("plafond")}
            aria-describedby={decrit("code-plafond", true)}
            className={champ}
          />
        </Champ>
      </div>

      <label htmlFor="code-actif" className="inline-flex min-h-11 cursor-pointer items-center gap-3 text-[15px] text-encre">
        <input id="code-actif" type="checkbox" checked={actif} onChange={(e) => setActif(e.target.checked)} className={`h-5 w-5 flex-none ${focus}`} />
        Code actif
      </label>

      <div className="flex flex-wrap items-center gap-3 border-t border-encre/10 pt-4">
        <button type="submit" aria-disabled={enregistrer.isPending || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
          {enregistrer.isPending ? "Enregistrement…" : "Enregistrer"}
        </button>
        <Link to={LISTE} className={`inline-flex min-h-11 items-center text-[15px] text-encre-douce underline ${focus}`}>
          Annuler
        </Link>
        <p role="status" className="sr-only">
          {enregistrer.isPending ? "Enregistrement du code…" : ""}
        </p>
      </div>
    </form>
  );
}

function Suppression({ d }: { d: FicheCodePromo }) {
  const c = d.code!;
  const [ouvert, setOuvert] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const declencheur = useRef<HTMLButtonElement>(null);
  const titre = useRef<HTMLHeadingElement>(null);
  const supprimer = useSupprimerCodePromo(c.id);
  const navigate = useNavigate();

  if (!c.supprimable) {
    return (
      <p className="m-0 max-w-2xl border-t border-encre/10 pt-4 text-sm text-encre-douce">
        {d.utilisations === 1 ? "Ce code a déjà servi une fois" : `Ce code a déjà servi ${d.utilisations} fois`} : les inscriptions le citent, il ne peut pas être supprimé. Décoche « Code actif » pour qu'il ne serve plus.
      </p>
    );
  }

  const confirmer = () => {
    if (supprimer.isPending) return;
    setErreur(null);
    supprimer.mutate(undefined, {
      onSuccess: () => navigate(LISTE, { state: { annonce: "Code promo supprimé." } }),
      onError: (err) => setErreur(err instanceof ApiError && err.code === "promo_code_in_use" ? "Ce code a servi entre-temps : il ne peut plus être supprimé, désactive-le." : "La suppression n'a pas abouti. Réessaie."),
    });
  };

  return (
    <div className="flex max-w-2xl flex-col items-end gap-3 border-t border-encre/10 pt-4">
      {!ouvert ? (
        <button
          ref={declencheur}
          type="button"
          onClick={() => {
            setOuvert(true);
            window.requestAnimationFrame(() => titre.current?.focus());
          }}
          className={`${bouton} border-2 border-alerte bg-white text-alerte`}
        >
          Supprimer
        </button>
      ) : (
        <section aria-labelledby="supprimer-code-titre" className="w-full rounded-xl border border-alerte/30 bg-tuile-rose p-4">
          <h2 id="supprimer-code-titre" ref={titre} tabIndex={-1} className="m-0 break-words text-lg font-black text-encre focus:outline-none">
            Supprimer le code « {c.code} » ?
          </h2>
          <p className="mb-3 mt-1 text-encre">Le code n'a jamais servi. Il ne pourra pas être récupéré.</p>
          {erreur && (
            <p role="alert" className="mb-3 mt-0 font-bold text-ton-erreur">
              {erreur}
            </p>
          )}
          <div className="flex flex-wrap gap-2">
            <button type="button" onClick={confirmer} aria-disabled={supprimer.isPending || undefined} className={`${bouton} border-2 border-alerte bg-white text-alerte aria-disabled:opacity-60`}>
              {supprimer.isPending ? "Suppression…" : "Supprimer le code"}
            </button>
            <button
              type="button"
              onClick={() => {
                setOuvert(false);
                setErreur(null);
                window.requestAnimationFrame(() => declencheur.current?.focus());
              }}
              className={`${bouton} border border-encre/20 text-encre`}
            >
              Annuler
            </button>
          </div>
        </section>
      )}
    </div>
  );
}
