import { useEffect, useRef, useState, type FormEvent, type RefObject } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useEnregistrerSondage, useFormulaireSondage, type Formulaire, type Sorte } from "../../api/sondages";
import { Icon } from "../../ui/Icon";
import { bouton, carte, focus } from "../academy/CadreAcademy";
import { ChampRechercheMultiple } from "../academy/nouvelle/ChampRecherche";
import { Ariane, lienAriane, versApp } from "./Sondages";

// Outils d'équipe › Sondages › Nouveau sondage / Modifier, d'après les
// formulaires v1 `/team-tools/polls/new` et `/edit` : on choisit d'abord la
// sorte (dates façon Doodle ou réponses libres), puis le titre, la
// présentation, les dates (une ligne par date, heures facultatives ; « Ajouter
// une date » reprend le lendemain de la dernière et ses heures) ou les
// questions, la date limite et les membres invités. La sorte ne change plus
// ensuite. Rien ne part avant « Créer le sondage » / « Enregistrer ».

const champ = `min-h-11 w-full min-w-0 rounded-xl border border-filet-champ bg-white px-3 text-[16px] text-encre ${focus}`;
const etiquette = "font-bold text-encre";
const aide = "m-0 text-sm text-encre-douce";

export function NouveauSondage() {
  const [params] = useSearchParams();
  const sorte = params.get("sorte");
  const requete = useFormulaireSondage({ sorte });
  return <Page titre="Nouveau sondage" requete={requete} />;
}

export function ModifierSondage() {
  const { id } = useParams();
  const requete = useFormulaireSondage({ id });
  return <Page titre={requete.data ? `Modifier « ${requete.data.titre} »` : "Modifier le sondage"} requete={requete} />;
}

