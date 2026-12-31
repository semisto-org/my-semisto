require "test_helper"

# Les fils de discussion de la Messagerie (#1444) : ce que les règles du modèle
# garantissent (non-lu, notifications, rattachement à la racine) et l'API. Les
# gestes de l'écran (panneau du fil, vue « Fils », compteur) sont ceux de la
# Messagerie React, testés par `api_my_messaging_threads_test` et vitest.
class DiscussionThreadsTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @other_one = users(:two)
    [ @me, @other_one ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @me)
    @project.project_memberships.create!(user: @me)
    @project.project_memberships.create!(user: @other_one)
    @channel = @project.install_tool!(kind: "campfire", name: "Chat", creator: @me).root_recording
    @rows = @channel.recordable.lines
    @root = @rows.create!(creator: @other_one, body: "On plante quand les poiriers ?")
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  test "une réponse restée dans le fil n'est pas un non-lu du salon, et ne prévient que le fil" do
    CampfireRead.touch_read(user: @other_one, campfire: @channel.recordable) # @autre a lu le salon
    third_party = User.create!(email_address: "tiers-fil@terranova.test", password: "password-tiers-1234", full_name: "Tiers")
    Membership.create!(user: third_party, hub: @hub, role: "member")
    @project.project_memberships.create!(user: third_party)
    @channel.subscriptions.find_or_create_by!(user: third_party)

    @rows.create!(creator: @me, body: "Dans le fil seulement", thread_parent: @root, also_in_channel: false)
    assert_equal 0, Campfire.unread_line_counts_for(@other_one, [ @channel.recordable_id ])[@channel.recordable_id].to_i
    notifiés = Notification.where(recording: @channel).pluck(:recipient_id)
    assert_includes notifiés, @other_one.id, "l'auteur de la racine suit son fil"
    assert_not_includes notifiés, third_party.id, "un abonné du salon hors du fil n'est pas dérangé"
  end

  test "répondre à une réponse rejoint le fil de la racine ; une racine d'un autre salon est refusée" do
    first = @rows.create!(creator: @me, body: "Jeudi ?", thread_parent: @root)
    second = @rows.create!(creator: @other_one, body: "Oui", thread_parent: first)
    assert_equal @root, second.thread_parent

    other_channel = Project.create!(hub: @hub, name: "Ailleurs", kind: "circle", creator: @me).tap { |p| p.project_memberships.create!(user: @me) }
                         .install_tool!(kind: "campfire", name: "Chat", creator: @me).root_recording
    intruder = other_channel.recordable.lines.new(creator: @me, body: "x", thread_parent: @root)
    assert_not intruder.valid?
  end

  test "API : répondre dans un fil et lire ses réponses" do
    headers = { "Authorization" => "Bearer #{ApiToken.create!(user: @me, hub: @hub, name: "fils", scopes: %w[projecto]).raw_token}" }
    post "/api/v1/recordings/#{@channel.id}/lines", params: { body: "Par l'API", thread_parent_id: @root.id, also_in_channel: false }, headers: headers
    assert_response :created
    row = response.parsed_body["line"]
    assert_equal @root.id, row["thread_parent_id"]
    assert_equal false, row["also_in_channel"]

    get "/api/v1/recordings/#{@channel.id}/lines", params: { thread_parent_id: @root.id }, headers: headers
    assert_equal [ row["id"] ], response.parsed_body["lines"].map { |l| l["id"] }
  end
end
