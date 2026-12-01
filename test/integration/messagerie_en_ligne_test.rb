require "test_helper"

# « En ligne » (Michael, 2026-10-14) — la petite boule verte à côté du prénom
# des personnes en ligne, dans les Messages directs de la Messagerie, et le
# battement de cœur qui la tient à jour (PresencesController).
class MessagerieEnLigneTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    [ @moi, @autre ].each do |u|
      Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" }
    end
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def pastille = css_select("[data-testid=messagerie-directs] [data-testid=messagerie-en-ligne]").first

  test "la pastille est allumée pour une personne vue il y a une minute" do
    @autre.update_column(:last_seen_at, 1.minute.ago)
    PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])

    get messagerie_path
    assert_response :success
    assert pastille, "la pastille est rendue"
    assert_equal @autre.id.to_s, pastille["data-presence-user-id"]
    assert_nil pastille["hidden"], "en ligne → visible"
  end

  test "la pastille est cachée pour une personne hors ligne" do
    @autre.update_column(:last_seen_at, 10.minutes.ago)
    PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])

    get messagerie_path
    assert pastille, "rendue quand même, pour que le battement puisse l'allumer"
    assert_not_nil pastille["hidden"], "hors ligne → cachée"
  end

  test "un message direct de groupe n'a pas de pastille" do
    tiers = User.create!(email_address: "tiers-en-ligne@example.com", password: "password", full_name: "Tia Tiers")
    Membership.create!(user: tiers, hub: @hub, role: "member")
    [ @autre, tiers ].each { |u| u.update_column(:last_seen_at, 1.minute.ago) }
    PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre, tiers ])

    get messagerie_path
    assert_nil pastille
  end

  test "le battement note ma présence et répond qui est en ligne, dans le hub seulement" do
    @moi.update_column(:last_seen_at, 2.minutes.ago)
    @autre.update_column(:last_seen_at, 1.minute.ago)
    etranger = User.create!(email_address: "ailleurs-en-ligne@example.com", password: "password", full_name: "Eli Ailleurs")
    Membership.create!(user: etranger, hub: hubs(:catalunya), role: "member")
    etranger.update_column(:last_seen_at, 1.minute.ago)

    post presence_path, params: { ids: [ @autre.id, etranger.id ] }, as: :json
    assert_response :success
    assert_equal [ @autre.id ], response.parsed_body["en_ligne"], "un id d'un autre hub n'apprend rien"
    assert_operator @moi.reload.last_seen_at, :>, 10.seconds.ago, "le battement a noté ma présence"
  end

  test "le layout porte le battement de cœur" do
    get messagerie_path
    assert_select "[data-controller~=presence][data-presence-url-value='#{presence_path}']"
  end
end
