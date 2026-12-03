import { useEffect, useRef, useState, type FormEvent, type RefObject } from "react";
import {
  useAjouterDepot,
  useBasculerSavoir,
  useEnregistrerSavoir,
  useReglagesNova,
  useRetirerDepot,
  useRetirerSavoir,
  useValiderSavoir,
  type Depot,
  type ReglagesNova,
  type Savoir,
} from "../../api/hubSimples";
import { EditeurRiche } from "../messagerie/EditeurRiche";
import { assainir } from "../messagerie/riche";
import { bouton, CadreReglages, carte, champ, etiquette, focus, lienDiscret, useAdminDuHub } from "./CadreReglages";
import { Annonce, raison, useMessage } from "./Simples";

// Nova dans les Réglages du hub (C7), d'après les écrans v1
// `/hub_settings/nova_skills` et `/hub_settings/nova_skill_repos` :
//   • les savoirs que Nova a PROPOSÉS (à valider, corriger ou refuser) ;
//   • les savoirs du hub (couper sans perdre, modifier) et ceux du réseau,
//     en lecture seule ;
//   • les gabarits de compte rendu (un par défaut, un par type de réunion) ;
//   • les dépôts de savoirs (GitHub), dont le jeton s'écrit et ne se relit pas.
// Un seul formulaire à la fois, dans la page. Admins du hub.

type Dire = (texte: string, refus?: boolean) => void;
type Edition = { savoir: Savoir | null; kind: Savoir["kind"]; retour: HTMLElement | null } | null;

const jour = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric" }).format(new Date(`${iso}T12:00:00`));

export function Nova() {
  const admin = useAdminDuHub();
  const requete = useReglagesNova(admin === true);
  const [message, dire, alerte] = useMessage();
  const [edition, setEdition] = useState<Edition>(null);

  const ouvrir = (savoir: Savoir | null, kind: Savoir["kind"], retour: HTMLElement | null) => setEdition({ savoir, kind, retour });
  const fermer = () => {
    const retour = edition?.retour;
    setEdition(null);
    window.setTimeout(() => (retour && document.body.contains(retour) ? retour : document.querySelector<HTMLElement>('[data-testid="nova-ajouter-savoir"]'))?.focus(), 0);
  };

  return (
    <CadreReglages titre="Nova" ecran="nova" admin={admin} requete={requete}>
      {(d) => (
        <>
          <p className="m-0 max-w-2xl text-loam-700">
            Ce que Nova sait du hub « {d.hub.nom} », écrit ici plutôt que dans un dépôt. Chaque savoir actif part avec elle dans chaque conversation.
          </p>
          <Annonce message={message} alerte={alerte} />
          {edition ? (
            <Formulaire d={d} edition={edition} dire={dire} fermer={fermer} />
          ) : (
            <button type="button" onClick={(e) => ouvrir(null, "savoir", e.currentTarget)} className={`${bouton} self-start bg-brand-600 text-white`} data-testid="nova-ajouter-savoir">
              Ajouter un savoir
            </button>
          )}
          {d.propositions.length > 0 && <Propositions d={d} dire={dire} ouvrir={ouvrir} />}
          <Savoirs d={d} dire={dire} ouvrir={ouvrir} />
          {d.globaux.length > 0 && (
            <section aria-labelledby="nova-globaux" className="flex flex-col gap-2">
              <h2 id="nova-globaux" className="m-0 text-lg font-bold text-loam-900">
                Savoirs du réseau
              </h2>
              <p className="m-0 text-sm text-loam-600">Écrits pour tout le réseau, hérités par ce hub. Ils se lisent ici et s'éditent dans l'espace réseau.</p>
              <ul className="m-0 flex list-none flex-col gap-1 p-0" data-testid="nova-globaux">
                {d.globaux.map((g) => (
                  <li key={g.id} className="rounded-xl bg-loam-900/5 px-3 py-2 text-loam-800">
                    <span className="break-words">{g.titre}</span>
                    {g.usage && <span className="block text-sm text-loam-600">{g.usage}</span>}
                  </li>
                ))}
              </ul>
            </section>
          )}
          <Gabarits d={d} ouvrir={ouvrir} />
          <Depots d={d} dire={dire} />
        </>
      )}
    </CadreReglages>
  );
}

type Ouvrir = (savoir: Savoir | null, kind: Savoir["kind"], retour: HTMLElement | null) => void;

