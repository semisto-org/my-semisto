# Epic #355 (P6) — bascule du gate My Semisto : `portal_enabled` → « adhésion dans
# au moins un hub ». Ce backfill garantit que PERSONNE ne perd l'accès : chaque
# membre `portal_enabled` sans adhésion reçoit une adhésion adhérent offerte (0 €,
# jusqu'à fin 2026) dans le hub Semisto (l'unique hub en prod ; en multi-hubs
# futur, ces membres historiques appartiennent au hub d'origine). Idempotent.
class BackfillEnrollmentsFromPortal < ActiveRecord::Migration[8.1]
  def up
    hub = Hub.order(:id).first
    return if hub.nil? # base vierge (test/CI) : rien à backfiller

    Member.backfill_enrollments_from_portal!(hub: hub)
  end

  def down
    # Backfill de données : pas de retour arrière (les adhésions créées restent).
  end
end
