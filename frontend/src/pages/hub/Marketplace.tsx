import { useState, type FormEvent } from "react";
import { useMarketplaceSettings, useUpdateMarketplace, type MarketplaceSettings } from "../../api/hubSettingsScreens";
import { buttonClass, SettingsFrame, cardClass, field as fieldClass, label as labelClass, reason, useHubAdmin, useRefusal } from "./SettingsLayout";
import { MemberChecklist } from "./MemberChecklist";

// The members' marketplace settings, after v1 `/hub_settings/marketplace`: the
// moderators among the hub's members and the monthly cap of rewards. One form,
// one save, as v1. The cap is checked by the model
// (`MarketplaceReward.set_monthly_cap!`); here only its shape, so a typo is
// refused on its field before the round trip. The save is atomic: a refused cap
// leaves the moderators unchanged too. The form keeps what was typed after a
// save (the server then holds the same values): it is never remounted, so the
// focus stays on « Enregistrer ».

const WHOLE = /^\d+$/;

export function Marketplace() {
  const admin = useHubAdmin();
  const query = useMarketplaceSettings(admin === true);
  return (
    <SettingsFrame titre="Marketplace des membres" screen="marketplace" admin={admin} query={query}>
      {(d) => <MarketplaceForm settings={d} />}
    </SettingsFrame>
  );
}

function MarketplaceForm({ settings }: { settings: MarketplaceSettings }) {
  const update = useUpdateMarketplace();
  const [moderators, setModerators] = useState(settings.moderator_ids);
  const [cap, setCap] = useState(String(settings.monthly_reward_cap));
  const [announcement, setAnnouncement] = useState("");
  const refusal = useRefusal("marketplace-error");

  const save = (e: FormEvent) => {
    e.preventDefault();
    if (update.isPending) return;
    if (!WHOLE.test(cap.trim())) return refusal.set("Le plafond doit être un nombre entier, 0 ou plus.", "marketplace-cap");
    refusal.set(null);
    setAnnouncement("");
    update.mutate(
      { moderator_ids: moderators, monthly_reward_cap: cap.trim() },
      {
        onSuccess: () => setAnnouncement("Réglages de la marketplace enregistrés."),
        onError: (x) => {
          const field = (x as { details?: { error?: { field?: string } } }).details?.error?.field;
          refusal.set(`Pas enregistré : ${reason(x, "réessaie.")}`, field === "monthly_reward_cap" ? "marketplace-cap" : null);
        },
      },
    );
  };

  return (
    <>
      <p role="status" className="m-0 font-bold text-encre empty:sr-only">
        {announcement}
      </p>
      <form onSubmit={save} noValidate aria-label="Réglages de la marketplace" className={`${cardClass} flex flex-col gap-5 px-4 py-4`}>
        <MemberChecklist
          idPrefix="marketplace-moderators"
          legend="Modérateurs"
          hint="Des membres du hub. Personne ne modère ses propres annonces."
          candidates={settings.candidates}
          selected={moderators}
          onChange={setModerators}
        />
        <div className="flex flex-col gap-1">
          <label htmlFor="marketplace-cap" className={labelClass}>
            Récompenses par membre et par mois
          </label>
          <span id="marketplace-cap-hint" className="text-sm text-texte-discret">
            Au-delà, l'annonce reçoit son badge sans récompense. 0 coupe les récompenses.
          </span>
          <input
            id="marketplace-cap"
            type="text"
            inputMode="numeric"
            autoComplete="off"
            value={cap}
            onChange={(e) => {
              setCap(e.target.value);
              if (refusal.faulty("marketplace-cap")) refusal.set(null);
            }}
            {...refusal.mark("marketplace-cap")}
            aria-describedby={refusal.faulty("marketplace-cap") ? "marketplace-error" : "marketplace-cap-hint"}
            className={`${fieldClass.replace("w-full ", "")} w-32 tabular-nums`}
          />
        </div>
        {settings.pending_rewards_label && <p className="m-0 text-sm text-encre-douce">{settings.pending_rewards_label}</p>}
        <div className="flex flex-wrap items-center gap-3">
          <button type="submit" aria-disabled={update.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
            {update.isPending ? "Envoi…" : "Enregistrer"}
          </button>
        </div>
        {refusal.message}
      </form>
    </>
  );
}
