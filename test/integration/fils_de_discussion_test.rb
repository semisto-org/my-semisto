require "test_helper"
require "turbo/broadcastable/test_helper"

# Les fils de discussion de la Messagerie (#1444) : répondre dans un fil depuis
# un salon et depuis un message direct, « Envoyer aussi dans le canal » coché
# par défaut (décoché → absent du flux), le compteur sous la racine, la vue
# « Fils » avec ses non-lus, l'API.
class FilsDeDiscussionTest < ActionDispatch::IntegrationTest
  include Turbo::Broadcastable::TestHelper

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

  def repondre(dans_le_canal: nil, corps: "Jeudi matin")
    champs = { body: corps, thread_parent_id: @racine.id }
    champs[:also_in_channel] = dans_le_canal unless dans_le_canal.nil?
    post campfire_campfire_lines_path(@salon), params: { campfire_line: champs },
                                               headers: { "Referer" => "http://www.example.com#{messagerie_salon_fil_path(@salon, @racine)}" }
  end

  test "répondre dans un fil : coché par défaut, la réponse est AUSSI dans le flux, et l'on revient au fil" do
    repondre
    assert_redirected_to messagerie_salon_fil_path(@salon, @racine)
    reponse = @lignes.order(:id).last
    assert_equal @racine, reponse.thread_parent
    assert reponse.also_in_channel?
    assert_equal 1, @racine.reload.thread_replies_count
    assert_not_nil @racine.last_thread_reply_at

    get messagerie_salon_path(@salon)
    assert_select "#campfire_lines #campfire_line_#{reponse.id}"
    assert_select "#campfire_line_#{reponse.id} [data-testid=fil-mention]", text: /A répondu dans le fil/
    assert_select "#campfire_line_#{@racine.id} [data-testid=fil-resume]", text: /1 réponse/
  end

  test "la recherche dans le canal mène une réponse restée dans son fil à ce fil" do
    repondre(dans_le_canal: "0", corps: "Jeudi matin au verger")
    reponse = @lignes.order(:id).last

    get messagerie_salon_recherche_path(@salon, q: "verger")
    assert_select "a[data-testid=messagerie-resultat][href=?]",
                  messagerie_salon_fil_path(@salon, @racine, anchor: "fil_campfire_line_#{reponse.id}")
  end

  test "décoché : la réponse ne vit que dans le fil" do
    repondre(dans_le_canal: "0")
    reponse = @lignes.order(:id).last
    assert_not reponse.also_in_channel?

    get messagerie_salon_path(@salon)
    assert_select "#campfire_line_#{reponse.id}", 0
    assert_select "#campfire_line_#{@racine.id} [data-testid=fil-resume]"

    get messagerie_salon_fil_path(@salon, @racine)
    assert_select "[data-testid=fil-panneau]"
    assert_select "#fil_reponses_#{@racine.id} #fil_campfire_line_#{reponse.id}", text: /Jeudi matin/
    assert_select "[data-testid=fil-racine] #fil_campfire_line_#{@racine.id}"
    # La case du composer est cochée par défaut.
    assert_select "[data-testid=fil-composer] input[type=checkbox][name='campfire_line[also_in_channel]'][checked]"
  end

  test "une réponse restée dans le fil n'est pas un non-lu du salon, et ne prévient que le fil" do
    sign_in_as @autre
    post switch_hub_path(@hub)
    get messagerie_salon_path(@salon) # @autre a lu le salon
    tiers = User.create!(email_address: "tiers-fil@terranova.test", password: "password-tiers-1234", full_name: "Tiers")
    Membership.create!(user: tiers, hub: @hub, role: "member")
    @projet.project_memberships.create!(user: tiers)
    @salon.subscriptions.find_or_create_by!(user: tiers)

    @lignes.create!(creator: @moi, body: "Dans le fil seulement", thread_parent: @racine, also_in_channel: false)
    assert_equal 0, Campfire.unread_line_counts_for(@autre, [ @salon.recordable_id ])[@salon.recordable_id].to_i
    notifiés = Notification.where(recording: @salon).pluck(:recipient_id)
    assert_includes notifiés, @autre.id, "l'auteur de la racine suit son fil"
    assert_not_includes notifiés, tiers.id, "un abonné du salon hors du fil n'est pas dérangé"
  end

  test "répondre à une réponse rejoint le fil de la racine ; une racine d'un autre salon est refusée" do
    premiere = @lignes.create!(creator: @moi, body: "Jeudi ?", thread_parent: @racine)
    seconde = @lignes.create!(creator: @autre, body: "Oui", thread_parent: premiere)
    assert_equal @racine, seconde.thread_parent

    autre_salon = Project.create!(hub: @hub, name: "Ailleurs", kind: "circle", creator: @moi).tap { |p| p.project_memberships.create!(user: @moi) }
                         .install_tool!(kind: "campfire", name: "Chat", creator: @moi).root_recording
    intrus = autre_salon.recordable.lines.new(creator: @moi, body: "x", thread_parent: @racine)
    assert_not intrus.valid?

    post campfire_campfire_lines_path(autre_salon), params: { campfire_line: { body: "x", thread_parent_id: @racine.id } }
    assert_response :not_found
  end

  test "le compteur sous la racine bouge en direct, et la réponse arrive dans le panneau" do
    diffusions = capture_turbo_stream_broadcasts([ @racine, :fil ]) do
      @salon_diffusions = capture_turbo_stream_broadcasts(@salon.recordable) do
        @lignes.create!(creator: @autre, body: "En direct", thread_parent: @racine, also_in_channel: false)
      end
    end
    assert diffusions.any? { |d| d["action"] == "append" && d["target"] == "fil_reponses_#{@racine.id}" }
    remplacement = @salon_diffusions.find { |d| d["action"] == "replace" && d["target"] == "campfire_line_#{@racine.id}" }
    assert remplacement, "la racine est rediffusée"
    assert_includes remplacement.to_html, "1 réponse"
    assert @salon_diffusions.none? { |d| d["action"] == "prepend" }, "une réponse restée dans le fil ne va pas au flux"
  end

  test "la vue Fils liste mes fils avec leurs non-lus, et ouvrir le fil les lit" do
    @lignes.create!(creator: @moi, body: "Jeudi ?", thread_parent: @racine)
    @lignes.create!(creator: @autre, body: "Oui, 9 h", thread_parent: @racine)
    # Un fil où je ne suis pas : absent.
    ailleurs = @lignes.create!(creator: @autre, body: "Autre sujet")
    @lignes.create!(creator: @autre, body: "Seul", thread_parent: ailleurs)

    get messagerie_fils_path
    assert_response :success
    assert_select "[data-testid=messagerie-fil]", 1
    assert_select "[data-testid=messagerie-fil-non-lus]", text: "1"
    get messagerie_path(liste: 1)
    assert_select "[data-testid=messagerie-entree-fils] [data-testid=messagerie-fils-non-lus]", text: "1"

    get messagerie_salon_fil_path(@salon, @racine)
    get messagerie_fils_path
    assert_select "[data-testid=messagerie-fil-non-lus]", 0
  end

  test "être cité dans un fil le fait entrer dans ma vue Fils" do
    ailleurs = @lignes.create!(creator: @autre, body: "Autre sujet")
    @lignes.create!(creator: @autre, body: "@#{@moi.handle} ton avis ?", thread_parent: ailleurs)
    get messagerie_fils_path
    assert_select "[data-testid=messagerie-fil]", 1
  end

  test "dans un message direct aussi" do
    ping = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    racine = ping.ping_messages.create!(creator: @autre, body: "Le devis ?")
    post ping_ping_messages_path(ping), params: { ping_message: { body: "Dans le fil", thread_parent_id: racine.id, also_in_channel: "0" } },
                                        headers: { "Referer" => "http://www.example.com#{messagerie_ping_fil_path(ping, racine)}" }
    assert_redirected_to messagerie_ping_fil_path(ping, racine)
    reponse = ping.ping_messages.order(:id).last
    assert_equal racine, reponse.thread_parent

    get messagerie_ping_path(ping)
    assert_select "##{reponse.dom_id}", 0
    assert_select "##{racine.dom_id} [data-testid=fil-resume]", text: /1 réponse/
    get messagerie_ping_fil_path(ping, racine)
    assert_select "#fil_reponses_#{racine.id} #fil_#{reponse.dom_id}"
    assert_equal 0, PingConversation.unread_message_counts_for(@autre, [ ping ])[ping.id].to_i
  end

  test "isolation : le fil d'une conversation dont je ne suis pas est un 404" do
    tiers = User.create!(email_address: "tiers-fil2@terranova.test", password: "password-tiers-1234", full_name: "Tiers")
    Membership.create!(user: tiers, hub: @hub, role: "member")
    privee = PingConversation.one_on_one(hub: @hub, users: [ @autre, tiers ])
    racine = privee.ping_messages.create!(creator: tiers, body: "secret")
    get messagerie_ping_fil_path(privee, racine)
    assert_response :not_found
    # Une racine d'un autre canal, demandée sous CE salon : 404.
    get messagerie_salon_fil_path(@salon, racine.id + 10_000)
    assert_response :not_found
  end

  test "API : répondre dans un fil et lire ses réponses" do
    entetes = { "Authorization" => "Bearer #{ApiToken.create!(user: @moi, hub: @hub, name: "fils", scopes: %w[projecto]).raw_token}" }
    post "/api/v1/recordings/#{@salon.id}/lines", params: { body: "Par l'API", thread_parent_id: @racine.id, also_in_channel: false }, headers: entetes
    assert_response :created
    ligne = response.parsed_body["line"]
    assert_equal @racine.id, ligne["thread_parent_id"]
    assert_equal false, ligne["also_in_channel"]

    get "/api/v1/recordings/#{@salon.id}/lines", params: { thread_parent_id: @racine.id }, headers: entetes
    assert_equal [ ligne["id"] ], response.parsed_body["lines"].map { |l| l["id"] }
  end
end