// « Modifier » : dans la page, ou dans l'ancienne interface quand le corps
// porte une pièce jointe que cet écran ne sait pas garder.
function Modifier({ s, ouvrir }: { s: Savoir; ouvrir: Ouvrir }) {
  if (s.edition_v1)
    return (
      <a href={s.edition_v1} className={lienDiscret} aria-label={`Modifier « ${s.titre} » dans l'ancienne interface`}>
        Modifier (ancienne interface)
      </a>
    );
  return (
    <button type="button" onClick={(e) => ouvrir(s, s.kind, e.currentTarget)} className={`${bouton} border border-loam-900/20 text-loam-900`} aria-label={`Modifier « ${s.titre} »`} data-testid="nova-modifier">
      Modifier
    </button>
  );
}

// Une question définitive, dans la page : focus à l'ouverture, Échap annule.
function Question({ texte, oui, enCours, onOui, onNon, testId }: { texte: string; oui: string; enCours: boolean; onOui: () => void; onNon: () => void; testId: string }) {
  const ref = useRef<HTMLParagraphElement>(null);
  useEffect(() => ref.current?.focus(), []);
  return (
    <div
      role="group"
      aria-label={texte}
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          onNon();
        }
      }}
      className="rounded-2xl border-2 border-danger-500/40 bg-danger-50 p-4"
      data-testid={testId}
    >
      <p ref={ref} tabIndex={-1} className="m-0 break-words font-bold text-danger-700 focus:outline-none">
        {texte}
      </p>
      <div className="mt-3 flex flex-wrap gap-2">
        <button
          type="button"
          aria-disabled={enCours}
          onClick={() => {
            if (!enCours) onOui();
          }}
          className={`${bouton} bg-danger-700 text-white aria-disabled:opacity-60`}
          data-testid={`${testId}-oui`}
        >
          {oui}
        </button>
        <button type="button" onClick={onNon} className={`${bouton} border border-loam-900/20 text-loam-900`}>
          Annuler
        </button>
      </div>
    </div>
  );
}

function useRetourFocus(): [RefObject<HTMLButtonElement | null>, () => void] {
  const ref = useRef<HTMLButtonElement>(null);
  return [ref, () => window.setTimeout(() => ref.current?.focus(), 0)];
}

function Propositions({ d, dire, ouvrir }: { d: ReglagesNova; dire: Dire; ouvrir: Ouvrir }) {
  return (
    <section aria-labelledby="nova-propositions" className="flex flex-col gap-2">
      <h2 id="nova-propositions" tabIndex={-1} className="m-0 text-lg font-bold text-loam-900 focus:outline-none">
        Proposés par Nova <span className="font-normal text-loam-600">({d.propositions.length})</span>
      </h2>
      <p className="m-0 text-sm text-loam-600">Ce que Nova a jugé bon de retenir pendant vos conversations. Rien n'entre dans sa mémoire avant d'être validé.</p>
      <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="nova-propositions">
        {d.propositions.map((s) => (
          <Proposition key={s.id} s={s} dire={dire} ouvrir={ouvrir} />
        ))}
      </ul>
    </section>
  );
}

