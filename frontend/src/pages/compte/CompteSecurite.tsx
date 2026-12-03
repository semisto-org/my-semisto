import { useId, useRef, useState, type FormEvent } from "react";
import {
  useAddEmail,
  useApiTokens,
  useChangePassword,
  useCreateApiToken,
  useMakePrimaryEmail,
  useRemoveEmail,
  useResendEmail,
  useRevokeApiToken,
  useSaveEmail,
  type Account,
  type ApiTokenRow,
} from "../../api/account";
import { ApiError } from "../../api/client";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { bouton, champ, etiquette, raison, useFocusApres } from "../hub/CadreReglages";
import { Announcement, useAnnouncement } from "../hub/SimpleSettings";
import { aide, Bloc, CadreCompte, caseACocher, Enregistrer, ligneChoix, useErreurChamp } from "./Compte";

// « Mon compte » v2 : les portes d'accès au compte, d'après les écrans v1
// (profil, mot de passe, jetons API). Le serveur les réserve à l'écran et les
// refuse sous impersonation (AccountSecurityController) ; la page dit son refus.

const secondaire = `${bouton} bg-white text-loam-800 ring-1 ring-inset ring-loam-900/15 hover:bg-loam-900/5 aria-disabled:opacity-60`;

// Le champ fautif d'un refus 422 (`field`), pour y porter le focus et le message.
function champFautif(x: unknown): string | null {
  if (!(x instanceof ApiError)) return null;
  return (x.details as { error?: { field?: string } }).error?.field ?? null;
}

// Les attributs d'un champ qui peut porter une erreur : aria-invalid, et son
// message (s'il y en a un) avant son aide dans aria-describedby.
function decrit(erreur: ReturnType<typeof useErreurChamp>, champ: string, aideId?: string) {
  const m = erreur.marque(champ);
  return { "aria-invalid": m["aria-invalid"], "aria-describedby": [m["aria-describedby"], aideId].filter(Boolean).join(" ") || undefined };
}

// ── Adresses e-mail (Profil) ──────────────────────────────────────────────