function Page({ titre, requete }: { titre: string; requete: ReturnType<typeof useFormulaireSondage> }) {
  const d = requete.data;
  const h1 = useRef<HTMLHeadingElement>(null);
  const erreur = requete.error instanceof ApiError ? requete.error : null;
  return (
    <div className="flex min-w-0 max-w-[1280px] flex-col gap-6">
      <Ariane outils={d?.liens.outils ?? "/app/outils"}>
        <li>
          <Link to="/outils/sondages" className={lienAriane}>
            Sondages
          </Link>
        </li>
        <li aria-hidden="true">›</li>
        <li className="min-w-0 [overflow-wrap:anywhere]">
          <span aria-current="page">{titre}</span>
        </li>
      </Ariane>
      <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(1.75rem,5vw,2.5rem)] font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none">
        {titre}
      </h1>

      {erreur?.status === 404 ? (
        <div role="alert" className={`${carte} p-6`}>
          <p className="m-0 text-encre-douce">Ce sondage est introuvable. Il a peut-être été supprimé, ou il appartient à un autre hub.</p>
        </div>
      ) : erreur?.status === 403 ? (
        <div role="alert" className={`${carte} p-6`} data-testid="formulaire-refuse">
          <p className="m-0 text-encre-douce">Seuls l'auteur du sondage, les admins du hub et la coordination Academy peuvent le modifier.</p>
        </div>
      ) : requete.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : requete.isError || !d ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger le formulaire.</p>
          <button type="button" onClick={() => void requete.refetch().then(() => h1.current?.focus())} className={`${bouton} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : d.sorte === null ? (
        <ChoixSorte d={d} />
      ) : (
        <FormulaireSondage key={`${d.id ?? "nouveau"}-${d.sorte}`} d={d} sorte={d.sorte} h1={h1} />
      )}
    </div>
  );
}

// v1 : sans sorte choisie, la page propose les deux.
function ChoixSorte({ d }: { d: Formulaire }) {
  return (
    <section aria-labelledby="choix-sorte" className="flex flex-col gap-4">
      <h2 id="choix-sorte" className="m-0 text-lg font-bold text-encre">
        Que veux-tu demander ?
      </h2>
      <ul className="m-0 grid list-none gap-4 p-0 sm:grid-cols-2" data-testid="choix-sorte">
        {d.sortes.map((s) => (
          <li key={s.cle} className={`${carte} relative flex flex-col gap-2 p-5 hover:bg-survol-liste`}>
            <span aria-hidden="true" className="flex size-11 items-center justify-center rounded-xl bg-tuile-lavande text-prune">
              <Icon name={s.cle === "dates" ? "agenda" : "messagerie"} size={22} />
            </span>
            <Link
              to={`?sorte=${s.cle}`}
              className="text-lg font-bold text-encre no-underline after:absolute after:inset-0 after:rounded-[22px] after:content-[''] hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:outline-prune"
              data-testid={`sorte-${s.cle}`}
            >
              {s.libelle}
            </Link>
            <p className={aide}>{s.aide}</p>
          </li>
        ))}
      </ul>
    </section>
  );
}

const TITRE_VIDE = "Donne un titre au sondage.";

type Rangee = { cle: number; id: number | null; date: string; debut: string; fin: string; libelle: string };

const lendemain = (iso: string) => {
  const jour = new Date(`${iso}T12:00:00Z`);
  jour.setUTCDate(jour.getUTCDate() + 1);
  return jour.toISOString().slice(0, 10);
};

function FormulaireSondage({ d, sorte, h1 }: { d: Formulaire; sorte: Sorte; h1: RefObject<HTMLHeadingElement | null> }) {
  const navigate = useNavigate();
  const enregistrer = useEnregistrerSondage(d.id);
  const dates = sorte === "dates";
  const t = d.textes!;
  const compteur = useRef(0);
  const nouvelle = (l?: Partial<Rangee>): Rangee => ({ cle: ++compteur.current, id: null, date: "", debut: "", fin: "", libelle: "", ...l });
  const [titre, setTitre] = useState(d.titre);
  const [description, setDescription] = useState(d.description);
  const [lignes, setLignes] = useState<Rangee[]>(() =>
    d.lignes.map((l) => nouvelle({ id: l.id, date: l.date ?? "", debut: l.debut, fin: l.fin, libelle: l.libelle })),
  );
  const [dateLimite, setDateLimite] = useState(d.date_limite ?? "");
  const [invites, setInvites] = useState<number[]>(d.invites);
  const [erreurs, setErreurs] = useState<string[]>([]);
  const alerte = useRef<HTMLDivElement>(null);
  const premiers = useRef(new Map<number, HTMLInputElement>());
  const ajouterRef = useRef<HTMLButtonElement>(null);
  const [titreVide, setTitreVide] = useState(false);

  // Le lien qui menait ici (la sorte choisie, « Modifier ») a disparu : le
  // titre de la page reprend le focus (jamais BODY), sans ouvrir de clavier
  // sur téléphone.
  useEffect(() => {
    h1.current?.focus();
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  // Chaque refus (même texte qu'avant) redonne le focus au résumé.
  useEffect(() => {
    if (erreurs.length > 0) alerte.current?.focus();
  }, [erreurs]);

  const maj = (cle: number, champ: keyof Rangee, valeur: string) => setLignes((ls) => ls.map((l) => (l.cle === cle ? { ...l, [champ]: valeur } : l)));
  const ajouter = () => {
    const derniere = lignes[lignes.length - 1];
    // v1 : une date nouvelle reprend le lendemain de la dernière, et ses heures.
    const r = dates && derniere?.date ? nouvelle({ date: lendemain(derniere.date), debut: derniere.debut, fin: derniere.fin }) : nouvelle();
    setLignes((ls) => [...ls, r]);
    requestAnimationFrame(() => premiers.current.get(r.cle)?.focus());
  };
  const retirer = (i: number) => {
    const suivante = lignes[i + 1] ?? lignes[i - 1];
    setLignes((ls) => ls.filter((_, k) => k !== i));
    requestAnimationFrame(() => (suivante ? premiers.current.get(suivante.cle) : ajouterRef.current)?.focus());
  };

  const montrer = (messages: string[]) => setErreurs([...messages]);

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (enregistrer.isPending) return;
    if (!titre.trim()) {
      setTitreVide(true);
      return montrer([TITRE_VIDE]);
    }
    setTitreVide(false);
    setErreurs([]);
    enregistrer.mutate(
      {
        ...(d.id ? {} : { kind: sorte }),
        title: titre.trim(),
        description,
        closes_on: dateLimite,
        items: lignes.map((l) =>
          dates
            ? { ...(l.id ? { id: l.id } : {}), date: l.date, start_time: l.debut, end_time: l.fin }
            : { ...(l.id ? { id: l.id } : {}), label: l.libelle },
        ),
        member_ids: invites,
      },
      {
        onSuccess: (r) => void navigate(`/outils/sondages/${r.sondage.id}`, { state: { message: r.message } }),
        onError: (err) => {
          const messages = err instanceof ApiError ? (err.details as { error?: { messages?: string[] } }).error?.messages : undefined;
          if (err instanceof ApiError && err.status === 403) return montrer(["Seuls l'auteur du sondage, les admins du hub et la coordination Academy peuvent le modifier."]);
          montrer(messages?.length ? messages : ["Ça n'a pas abouti. Réessaie."]);
        },
      },
    );
  };

  return (
    <form noValidate onSubmit={envoyer} className={`${carte} flex max-w-3xl flex-col gap-6 p-5 sm:p-6`} data-testid="formulaire-sondage">
      <p className="m-0 text-xs font-semibold uppercase tracking-[0.12em] text-texte-discret">{d.sorte_libelle}</p>
      {d.avertissement && (
        <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-sm text-ton-attention" data-testid="avertissement">
          {d.avertissement}
        </p>
      )}
      {erreurs.length > 0 && (
        <div ref={alerte} tabIndex={-1} role="alert" className="rounded-2xl bg-tuile-rose p-4 text-ton-erreur focus:outline-2 focus:outline-alerte" data-testid="erreurs">
          <p className="m-0 font-bold">Le sondage n'est pas enregistré :</p>
          <ul className="m-0 mt-1 pl-5">
            {erreurs.map((m) => (
              <li key={m}>{m}</li>
            ))}
          </ul>
        </div>
      )}

      <div className="flex flex-col gap-1">
        <label htmlFor="sondage-titre" className={etiquette}>
          Titre
        </label>
        <input
          id="sondage-titre"
          value={titre}
          onChange={(e) => {
            setTitre(e.target.value);
            if (titreVide && e.target.value.trim()) setTitreVide(false);
          }}
          maxLength={200}
          required
          aria-required="true"
          aria-invalid={titreVide || undefined}
          aria-describedby={titreVide ? "sondage-titre-erreur" : undefined}
          placeholder={t.titre_exemple}
          className={champ}
          data-testid="champ-titre"
        />
        {titreVide && (
          <p id="sondage-titre-erreur" className="m-0 text-sm font-semibold text-alerte" data-testid="titre-erreur">
            {TITRE_VIDE}
          </p>
        )}
      </div>

      <div className="flex flex-col gap-1">
        <label htmlFor="sondage-description" className={etiquette}>
          Présentation
        </label>
        <textarea
          id="sondage-description"
          value={description}
          onChange={(e) => setDescription(e.target.value)}
          rows={3}
          aria-describedby="sondage-description-aide"
          className={`${champ} py-2`}
        />
        <p id="sondage-description-aide" className={aide}>
          Facultatif : ce que les gens doivent savoir avant de répondre.
        </p>
      </div>

      <fieldset className="m-0 flex min-w-0 flex-col gap-3 border-0 p-0" aria-describedby="sondage-lignes-aide">
        <legend className={`${etiquette} p-0`}>{t.lignes}</legend>
        <p id="sondage-lignes-aide" className={aide}>
          {t.lignes_aide}
        </p>
        <ol className="m-0 flex list-none flex-col gap-3 p-0" data-testid="lignes">
          {lignes.map((l, i) => (
            <li key={l.cle} className="rounded-xl bg-fond-vide p-3" data-testid="ligne">
              <fieldset className="m-0 grid min-w-0 grid-cols-2 items-end gap-2 border-0 p-0 sm:grid-cols-[minmax(0,1fr)_8rem_8rem_auto]">
                <legend className="sr-only">{dates ? `Date ${i + 1}` : `Question ${i + 1}`}</legend>
                {dates ? (
                  <>
                    <label className="col-span-2 flex min-w-0 flex-col gap-1 sm:col-span-1">
                      <span className="text-sm text-encre-douce">Date</span>
                      <input
                        ref={(el) => {
                          if (el) premiers.current.set(l.cle, el);
                          else premiers.current.delete(l.cle);
                        }}
                        type="date"
                        value={l.date}
                        onChange={(e) => maj(l.cle, "date", e.target.value)}
                        className={champ}
                        data-testid="ligne-date"
                      />
                    </label>
                    <label className="flex min-w-0 flex-col gap-1">
                      <span className="text-sm text-encre-douce">De</span>
                      <input type="time" value={l.debut} onChange={(e) => maj(l.cle, "debut", e.target.value)} className={champ} data-testid="ligne-debut" />
                    </label>
                    <label className="flex min-w-0 flex-col gap-1">
                      <span className="text-sm text-encre-douce">À</span>
                      <input type="time" value={l.fin} onChange={(e) => maj(l.cle, "fin", e.target.value)} className={champ} data-testid="ligne-fin" />
                    </label>
                  </>
                ) : (
                  <label className="col-span-2 flex min-w-0 flex-col gap-1 sm:col-span-3">
                    <span className="text-sm text-encre-douce">Question</span>
                    <input
                      ref={(el) => {
                        if (el) premiers.current.set(l.cle, el);
                        else premiers.current.delete(l.cle);
                      }}
                      value={l.libelle}
                      onChange={(e) => maj(l.cle, "libelle", e.target.value)}
                      maxLength={500}
                      placeholder="Ex. : Quel thème aimerais-tu approfondir ?"
                      className={champ}
                      data-testid="ligne-libelle"
                    />
                  </label>
                )}
                <button
                  type="button"
                  onClick={() => retirer(i)}
                  className={`col-span-2 inline-flex min-h-11 items-center justify-center rounded-full px-3 text-sm font-bold text-encre-douce hover:bg-survol-liste sm:col-span-1 ${focus}`}
                  aria-label={dates ? `Retirer la date ${i + 1}` : `Retirer la question ${i + 1}`}
                  data-testid="ligne-retirer"
                >
                  Retirer
                </button>
              </fieldset>
            </li>
          ))}
        </ol>
        <button
          ref={ajouterRef}
          type="button"
          onClick={ajouter}
          className={`inline-flex min-h-11 items-center self-start rounded-full border border-dashed border-encre/30 px-4 font-bold text-encre hover:bg-survol-liste ${focus}`}
          data-testid="ligne-ajouter"
        >
          + {t.ajouter}
        </button>
      </fieldset>

      <div className="flex flex-col gap-1 sm:max-w-56">
        <label htmlFor="sondage-date-limite" className={etiquette}>
          Date limite
        </label>
        <input
          id="sondage-date-limite"
          type="date"
          value={dateLimite}
          onChange={(e) => setDateLimite(e.target.value)}
          aria-describedby="sondage-date-limite-aide"
          className={champ}
        />
        <p id="sondage-date-limite-aide" className={aide}>
          Facultatif : le sondage se clôture le lendemain.
        </p>
      </div>

      <ChampRechercheMultiple
        libelle="Membres invités"
        options={d.candidats}
        valeurs={invites}
        onChange={setInvites}
        aide="Facultatif : ils verront un rappel sur leur accueil My Semisto tant qu'ils n'ont pas répondu. Le lien reste ouvert à tout le monde."
        testid="invites"
        placeholder="Chercher un membre…"
      />

      <div className="flex flex-wrap items-center gap-3">
        <button
          type="submit"
          aria-disabled={enregistrer.isPending}
          className={`${bouton} bg-encre text-white aria-disabled:cursor-progress aria-disabled:opacity-70`}
          data-testid="enregistrer"
        >
          {enregistrer.isPending ? "Enregistrement…" : d.id ? "Enregistrer" : "Créer le sondage"}
        </button>
        <Link to={versApp(d.liens.retour)} className={`${bouton} border border-encre/20 text-encre`}>
          Annuler
        </Link>
      </div>
    </form>
  );
}
