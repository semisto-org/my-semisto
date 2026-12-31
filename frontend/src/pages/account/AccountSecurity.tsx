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
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { buttonClass, field as fieldClass, label as labelClass, reason, useFocusAfter } from "../hub/SettingsLayout";
import { Announcement, useAnnouncement } from "../hub/SimpleSettings";
import { help as helpClass, Block, AccountFrame, checkbox as checkboxClass, Save, choiceRow as choiceRowClass, useFieldError } from "./Account";

// « Mon compte » v2 : les portes d'accès au compte, d'après les écrans v1
// (profil, mot de passe, jetons API). Le serveur les réserve à l'écran et les
// refuse sous impersonation (AccountSecurityController) ; la page dit son refus.

const secondaryClass = `${buttonClass} bg-white text-encre ring-1 ring-inset ring-encre/15 hover:bg-survol-liste aria-disabled:opacity-60`;

// Le champ fautif d'un refus 422 (`field`), pour y porter le focus et le message.
function faultyField(x: unknown): string | null {
  if (!(x instanceof ApiError)) return null;
  return (x.details as { error?: { field?: string } }).error?.field ?? null;
}

// Les attributs d'un champ qui peut porter une erreur : aria-invalid, et son
// message (s'il y en a un) avant son aide dans aria-describedby.
function described(error: ReturnType<typeof useFieldError>, field: string, helpId?: string) {
  const m = error.mark(field);
  return { "aria-invalid": m["aria-invalid"], "aria-describedby": [m["aria-describedby"], helpId].filter(Boolean).join(" ") || undefined };
}

// ── Adresses e-mail (Profil) ──────────────────────────────────────────────

