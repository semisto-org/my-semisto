require "test_helper"

# 2026-12-04 (décision de Michael) : les pages Chat (Campfire) et Pings de la v1
# sont retirées, la Messagerie les remplace. Ce banc garde ce qui doit rester :
# aucune ancienne adresse ne tombe en 404 (lien d'e-mail, favori, notification
# d'hier), et chacune mène à la conversation équivalente de la Messagerie React.
# `/campfires/:id` porte l'id du RECORDING du salon, `/pings/:id` celui de la
# conversation : ce sont ceux de la Messagerie (`/app/messaging/channel|direct/:id`).
class RetraitCampfirePingsTest < ActionDispatch::IntegrationTest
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

  test "l'ancienne page d'un salon mène au canal de la Messagerie" do
    get "/campfires/42"
    assert_redirected_to "/app/messaging/channel/42"
  end

  test "l'ancienne page des fichiers d'un salon mène à son canal" do
    get "/campfires/42/files"
    assert_redirected_to "/app/messaging/channel/42"
  end

  test "un lien vers une ligne garde le message visé et le hub demandé" do
    get "/campfires/42?autour=7&hub=3&reply_to=9"
    assert_redirected_to "/app/messaging/channel/42?hub=3&message=7"
  end

  test "une query forgée n'entre pas dans l'adresse de redirection" do
    get "/campfires/42", params: { around: "7\r\nX: y", hub: "<script>" }
    assert_redirected_to "/app/messaging/channel/42"
  end

  test "l'ancien écran des pings mène à l'accueil de la Messagerie" do
    get "/pings"
    assert_redirected_to "/app/messaging"
  end

  test "la page d'une conversation, ses fichiers et la réponse rapide mènent au message direct" do
    get "/pings/17"
    assert_redirected_to "/app/messaging/direct/17"
    get "/pings/17/files"
    assert_redirected_to "/app/messaging/direct/17"
    get "/pings/17/quick_reply"
    assert_redirected_to "/app/messaging/direct/17"
    get "/pings/17?message=5"
    assert_redirected_to "/app/messaging/direct/17?message=5"
  end

  test "les helpers nommés servent encore (liens profonds, e-mails) et redirigent" do
    conversation = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    get ping_path(conversation)
    assert_redirected_to Messagerie::Liens.direct(conversation)
  end

  test "le lien d'un salon construit par l'application est celui de la Messagerie" do
    project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @moi)
    project.project_memberships.find_or_create_by!(user: @moi)
    channel = project.install_tool!(kind: "campfire", name: "Salon", creator: @moi).root_recording
    assert_equal "/app/messaging/channel/#{channel.id}", Messagerie::Liens.salon(channel)
    assert_equal "/app/messaging/channel/#{channel.id}?message=3", Messagerie::Liens.salon(channel, message: 3)
    assert_equal "/messaging/channel/#{channel.id}", LienV2.app_path(channel)
  end

  test "le démarrage d'un message direct, lui, reste : il mène à la Messagerie" do
    assert_difference -> { PingConversation.count }, 1 do
      post pings_path, params: { user_id: @autre.id }
    end
    assert_redirected_to "/app/messaging/direct/#{PingConversation.order(:id).last.id}"
  end
end
