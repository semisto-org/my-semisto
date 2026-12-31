import type { Account } from "../../api/administration";

// Le logo d'un compte de trésorerie (v1 `compte_logo`) : Stripe, Triodos et la
// caisse ont leur dessin ; les autres banques, leurs lettres sur leur couleur ;
// un compte inconnu, ses initiales. Décoratif : le nom du compte est dit par
// le texte qui l'accompagne.
export function AccountLogo({ account: account, className = "h-4 w-4" }: { account: Account; className?: string }) {
  return (
    <svg aria-hidden="true" viewBox="0 0 24 24" className={`flex-none ${className}`} data-logo={account.logo}>
      {account.logo === "caisse" ? (
        <>
          <rect width="24" height="24" rx="6" fill="#efe9df" />
          <g fill="none" stroke="#6b5a45" strokeWidth="1.6">
            <ellipse cx="10" cy="9" rx="4.5" ry="2" />
            <path d="M5.5 9v3c0 1.1 2 2 4.5 2s4.5-.9 4.5-2V9M5.5 12v3c0 1.1 2 2 4.5 2s4.5-.9 4.5-2v-3" />
            <path d="M14.5 13.2c.5-.1 1-.2 1.5-.2 2.5 0 4.5.9 4.5 2v3c0 1.1-2 2-4.5 2-1.4 0-2.6-.3-3.4-.7" />
          </g>
        </>
      ) : account.logo === "stripe" ? (
        <>
          <rect width="24" height="24" rx="6" fill="#635bff" />
          <path
            d="M12.6 9.6c-1.1-.4-1.7-.7-1.7-1.2 0-.4.4-.7 1-.7 1.1 0 2.3.4 3.1.9V5.9a8 8 0 0 0-3.1-.6c-2.5 0-4.2 1.3-4.2 3.5 0 3.4 4.6 2.9 4.6 4.3 0 .5-.5.7-1.1.7-1 0-2.4-.4-3.4-1v2.8c1.2.5 2.4.7 3.4.7 2.6 0 4.4-1.3 4.4-3.5 0-3.7-4.6-3-4.6-4.4z"
            fill="#fff"
            transform="translate(0 1.3)"
          />
        </>
      ) : account.logo === "triodos" ? (
        <>
          <rect width="24" height="24" rx="6" fill="#00826d" />
          <path d="M6.5 7h11M12 7v11" stroke="#fff" strokeWidth="2.4" strokeLinecap="round" />
          <circle cx="17.5" cy="16.5" r="1.6" fill="#b8e986" />
        </>
      ) : (
        <>
          <rect width="24" height="24" rx="6" fill={account.background ?? "#e9e4dc"} />
          <text
            x="12"
            y="12"
            dy=".35em"
            textAnchor="middle"
            fontFamily="Lato, system-ui, sans-serif"
            fontWeight="800"
            fontSize={{ 1: 13, 2: 10 }[(account.letters ?? "?").length] ?? 7.5}
            fill={account.background ? "#fff" : "#5c4f3f"}
          >
            {account.letters ?? "?"}
          </text>
        </>
      )}
    </svg>
  );
}

// « Stripe », « Stripe et Caisse », « Stripe, Triodos et Caisse ».
export function accountNames(accounts: Account[]): string {
  const names = accounts.map((c) => c.name);
  return names.length <= 1 ? (names[0] ?? "") : `${names.slice(0, -1).join(", ")} et ${names[names.length - 1]}`;
}