export function EmailsBloc({ a }: { a: Account }) {
  const [principale, setPrincipale] = useState(a.email);
  const [motDePasse, setMotDePasse] = useState("");
  const [nouvelle, setNouvelle] = useState("");
  const [confirme, setConfirme] = useState<{ id: number; geste: "remove" | "primary" } | null>(null);
  const save = useSaveEmail();
  const add = useAddEmail();
  const remove = useRemoveEmail();
  const resend = useResendEmail();
  const primary = useMakePrimaryEmail();
  const [message, announce, alertRef] = useAnnouncement();
  const focusApres = useFocusApres();
  const id = useId();
  const idGeste = (e: number, geste: string) => `${id}-${geste}-${e}`;
  const erreur = useErreurChamp();
  const idPrincipale = `${id}-principale`;
  const idMotDePasse = `${id}-mot-de-passe`;
  const idAjout = `${id}-ajout`;
  // Un refus du serveur qui nomme son champ va sur ce champ ; sinon, l'alerte générale.
  const refuser = (x: unknown, champs: Record<string, string>, repli: string) => {
    const f = champFautif(x);
    if (f && champs[f]) erreur.poser(champs[f], raison(x, repli));
    else announce(raison(x, repli), true);
  };

  const enregistrer = (e: FormEvent) => {
    e.preventDefault();
    if (save.isPending) return;
    if (!principale.trim()) return erreur.poser(idPrincipale, "Écris ton adresse principale.");
    if (!motDePasse) return erreur.poser(idMotDePasse, "Écris ton mot de passe actuel pour changer d'adresse.");
    save.mutate(
      { email_address: principale.trim(), current_password: motDePasse },
      {
        onSuccess: (r) => {
          setPrincipale(r.email);
          setMotDePasse("");
          announce(`Adresse principale enregistrée : ${r.email}.`);
        },
        onError: (x) =>
          refuser(x, { current_password: idMotDePasse, email_address: idPrincipale }, "L'adresse n'a pas pu être enregistrée. Réessaie dans un instant."),
      },
    );
  };
  const ajouter = (e: FormEvent) => {
    e.preventDefault();
    if (add.isPending) return;
    const email = nouvelle.trim();
    if (!email) return erreur.poser(idAjout, "Écris l'adresse à ajouter.");
    add.mutate(email, {
      onSuccess: () => {
        setNouvelle("");
        announce(`Lien de confirmation envoyé à ${email}.`);
      },
      onError: (x) => refuser(x, { email: idAjout }, "L'adresse n'a pas pu être ajoutée. Réessaie dans un instant."),
    });
  };
  const confirmer = (email: Account["secondary_emails"][number]) => {
    if (!confirme) return;
    const geste = confirme.geste === "remove" ? remove : primary;
    if (geste.isPending) return;
    geste.mutate(email.id, {
      onSuccess: (r) => {
        setConfirme(null);
        if (confirme.geste === "remove") {
          announce(`${email.email} est retirée.`);
          // La ligne disparaît : le focus va au champ d'ajout.
          focusApres(idAjout);
        } else {
          setPrincipale(r.email);
          announce(`${email.email} est maintenant l'adresse principale.`);
          focusApres(idPrincipale);
        }
      },
      onError: (x) => announce(raison(x, "Le geste n'a pas pu être fait. Réessaie dans un instant."), true),
    });
  };

  return (
    <Bloc titre="Adresses e-mail" intro="Tu peux te connecter avec chacune de ces adresses. Les notifications partent toujours à l'adresse principale." testId="compte-adresses">
      <form onSubmit={enregistrer} className="flex min-w-0 flex-col gap-3" noValidate>
        <div className="flex min-w-0 flex-col gap-1">
          <label htmlFor={idPrincipale} className={etiquette}>
            Adresse principale
          </label>
          <input
            id={idPrincipale}
            type="email"
            autoComplete="email"
            value={principale}
            onChange={(e) => (setPrincipale(e.target.value), erreur.effacer(idPrincipale))}
            {...decrit(erreur, idPrincipale, `${idPrincipale}-aide`)}
            className={champ}
            data-testid="compte-email"
          />
          {erreur.message(idPrincipale)}
          <p id={`${idPrincipale}-aide`} className={aide}>
            Ton adresse principale : c'est là que partent les notifications.
          </p>
        </div>
        <div className="flex min-w-0 flex-col gap-1">
          <label htmlFor={idMotDePasse} className={etiquette}>
            Mot de passe actuel
          </label>
          <input
            id={idMotDePasse}
            type="password"
            autoComplete="current-password"
            maxLength={72}
            value={motDePasse}
            onChange={(e) => (setMotDePasse(e.target.value), erreur.effacer(idMotDePasse))}
            {...decrit(erreur, idMotDePasse, `${idMotDePasse}-aide`)}
            className={`${champ} sm:max-w-md`}
            data-testid="compte-email-mot-de-passe"
          />
          {erreur.message(idMotDePasse)}
          <p id={`${idMotDePasse}-aide`} className={aide}>
            Demandé pour changer d'adresse principale : c'est là que part le lien pour réinitialiser ton mot de passe.
          </p>
        </div>
        <Enregistrer pending={save.isPending} testId="compte-email-enregistrer">
          Changer d'adresse
        </Enregistrer>
      </form>

      {a.secondary_emails.length > 0 && (
        <ul className="m-0 flex list-none flex-col gap-3 p-0" aria-label="Autres adresses" data-testid="compte-secondaires">
          {a.secondary_emails.map((e) => (
            <li key={e.id} className="flex min-w-0 flex-col gap-2 rounded-xl bg-loam-900/5 p-3">
              <p className="m-0 flex min-w-0 flex-wrap items-center gap-x-2 text-[15px]">
                <span className="break-all font-bold text-loam-900">{e.email}</span>
                <span className="text-sm text-loam-600">{e.confirmed ? "Confirmée" : "En attente de confirmation"}</span>
              </p>
              <div className="flex flex-wrap gap-2">
                {e.confirmed ? (
                  <button
                    id={idGeste(e.id, "primary")}
                    type="button"
                    aria-expanded={confirme?.id === e.id && confirme.geste === "primary"}
                    onClick={() => setConfirme({ id: e.id, geste: "primary" })}
                    className={secondaire}
                  >
                    Rendre principale
                  </button>
                ) : (
                  <button
                    type="button"
                    aria-disabled={resend.isPending}
                    onClick={() =>
                      !resend.isPending &&
                      resend.mutate(e.id, {
                        onSuccess: () => announce(`Lien de confirmation renvoyé à ${e.email}.`),
                        onError: (x) => announce(raison(x, "Le lien n'a pas pu être renvoyé. Réessaie dans un instant."), true),
                      })
                    }
                    className={secondaire}
                  >
                    Renvoyer le lien
                  </button>
                )}
                <button
                  id={idGeste(e.id, "remove")}
                  type="button"
                  aria-expanded={confirme?.id === e.id && confirme.geste === "remove"}
                  onClick={() => setConfirme({ id: e.id, geste: "remove" })}
                  className={`${secondaire} text-danger-700`}
                >
                  Retirer
                </button>
              </div>
              {confirme?.id === e.id && (
                <ConfirmationEnLigne
                  nommeeParLaQuestion
                  danger={confirme.geste === "remove"}
                  texte={
                    confirme.geste === "remove"
                      ? `Retirer ${e.email} ? Elle ne permettra plus de se connecter.`
                      : `Les notifications partiront désormais à ${e.email}. L'adresse principale actuelle reste une adresse secondaire.`
                  }
                  libelle={confirme.geste === "remove" ? "Retirer" : "Rendre principale"}
                  envoi={remove.isPending || primary.isPending}
                  onConfirmer={() => confirmer(e)}
                  onAnnuler={() => {
                    const retour = idGeste(e.id, confirme.geste);
                    setConfirme(null);
                    focusApres(retour);
                  }}
                  testId="compte-adresse-confirmation"
                />
              )}
            </li>
          ))}
        </ul>
      )}

      <form onSubmit={ajouter} className="flex min-w-0 flex-col gap-2" noValidate>
        <label htmlFor={idAjout} className={etiquette}>
          Ajouter une adresse
        </label>
        <div className="flex min-w-0 flex-wrap gap-2">
          <input
            id={idAjout}
            type="email"
            autoComplete="off"
            value={nouvelle}
            onChange={(e) => (setNouvelle(e.target.value), erreur.effacer(idAjout))}
            placeholder="autre.adresse@exemple.org"
            {...decrit(erreur, idAjout, `${idAjout}-aide`)}
            className={`${champ} min-w-0 flex-1 basis-60`}
            data-testid="compte-email-ajout"
          />
          <Enregistrer pending={add.isPending} testId="compte-email-ajouter">
            Ajouter l'adresse
          </Enregistrer>
        </div>
        {erreur.message(idAjout)}
        <p id={`${idAjout}-aide`} className={aide}>
          Un lien de confirmation part à l'adresse ajoutée ; elle sert dès qu'on l'a suivi.
        </p>
      </form>
      <Announcement message={message} alertRef={alertRef} />
    </Bloc>
  );
}