export function BlockEmails({ a }: { a: Account }) {
  const [main, setMain] = useState(a.email);
  const [password, setPassword] = useState("");
  const [fresh, setNew] = useState("");
  const [confirmed, setConfirmed] = useState<{ id: number; gesture: "remove" | "primary" } | null>(null);
  const save = useSaveEmail();
  const add = useAddEmail();
  const remove = useRemoveEmail();
  const resend = useResendEmail();
  const primary = useMakePrimaryEmail();
  const [message, announce, alertRef] = useAnnouncement();
  const focusAfter = useFocusAfter();
  const id = useId();
  const actionId = (e: number, action: string) => `${id}-${action}-${e}`;
  const error = useFieldError();
  const mainId = `${id}-principale`;
  const passwordId = `${id}-mot-de-passe`;
  const additionId = `${id}-ajout`;
  // Un refus du serveur qui nomme son champ va sur ce champ ; sinon, l'alerte générale.
  const refuse = (x: unknown, fields: Record<string, string>, fallback: string) => {
    const f = faultyField(x);
    if (f && fields[f]) error.set(fields[f], reason(x, fallback));
    else announce(reason(x, fallback), true);
  };

  const submitSave = (e: FormEvent) => {
    e.preventDefault();
    if (save.isPending) return;
    if (!main.trim()) return error.set(mainId, "Écris ton adresse principale.");
    if (!password) return error.set(passwordId, "Écris ton mot de passe actuel pour changer d'adresse.");
    save.mutate(
      { email_address: main.trim(), current_password: password },
      {
        onSuccess: (r) => {
          setMain(r.email);
          setPassword("");
          announce(`Adresse principale enregistrée : ${r.email}.`);
        },
        onError: (x) =>
          refuse(x, { current_password: passwordId, email_address: mainId }, "L'adresse n'a pas pu être enregistrée. Réessaie dans un instant."),
      },
    );
  };
  const addIt = (e: FormEvent) => {
    e.preventDefault();
    if (add.isPending) return;
    const email = fresh.trim();
    if (!email) return error.set(additionId, "Écris l'adresse à ajouter.");
    add.mutate(email, {
      onSuccess: () => {
        setNew("");
        announce(`Lien de confirmation envoyé à ${email}.`);
      },
      onError: (x) => refuse(x, { email: additionId }, "L'adresse n'a pas pu être ajoutée. Réessaie dans un instant."),
    });
  };
  const confirm = (email: Account["secondary_emails"][number]) => {
    if (!confirmed) return;
    const action = confirmed.gesture === "remove" ? remove : primary;
    if (action.isPending) return;
    action.mutate(email.id, {
      onSuccess: (r) => {
        setConfirmed(null);
        if (confirmed.gesture === "remove") {
          announce(`${email.email} est retirée.`);
          // La ligne disparaît : le focus va au champ d'ajout.
          focusAfter(additionId);
        } else {
          setMain(r.email);
          announce(`${email.email} est maintenant l'adresse principale.`);
          focusAfter(mainId);
        }
      },
      onError: (x) => announce(reason(x, "Le geste n'a pas pu être fait. Réessaie dans un instant."), true),
    });
  };

  return (
    <Block title="Adresses e-mail" intro="Tu peux te connecter avec chacune de ces adresses. Les notifications partent toujours à l'adresse principale." testId="compte-adresses">
      <form onSubmit={submitSave} className="flex min-w-0 flex-col gap-3" noValidate>
        <div className="flex min-w-0 flex-col gap-1">
          <label htmlFor={mainId} className={labelClass}>
            Adresse principale
          </label>
          <input
            id={mainId}
            type="email"
            autoComplete="email"
            value={main}
            onChange={(e) => (setMain(e.target.value), error.clear(mainId))}
            {...described(error, mainId, `${mainId}-aide`)}
            className={fieldClass}
            data-testid="compte-email"
          />
          {error.message(mainId)}
          <p id={`${mainId}-aide`} className={helpClass}>
            Ton adresse principale : c'est là que partent les notifications.
          </p>
        </div>
        <div className="flex min-w-0 flex-col gap-1">
          <label htmlFor={passwordId} className={labelClass}>
            Mot de passe actuel
          </label>
          <input
            id={passwordId}
            type="password"
            autoComplete="current-password"
            maxLength={72}
            value={password}
            onChange={(e) => (setPassword(e.target.value), error.clear(passwordId))}
            {...described(error, passwordId, `${passwordId}-aide`)}
            className={`${fieldClass} sm:max-w-md`}
            data-testid="compte-email-mot-de-passe"
          />
          {error.message(passwordId)}
          <p id={`${passwordId}-aide`} className={helpClass}>
            Demandé pour changer d'adresse principale : c'est là que part le lien pour réinitialiser ton mot de passe.
          </p>
        </div>
        <Save pending={save.isPending} testId="compte-email-enregistrer">
          Changer d'adresse
        </Save>
      </form>

      {a.secondary_emails.length > 0 && (
        <ul className="m-0 flex list-none flex-col gap-3 p-0" aria-label="Autres adresses" data-testid="compte-secondaires">
          {a.secondary_emails.map((e) => (
            <li key={e.id} className="flex min-w-0 flex-col gap-2 rounded-xl bg-encre/5 p-3">
              <p className="m-0 flex min-w-0 flex-wrap items-center gap-x-2 text-[15px]">
                <span className="break-all font-bold text-encre">{e.email}</span>
                <span className="text-sm text-texte-discret">{e.confirmed ? "Confirmée" : "En attente de confirmation"}</span>
              </p>
              <div className="flex flex-wrap gap-2">
                {e.confirmed ? (
                  <button
                    id={actionId(e.id, "primary")}
                    type="button"
                    aria-expanded={confirmed?.id === e.id && confirmed.gesture === "primary"}
                    onClick={() => setConfirmed({ id: e.id, gesture: "primary" })}
                    className={secondaryClass}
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
                        onError: (x) => announce(reason(x, "Le lien n'a pas pu être renvoyé. Réessaie dans un instant."), true),
                      })
                    }
                    className={secondaryClass}
                  >
                    Renvoyer le lien
                  </button>
                )}
                <button
                  id={actionId(e.id, "remove")}
                  type="button"
                  aria-expanded={confirmed?.id === e.id && confirmed.gesture === "remove"}
                  onClick={() => setConfirmed({ id: e.id, gesture: "remove" })}
                  className={`${secondaryClass} text-alerte`}
                >
                  Retirer
                </button>
              </div>
              {confirmed?.id === e.id && (
                <ConfirmationOnline
                  namedByQuestion
                  danger={confirmed.gesture === "remove"}
                  text={
                    confirmed.gesture === "remove"
                      ? `Retirer ${e.email} ? Elle ne permettra plus de se connecter.`
                      : `Les notifications partiront désormais à ${e.email}. L'adresse principale actuelle reste une adresse secondaire.`
                  }
                  label={confirmed.gesture === "remove" ? "Retirer" : "Rendre principale"}
                  sending={remove.isPending || primary.isPending}
                  onConfirm={() => confirm(e)}
                  onCancel={() => {
                    const back = actionId(e.id, confirmed.gesture);
                    setConfirmed(null);
                    focusAfter(back);
                  }}
                  testId="compte-adresse-confirmation"
                />
              )}
            </li>
          ))}
        </ul>
      )}

      <form onSubmit={addIt} className="flex min-w-0 flex-col gap-2" noValidate>
        <label htmlFor={additionId} className={labelClass}>
          Ajouter une adresse
        </label>
        <div className="flex min-w-0 flex-wrap gap-2">
          <input
            id={additionId}
            type="email"
            autoComplete="off"
            value={fresh}
            onChange={(e) => (setNew(e.target.value), error.clear(additionId))}
            placeholder="autre.adresse@exemple.org"
            {...described(error, additionId, `${additionId}-aide`)}
            className={`${fieldClass} min-w-0 flex-1 basis-60`}
            data-testid="compte-email-ajout"
          />
          <Save pending={add.isPending} testId="compte-email-ajouter">
            Ajouter l'adresse
          </Save>
        </div>
        {error.message(additionId)}
        <p id={`${additionId}-aide`} className={helpClass}>
          Un lien de confirmation part à l'adresse ajoutée ; elle sert dès qu'on l'a suivi.
        </p>
      </form>
      <Announcement message={message} alertRef={alertRef} />
    </Block>
  );
}