function Proposition({ s, dire, ouvrir }: { s: Savoir; dire: Dire; ouvrir: Ouvrir }) {
  const valider = useValiderSavoir();
  const refuser = useRetirerSavoir();
  const [question, setQuestion] = useState(false);
  const [declencheur, rendre] = useRetourFocus();
  const versListe = () => window.setTimeout(() => (document.getElementById("nova-propositions") ?? document.getElementById("nova-savoirs"))?.focus(), 0);
  return (
    <li className={`${carte} flex flex-col gap-2 border border-brand-200 px-4 py-3`} data-testid="nova-proposition">
      <p className="m-0 break-words font-bold text-loam-900">{s.titre}</p>
      <p className="m-0 text-sm text-loam-600">
        Proposé le {jour(s.propose_le)}
        {s.propose_par ? `, en parlant avec ${s.propose_par}` : ""}
      </p>
      <div className="break-words text-loam-800" dangerouslySetInnerHTML={{ __html: assainir(s.corps_html) }} />
      {question ? (
        <Question
          texte={`Refuser « ${s.titre} » ? Il sera supprimé.`}
          oui="Refuser le savoir"
          enCours={refuser.isPending}
          onOui={() =>
            refuser.mutate(s.id, {
              onSuccess: () => {
                dire(`Savoir « ${s.titre} » refusé.`);
                versListe();
              },
              onError: (x) => {
                setQuestion(false);
                dire(raison(x, "Rien n'a changé. Réessaie."), true);
              },
            })
          }
          onNon={() => {
            setQuestion(false);
            rendre();
          }}
          testId="nova-refuser"
        />
      ) : (
        <div className="flex flex-wrap gap-2">
          <button
            type="button"
            aria-disabled={valider.isPending}
            onClick={() => {
              if (valider.isPending) return;
              valider.mutate(s.id, {
                onSuccess: () => {
                  dire(`Savoir « ${s.titre} » validé : Nova s'en sert dès le prochain message.`);
                  versListe();
                },
                onError: (x) => dire(raison(x, "Rien n'a changé. Réessaie."), true),
              });
            }}
            className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}
            aria-label={`Valider « ${s.titre} »`}
            data-testid="nova-valider"
          >
            Valider
          </button>
          <Modifier s={s} ouvrir={ouvrir} />
          <button ref={declencheur} type="button" onClick={() => setQuestion(true)} className={`${bouton} border border-loam-900/20 text-loam-900`} aria-label={`Refuser « ${s.titre} »`}>
            Refuser
          </button>
        </div>
      )}
    </li>
  );
}

