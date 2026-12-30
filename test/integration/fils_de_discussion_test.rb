require "test_helper"

# Les fils de discussion de la Messagerie (#1444) : ce que les règles du modèle
# garantissent (non-lu, notifications, rattachement à la racine) et l'API. Les
# gestes de l'écran (panneau du fil, vue « Fils », compteur) sont ceux de la
# Messagerie React, testés par `api_my_messaging_fils_test` et vitest.
class FilsDeDiscussionTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    [ @moi, @autre ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    @projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @moi)
    @projet.project_memberships.create!(user: @moi)
    @projet.project_memberships.create!(user: @autre)
    @salon = @projet.install_tool!(kind: "campfire", name: "Chat", creator: @moi).root_recording
    @lignes = @salon.recordable.lines
    @racine = @lignes.create!(creator: @autre, body: "On plante quand les poiriers ?")
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  test "une réponse restée dans le fil n'est pas un non-lu du salon, et ne prévient que le fil" do
    CampfireRead.touch_read(user: @autre, campfire: @salon.recordable) # @autre a lu le salon
    third_party = User.create!(email_address: "tiers-fil@terranova.test", password: "password-tiers-1234", full_name: "Tiers")
    Membership.create!(user: third_party, hub: @hub, role: "member")
    @projet.project_memberships.create!(user: third_party)
    @salon.subscriptions.find_or_create_by!(user: third_party)

    @lignes.create!(creator: @moi, body: "Dans le fil seulement", thread_parent: @racine, also_in_channel: false)
    assert_equal 0, Campfire.unread_line_counts_for(@autre, [ @salon.recordable_id ])[@salon.recordable_id].to_i
    notifiés = Notification.where(recording: @salon).pluck(:recipient_id)
    assert_includes notifiés, @autre.id, "l'auteur de la racine suit son fil"
    assert_not_includes notifiés, third_party.id, "un abonné du salon hors du fil n'est pas dérangé"
  end

  test "répondre à une réponse rejoint le fil de la racine ; une racine d'un autre salon est refusée" do
    first = @lignes.create!(creator: @moi, body: "Jeudi ?", thread_parent: @racine)
    second = @lignes.create!(creator: @autre, body: "Oui", thread_parent: first)
    assert_equal @racine, second.thread_parent

    other_channel = Project.create!(hub: @hub, name: "Ailleurs", kind: "circle", creator: @moi).tap { |p| p.project_memberships.create!(user: @moi) }
                         .install_tool!(kind: "campfire", name: "Chat", creator: @moi).root_recording
    intruder = other_channel.recordable.lines.new(creator: @moi, body: "x", thread_parent: @racine)
    assert_not intruder.valid?
  end

  test "API : répondre dans un fil et lire ses réponses" do
    headers = { "Authorization" => "Bearer #{ApiToken.create!(user: @moi, hub: @hub, name: "fils", scopes: %w[projecto]).raw_token}" }
    post "/api/v1/recordings/#{@salon.id}/lines", params: { body: "Par l'API", thread_parent_id: @racine.id, also_in_channel: false }, headers: headers
    assert_response :created
    row = response.parsed_body["line"]
    assert_equal @racine.id, row["thread_parent_id"]
    assert_equal false, row["also_in_channel"]

    get "/api/v1/recordings/#{@salon.id}/lines", params: { thread_parent_id: @racine.id }, headers: headers
    assert_equal [ row["id"] ], response.parsed_body["lines"].map { |l| l["id"] }
  end
end
