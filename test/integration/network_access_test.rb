require "test_helper"

# #892 — l'impersonation était CONSTRUITE mais inatteignable. Ce fichier couvre
# ce qui manquait : l'ACCÈS à l'espace réseau, la justesse de son refus, et la
# porte d'entrée. Le mécanisme lui-même (ISC-239/240) est couvert ailleurs et
# n'est pas retouché.
class NetworkAccessTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @superadmin = users(:one)
    @superadmin.update!(superadmin: true)
    @admin = users(:two)
    Membership.find_or_create_by!(user: @admin, hub: @hub) { |m| m.role = "admin" }.update!(role: "admin")
  end

  # ── Le refus dit la VRAIE raison ────────────────────────────────────────
  #
  # Il empruntait « Réservé aux administrateurs du hub » : Michael EST
  # administrateur de son hub, le message lui affirmait donc qu'il avait le
  # droit tout en le refoulant.
  test "un admin de hub non superadmin est refoulé avec la vraie raison" do
    sign_in_as @admin
    post switch_hub_path(@hub)

    get network_impersonations_path

    assert_redirected_to root_path
    assert_equal I18n.t("flash.tenancy.superadmins_only"), flash[:alert]
    assert_not_equal I18n.t("flash.tenancy.admins_only"), flash[:alert],
      "le refus ne doit plus emprunter le message des admins de hub"
  end

  test "un superadmin atteint le journal d'impersonation (dans l'app)" do
    sign_in_as @superadmin
    post switch_hub_path(@hub)

    get network_impersonations_path
    assert_redirected_to "/app/network/impersonations"
  end

  # ── La porte d'entrée ───────────────────────────────────────────────────
  #
  # « Un raccourci que personne ne peut découvrir n'existe pas. » Depuis le
  # 2026-10-28 (Michael), le réseau des hubs n'est plus dans la barre du cadre :
  # sa porte est une carte d'Adminland. Le lien DIRECT vers le journal reste
  # dans le menu de saut.
  test "le superadmin trouve le réseau dans Adminland ET le lien direct vers l'impersonation" do
    sign_in_as @superadmin
    post switch_hub_path(@hub)

    get root_path(ancienne: 1)
    assert_select "[data-testid='cadre-network']", false
    assert_select "[data-testid='jump-impersonations']", { minimum: 1 }

    # Adminland est en React : l'API dit si la porte « Réseau » s'ouvre (superadmin).
    get "/api/v1/my/hub/settings/adminland"
    assert_response :success
    assert_equal true, JSON.parse(response.body).dig("hub_adminland", "superadmin")
  end

  test "un non-superadmin ne voit ni l'entrée réseau ni le lien" do
    sign_in_as @admin
    post switch_hub_path(@hub)

    get root_path(ancienne: 1)
    assert_select "[data-testid='cadre-network']", false
    assert_select "[data-testid='jump-impersonations']", false

    get "/api/v1/my/hub/settings/adminland"
    assert_response :success
    assert_equal false, JSON.parse(response.body).dig("hub_adminland", "superadmin")
  end

  # ── La garde vit au CONTRÔLEUR, pas dans la vue ─────────────────────────
  #
  # Le défaut que ce projet a déjà payé deux fois : une règle posée dans la vue
  # est une règle que l'API contourne.
  test "un POST forgé de démarrage échoue pour un non-superadmin" do
    sign_in_as @admin
    post switch_hub_path(@hub)
    target = users(:one)

    assert_no_difference "ImpersonationSession.count" do
      post network_impersonations_path, params: { user_id: target.id, hub_id: @hub.id }
    end
    assert_redirected_to root_path
    assert_equal I18n.t("flash.tenancy.superadmins_only"), flash[:alert]
  end

  # ── Pas d'empilement ────────────────────────────────────────────────────
  test "on ne peut pas impersonner depuis une session déjà en impersonation" do
    other_super = User.create!(email_address: "super2@exemple.be", password: "password",
                               kind: "human", full_name: "Autre Super", superadmin: true)
    Membership.find_or_create_by!(user: other_super, hub: @hub) { |m| m.role = "admin" }
              .update!(role: "admin")

    sign_in_as @superadmin
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: other_super.id, hub_id: @hub.id }
    assert_equal 1, ImpersonationSession.count, "la première impersonation démarre"

    # Nous voici dans la peau d'un autre superadmin : la garde d'interface ne
    # suffit pas à nous arrêter, il faut refuser l'EMPILEMENT lui-même.
    assert_no_difference "ImpersonationSession.count" do
      post network_impersonations_path, params: { user_id: @admin.id, hub_id: @hub.id }
    end
  end
end