// ── Mot de passe ───────────────────────────────────────────────────────────

export function Password() {
  return <AccountFrame section="password">{(a) => <FormPassword email={a.email} />}</AccountFrame>;
}

const EMPTY = { current_password: "", password: "", password_confirmation: "" };

function FormPassword({ email }: { email: string }) {
  const [v, setV] = useState(EMPTY);
  const change = useChangePassword();
  const [message, announce, alertRef] = useAnnouncement();
  const id = useId();
  const error = useFieldError();
  const idOf = (key: keyof typeof EMPTY) => `${id}-${key}`;
  const fields: { key: keyof typeof EMPTY; label: string; auto: string }[] = [
    { key: "current_password", label: "Mot de passe actuel", auto: "current-password" },
    { key: "password", label: "Nouveau mot de passe", auto: "new-password" },
    { key: "password_confirmation", label: "Confirme le nouveau mot de passe", auto: "new-password" },
  ];
  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (change.isPending) return;
    // Ce que le serveur refuserait, dit sur le bon champ avant l'envoi.
    if (!v.current_password) return error.set(idOf("current_password"), "Écris ton mot de passe actuel.");
    if (!v.password) return error.set(idOf("password"), "Choisis un nouveau mot de passe.");
    if (v.password !== v.password_confirmation) return error.set(idOf("password_confirmation"), "La confirmation ne correspond pas au nouveau mot de passe.");
    change.mutate(v, {
      onSuccess: () => {
        setV(EMPTY);
        announce("Ton mot de passe a été modifié.");
      },
      onError: (x) => {
        const f = faultyField(x);
        const fallback = "Le mot de passe n'a pas pu être modifié. Réessaie dans un instant.";
        // Le refus va sur son champ (message et focus) ; sans champ, l'alerte générale.
        if (f === "current_password" || f === "password") error.set(idOf(f), reason(x, fallback));
        else announce(reason(x, fallback), true);
      },
    });
  };
  return (
    <Block title="Mot de passe" testId="compte-mot-de-passe">
      <form onSubmit={submit} className="flex min-w-0 flex-col gap-4 sm:max-w-md" noValidate>
        {/* L'identifiant, caché, aide le gestionnaire de mots de passe à ranger le nouveau. */}
        <input type="email" autoComplete="username" value={email} readOnly hidden aria-hidden="true" tabIndex={-1} />
        {fields.map((c) => (
          <div key={c.key} className="flex min-w-0 flex-col gap-1">
            <label htmlFor={idOf(c.key)} className={labelClass}>
              {c.label}
            </label>
            <input
              id={idOf(c.key)}
              type="password"
              autoComplete={c.auto}
              maxLength={72}
              value={v[c.key]}
              onChange={(e) => (setV({ ...v, [c.key]: e.target.value }), error.clear(idOf(c.key)))}
              {...described(error, idOf(c.key))}
              className={fieldClass}
              data-testid={`compte-${c.key}`}
            />
            {error.message(idOf(c.key))}
          </div>
        ))}
        <Announcement message={message} alertRef={alertRef} />
        <Save pending={change.isPending} testId="compte-mot-de-passe-enregistrer">
          Changer le mot de passe
        </Save>
      </form>
    </Block>
  );
}

