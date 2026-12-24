// Signing in with Google to connect a mailbox: the logo of the button, and what
// Google or our own checks refused on the way back (`?refused=`).

export const GOOGLE = (
  <svg width="16" height="16" viewBox="0 0 24 24" aria-hidden="true">
    <path fill="#4285F4" d="M23 12.3c0-.8-.1-1.6-.2-2.3H12v4.5h6.2a5.3 5.3 0 0 1-2.3 3.5v2.9h3.7c2.2-2 3.4-5 3.4-8.6z" />
    <path fill="#34A853" d="M12 23.5c3.1 0 5.7-1 7.6-2.8l-3.7-2.9c-1 .7-2.3 1.1-3.9 1.1-3 0-5.5-2-6.4-4.7H1.8v3a11.5 11.5 0 0 0 10.2 6.3z" />
    <path fill="#FBBC05" d="M5.6 14.2a6.9 6.9 0 0 1 0-4.4v-3H1.8a11.5 11.5 0 0 0 0 10.4z" />
    <path fill="#EA4335" d="M12 5.1c1.7 0 3.2.6 4.4 1.7l3.3-3.3A11.5 11.5 0 0 0 1.8 6.8l3.8 3C6.5 7.1 9 5.1 12 5.1z" />
  </svg>
);

const REFUSALS: Record<string, string> = {
  cancelled: "Connexion annulée : aucune boîte n'a été ajoutée.",
  expired: "La demande de connexion n'est plus valable. Recommence depuis cette page.",
  scope_missing: "Google n'a pas donné le droit de lire et d'envoyer les emails. Recommence en gardant la case cochée.",
  other_address: "Tu t'es connecté·e avec une autre adresse que celle de la boîte à reconnecter. Choisis la bonne adresse chez Google.",
  other_hub: "Cette boîte est déjà connectée dans un autre hub.",
  personal: "C'est la boîte personnelle de quelqu'un : elle ne peut pas être partagée.",
  shared: "C'est une boîte partagée de l'équipe. Choisis ta propre adresse chez Google.",
  someone_else: "C'est l'adresse de quelqu'un d'autre. Choisis la tienne chez Google.",
  admin_policy_enforced: "Google Workspace bloque l'application. Un·e admin Google doit l'autoriser une fois dans la console d'administration.",
  org_internal: "Cette adresse n'appartient pas à l'organisation Google de Semisto.",
  google: "Google n'a pas répondu comme prévu. Réessaie dans un instant.",
};
export const googleRefusal = (code: string) => REFUSALS[code] ?? REFUSALS.google!;
