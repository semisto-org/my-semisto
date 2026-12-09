require "test_helper"

# #796 — répondre à une ligne PRÉCISE du chat, comme on le fait déjà dans un
# ping. Trois choses à prouver : le lien est posé et borné au salon, la citation
# se rend et mène à l'original, et répondre PRÉVIENT la personne — abonnée au
# salon ou non, parce qu'une réponse est adressée.
class CampfireReplyTest < ActionDispatch::IntegrationTest
  setup do
    @auteur = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    @auteur.update!(full_name: "Michael Brasseur") if @auteur.composed_name.blank?
    @autre.update!(full_name: "Maïlys Vanloo") if @autre.composed_name.blank?
    sign_in_as @auteur
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @auteur)
    [ @auteur, @autre ].each { |u| @project.project_memberships.create!(user: u) }
    @recording = @project.install_tool!(kind: "campfire", name: "Chat", creator: @auteur).root_recording
    @campfire = @recording.recordable
    @origine = @campfire.lines.create!(creator: @autre, body: "Le four est à 240°, on enfourne quand ?")
  end

  test "répondre pose le lien et rend la citation, cliquable vers l'original" do
    post campfire_campfire_lines_path(@recording),
         params: { campfire_line: { body: "Dans dix minutes !", reply_to_id: @origine.id } }
    ligne = @campfire.lines.order(:created_at).last
    assert_equal @origine, ligne.reply_to

    get messagerie_salon_path(@recording)
    assert_select "[data-testid=campfire-reply-quote]" do
      assert_select "*", text: /Maïlys/ # #1063 — prénom, comme partout dans l'interface
    end
    assert_select "a[data-testid=campfire-reply-quote][href=?]", "##{ActionView::RecordIdentifier.dom_id(@origine)}"
  end

  test "« Répondre » du menu vise le message dans la Messagerie React" do
    get menu_campfire_campfire_line_path(@recording, @origine)
    attendu = Messagerie::Liens.salon(@recording, message: @origine.id)
    assert_select "a[data-testid=campfire-line-reply][href=?]", attendu
  end

  # Le cœur du critère : être visé par une réponse prévient, même sans suivre le
  # salon. Sans ça, on répond à quelqu'un qui ne le saura jamais.
  test "répondre notifie l'auteur d'origine même s'il ne suit pas le salon" do
    # #795 abonne les membres par défaut : on retire l'abonnement à la main pour
    # que le test porte bien sur ce qu'il annonce — la réponse, pas l'abonnement.
    Subscription.where(subscribable: @recording, user_id: @autre.id).destroy_all
    @campfire.update_column(:last_activity_at, Time.current) # pas un réveil non plus
    assert_not @recording.reload.subscribed?(@autre), "l'hypothèse du test : il ne suit pas"

    assert_difference -> { Notification.where(recipient: @autre, kind: "chat").count }, 1 do
      post campfire_campfire_lines_path(@recording),
           params: { campfire_line: { body: "Dans dix minutes !", reply_to_id: @origine.id } }
    end
    assert_equal @auteur, Notification.where(recipient: @autre, kind: "chat").last.actor
  end

  test "se répondre à soi-même ne se notifie pas" do
    mienne = @campfire.lines.create!(creator: @auteur, body: "Je note.")
    assert_no_difference -> { Notification.where(recipient: @auteur).count } do
      post campfire_campfire_lines_path(@recording),
           params: { campfire_line: { body: "Correction : demain.", reply_to_id: mienne.id } }
    end
  end

  # Une seule voix par personne : cité ET visé par la réponse ne fait pas deux
  # notifications, et la citation gagne (elle est plus directe).
  test "citer la personne à qui l'on répond ne produit qu'une notification" do
    @recording.subscribe!(@autre)

    post campfire_campfire_lines_path(@recording),
         params: { campfire_line: { body: "@#{@autre.composed_name} dans dix minutes !", reply_to_id: @origine.id } }

    notifs = Notification.where(recipient: @autre, recording: @recording)
    assert_equal 1, notifs.count, "un seul envoi, une seule notification"
    assert_equal "mention", notifs.first.kind
  end

  test "une ligne d'un AUTRE salon ne peut pas être citée" do
    ailleurs = @project.install_tool!(kind: "campfire", name: "Autre salon", creator: @auteur).root_recording
    etrangere = ailleurs.recordable.lines.create!(creator: @autre, body: "Secret d'ailleurs")

    post campfire_campfire_lines_path(@recording),
         params: { campfire_line: { body: "Tiens ?", reply_to_id: etrangere.id } }
    assert_nil @campfire.lines.order(:created_at).last.reply_to
  end

  # Supprimer l'original ne doit pas emporter les réponses : elles sont d'autres
  # personnes. La contrainte `nullify` le garantit en base.
  test "supprimer la ligne d'origine laisse la réponse vivante, sans citation" do
    post campfire_campfire_lines_path(@recording),
         params: { campfire_line: { body: "Dans dix minutes !", reply_to_id: @origine.id } }
    reponse = @campfire.lines.order(:created_at).last

    sign_in_as @autre
    post switch_hub_path(@hub)
    delete campfire_campfire_line_path(@recording, @origine)

    assert reponse.reload.persisted?
    assert_nil reponse.reply_to_id
  end

  test "l'API pose et expose reply_to_id, bornée au même salon" do
    token = ApiToken.create!(user: @auteur, hub: @hub, name: "test")
    auth = { "Authorization" => "Bearer #{token.raw_token}" }

    post "/api/v1/recordings/#{@recording.id}/lines",
         params: { body: "Réponse par l'API", reply_to_id: @origine.id }, headers: auth
    assert_response :created
    assert_equal @origine.id, JSON.parse(response.body).dig("line", "reply_to_id")
  end
end