// ── Jetons API ─────────────────────────────────────────────────────────────

export function ApiTokens() {
  return <AccountFrame section="api_tokens">{() => <ContentTokens />}</AccountFrame>;
}

function ContentTokens() {
  const query = useApiTokens();
  const create = useCreateApiToken();
  const revoke = useRevokeApiToken();
  const [name, setName] = useState("");
  const [scopes, setScopes] = useState<string[]>(["projecto"]);
  const [secret, setSecret] = useState<{ name: string; token: string } | null>(null);
  const [copied, setCopy] = useState(false);
  const [revocation, setRevocation] = useState<number | null>(null);
  const [message, announce, alertRef] = useAnnouncement();
  const focusAfter = useFocusAfter();
  const id = useId();
  const error = useFieldError();
  const nameId = `${id}-nom`;
  // Le premier accès porte le focus d'une erreur sur les accès ; le groupe porte l'état.
  const accessId = `${id}-acces`;
  const secretField = useRef<HTMLInputElement>(null);
  const mcp = `${window.location.origin}/mcp`;

  if (query.isPending) {
    return (
      <p role="status" className="m-0 text-texte-discret">
        Chargement…
      </p>
    );
  }
  if (!query.data) {
    return (
      <p role="alert" className="m-0 font-bold text-alerte">
        {reason(query.error, "Impossible de charger tes jetons.")}
      </p>
    );
  }
  const d = query.data;

  const createIt = (e: FormEvent) => {
    e.preventDefault();
    if (create.isPending) return;
    if (!name.trim()) return error.set(nameId, "Dis à quoi sert ce jeton.");
    if (scopes.length === 0) return error.set(accessId, "Choisis au moins un accès pour ce jeton.");
    create.mutate(
      { name: name.trim(), scopes },
      {
        onSuccess: (r) => {
          setName("");
          setCopy(false);
          setSecret({ name: r.created.name, token: r.raw_token });
          announce(`Jeton « ${r.created.name} » créé. Copie-le maintenant : il ne sera plus affiché.`);
          focusAfter(() => secretField.current);
        },
        onError: (x) => {
          const fallback = "Le jeton n'a pas pu être créé. Réessaie dans un instant.";
          if (faultyField(x) === "name") error.set(nameId, reason(x, fallback));
          else if (x instanceof ApiError && (x.details as { error?: { code?: string } }).error?.code === "no_scope") error.set(accessId, reason(x, fallback));
          else announce(reason(x, fallback), true);
        },
      },
    );
  };
  const copy = async () => {
    if (!secret) return;
    try {
      await navigator.clipboard.writeText(secret.token);
      setCopy(true);
      announce("Jeton copié.");
    } catch {
      secretField.current?.select();
      announce("La copie automatique a échoué : le jeton est sélectionné, copie-le avec ton clavier.", true);
    }
  };
  const revokeIt = (t: ApiTokenRow) => {
    if (revoke.isPending) return;
    revoke.mutate(t.id, {
      onSuccess: () => {
        setRevocation(null);
        announce(`Jeton « ${t.name} » révoqué.`);
        // Le bouton disparaît avec la révocation : le focus va au nom du jeton.
        focusAfter(`${id}-jeton-${t.id}`);
      },
      onError: (x) => announce(reason(x, "Le jeton n'a pas pu être révoqué. Réessaie dans un instant."), true),
    });
  };

  return (
    <>
      <p className="m-0 max-w-2xl text-encre-douce">
        Un jeton te laisse piloter My Semisto depuis un script, un agent ou la ligne de commande, avec exactement les droits que tu as ici. Il s'affiche une seule fois
        à sa création : copie-le tout de suite.
      </p>

      <Block title="Connecter Claude (ou un autre assistant MCP)" testId="compte-mcp">
        <p className={helpClass}>
          Ajoute un connecteur personnalisé avec cette adresse. My Semisto te demandera ton accord, puis le jeton de l'assistant apparaîtra dans la liste ci-dessous, où
          tu pourras le révoquer.
        </p>
        <code className="block break-all rounded-xl bg-encre/5 px-3 py-2 text-sm text-encre">{mcp}</code>
      </Block>

      {secret && (
        <section aria-labelledby={`${id}-secret-titre`} className="flex min-w-0 flex-col gap-3 rounded-[22px] bg-tuile-pousse p-5 ring-1 ring-inset ring-ton-succes/20 sm:p-6" data-testid="compte-jeton-secret">
          <h3 id={`${id}-secret-titre`} className="m-0 text-lg font-black text-encre">
            Ton jeton « {secret.name} »
          </h3>
          <p className={helpClass}>Copie-le maintenant : il ne sera plus jamais affiché. Si tu le perds, révoque-le et crée-en un autre.</p>
          <label htmlFor={`${id}-secret`} className="sr-only">
            Le jeton « {secret.name} »
          </label>
          <input
            ref={secretField}
            id={`${id}-secret`}
            readOnly
            value={secret.token}
            onFocus={(e) => e.currentTarget.select()}
            className={`${fieldClass} font-mono text-sm`}
            data-testid="compte-jeton-valeur"
          />
          <div className="flex flex-wrap gap-2">
            <button type="button" onClick={() => void copy()} className={`${buttonClass} bg-encre text-white`}>
              {copied ? "Copié" : "Copier le jeton"}
            </button>
            <button type="button" onClick={() => (setSecret(null), focusAfter(nameId))} className={secondaryClass}>
              J'ai copié mon jeton
            </button>
          </div>
        </section>
      )}

      <Block title="Mes jetons" testId="compte-jetons">
        {d.tokens.length === 0 ? (
          <p className={helpClass}>Aucun jeton pour l'instant.</p>
        ) : (
          <ul className="m-0 flex list-none flex-col gap-3 p-0">
            {d.tokens.map((t) => (
              <li key={t.id} className="flex min-w-0 flex-col gap-2 rounded-xl bg-encre/5 p-3" data-testid={`compte-jeton-${t.id}`}>
                <div className="flex min-w-0 flex-wrap items-center gap-x-3 gap-y-1">
                  <span id={`${id}-jeton-${t.id}`} tabIndex={-1} className="break-all rounded font-bold text-encre focus:outline-2 focus:outline-offset-2 focus:outline-prune">
                    {t.name}
                  </span>
                  <span className="text-sm text-encre-douce">{t.revoked ? "révoqué" : "actif"}</span>
                  <span className="text-sm text-texte-discret">{t.last_used}</span>
                </div>
                <p className="m-0 text-sm text-encre-douce">Accès : {t.scopes.join(", ")}</p>
                {!t.revoked &&
                  (revocation === t.id ? (
                    <ConfirmationOnline
                      namedByQuestion
                      danger
                      text={`Révoquer « ${t.name} » ? Ce qui s'en sert perdra l'accès tout de suite.`}
                      label="Révoquer"
                      sending={revoke.isPending}
                      onConfirm={() => revokeIt(t)}
                      onCancel={() => {
                        setRevocation(null);
                        focusAfter(`${id}-revoquer-${t.id}`);
                      }}
                    />
                  ) : (
                    <button
                      id={`${id}-revoquer-${t.id}`}
                      type="button"
                      onClick={() => setRevocation(t.id)}
                      aria-label={`Révoquer « ${t.name} »`}
                      className={`${secondaryClass} self-start text-alerte`}
                    >
                      Révoquer
                    </button>
                  ))}
              </li>
            ))}
          </ul>
        )}
      </Block>

      <Block title="Créer un jeton" testId="compte-jeton-creer">
        <form onSubmit={createIt} className="flex min-w-0 flex-col gap-4" noValidate>
          <div className="flex min-w-0 flex-col gap-1">
            <label htmlFor={nameId} className={labelClass}>
              À quoi sert-il ?
            </label>
            <input
              id={nameId}
              value={name}
              onChange={(e) => (setName(e.target.value), error.clear(nameId))}
              placeholder="ex. terranova-cli sur mon portable"
              {...described(error, nameId)}
              className={fieldClass}
              data-testid="compte-jeton-nom"
            />
            {error.message(nameId)}
          </div>
          <fieldset
            className="m-0 flex min-w-0 flex-col gap-1 border-0 p-0"
            aria-invalid={error.mark(accessId)["aria-invalid"]}
            aria-describedby={[error.mark(accessId)["aria-describedby"], d.out_of_reach.length > 0 ? `${id}-hors` : null].filter(Boolean).join(" ") || undefined}
          >
            <legend className={`${labelClass} p-0`}>Ce que ce jeton pourra atteindre</legend>
            <div className="flex flex-wrap gap-x-4">
              {d.grantable_scopes.map((s, i) => (
                <label key={s} className={choiceRowClass}>
                  <input
                    id={i === 0 ? accessId : undefined}
                    type="checkbox"
                    checked={scopes.includes(s)}
                    onChange={(e) => (setScopes(e.target.checked ? [...scopes, s] : scopes.filter((x) => x !== s)), error.clear(accessId))}
                    className={checkboxClass}
                    data-testid={`compte-jeton-acces-${s}`}
                  />
                  {s}
                </label>
              ))}
            </div>
            {error.message(accessId)}
            {d.out_of_reach.length > 0 && (
              <p id={`${id}-hors`} className={helpClass}>
                Hors de ta portée pour l'instant : {d.out_of_reach.join(", ")}. Un admin du hub peut t'ouvrir ces accès. Un jeton ne peut jamais donner plus que ce que
                tu as toi-même.
              </p>
            )}
          </fieldset>
          <Save pending={create.isPending} testId="compte-jeton-creer-bouton">
            Créer un jeton
          </Save>
        </form>
      </Block>
      <Announcement message={message} alertRef={alertRef} />
    </>
  );
}