function Savoirs({ d, dire, ouvrir }: { d: ReglagesNova; dire: Dire; ouvrir: Ouvrir }) {
  const basculer = useBasculerSavoir();
  return (
    <section aria-labelledby="nova-savoirs" className="flex flex-col gap-2">
      <h2 id="nova-savoirs" tabIndex={-1} className="m-0 text-lg font-bold text-loam-900 focus:outline-none">
        Savoirs de ce hub <span className="font-normal text-loam-600">({d.savoirs.length})</span>
      </h2>
      {d.savoirs.length === 0 ? (
        <p className="m-0 rounded-xl border border-dashed border-loam-900/20 px-4 py-6 text-center text-loam-700">Aucun savoir écrit pour ce hub.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="nova-savoirs">
          {d.savoirs.map((s) => (
            <li key={s.id} className={`${carte} flex flex-wrap items-center justify-between gap-3 px-4 py-3`} data-testid="nova-savoir">
              <div className="min-w-0 flex-1">
                <p className="m-0 break-words font-bold text-loam-900">
                  {s.titre}
                  {!s.actif && <span className="ml-2 text-sm font-normal text-loam-600">(coupé)</span>}
                </p>
                {s.usage && <p className="m-0 text-sm text-loam-700">{s.usage}</p>}
                <p className="m-0 text-sm text-loam-600">Modifié le {jour(s.modifie_le)}</p>
              </div>
              <div className="flex flex-wrap gap-2">
                <button
                  type="button"
                  aria-disabled={basculer.isPending}
                  onClick={() => {
                    if (basculer.isPending) return;
                    basculer.mutate(s.id, {
                      onSuccess: () => dire(s.actif ? `« ${s.titre} » est coupé : Nova ne s'en sert plus.` : `« ${s.titre} » est actif.`),
                      onError: (x) => dire(raison(x, "Rien n'a changé. Réessaie."), true),
                    });
                  }}
                  className={`${bouton} border border-loam-900/20 text-loam-900 aria-disabled:opacity-60`}
                  aria-label={`${s.actif ? "Couper" : "Activer"} « ${s.titre} »`}
                  data-testid="nova-basculer"
                >
                  {s.actif ? "Couper" : "Activer"}
                </button>
                <Modifier s={s} ouvrir={ouvrir} />
              </div>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

function Gabarits({ d, ouvrir }: { d: ReglagesNova; ouvrir: Ouvrir }) {
  return (
    <section aria-labelledby="nova-gabarits" className="flex flex-col gap-2">
      <div className="flex flex-wrap items-end justify-between gap-3">
        <h2 id="nova-gabarits" className="m-0 text-lg font-bold text-loam-900">
          Gabarits de compte rendu
        </h2>
        <button type="button" onClick={(e) => ouvrir(null, "minutes_template", e.currentTarget)} className={`${bouton} border border-loam-900/20 text-loam-900`} data-testid="nova-ajouter-gabarit">
          Ajouter un gabarit
        </button>
      </div>
      <p className="m-0 text-sm text-loam-600">
        La structure constante des comptes rendus de réunion : sections, ton, ce que tu veux y voir. Le gabarit d'un type de réunion prime sur celui du hub.
      </p>
      {d.gabarits.length === 0 ? (
        <p className="m-0 rounded-xl border border-dashed border-loam-900/20 px-4 py-6 text-center text-loam-700">
          Aucun gabarit : Nova rédige alors au plan par défaut (L'essentiel, Décisions, Par sujet).
        </p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="nova-gabarits">
          {d.gabarits.map((s) => (
            <li key={s.id} className={`${carte} flex flex-wrap items-center justify-between gap-3 px-4 py-3`} data-testid="nova-gabarit">
              <div className="min-w-0 flex-1">
                <p className="m-0 break-words font-bold text-loam-900">
                  {s.titre}
                  {!s.actif && <span className="ml-2 text-sm font-normal text-loam-600">(coupé)</span>}
                </p>
                <p className="m-0 text-sm text-loam-700">{s.type_reunion ? `Pour « ${s.type_reunion.nom} »` : "Par défaut du hub"}</p>
              </div>
              <Modifier s={s} ouvrir={ouvrir} />
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

function Formulaire({ d, edition, dire, fermer }: { d: ReglagesNova; edition: NonNullable<Edition>; dire: Dire; fermer: () => void }) {
  const s = edition.savoir;
  const [titre, setTitre] = useState(s?.titre ?? "");
  const [kind, setKind] = useState<Savoir["kind"]>(s?.kind ?? edition.kind);
  const [type, setType] = useState<string>(s?.type_reunion ? String(s.type_reunion.id) : "");
  const [usage, setUsage] = useState(s?.usage ?? "");
  const [actif, setActif] = useState(s ? s.actif : true);
  const corps = useRef(s?.corps_html ?? "");
  const [question, setQuestion] = useState(false);
  const enregistrer = useEnregistrerSavoir();
  const retirer = useRetirerSavoir();
  const titreForm = useRef<HTMLHeadingElement>(null);
  const [erreur, setErreur] = useState<{ texte: string; n: number } | null>(null);
  const alerte = useRef<HTMLParagraphElement>(null);
  useEffect(() => titreForm.current?.focus(), []);
  useEffect(() => {
    if (erreur) alerte.current?.focus();
  }, [erreur]);
  const refuser = (texte: string) => setErreur((av) => ({ texte, n: (av?.n ?? 0) + 1 }));
  const gabarit = kind === "minutes_template";

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (enregistrer.isPending) return;
    if (!titre.trim()) return refuser("Donne un titre.");
    enregistrer.mutate(
      {
        id: s?.id ?? null,
        champs: { title: titre.trim(), usage: usage.trim(), kind, meeting_type_id: gabarit && type ? Number(type) : null, body: corps.current, ...(s?.propose ? {} : { enabled: actif }) },
      },
      {
        onSuccess: () => {
          dire(s ? `« ${titre.trim()} » enregistré.` : gabarit ? `Gabarit « ${titre.trim()} » ajouté.` : `Savoir « ${titre.trim()} » ajouté.`);
          fermer();
        },
        onError: (x) => refuser(raison(x, "Rien n'a été enregistré. Réessaie.")),
      },
    );
  };

  return (
    <form onSubmit={envoyer} className={`${carte} flex flex-col gap-4 p-5`} aria-labelledby="nova-form-titre" noValidate data-testid="nova-formulaire">
      <h2 id="nova-form-titre" ref={titreForm} tabIndex={-1} className="m-0 break-words text-lg font-bold text-loam-900 focus:outline-none">
        {s ? `Modifier « ${s.titre} »` : gabarit ? "Nouveau gabarit de compte rendu" : "Nouveau savoir"}
      </h2>
      <div className="flex flex-col gap-1">
        <label htmlFor="nova-titre" className={etiquette}>
          Titre
        </label>
        <input id="nova-titre" value={titre} onChange={(e) => setTitre(e.target.value)} className={champ} data-testid="nova-titre" />
      </div>
      <div className="flex flex-col gap-1">
        <label htmlFor="nova-kind" className={etiquette}>
          À quoi ça sert
        </label>
        <select id="nova-kind" value={kind} onChange={(e) => setKind(e.target.value as Savoir["kind"])} className={champ} data-testid="nova-kind">
          <option value="savoir">Un savoir (Nova l'emporte dans chaque conversation)</option>
          <option value="minutes_template">Un gabarit de compte rendu de réunion</option>
        </select>
      </div>
      {gabarit && (
        <div className="flex flex-col gap-1">
          <label htmlFor="nova-type" className={etiquette}>
            Type de réunion
          </label>
          <select id="nova-type" value={type} onChange={(e) => setType(e.target.value)} aria-describedby="nova-type-aide" className={champ} data-testid="nova-type">
            <option value="">Par défaut du hub</option>
            {d.types_reunion.map((t) => (
              <option key={t.id} value={t.id}>
                {t.nom}
              </option>
            ))}
          </select>
          <p id="nova-type-aide" className="m-0 text-sm text-loam-600">
            Laisse « Par défaut du hub » pour le gabarit de toutes les réunions sans gabarit propre.
          </p>
        </div>
      )}
      <div className="flex flex-col gap-1">
        <label htmlFor="nova-usage" className={etiquette}>
          Quand l'utiliser (facultatif)
        </label>
        <input id="nova-usage" value={usage} onChange={(e) => setUsage(e.target.value)} className={champ} />
      </div>
      <div className="flex flex-col gap-1">
        <span id="nova-corps-label" className={etiquette}>
          {gabarit ? "Le gabarit" : "Le savoir"}
        </span>
        <p id="nova-corps-aide" className="m-0 text-sm text-loam-600">
          {d.max_corps.toLocaleString("fr-BE")} caractères au plus ; au-delà, découpe en plusieurs savoirs.
        </p>
        <div className="rounded-xl border border-loam-900/20 bg-white">
          <EditeurRiche
            id="nova-corps"
            label={gabarit ? "Le gabarit" : "Le savoir"}
            labelledBy="nova-corps-label"
            describedBy="nova-corps-aide"
            initial={s?.corps_html ?? ""}
            onChange={(html) => {
              corps.current = html;
            }}
          />
        </div>
      </div>
      {!s?.propose && (
        <label className="inline-flex min-h-11 items-center gap-2 self-start text-loam-800">
          <input type="checkbox" checked={actif} onChange={(e) => setActif(e.target.checked)} className={`h-5 w-5 accent-brand-600 ${focus}`} />
          Actif
        </label>
      )}
      {erreur && (
        <p key={erreur.n} ref={alerte} tabIndex={-1} role="alert" className="m-0 font-bold text-danger-700 focus:outline-none" data-testid="nova-erreur">
          {erreur.texte}
        </p>
      )}
      {question && s ? (
        <Question
          texte={`Retirer « ${s.titre} » ? Nova ne le saura plus.`}
          oui="Retirer"
          enCours={retirer.isPending}
          onOui={() =>
            retirer.mutate(s.id, {
              onSuccess: () => {
                dire(`« ${s.titre} » retiré.`);
                fermer();
              },
              onError: (x) => {
                setQuestion(false);
                refuser(raison(x, "Rien n'a changé. Réessaie."));
              },
            })
          }
          onNon={() => setQuestion(false)}
          testId="nova-retirer"
        />
      ) : (
        <div className="flex flex-wrap items-center gap-2">
          <button type="submit" aria-disabled={enregistrer.isPending} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`} data-testid="nova-enregistrer">
            {enregistrer.isPending ? "Enregistrement…" : s ? "Enregistrer" : "Ajouter"}
          </button>
          <button type="button" onClick={fermer} className={`${bouton} border border-loam-900/20 text-loam-900`}>
            Annuler
          </button>
          {s && (
            <button type="button" onClick={() => setQuestion(true)} className={`${bouton} ml-auto text-danger-700`} data-testid="nova-retirer-ouvrir">
              Retirer
            </button>
          )}
        </div>
      )}
    </form>
  );
}

function Depots({ d, dire }: { d: ReglagesNova; dire: Dire }) {
  const [url, setUrl] = useState("");
  const [jeton, setJeton] = useState("");
  const ajouter = useAjouterDepot();
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (ajouter.isPending) return;
    if (!/^https:\/\/\S+$/.test(url.trim())) return dire("Indique l'adresse https du dépôt.", true);
    ajouter.mutate(
      { repo_url: url.trim(), access_token: jeton },
      {
        onSuccess: () => {
          dire("Dépôt ajouté.");
          setUrl("");
          setJeton("");
        },
        onError: (x) => dire(raison(x, "Le dépôt n'a pas été ajouté. Réessaie."), true),
      },
    );
  };
  return (
    <section aria-labelledby="nova-depots" className="flex flex-col gap-3">
      <h2 id="nova-depots" tabIndex={-1} className="m-0 text-lg font-bold text-loam-900 focus:outline-none">
        Dépôts de savoirs
      </h2>
      <p className="m-0 text-sm text-loam-600">
        Les dépôts GitHub d'où Nova charge ses savoirs (dossier <code>skills</code>), pour le hub « {d.hub.nom} ».
      </p>
      {d.depots_globaux.length > 0 && (
        <ul className="m-0 flex list-none flex-col gap-1 p-0" aria-label="Dépôts du réseau">
          {d.depots_globaux.map((r) => (
            <li key={r.id} className="break-all rounded-xl bg-loam-900/5 px-3 py-2 text-loam-800">
              {r.url} <span className="text-sm text-loam-600">(réseau)</span>
            </li>
          ))}
        </ul>
      )}
      {d.depots.length === 0 ? (
        <p className="m-0 text-loam-700">Aucun dépôt pour ce hub : Nova fonctionne avec ses savoirs écrits ici.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0" aria-label="Dépôts de ce hub" data-testid="nova-depots">
          {d.depots.map((r) => (
            <LigneDepot key={r.id} r={r} dire={dire} />
          ))}
        </ul>
      )}
      <form onSubmit={envoyer} className={`${carte} flex flex-col gap-3 p-4 sm:flex-row sm:items-end`} aria-label="Ajouter un dépôt" noValidate>
        <div className="flex min-w-0 flex-1 flex-col gap-1">
          <label htmlFor="depot-url" className={etiquette}>
            Adresse du dépôt
          </label>
          <input id="depot-url" type="url" value={url} onChange={(e) => setUrl(e.target.value)} placeholder="https://github.com/organisation/nova-skills" className={champ} data-testid="depot-url" />
        </div>
        <div className="flex min-w-0 flex-col gap-1 sm:w-56">
          <label htmlFor="depot-jeton" className={etiquette}>
            Jeton (dépôt privé)
          </label>
          <input id="depot-jeton" type="password" autoComplete="off" value={jeton} onChange={(e) => setJeton(e.target.value)} className={champ} />
        </div>
        <button type="submit" aria-disabled={ajouter.isPending} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`} data-testid="depot-ajouter">
          Ajouter
        </button>
      </form>
    </section>
  );
}

function LigneDepot({ r, dire }: { r: Depot; dire: Dire }) {
  const retirer = useRetirerDepot();
  const [question, setQuestion] = useState(false);
  const [declencheur, rendre] = useRetourFocus();
  return (
    <li className={`${carte} flex flex-col gap-2 px-4 py-3`}>
      <div className="flex flex-wrap items-center justify-between gap-3">
        <p className="m-0 min-w-0 flex-1 break-all text-loam-800">
          {r.url}
          {!r.actif && <span className="ml-2 text-sm text-loam-600">(désactivé)</span>}
          {r.jeton && <span className="ml-2 text-sm text-loam-600">(avec jeton)</span>}
        </p>
        {!question && (
          <button ref={declencheur} type="button" onClick={() => setQuestion(true)} className={`${bouton} border border-loam-900/20 text-loam-900`} aria-label={`Retirer le dépôt ${r.url}`}>
            Retirer
          </button>
        )}
      </div>
      {question && (
        <Question
          texte={`Retirer le dépôt ${r.url} ? Nova n'y chargera plus de savoirs.`}
          oui="Retirer le dépôt"
          enCours={retirer.isPending}
          onOui={() =>
            retirer.mutate(r.id, {
              onSuccess: () => {
                dire("Dépôt retiré.");
                window.setTimeout(() => document.getElementById("nova-depots")?.focus(), 0);
              },
              onError: (x) => {
                setQuestion(false);
                dire(raison(x, "Rien n'a changé. Réessaie."), true);
              },
            })
          }
          onNon={() => {
            setQuestion(false);
            rendre();
          }}
          testId="depot-retirer"
        />
      )}
    </li>
  );
}