// ── Mot de passe ───────────────────────────────────────────────────────────

export function MotDePasse() {
  return <CadreCompte section="password">{(a) => <MotDePasseFormulaire email={a.email} />}</CadreCompte>;
}

const VIDE = { current_password: "", password: "", password_confirmation: "" };

function MotDePasseFormulaire({ email }: { email: string }) {
  const [v, setV] = useState(VIDE);
  const change = useChangePassword();
  const [message, announce, alertRef] = useAnnouncement();
  const id = useId();
  const erreur = useErreurChamp();
  const idDe = (cle: keyof typeof VIDE) => `${id}-${cle}`;
  const champs: { cle: keyof typeof VIDE; libelle: string; auto: string }[] = [
    { cle: "current_password", libelle: "Mot de passe actuel", auto: "current-password" },
    { cle: "password", libelle: "Nouveau mot de passe", auto: "new-password" },
    { cle: "password_confirmation", libelle: "Confirme le nouveau mot de passe", auto: "new-password" },
  ];
  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (change.isPending) return;
    // Ce que le serveur refuserait, dit sur le bon champ avant l'envoi.
    if (!v.current_password) return erreur.poser(idDe("current_password"), "Écris ton mot de passe actuel.");
    if (!v.password) return erreur.poser(idDe("password"), "Choisis un nouveau mot de passe.");
    if (v.password !== v.password_confirmation) return erreur.poser(idDe("password_confirmation"), "La confirmation ne correspond pas au nouveau mot de passe.");
    change.mutate(v, {
      onSuccess: () => {
        setV(VIDE);
        announce("Ton mot de passe a été modifié.");
      },
      onError: (x) => {
        const f = champFautif(x);
        const repli = "Le mot de passe n'a pas pu être modifié. Réessaie dans un instant.";
        // Le refus va sur son champ (message et focus) ; sans champ, l'alerte générale.
        if (f === "current_password" || f === "password") erreur.poser(idDe(f), raison(x, repli));
        else announce(raison(x, repli), true);
      },
    });
  };
  return (
    <Bloc titre="Mot de passe" testId="compte-mot-de-passe">
      <form onSubmit={submit} className="flex min-w-0 flex-col gap-4 sm:max-w-md" noValidate>
        {/* L'identifiant, caché, aide le gestionnaire de mots de passe à ranger le nouveau. */}
        <input type="email" autoComplete="username" value={email} readOnly hidden aria-hidden="true" tabIndex={-1} />
        {champs.map((c) => (
          <div key={c.cle} className="flex min-w-0 flex-col gap-1">
            <label htmlFor={idDe(c.cle)} className={etiquette}>
              {c.libelle}
            </label>
            <input
              id={idDe(c.cle)}
              type="password"
              autoComplete={c.auto}
              maxLength={72}
              value={v[c.cle]}
              onChange={(e) => (setV({ ...v, [c.cle]: e.target.value }), erreur.effacer(idDe(c.cle)))}
              {...decrit(erreur, idDe(c.cle))}
              className={champ}
              data-testid={`compte-${c.cle}`}
            />
            {erreur.message(idDe(c.cle))}
          </div>
        ))}
        <Announcement message={message} alertRef={alertRef} />
        <Enregistrer pending={change.isPending} testId="compte-mot-de-passe-enregistrer">
          Changer le mot de passe
        </Enregistrer>
      </form>
    </Bloc>
  );
}

