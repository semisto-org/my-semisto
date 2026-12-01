require "test_helper"
require Rails.root.join("db/migrate/20260908091500_enable_time_tracking_on_hq_projects")

# #1138 — LE RATTRAPAGE DES QG DÉJÀ NÉS. `Hub#ensure_hq!` fait désormais naître le QG
# avec le suivi du temps activé ; les QG existants, eux, portent le défaut `false` de
# la colonne et restent absents du tiroir de pointage tant qu'un admin ne clique pas.
# La passe les aligne — et rien d'autre : ni les projets ordinaires, ni un QG dont
# l'admin a délibérément coupé le suivi APRÈS coup (ce cas-là ne se distingue pas ici,
# la passe ne tourne qu'une fois, au déploiement).
class HqTimeTrackingBackfillTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @autre_hub = hubs(:catalunya)
  end

  test "seul le QG non activé change — le QG déjà activé et les autres projets sont laissés tels quels" do
    qg_eteint = qg_du_hub(@hub, time_tracking: false)
    qg_allume = qg_du_hub(@autre_hub, time_tracking: true)
    ordinaire = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user,
                                time_tracking_enabled: false)

    EnableTimeTrackingOnHqProjects.backfill!

    assert qg_eteint.reload.time_tracking_enabled?, "le QG qui ne l'avait pas devient pointable"
    assert qg_allume.reload.time_tracking_enabled?, "celui qui l'avait le garde"
    assert_not ordinaire.reload.time_tracking_enabled?, "le défaut false reste le bon pour un projet ordinaire"
  end

  test "la passe est rejouable — la repasser ne change rien" do
    qg = qg_du_hub(@hub, time_tracking: false)
    ordinaire = Project.create!(hub: @hub, name: "Pépinière", kind: "circle", creator: @user,
                                time_tracking_enabled: false)

    3.times { EnableTimeTrackingOnHqProjects.backfill! }

    assert qg.reload.time_tracking_enabled?
    assert_not ordinaire.reload.time_tracking_enabled?
  end

  private

  # Le QG du hub, dans l'état de suivi du temps voulu. `ensure_hq!` le crée désormais
  # activé : on écrit l'état APRÈS coup pour reconstituer un QG « d'avant la passe ».
  def qg_du_hub(hub, time_tracking:)
    hub.ensure_hq!(@user).tap { |qg| qg.update!(time_tracking_enabled: time_tracking) }
  end
end