// ── Jetons API ─────────────────────────────────────────────────────────────

export function JetonsApi() {
  return <CadreCompte section="api_tokens">{() => <JetonsContenu />}</CadreCompte>;
}

function JetonsContenu() {
  const requete = useApiTokens();
  const create = useCreateApiToken();
  const revoke = useRevokeApiToken();
  const [nom, setNom] = useState("");
  const [scopes, setScopes] = useState<string[]>(["projecto"]);
  const [secret, setSecret] = useState<{ nom: string; jeton: string } | null>(null);
  const [copie, setCopie] = useState(false);
  const [revocation, setRevocation] = useState<number | null>(null);
  const [message, announce, alertRef] = useAnnouncement();
  const focusApres = useFocusApres();
  const id = useId();
  const erreur = useErreurChamp();
  const idNom = `${id}-nom`;
  // Le premier accès porte le focus d'une erreur sur les accès ; le groupe porte l'état.
  const idAcces = `${id}-acces`;
  const champSecret = useRef<HTMLInputElement>(null);
  const mcp = `${window.location.origin}/mcp`;

  if (requete.isPending) {
    return (
      <p role="status" className="m-0 text-loam-600">
        Chargement…
      </p>
    );
  }
  if (!requete.data) {
    return (
      <p role="alert" className="m-0 font-bold text-danger-700">
        {raison(requete.error, "Impossible de charger tes jetons.")}
      </p>
    );
  }
  const d = requete.data;

  const creer = (e: FormEvent) => {
    e.preventDefault();
    if (create.isPending) return;
    if (!nom.trim()) return erreur.poser(idNom, "Dis à quoi sert ce jeton.");
    if (scopes.length === 0) return erreur.poser(idAcces, "Choisis au moins un accès pour ce jeton.");
    create.mutate(
      { name: nom.trim(), scopes },
      {
        onSuccess: (r) => {
          setNom("");
          setCopie(false);
          setSecret({ nom: r.created.name, jeton: r.raw_token });
          announce(`Jeton « ${r.created.name} » créé. Copie-le maintenant : il ne sera plus affiché.`);
          focusApres(() => champSecret.current);
        },
        onError: (x) => {
          const repli = "Le jeton n'a pas pu être créé. Réessaie dans un instant.";
          if (champFautif(x) === "name") erreur.poser(idNom, raison(x, repli));
          else if (x instanceof ApiError && (x.details as { error?: { code?: string } }).error?.code === "no_scope") erreur.poser(idAcces, raison(x, repli));
          else announce(raison(x, repli), true);
        },
      },
    );
  };
  const copier = async () => {
    if (!secret) return;
    try {
      await navigator.clipboard.writeText(secret.jeton);
      setCopie(true);
      announce("Jeton copié.");
    } catch {
      champSecret.current?.select();
      announce("La copie automatique a échoué : le jeton est sélectionné, copie-le avec ton clavier.", true);
    }
  };
  const revoquer = (t: ApiTokenRow) => {
    if (revoke.isPending) return;
    revoke.mutate(t.id, {
      onSuccess: () => {
        setRevocation(null);
        announce(`Jeton « ${t.name} » révoqué.`);
        // Le bouton disparaît avec la révocation : le focus va au nom du jeton.
        focusApres(`${id}-jeton-${t.id}`);
      },
      onError: (x) => announce(raison(x, "Le jeton n'a pas pu être révoqué. Réessaie dans un instant."), true),
    });
  };

  return (
    <>
      <p className="m-0 max-w-2xl text-loam-700">
        Un jeton te laisse piloter My Semisto depuis un script, un agent ou la ligne de commande, avec exactement les droits que tu as ici. Il s'affiche une seule fois
        à sa création : copie-le tout de suite.
      </p>

      <Bloc titre="Connecter Claude (ou un autre assistant MCP)" testId="compte-mcp">
        <p className={aide}>
          Ajoute un connecteur personnalisé avec cette adresse. My Semisto te demandera ton accord, puis le jeton de l'assistant apparaîtra dans la liste ci-dessous, où
          tu pourras le révoquer.
        </p>
        <code className="block break-all rounded-xl bg-loam-900/5 px-3 py-2 text-sm text-loam-900">{mcp}</code>
      </Bloc>

      {secret && (
        <section aria-labelledby={`${id}-secret-titre`} className="flex min-w-0 flex-col gap-3 rounded-[22px] bg-success-50 p-5 ring-1 ring-inset ring-success-100 sm:p-6" data-testid="compte-jeton-secret">
          <h3 id={`${id}-secret-titre`} className="m-0 text-lg font-black text-loam-900">
            Ton jeton « {secret.nom} »
          </h3>
          <p className={aide}>Copie-le maintenant : il ne sera plus jamais affiché. Si tu le perds, révoque-le et crée-en un autre.</p>
          <label htmlFor={`${id}-secret`} className="sr-only">
            Le jeton « {secret.nom} »
          </label>
          <input
            ref={champSecret}
            id={`${id}-secret`}
            readOnly
            value={secret.jeton}
            onFocus={(e) => e.currentTarget.select()}
            className={`${champ} font-mono text-sm`}
            data-testid="compte-jeton-valeur"
          />
          <div className="flex flex-wrap gap-2">
            <button type="button" onClick={() => void copier()} className={`${bouton} bg-brand-600 text-white`}>
              {copie ? "Copié" : "Copier le jeton"}
            </button>
            <button type="button" onClick={() => (setSecret(null), focusApres(idNom))} className={secondaire}>
              J'ai copié mon jeton
            </button>
          </div>
        </section>
      )}

      <Bloc titre="Mes jetons" testId="compte-jetons">
        {d.tokens.length === 0 ? (
          <p className={aide}>Aucun jeton pour l'instant.</p>
        ) : (
          <ul className="m-0 flex list-none flex-col gap-3 p-0">
            {d.tokens.map((t) => (
              <li key={t.id} className="flex min-w-0 flex-col gap-2 rounded-xl bg-loam-900/5 p-3" data-testid={`compte-jeton-${t.id}`}>
                <div className="flex min-w-0 flex-wrap items-center gap-x-3 gap-y-1">
                  <span id={`${id}-jeton-${t.id}`} tabIndex={-1} className="break-all rounded font-bold text-loam-900 focus:outline-2 focus:outline-offset-2 focus:outline-brand-600">
                    {t.name}
                  </span>
                  <span className="text-sm text-loam-700">{t.revoked ? "révoqué" : "actif"}</span>
                  <span className="text-sm text-loam-600">{t.last_used}</span>
                </div>
                <p className="m-0 text-sm text-loam-700">Accès : {t.scopes.join(", ")}</p>
                {!t.revoked &&
                  (revocation === t.id ? (
                    <ConfirmationEnLigne
                      nommeeParLaQuestion
                      danger
                      texte={`Révoquer « ${t.name} » ? Ce qui s'en sert perdra l'accès tout de suite.`}
                      libelle="Révoquer"
                      envoi={revoke.isPending}
                      onConfirmer={() => revoquer(t)}
                      onAnnuler={() => {
                        setRevocation(null);
                        focusApres(`${id}-revoquer-${t.id}`);
                      }}
                    />
                  ) : (
                    <button
                      id={`${id}-revoquer-${t.id}`}
                      type="button"
                      onClick={() => setRevocation(t.id)}
                      aria-label={`Révoquer « ${t.name} »`}
                      className={`${secondaire} self-start text-danger-700`}
                    >
                      Révoquer
                    </button>
                  ))}
              </li>
            ))}
          </ul>
        )}
      </Bloc>

      <Bloc titre="Créer un jeton" testId="compte-jeton-creer">
        <form onSubmit={creer} className="flex min-w-0 flex-col gap-4" noValidate>
          <div className="flex min-w-0 flex-col gap-1">
            <label htmlFor={idNom} className={etiquette}>
              À quoi sert-il ?
            </label>
            <input
              id={idNom}
              value={nom}
              onChange={(e) => (setNom(e.target.value), erreur.effacer(idNom))}
              placeholder="ex. terranova-cli sur mon portable"
              {...decrit(erreur, idNom)}
              className={champ}
              data-testid="compte-jeton-nom"
            />
            {erreur.message(idNom)}
          </div>
          <fieldset
            className="m-0 flex min-w-0 flex-col gap-1 border-0 p-0"
            aria-invalid={erreur.marque(idAcces)["aria-invalid"]}
            aria-describedby={[erreur.marque(idAcces)["aria-describedby"], d.out_of_reach.length > 0 ? `${id}-hors` : null].filter(Boolean).join(" ") || undefined}
          >
            <legend className={`${etiquette} p-0`}>Ce que ce jeton pourra atteindre</legend>
            <div className="flex flex-wrap gap-x-4">
              {d.grantable_scopes.map((s, i) => (
                <label key={s} className={ligneChoix}>
                  <input
                    id={i === 0 ? idAcces : undefined}
                    type="checkbox"
                    checked={scopes.includes(s)}
                    onChange={(e) => (setScopes(e.target.checked ? [...scopes, s] : scopes.filter((x) => x !== s)), erreur.effacer(idAcces))}
                    className={caseACocher}
                    data-testid={`compte-jeton-acces-${s}`}
                  />
                  {s}
                </label>
              ))}
            </div>
            {erreur.message(idAcces)}
            {d.out_of_reach.length > 0 && (
              <p id={`${id}-hors`} className={aide}>
                Hors de ta portée pour l'instant : {d.out_of_reach.join(", ")}. Un admin du hub peut t'ouvrir ces accès. Un jeton ne peut jamais donner plus que ce que
                tu as toi-même.
              </p>
            )}
          </fieldset>
          <Enregistrer pending={create.isPending} testId="compte-jeton-creer-bouton">
            Créer un jeton
          </Enregistrer>
        </form>
      </Bloc>
      <Announcement message={message} alertRef={alertRef} />
    </>
  );
}
